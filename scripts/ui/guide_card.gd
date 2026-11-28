class_name GuideCard
extends Control
## The guide on screen: one short step on a paper card, the right buttons
## for this screen's players, and a bobbing marker in the world on the thing
## to walk to or use (an arrow at the screen edge when it is out of view, or
## pointing up at the ticket rail). The card sits above the player cards;
## when what it points at would be under it, it moves to the top.
## Reads Tutorial.view, which the host shares with every screen.

const WIDTH := 640.0
const COLOR := Color("2f7f7a")
const DONE_COLOR := Color("3e9c5a")

var hud: HUD
var _card: PanelContainer
var _topic: Label
var _bar: ProgressBar
var _text: RichTextLabel
var _marker: Node3D
var _ring: MeshInstance3D
var _key := ""
var _target: Variant = null
var _screen_pt := Vector2.INF
var _edge := false
var _t := 0.0
var _at_top := false


## HUD._ready: the guide card, today's checklist and the test kitchen tools.
static func attach(h: HUD) -> void:
	var g := GuideCard.new()
	g.hud = h
	g.name = "GuideCard"
	h.add_child(g)
	var c := GuideChecklist.new()
	c.hud = h
	c.name = "GuideChecklist"
	h.add_child(c)
	var s := SandboxPanel.new()
	s.hud = h
	s.name = "SandboxPanel"
	h.add_child(s)
	# Under the results, catalog and pause menu, like the rest of the HUD.
	for n in [s, c]:
		h.move_child(n, h.results.get_index())
	h.move_child(g, h.catalog.get_index())   # over the Morning Paper, for its tip


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_card = PanelContainer.new()
	_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_card.custom_minimum_size = Vector2(WIDTH, 0)
	_card.add_theme_stylebox_override("panel", _style(COLOR))
	add_child(_card)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 4)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_card.add_child(v)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(head)
	_topic = UITheme.label("", 15, "bold", COLOR)
	_topic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	head.add_child(_topic)
	_bar = ProgressBar.new()
	_bar.show_percentage = false
	_bar.custom_minimum_size = Vector2(120, 8)
	_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_bar.max_value = 1.0
	_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	head.add_child(_bar)
	_text = GuideText.rich(21)
	_text.custom_minimum_size = Vector2(WIDTH - 32, 0)
	v.add_child(_text)
	_card.visible = false
	Inputs.bindings_changed.connect(func(): _key = "")


func _style(border: Color) -> StyleBoxFlat:
	var sb := UITheme.card(Color("fffaf0"), border, 12, 4)
	sb.border_width_left = 12
	sb.content_margin_left = 18
	return sb


func tutorial() -> Tutorial:
	return hud.world.tutorial if hud and hud.world else null


func _process(delta: float) -> void:
	_t += delta
	var tu := tutorial()
	var v: Dictionary = tu.view if tu else {}
	if v.get("hold", false):
		# The countdown stands still while the guide holds the day: say so.
		hud._phase_label.text = "First day · no rush, take your time"
	var on: bool = v.get("on", false) and not (hud.results.visible or hud.catalog.visible or hud.pause_menu.visible) \
		and (not hud.paper.visible or String(v.get("id", "")) == "paper")
	if not on:
		_card.visible = false
		_set_target(null)
		queue_redraw()
		return
	var devices := GuideText.local_devices(hud.world)
	var key := "%s|%s|%s|%s" % [v.get("id", ""), v.get("text", ""), v.get("ok", false), str(devices)]
	if key != _key:
		_key = key
		_refresh(v, devices)
	_card.visible = true
	_set_target(tu.target_of_view())
	_update_marker(delta)
	_place_card()
	queue_redraw()


func _refresh(v: Dictionary, devices: Array) -> void:
	var ok: bool = v.get("ok", false)
	var tip := String(v.get("kind", "")) == "tip"
	_topic.text = ("Nice!" if ok else ("Tip" if tip else "First day")).to_upper()
	_topic.add_theme_color_override("font_color", DONE_COLOR if ok else COLOR)
	_card.add_theme_stylebox_override("panel", _style(DONE_COLOR if ok else COLOR))
	_bar.visible = not tip
	_bar.value = float(v.get("p", 0.0))
	var text := String(v.get("text", ""))
	_text.text = ("[color=#%s]✓[/color] " % DONE_COLOR.to_html(false) if ok else "") + GuideText.bbcode(text, devices)
	_card.reset_size()
	if ok:
		_card.pivot_offset = _card.size * 0.5
		var tw := create_tween()
		tw.tween_property(_card, "scale", Vector2.ONE * 1.04, 0.08)
		tw.tween_property(_card, "scale", Vector2.ONE, 0.15)


## Bottom centre above the player cards; at the top under the tickets when
## the marked thing would be hidden behind it.
func _place_card() -> void:
	var vp := get_viewport_rect().size
	_card.reset_size()
	var sz := _card.size
	var x := (vp.x - sz.x) * 0.5
	var bottom := Rect2(Vector2(x, vp.y - 106.0 - sz.y), sz)
	var top_y := HUD.TOP + PaperTicket.BAND + 16.0
	if hud and hud._tickets.get_child_count() > 0:
		top_y = maxf(top_y, hud._tickets.position.y + hud._tickets.size.y + 12.0)
	var r := bottom
	var hidden := _screen_pt != Vector2.INF and not _edge and bottom.grow(56.0).has_point(_screen_pt)
	if hidden and not (_target is String):
		r = Rect2(Vector2(x, top_y), sz)
	if hud.paper.visible:
		r = Rect2(Vector2(x, 8.0), sz)   # above the Morning Paper, clear of its buttons
	_at_top = r.position.y < vp.y * 0.5
	_card.position = r.position
	# A player walking behind the card sees through it.
	var behind := false
	var cam := get_viewport().get_camera_3d()
	if cam and hud.world:
		for p in hud.world.players():
			if p.is_local() and not cam.is_position_behind(p.global_position):
				if r.grow(20.0).has_point(cam.unproject_position(p.global_position + Vector3(0, 0.9, 0))):
					behind = true
	_card.modulate.a = move_toward(_card.modulate.a, 0.35 if behind else 1.0, get_process_delta_time() * 5.0)


func is_at_top() -> bool:
	return _at_top


# -----------------------------------------------------------------------------
# The marker
# -----------------------------------------------------------------------------

func _set_target(t: Variant) -> void:
	if t is Node and not is_instance_valid(t):
		t = null
	_target = t
	if (t == null or t is String) and _marker:
		_marker.visible = false


func _target_pos() -> Vector3:
	if _target is Vector3:
		return _target
	if _target is Node3D:
		var n := _target as Node3D
		var h := 2.3 if n is Customer else (1.35 if n is Fixture else 1.0)
		if n is Item and (n as Item).holder() is PlayerCharacter:
			h = 2.4
		return n.global_position + Vector3(0, h, 0)
	return Vector3.INF


func _update_marker(_delta: float) -> void:
	_screen_pt = Vector2.INF
	_edge = false
	if _target == null or _target is String:
		return
	var pos := _target_pos()
	if pos == Vector3.INF:
		return
	if _marker == null or not is_instance_valid(_marker):
		_build_marker()
	_marker.visible = true
	_marker.global_position = pos + Vector3(0, 0.12 * sin(_t * 4.0), 0)
	_marker.rotation.y = _t * 1.5
	_ring.global_position = Vector3(pos.x, 0.03, pos.z)
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var vp := get_viewport_rect()
	if cam.is_position_behind(pos):
		_edge = true
		_screen_pt = vp.size * 0.5 + Vector2(0, vp.size.y)
		return
	_screen_pt = cam.unproject_position(pos)
	_edge = not vp.grow(-24.0).has_point(_screen_pt)


func _build_marker() -> void:
	_marker = Node3D.new()
	_marker.name = "GuideMarker"
	var m := MeshInstance3D.new()
	m.mesh = Models.mesh(&"ping_marker")
	m.material_override = Models.mat_unshaded(Color("ffd25a"))
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	m.scale = Vector3.ONE * 1.6
	_marker.add_child(m)
	hud.world.effects_root.add_child(_marker)
	_ring = MeshInstance3D.new()
	_ring.mesh = Models.mesh(&"ring")
	_ring.material_override = Models.mat_unshaded(Color(1.0, 0.82, 0.35, 0.8))
	_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_marker.add_child(_ring)
	_ring.top_level = true


func _exit_tree() -> void:
	if _marker and is_instance_valid(_marker):
		_marker.queue_free()


func _draw() -> void:
	if not _card.visible:
		return
	if _target is String and String(_target) == "tickets" and hud:
		# Point up at the order tickets.
		var tx := get_viewport_rect().size.x * 0.5
		var ty := HUD.TOP + PaperTicket.BAND + 4.0
		if hud._tickets.get_child_count() > 0:
			var first := hud._tickets.get_child(0) as Control
			var gr := first.get_global_rect()
			tx = gr.get_center().x
			ty = gr.end.y + 4.0
		_arrow(Vector2(tx, ty + 34.0 + 6.0 * sin(_t * 5.0)), Vector2.UP)
		return
	if not _edge and _screen_pt != Vector2.INF:
		# A bouncing arrow just above the marked thing, always on top.
		_arrow(_screen_pt + Vector2(0, -8.0 - 7.0 * absf(sin(_t * 4.0))), Vector2.DOWN)
		return
	if _edge and _screen_pt != Vector2.INF:
		var vp := get_viewport_rect().size
		var c := vp * 0.5
		var d := (_screen_pt - c)
		if d.length() < 1.0:
			return
		d = d.normalized()
		var m := 46.0
		var k := minf((vp.x * 0.5 - m) / maxf(absf(d.x), 0.001), (vp.y * 0.5 - m) / maxf(absf(d.y), 0.001))
		_arrow(c + d * k, d)


func _arrow(tip: Vector2, dir: Vector2) -> void:
	var side := Vector2(-dir.y, dir.x)
	var base := tip - dir * 30.0
	var pts := PackedVector2Array([tip, base + side * 17.0, base - side * 17.0])
	var outline := PackedVector2Array([tip + dir * 4.0, base + side * 21.0 - dir * 3.0, base - side * 21.0 - dir * 3.0])
	draw_colored_polygon(outline, Pal.UI_INK)
	draw_colored_polygon(pts, Color("ffd25a"))
