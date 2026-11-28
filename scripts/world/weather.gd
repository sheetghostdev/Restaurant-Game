class_name Weather
extends Node3D
## The Morning Paper's weather, made visible (purely presentation: every peer
## runs its own from the replicated day). On a rain day streaks fall around
## the camera, drops splash on the ground, outdoor surfaces darken and shine
## with puddles, and the light turns grey and soft. Rooms stay dry: no drop
## is drawn over a room (the diorama cuts the roofs away, the rain doesn't
## know that). In a
## heatwave the light turns harsh and bleached and the air over the street
## shimmers. In orbit there is no weather.

var world: GameWorld
## "", "rain" or "heat".
var kind := ""
var wet := 0.0
var _rain: GPUParticles3D
var _splash: GPUParticles3D
var _drop_mat: ShaderMaterial
## How many rooms are kept dry right now (tests read it).
var dry_rooms := 0
var _shimmer: Node3D
var _roof_sig := -1
var _check_t := 0.0
var _extent := -1.0

const RAIN_AMOUNT := [600, 1200, 2000, 2800]


## What today's story makes the weather in this world ("" for none).
static func story_weather(w: GameWorld) -> String:
	if w == null or w.day == null:
		return ""
	if w.location and w.location.theme == "space":
		return ""
	if w.day.phase > GameConst.Phase.CLOSING:
		return ""
	match String(w.day.headline().get("id", "")):
		"rain": return "rain"
		"heat": return "heat"
	return ""


func _process(delta: float) -> void:
	if world == null:
		return
	_check_t -= delta
	if _check_t <= 0.0:
		_check_t = 0.5
		var want := story_weather(world)
		if want != kind:
			set_kind(want)
	var target := 1.0 if kind == "rain" else 0.0
	if wet != target:
		wet = move_toward(wet, target, delta * 0.2)
		WorldLook.set_wetness(wet)
	if _rain and world.camera:
		var f := world.camera.focus_point()
		# Drops start low: seen from above at a slant, a drop high over the
		# street would look as if it fell inside the dining room.
		_rain.global_position = Vector3(f.x, 4.8, f.z - 1.0)
		var ext := snappedf(clampf(world.camera.distance() * 0.85, 10.0, 40.0), 2.0)
		if ext != _extent:
			_extent = ext
			var pm := _rain.process_material as ParticleProcessMaterial
			pm.emission_box_extents = Vector3(ext * 1.3, 0.5, ext)
	if _rain and _roof_sig != _sig():
		_keep_rooms_dry()


## Switches the weather (the paper's story picks it; tests call it directly).
func set_kind(k: String) -> void:
	kind = k
	if world and world.lighting:
		world.lighting.set_weather(k)
	if k == "rain":
		_start_rain()
	else:
		_stop_rain()
	if k == "heat":
		_start_heat()
	elif _shimmer:
		_shimmer.queue_free()
		_shimmer = null


func is_raining() -> bool:
	return _rain != null and _rain.emitting


func has_shimmer() -> bool:
	return _shimmer != null


# -----------------------------------------------------------------------------
# Rain
# -----------------------------------------------------------------------------

func _start_rain() -> void:
	if _rain:
		_rain.emitting = true
		return
	var tier := WorldLook.tier()
	_rain = GPUParticles3D.new()
	_rain.name = "Rain"
	_rain.amount = RAIN_AMOUNT[tier]
	_rain.lifetime = 0.4
	_rain.preprocess = 0.5
	_rain.visibility_aabb = AABB(Vector3(-60, -20, -60), Vector3(120, 40, 120))
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(24, 0.5, 18)
	pm.direction = Vector3(0.12, -1, 0)
	pm.spread = 3.0
	pm.initial_velocity_min = 13.0
	pm.initial_velocity_max = 16.0
	pm.gravity = Vector3(0, -4, 0)
	_rain.process_material = pm
	var q := QuadMesh.new()
	q.size = Vector2(0.026, 0.65)
	_drop_mat = ShaderMaterial.new()
	_drop_mat.shader = load("res://shaders/rain.gdshader")
	q.material = _drop_mat
	_rain.draw_pass_1 = q
	_rain.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_rain)
	if tier > 0:
		_splash = GPUParticles3D.new()
		_splash.name = "Splashes"
		_splash.amount = RAIN_AMOUNT[tier] / 3
		_splash.lifetime = 0.3
		_splash.visibility_aabb = AABB(Vector3(-60, -5, -60), Vector3(120, 10, 120))
		var sp := ParticleProcessMaterial.new()
		sp.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_POINTS
		sp.emission_point_texture = _outdoor_points()
		sp.emission_point_count = 512
		sp.direction = Vector3.UP
		sp.spread = 60.0
		sp.initial_velocity_min = 0.6
		sp.initial_velocity_max = 1.3
		sp.gravity = Vector3(0, -6, 0)
		sp.scale_min = 0.6
		sp.scale_max = 1.2
		_splash.process_material = sp
		var sq := QuadMesh.new()
		sq.size = Vector2(0.05, 0.05)
		var smat := StandardMaterial3D.new()
		smat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		smat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		smat.albedo_color = Color(0.85, 0.92, 1.0, 0.55)
		smat.albedo_texture = UIArt.soft_dot(16)
		smat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
		sq.material = smat
		_splash.draw_pass_1 = sq
		_splash.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(_splash)
	_keep_rooms_dry()


func _stop_rain() -> void:
	if _rain:
		_rain.queue_free()
		_rain = null
	if _splash:
		_splash.queue_free()
		_splash = null
	dry_rooms = 0


## A layout signature, so the roofs follow the building as it grows.
func _sig() -> int:
	return hash(world.grid.rooms.map(func(r): return r["rect"])) if world and world.grid else 0


## Every indoor room (and its walls) is kept dry: its rectangle goes to the
## drop shader.
func _keep_rooms_dry() -> void:
	_roof_sig = _sig()
	# (A PackedColorArray carries vec4s to the shader on every 4.x version.)
	var rects := PackedColorArray()
	for room in world.grid.rooms:
		var rt: RoomTypeDef = Content.room_type(room["type"])
		if rt == null or rt.outdoor:
			continue
		var r := Rect2(room["rect"]).grow(0.15)
		rects.push_back(Color(r.position.x, r.position.y, r.end.x, r.end.y))
		if rects.size() >= 24:
			break
	dry_rooms = rects.size()
	while rects.size() < 24:
		rects.push_back(Color(0, 0, 0, 0))
	if _drop_mat:
		_drop_mat.set_shader_parameter(&"dry", rects)
		_drop_mat.set_shader_parameter(&"dry_count", dry_rooms)


## Where drops may splash: random spots outdoors around the restaurant.
func _outdoor_points() -> ImageTexture:
	var rng := RandomNumberGenerator.new()
	rng.seed = 99
	var img := Image.create(512, 1, false, Image.FORMAT_RGBF)
	var lot := Rect2(world.grid.lot).grow(6.0)
	var y := world.builder.ground_y + 0.06 if world.builder else 0.0
	var k := 0
	var tries := 0
	while k < 512 and tries < 6000:
		tries += 1
		var p := Vector2(rng.randf_range(lot.position.x, lot.end.x), rng.randf_range(lot.position.y, lot.end.y))
		if world.grid.room_index(Vector2i(floori(p.x), floori(p.y))) >= 0:
			continue
		img.set_pixel(k, 0, Color(p.x, y, p.y))
		k += 1
	while k < 512:
		img.set_pixel(k, 0, Color(lot.position.x - 50.0, y, lot.position.y))
		k += 1
	return ImageTexture.create_from_image(img)


# -----------------------------------------------------------------------------
# Heat
# -----------------------------------------------------------------------------

## Shimmering air over the street and pavements (not on Low).
func _start_heat() -> void:
	if _shimmer or WorldLook.tier() == 0:
		return
	_shimmer = Node3D.new()
	_shimmer.name = "HeatShimmer"
	add_child(_shimmer)
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/heat_shimmer.gdshader")
	var gy := world.builder.ground_y if world.builder else 0.0
	for g in world.layout_data().get("ground", []):
		if not String(g["type"]) in ["road", "sidewalk", "asphalt", "parking", "ballast", "dirt"]:
			continue
		var r: Array = g["rect"]
		var mi := MeshInstance3D.new()
		var pm := PlaneMesh.new()
		pm.size = Vector2(float(r[2]), float(r[3]))
		mi.mesh = pm
		mi.material_override = m
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.position = Vector3(float(r[0]) + float(r[2]) * 0.5, gy + 0.35, float(r[1]) + float(r[3]) * 0.5)
		_shimmer.add_child(mi)
