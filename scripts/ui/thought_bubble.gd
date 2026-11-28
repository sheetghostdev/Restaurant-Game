class_name ThoughtBubble
extends Node3D
## Camera-facing bubble above a guest: what they want and how they feel,
## readable at a glance from across the room.
##
## Each need has its own *shape* as well as its own colour, so nothing rests
## on colour alone: a cloud of dots while reading the menu, a teal speech
## bubble with "!" when ready to order, the actual 3D dishes they are waiting
## for, a spiky red burst when they storm out, a coin when paying, a heart
## when delighted. A patience dial (a pie that empties) sits on the corner
## while they wait; when it runs low the bubble shakes and a "!" badge
## appears (steady, without shaking, with Settings.reduce_flashing()). With
## Settings.colorblind_assist() the dial also gets tick marks and the low
## state a hatched ring. A trail of dots runs down to the head, so two
## bubbles side by side never leave doubt about whose is whose.

const PX := 0.0068          ## world metres per texture pixel (bubble 0.82 m wide)
const TEX_W := 120
const TEX_H := 96
const DIAL_STEPS := 12
const LOW := 0.3

static var _tex := {}

var code := ""
var patience := -1.0
var _models: Node3D
var _spr: Sprite3D
var _dial: Sprite3D
var _alert: Label3D
var _spin := 0.0
var _shake := 0.0
var _step := -2
var _cb := false


static func make(c: String) -> ThoughtBubble:
	var b := ThoughtBubble.new()
	b._build(c)
	return b


## Does this kind of bubble show a patience dial?
static func has_dial(c: String) -> bool:
	return c == "order" or c == "wait" or c.begins_with("r:")


func _build(c: String) -> void:
	code = c
	_cb = Settings.colorblind_assist() if Settings else false
	var kind := "speech"
	var paper := Color("fffaf0")
	var ink := Pal.UI_INK
	match c:
		"think":
			kind = "cloud"
		"order":
			paper = Pal.UI_ACCENT
		"angry":
			kind = "burst"
			paper = Pal.UI_BAD
		"pay":
			paper = Color("bfe3b0")
		"happy":
			paper = Color("ffd6e4")
		"wait":
			paper = Color("ffe9a8")
	_spr = Sprite3D.new()
	_spr.texture = _bubble_tex(kind, paper, ink)
	_spr.pixel_size = PX
	_spr.render_priority = 1
	_spr.shaded = false
	_spr.alpha_cut = SpriteBase3D.ALPHA_CUT_DISABLED
	add_child(_spr)
	# The trail of dots down to the head: whose bubble this is.
	for i in 2:
		var dot := Sprite3D.new()
		dot.texture = _dot_tex(paper, ink)
		dot.pixel_size = PX * (0.9 - i * 0.3)
		dot.shaded = false
		dot.render_priority = 1
		dot.position = Vector3(-0.03 - i * 0.03, -0.42 - i * 0.13, 0.0)
		add_child(dot)
	_models = Node3D.new()
	_models.position = Vector3(0, 0.07, 0.12)
	add_child(_models)
	if c.begins_with("r:"):
		var codes := c.substr(2).split(",", false)
		var n := codes.size()
		var sc := 1.0 if n <= 1 else 0.74
		for i in n:
			var o := RecipeManager.parse_code(codes[i])
			var r := Content.recipe(o["recipe"])
			if r == null:
				continue
			var m := DishPlating.make_order_model(r, o["extras"])
			m.scale = Vector3.ONE * sc
			m.position = Vector3((i - (n - 1) * 0.5) * 0.28, -0.07, 0)
			m.rotation.x = deg_to_rad(38)
			_models.add_child(m)
		_spr.scale = Vector3(maxf(1.0, n * 0.72), 1, 1)
	elif c == "happy":
		var heart := Sprite3D.new()
		heart.texture = _heart_tex()
		heart.pixel_size = PX * 0.9
		heart.shaded = false
		heart.render_priority = 2
		heart.position = Vector3(0, 0.07, 0.01)
		add_child(heart)
	else:
		var lbl := Label3D.new()
		lbl.font = load("res://art/fonts/AlfaSlabOne-Regular.ttf")
		lbl.font_size = 80
		lbl.pixel_size = 0.0048
		lbl.render_priority = 2
		lbl.position = Vector3(0, 0.07, 0.01)
		lbl.outline_size = 0
		lbl.modulate = ink
		match c:
			"think":
				lbl.text = "..."
				lbl.position.y = 0.1
			"order":
				lbl.text = "!"
				lbl.modulate = Color.WHITE
			"angry":
				lbl.text = "!!"
				lbl.modulate = Color.WHITE
			"pay":
				lbl.text = "$"
				lbl.modulate = Color("2f6a3a")
			"wait":
				lbl.text = "?"
			_:
				lbl.text = c
		add_child(lbl)
	if has_dial(c):
		_dial = Sprite3D.new()
		_dial.pixel_size = PX * 1.35
		_dial.shaded = false
		_dial.render_priority = 3
		_dial.position = Vector3(0.36 * _spr.scale.x, 0.24, 0.03)
		add_child(_dial)
		_alert = Label3D.new()
		_alert.font = load("res://art/fonts/AlfaSlabOne-Regular.ttf")
		_alert.font_size = 64
		_alert.pixel_size = 0.0045
		_alert.text = "!"
		_alert.modulate = Color.WHITE
		_alert.outline_modulate = Pal.UI_BAD
		_alert.outline_size = 22
		_alert.render_priority = 4
		_alert.position = _dial.position + Vector3(-0.2, 0.06, 0.02)
		_alert.visible = false
		add_child(_alert)
		set_patience(1.0)


## 0 (out of patience) .. 1 (just started waiting).
func set_patience(p: float) -> void:
	patience = clampf(p, 0.0, 1.0)
	if _dial == null:
		return
	var step := int(ceil(patience * DIAL_STEPS))
	if step == _step:
		return
	_step = step
	_dial.texture = _dial_tex(step, _cb)
	_alert.visible = patience < LOW


func is_low() -> bool:
	return _dial != null and patience < LOW


func _ready() -> void:
	if _models:
		DishPlating.apply_colors(_models)


func _process(delta: float) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam:
		global_basis = cam.global_basis
	if _models:
		_spin += delta
		for c in _models.get_children():
			(c as Node3D).rotation.y = sin(_spin * 1.5) * 0.4
	# Running out of patience: a nervous shake (none with reduced flashing).
	var calm: bool = Settings.reduce_flashing() if Settings else false
	if is_low() and not calm:
		_shake += delta
		_spr.position.x = sin(_shake * 30.0) * 0.025 * (1.0 - patience / LOW + 0.3)
	elif _spr.position.x != 0.0:
		_spr.position.x = 0.0


# -----------------------------------------------------------------------------
# Textures (drawn once, cached)
# -----------------------------------------------------------------------------

static func _rrect_sd(p: Vector2, r: Rect2, rad: float) -> float:
	var c := r.get_center()
	var h := r.size * 0.5 - Vector2(rad, rad)
	var q := (p - c).abs() - h
	return Vector2(maxf(q.x, 0.0), maxf(q.y, 0.0)).length() + minf(maxf(q.x, q.y), 0.0) - rad


static func _tri_sd(p: Vector2, a: Vector2, b: Vector2, c: Vector2) -> float:
	var d := INF
	for e in [[a, b], [b, c], [c, a]]:
		var p0: Vector2 = e[0]
		var ed: Vector2 = (e[1] as Vector2) - p0
		var t := clampf((p - p0).dot(ed) / ed.length_squared(), 0.0, 1.0)
		d = minf(d, (p - (p0 + ed * t)).length())
	var d1 := (b - a).cross(p - a)
	var d2 := (c - b).cross(p - b)
	var d3 := (a - c).cross(p - c)
	var neg := d1 < 0.0 or d2 < 0.0 or d3 < 0.0
	var pos := d1 > 0.0 or d2 > 0.0 or d3 > 0.0
	return -d if not (neg and pos) else d


static func _paint(img: Image, x: int, y: int, d: float, paper: Color, ink: Color, edge: float) -> void:
	if d < -edge:
		img.set_pixel(x, y, paper)
	elif d < 0.0:
		img.set_pixel(x, y, ink)
	elif d < 1.0:
		img.set_pixel(x, y, Color(ink.r, ink.g, ink.b, 1.0 - d))


static func _bubble_tex(kind: String, paper: Color, ink: Color) -> Texture2D:
	var key := "b_%s_%s" % [kind, paper.to_html()]
	if _tex.has(key):
		return _tex[key]
	var img := Image.create(TEX_W, TEX_H, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var body := Rect2(4, 4, TEX_W - 8, TEX_H - 26)
	var cen := body.get_center()
	for y in TEX_H:
		for x in TEX_W:
			var p := Vector2(x + 0.5, y + 0.5)
			var d := 0.0
			match kind:
				"burst":
					var v := (p - cen) / Vector2(body.size.x * 0.5, body.size.y * 0.5 + 6)
					var a := atan2(v.y, v.x)
					var rr := 0.86 + 0.14 * cos(a * 11.0)
					d = (v.length() - rr) * body.size.y * 0.5
				"cloud":
					d = INF
					for k in 7:
						var ang := TAU * k / 7.0
						var cc := cen + Vector2(cos(ang) * body.size.x * 0.33, sin(ang) * body.size.y * 0.27)
						d = minf(d, p.distance_to(cc) - body.size.y * 0.3)
					d = minf(d, p.distance_to(cen) - body.size.y * 0.42)
				_:
					d = _rrect_sd(p, body, 26.0)
					var tail := _tri_sd(p, Vector2(TEX_W * 0.4, body.end.y - 4), Vector2(TEX_W * 0.56, body.end.y - 4), Vector2(TEX_W * 0.46, TEX_H - 3))
					d = minf(d, tail)
			_paint(img, x, y, d, paper, ink, 4.0)
	var tex := ImageTexture.create_from_image(img)
	_tex[key] = tex
	return tex


static func _dot_tex(paper: Color, ink: Color) -> Texture2D:
	var key := "dot_%s" % paper.to_html()
	if _tex.has(key):
		return _tex[key]
	var n := 20
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	for y in n:
		for x in n:
			_paint(img, x, y, Vector2(x + 0.5, y + 0.5).distance_to(Vector2(n, n) * 0.5) - n * 0.42, paper, ink, 3.0)
	var tex := ImageTexture.create_from_image(img)
	_tex[key] = tex
	return tex


## A pie that empties as patience runs out. Green, then amber, then red; in
## colour-blind mode it also gets ticks, and the low state a hatched rim.
static func _dial_tex(step: int, cb: bool) -> Texture2D:
	var key := "dial_%d_%s" % [step, cb]
	if _tex.has(key):
		return _tex[key]
	var n := 44
	var frac := float(step) / DIAL_STEPS
	var fill := Pal.UI_GOOD if frac > 0.6 else (Pal.UI_WARN if frac > LOW else Pal.UI_BAD)
	var ink := Pal.UI_INK
	var paper := Color("fffaf0")
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var c := Vector2(n, n) * 0.5
	var r := n * 0.5 - 1.5
	for y in n:
		for x in n:
			var p := Vector2(x + 0.5, y + 0.5)
			var v := p - c
			var dist := v.length()
			var d := dist - r
			if d >= 1.0:
				continue
			if d > -3.0:
				_paint(img, x, y, d, paper, ink, 3.0)
				if cb and frac <= LOW and int(x + y) % 4 < 2 and d < -0.5:
					img.set_pixel(x, y, Pal.UI_BAD)
				continue
			# Angle clockwise from the top, 0..1.
			var a := fposmod(atan2(v.x, -v.y) / TAU, 1.0)
			var col := fill if a <= frac else paper
			if cb and fposmod(a * 4.0, 1.0) < 0.04 and dist > r * 0.55:
				col = ink
			if dist < 2.5:
				col = ink
			img.set_pixel(x, y, col)
	var tex := ImageTexture.create_from_image(img)
	_tex[key] = tex
	return tex


static func _heart_tex() -> Texture2D:
	if _tex.has("heart"):
		return _tex["heart"]
	var n := 56
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	for y in n:
		for x in n:
			var p := (Vector2(x + 0.5, y + 0.5) - Vector2(n * 0.5, n * 0.55)) / (n * 0.42)
			p.y = -p.y
			# The classic heart curve, (x²+y²-1)³ - x²y³ <= 0, with an ink rim.
			if _heart_f(p * 1.2) <= 0.0:
				img.set_pixel(x, y, Pal.DINER_RED if _heart_f(p * 1.36) <= 0.0 else Pal.UI_INK)
	var tex := ImageTexture.create_from_image(img)
	_tex["heart"] = tex
	return tex


static func _heart_f(q: Vector2) -> float:
	return pow(q.x * q.x + q.y * q.y - 1.0, 3.0) - q.x * q.x * q.y * q.y * q.y
