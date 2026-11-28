class_name LampSign
## A machine's status lamp says it with a shape as well as a colour: a small
## sign floats over the bulb, a "!" in a red circle when the machine is
## stopped, and (with Settings.colorblind_assist) a pause sign in amber while
## it waits and a play arrow in green while it runs. Drawn once, cached.

const PX := 0.0042
const SIZE := 48

static var _tex := {}


## Called whenever a machine's lamp changes (Machine._show_lamp).
static func update(lamp_mesh: Node3D, state: int) -> void:
	if lamp_mesh == null or not is_instance_valid(lamp_mesh):
		return
	var spr := lamp_mesh.get_node_or_null("LampSign") as Sprite3D
	var cb: bool = Settings.colorblind_assist() if Settings else false
	# Machine.Lamp: OFF 0, GO 1, WAIT 2, STOP 3.
	var show := state == 3 or (cb and (state == 1 or state == 2))
	if not show:
		if spr:
			spr.visible = false
		return
	if spr == null:
		spr = Sprite3D.new()
		spr.name = "LampSign"
		spr.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		spr.pixel_size = PX
		spr.shaded = false
		spr.render_priority = 2
		spr.position = Vector3(0, 0.34, 0)
		lamp_mesh.add_child(spr)
	spr.texture = texture(state)
	spr.visible = true


static func texture(state: int) -> Texture2D:
	if _tex.has(state):
		return _tex[state]
	var img := Image.create(SIZE, SIZE, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var fill: Color = [Color("8a8a8a"), Pal.UI_GOOD, Pal.UI_WARN, Pal.UI_BAD][clampi(state, 0, 3)]
	var paper := Color("fffaf0")
	var c := Vector2(SIZE, SIZE) * 0.5
	var r := SIZE * 0.5 - 1.0
	for y in SIZE:
		for x in SIZE:
			var p := Vector2(x + 0.5, y + 0.5)
			var d := p.distance_to(c)
			if d > r + 1.0:
				continue
			var col := Pal.UI_INK if d > r - 4.0 else fill
			var inner := false
			var q := p - c
			match state:
				3:   # "!"
					inner = (absf(q.x) < 3.5 and q.y > -13.0 and q.y < 4.0) or q.distance_to(Vector2(0, 10)) < 4.0
				2:   # pause bars
					inner = absf(q.y) < 10.0 and (absf(q.x - 5.5) < 3.0 or absf(q.x + 5.5) < 3.0)
				1:   # play arrow
					inner = q.x > -7.0 and absf(q.y) < (9.0 - (q.x + 7.0) * 0.55)
			if inner:
				col = paper
			col.a = clampf(r + 1.0 - d, 0.0, 1.0)
			img.set_pixel(x, y, col)
	var tex := ImageTexture.create_from_image(img)
	_tex[state] = tex
	return tex
