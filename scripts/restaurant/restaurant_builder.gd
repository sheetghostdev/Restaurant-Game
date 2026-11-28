class_name RestaurantBuilder
extends Node3D
## Turns RestaurantGrid data into a miniature cutaway building: a display
## plinth, street, floors per room style, walls cut open toward the camera,
## windows, door frames, interior lights and street props.
##
## Walls running along X whose south side faces the camera are built low
## (cut) so interiors stay readable; back walls and side walls are full height
## with a dark "section cut" cap, like an architectural model.

const WALL_T := 0.2
const WALL_TALL := 2.5
const WALL_LOW := 0.5
const FLOOR_Y := 0.0
const GROUND_Y := -0.04

var grid: RestaurantGrid
var _static: Node3D
var _body: StaticBody3D
var _lights: Node3D
var _doors: Node3D
var _props: Node3D
var room_lights: Array[OmniLight3D] = []
var power_dim := 0.0          ## 1 = power cut (interior lights flicker low)
## 1 = lights out (a train tunnel); the place's hazards set it (see set_dark).
var dark := 0.0
var _last_light := Vector3(-1, -1, -1)
var window_glass: Array[MeshInstance3D] = []
var swing_doors: Array[Node3D] = []
var _layout_props: Array = []
var _ground_rects: Array = []
var _facade := Pal.FACADE
var _window_step := 3
var _space := false
## Height of the grass and street. The train sits up on its wheels: its
## track bed is lower than the floor (the platform is raised to the doors).
var ground_y := GROUND_Y
## The display plinth under the lot and the lot's own grass. Surroundings
## turn them off where the world carries on past the lot (V2).
var plinth := true
var lot_grass := true
var sign_text := "DINER"           ## Big word on the pole sign (the restaurant type).
var sliding_doors: Array[SlidingDoor] = []
## Sunlight through each back-wall window: [wall centre, along_x, into the room].
var _window_spots: Array = []
## Soft additive pools of light on the floor (V2): sun through the windows,
## under the room lamps, and under the street lamps.
var _pool_window: ShaderMaterial
var _pool_lamp: ShaderMaterial
var _pool_street: ShaderMaterial
var _lamp_ranges: Array[float] = []
var _hatches: Node3D
var _daylight := 0.0


func setup(g: RestaurantGrid, layout: Dictionary) -> void:
	grid = g
	_layout_props = layout.get("props", [])
	_ground_rects = layout.get("ground", [])
	_facade = Color(layout["facade"]) if layout.has("facade") else Pal.FACADE
	_window_step = int(layout.get("window_step", 3))
	_space = layout.get("ground_style", "") == "space"
	ground_y = float(layout.get("ground_y", GROUND_Y))


func rebuild() -> void:
	for c in get_children():
		remove_child(c)
		c.queue_free()
	room_lights.clear()
	_lamp_ranges.clear()
	_window_spots.clear()
	window_glass.clear()
	swing_doors.clear()
	sliding_doors.clear()
	_static = Node3D.new()
	_static.name = "Static"
	add_child(_static)
	_body = StaticBody3D.new()
	_body.name = "WallCollision"
	_body.collision_layer = GameConst.L_WORLD
	_body.collision_mask = 0
	add_child(_body)
	_lights = Node3D.new()
	_lights.name = "RoomLights"
	add_child(_lights)
	_doors = Node3D.new()
	_doors.name = "Doors"
	add_child(_doors)
	_props = Node3D.new()
	_props.name = "Props"
	add_child(_props)
	_build_plinth_and_ground()
	_build_floors()
	_build_walls()
	_build_lights()
	_build_props()
	_build_bounds()
	_build_pools()
	_build_hatches()


func _mi(mesh: Mesh, parent: Node3D = null, cast_shadows := true) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if cast_shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	(parent if parent else _static).add_child(mi)
	return mi


# -----------------------------------------------------------------------------
# Plinth, ground and street
# -----------------------------------------------------------------------------

func _build_plinth_and_ground() -> void:
	if _space:
		_build_hull()
		return
	var b := MeshBuilder.new()
	b.ao_strength = 0.0
	b.contact_shade = 0.0
	var lot := grid.lot
	var margin := 0.6
	var x0 := lot.position.x - margin
	var z0 := lot.position.y - margin
	var x1 := lot.end.x + margin
	var z1 := lot.end.y + margin
	var cx := (x0 + x1) * 0.5
	var cz := (z0 + z1) * 0.5
	# Display plinth: dark wood with a lighter trim line, like a model base.
	var dy := ground_y - GROUND_Y
	b.surface = MeshBuilder.Surf.WOOD
	if plinth:
		b.box(Vector3(cx, -0.45 + dy, cz), Vector3(x1 - x0, 0.8, z1 - z0), Pal.PLINTH, 0.06)
		b.box(Vector3(cx, -0.12 + dy, cz), Vector3(x1 - x0 + 0.04, 0.05, z1 - z0 + 0.04), Pal.PLINTH.lightened(0.25), 0.015)
	# Ground (grass) top
	b.outdoor = true
	b.surface = MeshBuilder.Surf.GRASS
	var lc := Rect2(lot).get_center()
	if lot_grass:
		b.box(Vector3(lc.x, ground_y - 0.05, lc.y), Vector3(lot.size.x, 0.1, lot.size.y), Pal.GRASS, 0.02)
	# Ground details from the layout (sidewalks, roads, lots). Each layer sits
	# ON the grass at its own height (_layer) so no two surfaces of different
	# colour ever share a plane: coplanar faces flicker (z-fighting).
	var rng := RandomNumberGenerator.new()
	rng.seed = 1234
	for g in _ground_rects:
		var r: Array = g["rect"]
		var rect := Rect2(r[0], r[1], r[2], r[3])
		match String(g["type"]):
			"sidewalk":
				b.surface = MeshBuilder.Surf.STONE
				for x in range(int(rect.position.x), int(rect.end.x)):
					for z in range(int(rect.position.y), int(rect.end.y)):
						var c := Pal.SIDEWALK.darkened(rng.randf() * 0.04)
						b.box(Vector3(x + 0.5, ground_y + 0.01, z + 0.5), Vector3(0.96, 0.06, 0.96), c, 0.015)
			"road":
				b.surface = MeshBuilder.Surf.ASPHALT
				_layer(b, rect, 0.008, Pal.ASPHALT)
				b.surface = MeshBuilder.Surf.PAINT
				if rect.size.x > rect.size.y:
					var mid := rect.get_center().y
					var x := rect.position.x + 0.5
					while x < rect.end.x - 0.5:
						_layer(b, Rect2(x, mid - 0.06, 0.8, 0.12), 0.014, Pal.ROAD_LINE)
						x += 1.8
					b.surface = MeshBuilder.Surf.STONE
					b.box(Vector3(rect.get_center().x, ground_y + 0.0, rect.position.y + 0.06), Vector3(rect.size.x - 0.02, 0.08, 0.12), Pal.CURB)
				else:
					var midx := rect.get_center().x
					var z := rect.position.y + 0.5
					while z < rect.end.y - 0.5:
						_layer(b, Rect2(midx - 0.06, z, 0.12, 0.8), 0.014, Pal.ROAD_LINE)
						z += 1.8
			"asphalt":
				b.surface = MeshBuilder.Surf.ASPHALT
				_layer(b, rect, 0.008, Pal.ASPHALT.lightened(0.06))
			"dirt":
				b.surface = MeshBuilder.Surf.STONE
				_layer(b, rect, 0.005, Pal.DIRT)
			"ballast":
				# Railway gravel: speckled stones on a grey bed.
				b.surface = MeshBuilder.Surf.STONE
				_layer(b, rect, 0.012, Color("8d877c"))
				for x in range(int(rect.position.x), int(rect.end.x)):
					for z in range(int(rect.position.y), int(rect.end.y)):
						for k in 3:
							var sp := Vector3(x + rng.randf(), ground_y + 0.012, z + rng.randf())
							b.block(sp, Vector3(0.12, 0.012, 0.1), Color("a29b8e").darkened(rng.randf() * 0.2))
			"hull":
				b.surface = MeshBuilder.Surf.METAL
				_layer(b, rect, 0.01, Color("4a5260"))
			"parking":
				b.surface = MeshBuilder.Surf.ASPHALT
				_layer(b, rect, 0.008, Pal.ASPHALT.lightened(0.04))
				b.surface = MeshBuilder.Surf.PAINT
				var px := rect.position.x
				while px <= rect.end.x:
					_layer(b, Rect2(px - 0.04, rect.position.y + 0.2, 0.08, rect.size.y - 0.4), 0.014, Pal.ROAD_LINE)
					px += 2.5
	_mi(b.commit(Models.mat_main()), _static, false)


## Space stations float: no plinth or grass, just the hull under each room,
## with a lit trim line and some machinery hanging underneath.
func _build_hull() -> void:
	var b := MeshBuilder.new()
	b.ao_strength = 0.0
	b.surface = MeshBuilder.Surf.METAL
	var trim := MeshBuilder.new()
	for room in grid.rooms:
		var r: Rect2 = Rect2(room["rect"]).grow(0.12)
		var c := r.get_center()
		b.box(Vector3(c.x, -0.42, c.y), Vector3(r.size.x, 0.6, r.size.y), Color("5d6675"), 0.05)
		b.box(Vector3(c.x, -0.85, c.y), Vector3(r.size.x - 0.6, 0.3, r.size.y - 0.6), Color("454c58"), 0.05)
		trim.box(Vector3(c.x, -0.3, r.end.y + 0.005), Vector3(r.size.x - 0.2, 0.05, 0.02), Color("6fd3e0"))
	_mi(b.commit(Models.mat_main()), _static)
	var gm := _mi(trim.commit(Models.mat_emissive(Color("6fd3e0"), 1.6)), _static, false)
	gm.name = "HullTrim"


## A flat slab lying on the grass whose top is `top` above it. Slabs are inset
## 1 cm from the lot edge so their sides never share a plane with the grass.
func _layer(b: MeshBuilder, rect: Rect2, top: float, col: Color) -> void:
	var lot := Rect2(grid.lot.position, grid.lot.size).grow(-0.01)
	var r := rect.intersection(lot)
	if r.size.x <= 0.0 or r.size.y <= 0.0:
		return
	b.block(Vector3(r.get_center().x, ground_y, r.get_center().y), Vector3(r.size.x, top, r.size.y), col)


# -----------------------------------------------------------------------------
# Floors
# -----------------------------------------------------------------------------

func _build_floors() -> void:
	var b := MeshBuilder.new()
	b.ao_strength = 0.0
	b.contact_shade = 0.0
	var rng := RandomNumberGenerator.new()
	for room in grid.rooms:
		var rt: RoomTypeDef = Content.room_type(room["type"])
		if rt == null:
			continue
		var rect: Rect2i = room["rect"]
		rng.seed = hash(room["id"])
		# Grout / base slab under the tiles
		# (Rect2i.get_center() rounds to whole cells: use the exact float centre,
		# or slabs of odd-sized rooms slide half a cell under their neighbours.)
		if rt.floor_style == "none":
			continue   # drawn by the theme (the train's sliding platform)
		var rc := Rect2(rect).get_center()
		b.surface = MeshBuilder.Surf.STONE
		b.outdoor = rt.outdoor
		b.box(Vector3(rc.x, FLOOR_Y - 0.06, rc.y), Vector3(rect.size.x, 0.1, rect.size.y), rt.floor_b.darkened(0.25))
		b.surface = FLOOR_SURF.get(rt.floor_style, MeshBuilder.Surf.STONE)
		for x in range(rect.position.x, rect.end.x):
			for z in range(rect.position.y, rect.end.y):
				_floor_cell(b, rt, Vector2i(x, z), rng)
		if rt.floor_style == "loading":
			# Hazard edge along the building side
			for z in range(rect.position.y, rect.end.y):
				for k in 2:
					var col := Pal.HAZARD if (z + k) % 2 == 0 else Pal.CHARCOAL
					b.box(Vector3(rect.position.x + 0.1, FLOOR_Y + 0.002, z + 0.25 + k * 0.5), Vector3(0.16, 0.012, 0.48), col)
	# Delivery pads
	b.surface = MeshBuilder.Surf.PAINT
	b.outdoor = true
	for c in grid.delivery_zone:
		b.block(Vector3(c.x + 0.5, FLOOR_Y, c.y + 0.5), Vector3(0.9, 0.007, 0.9), Pal.HAZARD.darkened(0.05))
		b.block(Vector3(c.x + 0.5, FLOOR_Y, c.y + 0.5), Vector3(0.76, 0.014, 0.76), Pal.CONCRETE)
	_mi(b.commit(Models.mat_main()), _static, false)


## What each floor style is made of, for the shader's surface detail.
const FLOOR_SURF := {
	"tile_checker": MeshBuilder.Surf.TILE, "cold_tile": MeshBuilder.Surf.TILE, "planks": MeshBuilder.Surf.WOOD,
	"concrete": MeshBuilder.Surf.STONE, "patio": MeshBuilder.Surf.STONE, "loading": MeshBuilder.Surf.STONE,
	"carpet": MeshBuilder.Surf.CARPET, "deck": MeshBuilder.Surf.METAL, "grate": MeshBuilder.Surf.METAL,
}


func _floor_cell(b: MeshBuilder, rt: RoomTypeDef, c: Vector2i, rng: RandomNumberGenerator) -> void:
	var x := float(c.x)
	var z := float(c.y)
	# Some rooms lay their floor their own way, so each place reads differently.
	match rt.id:
		&"dining_car":
			_parquet(b, rt, c, rng)
			return
		&"galley":
			for i in 4:
				for j in 4:
					var col0 := rt.floor_a if (c.x * 4 + i + c.y * 4 + j) % 2 == 0 else rt.floor_b
					b.box(Vector3(x + 0.125 + i * 0.25, FLOOR_Y - 0.01, z + 0.125 + j * 0.25), Vector3(0.235, 0.02, 0.235), col0.darkened(rng.randf() * 0.03), 0.004)
			return
		&"space_galley":
			_deck_panel(b, rt, c, rng, true)
			return
	match rt.floor_style:
		"tile_checker":
			for i in 2:
				for j in 2:
					var col := rt.floor_a if (c.x * 2 + i + c.y * 2 + j) % 2 == 0 else rt.floor_b
					col = col.darkened(rng.randf() * 0.045)
					b.box(Vector3(x + 0.25 + i * 0.5, FLOOR_Y - 0.01, z + 0.25 + j * 0.5), Vector3(0.48, 0.02, 0.48), col, 0.006)
		"planks":
			# Boards of different lengths: each row breaks at its own place in
			# the cell, so the joints stagger instead of lining up in a grid.
			for k in 4:
				var row := c.y * 4 + k
				var cut := 0.2 + fposmod(row * 0.37, 0.6)
				for part in 2:
					var x0 := 0.0 if part == 0 else cut
					var x1 := cut if part == 0 else 1.0
					var shade := [Pal.PLANK_A, Pal.PLANK_B, Pal.PLANK_C][(row * 7 + c.x * 3 + part * 2) % 3] as Color
					shade = shade.lerp(rt.floor_a, 0.35).darkened(rng.randf() * 0.07)
					b.box(Vector3(x + (x0 + x1) * 0.5, FLOOR_Y - 0.01, z + 0.125 + k * 0.25), Vector3(x1 - x0 - 0.008, 0.02, 0.235), shade, 0.006)
		"concrete":
			var col2 := rt.floor_a.darkened(rng.randf() * 0.05)
			b.box(Vector3(x + 0.5, FLOOR_Y - 0.01, z + 0.5), Vector3(0.985, 0.02, 0.985), col2, 0.004)
		"cold_tile":
			for i in 3:
				for j in 3:
					var col3 := rt.floor_a if (i + j) % 2 == 0 else rt.floor_b
					b.box(Vector3(x + 1.0 / 6.0 + i / 3.0, FLOOR_Y - 0.01, z + 1.0 / 6.0 + j / 3.0), Vector3(0.32, 0.02, 0.32), col3, 0.004)
		"patio":
			var col4 := rt.floor_a.lerp(rt.floor_b, rng.randf())
			b.box(Vector3(x + 0.5, FLOOR_Y - 0.01, z + 0.5), Vector3(0.94, 0.02, 0.94), col4, 0.02)
		"loading":
			var col5 := rt.floor_a.darkened(rng.randf() * 0.04)
			b.box(Vector3(x + 0.5, FLOOR_Y - 0.01, z + 0.5), Vector3(0.99, 0.02, 0.99), col5, 0.003)
		"carpet":
			# Woven carpet: one piece per cell with a faint diamond motif.
			b.box(Vector3(x + 0.5, FLOOR_Y - 0.01, z + 0.5), Vector3(1.0, 0.02, 1.0), rt.floor_a)
			b.block(Vector3(x + 0.5, FLOOR_Y, z + 0.5), Vector3(0.22, 0.006, 0.22), rt.floor_b)
		"deck":
			_deck_panel(b, rt, c, rng, false)
		"grate":
			b.box(Vector3(x + 0.5, FLOOR_Y - 0.01, z + 0.5), Vector3(0.98, 0.02, 0.98), rt.floor_b, 0.004)
			for k in 4:
				b.block(Vector3(x + 0.5, FLOOR_Y, z + 0.17 + k * 0.22), Vector3(0.9, 0.006, 0.06), rt.floor_a)
		_:
			b.box(Vector3(x + 0.5, FLOOR_Y - 0.01, z + 0.5), Vector3(0.98, 0.02, 0.98), rt.floor_a, 0.005)


## The dining car's parquet: in each half-metre square three slats lie one
## way, and the next square's lie across them (a basket weave).
func _parquet(b: MeshBuilder, rt: RoomTypeDef, c: Vector2i, rng: RandomNumberGenerator) -> void:
	for i in 2:
		for j in 2:
			var across := (c.x * 2 + i + c.y * 2 + j) % 2 == 0
			var o := Vector3(c.x + 0.25 + i * 0.5, FLOOR_Y - 0.01, c.y + 0.25 + j * 0.5)
			for k in 3:
				var off := (k - 1) * 0.1633
				var shade := rt.floor_a.lerp(rt.floor_b, rng.randf() * 0.8).darkened(rng.randf() * 0.05)
				var pos := o + (Vector3(0, 0, off) if across else Vector3(off, 0, 0))
				var size := Vector3(0.49, 0.02, 0.155) if across else Vector3(0.155, 0.02, 0.49)
				b.box(pos, size, shade, 0.005)


## Deck plating: a big plate per cell with an anti-slip tread, rivets at the
## corners and, in the station's galley, a lit guide strip every few cells.
func _deck_panel(b: MeshBuilder, rt: RoomTypeDef, c: Vector2i, rng: RandomNumberGenerator, galley: bool) -> void:
	var x := float(c.x)
	var z := float(c.y)
	var col6 := rt.floor_a.lerp(rt.floor_b, 0.15 if (c.x + c.y) % 2 == 0 else 0.0).darkened(rng.randf() * 0.03)
	b.box(Vector3(x + 0.5, FLOOR_Y - 0.01, z + 0.5), Vector3(0.97, 0.02, 0.97), col6, 0.01)
	var tread := col6.darkened(0.1)
	for i in 3:
		for j in 3:
			var p := Vector3(x + 0.27 + i * 0.23, FLOOR_Y, z + 0.27 + j * 0.23)
			b.block(p, Vector3(0.09, 0.005, 0.025) if (i + j) % 2 == 0 else Vector3(0.025, 0.005, 0.09), tread)
	for dx in [0.08, 0.92]:
		for dz in [0.08, 0.92]:
			b.block(Vector3(x + dx, FLOOR_Y, z + dz), Vector3(0.05, 0.006, 0.05), rt.floor_b.darkened(0.2))
	if galley and posmod(c.x, 4) == 0:
		b.block(Vector3(x + 0.03, FLOOR_Y, z + 0.5), Vector3(0.03, 0.006, 0.9), Color("7fd6e6"))


# -----------------------------------------------------------------------------
# Walls, windows, doors
# -----------------------------------------------------------------------------

func _wall_color_for(c: Vector2i) -> Color:
	var rt := grid.room_type_at(c)
	if rt == null or rt.outdoor:
		return _facade
	return rt.wall_color


func _build_walls() -> void:
	var b := MeshBuilder.new()
	b.ao_strength = 0.12
	b.contact_shade = 0.0
	b.fallback = MeshBuilder.Surf.PAINT
	var glass := MeshBuilder.new()
	var fence := MeshBuilder.new()
	fence.surface = MeshBuilder.Surf.PAINT
	fence.outdoor = true
	var done := {}
	var posts := {}   ## grid vertex -> height of the tallest wall meeting there
	for room in grid.rooms:
		var rect: Rect2i = room["rect"]
		for x in range(rect.position.x - 1, rect.end.x + 1):
			for z in range(rect.position.y - 1, rect.end.y + 1):
				var a := Vector2i(x, z)
				for d in [Vector2i(1, 0), Vector2i(0, 1)]:
					var n: Vector2i = a + d
					var key := RestaurantGrid.edge_key(a, n)
					if done.has(key):
						continue
					if grid.room_index(a) == grid.room_index(n):
						continue
					if grid.room_index(a) < 0 and grid.room_index(n) < 0:
						continue
					done[key] = true
					var opening := grid.opening_type(a, n)
					if opening != "":
						_door(b, a, n, opening)
						_note_posts(posts, a, n)
						continue
					if grid.fence_between(a, n):
						_fence_segment(fence, a, n)
					elif grid.wall_between(a, n):
						_wall_segment(b, glass, a, n)
						_note_posts(posts, a, n)
	for v in posts:
		_corner_post(b, v, posts[v])
	_mi(b.commit(Models.mat_main()), _static)
	if not fence.is_empty():
		_mi(fence.commit(Models.mat_main()), _static)
	if not glass.is_empty():
		var gm := _mi(glass.commit(Models.mat_emissive(Color("cfeaf2"), 0.25)), _static, false)
		window_glass.push_back(gm)


## Records the two grid vertices at the ends of the wall on edge a|n.
func _note_posts(posts: Dictionary, a: Vector2i, n: Vector2i) -> void:
	var h := WALL_LOW if _is_low(a, n) else WALL_TALL
	var ends: Array[Vector2i] = []
	if a.x == n.x:
		var z := maxi(a.y, n.y)
		ends = [Vector2i(a.x, z), Vector2i(a.x + 1, z)]
	else:
		var x := maxi(a.x, n.x)
		ends = [Vector2i(x, a.y), Vector2i(x, a.y + 1)]
	for v in ends:
		posts[v] = maxf(posts.get(v, 0.0), h)


## Fills the square where walls meet at grid vertex `v`. Wall pieces stop at
## these posts rather than overlapping: overlapping faces of different colours
## (cream inside, teal outside) flicker. One quarter per neighbouring cell, so
## each side shows that room's wall colour.
func _corner_post(b: MeshBuilder, v: Vector2i, h: float) -> void:
	var q := WALL_T * 0.5
	for dx in [-1, 0]:
		for dz in [-1, 0]:
			var cell: Vector2i = v + Vector2i(dx, dz)
			var base := Vector3(v.x + (dx + 0.5) * q, 0, v.y + (dz + 0.5) * q)
			b.block(base, Vector3(q, h, q), _wall_color_for(cell))
	b.block(Vector3(v.x, h, v.y), Vector3(WALL_T + 0.02, 0.045, WALL_T + 0.02), Pal.WALL_CAP, 0.012)


## True if this wall should be cut low so the camera can see past it.
func _is_low(a: Vector2i, n: Vector2i) -> bool:
	if a.y == n.y:
		# Wall runs along Z (side wall). Keep tall.
		return false
	# Wall runs along X. North cell = a (smaller z). Tall only if the north
	# side is outside the building (a back wall).
	var north := a if a.y < n.y else n
	return grid.room_index(north) >= 0 and _is_indoor(north)


func _is_indoor(c: Vector2i) -> bool:
	var rt := grid.room_type_at(c)
	return rt != null and not rt.outdoor


func _wall_segment(b: MeshBuilder, glass: MeshBuilder, a: Vector2i, n: Vector2i) -> void:
	var low := _is_low(a, n)
	var h := WALL_LOW if low else WALL_TALL
	var col_a := _wall_color_for(a)
	var col_n := _wall_color_for(n)
	var along_x := a.x == n.x   # edge between z and z+1 -> wall runs along X
	var center: Vector3
	var length := 1.0 - WALL_T   # between the corner posts
	if along_x:
		center = Vector3(a.x + 0.5, 0, maxi(a.y, n.y))
	else:
		center = Vector3(maxi(a.x, n.x), 0, a.y + 0.5)
	# Which side faces cell a?
	var side_a := Vector3(a.x + 0.5, 0, a.y + 0.5) - center
	side_a = Vector3(signf(side_a.x), 0, signf(side_a.z))
	var window := false
	# Windows only in back walls: side walls are seen nearly edge-on, where a
	# window's frame turns into thin flickering slivers.
	if not low and along_x and (grid.room_index(a) < 0 or grid.room_index(n) < 0):
		var inner := a if grid.room_index(a) >= 0 else n
		var rt := grid.room_type_at(inner)
		if rt and not rt.outdoor and rt.has_windows:
			var coord := inner.x if along_x else inner.y
			window = posmod(coord, _window_step) == 1 % _window_step
			if window:
				_window_spots.push_back([center, along_x, signf(float(inner.y) + 0.5 - center.z)])
	var half := Vector3(length if along_x else WALL_T * 0.5, h, WALL_T * 0.5 if along_x else length)
	var off := side_a * WALL_T * 0.25
	if window:
		_window_wall(b, glass, center, along_x, side_a, col_a, col_n)
	else:
		b.block(center + off, half, col_a, 0.0)
		b.block(center - off, half, col_n, 0.0)
		# Baseboards on interior faces
		for s in [1.0, -1.0]:
			var c: Vector3 = center + side_a * s * (WALL_T * 0.5 + 0.012)
			var inside_cell := a if s > 0.0 else n
			if _is_indoor(inside_cell) and h > 0.2:
				# Runs across the posts (it stands proud of the wall face).
				var bl := 1.0 + WALL_T - 0.02
				var bb := Vector3(bl if along_x else 0.03, 0.12, 0.03 if along_x else bl)
				b.block(c, bb, Pal.BASEBOARD, 0.006)
	# Section-cut cap (the posts carry their own)
	b.block(center + Vector3(0, h, 0), Vector3(length if along_x else WALL_T + 0.02, 0.045, WALL_T + 0.02 if along_x else length), Pal.WALL_CAP, 0.012)
	_add_wall_collider(center, Vector3(1.0 + WALL_T if along_x else WALL_T, h, WALL_T if along_x else 1.0 + WALL_T), low)


## A window in a back wall. Every piece is chunky (no sliver thinner than a
## few centimetres) and pieces only meet face to face, so nothing shimmers or
## flickers when the camera moves.
func _window_wall(b: MeshBuilder, glass: MeshBuilder, center: Vector3, along_x: bool, side_a: Vector3, col_a: Color, col_n: Color) -> void:
	var length := 1.0 - WALL_T   # wall between the corner posts
	var ow := 0.32               # half-width of the opening
	var fr := 0.06               # frame bar size
	var sill := 0.95
	var head := 1.9
	var off := side_a * WALL_T * 0.25
	var axis := Vector3(1, 0, 0) if along_x else Vector3(0, 0, 1)
	var across := WALL_T + 0.06  # frame depth: stands 3 cm proud of both faces
	var half_lo := Vector3(length if along_x else WALL_T * 0.5, sill, WALL_T * 0.5 if along_x else length)
	var half_hi := Vector3(length if along_x else WALL_T * 0.5, WALL_TALL - head, WALL_T * 0.5 if along_x else length)
	b.block(center + off, half_lo, col_a)
	b.block(center - off, half_lo, col_n)
	b.block(center + off + Vector3(0, head, 0), half_hi, col_a)
	b.block(center - off + Vector3(0, head, 0), half_hi, col_n)
	# Jambs from the opening out to the corner posts (two halves, like the wall)
	var jamb_w := length * 0.5 - ow
	var jamb := Vector3(jamb_w if along_x else WALL_T * 0.5, head - sill, WALL_T * 0.5 if along_x else jamb_w)
	for s in [-1.0, 1.0]:
		var jc: Vector3 = center + axis * s * (ow + jamb_w * 0.5) + Vector3(0, sill, 0)
		b.block(jc + off, jamb, col_a)
		b.block(jc - off, jamb, col_n)
	# Frame: side bars, head and a deeper sill bar, all inside the opening
	var fw := Pal.WINDOW_FRAME
	for s in [-1.0, 1.0]:
		var sc: Vector3 = center + axis * s * (ow - fr * 0.5) + Vector3(0, sill, 0)
		b.block(sc, Vector3(fr if along_x else across, head - sill, across if along_x else fr), fw, 0.012)
	var inner := (ow - fr) * 2.0
	b.block(center + Vector3(0, head - fr, 0), Vector3(inner if along_x else across, fr, across if along_x else inner), fw, 0.012)
	b.block(center + Vector3(0, sill, 0), Vector3(inner if along_x else across + 0.08, fr, across + 0.08 if along_x else inner), fw, 0.015)
	# Glass and a centre mullion
	var gh := head - sill - fr * 2.0
	var gsz := Vector3(inner if along_x else 0.03, gh, 0.03 if along_x else inner)
	glass.block(center + Vector3(0, sill + fr, 0), gsz, Color(1, 1, 1))
	var mull := Vector3(0.05 if along_x else 0.07, gh, 0.07 if along_x else 0.05)
	b.block(center + Vector3(0, sill + fr, 0), mull, fw, 0.008)


func _door(b: MeshBuilder, a: Vector2i, n: Vector2i, type: String) -> void:
	var along_x := a.x == n.x
	var center: Vector3
	if along_x:
		center = Vector3(a.x + 0.5, 0, maxi(a.y, n.y))
	else:
		center = Vector3(maxi(a.x, n.x), 0, a.y + 0.5)
	var low := _is_low(a, n)
	var h := WALL_LOW if low else WALL_TALL
	var axis := Vector3(1, 0, 0) if along_x else Vector3(0, 0, 1)
	var frame_col := Pal.DOOR_WOOD
	if type == "roller" or type == "train_door" or type == "airlock":
		frame_col = Pal.STEEL_DARK
	# Door posts (substantial frames)
	var post_h := maxf(h, 1.0) if low else 2.15
	for s in [-1.0, 1.0]:
		var p: Vector3 = center + axis * s * 0.52
		b.block(p, Vector3(0.12 if along_x else WALL_T + 0.1, post_h, WALL_T + 0.1 if along_x else 0.12), frame_col, 0.02)
	if not low:
		# Lintel + wall above the door, between the corner posts
		var length := 1.0 - WALL_T
		var above := Vector3(length if along_x else WALL_T * 0.5, WALL_TALL - 2.15, WALL_T * 0.5 if along_x else length)
		var side_a := Vector3(a.x + 0.5, 0, a.y + 0.5) - center
		var off := Vector3(signf(side_a.x), 0, signf(side_a.z)) * WALL_T * 0.25
		b.block(center + off + Vector3(0, 2.15, 0), above, _wall_color_for(a))
		b.block(center - off + Vector3(0, 2.15, 0), above, _wall_color_for(n))
		b.block(center + Vector3(0, 2.1, 0), Vector3(1.16 if along_x else WALL_T + 0.1, 0.12, WALL_T + 0.1 if along_x else 1.16), frame_col, 0.02)
		b.block(center + Vector3(0, WALL_TALL, 0), Vector3(length if along_x else WALL_T + 0.02, 0.045, WALL_T + 0.02 if along_x else length), Pal.WALL_CAP, 0.012)
		if type == "roller":
			b.box(center + Vector3(0, 1.98, 0), Vector3(1.0 if along_x else 0.3, 0.26, 0.3 if along_x else 1.0), Pal.STEEL, 0.06)
	else:
		for s in [-1.0, 1.0]:
			var p2: Vector3 = center + axis * s * 0.52
			b.block(p2 + Vector3(0, post_h, 0), Vector3(0.16 if along_x else WALL_T + 0.14, 0.05, WALL_T + 0.14 if along_x else 0.16), Pal.WALL_CAP, 0.012)
	# Threshold
	b.block(center + Vector3(0, -0.005, 0), Vector3(0.95 if along_x else WALL_T + 0.04, 0.02, WALL_T + 0.04 if along_x else 0.95), Pal.WALNUT, 0.005)
	if type == "front":
		# Welcome mat on the outside
		var out_cell := n if grid.room_index(n) < 0 else a
		var mat_pos := Vector3(out_cell.x + 0.5, ground_y + 0.045, out_cell.y + 0.5)
		b.block(mat_pos, Vector3(0.8, 0.015, 0.55), Pal.DINER_RED.darkened(0.2), 0.005)
		b.block(mat_pos + Vector3(0, 0.015, 0), Vector3(0.6, 0.004, 0.35), Pal.MUSTARD)
	if type == "swing" or type == "front":
		_swing_door(center, along_x, type == "front")
	elif type == "train_door" or type == "airlock":
		var sd := SlidingDoor.new()
		sd.position = center
		sd.rotation.y = 0.0 if along_x else PI * 0.5
		sd.door_type = type
		sd.grid = grid
		sd.color = _facade if type == "train_door" else Color("aeb6c2")
		sd.low = low
		_doors.add_child(sd)
		sliding_doors.push_back(sd)


func _swing_door(center: Vector3, along_x: bool, front: bool) -> void:
	var door := SwingDoor.new()
	door.position = center
	door.rotation.y = 0.0 if along_x else PI * 0.5
	door.half_height = 0.55 if front else 0.75
	door.color = Pal.DOOR_WOOD if not front else Pal.TEAL
	_doors.add_child(door)
	swing_doors.push_back(door)


func _fence_segment(b: MeshBuilder, a: Vector2i, n: Vector2i) -> void:
	# Low picket fence between outdoor areas and the street (only where one
	# side is an outdoor room and the other is not part of the building).
	var ra := grid.room_index(a)
	var rn := grid.room_index(n)
	if ra >= 0 and rn >= 0:
		return
	var inner := a if ra >= 0 else n
	var rt := grid.room_type_at(inner)
	if rt == null or not rt.outdoor or rt.id == &"loading":
		return
	if rt.floor_style == "none":
		# The train's platform draws (and moves) its own railing; keep only
		# the invisible barrier so nobody steps off the edge.
		var along := a.x == n.x
		var cc := Vector3(a.x + 0.5, 0, maxi(a.y, n.y)) if along else Vector3(maxi(a.x, n.x), 0, a.y + 0.5)
		_add_wall_collider(cc, Vector3(1.0 if along else 0.1, 0.6, 0.1 if along else 1.0), true)
		return
	var along_x := a.x == n.x
	var center: Vector3
	if along_x:
		center = Vector3(a.x + 0.5, 0, maxi(a.y, n.y))
	else:
		center = Vector3(maxi(a.x, n.x), 0, a.y + 0.5)
	var axis := Vector3(1, 0, 0) if along_x else Vector3(0, 0, 1)
	b.block(center + Vector3(0, 0.32, 0), Vector3(1.0 if along_x else 0.05, 0.06, 0.05 if along_x else 1.0), Pal.CREAM, 0.012)
	for k in 4:
		var p := center + axis * (-0.375 + k * 0.25)
		b.block(p, Vector3(0.07, 0.48, 0.07), Pal.CREAM, 0.012)
		b.block(p + Vector3(0, 0.48, 0), Vector3(0.05, 0.05, 0.05), Pal.CREAM.darkened(0.08), 0.01)
	_add_wall_collider(center, Vector3(1.0 if along_x else 0.1, 0.6, 0.1 if along_x else 1.0), true)


func _add_wall_collider(center: Vector3, size: Vector3, _low: bool) -> void:
	var cs := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = Vector3(maxf(size.x, 0.1), 2.0, maxf(size.z, 0.1))
	cs.shape = sh
	cs.position = center + Vector3(0, 1.0, 0)
	_body.add_child(cs)


func _build_bounds() -> void:
	var lot := grid.lot
	var t := 1.0
	var rects := [
		[Vector3(lot.get_center().x, 1, lot.position.y - t * 0.5), Vector3(lot.size.x + 2 * t, 2, t)],
		[Vector3(lot.get_center().x, 1, lot.end.y + t * 0.5), Vector3(lot.size.x + 2 * t, 2, t)],
		[Vector3(lot.position.x - t * 0.5, 1, lot.get_center().y), Vector3(t, 2, lot.size.y)],
		[Vector3(lot.end.x + t * 0.5, 1, lot.get_center().y), Vector3(t, 2, lot.size.y)],
	]
	for r in rects:
		var cs := CollisionShape3D.new()
		var sh := BoxShape3D.new()
		sh.size = r[1]
		cs.shape = sh
		cs.position = r[0]
		_body.add_child(cs)


# -----------------------------------------------------------------------------
# Lights and props
# -----------------------------------------------------------------------------

func _build_lights() -> void:
	for room in grid.rooms:
		var rt: RoomTypeDef = Content.room_type(room["type"])
		if rt == null or rt.outdoor:
			continue
		var rect: Rect2i = room["rect"]
		# One soft warm light per ~5x5 area keeps interiors bright and cosy.
		var nx := maxi(1, int(round(rect.size.x / 5.0)))
		var nz := maxi(1, int(round(rect.size.y / 5.0)))
		for i in nx:
			for j in nz:
				var l := OmniLight3D.new()
				l.position = Vector3(rect.position.x + rect.size.x * (i + 0.5) / nx, 2.6, rect.position.y + rect.size.y * (j + 0.5) / nz)
				l.light_color = rt.light_color
				l.light_energy = 0.0
				l.omni_range = maxf(rect.size.x / nx, rect.size.y / nz) * 0.95 + 1.5
				l.omni_attenuation = 1.2
				l.shadow_enabled = false
				l.light_specular = 0.2
				_lights.add_child(l)
				room_lights.push_back(l)
				_lamp_ranges.push_back(l.omni_range)


## Rough footprint of the bigger scenery: an expansion built over its spot
## (a kitchen extension) clears it away rather than growing a tree indoors.
const PROP_RADIUS := {&"tree": 1.1, &"solar_panel": 2.6, &"antenna_mast": 0.8, &"pallet": 0.6, &"shop_front": 2.6, &"shop_front_b": 2.6, &"shuttle": 1.6, &"hull_greeble": 1.4}


## Scenery never stands in a room, indoors or out (a patio, a platform),
## whatever has been built since.
func _prop_fits(key: StringName, x: float, z: float) -> bool:
	return prop_fits(grid, key, x, z)


static func prop_fits(g: RestaurantGrid, key: StringName, x: float, z: float) -> bool:
	var r: float = PROP_RADIUS.get(key, 0.3)
	for cx in range(floori(x - r), floori(x + r) + 1):
		for cz in range(floori(z - r), floori(z + r) + 1):
			if g.is_building(Vector2i(cx, cz)):
				return false
	return true


func _build_props() -> void:
	for p in _layout_props:
		var key := StringName(p["m"])
		var pos: Array = p["p"]
		# "in": furnishing meant to be inside a room (the coach's seats).
		if not p.get("in", false) and not _prop_fits(key, float(pos[0]), float(pos[1])):
			continue
		var n := Models.instance(key)
		if p.get("in", false):
			n.set_meta(&"indoor", true)
		n.position = Vector3(pos[0], ground_y + 0.02, pos[1])
		n.rotation.y = deg_to_rad(float(p.get("y", 0.0)))
		var s := float(p.get("s", 1.0))
		n.scale = Vector3(s, s, s)
		_props.add_child(n)
		if key == &"lamp_post":
			var l := OmniLight3D.new()
			l.position = n.position + Vector3(0, 2.85, 0.55).rotated(Vector3.UP, n.rotation.y)
			l.light_color = Color("ffd59a")
			l.light_energy = 0.0
			l.omni_range = 4.5
			l.add_to_group(&"street_lights")
			_props.add_child(l)
		if p.get("collide", false):
			var cs := CollisionShape3D.new()
			var sh := BoxShape3D.new()
			var sz: Array = p.get("size", [1, 1])
			sh.size = Vector3(sz[0], 2, sz[1])
			cs.shape = sh
			cs.position = n.position + Vector3(0, 1, 0)
			_body.add_child(cs)
	_build_pole_sign()


func _build_pole_sign() -> void:
	var at = grid.street.get("pole_sign")
	if not (at is Array):
		return
	var b := MeshBuilder.new()
	var base := Vector3(at[0], ground_y, at[1])
	b.block(base, Vector3(0.5, 0.15, 0.5), Pal.CHARCOAL, 0.03)
	b.block(base + Vector3(0, 0.15, 0), Vector3(0.14, 3.3, 0.14), Pal.CHARCOAL, 0.02)
	# Big diner sign board
	var board := base + Vector3(0, 3.25, 0)
	b.box(board, Vector3(2.4, 1.0, 0.25), Pal.DINER_RED, 0.08)
	b.box(board + Vector3(0, 0, 0.13), Vector3(2.1, 0.72, 0.02), Pal.CREAM, 0.02)
	b.box(board + Vector3(0, 0.62, 0), Vector3(1.4, 0.3, 0.2), Pal.MUSTARD, 0.06)
	_mi(b.commit(Models.mat_main()), _props)
	var lbl := Label3D.new()
	lbl.text = sign_text
	lbl.font = load("res://art/fonts/AlfaSlabOne-Regular.ttf")
	lbl.font_size = 96
	lbl.pixel_size = 0.0055
	lbl.modulate = Pal.DINER_RED
	lbl.outline_size = 0
	lbl.position = board + Vector3(0, -0.02, 0.15)
	lbl.shaded = false
	_props.add_child(lbl)
	var lbl2 := Label3D.new()
	lbl2.text = "EAT"
	lbl2.font = lbl.font
	lbl2.font_size = 64
	lbl2.pixel_size = 0.004
	lbl2.modulate = Pal.UI_INK
	lbl2.position = board + Vector3(0, 0.62, 0.11)
	_props.add_child(lbl2)


## Lights out (a tunnel) from 0 (none) to 1 (dark), applied at once.
func set_dark(v: float) -> void:
	if is_equal_approx(v, dark):
		return
	dark = v
	if _last_light.x >= 0.0:
		set_light_level(_last_light.x, _last_light.y, _last_light.z)


## Time-of-day hook: interior & street lights and window glow.
func set_light_level(interior: float, street_lights: float, window_glow: float) -> void:
	_last_light = Vector3(interior, street_lights, window_glow)
	var dk := clampf(dark, 0.0, 1.0)
	var dim := 1.0
	# At night the lamps light the room in warm pools, with darker corners.
	var night := clampf(window_glow, 0.0, 1.0)
	var reach := lerpf(1.0, 0.8, night)
	if dk > 0.0:
		# Lights out in a tunnel: the daylight is gone and the battery lamps
		# carry the room, in tighter, warmer pools (a soft flicker unless the
		# player asked for less flashing).
		var flick := 1.0
		if not Settings.reduce_flashing():
			var t := Time.get_ticks_msec() * 0.001
			flick = 0.9 + 0.1 * sin(t * 17.0) * sin(t * 5.3)
		interior = maxf(interior, 1.0)
		dim = lerpf(1.0, 0.85, dk) * flick
		reach = lerpf(reach, 0.62, dk)
	if power_dim > 0.0:
		dim = 0.15 + 0.1 * absf(sin(Time.get_ticks_msec() * 0.013)) if not Settings.reduce_flashing() else 0.2
	for i in room_lights.size():
		var l := room_lights[i]
		l.light_energy = interior * dim
		if i < _lamp_ranges.size():
			l.omni_range = _lamp_ranges[i] * reach
	if _pool_lamp:
		_pool_lamp.set_shader_parameter(&"level", clampf(interior * dim, 0.0, 2.0) * (0.1 + 0.16 * night + 0.25 * dk))
	if _pool_street:
		_pool_street.set_shader_parameter(&"level", clampf(street_lights, 0.0, 2.0) * 0.32)
	for l in get_tree().get_nodes_in_group(&"street_lights"):
		(l as OmniLight3D).light_energy = street_lights
	for g in window_glass:
		var m := Models.mat_emissive(Color("cfeaf2"), 0.25)
		g.material_override = null
		g.set_surface_override_material(0, Models.mat_emissive(Color("cfeaf2").lerp(Color("ffcf8a"), clampf(window_glow, 0, 1)), 0.25 + window_glow * 1.2))



## How strongly the sun falls through the windows onto the floor (0..1).
func set_daylight(k: float) -> void:
	_daylight = k
	if _pool_window:
		_pool_window.set_shader_parameter(&"level", 0.36 * k)


# -----------------------------------------------------------------------------
# Pools of light (V2)
# -----------------------------------------------------------------------------

static var _pool_shader: Shader


func _pool_material(col: Color, shape: int) -> ShaderMaterial:
	if _pool_shader == null:
		_pool_shader = load("res://shaders/light_pool.gdshader")
	var m := ShaderMaterial.new()
	m.shader = _pool_shader
	m.set_shader_parameter(&"color", col)
	m.set_shader_parameter(&"shape", shape)
	m.set_shader_parameter(&"level", 0.0)
	return m


## Each a single mesh (one draw call): the sun's patches under the windows,
## a warm pool under every room lamp, and one under every street lamp.
func _build_pools() -> void:
	_pool_window = null
	_pool_lamp = null
	_pool_street = null
	var v := PackedVector3Array()
	var uv := PackedVector2Array()
	for w in _window_spots:
		var c: Vector3 = w[0]
		var inward := Vector3(0, 0, float(w[2]))
		if not bool(w[1]):
			continue
		var axis := Vector3(1, 0, 0)
		var skew := axis * 0.35
		var y := Vector3(0, FLOOR_Y + 0.008, 0)
		var a0 := c + inward * 0.12 - axis * 0.32 + y
		var a1 := c + inward * 0.12 + axis * 0.32 + y
		var b1 := c + inward * 2.3 + axis * 0.5 + skew + y
		var b0 := c + inward * 2.3 - axis * 0.5 + skew + y
		_pool_quad(v, uv, a0, a1, b1, b0, Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1))
	if not v.is_empty():
		_pool_window = _pool_material(Color("ffe2b0"), 0)
		_pool_mesh(v, uv, _pool_window, "WindowLight")
	v = PackedVector3Array()
	uv = PackedVector2Array()
	for l in room_lights:
		var room := grid.room_at(Vector2i(floori(l.position.x), floori(l.position.z)))
		var rect := Rect2(room["rect"]) if not room.is_empty() else Rect2(l.position.x - 2, l.position.z - 2, 4, 4)
		var r := l.omni_range * 0.55
		_round_pool(v, uv, Vector2(l.position.x, l.position.z), r, rect.grow(-0.1), FLOOR_Y + 0.009)
	if not v.is_empty():
		_pool_lamp = _pool_material(Color("ffc987"), 1)
		_pool_mesh(v, uv, _pool_lamp, "LampLight")
	v = PackedVector3Array()
	uv = PackedVector2Array()
	for n in _props.get_children():
		var ol := n as OmniLight3D
		if ol == null or not ol.is_in_group(&"street_lights"):
			continue
		var c2 := Vector2(ol.position.x, ol.position.z)
		_round_pool(v, uv, c2, 2.4, Rect2(c2 - Vector2(2.4, 2.4), Vector2(4.8, 4.8)), ground_y + 0.05)
	if not v.is_empty():
		_pool_street = _pool_material(Color("ffd59a"), 1)
		_pool_mesh(v, uv, _pool_street, "StreetLight")
	if _last_light.x >= 0.0:
		set_light_level(_last_light.x, _last_light.y, _last_light.z)
	set_daylight(_daylight)


## A round pool of radius r around c, clipped to `clip` (it never spills
## through a wall into the next room).
func _round_pool(v: PackedVector3Array, uv: PackedVector2Array, c: Vector2, r: float, clip: Rect2, y: float) -> void:
	var q := Rect2(c - Vector2(r, r), Vector2(r, r) * 2.0).intersection(clip)
	if q.size.x <= 0.01 or q.size.y <= 0.01:
		return
	var f := func(p: Vector2) -> Vector2: return (p - (c - Vector2(r, r))) / (2.0 * r)
	var p0 := q.position
	var p1 := Vector2(q.end.x, q.position.y)
	var p2 := q.end
	var p3 := Vector2(q.position.x, q.end.y)
	_pool_quad(v, uv, Vector3(p0.x, y, p0.y), Vector3(p1.x, y, p1.y), Vector3(p2.x, y, p2.y), Vector3(p3.x, y, p3.y), f.call(p0), f.call(p1), f.call(p2), f.call(p3))


func _pool_quad(v: PackedVector3Array, uv: PackedVector2Array, a: Vector3, b: Vector3, c: Vector3, d: Vector3, ua: Vector2, ub: Vector2, uc: Vector2, ud: Vector2) -> void:
	# Two triangles, wound to face up.
	for t in [[a, ua], [c, uc], [b, ub], [a, ua], [d, ud], [c, uc]]:
		v.push_back(t[0])
		uv.push_back(t[1])


func _pool_mesh(v: PackedVector3Array, uv: PackedVector2Array, m: ShaderMaterial, nm: String) -> void:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = v
	arrays[Mesh.ARRAY_TEX_UV] = uv
	var n := PackedVector3Array()
	n.resize(v.size())
	n.fill(Vector3.UP)
	arrays[Mesh.ARRAY_NORMAL] = n
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var mi := _mi(mesh, _lights, false)
	mi.name = nm
	mi.material_override = m


# -----------------------------------------------------------------------------
# Item hatches (V2: drawn here, so they come and go with their walls)
# -----------------------------------------------------------------------------

## The node holding one model per item hatch (MachineRegistry.hatch_root()).
func hatch_root() -> Node3D:
	return _hatches


func _build_hatches() -> void:
	_hatches = Node3D.new()
	_hatches.name = "Hatches"
	add_child(_hatches)
	for k in grid.hatches:
		var e: Vector4i = k
		var a := Vector2i(e.x, e.y)
		var n := Vector2i(e.z, e.w)
		if grid.opening_type(a, n) != "" or not grid.wall_between(a, n):
			continue   # knocked through since: the hatch has nothing to sit in
		var m := Models.instance(&"item_hatch_low" if _is_low(a, n) else &"item_hatch")
		var along_x := a.x == n.x
		m.position = Vector3(a.x + 0.5, FLOOR_Y, maxi(a.y, n.y)) if along_x else Vector3(maxi(a.x, n.x), FLOOR_Y, a.y + 0.5)
		# The model's faces look along ±Z: turn it when the wall runs along Z.
		m.rotation.y = 0.0 if along_x else PI * 0.5
		_hatches.add_child(m)
