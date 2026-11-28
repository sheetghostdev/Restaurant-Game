class_name MilestonePopup
extends Control
## The moment a milestone is reached: a card drops in at the top of the
## screen with the reward and anything it unlocked, with a burst of confetti
## (none with reduced flashing). It never takes input or blocks play; several
## milestones at once are shown one after another. "Legendary" gets the whole
## screen for a few seconds.

const SHOW_TIME := 4.2
const LEGEND_TIME := 7.0

var _queue: Array = []
var _busy := false
var _card: PanelContainer
var _dim: ColorRect
var _bits: Array = []          ## confetti: [pos, vel, colour, spin, size]
var _t := 0.0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_dim = ColorRect.new()
	_dim.color = Color(0.1, 0.08, 0.12, 0.0)
	_dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_dim)


func celebrate(d: Dictionary) -> void:
	_queue.push_back(d)
	if not _busy:
		_next()


func is_showing() -> bool:
	return _busy


func _next() -> void:
	if _queue.is_empty():
		_busy = false
		return
	_busy = true
	var d: Dictionary = _queue.pop_front()
	var legend := String(d.get("id", "")) == "legendary"
	if _card:
		_card.queue_free()
	_card = PanelContainer.new()
	_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_card.add_theme_stylebox_override("panel", UITheme.card(Color("fff6dc"), Pal.UI_STAR.darkened(0.25), 16, 5))
	add_child(_card)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 2)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_card.add_child(v)
	var kicker := UITheme.label("★  LEGENDARY  ★" if legend else "★  MILESTONE  ★", 18, "bold", Pal.UI_STAR.darkened(0.35))
	kicker.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(kicker)
	var title := UITheme.heading(String(d.get("title", "")), 56 if legend else 40, Pal.UI_INK)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(title)
	var rname := String(d.get("name", ""))
	var text := String(d.get("text", ""))
	if legend and rname != "":
		text = "%s is legendary. The Grand Review was a triumph, and the doors stay open: keep playing as long as you like." % rname
	var body := UITheme.label(text, 18, "bold", Pal.UI_INK_SOFT)
	body.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.custom_minimum_size = Vector2(520 if not legend else 640, 0)
	v.add_child(body)
	var bits := []
	if float(d.get("reward", 0.0)) > 0.0:
		bits.push_back("+%s" % GameConst.money(float(d["reward"])))
	var cos := String(d.get("cosmetic", ""))
	if cos != "" and Profile.COSMETICS.has(cos):
		bits.push_back("New look: %s" % Profile.cosmetic_name(StringName(cos)))
	var medal := String(d.get("medal", ""))
	if medal != "":
		bits.push_back("%s medal" % medal.capitalize())
	if not bits.is_empty():
		var rl := UITheme.label("   ·   ".join(bits), 22, "bold", Pal.UI_MONEY)
		rl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		v.add_child(rl)
	_card.reset_size()
	var vp := get_viewport_rect().size
	var sz := _card.get_combined_minimum_size()
	# Over the day's results (which list it too) it sits at the very top, over
	# the title, clear of the numbers and the buttons.
	var results_up: bool = get_parent() is HUD and (get_parent() as HUD).results.visible
	var y := 150.0 if not results_up else 8.0
	if legend:
		y = (vp.y - sz.y) * 0.42
	_card.position = Vector2((vp.x - sz.x) * 0.5, y)
	_card.pivot_offset = sz * 0.5
	_card.scale = Vector2(0.4, 0.4)
	_card.modulate.a = 0.0
	var tw := create_tween()
	tw.tween_property(_card, "scale", Vector2.ONE, 0.45).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(_card, "modulate:a", 1.0, 0.2)
	if legend:
		tw.parallel().tween_property(_dim, "color:a", 0.5, 0.4)
	tw.tween_interval(LEGEND_TIME if legend else SHOW_TIME)
	tw.tween_property(_card, "modulate:a", 0.0, 0.5)
	if legend:
		tw.parallel().tween_property(_dim, "color:a", 0.0, 0.5)
	tw.tween_callback(_next)
	Audio.play_sting(&"legendary" if legend else &"milestone")  # hook: W1
	if legend:
		Audio.play_ui(&"cash_register")
	_burst(_card.position + sz * 0.5, 140 if legend else 70)


func _burst(at: Vector2, n: int) -> void:
	if Settings.reduce_flashing():
		return
	var cols := [Pal.UI_STAR, Pal.UI_GOOD, Pal.UI_BAD, Pal.UI_ACCENT, Color("e79ac7"), Color.WHITE]
	for i in n:
		var a := randf_range(-PI * 0.95, -PI * 0.05)
		var s := randf_range(260.0, 620.0)
		_bits.push_back([at + Vector2(randf_range(-120, 120), randf_range(-20, 20)), Vector2(cos(a), sin(a)) * s, cols[i % cols.size()], randf() * TAU, randf_range(6.0, 12.0)])
	_t = 3.0


func _process(delta: float) -> void:
	if _bits.is_empty():
		return
	_t -= delta
	for b in _bits:
		b[1] = (b[1] as Vector2) * (1.0 - 0.9 * delta) + Vector2(0, 700.0 * delta)
		b[0] = (b[0] as Vector2) + (b[1] as Vector2) * delta
		b[3] = float(b[3]) + delta * 8.0
	if _t <= 0.0:
		_bits.clear()
	queue_redraw()


func _draw() -> void:
	var fade := clampf(_t / 1.0, 0.0, 1.0)
	for b in _bits:
		var p: Vector2 = b[0]
		var c: Color = b[2]
		c.a = fade
		var s: float = b[4]
		var w := absf(cos(float(b[3]))) * s + 1.5
		draw_rect(Rect2(p - Vector2(w, s * 0.6) * 0.5, Vector2(w, s * 0.6)), c, true)
