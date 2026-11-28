class_name SettingsPanel
extends VBoxContainer
## The tabbed settings screen: Display, Graphics, Sound, Game, Controls and
## Comfort. Every control can be reached and changed with a keyboard or a
## gamepad alone: up/down moves between rows, left/right changes a value,
## and the shoulder buttons (or Page Up/Down) switch tabs.
##
## Other packages add a tab with
##   SettingsPanel.register_tab("Title", func() -> Control: return my_panel())
## (the callable runs the first time that tab is opened).

## Pressed "Back" or Cancel: whoever shows the panel hides it again.
signal back_requested

const BUILTIN_TABS := ["Display", "Graphics", "Sound", "Game", "Controls", "Comfort"]
## Which Settings section each built-in tab's reset button puts back.
const RESET_SECTIONS := {"Display": "display", "Graphics": "graphics", "Sound": "sound", "Game": "game", "Comfort": "comfort"}
const LABEL_WIDTH := 240.0
## The tallest the scrolling tab body gets before it scrolls.
const MAX_BODY_HEIGHT := 500.0

var _titles: Array[String] = []
var _builders: Array[Callable] = []
var _pages: Array[Control] = []
var _tab_buttons: Array[Button] = []
var _current := 0
var _scroll: ScrollContainer
var _body: VBoxContainer
var _reset_btn: Button
var _back_btn: Button
var _with_back := false
var _bindings := {}


## Adds a tab to every settings screen created from now on. `build` takes no
## arguments and returns the tab's content (a Control). Registering a title
## twice replaces the first.
static func register_tab(title: String, build: Callable) -> void:
	# Kept in the Settings autoload (not a static) so a registered lambda is
	# released with the scene tree, before its script is unloaded.
	for t in Settings.extra_tabs:
		if t["title"] == title:
			t["build"] = build
			return
	Settings.extra_tabs.push_back({"title": title, "build": build})


## `with_back` adds a Back button (and makes Cancel emit `back_requested`).
static func make(with_back := false) -> SettingsPanel:
	var p := SettingsPanel.new()
	p._with_back = with_back
	p._build()
	return p


func _build() -> void:
	add_theme_constant_override("separation", 8)
	custom_minimum_size = Vector2(620, 0)
	_titles.assign(BUILTIN_TABS)
	_builders.assign([_page_display, _page_graphics, _page_sound, _page_game, _page_controls, _page_comfort])
	for t in Settings.extra_tabs:
		_titles.push_back(t["title"])
		_builders.push_back(t["build"])
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 5)
	add_child(bar)
	for i in _titles.size():
		var b := UITheme.button(_titles[i], func(): _show_tab(i), 17)
		b.toggle_mode = true
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.focus_entered.connect(func(): _show_tab(i))
		bar.add_child(b)
		_tab_buttons.push_back(b)
		_pages.push_back(null)
	_scroll = ScrollContainer.new()
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.follow_focus = true
	_scroll.get_v_scroll_bar().custom_minimum_size.x = 10   # the theme's bar has no width of its own
	_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(_scroll)
	_body = VBoxContainer.new()
	_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.add_child(_body)
	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation", 8)
	add_child(foot)
	_reset_btn = UITheme.button("Reset these to defaults", _reset_current, 17)
	foot.add_child(_reset_btn)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	foot.add_child(spacer)
	if _with_back:
		_back_btn = UITheme.button("Back", func(): back_requested.emit(), 18)
		_back_btn.custom_minimum_size = Vector2(140, 0)
		foot.add_child(_back_btn)
	Settings.changed.connect(_on_changed)
	_show_tab(0)


func _enter_tree() -> void:
	get_tree().root.size_changed.connect(_fit)


func _exit_tree() -> void:
	if get_tree().root.size_changed.is_connected(_fit):
		get_tree().root.size_changed.disconnect(_fit)


func _notification(what: int) -> void:
	if what == NOTIFICATION_VISIBILITY_CHANGED and is_visible_in_tree():
		_fit.call_deferred()


## Puts keyboard/gamepad focus on the current tab.
func focus_first() -> void:
	if not _tab_buttons.is_empty():
		_tab_buttons[_current].grab_focus()


func _unhandled_input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	if _with_back and event.is_action_pressed("ui_cancel"):
		back_requested.emit()
		get_viewport().set_input_as_handled()
		return
	var dir := 0
	if event is InputEventJoypadButton and event.pressed:
		if event.button_index == JOY_BUTTON_LEFT_SHOULDER:
			dir = -1
		elif event.button_index == JOY_BUTTON_RIGHT_SHOULDER:
			dir = 1
	elif event.is_action_pressed("ui_page_up"):
		dir = -1
	elif event.is_action_pressed("ui_page_down"):
		dir = 1
	if dir != 0:
		_show_tab(clampi(_current + dir, 0, _titles.size() - 1))
		_tab_buttons[_current].grab_focus()
		get_viewport().set_input_as_handled()


# -----------------------------------------------------------------------------
# Tabs
# -----------------------------------------------------------------------------

func _show_tab(i: int) -> void:
	if i < 0 or i >= _titles.size():
		return
	if i != _current:
		Audio.play_ui(&"ui_tab")  # hook: W1
	_current = i
	for j in _tab_buttons.size():
		_tab_buttons[j].set_pressed_no_signal(j == i)
		UITheme.tab_style(_tab_buttons[j], j == i)
	if _pages[i] == null:
		var c = _builders[i].call()
		if not c is Control:
			c = UITheme.label("Nothing to show here.", 16, "regular", Pal.UI_INK_SOFT)
		_pages[i] = c
		_body.add_child(c)
	for j in _pages.size():
		if _pages[j]:
			_pages[j].visible = j == i
	_reset_btn.visible = RESET_SECTIONS.has(_titles[i])
	# Opening the real controls screen (not walking along the tab bar) puts
	# focus on its first row.
	if _titles[i] == "Controls" and _pages[i].has_method("focus_first") and not _tab_has_focus():
		_pages[i].focus_first.call_deferred()
	_fit.call_deferred()
	_link_focus.call_deferred()


func _tab_has_focus() -> bool:
	var f := get_viewport().gui_get_focus_owner() if is_inside_tree() else null
	return f != null and f in _tab_buttons


func _reset_current() -> void:
	var section: String = RESET_SECTIONS.get(_titles[_current], "")
	if section != "":
		Settings.reset_to_defaults(section)


## The scrolling area is as tall as its tab needs, but never taller than the
## screen allows, so the whole panel fits a small display.
func _fit() -> void:
	if not is_inside_tree() or _scroll == null:
		return
	var page := _pages[_current]
	var natural := page.get_combined_minimum_size().y if page else 200.0
	# Never taller than ~500: with the tab bar and footer the card then fits a
	# 1280x800 screen at 120% scale, and longer tabs scroll (focus follows).
	var room := minf(get_viewport_rect().size.y - 300.0, MAX_BODY_HEIGHT)
	_scroll.custom_minimum_size.y = clampf(natural + 6.0, 150.0, maxf(150.0, room))


## Moves between the tab bar, the rows and the footer with up and down.
func _link_focus() -> void:
	var page := _pages[_current]
	if page == null or not is_inside_tree():
		return
	var items: Array[Control] = []
	_collect_focusable(page, items)
	var tab := _tab_buttons[_current]
	var foot: Control = _reset_btn if _reset_btn.visible else _back_btn
	for b in _tab_buttons:
		if not items.is_empty():
			b.focus_neighbor_bottom = b.get_path_to(items[0])
	if not items.is_empty():
		items[0].focus_neighbor_top = items[0].get_path_to(tab)
		if foot:
			items[items.size() - 1].focus_neighbor_bottom = items[items.size() - 1].get_path_to(foot)
			foot.focus_neighbor_top = foot.get_path_to(items[items.size() - 1])
			if _back_btn and _back_btn != foot:
				_back_btn.focus_neighbor_top = _back_btn.get_path_to(items[items.size() - 1])


func _collect_focusable(n: Node, out: Array[Control]) -> void:
	for c in n.get_children():
		if c is Control:
			if c.focus_mode != Control.FOCUS_NONE and c.visible:
				out.push_back(c)
			if c.visible:
				_collect_focusable(c, out)


# -----------------------------------------------------------------------------
# Binding controls to settings
# -----------------------------------------------------------------------------

func _bind(key: String, refresh: Callable) -> void:
	if not _bindings.has(key):
		_bindings[key] = []
	_bindings[key].push_back(refresh)


func _on_changed(key: String) -> void:
	for cb in _bindings.get(key, []):
		cb.call()


func _new_page() -> VBoxContainer:
	var p := VBoxContainer.new()
	p.add_theme_constant_override("separation", 3)
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	p.visible = false
	return p


## A labelled row. The row lights up while `focus_ctl` has focus, so it is
## always clear what a gamepad is on.
func _row(text: String, ctl: Control, focus_ctl: Control, hint := "") -> Control:
	var flat := StyleBoxFlat.new()
	flat.bg_color = Color(1, 1, 1, 0)
	flat.border_color = Color(1, 1, 1, 0)
	flat.set_border_width_all(2)
	flat.set_corner_radius_all(10)
	flat.content_margin_left = 8
	flat.content_margin_right = 8
	flat.content_margin_top = 3
	flat.content_margin_bottom = 3
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", flat)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 0)
	panel.add_child(v)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 10)
	v.add_child(h)
	var l := UITheme.label(text, 18, "bold")
	l.custom_minimum_size = Vector2(LABEL_WIDTH, 0)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(l)
	ctl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(ctl)
	if hint != "":
		var hl := UITheme.label(hint, 14, "regular", Pal.UI_INK_SOFT)
		hl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		hl.custom_minimum_size = Vector2(300, 0)
		v.add_child(hl)
	focus_ctl.focus_entered.connect(func():
		flat.bg_color = Color(1, 0.96, 0.84, 0.9)
		flat.border_color = Pal.UI_ACCENT)
	focus_ctl.focus_exited.connect(func():
		flat.bg_color = Color(1, 1, 1, 0)
		flat.border_color = Color(1, 1, 1, 0))
	return panel


## A row that picks one of a few values: [[label, value], ...].
func _choice(page: Control, text: String, key: String, options: Array, hint := "") -> Stepper:
	var st := Stepper.new()
	st.set_options(options)
	st.select(Settings.get_value(key))
	st.picked.connect(func(v): Settings.set_value(key, v))
	_bind(key, func(): st.select(Settings.get_value(key)))
	page.add_child(_row(text, st, st.button, hint))
	return st


func _toggle(page: Control, text: String, key: String, hint := "") -> Stepper:
	return _choice(page, text, key, [["Off", false], ["On", true]], hint)


func _slider(page: Control, text: String, key: String, hint := "") -> void:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 8)
	var s := HSlider.new()
	s.min_value = 0.0
	s.max_value = 1.0
	s.step = 0.05
	s.value = float(Settings.get_value(key))
	s.custom_minimum_size = Vector2(240, 28)
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(s)
	var val := UITheme.label("%d%%" % roundi(s.value * 100.0), 18, "bold")
	val.custom_minimum_size = Vector2(56, 0)
	val.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	h.add_child(val)
	s.value_changed.connect(func(v):
		val.text = "%d%%" % roundi(v * 100.0)
		Settings.set_value(key, v))
	_bind(key, func():
		s.set_value_no_signal(float(Settings.get_value(key)))
		val.text = "%d%%" % roundi(s.value * 100.0))
	page.add_child(_row(text, h, s, hint))


# -----------------------------------------------------------------------------
# The tabs
# -----------------------------------------------------------------------------

func _page_display() -> Control:
	var p := _new_page()
	_choice(p, "Window", "window_mode", [["Windowed", 0], ["Borderless fullscreen", 1], ["Exclusive fullscreen", 2]])
	var res_opts := []
	for r in Settings.resolution_choices():
		res_opts.push_back(["%d x %d" % [r.x, r.y], r])
	var res := _choice(p, "Resolution", "resolution", res_opts, "For windowed and exclusive fullscreen. Borderless uses your desktop size.")
	res.set_enabled(int(Settings.get_value("window_mode")) != 1)
	_bind("window_mode", func(): res.set_enabled(int(Settings.get_value("window_mode")) != 1))
	_choice(p, "V-sync", "vsync", [["Off", 0], ["On", 1], ["Adaptive", 2]], "On avoids torn pictures. Adaptive only syncs when you reach full speed.")
	_choice(p, "Frame limit", "max_fps", [["30", 30], ["60", 60], ["120", 120], ["144", 144], ["Unlimited", 0]], "A lower limit saves power and heat.")
	var scales := []
	for pct in range(80, 150, 10):
		scales.push_back(["%d%%" % pct, pct / 100.0])
	_choice(p, "Interface size", "ui_scale", scales, "Makes menus and the HUD bigger or smaller.")
	return p


func _page_graphics() -> Control:
	var p := _new_page()
	var base := [["Low", "low"], ["Medium", "medium"], ["High", "high"], ["Ultra", "ultra"]]
	var preset := _choice(p, "Quality", "quality_preset", base, "Sets everything below. Changing any of them yourself makes it Custom.")
	var sync_preset := func():
		var cur: String = Settings.get_value("quality_preset")
		preset.set_options(base + [["Custom", "custom"]] if cur == "custom" else base)
		preset.select(cur)
	sync_preset.call()
	_bind("quality_preset", sync_preset)
	_choice(p, "3D resolution", "render_scale", [["50%", 0.5], ["60%", 0.6], ["67%", 0.67], ["75%", 0.75], ["85%", 0.85], ["100%", 1.0]], "Draws the world smaller and stretches it (sharpened). Faster on slow cards.")
	_choice(p, "Anti-aliasing", "msaa", [["Off", 0], ["2x", 1], ["4x", 2], ["8x", 3]], "While the miniature blur (tilt-shift) is on, 2x is drawn as 4x: the blur needs it.")
	_toggle(p, "Edge smoothing (FXAA)", "fxaa")
	_choice(p, "Ambient shadows", "ssao_level", [["Off", 0], ["Low", 1], ["Medium", 2], ["High", 3]], "Darkens corners and gaps for depth.")
	_toggle(p, "Half-size ambient shadows", "ssao_half_size")
	_toggle(p, "Glow", "glow")
	_toggle(p, "Miniature blur (tilt-shift)", "tilt_shift")
	_choice(p, "Shadow detail", "shadow_size", [["1024", 1024], ["2048", 2048], ["4096", 4096], ["8192", 8192]], "Sharper shadows use more video memory.")
	_choice(p, "Shadow softness", "shadow_quality", [["Hard", 0], ["Very low", 1], ["Low", 2], ["Medium", 3], ["High", 4], ["Ultra", 5]])
	_choice(p, "Shadow distance", "shadow_distance", [["40 m", 40.0], ["60 m", 60.0], ["80 m", 80.0], ["110 m", 110.0], ["140 m", 140.0]])
	return p


func _page_sound() -> Control:
	var p := _new_page()
	_slider(p, "Master", "master_volume")
	_slider(p, "Music", "music_volume")
	_slider(p, "Effects", "sfx_volume")
	return p


func _page_game() -> Control:
	var p := _new_page()
	var opts := []
	for i in Difficulty.NAMES.size():
		opts.push_back([Difficulty.NAMES[i], i])
	# The setting is the default for new restaurants; a restaurant keeps the
	# level it was started on, which is said here too.
	var blurb := UITheme.label(Difficulty.BLURBS[Difficulty.setting_level()], 15, "regular", Pal.UI_INK_SOFT)
	blurb.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	blurb.custom_minimum_size = Vector2(300, 0)
	_choice(p, "Difficulty for new restaurants", "difficulty", opts, "Each restaurant keeps the level it was started on. The host's restaurant sets it for everyone online.")
	_bind("difficulty", func(): blurb.text = Difficulty.BLURBS[Difficulty.setting_level()])
	p.add_child(blurb)
	var w := GameWorld.current
	if w != null and is_instance_valid(w) and w.difficulty_started >= 0:
		var now := UITheme.label("This restaurant: %s" % Difficulty.NAMES[Difficulty.level()], 17, "bold", Pal.UI_ACCENT)
		p.add_child(now)
	return p


func _page_controls() -> Control:
	return ControlsPanel.make()


func _page_comfort() -> Control:
	var p := _new_page()
	_slider(p, "Screen shake", "shake_scale", "How much the camera shakes when something crashes or breaks.")
	_toggle(p, "Reduce flashing", "reduce_flashing", "Skips bright flashes and sudden changes of light.")
	_choice(p, "Text size", "text_size", [["Normal", 0], ["Large", 1], ["Extra large", 2]], "Makes the whole interface larger (on top of Interface size).")
	_toggle(p, "Colour-blind help", "colorblind_assist", "Adds shapes and letters where colour is the only clue.")
	_toggle(p, "Pause when the window loses focus", "pause_on_focus_loss", "Offline games only.")
	return p


# -----------------------------------------------------------------------------
# A value picker that works with left/right
# -----------------------------------------------------------------------------

class Stepper extends HBoxContainer:
	signal picked(value: Variant)

	var options: Array = []   ## [[label, value], ...]
	var index := 0
	var button: Button
	var _left: Button
	var _right: Button

	func _init() -> void:
		add_theme_constant_override("separation", 6)
		_left = UITheme.button("<", func(): step(-1, false), 18)
		_left.focus_mode = Control.FOCUS_NONE
		_left.custom_minimum_size = Vector2(40, 0)
		add_child(_left)
		button = UITheme.button("", func(): step(1, true), 18)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.custom_minimum_size = Vector2(200, 0)
		button.gui_input.connect(_on_gui_input)
		add_child(button)
		_right = UITheme.button(">", func(): step(1, false), 18)
		_right.focus_mode = Control.FOCUS_NONE
		_right.custom_minimum_size = Vector2(40, 0)
		add_child(_right)

	func set_options(opts: Array) -> void:
		options = opts
		index = clampi(index, 0, maxi(options.size() - 1, 0))
		_refresh()

	## Shows `value` (the closest option when there is no exact match). Does
	## not emit `picked`.
	func select(value: Variant) -> void:
		var best := 0
		var best_d := INF
		for i in options.size():
			var o = options[i][1]
			if typeof(o) == typeof(value) and o == value:
				best = i
				best_d = 0.0
				break
			var d := INF
			if (o is float or o is int) and (value is float or value is int):
				d = absf(float(o) - float(value))
			elif o is Vector2i and value is Vector2i:
				d = absf(float(o.x * o.y) - float(value.x * value.y))
			if d < best_d:
				best_d = d
				best = i
		index = best
		_refresh()

	func set_enabled(on: bool) -> void:
		button.disabled = not on
		_refresh()

	## Moves to the next or previous option. `wrap` goes round from the last
	## to the first (used by Accept); left/right stop at the ends.
	func step(dir: int, wrap: bool) -> void:
		if options.is_empty() or button.disabled:
			return
		var n := index + dir
		if wrap:
			n = posmod(n, options.size())
		else:
			n = clampi(n, 0, options.size() - 1)
		if n == index:
			return
		index = n
		_refresh()
		picked.emit(options[index][1])

	func _refresh() -> void:
		if options.is_empty():
			button.text = ""
			return
		button.text = String(options[index][0])
		_left.disabled = button.disabled or index <= 0
		_right.disabled = button.disabled or index >= options.size() - 1

	func _on_gui_input(event: InputEvent) -> void:
		if event.is_action_pressed("ui_left", true):
			step(-1, false)
			button.accept_event()
		elif event.is_action_pressed("ui_right", true):
			step(1, false)
			button.accept_event()
