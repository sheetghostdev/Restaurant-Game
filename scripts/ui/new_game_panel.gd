class_name NewGamePanel
extends PanelContainer
## "Open a new restaurant": pick where (Main Street, the train, the space
## station) and what kind of place (diner, coffee shop, pizza parlor, bar),
## name it, and open — offline or hosting for friends.

signal started(setup: Dictionary, host: bool)
signal closed
signal preview_changed(location_id: StringName, format_id: StringName)

var location_id: StringName = &"main_street"
var format_id: StringName = &"diner"
var _loc_cards := {}
var _fmt_cards := {}
var _name: LineEdit
var _name_edited := false
var _status: Label
var _confirm := false
var mode := "career"          ## "career" or "tour"
var _mode_btns := {}
var _strike: CheckBox
var _where: Label
var _seed: LineEdit
var _difficulty := 1
var _diff_btns: Array[Button] = []
var _diff_blurb: Label
var _guide: CheckBox           # hook: T1 ("Show me how": the guided first day)
var _kitchen_open: Button      # hook: T1 (open the saved test kitchen)
var _go_btn: Button            # hook: T1


static func make() -> NewGamePanel:
	var p := NewGamePanel.new()
	p.add_theme_stylebox_override("panel", UITheme.card(Pal.UI_PAPER, Pal.UI_INK, 18, 4))
	return p


func _ready() -> void:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	add_child(v)
	var head := HBoxContainer.new()
	head.add_child(UITheme.heading("Open a New Restaurant", 34))
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(sp)
	head.add_child(UITheme.button("Back ✕", func(): closed.emit(), 18))
	v.add_child(head)
	# How to play: one restaurant for as long as you like, or the tour.
	var how := HBoxContainer.new()
	how.add_theme_constant_override("separation", 10)
	v.add_child(how)
	for m in [["career", "Career", "One restaurant, all the way to five stars"], ["tour", "Franchise Tour", "%d places × %d days, each one busier" % [Tour.LEGS.size(), Tour.DAYS]],
			["kitchen", "Test Kitchen", "Everything free, no guests unless you send them"]]:   # hook: T1
		var mid: String = m[0]
		var b := Button.new()
		b.toggle_mode = true
		b.text = "%s\n%s" % [m[1], m[2]]   # layout (V3): two lines, so the row fits a small screen
		b.add_theme_font_size_override("font_size", 16)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size = Vector2(300, 0)
		var on := UITheme.card(Pal.UI_ACCENT, Pal.UI_INK, 10, 3, false)
		b.add_theme_stylebox_override("pressed", on)
		b.add_theme_stylebox_override("hover_pressed", on)
		b.add_theme_color_override("font_pressed_color", Color.WHITE)
		b.add_theme_color_override("font_hover_pressed_color", Color.WHITE)
		b.pressed.connect(func(): _pick_mode(mid))
		how.add_child(b)
		_mode_btns[mid] = b
	_strike = CheckBox.new()
	_strike.text = "One Strike: a single walkout ends the tour"
	_strike.visible = false
	v.add_child(_strike)   # layout (V3): its own line under the modes
	_where = UITheme.label("WHERE?", 18, "bold", Pal.UI_INK_SOFT)
	v.add_child(_where)
	var locs := HBoxContainer.new()
	locs.add_theme_constant_override("separation", 12)
	v.add_child(locs)
	for l in _sorted(Content.locations, ["main_street", "express", "orbital"]):
		var ld := l as LocationDef
		if not ld.playable:
			continue
		var c := _card(ld.accent, ld.display_name, ld.tagline, _supply_line(ld), Vector2(352, 266), [], ld.description)
		var id: StringName = ld.id
		c.pressed.connect(func(): _pick_location(id))
		locs.add_child(c)
		_loc_cards[id] = c
	v.add_child(UITheme.label("WHAT KIND OF PLACE?", 18, "bold", Pal.UI_INK_SOFT))
	var fmts := HBoxContainer.new()
	fmts.add_theme_constant_override("separation", 12)
	v.add_child(fmts)
	for f in _sorted(Content.formats, ["diner", "coffee_shop", "pizza_parlor", "bar"]):
		var fd := f as RestaurantFormatDef
		if not fd.playable:
			continue
		var hours := "Open %s – %s" % [GameConst.clock_text(fd.open_hour).replace(":00", ""), GameConst.clock_text(fd.close_hour).replace(":00", "")]
		var c2 := _card(fd.accent, fd.display_name, fd.tagline, hours, Vector2(258, 196), fd.menu)
		var id2: StringName = fd.id
		c2.pressed.connect(func(): _pick_format(id2))
		fmts.add_child(c2)
		_fmt_cards[id2] = c2
	# How hard (kept by this restaurant for good) and which run (the seed).
	var opts := HBoxContainer.new()
	opts.add_theme_constant_override("separation", 8)
	v.add_child(opts)
	opts.add_child(UITheme.label("Difficulty", 18, "bold"))
	_difficulty = Difficulty.setting_level()
	for i in Difficulty.NAMES.size():
		var db := Button.new()
		db.toggle_mode = true
		db.text = Difficulty.NAMES[i]
		db.add_theme_font_size_override("font_size", 16)
		var on2 := UITheme.card(Pal.UI_ACCENT, Pal.UI_INK, 8, 3, false)
		db.add_theme_stylebox_override("pressed", on2)
		db.add_theme_stylebox_override("hover_pressed", on2)
		db.add_theme_color_override("font_pressed_color", Color.WHITE)
		db.add_theme_color_override("font_hover_pressed_color", Color.WHITE)
		var lvl := i
		db.pressed.connect(func(): _pick_difficulty(lvl))
		opts.add_child(db)
		_diff_btns.push_back(db)
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(18, 0)
	opts.add_child(gap)
	opts.add_child(UITheme.label("Seed", 18, "bold"))
	_seed = LineEdit.new()
	_seed.custom_minimum_size = Vector2(150, 0)
	_seed.max_length = 16
	_seed.placeholder_text = "any word or number"
	_seed.tooltip_text = "The same seed gives the same papers, deals, goals and events. Leave it, or type one to replay a run."
	_seed.text = str(Career.new_seed())
	opts.add_child(_seed)
	opts.add_child(UITheme.button("New seed", func(): _seed.text = str(Career.new_seed()), 16))
	_diff_blurb = UITheme.label("", 14, "regular", Pal.UI_INK_SOFT)
	_diff_blurb.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_diff_blurb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_diff_blurb.custom_minimum_size = Vector2(240, 0)
	opts.add_child(_diff_blurb)
	_pick_difficulty(_difficulty)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	v.add_child(row)
	row.add_child(UITheme.label("Name", 20, "bold"))
	_name = LineEdit.new()
	_name.custom_minimum_size = Vector2(380, 0)
	_name.max_length = 28
	_name.text_changed.connect(func(_t): _name_edited = true)
	row.add_child(_name)
	var sp2 := Control.new()
	sp2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(sp2)
	_guide = CheckBox.new()   # hook: T1
	_guide.text = "Show me how"   # hook: T1
	_guide.tooltip_text = "A guided first day: learn the kitchen step by step, at your own pace."   # hook: T1
	_guide.button_pressed = GuideMemory.should_offer_walk()   # hook: T1
	row.add_child(_guide)   # hook: T1
	_kitchen_open = UITheme.button("Open my saved kitchen", func(): _go_kitchen_saved(), 20)   # hook: T1
	row.add_child(_kitchen_open)   # hook: T1
	var host := UITheme.button("Host Online", func(): _go(true), 20)
	row.add_child(host)
	var go := UITheme.primary(UITheme.button("Open for Business!", func(): _go(false), 24))   # style (V3): the main action
	go.name = "Go"
	_go_btn = go   # hook: T1
	row.add_child(go)
	_status = UITheme.label("", 17, "bold", Pal.UI_BAD)
	v.add_child(_status)
	_pick_location(location_id)
	_pick_format(format_id)
	_pick_mode(mode)


func _sorted(table: Dictionary, order: Array) -> Array:
	var arr := table.values()
	arr.sort_custom(func(a, b):
		var ia := order.find(String(a.id))
		var ib := order.find(String(b.id))
		ia = 99 if ia < 0 else ia
		ib = 99 if ib < 0 else ib
		return ia < ib or (ia == ib and String(a.id) < String(b.id)))
	return arr


func _supply_line(l: LocationDef) -> String:
	match l.supply_mode:
		"market":
			return "Ingredients: market stalls at every stop"
		"grow":
			return "Ingredients: grow them or print them"
	return "Ingredients: order a delivery truck"


## A selectable card: colour band with the name, a tagline, a detail line and
## (for restaurant types) the menu as pictures.
func _card(accent: Color, title: String, tagline: String, detail: String, size_px: Vector2, menu: Array, body := "") -> Button:
	var b := Button.new()
	b.toggle_mode = true
	b.custom_minimum_size = size_px
	b.focus_mode = Control.FOCUS_ALL
	b.add_theme_stylebox_override("normal", UITheme.card(Color("fffaf0"), Pal.UI_INK_SOFT, 12, 2, false))
	b.add_theme_stylebox_override("hover", UITheme.card(Color("fff7e6"), Pal.UI_INK, 12, 3, false))
	b.add_theme_stylebox_override("pressed", UITheme.card(Color("fff2cf"), accent, 12, 5, false))
	b.add_theme_stylebox_override("hover_pressed", UITheme.card(Color("fff2cf"), accent, 12, 5, false))
	b.add_theme_stylebox_override("focus", UITheme.card(Color(0, 0, 0, 0), Pal.UI_ACCENT, 12, 3, false))
	b.focus_entered.connect(func(): Audio.play_ui(&"ui_move", -6.0))  # hook: W1
	var v := VBoxContainer.new()
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	v.offset_left = 10
	v.offset_right = -10
	v.offset_top = 10
	v.offset_bottom = -8
	v.add_theme_constant_override("separation", 4)
	b.add_child(v)
	var band := PanelContainer.new()
	band.mouse_filter = Control.MOUSE_FILTER_IGNORE
	band.add_theme_stylebox_override("panel", UITheme.card(accent, accent.darkened(0.25), 8, 2, false))
	var t := UITheme.label(title, 22, "bold", Color.WHITE)
	t.mouse_filter = Control.MOUSE_FILTER_IGNORE
	band.add_child(t)
	v.add_child(band)
	var tl := UITheme.label(tagline, 16, "bold", Pal.UI_INK)
	tl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(tl)
	if body != "":
		var bl := UITheme.label(body, 14, "regular", Pal.UI_INK)
		bl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		bl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		v.add_child(bl)
	if not menu.is_empty():
		var icons := HBoxContainer.new()
		icons.mouse_filter = Control.MOUSE_FILTER_IGNORE
		icons.add_theme_constant_override("separation", 2)
		for rid in menu:
			var tr := TextureRect.new()
			tr.custom_minimum_size = Vector2(52, 52)
			tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			tr.texture = IconRenderer.get_icon("recipe:%s" % rid)
			tr.tooltip_text = Content.display_name(rid)
			tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
			icons.add_child(tr)
		v.add_child(icons)
	var sp := Control.new()
	sp.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(sp)
	var d := UITheme.label(detail, 14, "regular", Pal.UI_INK_SOFT)
	d.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	d.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(d)
	return b


func _pick_mode(m: String) -> void:
	mode = m
	for k in _mode_btns:
		(_mode_btns[k] as Button).set_pressed_no_signal(k == m)
	var tour := m == "tour"
	_strike.visible = tour
	_where.text = "WHERE? The tour starts on %s, then the train, then the space station" % Tour.place_name(Tour.LEGS[0]) if tour else "WHERE?"
	for k in _loc_cards:
		(_loc_cards[k] as Button).disabled = tour and k != Tour.LEGS[0]
	if tour:
		_pick_location(Tour.LEGS[0])
	_kitchen_mode_ui()   # hook: T1


func _pick_location(id: StringName) -> void:
	if mode == "tour" and id != Tour.LEGS[0]:
		return
	location_id = id
	for k in _loc_cards:
		(_loc_cards[k] as Button).set_pressed_no_signal(k == id)
	_confirm = false
	_status.text = ""
	preview_changed.emit(location_id, format_id)


func _pick_format(id: StringName) -> void:
	format_id = id
	for k in _fmt_cards:
		(_fmt_cards[k] as Button).set_pressed_no_signal(k == id)
	var fd: RestaurantFormatDef = Content.formats.get(id)
	if fd and not _name_edited:
		_name.text = fd.default_name
		_name_edited = false
	_confirm = false
	_status.text = ""
	preview_changed.emit(location_id, format_id)


func _go(host: bool) -> void:
	var kitchen := mode == "kitchen"   # hook: T1
	if (Sandbox.has_saved_kitchen() if kitchen else Saves.has_save()) and not _confirm:   # hook: T1
		_confirm = true
		_status.text = "This replaces your saved test kitchen. Press again to confirm." if kitchen else "This replaces your current restaurant. Press again to confirm."   # hook: T1
		Audio.play_ui(&"error")
		return
	var setup := {"location": String(location_id), "format": String(format_id), "name": _name.text.strip_edges(), "mode": mode, "strike": _strike.button_pressed,
		"seed": _seed.text.strip_edges(), "difficulty": _difficulty}
	if not kitchen:   # hook: T1 (tips on in a real game; the guided day if asked for)
		setup["teach"] = true   # hook: T1
		setup["guide"] = _guide != null and _guide.button_pressed   # hook: T1
	started.emit(setup, host)


## hook: T1. The test kitchen: no guided day, a confirm over its own slot,
## and a way back into the saved one.
func _kitchen_mode_ui() -> void:
	var k := mode == "kitchen"
	if _guide:
		_guide.visible = not k
	if _kitchen_open:
		_kitchen_open.visible = k and Sandbox.has_saved_kitchen()
	if _go_btn:
		_go_btn.text = "Open a New Test Kitchen" if k else "Open for Business!"
	if _status and k and Sandbox.has_saved_kitchen() and not _confirm:
		_status.text = ""
	_confirm = false


func _go_kitchen_saved() -> void:
	started.emit({"mode": "kitchen", "continue": true, "location": String(location_id), "format": String(format_id)}, false)


func _pick_difficulty(lvl: int) -> void:
	_difficulty = clampi(lvl, 0, Difficulty.PRESETS.size() - 1)
	for i in _diff_btns.size():
		_diff_btns[i].set_pressed_no_signal(i == _difficulty)
	if _diff_blurb:
		_diff_blurb.text = Difficulty.BLURBS[_difficulty] + " Kept by this restaurant."


## Opening the panel: a fresh seed for a fresh restaurant.
func focus_first() -> void:
	if _seed:
		_seed.text = str(Career.new_seed())
	if _loc_cards.has(location_id):
		(_loc_cards[location_id] as Button).grab_focus()


func _unhandled_input(event: InputEvent) -> void:
	if visible and event.is_action_pressed("ui_cancel"):
		closed.emit()
		get_viewport().set_input_as_handled()
