class_name ControlsPanel
extends VBoxContainer
## The controls screen: rebind every action for the left-hand keyboard, the
## right-hand keyboard and controllers, plus the input options. Pick a row,
## press the new key or button. Works entirely with a controller.
## Self-contained: the settings screen loads it as its "Controls" tab.

const SCHEMES := [["kb_a", "Keyboard (left)"], ["kb_b", "Keyboard (right)"], ["pad", "Controller"]]
const CAPTURE_TIMEOUT := 6.0

var scheme := "kb_a"
var _tabs: HBoxContainer
var _rows: VBoxContainer
var _status: Label
var _capture := {}           ## {"action", "button", "t"} while waiting for a press
var _row_buttons := {}       ## action -> Button
var _dz_value: Label


static func make() -> Control:
	var p := ControlsPanel.new()
	p._build()
	return p


func _build() -> void:
	add_theme_constant_override("separation", 8)
	custom_minimum_size = Vector2(520, 0)
	_tabs = HBoxContainer.new()
	_tabs.add_theme_constant_override("separation", 8)
	add_child(_tabs)
	var group := ButtonGroup.new()
	for s in SCHEMES:
		var b := UITheme.button(s[1], _pick_scheme.bind(s[0]), 17)
		b.toggle_mode = true
		b.button_group = group
		b.button_pressed = s[0] == scheme
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.name = String(s[0])
		_tabs.add_child(b)
	var help := UITheme.label("Choose an action, then press the new key or button. Esc cancels.", 15, "regular", Pal.UI_INK_SOFT)
	help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(help)
	_rows = VBoxContainer.new()
	_rows.add_theme_constant_override("separation", 4)
	add_child(_rows)
	_status = UITheme.label("", 15, "bold", Pal.UI_WARN)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.custom_minimum_size = Vector2(480, 0)
	add_child(_status)
	_build_options()
	var resets := HBoxContainer.new()
	resets.add_theme_constant_override("separation", 8)
	add_child(resets)
	resets.add_child(UITheme.button("Reset this tab", func():
		Inputs.reset_bindings(scheme)
		_status.text = "%s set back to the defaults." % _scheme_title()
		_rebuild_rows(), 17))
	resets.add_child(UITheme.button("Reset all controls", func():
		Inputs.reset_bindings()
		_status.text = "Every control is back to its default."
		_rebuild_rows(), 17))
	_rebuild_rows()


func _build_options() -> void:
	add_child(HSeparator.new())
	var tg := CheckBox.new()
	tg.text = "Tap once for long jobs (chopping, washing) instead of holding"
	tg.button_pressed = Inputs.toggle_hold()
	tg.toggled.connect(func(on): Inputs.set_option("input_toggle_hold", on))
	add_child(tg)
	var dh := HBoxContainer.new()
	var dl := UITheme.label("Stick deadzone", 17, "bold")
	dl.custom_minimum_size = Vector2(160, 0)
	dh.add_child(dl)
	var s := HSlider.new()
	s.min_value = 0.05
	s.max_value = 0.45
	s.step = 0.01
	s.value = Inputs.deadzone()
	s.custom_minimum_size = Vector2(220, 24)
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	dh.add_child(s)
	_dz_value = UITheme.label("%d%%" % roundi(Inputs.deadzone() * 100.0), 17, "bold", Pal.UI_INK_SOFT)
	_dz_value.custom_minimum_size = Vector2(50, 0)
	dh.add_child(_dz_value)
	s.value_changed.connect(func(v: float):
		_dz_value.text = "%d%%" % roundi(v * 100.0)
		Inputs.set_option("input_deadzone", v))
	add_child(dh)
	var vb := CheckBox.new()
	vb.text = "Controller vibration"
	vb.button_pressed = Inputs.vibration_on()
	vb.toggled.connect(func(on):
		Inputs.set_option("input_vibration", on)
		if on:
			for jp in Input.get_connected_joypads():
				Input.start_joy_vibration(jp, 0.4, 0.2, 0.15))
	add_child(vb)


## Gives keyboard/controller focus to the first tab (call when shown).
func focus_first() -> void:
	var b := _tabs.get_node_or_null(scheme) as Button
	if b:
		b.grab_focus()


func _scheme_title() -> String:
	for s in SCHEMES:
		if s[0] == scheme:
			return s[1]
	return ""


func _pick_scheme(s: String) -> void:
	_cancel_capture()
	scheme = s
	_status.text = ""
	_rebuild_rows()


func _glyph_device() -> int:
	match scheme:
		"kb_b": return Inputs.KB_B
		"pad":
			var pads := Input.get_connected_joypads()
			return Inputs.PAD_BASE + (pads[0] if not pads.is_empty() else 0)
	return Inputs.KB_A


func _rebuild_rows(focus_action := "") -> void:
	for c in _rows.get_children():
		_rows.remove_child(c)
		c.queue_free()
	_row_buttons.clear()
	if scheme == "pad":
		_rows.add_child(UITheme.label("Move: left stick or d-pad", 16, "regular", Pal.UI_INK_SOFT))
	var dev := _glyph_device()
	for action in Inputs.scheme_actions(scheme):
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 10)
		var l := UITheme.label(String(Inputs.ACTION_NAMES.get(action, action)), 17, "bold")
		l.custom_minimum_size = Vector2(220, 0)
		h.add_child(l)
		var b := Button.new()
		b.custom_minimum_size = Vector2(240, 36)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.pressed.connect(_start_capture.bind(action))
		b.focus_entered.connect(func(): Audio.play_ui(&"ui_move", -6.0))  # hook: W1
		var inner := HBoxContainer.new()
		inner.add_theme_constant_override("separation", 6)
		inner.mouse_filter = Control.MOUSE_FILTER_IGNORE
		inner.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		inner.offset_left = 10
		inner.alignment = BoxContainer.ALIGNMENT_BEGIN
		b.add_child(inner)
		var codes := Inputs.scheme_codes(scheme, action)
		for i in mini(codes.size(), 3):
			var g := InputGlyph.for_code(dev, codes[i], 24.0)
			inner.add_child(g)
		h.add_child(b)
		_rows.add_child(h)
		_row_buttons[action] = b
	if focus_action != "" and _row_buttons.has(focus_action):
		_focus_later.call_deferred(_row_buttons[focus_action])


func _focus_later(b: Button) -> void:
	if is_instance_valid(b) and b.is_inside_tree():
		b.grab_focus()


func _start_capture(action: String) -> void:
	_cancel_capture()
	var b: Button = _row_buttons.get(action)
	if b == null:
		return
	Audio.play_ui(&"rebind_listen")  # hook: W1
	_capture = {"action": action, "button": b, "t": Time.get_ticks_msec()}
	Inputs.capturing = true
	for c in b.get_children():
		c.visible = false
	b.text = "Press a button…" if scheme == "pad" else "Press a key…"
	set_process_input(true)
	set_process(true)


func _cancel_capture() -> void:
	if _capture.is_empty():
		return
	var action: String = _capture["action"]
	_capture = {}
	Inputs.capturing = false
	_rebuild_rows(action)


func is_capturing() -> bool:
	return not _capture.is_empty()


func _process(_delta: float) -> void:
	if not _capture.is_empty() and Time.get_ticks_msec() - int(_capture["t"]) > CAPTURE_TIMEOUT * 1000.0:
		_cancel_capture()


func _input(event: InputEvent) -> void:
	if _capture.is_empty() or not event.is_pressed() or event.is_echo():
		return
	if Time.get_ticks_msec() - int(_capture["t"]) < 150:
		return
	var action: String = _capture["action"]
	if event is InputEventMouseButton:
		_cancel_capture()
		return
	if event is InputEventKey:
		get_viewport().set_input_as_handled()
		var k := (event as InputEventKey).physical_keycode
		if k == KEY_ESCAPE and (scheme == "pad" or action != "pause"):
			_cancel_capture()
			return
		if scheme != "pad":
			assign(action, k)
		return
	if scheme != "pad":
		return
	if event is InputEventJoypadButton:
		get_viewport().set_input_as_handled()
		assign(action, (event as InputEventJoypadButton).button_index)
	elif event is InputEventJoypadMotion:
		var m := event as InputEventJoypadMotion
		if (m.axis == JOY_AXIS_TRIGGER_LEFT or m.axis == JOY_AXIS_TRIGGER_RIGHT) and m.axis_value > 0.6:
			get_viewport().set_input_as_handled()
			assign(action, 100 + m.axis)


## Binds `code` to `action` in the current tab and reports what moved.
func assign(action: String, code: int) -> void:
	_capture = {}
	Inputs.capturing = false
	var res := Inputs.set_binding(scheme, action, code)
	var key_name := Inputs.code_label(scheme, code, Inputs.pad_style(_glyph_device()))
	var msg := "%s: %s." % [String(Inputs.ACTION_NAMES.get(action, action)), key_name]
	if String(res["swapped"]) != "":
		var other: String = res["swapped"]
		var now := Inputs.scheme_codes(scheme, other)
		msg += " It was on %s, which is now %s." % [String(Inputs.ACTION_NAMES.get(other, other)).to_lower(),
			Inputs.code_label(scheme, now[0], Inputs.pad_style(_glyph_device())) if not now.is_empty() else "unbound"]
	if String(res["warning"]) != "":
		msg += " " + String(res["warning"])
	_status.text = msg
	_status.add_theme_color_override("font_color", Pal.UI_WARN if String(res["warning"]) != "" or String(res["swapped"]) != "" else Pal.UI_GOOD)
	Audio.play_ui(&"rebind_done")  # hook: W1
	_rebuild_rows(action)


func status_text() -> String:
	return _status.text


func _exit_tree() -> void:
	if not _capture.is_empty():
		Inputs.capturing = false
