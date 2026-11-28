class_name GuideTipsLog
extends Control
## The tips log: everything the guide has ever said, to read again, grouped
## by topic, with the buttons of the device in use, and a short "how a day
## works" page. Opened from the pause menu; works with keyboard, gamepad and
## mouse (topics on the left, their tips on the right); fits 1280x800 at
## 120% interface scale.

signal closed

const CARD := Vector2(940, 520)

var _topics: VBoxContainer
var _scroll: ScrollContainer
var _entries: VBoxContainer
var _title: Label
var _topic_btns := {}
var _current := "day"
var _back: Button


## Pause menu: "Tips & how to play", plus "I know this" while the guided
## day runs and "Test kitchen tools" in a test kitchen. # hook: T1
static func add_pause_buttons(menu: PauseMenu, list: VBoxContainer) -> void:
	var log := GuideTipsLog.new()
	log.visible = false
	menu.add_child(log)
	var open := UITheme.button("Tips & how to play", func():
		log.open(), 20)
	list.add_child(open)
	log.closed.connect(func(): open.grab_focus())
	var skip := UITheme.button("I know this: skip the guide", func():
		var w := GameWorld.current
		if w and w.tutorial:
			w.tutorial.skip_walk()
		menu.close(), 20)
	skip.visible = false
	list.add_child(skip)
	var tools := UITheme.button("Test kitchen tools", func():
		menu.close()
		var w := GameWorld.current
		if w and w.hud and w.hud.get_node_or_null("SandboxPanel"):
			(w.hud.get_node("SandboxPanel") as SandboxPanel).open_modal(), 20)
	tools.visible = false
	list.add_child(tools)
	menu.visibility_changed.connect(func():
		var w := GameWorld.current
		skip.visible = w != null and w.tutorial != null and w.tutorial.walk_active()
		tools.visible = w != null and w.sandbox != null and w.sandbox.active
		if not menu.visible:
			log.visible = false)


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	theme = UITheme.get_theme()
	var dim := ColorRect.new()
	dim.color = Color(0.08, 0.07, 0.1, 0.55)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var card := UITheme.panel()
	card.custom_minimum_size = CARD
	center.add_child(card)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	card.add_child(v)
	var head := HBoxContainer.new()
	head.add_child(UITheme.heading("Tips & how to play", 32))
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(sp)
	_back = UITheme.button("Back", close, 18)
	head.add_child(_back)
	v.add_child(head)
	var body := HBoxContainer.new()
	body.add_theme_constant_override("separation", 14)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(body)
	var left := ScrollContainer.new()
	left.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	left.follow_focus = true
	left.custom_minimum_size = Vector2(262, 0)
	body.add_child(left)
	_topics = VBoxContainer.new()
	_topics.add_theme_constant_override("separation", 4)
	_topics.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.add_child(_topics)
	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_theme_constant_override("separation", 6)
	body.add_child(right)
	_title = UITheme.label("", 22, "bold", Pal.UI_ACCENT)
	right.add_child(_title)
	_scroll = ScrollContainer.new()
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.follow_focus = true
	right.add_child(_scroll)
	_entries = VBoxContainer.new()
	_entries.add_theme_constant_override("separation", 8)
	_entries.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.add_child(_entries)


func open() -> void:
	visible = true
	_build_topics()
	show_topic(_current if _topic_btns.has(_current) else "day")
	if _topic_btns.has(_current):
		(_topic_btns[_current] as Button).grab_focus.call_deferred()


func close() -> void:
	visible = false
	closed.emit()


## Everything the guide has said, by topic: {topic: [text, ...]}; the "day"
## topic always starts with the how-a-day-works page.
static func grouped() -> Dictionary:
	var out := {"day": GuideScript.DAY_PAGE.duplicate()}
	for e in GuideMemory.log_entries():
		var t := String(e.get("topic", ""))
		if not GuideScript.TOPICS.has(t):
			t = "day"
		if not out.has(t):
			out[t] = []
		var text := String(e.get("text", ""))
		if not (out[t] as Array).has(text):
			(out[t] as Array).push_back(text)
	return out


func _build_topics() -> void:
	for c in _topics.get_children():
		c.queue_free()
	_topic_btns.clear()
	var g := grouped()
	for t in GuideScript.TOPIC_ORDER:
		if not g.has(t):
			continue
		var tid := String(t)
		var b := UITheme.button("%s  (%d)" % [GuideScript.TOPICS[tid], (g[tid] as Array).size()], func(): show_topic(tid), 16)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.toggle_mode = true
		b.focus_entered.connect(func(): show_topic(tid))
		_topics.add_child(b)
		_topic_btns[tid] = b


func show_topic(t: String) -> void:
	_current = t
	for k in _topic_btns:
		(_topic_btns[k] as Button).set_pressed_no_signal(k == t)
	_title.text = String(GuideScript.TOPICS.get(t, t))
	for c in _entries.get_children():
		c.queue_free()
	var devices := GuideText.local_devices(GameWorld.current)
	var list: Array = grouped().get(t, [])
	for text in list:
		var p := PanelContainer.new()
		p.add_theme_stylebox_override("panel", UITheme.card(Color("fffaf0"), Pal.UI_INK_SOFT, 10, 2, false))
		p.focus_mode = Control.FOCUS_ALL
		var focus_sb := UITheme.card(Color("fff2cf"), Pal.UI_ACCENT, 10, 3, false)
		p.focus_entered.connect(func(): p.add_theme_stylebox_override("panel", focus_sb))
		p.focus_exited.connect(func(): p.add_theme_stylebox_override("panel", UITheme.card(Color("fffaf0"), Pal.UI_INK_SOFT, 10, 2, false)))
		var r := GuideText.rich(18)
		r.text = GuideText.bbcode(String(text), devices)
		r.custom_minimum_size = Vector2(600, 0)
		p.add_child(r)
		_entries.add_child(p)
	_scroll.scroll_vertical = 0


## Shown entries (tests): the plain text of the current topic.
func shown_texts() -> Array:
	var out := []
	for p in _entries.get_children():
		if p.is_queued_for_deletion():
			continue
		for c in p.get_children():
			if c is RichTextLabel:
				out.push_back((c as RichTextLabel).get_parsed_text())
	return out


func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed("ui_cancel") or event.is_action_pressed("pause"):
		close()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("ui_right") and _topics.get_children().any(func(c): return c is Control and (c as Control).has_focus()):
		var first := _entries.get_child(0) as Control if _entries.get_child_count() > 0 else null
		if first:
			first.grab_focus()
			get_viewport().set_input_as_handled()
	elif event.is_action_pressed("ui_left") and _entries.get_children().any(func(c): return c is Control and (c as Control).has_focus()):
		if _topic_btns.has(_current):
			(_topic_btns[_current] as Button).grab_focus()
			get_viewport().set_input_as_handled()
