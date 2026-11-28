class_name FeedbackFX
extends Node
## Juice: steam, smoke, sparkles, chopping bits, coins, confetti, splashes,
## floating text, pings, and markers at the screen edge for anything
## important happening off screen.
##
## Calls made on the authority are mirrored to clients (via Net) unless
## `local` is true. Effects driven from _process (which already runs on every
## peer) pass local = true.
##
## Nothing here allocates per puff: every kind of burst has a small pool of
## emitters (its size set by the graphics preset, see WorldLook) that are
## moved and restarted, and floating text reuses a pool of labels.

var world: GameWorld
var _puff_mat: StandardMaterial3D
var _quad: QuadMesh
var _big_quad: QuadMesh
var _bit_mesh: BoxMesh
var _spark_mesh: QuadMesh
var _coin_mesh: CylinderMesh
var _confetti_mesh: QuadMesh
var _drop_mesh: QuadMesh

## Most emitters each kind of burst may own at High (scaled by WorldLook).
const POOL_CAP := {
	&"steam": 8, &"smoke": 10, &"sparkle": 6, &"bits": 6, &"bubbles": 4, &"sparks": 6,
	&"dust": 8, &"foam": 6, &"coins": 4, &"confetti": 3, &"splash": 4,
}
const LABEL_CAP := 14
## kind -> {"list": Array[CPUParticles3D], "next": int}
var _pools := {}
var _labels: Array[Label3D] = []
var _label_next := 0
## How many emitters and labels were ever made (tests check it stays bounded).
var made := 0

## Timed markers for things worth a look: [{pos, kind, until (msec)}].
var alerts: Array = []
var _edge: OffscreenAlerts


func _ready() -> void:
	world = get_parent().get_parent() as GameWorld
	_puff_mat = StandardMaterial3D.new()
	_puff_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_puff_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_puff_mat.vertex_color_use_as_albedo = true
	_puff_mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	_puff_mat.albedo_texture = UIArt.soft_dot(64)
	_puff_mat.disable_receive_shadows = true
	_quad = QuadMesh.new()
	_quad.size = Vector2(0.3, 0.3)
	_quad.material = _puff_mat
	_big_quad = QuadMesh.new()
	_big_quad.size = Vector2(0.55, 0.55)
	_big_quad.material = _puff_mat
	_bit_mesh = BoxMesh.new()
	_bit_mesh.size = Vector3(0.04, 0.025, 0.04)
	var bm := StandardMaterial3D.new()
	bm.vertex_color_use_as_albedo = true
	bm.roughness = 0.6
	_bit_mesh.material = bm
	# Sparks: tiny streaks brighter than white, so the glow picks them up.
	var sm := StandardMaterial3D.new()
	sm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	sm.vertex_color_use_as_albedo = true
	sm.albedo_color = Color(3.2, 2.0, 0.8)
	sm.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	sm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	sm.albedo_texture = UIArt.soft_dot(32)
	sm.disable_receive_shadows = true
	_spark_mesh = QuadMesh.new()
	_spark_mesh.size = Vector2(0.07, 0.07)
	_spark_mesh.material = sm
	_coin_mesh = CylinderMesh.new()
	_coin_mesh.top_radius = 0.06
	_coin_mesh.bottom_radius = 0.06
	_coin_mesh.height = 0.018
	_coin_mesh.radial_segments = 10
	var cm := StandardMaterial3D.new()
	cm.albedo_color = Color("f2c230")
	cm.metallic = 0.6
	cm.roughness = 0.35
	cm.emission_enabled = true
	cm.emission = Color("f2c230")
	cm.emission_energy_multiplier = 0.25
	_coin_mesh.material = cm
	var conf := StandardMaterial3D.new()
	conf.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	conf.vertex_color_use_as_albedo = true
	conf.cull_mode = BaseMaterial3D.CULL_DISABLED
	conf.disable_receive_shadows = true
	_confetti_mesh = QuadMesh.new()
	_confetti_mesh.size = Vector2(0.06, 0.035)
	_confetti_mesh.material = conf
	_drop_mesh = QuadMesh.new()
	_drop_mesh.size = Vector2(0.06, 0.06)
	_drop_mesh.material = _puff_mat
	if world:
		var layer := CanvasLayer.new()
		layer.layer = 4
		add_child(layer)
		_edge = OffscreenAlerts.new()
		_edge.fx = self
		layer.add_child(_edge)


func _relay(method: StringName, args: Array, local: bool) -> void:
	if not local and Net.is_authority() and Net.is_online():
		Net.relay_fx(method, args)


# -----------------------------------------------------------------------------
# Emitter pools
# -----------------------------------------------------------------------------

## The emitter to use next for `kind`: a new one while the pool is below its
## cap, then the least recently used one, moved and restarted.
func _emitter(kind: StringName) -> CPUParticles3D:
	if world == null or world.effects_root == null:
		return null
	var pool: Dictionary = _pools.get(kind, {})
	if pool.is_empty():
		pool = {"list": [], "next": 0}
		_pools[kind] = pool
	var list: Array = pool["list"]
	for i in range(list.size() - 1, -1, -1):
		if not is_instance_valid(list[i]):
			list.remove_at(i)
	if list.size() < pool_cap(kind):
		var p := _make(kind)
		world.effects_root.add_child(p)
		list.push_back(p)
		made += 1
		return p
	var k: int = pool["next"] % list.size()
	pool["next"] = k + 1
	return list[k]


## How many emitters `kind` may own at the current graphics preset.
func pool_cap(kind: StringName) -> int:
	return maxi(2, int(round(float(POOL_CAP.get(kind, 4)) * WorldLook.particles())))


## Emitters alive in every pool (for tests and the dev overlay).
func pool_sizes() -> Dictionary:
	var out := {}
	for k in _pools:
		out[k] = (_pools[k]["list"] as Array).size()
	return out


func _fade_ramp(a0: float, a1 := 0.0, mid := -1.0) -> Gradient:
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, a0))
	if mid >= 0.0:
		g.add_point(0.25, Color(1, 1, 1, mid))
	g.set_color(g.get_point_count() - 1, Color(1, 1, 1, a1))
	return g


func _curve(points: Array) -> Curve:
	var c := Curve.new()
	c.max_value = 4.0
	for p in points:
		c.add_point(p)
	return c


## Builds one emitter of `kind`. Everything that never changes between bursts
## is set here; _fire() only moves, recolours and restarts it.
func _make(kind: StringName) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.emitting = false
	p.explosiveness = 0.9
	p.mesh = _quad
	var n := 1.0 if kind in [&"coins"] else WorldLook.particles()
	match kind:
		&"steam":
			p.amount = maxi(2, int(round(5 * n)))
			p.lifetime = 1.4
			p.explosiveness = 0.6
			p.spread = 20.0
			p.gravity = Vector3(0, 0.7, 0)
			p.damping_min = 0.4
			p.damping_max = 0.8
			p.color_ramp = _fade_ramp(0.0, 0.0, 1.0)
			p.scale_amount_curve = _curve([Vector2(0, 0.5), Vector2(0.4, 1.3), Vector2(1, 2.2)])
		&"smoke":
			p.mesh = _big_quad
			p.amount = maxi(3, int(round(7 * n)))
			p.lifetime = 2.6
			p.explosiveness = 0.5
			p.spread = 18.0
			p.gravity = Vector3(0.15, 0.55, 0)
			p.color_ramp = _fade_ramp(0.0, 0.0, 1.0)
			p.scale_amount_curve = _curve([Vector2(0, 0.5), Vector2(0.5, 1.6), Vector2(1, 2.8)])
		&"sparkle":
			p.amount = maxi(4, int(round(10 * n)))
			p.lifetime = 0.6
			p.spread = 180.0
			p.gravity = Vector3(0, -1.5, 0)
			p.color_ramp = _fade_ramp(1.0)
			p.scale_amount_curve = _curve([Vector2(0, 0.6), Vector2(0.3, 1.0), Vector2(1, 0.8)])
		&"bits":
			p.mesh = _bit_mesh
			p.amount = maxi(3, int(round(5 * n)))
			p.lifetime = 0.5
			p.spread = 70.0
			p.gravity = Vector3(0, -9, 0)
		&"bubbles":
			p.amount = maxi(3, int(round(6 * n)))
			p.lifetime = 0.9
			p.spread = 50.0
			p.gravity = Vector3(0, 0.25, 0)
			p.color_ramp = _fade_ramp(1.0)
		&"sparks":
			p.mesh = _spark_mesh
			p.amount = maxi(6, int(round(22 * n)))
			p.lifetime = 0.8
			p.explosiveness = 0.95
			p.spread = 75.0
			p.gravity = Vector3(0, -7.5, 0)
			p.color_ramp = _fade_ramp(1.0, 0.0, 1.0)
			p.scale_amount_curve = _curve([Vector2(0, 1.2), Vector2(1, 0.3)])
		&"dust":
			p.amount = maxi(3, int(round(7 * n)))
			p.lifetime = 0.7
			p.explosiveness = 0.95
			p.spread = 85.0
			p.direction = Vector3(0, 0.25, 0)
			p.gravity = Vector3(0, 0.4, 0)
			p.damping_min = 2.0
			p.damping_max = 3.0
			p.color_ramp = _fade_ramp(1.0)
			p.scale_amount_curve = _curve([Vector2(0, 0.6), Vector2(1, 1.8)])
		&"foam":
			p.amount = maxi(3, int(round(6 * n)))
			p.lifetime = 0.6
			p.spread = 14.0
			p.gravity = Vector3(0, -2, 0)
			p.color_ramp = _fade_ramp(1.0)
		&"coins":
			p.mesh = _coin_mesh
			p.amount = 14
			p.lifetime = 0.9
			p.spread = 35.0
			p.gravity = Vector3(0, -9, 0)
			p.angular_velocity_min = -540.0
			p.angular_velocity_max = 540.0
		&"confetti":
			p.mesh = _confetti_mesh
			p.amount = maxi(10, int(round(36 * n)))
			p.lifetime = 2.2
			p.explosiveness = 0.95
			p.spread = 40.0
			p.gravity = Vector3(0, -2.6, 0)
			p.damping_min = 1.2
			p.damping_max = 2.4
			p.angular_velocity_min = -720.0
			p.angular_velocity_max = 720.0
			p.angle_min = 0.0
			p.angle_max = 360.0
			p.particle_flag_rotate_y = true
			var g := Gradient.new()
			g.offsets = PackedFloat32Array([0.0, 0.2, 0.4, 0.6, 0.8, 1.0])
			g.colors = PackedColorArray([Color("e8553e"), Color("3e8fe8"), Color("f2c230"), Color("35b87e"), Color("9b5de5"), Color("f06eaa")])
			p.color_initial_ramp = g
		&"splash":
			p.mesh = _drop_mesh
			p.amount = maxi(5, int(round(12 * n)))
			p.lifetime = 0.55
			p.explosiveness = 1.0
			p.spread = 65.0
			p.gravity = Vector3(0, -8, 0)
			p.color_ramp = _fade_ramp(1.0, 0.0, 1.0)
	return p


## Moves the next emitter of `kind` to `pos` and starts a burst.
func _fire(kind: StringName, pos: Vector3, color: Color, vel: float, scale_min: float, scale_max: float, dir := Vector3.UP) -> void:
	var p := _emitter(kind)
	if p == null:
		return
	p.global_position = pos
	p.color = color
	p.direction = dir
	p.initial_velocity_min = vel * 0.6
	p.initial_velocity_max = vel
	p.scale_amount_min = scale_min
	p.scale_amount_max = scale_max
	p.restart()


# -----------------------------------------------------------------------------
# Effects
# -----------------------------------------------------------------------------

func steam(pos: Vector3, scale := 1.0, color := Color(1, 1, 1, 0.55), local := false) -> void:
	_fire(&"steam", pos, color, 0.55 * scale, 0.6 * scale, 1.15 * scale)
	_relay(&"steam", [pos, scale, color], local)


## A dark puff that rises and spreads: burning food, a broken machine, the
## engine. Several in a row read as a column.
func smoke(pos: Vector3, scale := 1.0, local := false) -> void:
	_fire(&"smoke", pos, Color(0.2, 0.19, 0.18, 0.62), 0.7 * scale, 0.7 * scale, 1.3 * scale)
	_relay(&"smoke", [pos, scale], local)


func sparkle(pos: Vector3, color := Color(1, 0.9, 0.5), local := false) -> void:
	_fire(&"sparkle", pos, Color(color.r, color.g, color.b, 0.95), 1.6, 0.15, 0.4, Vector3.UP)
	_relay(&"sparkle", [pos, color], local)


func chop_bits(pos: Vector3, color: Color, local := false) -> void:
	_fire(&"bits", pos, color, 1.4, 0.6, 1.2)
	_relay(&"chop_bits", [pos, color], local)


func bubbles(pos: Vector3, local := false) -> void:
	_fire(&"bubbles", pos, Color(0.85, 0.95, 1.0, 0.8), 0.6, 0.2, 0.45)
	_relay(&"bubbles", [pos], local)


## A shower of bright sparks and a puff of smoke: something broke down.
func sparks(pos: Vector3, local := false) -> void:
	_fire(&"sparks", pos, Color(1, 0.85, 0.5, 1), 3.4, 0.5, 1.2)
	smoke(pos, 0.8, true)
	_relay(&"sparks", [pos], local)


## A low puff that spreads along the floor (a dash, a crate set down, a wall
## knocked through).
func dust(pos: Vector3, local := false) -> void:
	_fire(&"dust", pos + Vector3(0, 0.08, 0), Color(0.86, 0.81, 0.73, 0.42), 1.6, 0.35, 0.7, Vector3(0, 0.25, 0))
	_relay(&"dust", [pos], local)


func foam(pos: Vector3, dir: Vector3, local := false) -> void:
	_fire(&"foam", pos, Color(0.95, 0.97, 1.0, 0.85), 4.5, 0.5, 1.1, dir)
	_relay(&"foam", [pos, dir], local)


## Droplets thrown up where something spills.
func splash(pos: Vector3, color := Color(0.72, 0.86, 0.95, 0.9), local := false) -> void:
	_fire(&"splash", pos + Vector3(0, 0.05, 0), color, 2.2, 0.5, 1.0)
	_relay(&"splash", [pos, color], local)


## A burst of party colours (big tips, milestones).
func confetti(pos: Vector3, local := false) -> void:
	_fire(&"confetti", pos, Color(1, 1, 1, 1), 4.2, 0.8, 1.3)
	_relay(&"confetti", [pos], local)


func coins(pos: Vector3, amount: float, local := false) -> void:
	_fire(&"coins", pos, Color(1, 1, 1), 3.2, 0.8, 1.2)
	if amount >= 25.0:
		confetti(pos + Vector3(0, 0.3, 0), true)
	popup_text(pos + Vector3(0, 0.4, 0), "+" + GameConst.money(amount), Pal.UI_MONEY, true)
	Events.coins_popped.emit(amount, pos)
	Audio.play_at(&"coin", pos, -8.0, 1.0, true)  # hook: W1
	_relay(&"coins", [pos, amount], local)


func popup_text(pos: Vector3, text: String, color := Color.WHITE, local := false) -> void:
	if world == null or world.effects_root == null:
		return
	var l := _label()
	l.text = text
	l.modulate = color
	l.position = pos
	l.visible = true
	l.scale = Vector3.ONE * 0.4
	if l.has_meta(&"tween"):
		var old: Tween = l.get_meta(&"tween")
		if old and old.is_valid():
			old.kill()
	var tw := l.create_tween()
	l.set_meta(&"tween", tw)
	tw.set_parallel(true)
	tw.tween_property(l, "position", pos + Vector3(0, 0.7, 0), 1.3).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(l, "scale", Vector3.ONE, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(l, "modulate:a", 0.0, 0.4).set_delay(0.9)
	tw.chain().tween_callback(l.hide)
	_relay(&"popup_text", [pos, text, color], local)


## A floating label from the pool (the oldest is reused once it is full).
func _label() -> Label3D:
	for i in range(_labels.size() - 1, -1, -1):
		if not is_instance_valid(_labels[i]):
			_labels.remove_at(i)
	if _labels.size() < LABEL_CAP:
		var l := Label3D.new()
		l.font = load("res://art/fonts/AlfaSlabOne-Regular.ttf")
		l.font_size = 56
		l.pixel_size = 0.0042
		l.outline_size = 14
		l.outline_modulate = Color(0.12, 0.1, 0.09, 0.9)
		l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		l.no_depth_test = true
		l.render_priority = 5
		world.effects_root.add_child(l)
		_labels.push_back(l)
		made += 1
		return l
	var k := _label_next % _labels.size()
	_label_next = k + 1
	return _labels[k]


## `label` (hook: F3) names what was pinged, in the pinger's colour.
func ping(pos: Vector3, color: Color, label := "", local := false) -> void:
	if world == null:
		return
	var root := Node3D.new()
	root.position = Vector3(pos.x, maxf(pos.y, 0.0) + 1.3, pos.z)
	var m := MeshInstance3D.new()
	m.mesh = Models.mesh(&"ping_marker")
	m.material_override = Models.mat_unshaded(color)
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(m)
	if label != "":   # hook: F3
		var l := Label3D.new()
		l.text = label
		l.font = load("res://art/fonts/Rubik-Bold.ttf")
		l.font_size = 40
		l.pixel_size = 0.0042
		l.modulate = color.lightened(0.15)
		l.outline_size = 12
		l.outline_modulate = Color(0.12, 0.1, 0.09, 0.9)
		l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		l.no_depth_test = true
		l.render_priority = 5
		l.position = Vector3(0, 0.55, 0)
		root.add_child(l)
	var ring := MeshInstance3D.new()
	ring.mesh = Models.mesh(&"ring")
	ring.material_override = Models.mat_unshaded(Color(color.r, color.g, color.b, 0.8), true)
	ring.position = Vector3(0, -1.28, 0)
	root.add_child(ring)
	world.effects_root.add_child(root)
	var tw := root.create_tween()
	tw.tween_property(m, "position:y", 0.25, 0.3).set_trans(Tween.TRANS_SINE)
	tw.tween_property(m, "position:y", 0.0, 0.3).set_trans(Tween.TRANS_SINE)
	tw.set_loops(4)
	var tw2 := root.create_tween()
	tw2.tween_property(ring, "scale", Vector3.ONE * 2.2, 1.2)
	tw2.tween_interval(1.2)
	tw2.tween_callback(root.queue_free)
	Audio.play_at(&"ping", pos, -4.0, 1.0, true)
	Events.ping.emit(pos, color)
	_relay(&"ping", [pos, color, label], local)   # hook: F3 (label)


# -----------------------------------------------------------------------------
# Off-screen alerts
# -----------------------------------------------------------------------------

## Marks something worth a look at `pos` for `seconds` (a walkout, a jammed
## machine). While it is off screen an arrow at the screen edge points to it.
## Fires mark themselves (FireFX) for as long as they burn.
func alert(pos: Vector3, kind: StringName, seconds := 8.0, local := false) -> void:
	var until := Time.get_ticks_msec() + int(seconds * 1000.0)
	for a in alerts:
		if a["kind"] == kind and (a["pos"] as Vector3).distance_to(pos) < 1.5:
			a["until"] = until
			a["pos"] = pos
			_relay(&"alert", [pos, kind, seconds], local)
			return
	alerts.push_back({"pos": pos, "kind": kind, "until": until})
	if alerts.size() > 12:
		alerts.pop_front()
	_relay(&"alert", [pos, kind, seconds], local)


## Everything currently worth a marker: [{pos, kind}] (live fires first).
func active_alerts() -> Array:
	var out := []
	for f in get_tree().get_nodes_in_group(&"fires"):
		var fire := f as FireFX
		if fire and fire.intensity > 0.05 and fire.is_inside_tree():
			out.push_back({"pos": fire.global_position, "kind": &"fire"})
	var now := Time.get_ticks_msec()
	for i in range(alerts.size() - 1, -1, -1):
		if int(alerts[i]["until"]) < now:
			alerts.remove_at(i)
	for a in alerts:
		out.push_back({"pos": a["pos"], "kind": a["kind"]})
	return out


## The edge markers on screen right now: [{kind, at (Vector2), pos}].
func edge_markers() -> Array:
	return _edge.markers() if _edge else []
