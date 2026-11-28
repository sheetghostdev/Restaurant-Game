extends RefCounted
## Layout helpers for the serving parts (package A3), shared by
## tests/net_serving_test and the `serving` screenshot scenario: a serving
## lane past a table, the way back to the racks, a seated guest, and the
## kitchen stand-in that makes each open ticket's dish. They read the LIVE
## grid (see tests/test_util.gd), so a new floor plan moves them too.
## Use: const SL := preload("res://tests/serving_layout.gd")

const TU := preload("res://tests/test_util.gd")
const DIRS: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]


static func tables(w: GameWorld) -> Array:
	var out := []
	for f in w.grid.all_fixtures():
		if f.get_component("SeatingTable") and not f.lifted:
			out.push_back(f)
	out.sort_custom(func(a, b): return a.cell.y < b.cell.y or (a.cell.y == b.cell.y and a.cell.x < b.cell.x))
	return out


static func is_chair(w: GameWorld, c: Vector2i) -> bool:
	for t in tables(w):
		var st := t.get_component("SeatingTable") as SeatingTable
		for side in st.seated_sides():
			if t.cell + SeatingTable.SIDES[side] == c:
				return true
	return false


static func dining(w: GameWorld, c: Vector2i) -> bool:
	return w.grid.is_customer_area(c) and TU.is_free(w.grid, c)


## [kitchen stand-in, belt, belt] in a straight line (dir f) with a seated
## chair touching the last cell: {"cells", "f", "table", "side"} or {}.
static func find_lane(w: GameWorld, skip_tables: Array = []) -> Dictionary:
	var conv := Content.fixture(&"dining_belt")
	for t in tables(w):
		if skip_tables.has(t):
			continue
		var st := t.get_component("SeatingTable") as SeatingTable
		for side in st.seated_sides():
			var chair: Vector2i = t.cell + SeatingTable.SIDES[side]
			for d in DIRS:
				var b: Vector2i = chair + d
				if b == t.cell or not dining(w, b) or w.grid.wall_between(chair, b):
					continue
				for f in [Vector2i(d.y, d.x), Vector2i(-d.y, -d.x)]:
					var cells: Array[Vector2i] = [b - f * 2, b - f, b]
					var ok := true
					for k in cells.size():
						var c := cells[k]
						if not TU.is_free(w.grid, c) or Serving.placement_refusal(w, c, conv) != "":
							ok = false
						elif k > 0 and w.grid.wall_between(cells[k - 1], c):
							ok = false
						elif c != b and is_chair(w, c):
							ok = false
					if ok:
						return {"cells": cells, "f": f, "table": t, "side": side}
	return {}


## A straight run of `n` free cells inside one of `rooms`, with free floor
## behind and beside its first cell (the one nearest `near`, if given).
static func find_row(w: GameWorld, rooms: Array, n: int, def_id := &"conveyor", near := Vector2i(-99999, -99999)) -> Dictionary:
	var fd := Content.fixture(def_id)
	var best := {}
	var best_d := INF
	for id in rooms:
		var r := TU.room_rect(w.grid, id)
		var ri := w.grid.room_by_id(id)
		for z in range(r.position.y + 1, r.end.y - 1):
			for x in range(r.position.x + 1, r.end.x - 1):
				for f in DIRS:
					var cells: Array[Vector2i] = []
					var ok := true
					for k in n:
						var c := Vector2i(x, z) + f * k
						if w.grid.room_index(c) != ri or not TU.is_free(w.grid, c) or (k > 0 and w.grid.wall_between(c - f, c)):
							ok = false
							break
						if fd and Serving.placement_refusal(w, c, fd) != "":
							ok = false
							break
						cells.push_back(c)
					if ok and not (TU.is_free(w.grid, cells[0] - f) and TU.is_free(w.grid, cells[0] + Vector2i(f.y, -f.x))):
						ok = false
					if not ok:
						continue
					if near.x <= -99999:
						return {"cells": cells, "f": f}
					var d := Vector2(cells[n / 2] - near).length()
					if d < best_d:
						best_d = d
						best = {"cells": cells, "f": f}
	return best


## Kitchen-side rooms (back of house, not cold), the kitchen first.
static func kitchen_rooms(w: GameWorld) -> Array:
	var out := [&"kitchen"]
	for r in w.grid.rooms:
		var rt := w.grid.room_type_at(Rect2i(r["rect"]).position)
		if rt and rt.staff_only and not rt.cold and not out.has(r["id"]):
			out.push_back(r["id"])
	return out


static func spawn(w: GameWorld, id: StringName, cell: Vector2i, rot: int) -> Fixture:
	var old := w.grid.fixture_at(cell)
	if old:
		w.despawn(old)
	return w.spawn_fixture(id, cell, rot)


## The stand-in and two dining belts along a lane.
static func build_lane(w: GameWorld, lane: Dictionary, kitchen := &"buffer_shelf") -> Dictionary:
	var f: Vector2i = lane["f"]
	var cells: Array = lane["cells"]
	var rot := GameConst.rot_from_dir(f)
	var src := spawn(w, kitchen, cells[0], rot)
	var b1 := spawn(w, &"dining_belt", cells[1], rot)
	var b2 := spawn(w, &"dining_belt", cells[2], rot)
	w.customers.mark_tables_dirty()
	return {"src": src, "belts": [b1, b2]}


## Dish drop, belt, dishwasher, belt, plate rack in a row in the kitchen.
static func build_return(w: GameWorld, near := Vector2i(-99999, -99999)) -> Dictionary:
	var row := find_row(w, kitchen_rooms(w), 5, &"conveyor", near)
	if row.is_empty():
		return {}
	var c: Array = row["cells"]
	var rot := GameConst.rot_from_dir(row["f"])
	var out := {
		"drop": spawn(w, &"dish_drop", c[0], rot),
		"belt1": spawn(w, &"conveyor", c[1], rot),
		"washer": spawn(w, &"dishwasher", c[2], rot),
		"belt2": spawn(w, &"conveyor", c[3], rot),
		"rack": spawn(w, &"plate_rack", c[4], rot),
	}
	((out["rack"] as Fixture).get_component("DishRack") as DishRack).count = 0
	return out


## One guest seated straight away at `table` on `side`.
static func seat_guest(w: GameWorld, table: Fixture, side: int, arch := &"regular_folks") -> CustomerGroup:
	var fd := w.grid.front_door
	var g := w.customers.spawn_group(Content.archetype(arch), true, Vector2i(fd.x, fd.y), 1)
	var ts: Array = [table]
	for c in w.customers.clusters():
		if c["tables"].has(table):
			ts = c["tables"]
	for t in ts:
		w.customers._reserved[t] = g
	g.seat_at(ts, [{"table": table, "side": side}])
	for m in g.members:
		m.path.clear()
		g._member_seated(m, table, side)
	g._timer = 0.05
	return g


static func perfect_ck(id: StringName) -> float:
	var pr := Content.item(id).cook_profile
	return (pr.stage_ends[pr.perfect_stage - 1] + pr.stage_ends[pr.perfect_stage]) * 0.5


static func dish(w: GameWorld, rid: StringName, extras: Array = []) -> DishItem:
	var r := Content.recipe(rid)
	var contents := []
	for id in r.required + extras:
		var d := Content.item(id)
		contents.push_back({"id": String(id), "ck": perfect_ck(id) if d.cook_profile else 0.0})
	return w.spawn_item(&"dishware", {"p": 0 if r.container == "mug" else 1, "m": 1 if r.container == "mug" else 0, "c": contents}) as DishItem


## The kitchen stand-in: each open ticket's dish, made perfectly onto a free
## spot of `src`, with a clean plate taken off a rack (none left: it waits).
static func cook_tickets(w: GameWorld, src: Fixture, made: Dictionary) -> int:
	var n := 0
	for o in w.orders.orders:
		if made.has(o["id"]):
			continue
		var free: ItemSlot = null
		for s in src.slots:
			if s.item == null:
				free = s
				break
		if free == null:
			break
		var r := Content.recipe(o["recipe"])
		var rack: DishRack = null
		for f in w.grid.all_fixtures():
			var rr := f.get_component("DishRack") as DishRack
			if rr and rr.kind == r.container and rr.count > 0 and not f.lifted:
				rack = rr
				break
		if rack == null:
			break
		rack.count -= 1
		rack.fixture.mark_dirty()
		made[o["id"]] = true
		free.put(dish(w, o["recipe"], o.get("extras", [])))
		n += 1
	return n


## The straight run of `n` free dining cells (no chairs on it) that passes
## the most chairs, every cell buildable: {"cells", "f", "chairs": [{table,
## side, k}]} or {}.
static func find_run(w: GameWorld, n: int) -> Dictionary:
	var conv := Content.fixture(&"dining_belt")
	var best := {}
	var best_n := 0
	var bounds := w.grid.building_bounds()
	for z in range(bounds.position.y, bounds.end.y):
		for x in range(bounds.position.x, bounds.end.x):
			for f in DIRS:
				var cells: Array[Vector2i] = []
				var ok := true
				for k in n:
					var c := Vector2i(x, z) + f * k
					if not dining(w, c) or is_chair(w, c) or (k > 0 and w.grid.wall_between(c - f, c)) or Serving.placement_refusal(w, c, conv) != "":
						ok = false
						break
					cells.push_back(c)
				if not ok:
					continue
				var chairs := []
				var used := {}
				for k in cells.size():
					for t in tables(w):
						var st := t.get_component("SeatingTable") as SeatingTable
						for side in st.seated_sides():
							var chair: Vector2i = t.cell + SeatingTable.SIDES[side]
							if used.has(chair):
								continue
							if absi(chair.x - cells[k].x) + absi(chair.y - cells[k].y) == 1 and not w.grid.wall_between(chair, cells[k]):
								used[chair] = true
								chairs.push_back({"table": t, "side": side, "k": k})
				if chairs.size() > best_n:
					best_n = chairs.size()
					best = {"cells": cells, "f": f, "chairs": chairs}
	return best
