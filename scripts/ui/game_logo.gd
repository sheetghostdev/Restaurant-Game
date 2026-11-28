class_name GameLogo
extends Control
## The "Mise en Chaos" wordmark, drawn in code: "MISE EN" in paper letters on
## a teal kitchen-ticket ribbon, and "CHAOS" in big cream slab letters that
## have been knocked about (each one tipped and nudged), with a tomato-red
## extruded edge and an ink outline. A flying tomato slice, a curl of steam
## and a few speed lines say the rest. Scales to whatever size it is given
## (designed at 600 × 300).

const BASE := Vector2(600, 300)
const TOMATO := Color("d24a3c")
const TOMATO_DEEP := Color("9e2f25")

## 0..1: how far the letters have tumbled in (the title screen animates it).
var settle := 1.0:
	set(v):
		settle = clampf(v, 0.0, 1.0)
		queue_redraw()
## Draw a drop shade under the whole mark (for busy backdrops).
var backed := true


func _init() -> void:
	custom_minimum_size = BASE
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		queue_redraw()


func _draw() -> void:
	var k := minf(size.x / BASE.x, size.y / BASE.y)
	if k <= 0.0:
		return
	var o := (size - BASE * k) * 0.5
	var ink := UITheme.INK
	var disp := UITheme.font("display")
	# --- The ribbon with "MISE EN" ---------------------------------------
	var rib := Rect2(o + Vector2(70, 18) * k, Vector2(330, 74) * k)
	var tail := 34.0 * k
	var notch := 16.0 * k
	var drop := Vector2(0, 7) * k
	for pass_i in 2:
		var off := drop if pass_i == 0 else Vector2.ZERO
		var col := Color(ink, 0.35) if pass_i == 0 else UITheme.ACCENT
		# Tails behind the ribbon, folded down.
		var lt := PackedVector2Array([rib.position + Vector2(-tail, 14 * k), rib.position + Vector2(18 * k, 14 * k),
			rib.position + Vector2(18 * k, rib.size.y + 14 * k), rib.position + Vector2(-tail, rib.size.y + 14 * k),
			rib.position + Vector2(-tail + notch, rib.size.y * 0.5 + 14 * k)])
		var rt := PackedVector2Array()
		for p in lt:
			rt.push_back(Vector2(rib.position.x * 2.0 + rib.size.x - p.x, p.y))
		for poly in [lt, rt]:
			var pp := PackedVector2Array()
			for p in poly:
				pp.push_back(p + off)
			draw_colored_polygon(pp, col.darkened(0.35) if pass_i == 1 else col)
			if pass_i == 1:
				_outline(pp, ink, 3.0 * k)
		var body := PackedVector2Array([rib.position + off, Vector2(rib.end.x, rib.position.y) + off, rib.end + off, Vector2(rib.position.x, rib.end.y) + off])
		draw_colored_polygon(body, col)
		if pass_i == 1:
			_outline(body, ink, 3.5 * k)
	# Ticket perforation along the ribbon's top and bottom.
	var x := rib.position.x + 12 * k
	while x < rib.end.x - 8 * k:
		draw_circle(Vector2(x, rib.position.y + 9 * k), 2.2 * k, Color(UITheme.CARD, 0.55))
		draw_circle(Vector2(x, rib.end.y - 9 * k), 2.2 * k, Color(UITheme.CARD, 0.55))
		x += 14 * k
	var fs1 := int(round(40 * k))
	var t1 := "MISE  EN"
	var w1 := disp.get_string_size(t1, HORIZONTAL_ALIGNMENT_LEFT, -1, fs1).x
	var p1 := Vector2(rib.get_center().x - w1 * 0.5, rib.get_center().y + fs1 * 0.36)
	draw_string_outline(disp, p1, t1, HORIZONTAL_ALIGNMENT_LEFT, -1, fs1, int(6 * k), ink)
	draw_string(disp, p1, t1, HORIZONTAL_ALIGNMENT_LEFT, -1, fs1, UITheme.CARD)
	# --- "CHAOS", knocked about -------------------------------------------
	var fs2 := int(round(142 * k))
	var letters := "CHAOS"
	var tilt := [-7.0, 4.0, -3.0, 6.0, -5.0]
	var lift := [6.0, -8.0, 4.0, -10.0, 2.0]
	var widths: Array[float] = []
	var total := 0.0
	var track := -4.0 * k
	for ch in letters:
		var cw := disp.get_string_size(ch, HORIZONTAL_ALIGNMENT_LEFT, -1, fs2).x
		widths.push_back(cw)
		total += cw + track
	total -= track
	var cx := o.x + BASE.x * k * 0.5 - total * 0.5 + 6 * k
	var base_y := o.y + 262 * k
	var ext := Vector2(5, 9) * k   # the extruded edge
	for i in letters.length():
		var ch := letters[i]
		var cw: float = widths[i]
		var s := settle
		var ang := deg_to_rad(float(tilt[i]) * (0.4 + 0.6 * s) + (1.0 - s) * (18.0 if i % 2 == 0 else -18.0))
		var pivot := Vector2(cx + cw * 0.5, base_y - fs2 * 0.32 + float(lift[i]) * k - (1.0 - s) * 60.0 * k * (1.0 + i * 0.2))
		var local := Vector2(-cw * 0.5, fs2 * 0.32)
		draw_set_transform(pivot, ang, Vector2.ONE)
		# Extrusion: a few steps of tomato, then the ink outline, then cream.
		for st in range(5, 0, -1):
			var e := ext * (float(st) / 5.0)
			draw_string_outline(disp, local + e, ch, HORIZONTAL_ALIGNMENT_LEFT, -1, fs2, int(14 * k), ink)
		for st in range(5, 0, -1):
			var e2 := ext * (float(st) / 5.0)
			draw_string(disp, local + e2, ch, HORIZONTAL_ALIGNMENT_LEFT, -1, fs2, TOMATO if st < 5 else TOMATO_DEEP)
		draw_string_outline(disp, local, ch, HORIZONTAL_ALIGNMENT_LEFT, -1, fs2, int(12 * k), ink)
		draw_string(disp, local, ch, HORIZONTAL_ALIGNMENT_LEFT, -1, fs2, UITheme.CARD)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		cx += cw + track
	# --- Flying bits ------------------------------------------------------
	if settle > 0.6:
		var a := clampf((settle - 0.6) / 0.4, 0.0, 1.0)
		# A tomato slice flying off the top right.
		var tc := o + Vector2(540, 120) * k
		draw_circle(tc, 25 * k, Color(ink, a))
		draw_circle(tc, 21 * k, Color(TOMATO, a))
		draw_circle(tc, 15 * k, Color("f07a5e", a))
		for j in 6:
			var ang2 := TAU * j / 6.0 + 0.3
			draw_line(tc, tc + Vector2(cos(ang2), sin(ang2)) * 14 * k, Color(TOMATO, a), 2.0 * k, true)
			draw_circle(tc + Vector2(cos(ang2), sin(ang2)) * 9 * k, 2.4 * k, Color("f6e2a0", a))
		# Speed lines behind it.
		for j in 3:
			var y := tc.y - 14 * k + j * 13 * k
			draw_line(Vector2(tc.x - 70 * k + j * 8 * k, y + 6 * k), Vector2(tc.x - 36 * k, y), Color(ink, a), 4.0 * k, true)
		# Three short wisps of steam rising off the ribbon.
		for wsp in 3:
			var sc := o + Vector2(300 + wsp * 26, 14) * k
			var pts := PackedVector2Array()
			for j in 10:
				var t := j / 9.0
				pts.push_back(sc + Vector2(sin(t * PI * 1.6 + wsp) * 4.5 * k, -t * (22.0 + wsp % 2 * 8.0) * k))
			draw_polyline(pts, Color(ink, a * 0.85), 6.0 * k, true)
			draw_polyline(pts, Color(UITheme.CARD, a), 2.5 * k, true)
		# A couple of crumbs knocked off the C.
		var cc := o + Vector2(48, 168) * k
		for j in 3:
			var q := cc + Vector2(-j * 15, j * 18 - 8) * k
			draw_rect(Rect2(q - Vector2(5, 5) * k, Vector2(10, 10) * k), Color(ink, a))
			draw_rect(Rect2(q - Vector2(3, 3) * k, Vector2(6, 6) * k), Color(UITheme.GOLD, a))


func _outline(poly: PackedVector2Array, col: Color, w: float) -> void:
	var pts := poly.duplicate()
	pts.push_back(poly[0])
	draw_polyline(pts, col, w, true)
