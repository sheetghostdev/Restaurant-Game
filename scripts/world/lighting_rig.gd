class_name LightingRig
extends Node3D
## Warm miniature-diorama lighting that follows the time of day:
## soft morning light during prep, a bright then golden afternoon during
## service, and a deep blue evening with glowing interiors after closing.

var env: Environment
var sun: DirectionalLight3D
var fill: DirectionalLight3D
var sky_mat: ShaderMaterial
var builder: RestaurantBuilder
## The shadow map is fitted to what this camera can see (set by GameWorld).
var camera: DioramaCamera

var _current := {}
var _target := {}
## The hour the target was last worked out for. Time of day creeps along, so
## re-sampling for every tiny change would only repeat invisible work.
var _applied_hour := -100.0
var _settled := true
var _sky_top := Color(-1, -1, -1, -1)
var _sky_hor := Color(-1, -1, -1, -1)
var _sky_bot := Color(-1, -1, -1, -1)
## What the building was last lit with (quantised, so window materials stay few).
var _lit := Vector3(-1, -1, -1)
var _lit_sig := -1
var _was_dim := false
var _shadow_reach := -1.0
## Without ambient shadowing the scene needs a touch more ambient light to
## keep its contact shading.
var _amb_boost := 1.0
## In orbit there's no sky and no sunset: a hard white sun that slowly
## circles as the station turns, black space and lights always on.
var space := false

## The sun moves in steps this small (in hours, about 1.2 game minutes) at most.
const HOUR_STEP := 0.02
const COLOR_KEYS := ["sun_color", "amb_color", "sky_top", "sky_hor", "sky_bot"]
const FLOAT_KEYS := ["sun_energy", "pitch", "yaw", "amb_energy", "interior", "street", "windows"]
## Window glow comes in this many steps (each step is one cached material).
const GLOW_STEPS := 16.0

const KEYS := {
	# hour: [sun_color, sun_energy, sun_pitch, sun_yaw, ambient_color, ambient_energy, sky_top, sky_horizon, sky_bottom, interior, street, windows]
	7.0: [Color("ffd3a0"), 1.3, -36.0, -42.0, Color("eadccb"), 0.42, Color("e9d9c4"), Color("f7e3c8"), Color("8fa7a3"), 0.45, 0.0, 0.15],
	11.0: [Color("fff1de"), 1.6, -58.0, -28.0, Color("efe6da"), 0.42, Color("e8e2d4"), Color("f6eee0"), Color("93aaa6"), 0.35, 0.0, 0.0],
	15.0: [Color("ffecd2"), 1.55, -50.0, 12.0, Color("efe4d4"), 0.42, Color("eadfcd"), Color("f7ead6"), Color("90a6a2"), 0.4, 0.0, 0.0],
	18.5: [Color("ffbf80"), 1.3, -30.0, 35.0, Color("e8d0b8"), 0.38, Color("e3c6ad"), Color("f4d2ad"), Color("7d8f9a"), 0.8, 0.5, 0.45],
	21.0: [Color("9fb2e0"), 0.35, -45.0, 40.0, Color("a3aed0"), 0.26, Color("3f4c6e"), Color("6a6a8a"), Color("2c3448"), 1.35, 1.5, 1.0],
	23.0: [Color("8fa3d6"), 0.3, -50.0, 40.0, Color("94a2c8"), 0.24, Color("323c5a"), Color("54587a"), Color("232a3c"), 1.4, 1.6, 1.0],
}


func _ready() -> void:
	var we := WorldEnvironment.new()
	env = Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	sky_mat = ShaderMaterial.new()
	sky_mat.shader = load("res://shaders/backdrop_sky.gdshader")
	sky.sky_material = sky_mat
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("f6efe4")
	env.ambient_light_energy = 0.6
	env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 1.0
	env.tonemap_white = 6.0
	env.ssao_enabled = true
	env.ssao_radius = 0.8
	env.ssao_intensity = 2.2
	env.ssao_power = 1.4
	env.ssao_light_affect = 0.15
	env.glow_enabled = true
	env.glow_intensity = 0.35
	env.glow_bloom = 0.04
	env.glow_hdr_threshold = 1.1
	env.adjustment_enabled = true
	env.adjustment_saturation = 1.08
	env.adjustment_contrast = 1.06
	we.environment = env
	add_child(we)
	sun = DirectionalLight3D.new()
	sun.name = "Sun"
	sun.shadow_enabled = true
	sun.shadow_bias = 0.03
	sun.shadow_normal_bias = 1.2
	# One shadow map stretched over just the part of the world the camera
	# sees (see _fit_shadows): crisp chair legs instead of blocky smudges.
	sun.shadow_blur = 0.6
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	sun.directional_shadow_max_distance = 60.0
	_shadow_reach = 60.0
	sun.light_angular_distance = 0.0
	add_child(sun)
	fill = DirectionalLight3D.new()
	fill.name = "Fill"
	fill.shadow_enabled = false
	fill.light_energy = 0.18
	fill.light_color = Color("cfe0ff")
	fill.rotation_degrees = Vector3(-35, 150, 0)
	fill.light_specular = 0.0
	add_child(fill)
	_apply_quality()
	Settings.changed.connect(_on_setting)
	set_hour(8.0, true)


func set_hour(hour: float, instant := false) -> void:
	if not instant and not _current.is_empty() and absf(hour - _applied_hour) < HOUR_STEP:
		return
	_applied_hour = hour
	_target = _sample(hour)
	if instant or _current.is_empty():
		_current = _target.duplicate()
		_settled = true
		_apply(_current)
	else:
		_settled = false


func _sample(hour: float) -> Dictionary:
	if space:
		var d := _to_dict([Color("fff6ea"), 1.55, -52.0, 0.0, Color("aab4d6"), 0.36, Color("05070f"), Color("0b1022"), Color("02030a"), 1.25, 0.0, 0.85])
		d["yaw"] = hour * 12.0 - 150.0
		return d
	var hours := _hours()
	var h0: float = hours[0]
	var h1: float = hours[hours.size() - 1]
	if hour <= h0:
		return _to_dict(KEYS[h0])
	if hour >= h1:
		return _to_dict(KEYS[h1])
	for i in hours.size() - 1:
		if hour >= hours[i] and hour <= hours[i + 1]:
			var t: float = (hour - hours[i]) / (hours[i + 1] - hours[i])
			return _lerp(_to_dict(KEYS[hours[i]]), _to_dict(KEYS[hours[i + 1]]), t)
	return _to_dict(KEYS[h0])


static var _sorted_hours: Array = []


static func _hours() -> Array:
	if _sorted_hours.is_empty():
		_sorted_hours = KEYS.keys()
		_sorted_hours.sort()
	return _sorted_hours


func _to_dict(a: Array) -> Dictionary:
	return {
		"sun_color": a[0], "sun_energy": a[1], "pitch": a[2], "yaw": a[3],
		"amb_color": a[4], "amb_energy": a[5], "sky_top": a[6], "sky_hor": a[7], "sky_bot": a[8],
		"interior": a[9], "street": a[10], "windows": a[11],
	}


func _lerp(a: Dictionary, b: Dictionary, t: float) -> Dictionary:
	var out := {}
	for k in a:
		var va = a[k]
		var vb = b[k]
		if va is Color:
			out[k] = (va as Color).lerp(vb, t)
		else:
			out[k] = lerpf(va, vb, t)
	return out


func _process(delta: float) -> void:
	_fit_shadows()
	if not _settled:
		if _ease(clampf(delta * 1.5, 0.0, 1.0)):
			_settled = true
		_apply(_current)
	_light_building()


## Moves the live values toward the target in place (no new Dictionary per
## frame). Returns true, after snapping onto the target, once nothing visible
## is left to move.
func _ease(t: float) -> bool:
	var gap := 0.0
	for k in COLOR_KEYS:
		var a: Color = _current[k]
		var b: Color = _target[k]
		gap = maxf(gap, maxf(maxf(absf(a.r - b.r), absf(a.g - b.g)), absf(a.b - b.b)))
		_current[k] = a.lerp(b, t)
	for k in FLOAT_KEYS:
		var a: float = _current[k]
		var b: float = _target[k]
		gap = maxf(gap, absf(a - b) * (0.01 if k == "pitch" or k == "yaw" else 1.0))
		_current[k] = lerpf(a, b, t)
	if gap < 0.002:
		for k in _target:
			_current[k] = _target[k]
		return true
	return false


## The camera looks down from a fixed angle, so everything on screen lies
## within a band around its focus distance: the shadow map only needs to
## reach a little past it. (A larger reach spreads the same map thinner.)
func _fit_shadows() -> void:
	if camera == null or not is_instance_valid(camera):
		return
	var reach := clampf(camera.distance() + 24.0, 30.0, maxf(30.0, float(Settings.get_value("shadow_distance"))))
	if absf(reach - _shadow_reach) > 0.2:
		_shadow_reach = reach
		sun.directional_shadow_max_distance = reach


func _apply(s: Dictionary) -> void:
	sun.light_color = s["sun_color"]
	sun.light_energy = s["sun_energy"]
	sun.rotation_degrees = Vector3(s["pitch"], s["yaw"], 0)
	env.ambient_light_color = s["amb_color"]
	env.ambient_light_energy = s["amb_energy"] * _amb_boost
	if s["sky_top"] != _sky_top:
		_sky_top = s["sky_top"]
		sky_mat.set_shader_parameter(&"top_color", _sky_top)
	if s["sky_hor"] != _sky_hor:
		_sky_hor = s["sky_hor"]
		sky_mat.set_shader_parameter(&"horizon_color", _sky_hor)
	if s["sky_bot"] != _sky_bot:
		_sky_bot = s["sky_bot"]
		sky_mat.set_shader_parameter(&"bottom_color", _sky_bot)
	_light_building()


## Interior, street and window lights only need touching when their (rounded)
## level changes, when the building was rebuilt, or while a power cut flickers.
func _light_building() -> void:
	if _current.is_empty() or builder == null or not is_instance_valid(builder):
		return
	var dim := builder.power_dim > 0.0
	var lit := Vector3(snappedf(_current["interior"], 0.02), snappedf(_current["street"], 0.05), roundf(clampf(_current["windows"], 0.0, 1.0) * GLOW_STEPS) / GLOW_STEPS)
	var sig := builder.window_glass.size() * 31 + builder.room_lights.size()
	if not builder.window_glass.is_empty():
		sig += builder.window_glass[0].get_instance_id()
	if dim or _was_dim or lit != _lit or sig != _lit_sig:
		_lit = lit
		_lit_sig = sig
		_was_dim = dim
		builder.set_light_level(lit.x, lit.y, lit.z)


## Graphics options that belong to this rig's environment and sun.
func _apply_quality() -> void:
	var level := int(Settings.get_value("ssao_level"))
	env.ssao_enabled = level > 0
	env.glow_enabled = bool(Settings.get_value("glow"))
	_amb_boost = 1.0 if level > 0 else 1.07
	if not _current.is_empty():
		env.ambient_light_energy = float(_current["amb_energy"]) * _amb_boost
	_shadow_reach = -1.0
	_fit_shadows()


func _on_setting(key: String) -> void:
	if key == "ssao_level" or key == "glow" or key == "shadow_distance":
		_apply_quality()


## A brief lift in exposure when the restaurant opens (skipped when the
## player asked for less flashing).
func flash_open() -> void:
	if Settings.reduce_flashing():
		return
	var tw := create_tween()
	env.adjustment_brightness = 1.12
	tw.tween_property(env, "adjustment_brightness", 1.0, 1.2).set_trans(Tween.TRANS_SINE)
