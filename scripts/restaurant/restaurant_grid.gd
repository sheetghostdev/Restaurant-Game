class_name RestaurantGrid
extends Node
## The building as data: rooms on a 1 m grid, openings between cells, fixture
## occupancy and walkability. Walls are derived (any edge between two different
## rooms, or a room and the outside, is a wall unless it is an opening).
##
## The same dictionary format is used by starting layouts (data/layouts/*.json)
## and by save files, so a restaurant is always fully described by data.

signal layout_changed
signal occupancy_changed

const OPEN_TYPES := ["door", "front", "roller", "arch", "swing", "train_door", "airlock"]

var lot := Rect2i(-4, -8, 34, 24)
var rooms: Array[Dictionary] = []          ## {id, type, rect: Rect2i}
var openings := {}                         ## Vector4i edge -> String type
var front_door := Vector4i.ZERO            ## inside cell (x,z) -> outside cell
var delivery_zone: Array[Vector2i] = []
var street := {}                           ## spawn/exit/queue points
var built_expansions: Array[StringName] = []
var locked := {}                           ## opening type -> true while those doors are shut (train doors between stops)
## Item hatches: edge -> true. A wall with a hatch still stops people, but
## machines can pass items through it (see Automation.items_pass). # hook: A1
var hatches := {}
## Room types that join up with their own kind: two touching rooms of one of
## these types are one open space with no wall between them (a galley car
## coupled to the galley, a kitchen module docked to the hub).
var open_plan: Array[StringName] = []
## Which version of its place's floor plan this layout follows (see
## PlaceMigration): saves from an older plan are moved onto the new one.
var plan := 0

var _cell_room := {}                       ## Vector2i -> room index
var _fixtures := {}                        ## Vector2i -> Fixture
var nav: GridNav
## Paths for guests: the same grid, but back-of-house rooms (kitchen,
## storage, cooler...) are closed to them, so they never cut through.
var guest_nav: GridNav


func _init() -> void:
	nav = GridNav.new(self)
	guest_nav = GridNav.new(self, true)


func _nav_dirty() -> void:
	nav.mark_dirty()
	guest_nav.mark_dirty()


# -----------------------------------------------------------------------------
# Layout data
# -----------------------------------------------------------------------------

func load_layout(d: Dictionary) -> void:
	rooms.clear()
	openings.clear()
	delivery_zone.clear()
	built_expansions.clear()
	hatches.clear()   # hook: A1
	for h in d.get("hatches", []):   # hook: A1
		hatches[edge_key(Vector2i(h[0], h[1]), Vector2i(h[2], h[3]))] = true
	if d.has("lot"):
		var l: Array = d["lot"]
		lot = Rect2i(l[0], l[1], l[2], l[3])
	for r in d.get("rooms", []):
		var rr: Array = r["rect"]
		rooms.push_back({"id": StringName(r["id"]), "type": StringName(r["type"]), "rect": Rect2i(rr[0], rr[1], rr[2], rr[3])})
	for o in d.get("openings", []):
		openings[edge_key(Vector2i(o[0], o[1]), Vector2i(o[2], o[3]))] = String(o[4]) if o.size() > 4 else "door"
	if d.has("front_door"):
		var f: Array = d["front_door"]
		front_door = Vector4i(f[0], f[1], f[2], f[3])
		openings[edge_key(Vector2i(f[0], f[1]), Vector2i(f[2], f[3]))] = "front"
	for c in d.get("delivery_zone", []):
		delivery_zone.push_back(Vector2i(c[0], c[1]))
	street = d.get("street", {})
	for e in d.get("built_expansions", []):
		built_expansions.push_back(StringName(e))
	open_plan.clear()
	for t in d.get("open_plan", []):
		open_plan.push_back(StringName(t))
	plan = int(d.get("plan", 0))
	_rebuild_index()
	layout_changed.emit()


func save_layout() -> Dictionary:
	var rs := []
	for r in rooms:
		var rect: Rect2i = r["rect"]
		rs.push_back({"id": String(r["id"]), "type": String(r["type"]), "rect": [rect.position.x, rect.position.y, rect.size.x, rect.size.y]})
	var os := []
	for k in openings:
		var e: Vector4i = k
		if e == edge_key(Vector2i(front_door.x, front_door.y), Vector2i(front_door.z, front_door.w)):
			continue
		os.push_back([e.x, e.y, e.z, e.w, openings[k]])
	var dz := []
	for c in delivery_zone:
		dz.push_back([c.x, c.y])
	var ex := []
	for e in built_expansions:
		ex.push_back(String(e))
	var hs := []   # hook: A1
	for k in hatches:
		hs.push_back([k.x, k.y, k.z, k.w])
	return {
		"hatches": hs,   # hook: A1
		"lot": [lot.position.x, lot.position.y, lot.size.x, lot.size.y],
		"rooms": rs,
		"openings": os,
		"front_door": [front_door.x, front_door.y, front_door.z, front_door.w],
		"delivery_zone": dz,
		"street": street,
		"built_expansions": ex,
		"open_plan": open_plan.map(func(t): return String(t)),
		"plan": plan,
	}


## Shuts (or opens) every opening of `type`, e.g. the train's platform doors.
func set_locked(type: String, on: bool) -> void:
	if locked.has(type) == on:
		return
	if on:
		locked[type] = true
	else:
		locked.erase(type)
	_nav_dirty()


func add_room(id: StringName, type: StringName, rect: Rect2i) -> void:
	rooms.push_back({"id": id, "type": type, "rect": rect})
	_rebuild_index()
	layout_changed.emit()


## Index of the room with this layout id, or -1.
func room_by_id(id: StringName) -> int:
	for i in rooms.size():
		if rooms[i]["id"] == id:
			return i
	return -1


## Can room `id` grow over `rect` into one rectangle? Rooms wholly inside
## `rect` may be knocked through; any other overlap says no.
func can_grow_room(id: StringName, rect: Rect2i) -> bool:
	var i := room_by_id(id)
	if i < 0:
		return false
	var cur: Rect2i = rooms[i]["rect"]
	var merged := cur.merge(rect)
	if merged.get_area() != cur.get_area() + rect.get_area() - cur.intersection(rect).get_area():
		return false   # not side by side along a whole edge
	for j in rooms.size():
		if j == i:
			continue
		var r: Rect2i = rooms[j]["rect"]
		if r.intersects(rect) and not rect.encloses(r):
			return false
	return true


## Grows room `id` over `rect` (see can_grow_room).
func grow_room(id: StringName, rect: Rect2i) -> void:
	var i := room_by_id(id)
	if i < 0:
		return
	var merged: Rect2i = (rooms[i]["rect"] as Rect2i).merge(rect)
	for j in range(rooms.size() - 1, -1, -1):
		if j != i and rect.encloses(rooms[j]["rect"]):
			rooms.remove_at(j)
	rooms[room_by_id(id)]["rect"] = merged
	_rebuild_index()
	layout_changed.emit()


## Applies an expansion's changes to the rest of the building (see
## ExpansionDef.layout_patch): {"grow": [[room id, [x, z, w, h]], ...],
## "openings": [[ax, az, bx, bz, type], ...], "front_door": [ax, az, bx, bz],
## "street": {key: value}}. A train coupling a car stretches its platform and
## moves where guests come aboard; a docked module adds its own doors.
func apply_patch(p: Dictionary) -> void:
	if p.is_empty():
		return
	for g in p.get("grow", []):
		var rr: Array = g[1]
		var rect := Rect2i(int(rr[0]), int(rr[1]), int(rr[2]), int(rr[3]))
		var i := room_by_id(StringName(g[0]))
		if i >= 0 and not (rooms[i]["rect"] as Rect2i).encloses(rect) and can_grow_room(StringName(g[0]), rect):
			rooms[i]["rect"] = (rooms[i]["rect"] as Rect2i).merge(rect)
	for o in p.get("openings", []):
		openings[edge_key(Vector2i(int(o[0]), int(o[1])), Vector2i(int(o[2]), int(o[3])))] = String(o[4]) if o.size() > 4 else "door"
	if p.get("front_door") is Array:
		var f: Array = p["front_door"]
		openings.erase(edge_key(Vector2i(front_door.x, front_door.y), Vector2i(front_door.z, front_door.w)))
		front_door = Vector4i(int(f[0]), int(f[1]), int(f[2]), int(f[3]))
		openings[edge_key(Vector2i(front_door.x, front_door.y), Vector2i(front_door.z, front_door.w))] = "front"
	var st: Dictionary = p.get("street", {})
	if not st.is_empty():
		street = street.duplicate(true)
		for k in st:
			street[k] = st[k]
	_rebuild_index()
	layout_changed.emit()


func set_opening(a: Vector2i, b: Vector2i, type: String) -> void:
	if type == "":
		openings.erase(edge_key(a, b))
	else:
		openings[edge_key(a, b)] = type
	_nav_dirty()
	layout_changed.emit()


## Fits (or removes) an item hatch in the wall between a and b. # hook: A1
func set_hatch(a: Vector2i, b: Vector2i, on: bool) -> void:
	if on:
		hatches[edge_key(a, b)] = true
	else:
		hatches.erase(edge_key(a, b))
	layout_changed.emit()


func has_hatch(a: Vector2i, b: Vector2i) -> bool:   # hook: A1
	return hatches.has(edge_key(a, b))


func _rebuild_index() -> void:
	_cell_room.clear()
	for i in rooms.size():
		var r: Rect2i = rooms[i]["rect"]
		for x in range(r.position.x, r.end.x):
			for z in range(r.position.y, r.end.y):
				_cell_room[Vector2i(x, z)] = i
	_nav_dirty()


static func edge_key(a: Vector2i, b: Vector2i) -> Vector4i:
	if a.x < b.x or (a.x == b.x and a.y < b.y):
		return Vector4i(a.x, a.y, b.x, b.y)
	return Vector4i(b.x, b.y, a.x, a.y)


# -----------------------------------------------------------------------------
# Queries
# -----------------------------------------------------------------------------

func room_index(c: Vector2i) -> int:
	return _cell_room.get(c, -1)


func room_at(c: Vector2i) -> Dictionary:
	var i := room_index(c)
	return rooms[i] if i >= 0 else {}


func room_type_at(c: Vector2i) -> RoomTypeDef:
	var r := room_at(c)
	if r.is_empty():
		return null
	return Content.room_type(r["type"])


func is_inside(c: Vector2i) -> bool:
	var rt := room_type_at(c)
	return rt != null and not rt.outdoor


func is_building(c: Vector2i) -> bool:
	return room_index(c) >= 0


func is_cold_cell(c: Vector2i) -> bool:
	var rt := room_type_at(c)
	return rt != null and rt.cold


## Back of house: guests never walk through these rooms.
func is_staff_only(c: Vector2i) -> bool:
	var rt := room_type_at(c)
	return rt != null and rt.staff_only


func is_customer_area(c: Vector2i) -> bool:
	var rt := room_type_at(c)
	return rt != null and rt.customer_area


func in_lot(c: Vector2i) -> bool:
	return lot.has_point(c)


func opening_type(a: Vector2i, b: Vector2i) -> String:
	return openings.get(edge_key(a, b), "")


## True if there is a wall (or fence) between two orthogonally adjacent cells.
func wall_between(a: Vector2i, b: Vector2i) -> bool:
	var ra := room_index(a)
	var rb := room_index(b)
	if ra == rb:
		return false
	var op: String = openings.get(edge_key(a, b), "")
	if op != "":
		return locked.has(op)
	var ta := room_type_at(a)
	var tb := room_type_at(b)
	if ta != null and tb != null and ta.id == tb.id and not ta.outdoor and open_plan.has(ta.id):
		return false   # one open space (see open_plan)
	var a_out := ta == null or ta.outdoor
	var b_out := tb == null or tb.outdoor
	if a_out and b_out:
		# Outdoor service areas (patio) are fenced off from the street; work
		# areas (loading dock) are open to the alley.
		return fence_between(a, b)
	return true


## True where an outdoor customer area meets the open street (picket fence).
func fence_between(a: Vector2i, b: Vector2i) -> bool:
	if openings.has(edge_key(a, b)):
		return false
	var ta := room_type_at(a)
	var tb := room_type_at(b)
	if ta != null and tb != null:
		return false
	var inner := ta if ta != null else tb
	return inner != null and inner.outdoor and (inner.customer_area or inner.fenced)


## True if the straight line from `a` to `b` (world positions) crosses a wall
## or fence. Used so nobody can reach through a wall to a counter behind it.
func line_crosses_wall(a: Vector3, b: Vector3) -> bool:
	var from := Vector2(a.x, a.z)
	var to := Vector2(b.x, b.z)
	var steps := maxi(1, int(ceil(from.distance_to(to) / 0.1)))
	var prev := Vector2i(floori(from.x), floori(from.y))
	for i in range(1, steps + 1):
		var q := from.lerp(to, float(i) / steps)
		var c := Vector2i(floori(q.x), floori(q.y))
		if c == prev:
			continue
		if c.x != prev.x and c.y != prev.y:
			# Diagonal step past a corner: blocked only if both ways round are.
			var via_x := Vector2i(c.x, prev.y)
			var via_z := Vector2i(prev.x, c.y)
			if (wall_between(prev, via_x) or wall_between(via_x, c)) and (wall_between(prev, via_z) or wall_between(via_z, c)):
				return true
		elif wall_between(prev, c):
			return true
		prev = c
	return false


func fixture_at(c: Vector2i) -> Fixture:
	var f = _fixtures.get(c)
	if f != null and not is_instance_valid(f):
		_fixtures.erase(c)
		return null
	return f


func occupy(f: Fixture) -> void:
	_fixtures[f.cell] = f
	_nav_dirty()
	occupancy_changed.emit()


func vacate(f: Fixture) -> void:
	if _fixtures.get(f.cell) == f:
		_fixtures.erase(f.cell)
	_nav_dirty()
	occupancy_changed.emit()


func all_fixtures() -> Array:
	var out := []
	for f in _fixtures.values():
		if is_instance_valid(f):
			out.push_back(f)
	return out


func fixtures_of(def_id: StringName) -> Array:
	var out := []
	for f in all_fixtures():
		if f.def_id == def_id:
			out.push_back(f)
	return out


## Cells a fixture could be placed on.
func can_place(c: Vector2i, def: FixtureDef, ignore: Fixture = null) -> bool:
	if not is_building(c):
		return false
	var rt := room_type_at(c)
	if rt and rt.outdoor and not (def and def.allowed_outdoors):
		return false
	if rt and rt.floor_style == "none":
		return false   # the train's platform: it doesn't come along
	var f := fixture_at(c)
	if f and f != ignore:
		return false
	# Never block a doorway completely.
	for d in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
		var n: Vector2i = c + d
		if openings.has(edge_key(c, n)) and def and def.blocks_movement:
			return false
	if c in delivery_zone:
		return false
	return true


func walkable(c: Vector2i) -> bool:
	if not in_lot(c):
		return false
	var f := fixture_at(c)
	if f and f.def and f.def.blocks_movement and not f.lifted:
		return false
	return true


func building_bounds() -> Rect2i:
	if rooms.is_empty():
		return Rect2i(0, 0, 10, 10)
	var r: Rect2i = rooms[0]["rect"]
	for i in range(1, rooms.size()):
		r = r.merge(rooms[i]["rect"])
	return r


func cells_of_type(type: StringName) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for r in rooms:
		if r["type"] != type:
			continue
		var rect: Rect2i = r["rect"]
		for x in range(rect.position.x, rect.end.x):
			for z in range(rect.position.y, rect.end.y):
				out.push_back(Vector2i(x, z))
	return out


## The kitchen's room type in this place ("kitchen", "galley", ...): the
## type of the room whose layout id is "kitchen".
func kitchen_type() -> StringName:
	var i := room_by_id(&"kitchen")
	return rooms[i]["type"] if i >= 0 else &"kitchen"


## Cells of kitchen floor: the kitchen and every room of its type (the cars
## coupled to it, the modules docked to it).
func kitchen_cells() -> Array[Vector2i]:
	return cells_of_type(kitchen_type())


## True if the point `p` (x, z) is inside any room, indoor or out.
func in_any_room(p: Vector2) -> bool:
	for r in rooms:
		if Rect2(r["rect"]).has_point(p):
			return true
	return false


func street_point(key: String, fallback := Vector2i.ZERO) -> Vector2i:
	var a = street.get(key)
	if a is Array and a.size() >= 2:
		return Vector2i(int(a[0]), int(a[1]))
	return fallback
