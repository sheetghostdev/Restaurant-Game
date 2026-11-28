extends Node
## Headless test of the settings model, display and graphics presets, the
## comfort values, the lighting rig's economy and the tabbed settings screen.
## It uses its own settings file, so the real one is left alone.
## Run: godot --headless --path . res://tests/settings_test.tscn

const TEST_PATH := "user://settings_test.cfg"

var failures := 0
var checks := 0
var _log: Array[String] = []
var _orig_path := ""
var _changes: Array[String] = []


func _ready() -> void:
	_orig_path = Settings.path
	Settings.path = TEST_PATH
	Settings.autosave = true
	_remove_file()
	Settings.reload()
	await t_defaults()
	await t_round_trip()
	await t_changed_signal()
	await t_machine_defaults()
	await t_presets()
	await t_custom()
	await t_legacy_mirrors()
	await t_old_file()
	await t_reset()
	await t_display()
	await t_shake()
	await t_lighting_rig()
	await t_camera()
	await t_panel()
	print("")
	print("==== %d checks, %d failures ====" % [checks, failures])
	for l in _log:
		print(l)
	# Leave everything as it was found.
	_remove_file()
	Settings.path = _orig_path
	Settings.reload()
	Engine.max_fps = 0
	get_tree().root.content_scale_factor = 1.0
	get_tree().quit(1 if failures > 0 else 0)


func check(cond: bool, msg: String) -> void:
	checks += 1
	if cond:
		print("  ok   ", msg)
	else:
		failures += 1
		print("  FAIL ", msg)
		_log.push_back("FAIL: " + msg)


func frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _remove_file() -> void:
	if FileAccess.file_exists(TEST_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_PATH))


func _write_cfg(values: Dictionary) -> void:
	var cf := ConfigFile.new()
	for k in values:
		cf.set_value("settings", k, values[k])
	cf.save(TEST_PATH)


func t_defaults() -> void:
	print("-- defaults")
	for k in Settings.DEFAULTS:
		var v = Settings.get_value(k)
		# Anything a machine profile may change is checked separately.
		if k in Settings.GRAPHICS_KEYS or k in ["ui_scale", "window_mode", "vsync"]:
			check(v != null and typeof(v) == typeof(Settings.DEFAULTS[k]), "%s has a value of the right type" % k)
		else:
			check(v == Settings.DEFAULTS[k], "%s starts at its default (%s)" % [k, str(Settings.DEFAULTS[k])])
	check(Settings.get_value("no_such_key") == null, "a key nobody defined reads as null")
	check(Settings.get_value("quality_preset") in Settings.PRESET_NAMES, "a named preset is chosen on a fresh install")
	check(not FileAccess.file_exists(TEST_PATH), "a fresh install writes nothing until something changes")


func t_round_trip() -> void:
	print("-- round trip")
	Settings.set_value("master_volume", 0.35)
	Settings.set_value("binding.p1.grab", {"key": 32, "pad": [0, 1]})
	Settings.set_value("input_hold_to_toggle", true)
	Settings.set_value("player_name", "Rosa")
	check(is_equal_approx(Settings.get_value("master_volume"), 0.35), "a known key reads back")
	check(Settings.get_value("binding.p1.grab") == {"key": 32, "pad": [0, 1]}, "an unknown key with a dictionary reads back")
	var cf := ConfigFile.new()
	check(cf.load(TEST_PATH) == OK, "the settings file was written at once")
	check(cf.get_value("settings", "binding.p1.grab", null) == {"key": 32, "pad": [0, 1]}, "the unknown key is in the file")
	Settings.reload()
	check(is_equal_approx(Settings.get_value("master_volume"), 0.35), "a known key survives a reload")
	check(Settings.get_value("binding.p1.grab") == {"key": 32, "pad": [0, 1]}, "an unknown key survives a reload")
	check(Settings.get_value("input_hold_to_toggle") == true, "an unknown bool survives a reload")
	check(Settings.get_value("player_name") == "Rosa", "the player name survives a reload")
	Settings.set_value("input_bindings", {"kb_a": {"grab": 70}})
	Settings.set_value("input_deadzone", 0.3)
	Settings.set_value("input_vibration", false)
	Settings.set_value("input_toggle_hold", true)
	Settings.reload()
	check(Settings.get_value("input_bindings") == {"kb_a": {"grab": 70}} and is_equal_approx(Settings.get_value("input_deadzone"), 0.3), "input bindings and deadzone survive a reload")
	check(Settings.get_value("input_vibration") == false and Settings.get_value("input_toggle_hold") == true, "input options survive a reload")
	check(Settings.get_value("never_set_key") == null, "a key that was never set reads null")
	Settings.set_value("master_volume", "loud")
	check(is_equal_approx(Settings.get_value("master_volume"), 0.35), "a value of the wrong type is refused")
	Settings.set_value("master_volume", 7.0)
	check(is_equal_approx(Settings.get_value("master_volume"), 1.0), "a number out of range is clamped")
	Settings.set_value("difficulty", 2.0)
	check(Settings.get_value("difficulty") == 2 and typeof(Settings.get_value("difficulty")) == TYPE_INT, "a float for an int key becomes an int")
	Settings.set_value("difficulty", 1)


func t_changed_signal() -> void:
	print("-- changed signal")
	_changes.clear()
	var cb := func(k: String): _changes.push_back(k)
	Settings.changed.connect(cb)
	Settings.set_value("sfx_volume", 0.2)
	check(_changes == ["sfx_volume"], "changed fires once with the key")
	Settings.set_value("sfx_volume", 0.2)
	check(_changes.size() == 1, "setting the same value again is quiet")
	Settings.set_value("something_new", 3)
	check(_changes.has("something_new"), "changed fires for an unknown key too")
	_changes.clear()
	Settings.set_value("msaa", 3)
	check(_changes.has("msaa") and _changes.has("quality_preset"), "a graphics change also announces the preset moved")
	Settings.changed.disconnect(cb)


func t_machine_defaults() -> void:
	print("-- first-run profile")
	var M := Settings
	var pc := M.machine_defaults({"adapter_type": 2, "adapter_name": "NVIDIA GeForce RTX 3060", "screen": Vector2i(2560, 1440)})
	check(pc["quality_preset"] == "high", "a discrete card starts on High")
	var igpu := M.machine_defaults({"adapter_type": 1, "adapter_name": "Intel(R) UHD Graphics", "screen": Vector2i(1920, 1080)})
	check(igpu["quality_preset"] == "medium", "integrated graphics start on Medium")
	var soft := M.machine_defaults({"adapter_type": 0, "adapter_name": "llvmpipe (LLVM 15)", "screen": Vector2i(1920, 1080)})
	check(soft["quality_preset"] == "low", "a software adapter starts on Low")
	var cpu := M.machine_defaults({"adapter_type": 4, "adapter_name": "", "screen": Vector2i.ZERO})
	check(cpu["quality_preset"] == "low", "a CPU adapter starts on Low")
	var deck := M.machine_defaults({"adapter_type": 1, "adapter_name": "AMD Custom GPU 0405 (RADV VANGOGH)", "screen": Vector2i(1280, 800), "steam_deck_hint": true})
	check(deck["quality_preset"] == "medium" and deck["ui_scale"] > 1.0, "a Steam Deck starts on Medium with a bigger interface")
	var small := M.machine_defaults({"adapter_type": 2, "adapter_name": "NVIDIA GeForce RTX 3060", "screen": Vector2i(1280, 800)})
	check(small["quality_preset"] == "high" and not small.has("ui_scale"), "a 1280x800 screen alone is not a Steam Deck")
	var laptop := M.machine_defaults({"adapter_type": 1, "adapter_name": "Intel(R) UHD Graphics", "screen": Vector2i(1366, 768)})
	check(laptop["resolution"] == Vector2i(1280, 720), "a 1366x768 screen starts with a 1280x720 window")
	check(not pc.has("resolution"), "a big screen keeps the default window")
	var hw := Settings.detect_hardware()
	check(hw.has("adapter_type") and hw.has("screen"), "hardware detection works headless")


func t_presets() -> void:
	print("-- presets")
	var rig := LightingRig.new()
	add_child(rig)
	var cam := DioramaCamera.new()
	add_child(cam)
	cam.set_process(false)
	cam._dist = 130.0
	rig.camera = cam
	await frames(2)
	var root := get_tree().root
	for name in Settings.PRESET_NAMES:
		Settings.set_value("quality_preset", name)
		await frames(1)
		var p: Dictionary = Settings.PRESETS[name]
		var all_set := true
		for k in p:
			if not is_equal_approx(float(Settings.get_value(k)), float(p[k])):
				all_set = false
				print("      mismatch ", k, " ", Settings.get_value(k), " vs ", p[k])
		check(all_set and Settings.get_value("quality_preset") == name, "%s sets every graphics value" % name)
		check(root.msaa_3d == p["msaa"], "%s: viewport MSAA is %d" % [name, p["msaa"]])
		check((root.screen_space_aa == Viewport.SCREEN_SPACE_AA_FXAA) == p["fxaa"], "%s: viewport FXAA is %s" % [name, p["fxaa"]])
		check(is_equal_approx(root.scaling_3d_scale, p["render_scale"]), "%s: 3D scale is %.2f" % [name, p["render_scale"]])
		check((root.scaling_3d_mode == Viewport.SCALING_3D_MODE_FSR) == (p["render_scale"] < 0.99), "%s: upscaling only when rendering smaller" % name)
		check(ProjectSettings.get_setting("rendering/lights_and_shadows/directional_shadow/size") == p["shadow_size"], "%s: shadow map %d in the project values" % [name, p["shadow_size"]])
		check(ProjectSettings.get_setting("rendering/anti_aliasing/quality/msaa_3d") == p["msaa"], "%s: project MSAA value" % name)
		check(rig.env.ssao_enabled == (p["ssao_level"] > 0), "%s: environment ambient shadows %s" % [name, p["ssao_level"] > 0])
		check(rig.env.glow_enabled == p["glow"], "%s: environment glow %s" % [name, p["glow"]])
		await frames(1)
		check(is_equal_approx(rig.sun.directional_shadow_max_distance, p["shadow_distance"]), "%s: sun shadows reach %.0f m" % [name, p["shadow_distance"]])
	check(Settings.PRESETS["low"]["render_scale"] < 0.8 and Settings.PRESETS["low"]["msaa"] < Settings.PRESETS["ultra"]["msaa"] and Settings.PRESETS["low"]["shadow_size"] < Settings.PRESETS["ultra"]["shadow_size"], "Low is cheaper than Ultra in every big way")
	rig.queue_free()
	cam.queue_free()
	await frames(1)


func t_custom() -> void:
	print("-- custom")
	Settings.set_value("quality_preset", "ultra")
	check(Settings.get_value("quality_preset") == "ultra", "Ultra selected")
	Settings.set_value("msaa", 1)
	check(Settings.get_value("quality_preset") == "custom", "changing one value makes the preset Custom")
	Settings.set_value("msaa", Settings.PRESETS["ultra"]["msaa"])
	check(Settings.get_value("quality_preset") == "ultra", "putting it back matches the preset again")
	# 2x MSAA breaks the tilt-shift depth of field (whole picture blurred), so it is drawn as 4x then.
	Settings.set_value("msaa", 1)
	Settings.set_value("tilt_shift", true)
	check(Settings.effective_msaa() == 2 and get_tree().root.msaa_3d == 2, "2x MSAA with tilt-shift is drawn as 4x")
	Settings.set_value("tilt_shift", false)
	check(Settings.effective_msaa() == 1 and get_tree().root.msaa_3d == 1, "2x MSAA without tilt-shift stays 2x")
	check(Settings.PRESETS["high"]["msaa"] != 1 or not Settings.PRESETS["high"]["tilt_shift"], "no preset asks for 2x MSAA together with tilt-shift")
	Settings.set_value("quality_preset", "ultra")
	Settings.set_value("render_scale", 0.75)
	check(Settings.get_value("quality_preset") == "custom", "the render scale also makes it Custom")
	Settings.set_value("quality_preset", "custom")
	check(Settings.get_value("quality_preset") == "custom" and is_equal_approx(Settings.get_value("render_scale"), 0.75), "choosing Custom keeps the current values")
	Settings.set_value("quality_preset", "bogus")
	check(Settings.get_value("quality_preset") == "custom", "an unknown preset name is ignored")


func t_legacy_mirrors() -> void:
	print("-- old keys")
	Settings.set_value("fullscreen", true)
	check(Settings.get_value("window_mode") == 1 and Settings.get_value("fullscreen") == true, "fullscreen true means borderless fullscreen")
	Settings.set_value("fullscreen", false)
	check(Settings.get_value("window_mode") == 0 and Settings.get_value("fullscreen") == false, "fullscreen false means windowed")
	Settings.set_value("window_mode", 2)
	check(Settings.get_value("fullscreen") == true, "exclusive fullscreen counts as fullscreen")
	Settings.set_value("window_mode", 0)
	Settings.set_value("quality_preset", "high")
	check(Settings.get_value("sharp_shadows") == true, "sharp shadows read true with a big shadow map")
	Settings.set_value("sharp_shadows", false)
	check(Settings.get_value("shadow_size") == 2048, "turning sharp shadows off shrinks the shadow map")


func t_old_file() -> void:
	print("-- old settings file")
	# What the game wrote before the quality options existed.
	_write_cfg({
		"master_volume": 0.2, "music_volume": 0.5, "sfx_volume": 0.7, "fullscreen": true,
		"tilt_shift": true, "sharp_shadows": false, "player_name": "Zed", "last_address": "10.0.0.7",
		"difficulty": 2, "best_tour": 77,
	})
	Settings.reload()
	check(is_equal_approx(Settings.get_value("master_volume"), 0.2) and is_equal_approx(Settings.get_value("music_volume"), 0.5), "volumes load")
	check(Settings.get_value("player_name") == "Zed" and Settings.get_value("last_address") == "10.0.0.7", "name and address load")
	check(Settings.get_value("difficulty") == 2 and Settings.get_value("best_tour") == 77, "difficulty and best tour load")
	check(Settings.get_value("window_mode") == 1 and Settings.get_value("fullscreen") == true, "old fullscreen becomes borderless fullscreen")
	check(Settings.get_value("shadow_size") == 2048 and Settings.get_value("sharp_shadows") == false, "old sharp shadows off becomes a smaller shadow map")
	check(Settings.get_value("quality_preset") == "custom", "the mix of old choices and the preset reads as Custom")
	check(Settings.get_value("ssao_level") != null and Settings.get_value("msaa") != null, "new options get values")
	# An untouched old file must not turn a Medium machine into Custom.
	_write_cfg({"master_volume": 0.9, "fullscreen": false, "tilt_shift": true, "sharp_shadows": true})
	Settings.reload()
	var m := Settings.machine_defaults(Settings.detect_hardware())
	check(Settings.get_value("quality_preset") == m["quality_preset"], "an untouched old file takes this machine's preset")
	# A hand-damaged file does not break anything.
	_write_cfg({"master_volume": "loud", "ui_scale": 99.0, "resolution": "big", "msaa": 9})
	Settings.reload()
	check(Settings.get_value("master_volume") == Settings.DEFAULTS["master_volume"], "a value of the wrong type in the file is dropped")
	check(is_equal_approx(Settings.get_value("ui_scale"), 1.4) and Settings.get_value("msaa") == 3, "numbers out of range are clamped")
	check(Settings.get_value("resolution") is Vector2i, "a bad resolution falls back")
	_remove_file()
	Settings.reload()


func t_reset() -> void:
	print("-- reset")
	Settings.set_value("shake_scale", 0.2)
	Settings.set_value("reduce_flashing", true)
	Settings.set_value("master_volume", 0.1)
	Settings.set_value("player_name", "Keep")
	Settings.reset_to_defaults("comfort")
	check(Settings.get_value("shake_scale") == 1.0 and Settings.get_value("reduce_flashing") == false, "resetting Comfort restores its values")
	check(is_equal_approx(Settings.get_value("master_volume"), 0.1), "other sections are left alone")
	Settings.set_value("msaa", 3)
	Settings.set_value("glow", false)
	var m := Settings.machine_defaults(Settings.detect_hardware())
	Settings.reset_to_defaults("graphics")
	check(Settings.get_value("quality_preset") == m["quality_preset"] and Settings.get_value("msaa") == m["msaa"] and Settings.get_value("glow") == m["glow"], "resetting Graphics restores this machine's preset")
	Settings.reset_to_defaults("sound")
	check(is_equal_approx(Settings.get_value("master_volume"), 0.9), "resetting Sound restores the volumes")
	Settings.reset_to_defaults("all")
	check(Settings.get_value("player_name") == "Keep", "a full reset keeps who you are")


func t_display() -> void:
	print("-- display")
	var root := get_tree().root
	Settings.set_value("ui_scale", 1.2)
	check(is_equal_approx(root.content_scale_factor, 1.2), "the interface scale reaches the root window")
	Settings.set_value("text_size", 1)
	check(is_equal_approx(root.content_scale_factor, 1.2 * 1.15), "text size multiplies in")
	Settings.set_value("ui_scale", 1.4)
	Settings.set_value("text_size", 2)
	check(root.content_scale_factor <= Settings.MAX_UI_FACTOR + 0.001, "the combined scale is capped")
	Settings.set_value("ui_scale", 1.0)
	Settings.set_value("text_size", 0)
	check(is_equal_approx(root.content_scale_factor, 1.0), "scale back to normal")
	Settings.set_value("max_fps", 60)
	check(Engine.max_fps == 60, "the frame limit reaches the engine")
	Settings.set_value("max_fps", 0)
	check(Engine.max_fps == 0, "unlimited frame rate")
	Settings.set_value("window_mode", 2)
	Settings.set_value("resolution", Vector2i(1280, 720))
	Settings.set_value("vsync", 2)
	Settings.set_value("window_mode", 0)
	check(true, "display changes are safe without a display")
	var res := Settings.resolution_choices()
	check(res.size() >= 4 and res.has(Vector2i(1920, 1080)) and res.has(Vector2i(1280, 720)), "resolution list has the usual sizes (%d)" % res.size())


func t_shake() -> void:
	print("-- shake")
	var cam := DioramaCamera.new()
	add_child(cam)
	Settings.set_value("shake_scale", 1.0)
	cam.add_shake(0.6)
	check(is_equal_approx(cam._shake, 0.6), "full shake at 100%")
	cam._shake = 0.0
	Settings.set_value("shake_scale", 0.5)
	cam.add_shake(0.6)
	check(is_equal_approx(cam._shake, 0.3), "half shake at 50%")
	cam._shake = 0.0
	Settings.set_value("shake_scale", 0.0)
	cam.add_shake(0.6)
	check(cam._shake == 0.0, "no shake at 0%")
	Settings.set_value("shake_scale", 1.0)
	cam.queue_free()
	await frames(1)


func t_lighting_rig() -> void:
	print("-- lighting rig")
	var rig := LightingRig.new()
	add_child(rig)
	var builder := RestaurantBuilder.new()
	add_child(builder)
	var glass := MeshInstance3D.new()
	glass.mesh = BoxMesh.new()
	builder.add_child(glass)
	builder.window_glass.push_back(glass)
	rig.builder = builder
	await frames(2)
	rig.set_hour(12.0, true)
	var target = rig._target
	rig.set_hour(12.005)
	check(is_same(rig._target, target), "a tiny change of hour does no new work")
	rig.set_hour(12.1)
	check(not is_same(rig._target, target), "a visible step of the hour is picked up")
	var before := Models._materials.size()
	var h := 7.0
	while h < 23.0:
		rig.set_hour(h, true)
		h += 0.013
	var made := Models._materials.size() - before
	check(made <= 18, "sweeping a whole day makes few window materials (%d)" % made)
	# Settled, it should stop moving things.
	rig.set_hour(15.0, true)
	await frames(3)
	check(rig._settled, "the rig comes to rest")
	var energy := rig.sun.light_energy
	await frames(3)
	check(rig.sun.light_energy == energy, "and stays put")
	var rot := rig.sun.rotation_degrees
	rig.set_hour(15.5)
	check(not rig._settled, "a new hour starts easing")
	await get_tree().create_timer(4.0).timeout
	check(rig._settled and not rig.sun.rotation_degrees.is_equal_approx(rot), "easing finishes")
	# Reduced flashing skips the opening flash.
	Settings.set_value("reduce_flashing", true)
	rig.env.adjustment_brightness = 1.0
	rig.flash_open()
	check(rig.env.adjustment_brightness == 1.0, "no opening flash when flashing is reduced")
	Settings.set_value("reduce_flashing", false)
	rig.flash_open()
	check(rig.env.adjustment_brightness > 1.0, "an opening flash otherwise")
	rig.queue_free()
	builder.queue_free()
	await frames(1)


func t_camera() -> void:
	print("-- camera")
	var cam := DioramaCamera.new()
	add_child(cam)
	var mover := Node3D.new()
	add_child(mover)
	mover.position = Vector3(5, 0, 5)
	cam.targets.assign([mover])
	cam.set_building_rect(Rect2(0, 0, 20, 10))
	await get_tree().create_timer(4.0).timeout
	check(cam._settled, "the camera comes to rest when nothing moves")
	var pos := cam.global_position
	await frames(5)
	check(cam.global_position == pos and cam._settled, "and does no work while it stays still")
	mover.position = Vector3(14, 0, 6)
	await frames(2)
	check(not cam._settled, "a moving player wakes it up")
	await get_tree().create_timer(4.0).timeout
	check(cam._settled and not cam.global_position.is_equal_approx(pos), "it follows and settles again")
	cam.tilt_shift = false
	cam._update_dof()
	check(not cam._attrs.dof_blur_far_enabled, "turning the tilt-shift off reaches the camera")
	cam.queue_free()
	mover.queue_free()
	await frames(1)


func t_panel() -> void:
	print("-- settings screen")
	SettingsPanel.register_tab("Test tab", func() -> Control: return UITheme.label("hello", 16))
	SettingsPanel.register_tab("Test tab", func() -> Control: return UITheme.label("hello again", 16))
	var panel := SettingsPanel.make(true)
	add_child(panel)
	await frames(2)
	check(panel._titles.size() == 7 and panel._titles[0] == "Display" and panel._titles[6] == "Test tab", "the built-in tabs plus a registered one (registering twice replaces)")
	var backs := [0]
	panel.back_requested.connect(func(): backs[0] += 1)
	panel._back_btn.pressed.emit()
	check(backs[0] == 1, "Back asks to close")
	var all_ok := true
	for i in panel._titles.size():
		panel._show_tab(i)
		await frames(2)
		panel._fit()
		var pg: Control = panel._pages[i]
		var visible_count := 0
		for p in panel._pages:
			if p and p.visible:
				visible_count += 1
		var ms := panel.get_combined_minimum_size()
		if pg == null or visible_count != 1 or ms.x > 700.0 or ms.y > 800.0:
			all_ok = false
			print("      tab ", panel._titles[i], " min size ", ms)
	check(all_ok, "every tab shows alone and fits a 1280x800 screen")
	# The Controls tab shows something even without the controls package.
	check(panel._pages[4] != null, "the Controls tab has content")
	# Reaching and changing a value with left/right.
	panel._show_tab(0)
	await frames(2)
	var steppers: Array = []
	_find(panel._pages[0], steppers)
	check(steppers.size() == 5, "the Display tab has 5 pickers (%d)" % steppers.size())
	var vsync = steppers[2]
	check(vsync.button.focus_mode != Control.FOCUS_NONE and vsync._left.focus_mode == Control.FOCUS_NONE, "a picker is one focus stop; its arrows are for the mouse")
	Settings.set_value("vsync", 1)
	var right := InputEventAction.new()
	right.action = "ui_right"
	right.pressed = true
	vsync.button.gui_input.emit(right)
	check(Settings.get_value("vsync") == 2, "pressing right on a picker changes the setting")
	var left := InputEventAction.new()
	left.action = "ui_left"
	left.pressed = true
	vsync.button.gui_input.emit(left)
	vsync.button.gui_input.emit(left)
	check(Settings.get_value("vsync") == 0, "pressing left steps back, and stops at the end")
	# The screen follows changes made elsewhere (a preset flips the pickers).
	panel._show_tab(1)
	await frames(2)
	var gsteppers: Array = []
	_find(panel._pages[1], gsteppers)
	check(gsteppers.size() == 11, "the Graphics tab has 11 pickers (%d)" % gsteppers.size())
	Settings.set_value("quality_preset", "low")
	check(gsteppers[0].options[gsteppers[0].index][1] == "low" and gsteppers[2].options[gsteppers[2].index][1] == 0, "choosing a preset moves the other pickers")
	Settings.set_value("glow", true)
	check(gsteppers[0].options[gsteppers[0].index][1] == "custom", "changing one shows Custom in the preset picker")
	# The sliders.
	panel._show_tab(2)
	await frames(2)
	var sliders: Array = []
	_find_sliders(panel._pages[2], sliders)
	check(sliders.size() == 3, "the Sound tab has 3 sliders")
	sliders[0].value = 0.45
	check(is_equal_approx(Settings.get_value("master_volume"), 0.45), "a slider changes its setting")
	panel.queue_free()
	await frames(1)


func _find(n: Node, out: Array) -> void:
	for c in n.get_children():
		if c.get_script() != null and c.has_signal("picked"):
			out.push_back(c)
		else:
			_find(c, out)


func _find_sliders(n: Node, out: Array) -> void:
	for c in n.get_children():
		if c is HSlider:
			out.push_back(c)
		else:
			_find_sliders(c, out)
