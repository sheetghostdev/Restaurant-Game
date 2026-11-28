class_name SandboxPanel
extends PanelContainer
## The test kitchen's tools, on the left of the screen: a clear "TEST
## KITCHEN" banner, time (pause, 1x, 2x, 4x), test tables (guest type and
## order), fill the tickets, close the doors, stock up, save, reset, and the
## layout code (copy it, or paste a friend's). Clicks work at any time; from
## the pause menu ("Test kitchen tools") it takes the keyboard or gamepad
## focus and the characters stand still until "Done".

var hud: HUD
var _body: VBoxContainer
var _fold: Button
var _guests: OptionButton
var _dish: OptionButton
var _code: LineEdit
var _speed_btns := {}
var _done: Button
var _controls: Array[Control] = []
var _built_for := ""


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	add_theme_stylebox_override("panel", UITheme.card(Color("fff2cf"), Pal.UI_ACCENT, 12, 4))
	custom_minimum_size = Vector2(300, 0)
	visible = false
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	add_child(v)
	var head := HBoxContainer.new()
	v.add_child(head)
	head.add_child(UITheme.heading("TEST KITCHEN", 24, Pal.UI_ACCENT))
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(sp)
	_fold = _btn("Tools ▾", _toggle, 15)
	head.add_child(_fold)
	v.add_child(UITheme.label("Everything is free. No rent, no clock.", 14, "bold", Pal.UI_INK_SOFT))
	_body = VBoxContainer.new()
	_body.add_theme_constant_override("separation", 6)
	v.add_child(_body)


func _btn(text: String, cb: Callable, size := 15) -> Button:
	var b := UITheme.button(text, cb, size)
	b.focus_mode = Control.FOCUS_NONE
	_controls.push_back(b)
	return b


func sandbox() -> Sandbox:
	return hud.world.sandbox if hud and hud.world else null


func _process(_delta: float) -> void:
	var sb := sandbox()
	var on := sb != null and sb.active and not hud.results.visible
	visible = on
	if not on:
		return
	var key := "%s|%s" % [hud.world.format.id if hud.world.format else "", RecipeManager.menu]
	if key != _built_for:
		_built_for = key
		_build()
	for k in _speed_btns:
		(_speed_btns[k] as Button).set_pressed_no_signal(is_equal_approx(float(k), sb.speed))
	# Bottom left: clear of the clock card, the alerts and the ticket rail.
	position = Vector2(18, get_viewport_rect().size.y - size.y - 18.0)


func _build() -> void:
	for c in _body.get_children():
		c.queue_free()
	_controls = _controls.filter(func(c): return is_instance_valid(c) and c == _fold)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	row.add_child(UITheme.label("Time", 15, "bold"))
	for s in Sandbox.SPEEDS:
		var x := float(s)
		var b := _btn("Pause" if x == 0.0 else "%dx" % int(x), func(): sandbox().command("speed", str(x)), 14)
		b.toggle_mode = true
		_speed_btns[x] = b
		row.add_child(b)
	_body.add_child(row)
	var r2 := HBoxContainer.new()
	r2.add_theme_constant_override("separation", 4)
	_guests = OptionButton.new()
	_guests.focus_mode = Control.FOCUS_NONE
	_guests.add_theme_font_size_override("font_size", 14)
	for a in hud.world.format.archetypes:
		var ad := Content.archetype(a)
		if ad:
			_guests.add_item(ad.display_name)
			_guests.set_item_metadata(_guests.item_count - 1, String(a))
	_controls.push_back(_guests)
	r2.add_child(_guests)
	_dish = OptionButton.new()
	_dish.focus_mode = Control.FOCUS_NONE
	_dish.add_theme_font_size_override("font_size", 14)
	_dish.add_item("Any dish")
	_dish.set_item_metadata(0, "")
	for rid in RecipeManager.menu:
		var rd := Content.recipe(rid)
		if rd:
			_dish.add_item(rd.display_name)
			_dish.set_item_metadata(_dish.item_count - 1, String(rid))
	_controls.push_back(_dish)
	r2.add_child(_dish)
	_body.add_child(r2)
	var r3 := HBoxContainer.new()
	r3.add_theme_constant_override("separation", 4)
	r3.add_child(_btn("Send a test table", _send))
	r3.add_child(_btn("Fill the tickets", func(): sandbox().command("fill")))
	_body.add_child(r3)
	var r4 := HBoxContainer.new()
	r4.add_theme_constant_override("separation", 4)
	r4.add_child(_btn("Close doors", func(): sandbox().command("close")))
	r4.add_child(_btn("Stock up", func(): sandbox().command("stock")))
	r4.add_child(_btn("Save", func(): sandbox().command("save")))
	r4.add_child(_btn("Reset", _reset))
	_body.add_child(r4)
	var r5 := HBoxContainer.new()
	r5.add_theme_constant_override("separation", 4)
	_code = LineEdit.new()
	_code.placeholder_text = "Layout code"
	_code.custom_minimum_size = Vector2(120, 0)
	_code.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_code.add_theme_font_size_override("font_size", 13)
	_code.focus_entered.connect(func(): sandbox().modal = true)
	_code.focus_exited.connect(_code_left)
	r5.add_child(_code)
	r5.add_child(_btn("Copy", _copy, 14))
	r5.add_child(_btn("Load", _import, 14))
	_body.add_child(r5)
	_done = _btn("Done", close_modal, 16)
	_done.visible = false
	_body.add_child(_done)


func _code_left() -> void:
	if sandbox() and (_done == null or not _done.visible):
		sandbox().modal = false


func _toggle() -> void:
	_body.visible = not _body.visible
	_fold.text = "Tools ▾" if _body.visible else "Tools ▸"
	reset_size()


func _send() -> void:
	var a := String(_guests.get_item_metadata(_guests.selected)) if _guests.selected >= 0 else ""
	var d := String(_dish.get_item_metadata(_dish.selected)) if _dish.selected >= 0 else ""
	sandbox().command("table", a, d)


var _reset_armed := false


func _reset() -> void:
	if not _reset_armed:
		_reset_armed = true
		Events.notify("Press Reset again to start this kitchen over", &"warning")
		get_tree().create_timer(3.0, true, false, true).timeout.connect(func(): _reset_armed = false)
		return
	_reset_armed = false
	sandbox().command("reset")


## Exports the layout: shown in the box and copied to the clipboard.
func _copy() -> void:
	var code := sandbox().export_code()
	_code.text = code
	DisplayServer.clipboard_set(code)
	Events.notify("Layout code copied (%d letters): paste it to a friend" % code.length(), &"info")


func _import() -> void:
	var code := _code.text.strip_edges()
	if code == "":
		code = DisplayServer.clipboard_get().strip_edges()
	if Sandbox.decode(code).is_empty():
		Events.notify("That layout code doesn't work. Check it was copied whole.", &"warning")
		return
	sandbox().send_code(code)


## From the pause menu: keyboard and gamepad can reach every tool.
func open_modal() -> void:
	if sandbox() == null:
		return
	sandbox().modal = true
	if not _body.visible:
		_toggle()
	for c in _controls:
		if is_instance_valid(c):
			c.focus_mode = Control.FOCUS_ALL
	_done.visible = true
	var first := _speed_btns.get(1.0) as Button
	if first:
		first.grab_focus.call_deferred()


func close_modal() -> void:
	if sandbox():
		sandbox().modal = false
	for c in _controls:
		if is_instance_valid(c):
			c.focus_mode = Control.FOCUS_NONE
	if _done:
		_done.visible = false
	var f := get_viewport().gui_get_focus_owner()
	if f:
		f.release_focus()


func _unhandled_input(event: InputEvent) -> void:
	if visible and sandbox() and sandbox().modal and event.is_action_pressed("ui_cancel"):
		close_modal()
		get_viewport().set_input_as_handled()
