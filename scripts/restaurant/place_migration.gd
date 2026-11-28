class_name PlaceMigration
extends RefCounted
## Opening a save made before its place got its current floor plan.
##
## A save carries its own building (rooms, doors, street points). When the
## place's layout file has a newer `plan` than the save, the restaurant moves
## into the new building:
##
## * Rooms, doors, the front door, the delivery spot and the street come from
##   the new layout. Expansions the save had built are built again, in the
##   order they were bought, if this place still offers them and they fit;
##   any that can't be are refunded in full.
## * Every fixture stays where it was if that spot is still a valid place for
##   it. Otherwise it moves to the nearest free spot of the right kind
##   (tables to the dining room, everything else to the kitchen side, then
##   anywhere indoors). If no spot is left at all it is packed back into its
##   flat-pack box, dropped at the delivery spot, with whatever was on it put
##   down beside it: nothing is lost, and unpacking it is the usual hold USE.
## * Loose things left outside the new walls are put down at the delivery
##   spot.
##
## The player is told what moved. Nothing here runs for saves already on the
## current plan.

static var _refund := 0.0
static var _migrated := false
static var _dropped: Array[String] = []


## The layout to load for `saved` (a save's layout) when the place's own
## file is `fresh`. Saves on the current plan are returned unchanged.
static func layout_for(saved: Dictionary, fresh: Dictionary, location: LocationDef) -> Dictionary:
	_refund = 0.0
	_migrated = false
	_dropped.clear()
	if saved.is_empty() or fresh.is_empty() or int(saved.get("plan", 0)) >= int(fresh.get("plan", 0)):
		return saved
	_migrated = true
	var g := RestaurantGrid.new()
	g.load_layout(fresh)
	for e_id in saved.get("built_expansions", []):
		var id := StringName(String(e_id))
		var e: ExpansionDef = Content.expansions.get(id)
		if e == null:
			continue
		var offered := location != null and id in location.expansions
		var ok := offered and not (id in g.built_expansions) and (e.requires == &"" or e.requires in g.built_expansions)
		if ok:
			ok = g.can_grow_room(e.grows_room, e.rect) if e.grows_room != &"" else _fits(g, e.rect)
		if not ok:
			_refund += e.price
			_dropped.push_back(e.display_name)
			continue
		g.built_expansions.push_back(id)
		if e.grows_room != &"":
			g.grow_room(e.grows_room, e.rect)
		else:
			g.add_room(id, e.room_type, e.rect)
		for d in e.doors:
			g.openings[RestaurantGrid.edge_key(Vector2i(d.x, d.y), Vector2i(d.z, d.w))] = "door"
		g.apply_patch(e.layout_patch)
	var out := g.save_layout()
	g.free()
	return out


static func _fits(g: RestaurantGrid, rect: Rect2i) -> bool:
	for r in g.rooms:
		if (r["rect"] as Rect2i).intersects(rect):
			return false
	return true


## After a migrated save's entities are back: puts every fixture somewhere
## valid and every loose thing indoors, refunds what couldn't be rebuilt and
## tells the player. Host only; does nothing for saves on the current plan.
static func rehome(w: GameWorld) -> Dictionary:
	var report := {"moved": 0, "packed": 0, "items": 0, "refund": _refund}
	if not _migrated or w == null:
		return report
	_migrated = false
	var g := w.grid
	# Fixtures first: anything sharing a cell, outside the rooms or now in a
	# doorway or on the delivery spot. (Market stalls come and go with the
	# train's stops: the next stop sets up its own.)
	var fixtures := w.all_of_kind(&"fixture")
	fixtures.sort_custom(func(a, b): return a.net_id < b.net_id)
	var taken := {}
	var homeless: Array = []
	for f in fixtures:
		var fx := f as Fixture
		if fx == null or fx.lifted or fx.def == null:
			continue
		if fx.def_id == &"market_stall":
			if g.fixture_at(fx.cell) == fx:
				g.vacate(fx)
			w.despawn(fx)
		elif taken.has(fx.cell) or not g.can_place(fx.cell, fx.def, fx):
			homeless.push_back(fx)
		else:
			taken[fx.cell] = true
	for fx in homeless:
		if g.fixture_at(fx.cell) == fx:
			g.vacate(fx)
		_rehouse(w, fx, taken, report)
	# Then anything nobody can get to any more (walled in by the old plan's
	# furniture): moved to the nearest spot that can be reached.
	for pass_i in 3:
		var stranded: Array = []
		for f in w.all_of_kind(&"fixture"):
			var fx := f as Fixture
			if fx and not fx.lifted and fx.def_id != &"market_stall" and not _usable(w, fx.cell, fx.cell):
				stranded.push_back(fx)
		if stranded.is_empty():
			break
		for fx in stranded:
			taken.erase(fx.cell)
			if g.fixture_at(fx.cell) == fx:
				g.vacate(fx)
			if _usable(w, fx.cell, fx.cell):
				g.occupy(fx)   # freed up by an earlier move
				taken[fx.cell] = true
				continue
			_rehouse(w, fx, taken, report)
	# Loose things outside the building go to the delivery spot.
	for it in w.loose_items():
		var item := it as Item
		if item and not g.is_inside(GameConst.world_to_cell(item.global_position)):
			item.place_on_floor(w.deliveries._free_dock_spot())
			report["items"] += 1
	if _refund > 0.0:
		w.economy.earn(_refund, "Building work refunded")
	w.customers.mark_tables_dirty()
	var parts := ["%s has a new floor plan: your restaurant has moved in" % w.location.display_name]
	if report["moved"] > 0:
		parts.push_back("%d pieces of equipment found new spots" % report["moved"])
	if report["packed"] > 0:
		parts.push_back("%d are boxed up at the delivery spot" % report["packed"])
	if _refund > 0.0:
		parts.push_back("%s refunded for %s" % [GameConst.money(_refund), ", ".join(_dropped)])
	Events.notify(". ".join(parts) + ".", &"big", Pal.UI_WARN)
	_refund = 0.0
	return report


## Puts `fx` (already off the grid) somewhere valid and reachable, or boxes it.
static func _rehouse(w: GameWorld, fx: Fixture, taken: Dictionary, report: Dictionary) -> void:
	var to := _find_spot(w, fx, taken, true)
	if to.x <= -99999:
		to = _find_spot(w, fx, taken, false)
	if to.x > -99999:
		fx.place_at(to, fx.rot)
		w.grid.occupy(fx)
		fx.mark_dirty()
		taken[to] = true
		report["moved"] += 1
	else:
		_pack(w, fx)
		report["packed"] += 1


## Someone can stand next to cell `c` (beside it, or diagonally with no wall
## in the way) and get there from where staff come in. `self_cell` is
## ignored as a standing spot (the fixture itself will be there).
static func _usable(w: GameWorld, c: Vector2i, self_cell: Vector2i) -> bool:
	var g := w.grid
	var from := g.street_point("staff_spawn")
	for d in [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT, Vector2i(1, 1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(-1, -1)]:
		var n: Vector2i = c + d
		if n == self_cell or not g.walkable(n) or g.line_crosses_wall(GameConst.cell_center(c), GameConst.cell_center(n)):
			continue
		if g.nav.reachable(from, n):
			return true
	return false


## Tables belong in a dining area; kitchen kit on the staff side.
static func _right_room(g: RestaurantGrid, f: Fixture, c: Vector2i) -> bool:
	if f.get_component("SeatingTable") or f.def.category == "decor" or f.def_id == &"waiting_bench":
		return g.is_customer_area(c)
	if f.def_id in [&"open_sign", &"register", &"menu_board"]:
		return g.is_building(c)
	return g.is_inside(c) and not g.is_customer_area(c) or (g.room_type_at(c) != null and g.room_type_at(c).outdoor and f.def.allowed_outdoors)


## The nearest free cell of the right kind that someone can reach.
static func _find_spot(w: GameWorld, f: Fixture, taken: Dictionary, picky: bool) -> Vector2i:
	var g := w.grid
	var cands: Array = []
	for r in g.rooms:
		var rect: Rect2i = r["rect"]
		for x in range(rect.position.x, rect.end.x):
			for z in range(rect.position.y, rect.end.y):
				var c := Vector2i(x, z)
				if taken.has(c) or (picky and not _right_room(g, f, c)) or not w.build.can_place_at(c, f.def, f):
					continue
				cands.push_back([Vector2(c - f.cell).length_squared(), c])
	cands.sort_custom(func(a, b): return a[0] < b[0])
	for e in cands:
		if _usable(w, e[1], e[1]) and not _blocks_neighbours(w, f, e[1]):
			return e[1]
	return Vector2i(-99999, 0)


## Would standing `f` on `c` cut anything next to it off?
static func _blocks_neighbours(w: GameWorld, f: Fixture, c: Vector2i) -> bool:
	var g := w.grid
	var near: Array = []
	for dx in range(-1, 2):
		for dz in range(-1, 2):
			var o := g.fixture_at(c + Vector2i(dx, dz))
			if o and o != f and not o.lifted and _usable(w, o.cell, o.cell):
				near.push_back(o)
	if near.is_empty():
		return false
	var old_cell := f.cell
	f.cell = c
	g.occupy(f)
	var bad := false
	for o in near:
		if not _usable(w, o.cell, o.cell):
			bad = true
			break
	g.vacate(f)
	f.cell = old_cell
	return bad


## No room left for it: back into its box at the delivery spot.
static func _pack(w: GameWorld, f: Fixture) -> void:
	for it in w.items_in_world():
		var item := it as Item
		if item and item.holder() == f:
			item.place_on_floor(w.deliveries._free_dock_spot())
	var id := f.def_id
	if w.grid.fixture_at(f.cell) == f:
		w.grid.vacate(f)
	w.despawn(f)
	w.spawn_package(id, {"floor": [0.0, 0.0, 0.0, 0.0]}).place_on_floor(w.deliveries._free_dock_spot())
