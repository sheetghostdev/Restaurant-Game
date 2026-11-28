class_name UINav
extends Control
## Menus with a keyboard or a gamepad alone. One of these sits on top of the
## HUD and of the title screen. It
##   - remembers which device drove the menus last, so button hints show the
##     keys or the pad buttons actually in use (UINav.device);
##   - draws a focus ring around whatever has focus, so the selection is
##     always obvious, whatever the control's own style (hidden while the
##     mouse is in use, steady with Settings.reduce_flashing());
##   - puts focus back on the topmost open panel when a navigation press
##     finds nothing focused, so focus is never lost when a panel opens or
##     closes.

## The device whose buttons menu hints show: Inputs.KB_A or a pad
## (Inputs.PAD_BASE + n).
static var device := 0
## The mouse was used last: no focus ring.
static var pointer := false
## Goes up whenever `device` changes; hint bars rebuild when it moves.
static var revision := 0

const RING := Color("f2b630")
const NAV_ACTIONS := ["ui_up", "ui_down", "ui_left", "ui_right", "ui_focus_next", "ui_focus_prev", "ui_accept"]

## The panels this ring can return focus to, topmost last: [Control, ...]
## registered by screens (UINav.track(panel)).
var _panels: Array = []
var _t := 0.0
var _rect := Rect2()
var _shown := false


static func attach(parent: Control) -> UINav:
	if Inputs.p1_device >= 0 and revision == 0:
		set_device(Inputs.p1_device)
	var n := UINav.new()
	n.name = "UINav"
	parent.add_child(n)
	return n


## The UINav above `n`, if any.
static func find_for(n: Node) -> UINav:
	var p := n
	while p:
		var u := p.get_node_or_null("UINav") as UINav
		if u:
			return u
		p = p.get_parent()
	return null


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	focus_mode = Control.FOCUS_NONE
	process_mode = Node.PROCESS_MODE_ALWAYS
	z_index = 100


## A panel that should get focus back when nothing has it while it is open.
func track(panel: Control) -> void:
	if not _panels.has(panel):
		_panels.push_back(panel)


static func set_device(dev: int, by_pointer := false) -> void:
	pointer = by_pointer
	if dev >= 0 and dev != device:
		device = dev
		revision += 1


func _input(event: InputEvent) -> void:
	if event is InputEventMouseButton or (event is InputEventMouseMotion and (event as InputEventMouseMotion).relative.length() > 2.0):
		pointer = true
		return
	if event is InputEventKey and event.is_pressed():
		set_device(Inputs.KB_A)
	elif event is InputEventJoypadButton and event.is_pressed():
		set_device(Inputs.PAD_BASE + event.device)
	elif event is InputEventJoypadMotion and absf((event as InputEventJoypadMotion).axis_value) > 0.5:
		set_device(Inputs.PAD_BASE + event.device)
	else:
		return
	# A navigation press with nothing focused: focus the topmost open panel.
	if get_viewport().gui_get_focus_owner() == null:
		for a in NAV_ACTIONS:
			if event.is_action_pressed(a):
				if refocus():
					get_viewport().set_input_as_handled()
				break


## Focus the first focusable control of the topmost visible tracked panel.
## Returns true if it found one.
func refocus() -> bool:
	for i in range(_panels.size() - 1, -1, -1):
		var p = _panels[i]
		if not is_instance_valid(p):
			_panels.remove_at(i)
			continue
		if (p as Control).is_visible_in_tree():
			var f := first_focusable(p)
			if f:
				f.grab_focus()
				return true
	return false


static func first_focusable(n: Node) -> Control:
	for c in n.get_children():
		if c is Control and (c as Control).is_visible_in_tree():
			var cc := c as Control
			if cc.focus_mode == Control.FOCUS_ALL and not (cc is BaseButton and (cc as BaseButton).disabled):
				return cc
			var r := first_focusable(cc)
			if r:
				return r
	return null


func _process(delta: float) -> void:
	_t += delta
	var f := get_viewport().gui_get_focus_owner()
	var show := f != null and not pointer and f.is_visible_in_tree() and f.get_canvas() == get_canvas()
	var r := Rect2()
	if show:
		r = get_global_transform().affine_inverse() * f.get_global_rect()
		show = r.size.x > 2.0 and r.size.y > 2.0
	if show != _shown or r != _rect or (show and not _calm()):
		_shown = show
		_rect = r
		queue_redraw()


static func _calm() -> bool:
	return Settings.reduce_flashing() if Settings else false


func _draw() -> void:
	if not _shown:
		return
	var pulse := 0.0 if _calm() else (sin(_t * 5.0) * 0.5 + 0.5)
	var g := 4.0 + pulse * 2.0
	var r := _rect.grow(g)
	var sb := StyleBoxFlat.new()
	sb.draw_center = false
	sb.border_color = RING
	sb.set_border_width_all(3)
	sb.set_corner_radius_all(14)
	sb.anti_aliasing = true
	sb.draw(get_canvas_item(), r)
	var sb2 := StyleBoxFlat.new()
	sb2.draw_center = false
	sb2.border_color = Color(UITheme.INK, 0.8)
	sb2.set_border_width_all(1)
	sb2.set_corner_radius_all(16)
	sb2.anti_aliasing = true
	sb2.draw(get_canvas_item(), r.grow(2.0))
	# A pointer at the left edge: the selection reads even in greyscale.
	var y := r.get_center().y
	var x := r.position.x - 4.0
	draw_colored_polygon(PackedVector2Array([Vector2(x - 11, y - 8), Vector2(x, y), Vector2(x - 11, y + 8)]), RING)
	draw_polyline(PackedVector2Array([Vector2(x - 11, y - 8), Vector2(x, y), Vector2(x - 11, y + 8), Vector2(x - 11, y - 8)]), UITheme.INK, 1.5, true)


# -----------------------------------------------------------------------------
# Button hints for menus
# -----------------------------------------------------------------------------

## The keys or pad buttons for a menu verb on the device in use:
## "accept", "back", "tabs_left", "tabs_right", or a game action name.
static func glyph_for(verb: String, h := 24.0) -> Control:
	var pad := device >= Inputs.PAD_BASE
	match verb:
		"accept":
			return InputGlyph.for_code(device, JOY_BUTTON_A if pad else KEY_ENTER, h)
		"back":
			return InputGlyph.for_code(device, JOY_BUTTON_B if pad else KEY_ESCAPE, h)
		"tabs_left":
			return InputGlyph.for_code(device, JOY_BUTTON_LEFT_SHOULDER if pad else KEY_PAGEUP, h)
		"tabs_right":
			return InputGlyph.for_code(device, JOY_BUTTON_RIGHT_SHOULDER if pad else KEY_PAGEDOWN, h)
	return InputGlyph.make(device if pad else Inputs.KB_A, verb, h)


## A row of button hints, [[verb, "words"], ...], that follows the device in
## use. On a dark backdrop pass `on_dark`.
static func hint_bar(items: Array, on_dark := false) -> HintBar:
	var b := HintBar.new()
	b.items = items
	b.on_dark = on_dark
	return b


class HintBar extends HBoxContainer:
	var items: Array = []
	var on_dark := false
	var _rev := -1

	func _ready() -> void:
		add_theme_constant_override("separation", 14)
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		_rebuild()

	func set_items(it: Array) -> void:
		items = it
		_rebuild()

	func _process(_d: float) -> void:
		if _rev != UINav.revision:
			_rebuild()

	func _rebuild() -> void:
		_rev = UINav.revision
		for c in get_children():
			remove_child(c)
			c.queue_free()
		for it in items:
			var h := HBoxContainer.new()
			h.add_theme_constant_override("separation", 6)
			h.mouse_filter = Control.MOUSE_FILTER_IGNORE
			h.add_child(UINav.glyph_for(String(it[0])))
			var l := UITheme.label(String(it[1]), UITheme.CAPTION, "bold", UITheme.CARD if on_dark else UITheme.INK_SOFT)
			if on_dark:
				UITheme.over_scene(l, 6)
			l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			h.add_child(l)
			add_child(h)
