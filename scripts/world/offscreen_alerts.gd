class_name OffscreenAlerts
extends Control
## Arrows at the edge of the screen pointing to anything important that is
## happening off screen: a fire, a walkout, a jammed machine. Something on
## screen gets no arrow (you can already see it). Drawn by FeedbackFX's layer.

const KINDS := {
	&"fire": {"color": Color("ff6a2b"), "text": "FIRE"},
	&"walkout": {"color": Color("d24a3c"), "text": "LEAVING"},
	&"jam": {"color": Color("e3b23c"), "text": "JAM"},
	&"smoke": {"color": Color("8a8580"), "text": "SMOKE"},
}
const INSET := 46.0

var fx: FeedbackFX
var _markers: Array = []
var _t := 0.0
var _font: Font


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_font = load("res://art/fonts/Rubik-Bold.ttf")


func _process(delta: float) -> void:
	_t += delta
	var had := not _markers.is_empty()
	refresh()
	if had or not _markers.is_empty():
		queue_redraw()


## Works out which alerts need an arrow and where it sits.
func refresh() -> void:
	_markers.clear()
	if fx == null or fx.world == null or fx.world.camera == null:
		return
	var cam := fx.world.camera
	if not cam.is_inside_tree():
		return
	var safe := cam.safe_rect().grow(-INSET)
	if safe.size.x <= 0.0 or safe.size.y <= 0.0:
		return
	var c := safe.get_center()
	for a in fx.active_alerts():
		var pos: Vector3 = a["pos"]
		if cam.sees(pos, 8.0):
			continue
		var sp := cam.unproject_position(pos)
		if cam.is_position_behind(pos):
			sp = c - (sp - c) * 1000.0
		var d := sp - c
		if d.length() < 1.0:
			d = Vector2(0, -1)
		var half := safe.size * 0.5
		var k := minf(half.x / maxf(absf(d.x), 0.001), half.y / maxf(absf(d.y), 0.001))
		_markers.push_back({"kind": a["kind"], "at": c + d * minf(k, 1.0), "dir": d.normalized(), "pos": pos})


func markers() -> Array:
	refresh()
	return _markers.duplicate()


func _draw() -> void:
	var calm := Settings.reduce_flashing()
	for m in _markers:
		var info: Dictionary = KINDS.get(m["kind"], {"color": Color("e39b2c"), "text": "!"})
		var col: Color = info["color"]
		var at: Vector2 = m["at"]
		var dir: Vector2 = m["dir"]
		var pulse := 1.0 if calm else 1.0 + 0.12 * sin(_t * 7.0)
		var r := 24.0 * pulse
		# The pointer: a triangle sticking out of the badge toward the event.
		var tip := at + dir * (r + 16.0)
		var side := Vector2(-dir.y, dir.x)
		draw_colored_polygon(PackedVector2Array([tip, at + dir * (r - 4.0) + side * 13.0, at + dir * (r - 4.0) - side * 13.0]), col.darkened(0.1))
		draw_circle(at, r + 3.0, Color(0.12, 0.1, 0.09, 0.85))
		draw_circle(at, r, col)
		_symbol(m["kind"], at, r * 0.62)
		var text: String = info["text"]
		var fs := 15
		var w := _font.get_string_size(text, HORIZONTAL_ALIGNMENT_CENTER, -1, fs).x
		var lp := at - dir * (r + 14.0) + Vector2(-w * 0.5, 5.0)
		draw_string_outline(_font, lp, text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 5, Color(0.12, 0.1, 0.09, 0.9))
		draw_string(_font, lp, text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color.WHITE)


## A simple white sign inside the badge: a flame, a walking-away arrow, a cog.
func _symbol(kind: StringName, at: Vector2, s: float) -> void:
	var w := Color.WHITE
	match kind:
		&"fire":
			draw_colored_polygon(PackedVector2Array([at + Vector2(0, -s), at + Vector2(s * 0.55, -s * 0.1), at + Vector2(s * 0.6, s * 0.45), at + Vector2(0, s * 0.85), at + Vector2(-s * 0.6, s * 0.45), at + Vector2(-s * 0.5, -s * 0.15), at + Vector2(-s * 0.15, s * 0.05)]), w)
			draw_circle(at + Vector2(0, s * 0.4), s * 0.28, Color("ffb347"))
		&"walkout":
			draw_line(at + Vector2(-s * 0.7, 0), at + Vector2(s * 0.5, 0), w, s * 0.32)
			draw_colored_polygon(PackedVector2Array([at + Vector2(s * 0.85, 0), at + Vector2(s * 0.25, -s * 0.55), at + Vector2(s * 0.25, s * 0.55)]), w)
		&"jam":
			draw_circle(at, s * 0.62, w)
			for i in 6:
				var a := TAU * i / 6.0
				draw_line(at + Vector2(cos(a), sin(a)) * s * 0.5, at + Vector2(cos(a), sin(a)) * s * 0.95, w, s * 0.3)
			draw_circle(at, s * 0.25, KINDS[&"jam"]["color"])
		_:
			draw_line(at + Vector2(0, -s * 0.7), at + Vector2(0, s * 0.25), w, s * 0.3)
			draw_circle(at + Vector2(0, s * 0.62), s * 0.17, w)
