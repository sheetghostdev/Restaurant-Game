extends Node
## Autoload "Settings": persistent user preferences (user://settings.cfg).
##
## The contract other systems rely on:
##   Settings.get_value(key)      the value, or null for a key nobody defined
##   Settings.set_value(key, v)   stores, applies and saves at once; ANY key
##                                may be stored (key bindings and other
##                                packages keep their data here too)
##   Settings.changed(key)        emitted after a value changed
##   Settings.reset_to_defaults(section)
##
## Graphics are described by a few plain values (render scale, MSAA, ...).
## A preset (Low / Medium / High / Ultra) is just a named set of those values;
## changing any single one afterwards makes the preset "custom".

signal changed(key: String)

var path := "user://settings.cfg"
## Tests and dev tools switch this off to keep a run's values in memory only.
var autosave := true

const DEFAULTS := {
	# Sound
	"master_volume": 0.9,
	"music_volume": 0.6,
	"sfx_volume": 0.9,
	# Display
	"window_mode": 0,                    ## 0 windowed, 1 borderless fullscreen, 2 exclusive fullscreen
	"resolution": Vector2i(1600, 900),   ## used by windowed and exclusive fullscreen
	"vsync": 1,                          ## 0 off, 1 on, 2 adaptive
	"max_fps": 0,                        ## 0 = unlimited
	"ui_scale": 1.0,                     ## 0.8 .. 1.4, applied to the whole interface
	# Graphics (these ten are what a quality preset sets)
	"quality_preset": "high",            ## "low" "medium" "high" "ultra" or "custom"
	"render_scale": 1.0,                 ## 3D resolution scale (below 1 uses FSR upscaling)
	"msaa": 1,                           ## 0 off, 1 2x, 2 4x, 3 8x
	"fxaa": true,                        ## screen-space anti-aliasing
	"ssao_level": 2,                     ## ambient shadows: 0 off, 1 low, 2 medium, 3 high
	"ssao_half_size": true,
	"glow": true,
	"tilt_shift": true,                  ## the miniature depth-of-field blur
	"shadow_size": 4096,                 ## sun shadow map: 1024 .. 8192
	"shadow_quality": 3,                 ## RenderingServer.ShadowQuality: 0 hard .. 5 ultra soft
	"shadow_distance": 110.0,            ## furthest the sun's shadows reach (metres)
	# Game
	"difficulty": 1,                     ## Difficulty.RELAXED / NORMAL / HECTIC
	"player_name": "Chef",
	"last_address": "127.0.0.1",
	"best_tour": 0,                      ## Best Franchise Tour score on this machine
	# Comfort and accessibility (other systems read the flags)
	"shake_scale": 1.0,                  ## 0 .. 1 camera shake
	"reduce_flashing": false,
	"text_size": 0,                      ## 0 normal, 1 large, 2 extra large
	"colorblind_assist": false,
	"pause_on_focus_loss": true,
}

const SECTIONS := {
	"sound": ["master_volume", "music_volume", "sfx_volume"],
	"display": ["window_mode", "resolution", "vsync", "max_fps", "ui_scale"],
	"graphics": ["quality_preset", "render_scale", "msaa", "fxaa", "ssao_level", "ssao_half_size", "glow", "tilt_shift", "shadow_size", "shadow_quality", "shadow_distance"],
	"game": ["difficulty"],
	"comfort": ["shake_scale", "reduce_flashing", "text_size", "colorblind_assist", "pause_on_focus_loss"],
}

## Numeric limits applied to known keys (also protects against a hand-edited file).
const RANGES := {
	"master_volume": [0.0, 1.0], "music_volume": [0.0, 1.0], "sfx_volume": [0.0, 1.0],
	"window_mode": [0, 2], "vsync": [0, 2], "max_fps": [0, 1000], "ui_scale": [0.8, 1.4],
	"render_scale": [0.5, 1.0], "msaa": [0, 3], "ssao_level": [0, 3],
	"shadow_size": [1024, 8192], "shadow_quality": [0, 5], "shadow_distance": [30.0, 200.0],
	"difficulty": [0, 2], "shake_scale": [0.0, 1.0], "text_size": [0, 2],
}

const GRAPHICS_KEYS := ["render_scale", "msaa", "fxaa", "ssao_level", "ssao_half_size", "glow", "tilt_shift", "shadow_size", "shadow_quality", "shadow_distance"]
const PRESET_NAMES := ["low", "medium", "high", "ultra"]
const PRESETS := {
	"low": {"render_scale": 0.67, "msaa": 0, "fxaa": true, "ssao_level": 0, "ssao_half_size": true, "glow": false, "tilt_shift": false, "shadow_size": 2048, "shadow_quality": 1, "shadow_distance": 60.0},
	"medium": {"render_scale": 0.85, "msaa": 1, "fxaa": false, "ssao_level": 1, "ssao_half_size": true, "glow": true, "tilt_shift": false, "shadow_size": 2048, "shadow_quality": 2, "shadow_distance": 80.0},
	"high": {"render_scale": 1.0, "msaa": 2, "fxaa": true, "ssao_level": 2, "ssao_half_size": true, "glow": true, "tilt_shift": true, "shadow_size": 4096, "shadow_quality": 3, "shadow_distance": 110.0},
	"ultra": {"render_scale": 1.0, "msaa": 2, "fxaa": true, "ssao_level": 3, "ssao_half_size": false, "glow": true, "tilt_shift": true, "shadow_size": 8192, "shadow_quality": 4, "shadow_distance": 140.0},
}

## Interface scale multiplier for each "text size" step. The whole interface
## grows with it (text is sized in code all over the game, so a separate text
## scale is not possible); it combines with the UI scale up to MAX_UI_FACTOR.
const TEXT_SCALES := [1.0, 1.15, 1.3]
const MAX_UI_FACTOR := 1.6
const RESOLUTIONS: Array[Vector2i] = [
	Vector2i(1280, 720), Vector2i(1280, 800), Vector2i(1366, 768), Vector2i(1600, 900),
	Vector2i(1680, 1050), Vector2i(1920, 1080), Vector2i(1920, 1200), Vector2i(2560, 1440),
	Vector2i(2560, 1600), Vector2i(3440, 1440), Vector2i(3840, 2160),
]

## Tabs other packages added to the settings screen (see SettingsPanel.register_tab).
var extra_tabs: Array[Dictionary] = []
var _values := {}
## What a brand-new install gets on this machine (chosen from the video card).
var _machine := {}


func _ready() -> void:
	_machine = machine_defaults(detect_hardware())
	_load()
	_apply_all.call_deferred()


## Loads the settings file again (tests point `path` elsewhere first).
func reload() -> void:
	_load()
	_apply_all()


func _load() -> void:
	_values = DEFAULTS.duplicate(true)
	_values.merge(_machine, true)
	var cf := ConfigFile.new()
	if cf.load(path) != OK or not cf.has_section("settings"):
		return
	var keys := cf.get_section_keys("settings")
	var old_format := not keys.has("quality_preset")
	for k in keys:
		if k == "fullscreen" or k == "sharp_shadows":
			continue   # old keys: migrated below, then derived from the new ones
		var v = cf.get_value("settings", k)
		if DEFAULTS.has(k):
			v = _clean(k, v)
			if v == null:
				continue
		_values[k] = v
	if old_format:
		# Files from before the quality options: keep what the player chose,
		# but don't let an untouched old default override this machine's preset.
		if cf.get_value("settings", "tilt_shift", true) == false:
			_values["tilt_shift"] = false
		else:
			_values["tilt_shift"] = _machine.get("tilt_shift", true)
		if cf.get_value("settings", "sharp_shadows", true) == false:
			_values["shadow_size"] = mini(int(_values["shadow_size"]), 2048)
		if cf.get_value("settings", "fullscreen", false) == true and not keys.has("window_mode"):
			_values["window_mode"] = 1
	_values["quality_preset"] = _detect_preset()


## Returns a safe value for a known key, or null if the stored value is unusable.
func _clean(key: String, v: Variant) -> Variant:
	var want := typeof(DEFAULTS[key])
	var got := typeof(v)
	if want == TYPE_FLOAT and got == TYPE_INT:
		v = float(v)
	elif want == TYPE_INT and got == TYPE_FLOAT:
		v = int(roundf(v))
	elif want == TYPE_BOOL and got == TYPE_INT:
		v = v != 0
	elif want != typeof(v):
		return null
	if RANGES.has(key):
		var r: Array = RANGES[key]
		v = clampf(v, r[0], r[1]) if want == TYPE_FLOAT else clampi(v, r[0], r[1])
	if key == "resolution":
		var s: Vector2i = v
		if s.x < 640 or s.y < 360:
			return null
	if key == "quality_preset" and not (v in PRESET_NAMES or v == "custom"):
		return null
	return v


# -----------------------------------------------------------------------------
# Reading and writing
# -----------------------------------------------------------------------------

func get_value(key: String) -> Variant:
	var v = _values.get(key)
	if v == null:
		# The two keys that used to be stored directly are now derived.
		match key:
			"fullscreen": return int(_values["window_mode"]) != 0
			"sharp_shadows": return int(_values["shadow_size"]) >= 4096
	return v


func set_value(key: String, v: Variant) -> void:
	match key:
		"fullscreen":
			if (int(_values["window_mode"]) != 0) != bool(v):
				set_value("window_mode", 1 if v else 0)
			return
		"sharp_shadows":
			var big := int(_values["shadow_size"]) >= 4096
			if big != bool(v):
				set_value("shadow_size", 4096 if v else 2048)
			return
		"quality_preset":
			_set_preset(String(v))
			return
	if DEFAULTS.has(key):
		v = _clean(key, v)
		if v == null:
			push_warning("Settings: ignoring a value of the wrong type for '%s'" % key)
			return
	var same: bool = _values.has(key) and typeof(_values[key]) == typeof(v) and _values[key] == v
	_values[key] = v
	if not same:
		_apply_keys([key])
		var preset_moved := false
		if key in GRAPHICS_KEYS:
			preset_moved = _refresh_preset()
		changed.emit(key)
		if preset_moved:
			changed.emit("quality_preset")
	_save()


## Puts the keys of one section ("sound", "display", "graphics", "game",
## "comfort" or "all") back to what a fresh install would have on this machine.
func reset_to_defaults(section: String = "all") -> void:
	var keys: Array = []
	if section == "all":
		keys = DEFAULTS.keys()
	elif SECTIONS.has(section):
		keys = SECTIONS[section]
	var d := {}
	for k in keys:
		if k in ["player_name", "last_address", "best_tour"]:
			continue   # who you are and how you did is not a preference
		d[k] = _machine[k] if _machine.has(k) else DEFAULTS[k]
	_set_many(d)


func _set_preset(name: String) -> void:
	if name == "custom":
		_values["quality_preset"] = "custom"
		changed.emit("quality_preset")
		_save()
	elif PRESETS.has(name):
		var d: Dictionary = PRESETS[name].duplicate()
		d["quality_preset"] = name
		_set_many(d)


func _set_many(d: Dictionary) -> void:
	var moved: Array = []
	for k in d:
		if typeof(_values.get(k)) != typeof(d[k]) or _values[k] != d[k]:
			_values[k] = d[k]
			moved.push_back(k)
	_apply_keys(moved)
	for k in moved:
		changed.emit(k)
	_save()


## Re-derives the preset name after one graphics value was changed by hand.
func _refresh_preset() -> bool:
	var now := _detect_preset()
	if now == _values["quality_preset"]:
		return false
	_values["quality_preset"] = now
	return true


func _detect_preset() -> String:
	for name in PRESET_NAMES:
		var p: Dictionary = PRESETS[name]
		var same := true
		for k in p:
			var a = _values[k]
			if a is float or a is int:
				if not is_equal_approx(float(a), float(p[k])):
					same = false
					break
			elif a != p[k]:
				same = false
				break
		if same:
			return name
	return "custom"


func _save() -> void:
	if not autosave:
		return
	var cf := ConfigFile.new()
	for k in _values:
		cf.set_value("settings", k, _values[k])
	cf.save(path)


# -----------------------------------------------------------------------------
# Hardware profile (the first-run preset)
# -----------------------------------------------------------------------------

## What the video card and screen look like. Safe in headless mode.
func detect_hardware() -> Dictionary:
	var headless := DisplayServer.get_name() == "headless"
	var screen := Vector2i.ZERO if headless else DisplayServer.screen_get_size()
	var adapter := "" if headless else RenderingServer.get_video_adapter_name()
	var kind := 0 if headless else int(RenderingServer.get_video_adapter_type())
	var deck := OS.get_environment("SteamDeck") == "1" or OS.get_distribution_name().to_lower().contains("steamos")
	return {"adapter_type": kind, "adapter_name": adapter, "screen": screen, "steam_deck_hint": deck}


## Picks the starting values for a machine. `info` has "adapter_type"
## (RenderingDevice.DeviceType), "adapter_name", "screen" (Vector2i) and
## "steam_deck_hint" (true when the system says it is a Steam Deck).
## Software or integrated adapters get Medium or Low, anything else High; a
## 1280x800 Steam Deck gets Medium with a larger interface.
static func machine_defaults(info: Dictionary) -> Dictionary:
	var name := String(info.get("adapter_name", "")).to_lower()
	var kind := int(info.get("adapter_type", 0))
	var screen: Vector2i = info.get("screen", Vector2i.ZERO)
	var software := kind == 4 or name.contains("llvmpipe") or name.contains("lavapipe") or name.contains("swiftshader") or name.contains("software") or name.contains("basic render")
	var deck_name := name.contains("vangogh") or name.contains("steam deck") or name.contains("custom gpu 0405")
	var deck := screen == Vector2i(1280, 800) and (bool(info.get("steam_deck_hint", false)) or deck_name)
	var preset := "high"
	if software:
		preset = "low"
	elif deck:
		preset = "medium"
	elif kind == 1 or kind == 3:
		preset = "medium"
	var out: Dictionary = PRESETS[preset].duplicate()
	out["quality_preset"] = preset
	if deck:
		out["ui_scale"] = 1.2
		out["window_mode"] = 1
		out["vsync"] = 1
	elif screen != Vector2i.ZERO and (screen.x < 1600 or screen.y < 948):
		# A small screen: start with the biggest window that fits (leaving room
		# for the title bar and taskbar) rather than one that hangs off the edge.
		var best := Vector2i(1280, 720)
		for r in RESOLUTIONS:
			if r.x <= screen.x and r.y <= screen.y - 48 and r.x * r.y > best.x * best.y:
				best = r
		out["resolution"] = best
	return out


# -----------------------------------------------------------------------------
# Applying
# -----------------------------------------------------------------------------

func _apply_all() -> void:
	_apply_keys(_values.keys())


func _apply_keys(keys: Array) -> void:
	var display := false
	var graphics := false
	for key in keys:
		match key:
			"master_volume": Audio.set_bus_volume("Master", _values[key])
			"music_volume": Audio.set_bus_volume("Music", _values[key])
			"sfx_volume":
				Audio.set_bus_volume("SFX", _values[key])
				Audio.set_bus_volume("UI", _values[key])
			"window_mode", "resolution", "vsync", "max_fps", "ui_scale", "text_size":
				display = true
			"render_scale", "msaa", "fxaa", "shadow_size", "shadow_quality", "shadow_distance", "ssao_level", "ssao_half_size":
				graphics = true
			"tilt_shift":
				graphics = true   # the depth-of-field blur changes which MSAA level is safe
				var w := GameWorld.current
				if w and w.camera:
					w.camera.tilt_shift = _values[key]
			"player_name":
				Net.player_name = _values[key]
	if display:
		_apply_display()
	if graphics:
		_apply_graphics()


func _has_display() -> bool:
	return DisplayServer.get_name() != "headless"


## Final interface scale: the player's UI scale times the text size step.
func ui_factor() -> float:
	var t: float = TEXT_SCALES[clampi(int(_values["text_size"]), 0, TEXT_SCALES.size() - 1)]
	return minf(float(_values["ui_scale"]) * t, MAX_UI_FACTOR)


func _apply_display() -> void:
	Engine.max_fps = int(_values["max_fps"])
	var root := get_tree().root if is_inside_tree() else null
	if root:
		root.content_scale_factor = ui_factor()
	if not _has_display():
		return
	DisplayServer.window_set_vsync_mode([DisplayServer.VSYNC_DISABLED, DisplayServer.VSYNC_ENABLED, DisplayServer.VSYNC_ADAPTIVE][clampi(int(_values["vsync"]), 0, 2)])
	var size: Vector2i = _values["resolution"]
	var mode := int(_values["window_mode"])
	var cur := DisplayServer.window_get_mode()
	if mode == 0:
		if cur != DisplayServer.WINDOW_MODE_WINDOWED:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
		if DisplayServer.window_get_size() != size:
			DisplayServer.window_set_size(size)
			var scr := DisplayServer.window_get_current_screen()
			var origin := DisplayServer.screen_get_position(scr)
			var avail := DisplayServer.screen_get_size(scr)
			DisplayServer.window_set_position(origin + (avail - size) / 2)
	elif mode == 1:
		if cur != DisplayServer.WINDOW_MODE_FULLSCREEN:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
	else:
		if cur == DisplayServer.WINDOW_MODE_FULLSCREEN or cur == DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
		DisplayServer.window_set_size(size)
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN)


## Resolutions that fit the screen (all of them when the screen is unknown),
## always including the current window size.
func resolution_choices() -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var screen := Vector2i.ZERO if not _has_display() else DisplayServer.screen_get_size()
	for r in RESOLUTIONS:
		if screen == Vector2i.ZERO or (r.x <= screen.x and r.y <= screen.y):
			out.push_back(r)
	var cur: Vector2i = _values["resolution"]
	if not out.has(cur):
		out.push_back(cur)
		out.sort_custom(func(a: Vector2i, b: Vector2i): return a.x * a.y < b.x * b.y)
	return out


## The MSAA level the 3D view really uses. 2x MSAA breaks the depth-of-field
## blur (the depth it reads is wrong, so the whole picture, even the focus
## distance, comes out blurred), so with tilt-shift on, 2x is drawn as 4x.
func effective_msaa() -> int:
	var level := clampi(int(_values["msaa"]), 0, 3)
	if level == 1 and bool(_values["tilt_shift"]):
		return 2
	return level


## Applies the graphics values that live in the engine rather than in a
## particular environment or camera: the main viewport and the shadow system.
## (Lighting rigs read the rest themselves when `changed` fires.)
func _apply_graphics() -> void:
	# Mirror into the project settings so anything that reads them agrees.
	ProjectSettings.set_setting("rendering/anti_aliasing/quality/msaa_3d", effective_msaa())
	ProjectSettings.set_setting("rendering/anti_aliasing/quality/screen_space_aa", 1 if _values["fxaa"] else 0)
	ProjectSettings.set_setting("rendering/scaling_3d/scale", float(_values["render_scale"]))
	ProjectSettings.set_setting("rendering/lights_and_shadows/directional_shadow/size", int(_values["shadow_size"]))
	ProjectSettings.set_setting("rendering/lights_and_shadows/directional_shadow/soft_shadow_filter_quality", int(_values["shadow_quality"]))
	ProjectSettings.set_setting("rendering/lights_and_shadows/positional_shadow/soft_shadow_filter_quality", int(_values["shadow_quality"]))
	ProjectSettings.set_setting("rendering/environment/ssao/quality", maxi(int(_values["ssao_level"]), 1))
	ProjectSettings.set_setting("rendering/environment/ssao/half_size", bool(_values["ssao_half_size"]))
	if not is_inside_tree():
		return
	var vp := get_tree().root
	vp.msaa_3d = effective_msaa() as Viewport.MSAA
	vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA if _values["fxaa"] else Viewport.SCREEN_SPACE_AA_DISABLED
	var scale := float(_values["render_scale"])
	vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR if scale < 0.99 else Viewport.SCALING_3D_MODE_BILINEAR
	vp.scaling_3d_scale = scale
	if not _has_display():
		return
	RenderingServer.directional_shadow_atlas_set_size(int(_values["shadow_size"]), true)
	RenderingServer.directional_soft_shadow_filter_set_quality(int(_values["shadow_quality"]) as RenderingServer.ShadowQuality)
	RenderingServer.positional_soft_shadow_filter_set_quality(int(_values["shadow_quality"]) as RenderingServer.ShadowQuality)
	var level := int(_values["ssao_level"])
	if level > 0:
		RenderingServer.environment_set_ssao_quality(level as RenderingServer.EnvironmentSSAOQuality, bool(_values["ssao_half_size"]), 0.5, 2, 50.0, 300.0)


# -----------------------------------------------------------------------------
# Small readers for the comfort flags other systems use
# -----------------------------------------------------------------------------

## True when flashes (lightning, strobing lights) should be toned down or skipped.
func reduce_flashing() -> bool:
	return bool(_values["reduce_flashing"])


## True when colour alone must not carry information (add shapes or letters).
func colorblind_assist() -> bool:
	return bool(_values["colorblind_assist"])


## True when losing window focus should pause the game (offline play only).
func pause_on_focus_loss() -> bool:
	return bool(_values["pause_on_focus_loss"])


## 0..1 multiplier for camera shake.
func shake_scale() -> float:
	return float(_values["shake_scale"])
