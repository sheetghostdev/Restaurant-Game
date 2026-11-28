class_name WorldLook
## How much of the world's extra look (surface detail, particles, weather,
## scenery) the player's graphics preset pays for. Everything package V2 adds
## asks here, so Low stays cheap and Ultra gets the most.

## Particle budget per preset (Low, Medium, High, Ultra): a multiplier on how
## many particles an effect may use.
const PARTICLES := [0.45, 0.7, 1.0, 1.25]


## 0 Low, 1 Medium, 2 High, 3 Ultra. A custom mix is judged by its ambient
## shadows, the option that best tracks how strong the machine is.
static func tier() -> int:
	var p := String(Settings.get_value("quality_preset"))
	var i := Settings.PRESET_NAMES.find(p)
	if i >= 0:
		return i
	return clampi(int(Settings.get_value("ssao_level")), 0, 3)


static func particles() -> float:
	return PARTICLES[tier()]


## The shared shader's detail level: broad patterns on Low, all of it above.
static func detail_level() -> int:
	return 1 if tier() == 0 else 2


## Pushes the preset's surface detail into the shared materials.
static func apply_materials() -> void:
	var lvl := detail_level()
	for m in [Models.mat_main(), Models.mat_food()]:
		(m as ShaderMaterial).set_shader_parameter(&"detail_level", lvl)


## Rain on outdoor surfaces (0 dry .. 1 soaked), in the shared materials.
static func set_wetness(w: float) -> void:
	for m in [Models.mat_main(), Models.mat_food()]:
		(m as ShaderMaterial).set_shader_parameter(&"wetness", w)


static var _clouds := -1.0


## Cloud shadows drifting over the ground (0 none .. 1 a sunny, breezy day).
static func set_clouds(k: float) -> void:
	k = snappedf(k, 0.05)
	if k == _clouds:
		return
	_clouds = k
	for m in [Models.mat_main(), Models.mat_food()]:
		(m as ShaderMaterial).set_shader_parameter(&"cloud_shadow", k)
