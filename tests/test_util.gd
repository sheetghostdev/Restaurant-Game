extends RefCounted
## Layout queries shared by the tests that need a particular bit of floor:
## "the kitchen", "a free block of floor in the storeroom", "the wall between
## two rooms", "the doorway between two rooms". They read the LIVE grid, so a
## new floor plan moves the tests with it instead of breaking them.
## Use: const TU := preload("res://tests/test_util.gd")


## The rectangle (in cells) of the room whose layout id is `id`; an empty
## Rect2i if the place has no such room.
static func room_rect(g: RestaurantGrid, id: StringName) -> Rect2i:
	var i := g.room_by_id(id)
	return g.rooms[i]["rect"] if i >= 0 else Rect2i()


## The layout id of the room a world position is in ("" outside every room).
static func room_id_at(g: RestaurantGrid, pos: Vector3) -> String:
	return String(g.room_at(GameConst.world_to_cell(pos)).get("id", ""))


## A cell of building floor with nothing standing on it.
static func is_free(g: RestaurantGrid, c: Vector2i) -> bool:
	return g.is_building(c) and g.walkable(c) and g.fixture_at(c) == null


## The first block of free floor `size` cells big (x, z) inside the room `id`
## (scanning along x, then z), or an empty Rect2i. `edge_margin` keeps the
## block that many cells away from the room's own edge.
static func free_block(g: RestaurantGrid, id: StringName, size: Vector2i, edge_margin := 0) -> Rect2i:
	var r := room_rect(g, id)
	var ri := g.room_by_id(id)
	if ri < 0:
		return Rect2i()
	for z in range(r.position.y + edge_margin, r.end.y - size.y - edge_margin + 1):
		for x in range(r.position.x + edge_margin, r.end.x - size.x - edge_margin + 1):
			var ok := true
			for dz in size.y:
				for dx in size.x:
					var c := Vector2i(x + dx, z + dz)
					if g.room_index(c) != ri or not is_free(g, c):
						ok = false
			if ok:
				return Rect2i(x, z, size.x, size.y)
	return Rect2i()


## The first block of free floor of that size in any of the rooms listed.
static func free_block_in(g: RestaurantGrid, ids: Array, size: Vector2i) -> Rect2i:
	for id in ids:
		var b := free_block(g, id, size)
		if b.size != Vector2i.ZERO:
			return b
	return Rect2i()


const SIDES: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]


## Every pair [cell in room a, cell in room b] of neighbours with a plain wall
## between them (no doorway, hatch or not): the places a wall is shared.
static func wall_pairs(g: RestaurantGrid, a: StringName, b: StringName) -> Array:
	var out := []
	var ra := room_rect(g, a)
	for x in range(ra.position.x, ra.end.x):
		for z in range(ra.position.y, ra.end.y):
			var ca := Vector2i(x, z)
			if g.room_at(ca).get("id", &"") != a:
				continue
			for d in SIDES:
				var cb: Vector2i = ca + d
				if g.room_at(cb).get("id", &"") == b and g.opening_type(ca, cb) == "" and g.wall_between(ca, cb):
					out.push_back([ca, cb])
	return out


## Every doorway [cell in room a, cell in room b] between two rooms.
static func doorways(g: RestaurantGrid, a: StringName, b: StringName) -> Array:
	var out := []
	var ra := room_rect(g, a)
	for x in range(ra.position.x, ra.end.x):
		for z in range(ra.position.y, ra.end.y):
			var ca := Vector2i(x, z)
			if g.room_at(ca).get("id", &"") != a:
				continue
			for d in SIDES:
				var cb: Vector2i = ca + d
				if g.room_at(cb).get("id", &"") == b and g.opening_type(ca, cb) != "":
					out.push_back([ca, cb])
	return out


## The world point in the middle of the edge between two neighbouring cells.
static func edge_mid(a: Vector2i, b: Vector2i) -> Vector3:
	return (GameConst.cell_center(a) + GameConst.cell_center(b)) * 0.5


## Wall edges [inside cell, outside cell] along the room's boundary where the
## outside is not another room: the plain outer wall.
static func outer_wall_pairs(g: RestaurantGrid, id: StringName) -> Array:
	var out := []
	var r := room_rect(g, id)
	for x in range(r.position.x, r.end.x):
		for z in range(r.position.y, r.end.y):
			var ca := Vector2i(x, z)
			if g.room_at(ca).get("id", &"") != id:
				continue
			for d in SIDES:
				var cb: Vector2i = ca + d
				if g.room_index(cb) < 0 and g.opening_type(ca, cb) == "" and g.wall_between(ca, cb):
					out.push_back([ca, cb])
	return out


## The longest straight run of cells along row `z` (x from..to inclusive) that
## are all blocking fixtures with free floor in front of them (towards -z), as
## [first x, last x]; [] if none. This is "the counter row" the player can
## slide along.
static func counter_run(g: RestaurantGrid, id: StringName, z: int) -> Array:
	var r := room_rect(g, id)
	var best := []
	var start := -1
	for x in range(r.position.x, r.end.x + 1):
		var c := Vector2i(x, z)
		var f := g.fixture_at(c) if x < r.end.x else null
		var ok := f != null and f.def.blocks_movement and is_free(g, c + Vector2i(0, -1))
		if ok and start < 0:
			start = x
		elif not ok and start >= 0:
			if best.is_empty() or (x - 1 - start) > (best[1] - best[0]):
				best = [start, x - 1]
			start = -1
	return best
