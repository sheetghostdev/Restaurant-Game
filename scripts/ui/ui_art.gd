class_name UIArt
## Procedurally generated textures used by billboards and the HUD (speech
## bubbles, soft circles, rounded panels). Cached on first use.

static var _cache := {}


static func bubble() -> Texture2D:
	if _cache.has("bubble"):
		return _cache["bubble"]
	var w := 160
	var h := 128
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var ink := Pal.UI_INK
	var paper := Color("fffaf0")
	var r := 34.0
	var body := Rect2(6, 6, w - 12, h - 34)
	for y in h:
		for x in w:
			var p := Vector2(x + 0.5, y + 0.5)
			var d := _rounded_rect_sd(p, body, r)
			# Tail
			var tail := _tri_sd(p, Vector2(w * 0.42, body.end.y - 4), Vector2(w * 0.58, body.end.y - 4), Vector2(w * 0.47, h - 4))
			d = minf(d, tail)
			if d < -5.0:
				img.set_pixel(x, y, paper)
			elif d < 0.0:
				img.set_pixel(x, y, ink)
			elif d < 1.0:
				img.set_pixel(x, y, Color(ink.r, ink.g, ink.b, 1.0 - d))
	var tex := ImageTexture.create_from_image(img)
	_cache["bubble"] = tex
	return tex


static func circle(color: Color, size := 64, outline := 0.0, outline_color := Color.BLACK) -> Texture2D:
	var key := "circle_%s_%d_%f_%s" % [color.to_html(), size, outline, outline_color.to_html()]
	if _cache.has(key):
		return _cache[key]
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var c := Vector2(size, size) * 0.5
	var rad := size * 0.5 - 1.0
	for y in size:
		for x in size:
			var d := Vector2(x + 0.5, y + 0.5).distance_to(c) - rad
			var col := color
			if outline > 0.0 and d > -outline:
				col = outline_color
			var a := clampf(-d, 0.0, 1.0)
			img.set_pixel(x, y, Color(col.r, col.g, col.b, col.a * a))
	var tex := ImageTexture.create_from_image(img)
	_cache[key] = tex
	return tex


static func soft_dot(size := 64) -> Texture2D:
	var key := "soft_%d" % size
	if _cache.has(key):
		return _cache[key]
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var c := Vector2(size, size) * 0.5
	for y in size:
		for x in size:
			var t := clampf(1.0 - Vector2(x + 0.5, y + 0.5).distance_to(c) / (size * 0.5), 0.0, 1.0)
			img.set_pixel(x, y, Color(1, 1, 1, t * t))
	var tex := ImageTexture.create_from_image(img)
	_cache[key] = tex
	return tex


static func _rounded_rect_sd(p: Vector2, r: Rect2, rad: float) -> float:
	var c := r.get_center()
	var hs := r.size * 0.5 - Vector2(rad, rad)
	var q := (p - c).abs() - hs
	return Vector2(maxf(q.x, 0), maxf(q.y, 0)).length() + minf(maxf(q.x, q.y), 0.0) - rad


static func _tri_sd(p: Vector2, a: Vector2, b: Vector2, c: Vector2) -> float:
	# Approximate signed distance: negative inside the triangle.
	var e := [[a, b], [b, c], [c, a]]
	var inside := true
	var dmin := INF
	for pair in e:
		var p0: Vector2 = pair[0]
		var p1: Vector2 = pair[1]
		var edge := p1 - p0
		var t := clampf((p - p0).dot(edge) / edge.length_squared(), 0.0, 1.0)
		dmin = minf(dmin, p.distance_to(p0 + edge * t))
		if edge.cross(p - p0) < 0.0:
			inside = false
	return -dmin if inside else dmin


## A small drawn sign, so a state never rests on colour alone: "warn" (amber
## triangle, !), "bad" (red circle, !), "tip" (teal circle, i), "info" (ink
## circle, i), "box" (an empty tick box), "tick" (a ticked box), "lock" (a
## padlock), "new" (a gold burst), "ok" (green circle, tick), "no" (red
## circle, cross).
class Glyph extends Control:
	var kind := "info":
		set(v):
			kind = v
			queue_redraw()
	var px := 20.0

	static func make(k: String, h := 20.0) -> Glyph:
		var g := Glyph.new()
		g.kind = k
		g.px = h
		g.custom_minimum_size = Vector2(h, h)
		g.mouse_filter = Control.MOUSE_FILTER_IGNORE
		g.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		return g

	func _draw() -> void:
		var s := minf(size.x, size.y)
		var c := size * 0.5
		var ink := Pal.UI_INK
		var lw := maxf(1.5, s * 0.09)
		match kind:
			"warn":
				var pts := PackedVector2Array([c + Vector2(0, -s * 0.47), c + Vector2(s * 0.5, s * 0.42), c + Vector2(-s * 0.5, s * 0.42)])
				draw_colored_polygon(pts, ink)
				var inner := PackedVector2Array([c + Vector2(0, -s * 0.3), c + Vector2(s * 0.36, s * 0.33), c + Vector2(-s * 0.36, s * 0.33)])
				draw_colored_polygon(inner, Pal.UI_WARN)
				_bang(c + Vector2(0, s * 0.06), s * 0.62, ink)
			"bad", "tip", "info", "ok", "no":
				var fills := {"bad": Pal.UI_BAD, "tip": Pal.UI_ACCENT, "info": ink, "ok": Pal.UI_GOOD, "no": Pal.UI_BAD}
				var fill: Color = fills[kind]
				draw_circle(c, s * 0.5, ink)
				draw_circle(c, s * 0.5 - lw, fill)
				var pc := Color("fffaf0")
				match kind:
					"bad": _bang(c, s * 0.7, pc)
					"ok": draw_polyline(PackedVector2Array([c + Vector2(-s * 0.22, 0), c + Vector2(-s * 0.05, s * 0.17), c + Vector2(s * 0.24, -s * 0.18)]), pc, lw * 1.5, true)
					"no":
						draw_line(c - Vector2(s, s) * 0.17, c + Vector2(s, s) * 0.17, pc, lw * 1.5, true)
						draw_line(c + Vector2(-s, s) * 0.17, c + Vector2(s, -s) * 0.17, pc, lw * 1.5, true)
					_:
						draw_circle(c + Vector2(0, -s * 0.2), s * 0.08, pc)
						draw_rect(Rect2(c + Vector2(-s * 0.07, -s * 0.06), Vector2(s * 0.14, s * 0.32)), pc)
			"box", "tick":
				var r := Rect2(c - Vector2(s, s) * 0.42, Vector2(s, s) * 0.84)
				draw_rect(r, ink)
				draw_rect(r.grow(-lw), Pal.UI_ACCENT if kind == "tick" else Color("fffaf0"))
				if kind == "tick":
					draw_polyline(PackedVector2Array([c + Vector2(-s * 0.24, 0), c + Vector2(-s * 0.06, s * 0.18), c + Vector2(s * 0.26, -s * 0.2)]), Color("fffaf0"), lw * 1.4, true)
			"lock":
				var body := Rect2(c + Vector2(-s * 0.36, -s * 0.06), Vector2(s * 0.72, s * 0.52))
				draw_arc(c + Vector2(0, -s * 0.08), s * 0.24, PI, TAU, 16, ink, lw * 1.6, true)
				draw_rect(body, ink)
				draw_rect(body.grow(-lw), Color("b3a696"))
				draw_circle(body.get_center(), s * 0.08, ink)
			"new":
				var pts2 := PackedVector2Array()
				for i in 16:
					var a := TAU * i / 16.0 - PI / 2.0
					var rr := s * (0.5 if i % 2 == 0 else 0.36)
					pts2.push_back(c + Vector2(cos(a), sin(a)) * rr)
				draw_colored_polygon(pts2, ink)
				var pts3 := PackedVector2Array()
				for p in pts2:
					pts3.push_back(c + (p - c) * 0.8)
				draw_colored_polygon(pts3, Pal.UI_STAR)
			_:
				draw_circle(c, s * 0.3, ink)

	func _bang(c: Vector2, h: float, col: Color) -> void:
		var w := maxf(2.0, h * 0.18)
		draw_rect(Rect2(c + Vector2(-w * 0.5, -h * 0.45), Vector2(w, h * 0.5)), col)
		draw_circle(c + Vector2(0, h * 0.28), w * 0.6, col)
