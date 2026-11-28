class_name Surroundings
extends Node3D
## The world past the edge of the restaurant's lot, so no view ever ends in a
## flat colour. Main Street goes on: the road and pavements run on into the
## town, neighbouring houses and shops line both ends of the street, gardens
## and rooftops lie behind, a park across the road, lamp posts and trees.
## The train runs through open country that slides past at the train's own
## speed. The station hangs among stars over its planet, with satellites
## drifting by and its own navigation lights blinking on the hull.
##
## Everything here stands outside the lot (the lot is where the restaurant
## may grow), so nothing ever ends up inside a room. Built once per place;
## cost scales with the graphics preset (WorldLook).

var world: GameWorld
var _land: ShaderMaterial
var _window_mat: StandardMaterial3D
var _window_level := -1.0
var _blinkers: Array[MeshInstance3D] = []
var _blink_mat_on: StandardMaterial3D
var _blink_mat_off: StandardMaterial3D
var _sats: Array = []          ## [node, centre, radius, speed, phase]
var _far: Array = []           ## [node, home_x] scrolling hills (train)
var _t := 0.0
var _blink_on := true
var _span := 240.0
## x ranges of roads running away from the street (no house stands on one).
var _side_roads: Array[Vector2] = []
## Ground footprints of every house, tree and lamp put up here (the tests
## check none of them is on the lot, where the restaurant may grow).
var footprints: Array[Rect2] = []

const EXTENT := 130.0


func _ready() -> void:
	if world == null or world.grid == null:
		return
	match world.location.theme if world.location else "street":
		"train":
			_build_country()
			_bare_lot(false)
		"space":
			_build_orbit()
		_:
			_build_town()
			_bare_lot(true)


## The world carries on past the lot: no display plinth (and on the train no
## lot grass either: the countryside slides by underneath).
func _bare_lot(grass: bool) -> void:
	var b := world.builder
	if b == null or (not b.plinth and b.lot_grass == grass):
		return
	b.plinth = false
	b.lot_grass = grass
	b.rebuild()


func _process(delta: float) -> void:
	_t += delta
	if _land:
		var tl := world.theme_node as TrainLine
		if tl:
			_land.set_shader_parameter(&"scroll", tl.scroll_offset())
			for e in _far:
				var n: Node3D = e[0]
				n.position.x = world.grid.lot.position.x - _span * 0.5 + fposmod(float(e[1]) - tl.scroll_offset() * 0.55 - world.grid.lot.position.x + _span * 0.5, _span)
		_land.set_shader_parameter(&"darkness", world.lighting.dark_k if world.lighting else 0.0)
	if _window_mat and world.lighting and not world.lighting._current.is_empty():
		var lv := snappedf(clampf(float(world.lighting._current["windows"]), 0.0, 1.0), 0.05)
		if lv != _window_level:
			_window_level = lv
			_window_mat.albedo_color = Color("3b4a5a").lerp(Color("ffcf8a"), lv)
			_window_mat.emission_energy_multiplier = 0.05 + lv * 1.4
	if not _blinkers.is_empty():
		# Navigation lights: a slow steady blink (held on for players who
		# asked for less flashing).
		var on := Settings.reduce_flashing() or fposmod(_t, 2.4) < 1.6
		if on != _blink_on:
			_blink_on = on
			for b in _blinkers:
				b.material_override = _blink_mat_on if on else _blink_mat_off
	for s in _sats:
		var n2: Node3D = s[0]
		var a: float = float(s[4]) + _t * float(s[3])
		var c: Vector3 = s[1]
		n2.position = c + Vector3(cos(a) * float(s[2]), sin(a * 0.7) * 1.5, sin(a) * float(s[2]) * 0.35)
		n2.rotation.y = -a


# -----------------------------------------------------------------------------
# Main Street: the town around the restaurant
# -----------------------------------------------------------------------------

func _build_town() -> void:
	var lot := Rect2(world.grid.lot)
	var gy := world.builder.ground_y if world.builder else RestaurantBuilder.GROUND_Y
	var rng := RandomNumberGenerator.new()
	rng.seed = 5150
	var g := MeshBuilder.new()
	g.ao_strength = 0.0
	g.contact_shade = 0.0
	g.outdoor = true
	# Grass everywhere, just under the lot's own (the lot's plinth sinks out
	# of sight beneath it).
	g.surface = MeshBuilder.Surf.GRASS
	var far := lot.grow(EXTENT)
	g.block(Vector3(far.get_center().x, gy - 0.106, far.get_center().y), Vector3(far.size.x, 0.1, far.size.y), Pal.GRASS)
	# The roads and pavements run on past the lot.
	for gr in world.layout_data().get("ground", []):
		var r: Array = gr["rect"]
		var rect := Rect2(r[0], r[1], r[2], r[3])
		var kind := String(gr["type"])
		if not kind in ["road", "sidewalk"]:
			continue
		var horizontal := rect.size.x > rect.size.y
		var pieces: Array[Rect2] = []
		# Only the ends that reach the edge of the lot carry on.
		if horizontal:
			if rect.position.x <= lot.position.x + 0.01:
				pieces.push_back(Rect2(far.position.x, rect.position.y, lot.position.x - far.position.x, rect.size.y))
			if rect.end.x >= lot.end.x - 0.01:
				pieces.push_back(Rect2(lot.end.x, rect.position.y, far.end.x - lot.end.x, rect.size.y))
		else:
			_side_roads.push_back(Vector2(rect.position.x, rect.end.x))
			if rect.position.y <= lot.position.y + 0.01:
				pieces.push_back(Rect2(rect.position.x, far.position.y, rect.size.x, lot.position.y - far.position.y))
			if rect.end.y >= lot.end.y - 0.01:
				pieces.push_back(Rect2(rect.position.x, lot.end.y, rect.size.x, far.end.y - lot.end.y))
		for pc in pieces:
			if pc.size.x <= 0.0 or pc.size.y <= 0.0:
				continue
			if kind == "road":
				g.surface = MeshBuilder.Surf.ASPHALT
				g.block(Vector3(pc.get_center().x, gy - 0.056, pc.get_center().y), Vector3(pc.size.x, 0.064, pc.size.y), Pal.ASPHALT)
				g.surface = MeshBuilder.Surf.PAINT
				if horizontal:
					var x := pc.position.x + 0.5
					while x < pc.end.x - 0.5:
						g.block(Vector3(x + 0.4, gy + 0.008, pc.get_center().y), Vector3(0.8, 0.006, 0.12), Pal.ROAD_LINE)
						x += 1.8
				else:
					var z := pc.position.y + 0.5
					while z < pc.end.y - 0.5:
						g.block(Vector3(pc.get_center().x, gy + 0.008, z + 0.4), Vector3(0.12, 0.006, 0.8), Pal.ROAD_LINE)
						z += 1.8
			else:
				g.surface = MeshBuilder.Surf.STONE
				g.block(Vector3(pc.get_center().x, gy - 0.056, pc.get_center().y), Vector3(pc.size.x, 0.1, pc.size.y), Pal.SIDEWALK)
				# Paving joints every metre.
				g.surface = MeshBuilder.Surf.PLAIN
				if horizontal:
					var x2 := ceilf(pc.position.x)
					while x2 < pc.end.x:
						g.block(Vector3(x2, gy + 0.044, pc.get_center().y), Vector3(0.025, 0.004, pc.size.y - 0.05), Pal.SIDEWALK.darkened(0.12))
						x2 += 1.0
	var ground := MeshInstance3D.new()
	ground.name = "Ground"
	ground.mesh = g.commit(Models.mat_main())
	ground.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(ground)
	# The street's line of houses and shops, both ends, and the next street
	# behind (rooftops). One mesh for the lot of them, one for their windows.
	var walls := MeshBuilder.new()
	walls.ao_strength = 0.18
	walls.outdoor = true
	var glass := MeshBuilder.new()
	glass.ao_strength = 0.0
	var tier := WorldLook.tier()
	var row_z := 8.0   # house fronts line the back of the pavement
	var x := lot.position.x - 1.0
	var limit := lot.position.x - (40.0 if tier == 0 else 80.0)
	while x > limit:
		var w := rng.randf_range(5.0, 8.0)
		_house(walls, glass, Vector3(x - w * 0.5, gy, row_z), w, rng)
		x -= w + 0.15
	x = lot.end.x + 1.0
	limit = lot.end.x + (40.0 if tier == 0 else 80.0)
	while x < limit:
		var w2 := rng.randf_range(5.0, 8.0)
		_house(walls, glass, Vector3(x + w2 * 0.5, gy, row_z), w2, rng)
		x += w2 + 0.15
	# Behind the lot: the backs of the next street, past their gardens.
	x = lot.position.x - 10.0
	while x < lot.end.x + 10.0:
		var w3 := rng.randf_range(6.0, 9.0)
		if _clear_of_roads(x - 0.5, x + w3 + 0.5):
			_house(walls, glass, Vector3(x + w3 * 0.5, gy, lot.position.y - 6.0), w3, rng, true)
		x += w3 + 0.2
	# Across the road: a low park wall, then the houses opposite, set well
	# back so they never hide the street.
	walls.surface = MeshBuilder.Surf.BRICK
	walls.block(Vector3(lot.get_center().x, gy, lot.end.y + 0.8), Vector3(far.size.x, 0.55, 0.35), Color("a5583e"), 0.03)
	walls.surface = MeshBuilder.Surf.STONE
	walls.block(Vector3(lot.get_center().x, gy + 0.55, lot.end.y + 0.8), Vector3(far.size.x, 0.08, 0.45), Pal.CURB, 0.02)
	x = lot.position.x - 30.0
	while x < lot.end.x + 30.0:
		var w4 := rng.randf_range(6.0, 9.0)
		if _clear_of_roads(x - 0.5, x + w4 + 0.5):
			_house(walls, glass, Vector3(x + w4 * 0.5, gy, lot.end.y + 16.0), w4, rng, true)
		x += w4 + 0.2
	var wm := MeshInstance3D.new()
	wm.name = "Houses"
	wm.mesh = walls.commit(Models.mat_main())
	if tier == 0:
		wm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF   # Low: no shadow pass for the town (Q1)
	add_child(wm)
	_window_mat = StandardMaterial3D.new()
	_window_mat.albedo_color = Color("3b4a5a")
	_window_mat.roughness = 0.15
	_window_mat.emission_enabled = true
	_window_mat.emission = Color("ffcf8a")
	_window_mat.emission_energy_multiplier = 0.05
	var gm := MeshInstance3D.new()
	gm.name = "HouseWindows"
	gm.mesh = glass.commit(_window_mat)
	gm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(gm)
	# Trees and lamp posts along the pavements, a park across the road.
	var props: Array = []
	var px := lot.position.x - 4.0
	while px > lot.position.x - 70.0:
		props.push_back([&"lamp_post", Vector3(px, gy, 10.75), 0.0])
		props.push_back([&"tree", Vector3(px - 3.0, gy, 16.4), rng.randf() * 360.0])
		px -= 10.0
	px = lot.end.x + 4.0
	while px < lot.end.x + 70.0:
		props.push_back([&"lamp_post", Vector3(px, gy, 10.75), 0.0])
		props.push_back([&"tree", Vector3(px + 3.0, gy, 16.4), rng.randf() * 360.0])
		px += 10.0
	var tx := lot.position.x - 12.0
	while tx < lot.end.x + 12.0:
		props.push_back([&"tree", Vector3(tx + rng.randf_range(-1.5, 1.5), gy, lot.end.y + rng.randf_range(4.0, 9.0)), rng.randf() * 360.0])
		if rng.randf() < 0.5:
			props.push_back([&"bush", Vector3(tx + rng.randf_range(-2.0, 2.0), gy, lot.end.y + rng.randf_range(2.0, 3.0)), rng.randf() * 360.0])
		tx += rng.randf_range(4.0, 7.0) if tier > 0 else 9.0
	# Back gardens: trees between the lot and the next street.
	tx = lot.position.x - 6.0
	while tx < lot.end.x + 6.0:
		props.push_back([&"tree", Vector3(tx, gy, lot.position.y - rng.randf_range(2.0, 4.5)), rng.randf() * 360.0])
		tx += rng.randf_range(5.0, 9.0)
	_scatter(props)


func _clear_of_roads(x0: float, x1: float) -> bool:
	for r in _side_roads:
		if x1 > r.x - 0.5 and x0 < r.y + 0.5:
			return false
	return true


## One house or shop: `at` is the middle of its south face (the one the
## camera sees) at street level. `back`: a back wall, no shop.
func _house(b: MeshBuilder, glass: MeshBuilder, at: Vector3, w: float, rng: RandomNumberGenerator, back := false) -> void:
	var walls := [Color("b9573a"), Color("a64b35"), Color("d9c7a8"), Color("8fa3b8"), Color("e3d3b0"), Color("c98a5e"), Color("7f9a86")]
	var awnings := [Pal.DINER_RED, Pal.TEAL, Color("e3b23c"), Color("4f6d8f"), Color("7a8f5a")]
	var col: Color = walls[rng.randi_range(0, walls.size() - 1)]
	var brick := col.r > col.b * 1.3 and col.r < 0.8
	var storeys := rng.randi_range(2, 3)
	var h := 0.6 + storeys * 2.6
	var d := 6.0
	var f := 1.0
	var c := at - Vector3(0, 0, d * 0.5)
	footprints.push_back(Rect2(at.x - w * 0.5, at.z - d, w, d))
	b.surface = MeshBuilder.Surf.BRICK if brick else MeshBuilder.Surf.PAINT
	b.block(c, Vector3(w, h, d), col, 0.03)
	# Cornice and a parapet with a little roof furniture.
	b.surface = MeshBuilder.Surf.STONE
	b.block(c + Vector3(0, h, 0), Vector3(w + 0.2, 0.22, d + 0.2), Pal.CREAM.darkened(0.08), 0.03)
	b.surface = MeshBuilder.Surf.RUBBER
	b.block(c + Vector3(0, h + 0.22, 0), Vector3(w - 0.3, 0.05, d - 0.3), Color("4a4a4f"))
	if rng.randf() < 0.6:
		b.surface = MeshBuilder.Surf.BRICK
		b.block(c + Vector3(rng.randf_range(-w * 0.3, w * 0.3), h + 0.22, rng.randf_range(-1.5, 1.5)), Vector3(0.5, 0.9, 0.5), Color("8c4a36"), 0.02)
	if rng.randf() < 0.4:
		b.surface = MeshBuilder.Surf.METAL
		b.block(c + Vector3(rng.randf_range(-w * 0.3, w * 0.3), h + 0.27, rng.randf_range(-1.5, 1.5)), Vector3(1.0, 0.6, 0.8), Pal.STEEL_DARK, 0.04)
	# Upstairs windows with sills.
	var front := at + Vector3(0, 0, f * 0.02)
	var n := maxi(2, int(w / 1.7))
	for s in range(1, storeys):
		for i in n:
			var wx := -w * 0.5 + (i + 0.5) * w / n
			var wy := 0.6 + s * 2.6 + 0.45
			glass.block(front + Vector3(wx, wy, 0), Vector3(0.8, 1.15, 0.06), Color(1, 1, 1))
			b.surface = MeshBuilder.Surf.PAINT
			b.block(front + Vector3(wx, wy - 0.08, f * 0.06), Vector3(1.0, 0.08, 0.14), Pal.WINDOW_FRAME, 0.01)
			b.block(front + Vector3(wx, wy + 1.15, f * 0.03), Vector3(0.95, 0.07, 0.08), Pal.WINDOW_FRAME, 0.01)
	if back:
		return
	# Ground floor: a shop window, a door and a striped awning.
	var shop := rng.randf() < 0.75
	if shop:
		glass.block(front + Vector3(-w * 0.12, 0.45, 0), Vector3(w * 0.55, 1.65, 0.06), Color(1, 1, 1))
		b.surface = MeshBuilder.Surf.PAINT
		var sign_col: Color = awnings[rng.randi_range(0, awnings.size() - 1)]
		b.box(front + Vector3(0, 2.55, f * 0.08), Vector3(w - 0.5, 0.42, 0.12), sign_col.darkened(0.2), 0.02)
		var aw: Color = awnings[rng.randi_range(0, awnings.size() - 1)]
		var k := int(w / 0.6)
		b.surface = MeshBuilder.Surf.FABRIC
		for i in k:
			var cc := aw if i % 2 == 0 else Pal.CREAM
			b.push_at(front + Vector3(-w * 0.5 + 0.3 + i * (w - 0.6) / k + (w - 0.6) / k * 0.5, 2.25, f * 0.5), 0.0, Vector3.ONE, 0.35 * f)
			b.box(Vector3.ZERO, Vector3((w - 0.6) / k, 0.05, 1.0), cc, 0.01)
			b.pop()
	else:
		glass.block(front + Vector3(-w * 0.2, 0.9, 0), Vector3(0.9, 1.15, 0.06), Color(1, 1, 1))
		glass.block(front + Vector3(w * 0.2, 0.9, 0), Vector3(0.9, 1.15, 0.06), Color(1, 1, 1))
	b.surface = MeshBuilder.Surf.WOOD
	b.block(front + Vector3(w * 0.36, 0.0, 0), Vector3(0.95, 2.05, 0.08), Pal.DOOR_WOOD, 0.02)
	b.surface = MeshBuilder.Surf.STONE
	b.block(front + Vector3(w * 0.36, 0.0, f * 0.25), Vector3(1.2, 0.08, 0.5), Pal.CURB, 0.02)


# -----------------------------------------------------------------------------
# The train: open country
# -----------------------------------------------------------------------------

func _build_country() -> void:
	var lot := Rect2(world.grid.lot)
	var gy := world.builder.ground_y if world.builder else -0.95
	var plane := MeshInstance3D.new()
	plane.name = "Country"
	var pm := PlaneMesh.new()
	pm.size = Vector2(lot.size.x + EXTENT * 2.0, lot.size.y + EXTENT * 2.0)
	plane.mesh = pm
	plane.position = Vector3(lot.get_center().x, gy - 0.01, lot.get_center().y)
	_land = ShaderMaterial.new()
	_land.shader = load("res://shaders/landscape.gdshader")
	_land.set_shader_parameter(&"detail", 0.0 if WorldLook.tier() == 0 else 1.0)
	plane.material_override = _land
	plane.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(plane)
	# Rolling hills and woods far behind the line, sliding by slower than the
	# fields (they're further away).
	var rng := RandomNumberGenerator.new()
	rng.seed = 808
	var x := 0.0
	var count := 0
	var cap := 14 if WorldLook.tier() == 0 else 30
	while x < _span and count < cap:
		var n := Models.instance(&"hill" if rng.randf() < 0.55 else &"tree")
		var hill := String(n.name) == "hill"
		n.scale = Vector3.ONE * (rng.randf_range(1.8, 2.8) if hill else rng.randf_range(1.4, 2.2))
		n.position = Vector3(lot.position.x + x, gy, lot.position.y - rng.randf_range(10.0, 26.0))
		n.rotation.y = rng.randf() * TAU
		add_child(n)
		_far.push_back([n, n.position.x])
		footprints.push_back(Rect2(n.position.x - 2.0, n.position.z - 2.0, 4.0, 4.0))
		x += rng.randf_range(5.0, 11.0)
		count += 1


# -----------------------------------------------------------------------------
# Orbit: satellites and the hub's lights
# -----------------------------------------------------------------------------

func _build_orbit() -> void:
	var lot := Rect2(world.grid.lot)
	var c := Vector3(lot.get_center().x, -10.0, lot.get_center().y)
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	for k in (2 if WorldLook.tier() == 0 else 4):
		var sat := Node3D.new()
		var mi := Models.instance(&"solar_panel")
		mi.scale = Vector3.ONE * 0.45
		sat.add_child(mi)
		var bodyb := MeshBuilder.new()
		bodyb.surface = MeshBuilder.Surf.METAL
		bodyb.box(Vector3(0, 0.6, 0), Vector3(0.9, 0.9, 0.9), Color("c9a24a"), 0.05)
		bodyb.cyl(Vector3(0, 1.05, 0), 0.06, 0.8, Pal.STEEL, 6)
		var body := MeshInstance3D.new()
		body.mesh = bodyb.commit(Models.mat_main())
		sat.add_child(body)
		add_child(sat)
		_sats.push_back([sat, c + Vector3(rng.randf_range(-10, 10), -rng.randf_range(4.0, 14.0), rng.randf_range(-6, 10)), rng.randf_range(22.0, 34.0), rng.randf_range(0.02, 0.05) * (1.0 if k % 2 == 0 else -1.0), rng.randf() * TAU])
	# Navigation lights on every room's outer corners: red to port, green to
	# starboard, white at the back.
	_blink_mat_on = Models.mat_emissive(Color("ff5a4a"), 3.0)
	_blink_mat_off = Models.mat_emissive(Color("5a2a26"), 0.2)
	var sm := SphereMesh.new()
	sm.radius = 0.09
	sm.height = 0.18
	sm.radial_segments = 8
	sm.rings = 4
	for room in world.grid.rooms:
		var r := Rect2(room["rect"]).grow(0.12)
		for p in [r.position, Vector2(r.end.x, r.position.y), Vector2(r.position.x, r.end.y), r.end]:
			var bl := MeshInstance3D.new()
			bl.mesh = sm
			bl.position = Vector3(p.x, -0.28, p.y)
			bl.material_override = _blink_mat_on
			bl.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(bl)
			_blinkers.push_back(bl)


## Instances shared models (one MultiMesh per model, so a whole avenue of
## trees is one draw call).
func _scatter(items: Array) -> void:
	var by := {}
	for it in items:
		var key: StringName = it[0]
		if not by.has(key):
			by[key] = []
		by[key].push_back(it)
	for key in by:
		var list: Array = by[key]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = Models.mesh(key)
		mm.instance_count = list.size()
		for i in list.size():
			var p: Vector3 = list[i][1]
			var rad: float = RestaurantBuilder.PROP_RADIUS.get(key, 0.3)
			footprints.push_back(Rect2(p.x - rad, p.z - rad, rad * 2.0, rad * 2.0))
			mm.set_instance_transform(i, Transform3D(Basis(Vector3.UP, deg_to_rad(float(list[i][2]))), p + Vector3(0, 0.02, 0)))
		var mmi := MultiMeshInstance3D.new()
		mmi.name = "Scenery_%s" % key
		mmi.multimesh = mm
		if WorldLook.tier() == 0:
			mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF   # Low: scenery casts no shadow (Q1)
		add_child(mmi)
		if key == &"lamp_post" and WorldLook.tier() >= 2:
			# Their lamps light up with the street's own (StreetLife flickers
			# them too). Only the nearer ones get a real light.
			for it in list:
				var lp: Vector3 = it[1]
				if lp.x < world.grid.lot.position.x - 32 or lp.x > world.grid.lot.end.x + 32:
					continue
				var l := OmniLight3D.new()
				l.position = (it[1] as Vector3) + Vector3(0, 2.85, 0.55)
				l.light_color = Color("ffd59a")
				l.light_energy = 0.0
				l.omni_range = 4.5
				l.add_to_group(&"street_lights")
				add_child(l)
