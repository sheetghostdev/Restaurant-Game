class_name InputGlyph
extends Control
## A button prompt drawn in code: a keycap for keyboard keys, a coloured round
## face button, a pill for shoulders, triggers and menu buttons, a cross for
## the d-pad. Shows the real current binding and redraws when it changes.

const XBOX_FACE := {
	JOY_BUTTON_A: Color("4fa34a"), JOY_BUTTON_B: Color("d2463a"),
	JOY_BUTTON_X: Color("2f6fcf"), JOY_BUTTON_Y: Color("e0b02a"),
}
const PS_SYMBOL := {
	JOY_BUTTON_A: Color("8fb8ee"), JOY_BUTTON_B: Color("ee7a76"),
	JOY_BUTTON_X: Color("e08fcb"), JOY_BUTTON_Y: Color("5cc8ab"),
}
const INK := Color("2e2622")
const PAPER := Color("f6eedf")

var device := 0
var action := ""
## A fixed code instead of an action's binding (the controls screen).
var code := -1
var height := 26.0
## Draw lighter, e.g. for a prompt that isn't available right now.
var dim := false

var _kind := "key"          ## key | face | pill | dpad
var _code := -1
var _style: StringName = &""
var _text := ""


static func make(dev: int, act: String, h := 26.0) -> InputGlyph:
	var g := InputGlyph.new()
	g.device = dev
	g.action = act
	g.height = h
	g.refresh()
	return g


static func for_code(dev: int, c: int, h := 26.0) -> InputGlyph:
	var g := InputGlyph.new()
	g.device = dev
	g.code = c
	g.height = h
	g.refresh()
	return g


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	size_flags_vertical = Control.SIZE_SHRINK_CENTER
	if not Inputs.bindings_changed.is_connected(refresh):
		Inputs.bindings_changed.connect(refresh)
	refresh()


func refresh() -> void:
	var scheme := Inputs.scheme_of(device)
	_code = code
	if _code < 0:
		var codes := Inputs.binding_codes(device, action)
		_code = codes[0] if not codes.is_empty() else -1
	_style = Inputs.pad_style(device) if scheme == "pad" else &""
	_text = Inputs.code_label(scheme, _code, _style) if _code >= 0 else "?"
	if scheme != "pad":
		_kind = "key"
	elif _code >= JOY_BUTTON_DPAD_UP and _code <= JOY_BUTTON_DPAD_RIGHT:
		_kind = "dpad"
	elif _code >= JOY_BUTTON_A and _code <= JOY_BUTTON_Y:
		_kind = "face"
	else:
		_kind = "pill"
	var w := height
	if _kind == "key":
		if _arrow() == Vector2.ZERO:
			w = maxf(height, _text_width(_font_size()) + height * 0.5)
	elif _kind == "pill":
		w = maxf(height * 1.3, _text_width(_font_size()) + height * 0.6)
	custom_minimum_size = Vector2(w, height)
	tooltip_text = _text
	queue_redraw()


func label_text() -> String:
	return _text


func _font() -> Font:
	return UITheme.font("bold")


func _font_size() -> int:
	var n := _text.length()
	var k := 0.56 if n <= 1 else (0.5 if n <= 3 else 0.44)
	return maxi(8, int(round(height * k)))


func _text_width(fs: int) -> float:
	return _font().get_string_size(_text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x


## Arrow keys draw an arrow instead of a word.
func _arrow() -> Vector2:
	match _code:
		KEY_UP: return Vector2.UP
		KEY_DOWN: return Vector2.DOWN
		KEY_LEFT: return Vector2.LEFT
		KEY_RIGHT: return Vector2.RIGHT
	return Vector2.ZERO


func _draw() -> void:
	var r := Rect2(Vector2.ZERO, size)
	var a := 0.45 if dim else 1.0
	match _kind:
		"key": _draw_key(r, a)
		"face": _draw_face(r, a)
		"dpad": _draw_dpad(r, a)
		_: _draw_pill(r, a)


func _centered_text(r: Rect2, col: Color, fs: int) -> void:
	var f := _font()
	var ts := f.get_string_size(_text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs)
	var base := r.position + Vector2((r.size.x - ts.x) * 0.5, (r.size.y + f.get_ascent(fs) - f.get_descent(fs)) * 0.5)
	draw_string(f, base, _text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)


func _box(r: Rect2, bg: Color, border: Color, radius: float, bottom: float) -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_corner_radius_all(int(radius))
	sb.border_width_bottom = int(bottom)
	sb.border_width_left = 1
	sb.border_width_right = 1
	sb.border_width_top = 1
	sb.anti_aliasing = true
	sb.draw(get_canvas_item(), r)


func _draw_key(r: Rect2, a: float) -> void:
	# A keycap: dark top, a deeper bottom edge so it reads as a key.
	_box(r, Color(INK, a), Color(INK.darkened(0.45), a), height * 0.22, maxf(2.0, height * 0.12))
	var arrow := _arrow()
	var inner := Rect2(r.position, Vector2(r.size.x, r.size.y - height * 0.1))
	if arrow != Vector2.ZERO:
		var c := inner.get_center()
		var s := height * 0.24
		var side := Vector2(-arrow.y, arrow.x)
		draw_colored_polygon(PackedVector2Array([c + arrow * s, c - arrow * s * 0.6 + side * s, c - arrow * s * 0.6 - side * s]), Color(PAPER, a))
		return
	_centered_text(inner, Color(PAPER, a), _font_size())


func _draw_face(r: Rect2, a: float) -> void:
	var c := r.get_center()
	var rad := minf(r.size.x, r.size.y) * 0.5
	match _style:
		&"playstation":
			draw_circle(c, rad, Color(INK, a))
			_ps_symbol(c, rad * 0.46, Color(PS_SYMBOL.get(_code, PAPER), a))
		&"nintendo":
			draw_circle(c, rad, Color(INK, a))
			draw_arc(c, rad - 1.5, 0, TAU, 32, Color(PAPER, 0.35 * a), 1.5, true)
			_centered_text(r, Color(PAPER, a), _font_size())
		_:
			var col: Color = XBOX_FACE.get(_code, Color("8a8a8a"))
			draw_circle(c, rad, Color(INK, a))
			draw_circle(c, rad - maxf(1.5, height * 0.07), Color(col, a))
			_centered_text(r, Color(INK if _code == JOY_BUTTON_Y else Color.WHITE, a), _font_size())


func _ps_symbol(c: Vector2, s: float, col: Color) -> void:
	var w := maxf(2.0, s * 0.32)
	match _code:
		JOY_BUTTON_A:
			draw_line(c + Vector2(-s, -s) * 0.8, c + Vector2(s, s) * 0.8, col, w, true)
			draw_line(c + Vector2(-s, s) * 0.8, c + Vector2(s, -s) * 0.8, col, w, true)
		JOY_BUTTON_B:
			draw_arc(c, s * 0.85, 0, TAU, 28, col, w, true)
		JOY_BUTTON_X:
			draw_rect(Rect2(c - Vector2(s, s) * 0.75, Vector2(s, s) * 1.5), col, false, w)
		_:
			var pts := PackedVector2Array([c + Vector2(0, -s * 0.95), c + Vector2(s * 0.9, s * 0.65), c + Vector2(-s * 0.9, s * 0.65), c + Vector2(0, -s * 0.95)])
			draw_polyline(pts, col, w, true)


func _draw_pill(r: Rect2, a: float) -> void:
	_box(r, Color(INK, a), Color(INK.darkened(0.45), a), height * 0.5, maxf(2.0, height * 0.1))
	_centered_text(Rect2(r.position, Vector2(r.size.x, r.size.y - height * 0.06)), Color(PAPER, a), _font_size())


func _draw_dpad(r: Rect2, a: float) -> void:
	var c := r.get_center()
	var arm := r.size.y * 0.47
	var t := r.size.y * 0.3
	var col := Color(INK, a)
	draw_rect(Rect2(c - Vector2(t * 0.5, arm), Vector2(t, arm * 2.0)), col)
	draw_rect(Rect2(c - Vector2(arm, t * 0.5), Vector2(arm * 2.0, t)), col)
	var dir := Vector2.ZERO
	match _code:
		JOY_BUTTON_DPAD_UP: dir = Vector2.UP
		JOY_BUTTON_DPAD_DOWN: dir = Vector2.DOWN
		JOY_BUTTON_DPAD_LEFT: dir = Vector2.LEFT
		JOY_BUTTON_DPAD_RIGHT: dir = Vector2.RIGHT
	var tip := c + dir * arm * 0.62
	draw_rect(Rect2(tip - Vector2(t, t) * 0.32, Vector2(t, t) * 0.64), Color(PAPER, a))
