class_name LightingRig
extends Node3D
## Warm miniature-diorama lighting that follows the time of day:
## soft golden morning light during prep, a bright then amber afternoon during
## service, and a deep blue evening with glowing interiors after closing.
##
## Each place has its own grade (homely on Main Street, lamplit brass and
## wood on the train, cool and luminous in orbit with the planet's glow), the
## Morning Paper's weather shifts it (grey and soft in the rain, harsh and
## bleached in a heatwave), and a tunnel turns the daylight off so the lamps
## do the work.

var env: Environment
var sun: DirectionalLight3D
var fill: DirectionalLight3D
var sky_mat: ShaderMaterial
var builder: RestaurantBuilder
## The shadow map is fitted to what this camera can see (set by GameWorld).
var camera: DioramaCamera

var _we: WorldEnvironment
var _current := {}
var _target := {}
## The hour the target was last worked out for. Time of day creeps along, so
## re-sampling for every tiny change would only repeat invisible work.
var _applied_hour := -100.0
var _settled := true
var _sky_top := Color(-1, -1, -1, -1)
var _sky_hor := Color(-1, -1, -1, -1)
var _sky_bot := Color(-1, -1, -1, -1)
var _stars := -1.0
## What the building was last lit with (quantised, so window materials stay few).
var _lit := Vector3(-1, -1, -1)
var _lit_sig := -1
var _lit_day := -1.0
var _was_dim := false
var _shadow_reach := -1.0
## Without ambient shadowing the scene needs a touch more ambient light to
## keep its contact shading.
var _amb_boost := 1.0
## In orbit there's no sky and no sunset: a hard white sun that slowly
## circles as the station turns, black space and lights always on.
var space := false
## "street", "train" or "space" (set by the place's theme node): picks the grade.
var place := "street"
## Today's weather from the Morning Paper: "", "rain" or "heat" (see Weather).
var weather := ""
## How far each weather and the tunnel's darkness have faded in (0..1).
var rain_k := 0.0
var heat_k := 0.0
var dark_k := 0.0
## A solar flare's glare (0..1, set by the station's scenery).
var flare_k := 0.0

## The sun moves in steps this small (in hours, about 1.2 game minutes) at most.
const HOUR_STEP := 0.02
const COLOR_KEYS := ["sun_color", "amb_color", "sky_top", "sky_hor", "sky_bot"]
const FLOAT_KEYS := ["sun_energy", "pitch", "yaw", "amb_energy", "interior", "street", "windows"]
## Window glow comes in this many steps (each step is one cached material).
const GLOW_STEPS := 16.0

const KEYS := {
	# hour: [sun_color, sun_energy, sun_pitch, sun_yaw, ambient_color, ambient_energy, sky_top, sky_horizon, sky_bottom, interior, street, windows]
	5.0: [Color("ff9e6b"), 0.75, -16.0, -55.0, Color("b8b4cc"), 0.34, Color("8e93b8"), Color("f0b48e"), Color("6d7d8c"), 1.0, 0.9, 0.6],
	7.0: [Color("ffb877"), 1.35, -26.0, -48.0, Color("d8d6e2"), 0.4, Color("e9d9c4"), Color("f7d8b4"), Color("8fa7a3"), 0.55, 0.0, 0.15],
	9.5: [Color("ffdcb2"), 1.5, -42.0, -38.0, Color("e6e0dc"), 0.42, Color("e8e2d4"), Color("f6eadb"), Color("93aaa6"), 0.38, 0.0, 0.0],
	12.5: [Color("fff4e4"), 1.62, -62.0, -18.0, Color("efe8de"), 0.43, Color("e8e2d4"), Color("f6eee0"), Color("93aaa6"), 0.32, 0.0, 0.0],
	15.5: [Color("ffe9cc"), 1.52, -50.0, 12.0, Color("efe2d0"), 0.42, Color("eadfcd"), Color("f7e8d2"), Color("90a6a2"), 0.4, 0.0, 0.0],
	18.5: [Color("ffae6a"), 1.3, -27.0, 35.0, Color("e6c8ad"), 0.37, Color("e3c0a2"), Color("f4c99c"), Color("7d8f9a"), 0.85, 0.55, 0.5],
	20.0: [Color("e08a7a"), 0.7, -18.0, 40.0, Color("b6a6c4"), 0.31, Color("6a5f86"), Color("c08a8a"), Color("3e4660"), 1.15, 1.2, 0.85],
	21.5: [Color("8ea4dc"), 0.26, -45.0, 40.0, Color("8a98c8"), 0.19, Color("3f4c6e"), Color("6a6a8a"), Color("2c3448"), 1.3, 1.5, 1.0],
	23.0: [Color("8fa3d6"), 0.24, -50.0, 40.0, Color("8494c4"), 0.17, Color("323c5a"), Color("54587a"), Color("232a3c"), 1.35, 1.6, 1.0],
}

## Each place's grade: saturation, contrast, glow strength, how much warmer
## (+) or cooler (-) its light runs, and a lift for its lamps.
const GRADES := {
	"street": {"sat": 1.1, "con": 1.06, "glow": 0.35, "warm": 0.0, "lamps": 0.0},
	"train": {"sat": 1.06, "con": 1.1, "glow": 0.45, "warm": 0.22, "lamps": 0.28},
	"space": {"sat": 1.04, "con": 1.1, "glow": 0.6, "warm": -0.12, "lamps": 0.0},
}


func _ready() -> void:
	_we = WorldEnvironment.new()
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
	_we.environment = env
	add_child(_we)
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


## How strongly a solar flare's glare floods the station (0..1).
func set_flare(k: float) -> void:
	k = snappedf(k, 0.02)
	if k != flare_k:
		flare_k = k
		_settled = false


## Today's weather ("", "rain" or "heat"); it fades in and out.
func set_weather(w: String) -> void:
	if w != weather:
		weather = w
		_settled = false


func _sample(hour: float) -> Dictionary:
	if space:
		var d := _to_dict([Color("fff6ea"), 1.55, -52.0, 0.0, Color("a6b4dc"), 0.36, Color("05070f"), Color("0b1022"), Color("02030a"), 1.25, 0.0, 0.85])
		d["yaw"] = hour * 12.0 - 150.0
		return d
	var hours := _hours()
	var h0: float = hours[0]
	var h1: float = hours[hours.size() - 1]
	var out: Dictionary
	if hour <= h0:
		out = _to_dict(KEYS[h0])
	elif hour >= h1:
		out = _to_dict(KEYS[h1])
	else:
		out = _to_dict(KEYS[h0])
		for i in hours.size() - 1:
			if hour >= hours[i] and hour <= hours[i + 1]:
				var t: float = (hour - hours[i]) / (hours[i + 1] - hours[i])
				out = _lerp(_to_dict(KEYS[hours[i]]), _to_dict(KEYS[hours[i + 1]]), t)
				break
	# The train's light runs amber and its brass lamps stay lit longer.
	var g: Dictionary = GRADES.get(place, GRADES["street"])
	var warm: float = g["warm"]
	if warm > 0.0:
		out["sun_color"] = (out["sun_color"] as Color).lerp(Color("ffb877"), warm)
		out["amb_color"] = (out["amb_color"] as Color).lerp(Color("d9b48f"), warm * 0.8)
	out["interior"] = float(out["interior"]) + float(g["lamps"])
	return out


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
	var moved := _ease_moods(delta)
	if not _settled:
		if _ease(clampf(delta * 1.5, 0.0, 1.0)) and not moved:
			_settled = true
		_apply(_current)
	elif moved:
		_apply(_current)
	_light_building()


## Fades the weather and the tunnel's darkness toward what they should be.
## True while any of them is still moving.
func _ease_moods(delta: float) -> bool:
	var want_dark := builder.dark if builder != null and is_instance_valid(builder) else 0.0
	var r := move_toward(rain_k, 1.0 if weather == "rain" else 0.0, delta * 0.35)
	var h := move_toward(heat_k, 1.0 if weather == "heat" else 0.0, delta * 0.35)
	# The dark comes on fast (the tunnel's mouth) and lifts a little slower.
	var d := move_toward(dark_k, want_dark, delta * (2.5 if want_dark > dark_k else 1.2))
	var moved := r != rain_k or h != heat_k or d != dark_k
	rain_k = r
	heat_k = h
	dark_k = d
	return moved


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
	var g: Dictionary = GRADES.get(place if not space else "space", GRADES["street"])
	var daylight := 1.0 - 0.95 * dark_k
	# Rain: a soft grey overcast. Heat: a hard, bleaching sun.
	var sun_col: Color = (s["sun_color"] as Color).lerp(Color("c8d0dc"), 0.55 * rain_k).lerp(Color("fff1c9"), 0.35 * heat_k)
	sun_col = sun_col.lerp(Color("ffa94d"), 0.6 * flare_k)
	sun.light_color = sun_col
	sun.light_energy = float(s["sun_energy"]) * daylight * lerpf(1.0, 0.42, rain_k) * lerpf(1.0, 1.22, heat_k) * (1.0 + 0.45 * flare_k)
	sun.shadow_opacity = lerpf(1.0, 0.55, rain_k)
	sun.rotation_degrees = Vector3(s["pitch"], s["yaw"], 0)
	env.ambient_light_color = (s["amb_color"] as Color).lerp(Color("b9c4cf"), 0.5 * rain_k).lerp(Color("f2e2c4"), 0.25 * heat_k)
	# In the dark the ambient keeps a little blue, so silhouettes still read.
	env.ambient_light_energy = float(s["amb_energy"]) * _amb_boost * lerpf(1.0, 0.16, dark_k) * lerpf(1.0, 1.25, rain_k) * lerpf(1.0, 0.92, heat_k)
	if dark_k > 0.0:
		env.ambient_light_color = env.ambient_light_color.lerp(Color("5a6488"), dark_k * 0.7)
	fill.light_energy = (0.35 if space else 0.18) * daylight
	fill.light_color = Color("7fb2ff") if space else Color("cfe0ff")
	env.adjustment_saturation = float(g["sat"]) * lerpf(1.0, 0.82, rain_k) * lerpf(1.0, 0.93, heat_k)
	env.adjustment_contrast = float(g["con"]) * lerpf(1.0, 0.96, rain_k) * lerpf(1.0, 1.08, heat_k)
	env.adjustment_brightness = lerpf(1.0, 1.05, heat_k) if not _flashing else env.adjustment_brightness
	env.glow_intensity = float(g["glow"]) + 0.15 * dark_k + 0.5 * flare_k
	if flare_k > 0.0:
		env.ambient_light_color = env.ambient_light_color.lerp(Color("ffc38a"), 0.5 * flare_k)
		env.ambient_light_energy *= 1.0 + 0.35 * flare_k
	var grey := Color("9aa3ad")
	var top: Color = (s["sky_top"] as Color).lerp(grey, 0.6 * rain_k)
	var hor: Color = (s["sky_hor"] as Color).lerp(grey.lightened(0.2), 0.6 * rain_k)
	var bot: Color = (s["sky_bot"] as Color).lerp(grey.darkened(0.25), 0.5 * rain_k)
	if dark_k > 0.0:
		top = top.lerp(Color("07070a"), dark_k)
		hor = hor.lerp(Color("0b0a0c"), dark_k)
		bot = bot.lerp(Color("060608"), dark_k)
	# Cloud shadows on a sunny day outdoors (none in orbit, at night, in the
	# rain's overcast or a tunnel).
	var sunny := clampf(float(s["sun_energy"]) / 1.5, 0.0, 1.0) * (1.0 - float(s["windows"]))
	WorldLook.set_clouds(0.0 if space or place == "space" else sunny * (1.0 - rain_k) * (1.0 - dark_k) * lerpf(1.0, 0.4, heat_k))
	var stars := 1.0 if space else 0.0
	if stars != _stars:
		_stars = stars
		sky_mat.set_shader_parameter(&"stars", stars)
	if top != _sky_top:
		_sky_top = top
		sky_mat.set_shader_parameter(&"top_color", _sky_top)
	if hor != _sky_hor:
		_sky_hor = hor
		sky_mat.set_shader_parameter(&"horizon_color", _sky_hor)
	if bot != _sky_bot:
		_sky_bot = bot
		sky_mat.set_shader_parameter(&"bottom_color", _sky_bot)
	_light_building()


## Interior, street and window lights only need touching when their (rounded)
## level changes, when the building was rebuilt, or while a power cut or a
## tunnel's lamps flicker.
func _light_building() -> void:
	if _current.is_empty() or builder == null or not is_instance_valid(builder):
		return
	var dim := builder.power_dim > 0.0 or builder.dark > 0.0
	var lit := Vector3(snappedf(_current["interior"], 0.02), snappedf(_current["street"], 0.05), roundf(clampf(_current["windows"], 0.0, 1.0) * GLOW_STEPS) / GLOW_STEPS)
	var sig := builder.window_glass.size() * 31 + builder.room_lights.size()
	if not builder.window_glass.is_empty():
		sig += builder.window_glass[0].get_instance_id()
	# Sunlight through the windows on the floor: strongest on a clear day.
	var day := snappedf(clampf(float(_current["sun_energy"]) / 1.6, 0.0, 1.0) * (1.0 - float(lit.z)) * (1.0 - dark_k) * lerpf(1.0, 0.3, rain_k) * lerpf(1.0, 1.25, heat_k), 0.02)
	if dim or _was_dim or lit != _lit or sig != _lit_sig or day != _lit_day:
		_lit = lit
		_lit_sig = sig
		_lit_day = day
		_was_dim = dim
		builder.set_light_level(lit.x, lit.y, lit.z)
		builder.set_daylight(day)


## Graphics options that belong to this rig's environment and sun.
func _apply_quality() -> void:
	var level := int(Settings.get_value("ssao_level"))
	env.ssao_enabled = level > 0
	env.glow_enabled = bool(Settings.get_value("glow"))
	_amb_boost = 1.0 if level > 0 else 1.07
	if not _current.is_empty():
		_apply(_current)
	_shadow_reach = -1.0
	_fit_shadows()
	WorldLook.apply_materials()


func _on_setting(key: String) -> void:
	if key in ["ssao_level", "glow", "shadow_distance", "quality_preset"]:
		_apply_quality()


var _flashing := false


## A brief lift in exposure when the restaurant opens (skipped when the
## player asked for less flashing).
func flash_open() -> void:
	if Settings.reduce_flashing():
		return
	var tw := create_tween()
	_flashing = true
	env.adjustment_brightness = 1.12
	tw.tween_property(env, "adjustment_brightness", 1.0, 1.2).set_trans(Tween.TRANS_SINE)
	tw.tween_callback(func() -> void: _flashing = false)
