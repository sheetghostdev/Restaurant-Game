extends RefCounted
## The self-running restaurants of package X1, built from the LIVE floor plan
## (tests/test_util.gd) so a new layout moves them instead of breaking them.
## Shared by tests/autodiner_test, tests/net_autodiner_test and the
## `autodiner` screenshot scenario. The worked layout is drawn in
## docs/dev/MACHINES.md ("A restaurant that runs itself").
##
## A line is written in a local frame around an item hatch in the wall
## between the kitchen and the dining room: `a` counts cells from the
## kitchen side of the hatch into the kitchen, `b` counts cells sideways.
## Facings are local too: IN (deeper into the kitchen), OUT (towards the
## dining room), L and R (sideways, +b and -b).
## Use: const AD := preload("res://tests/autodiner_layout.gd")

const TU := preload("res://tests/test_util.gd")

const IN := 0
const OUT := 1
const L := 2
const R := 3

## The Main Street burger line (and the sundae for the dessert round).
## [a, b, fixture id, facing, role]
const BURGER := [
	# Out through the hatch.
	[0, 0, &"conveyor", OUT, "out"],
	[1, 0, &"ticket_assembler", OUT, "ta"],
	# One feed belt into its back carries plates, buns, lettuce, tomato and
	# fudge. Each is let on by an order valve only while a ticket needs it
	# and the assembler will take it, so nothing waits at its door.
	[2, 0, &"conveyor", OUT, "feed1"],
	[3, 0, &"conveyor", OUT, "feed2"],
	[4, 0, &"conveyor", OUT, "feed3"],
	# Buns through a valve; a shelf of spare bun crates tops the hopper up
	# from the side.
	[5, 0, &"order_valve", OUT, "bun_valve"],
	[6, 0, &"hopper", OUT, "bun_hopper"],
	[6, 1, &"buffer_shelf", R, "bun_store"],
	# Cooked food never waits on a shared belt: patties go from two cold
	# hoppers through a valve onto the grill, and an arm puts each one
	# straight into the assembler's side once it is done.
	[1, -1, &"grabber", L, "patty_arm"],
	[1, -2, &"grill", L, "grill"],
	[2, -2, &"order_valve", OUT, "patty_valve"],
	[3, -2, &"cold_hopper", OUT, "beef_hopper"],
	[2, -3, &"cold_hopper", L, "beef_hopper2"],
	# Fudge for the sundae, through its own valve onto the first belt (two
	# kinds through one valve would wait behind each other).
	[2, -1, &"order_valve", L, "fudge_valve"],
	[3, -1, &"hopper", OUT, "fudge_hopper"],
	# Tomatoes and lettuce from the other side: hopper, valve, auto-chopper
	# onto the belt (a shelf of spare tomato crates behind).
	[3, 1, &"auto_chopper", R, "tomato_chopper"],
	[3, 2, &"order_valve", R, "tomato_valve"],
	[3, 3, &"hopper", R, "tomato_hopper"],
	[3, 4, &"buffer_shelf", R, "tomato_store"],
	[4, 1, &"auto_chopper", R, "lettuce_chopper"],
	[4, 2, &"order_valve", R, "lettuce_valve"],
	[4, 3, &"cold_hopper", R, "lettuce_hopper"],
	[5, 2, &"cold_hopper", OUT, "lettuce_hopper2"],
	# The scoop arm off the ice cream freezer into the assembler's other
	# side (ice cream melts: it never waits on a belt either); a cold hopper
	# of tubs keeps the freezer filled.
	[1, 1, &"scoop_arm", R, "scoop"],
	[1, 2, &"ice_cream_freezer", R, "freezer"],
	[1, 3, &"cold_hopper", R, "ice_cream_hopper"],
	# Plates: the dispenser onto the last feed belt (it hands one out only
	# when the assembler is ready for it), fed by the way back.
	[2, 1, &"plate_dispenser", R, "dispenser"],
	[2, 2, &"conveyor", R, "return_belt"],
	[2, 3, &"dishwasher", R, "washer"],
	[2, 4, &"dish_drop", R, "drop"],
]

## Crates loaded at the start of a service: role -> [supply, crates].
const BURGER_STOCK := {
	"bun_hopper": [&"supply_buns", 1],
	"bun_store": [&"supply_buns", 2],
	"tomato_store": [&"supply_tomatoes", 2],
	"beef_hopper": [&"supply_beef", 1],
	"beef_hopper2": [&"supply_beef", 1],
	"lettuce_hopper": [&"supply_lettuce", 1],
	"lettuce_hopper2": [&"supply_lettuce", 1],
	"tomato_hopper": [&"supply_tomatoes", 1],
	"fudge_hopper": [&"supply_fudge", 1],
	"ice_cream_hopper": [&"supply_ice_cream", 1],
}


# -----------------------------------------------------------------------------
# The frame
# -----------------------------------------------------------------------------

## World direction of a local facing.
static func dir_of(fr: Dictionary, facing: int) -> Vector2i:
	var f: Vector2i = fr["f"]
	var l: Vector2i = fr["l"]
	match facing:
		IN: return f
		OUT: return -f
		L: return l
	return -l


static func cell_of(fr: Dictionary, a: int, b: int) -> Vector2i:
	return (fr["k"] as Vector2i) + (fr["f"] as Vector2i) * a + (fr["l"] as Vector2i) * b


## Cells next to a doorway (either side) stay clear for people.
static func _door_cells(g: RestaurantGrid) -> Dictionary:
	var out := {}
	for r in g.rooms:
		for r2 in g.rooms:
			if r == r2:
				continue
			for p in TU.doorways(g, r["id"], r2["id"]):
				out[p[0]] = true
				out[p[1]] = true
	var fd := g.front_door
	out[Vector2i(fd.x, fd.y)] = true
	return out


## Can this fixture stand at `c` once what's there is cleared? Inside the
## room, not on a doorway, no wall in the way of its hand-overs is checked by
## the machines themselves (they say so).
static func _usable(g: RestaurantGrid, c: Vector2i, room: StringName, doors: Dictionary) -> bool:
	if doors.has(c) or String(g.room_at(c).get("id", "")) != String(room):
		return false
	var f := g.fixture_at(c)
	if f and (f.get_component("SeatingTable") == null and f.def.category in ["storage"]):
		return false
	return true


## The frame for `plan`: the kitchen-to-dining wall edge (and sideways
## direction) where the whole plan fits, nearest the middle of the dining
## room's side. {} if it fits nowhere.
static func find_frame(w: GameWorld, plan: Array, kitchen := &"kitchen", dining := &"dining", belt_len := 6) -> Dictionary:
	var g := w.grid
	var doors := _door_cells(g)
	var dr := TU.room_rect(g, dining)
	var mid := Vector2(dr.position) + Vector2(dr.size) * 0.5
	var best := {}
	var best_d := INF
	for p in TU.wall_pairs(g, kitchen, dining):
		var k: Vector2i = p[0]
		var d: Vector2i = p[1]
		var f := k - d
		for l in [Vector2i(-f.y, f.x), Vector2i(f.y, -f.x)]:
			var fr := {"k": k, "d": d, "f": f, "l": l}
			var ok := true
			for e in plan:
				if not _usable(g, cell_of(fr, e[0], e[1]), kitchen, doors):
					ok = false
					break
			# The dining belt runs straight out from the hatch.
			for i in belt_len:
				var c := d - f * i
				if not ok or doors.has(c) or String(g.room_at(c).get("id", "")) != String(dining) or (i > 0 and g.wall_between(c + f, c)):
					ok = false
			if not ok:
				continue
			var dd := (Vector2(d) - mid).length() + (0.01 if l.x + l.y < 0 else 0.0)
			if dd < best_d:
				best_d = dd
				best = fr
	return best


# -----------------------------------------------------------------------------
# Building
# -----------------------------------------------------------------------------

static func place(w: GameWorld, id: StringName, c: Vector2i, rot: int) -> Fixture:
	var old := w.grid.fixture_at(c)
	if old:
		for s in old.slots:
			if s.item:
				w.despawn(s.item)
		w.despawn(old)
	return w.spawn_fixture(id, c, rot)


## Unlocks every plan (tests don't depend on prices or gates).
static func unlock_all(w: GameWorld) -> void:
	for b in Content.blueprints.values():
		if not w.build.blueprints.has((b as BlueprintDef).id):
			w.build.blueprints.push_back((b as BlueprintDef).id)


## Grows the kitchen as far as the place allows (money, days and stars
## provided). Returns how many steps were built.
static func grow(w: GameWorld) -> int:
	var n := 0
	w.economy.money += 50000.0
	w.day.day = maxi(w.day.day, 30)
	w.economy.change_reputation(5.0 - w.economy.reputation)
	for k in 4:
		for e in w.build.available_expansions():
			if w.build.buy_expansion(e.id):
				n += 1
	return n


## Fixtures a cleared kitchen keeps: safety, cleaning and storage.
const KEEP := [&"extinguisher_station", &"mop_station", &"fridge", &"shelf", &"cold_shelf"]


## Takes every station, counter and rack out of a room (what was on them
## goes too): an automated kitchen starts from a bare floor.
static func clear_room(w: GameWorld, room: StringName) -> void:
	var ri := w.grid.room_by_id(room)
	for f in w.grid.all_fixtures():
		if f.lifted or w.grid.room_index(f.cell) != ri or KEEP.has(f.def_id):
			continue
		for s in f.slots:
			if s.item:
				w.despawn(s.item)
		w.despawn(f)


## Builds `plan` in frame `fr`: {role: Fixture}. Machines are spawned after
## the cells are cleared, so nothing is lost: anything standing there goes.
static func build_plan(w: GameWorld, fr: Dictionary, plan: Array) -> Dictionary:
	var out := {}
	for e in plan:
		var c := cell_of(fr, e[0], e[1])
		out[e[4]] = place(w, e[2], c, GameConst.rot_from_dir(dir_of(fr, e[3])))
	return out


## The dining side: an item hatch, a dining belt of `n` cells straight out
## from it, and single tables with order pads on both sides of the belt,
## every third cell, each touching the belt (guests reach across their own
## table). Returns {"belts": [...], "tables": [...]}.
static func build_dining(w: GameWorld, fr: Dictionary, n: int, pads := true) -> Dictionary:
	var g := w.grid
	var k: Vector2i = fr["k"]
	var d: Vector2i = fr["d"]
	var f: Vector2i = fr["f"]
	var l: Vector2i = fr["l"]
	if not g.has_hatch(k, d):
		g.set_hatch(k, d, true)
		w.replicator.publish(&"layout", g.save_layout())
	var room := String(g.room_at(d).get("id", ""))
	# The old tables go; the register, signs and decor stay where they are.
	for t in g.all_fixtures():
		if t.get_component("SeatingTable") and String(g.room_at(t.cell).get("id", "")) == room:
			w.despawn(t)
	var doors := _door_cells(g)
	var belts := []
	var rot := GameConst.rot_from_dir(-f)
	for i in n:
		belts.push_back(place(w, &"dining_belt", d - f * i, rot))
	var tables := []
	var i := 1
	while i < n:
		for side in [l, -l]:
			var tc: Vector2i = d - f * i + side
			var ok := String(g.room_at(tc).get("id", "")) == room and not doors.has(tc)
			for c in [tc + side, tc + f, tc - f]:
				if doors.has(c):
					ok = false
			var there := g.fixture_at(tc)
			if there and there.def.blocks_movement:
				ok = false
			if ok:
				tables.push_back(place(w, &"table", tc, 0))
		i += 3
	w.customers.mark_tables_dirty()
	w.customers._rebuild_clusters()
	for t in tables:
		(t.get_component("SeatingTable") as SeatingTable).set_pad(pads)
	return {"belts": belts, "tables": tables}


## Puts stock in the hoppers: {role: [supply, crates]}. One crate goes in
## each hopper; a buffer shelf can hold several.
static func stock(w: GameWorld, parts: Dictionary, what: Dictionary) -> void:
	for role in what:
		var f: Fixture = parts.get(role)
		if f == null:
			continue
		var e: Array = what[role]
		var sd := Content.supply(e[0])
		for k in int(e[1]):
			var s: ItemSlot = f.slots[k]
			if s.item:
				w.despawn(s.item)
			w.spawn_crate(e[0], sd.quantity, {"slot": [f.net_id, k]})


## The whole Main Street self-running diner: {"frame", "parts", "belts",
## "tables"} or {} if it doesn't fit.
static func build_diner(w: GameWorld, plates := 12, belt_len := 8) -> Dictionary:
	unlock_all(w)
	clear_room(w, &"kitchen")
	var fr := find_frame(w, BURGER, &"kitchen", &"dining", belt_len)
	if fr.is_empty():
		return {}
	var parts := build_plan(w, fr, BURGER)
	stock(w, parts, BURGER_STOCK)
	(parts["dispenser"].get_component("DishDispenser") as DishDispenser).count = plates
	var tub := w.spawn_item(&"ice_cream_tub", {}, {"slot": [parts["freezer"].net_id, 1]})
	var dn := build_dining(w, fr, belt_len)
	return {"frame": fr, "parts": parts, "belts": dn["belts"], "tables": dn["tables"], "tub": tub}


## Problems people would have walking this kitchen: [] when staff from the
## loading dock can reach the dining room and every part's own spot (the
## dish drop, each hopper for a fresh crate).
static func walk_problems(w: GameWorld, parts: Dictionary) -> Array:
	var g := w.grid
	var out := []
	var from := g.street_point("staff_spawn", Vector2i(20, 4))
	var dr := TU.room_rect(g, &"dining")
	var din := Vector2i(-99999, 0)
	for x in range(dr.position.x, dr.end.x):
		for z in range(dr.position.y, dr.end.y):
			var c := Vector2i(x, z)
			if din.x == -99999 and g.walkable(c) and g.nav.reachable(from, c):
				din = c
	if din.x == -99999:
		out.push_back("staff can't reach the dining room")
	for role in parts:
		var f: Fixture = parts[role]
		if not (role == "drop" or String(role).contains("_hopper") or String(role).ends_with("_store")):
			continue
		var ok := _reachable(g, f, from)
		# A hopper topped up by a shelf of crates is stocked through the shelf.
		for d in TU.SIDES:
			var sh := g.fixture_at(f.cell + d)
			if sh and sh.def_id == &"buffer_shelf" and sh.front_cell() == f.cell and _reachable(g, sh, from):
				ok = true
		if not ok:
			out.push_back("nobody can get to the %s" % role)
	return out


static func _reachable(g: RestaurantGrid, f: Fixture, from: Vector2i) -> bool:
	for d in TU.SIDES:
		var c: Vector2i = f.cell + d
		if g.walkable(c) and not g.wall_between(f.cell, c) and g.nav.reachable(from, c):
			return true
	return false


## The kitchen and dining room the line stands in, one cell bigger all round.
static func picture_rect(w: GameWorld, built: Dictionary, kitchen := &"kitchen", dining := &"dining") -> Rect2i:
	var r := TU.room_rect(w.grid, kitchen).merge(TU.room_rect(w.grid, dining))
	return r.grow(1)


## A picture of the floor around the line for the logs: one character a cell.
static func ascii(w: GameWorld, rect: Rect2i) -> String:
	var sym := {&"conveyor": "=", &"dining_belt": "~", &"ticket_assembler": "T", &"assembler": "A", &"order_valve": "v",
		&"hopper": "H", &"cold_hopper": "C", &"grabber": "a", &"grill": "G", &"auto_chopper": "K", &"plate_dispenser": "P",
		&"dishwasher": "W", &"dish_drop": "D", &"table": "t", &"scoop_arm": "s", &"ice_cream_freezer": "F",
		&"heated_pass": "h", &"buffer_shelf": "b"}
	var lines := []
	for z in range(rect.position.y, rect.end.y):
		var row := ""
		for x in range(rect.position.x, rect.end.x):
			var c := Vector2i(x, z)
			var f := w.grid.fixture_at(c)
			if not w.grid.is_building(c):
				row += " "
			elif f:
				row += sym.get(f.def_id, "#")
			elif not w.grid.walkable(c):
				row += "%"
			else:
				row += "."
		lines.push_back(row)
	return "\n".join(lines)
