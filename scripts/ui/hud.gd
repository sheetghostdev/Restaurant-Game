class_name HUD
extends Control
## Minimal in-game UI. The restaurant itself carries most information; the HUD
## adds the clock, money, reputation, order tickets, alerts, per-player hints
## and progress rings for work in progress.

var world: GameWorld
var icons: IconRenderer

var _day_label: Label
var _phase_label: Label
var _theme_label: Label          ## Train: "Next stop: Millbrook · 42 s"
var _clock_label: Label
var _day_bar: DayBar
var _money_label: Label
var _money_delta: Label
var _stars: StarMeter
var _star_delta: Label
var _streak: Label
var _tickets: HBoxContainer
var _alerts: VBoxContainer
var _toasts: VBoxContainer
var _banner: Label
var _chips: HBoxContainer
var _join_hint: Label
var _forecast: PanelContainer
var _forecast_body: VBoxContainer
var _overlay: WorldOverlay
var _alert_rows := {}
var _chip_rows := {}
var results: ResultsScreen
var paper: PaperUI
var catalog: CatalogUI
var pause_menu: PauseMenu
var recipe_book: RecipeBook
var debug_panel: DebugPanel
var _shown_money := 0.0
var _ticket_key := ""
var _ticket_bars := {}       ## table number -> PaperTicket
var _top_left: Control
var _top_right: Control
var _hazard: PanelContainer          ## the coming or running hazard, under the clock
var _hazard_label: Label
var _hazard_bar: ProgressBar
var _hazard_fill: StyleBoxFlat
var _hazard_full := 1.0
var _hazard_phase := -1
var _today_full: VBoxContainer       ## the Today/Evening panel, opened
var _today_strip: VBoxContainer      ## the same, folded to a strip
var _today_open := true              ## showing the whole panel
var _today_pinned := false           ## opened by the player (stays open)
var _today_t := 0.0                  ## seconds before it folds by itself
var _today_from := {}                ## local player -> where they stood when it opened
var _nav: UINav

const TICKET_GAP := 10.0
const TOP := 12.0            ## the ticket rail's top edge
const BOTTOM_BAND := 54.0    ## kept clear for the player chips
const SIDE := 18.0           ## the gap at the screen's edges
const RIGHT_W := 300.0       ## the right-hand column (money, Today, toasts)
const TODAY_FOLD := 8.0      ## seconds the Today panel stays open on its own
const MAX_TOASTS := 4


func _ready() -> void:
	world = get_parent().get_parent() as GameWorld
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	theme = UITheme.get_theme()
	icons = IconRenderer.new()
	add_child(icons)
	_overlay = WorldOverlay.new()
	_overlay.hud = self
	add_child(_overlay)
	_build_top_left()
	_build_top_right()
	_build_tickets()
	_build_alerts()
	_build_toasts()
	_build_banner()
	_build_chips()
	_build_forecast()
	results = ResultsScreen.new()
	results.hud = self
	add_child(results)
	paper = PaperUI.new()
	paper.hud = self
	add_child(paper)
	catalog = CatalogUI.new()
	catalog.hud = self
	add_child(catalog)
	pause_menu = PauseMenu.new()
	pause_menu.hud = self
	add_child(pause_menu)
	recipe_book = RecipeBook.new()
	recipe_book.hud = self
	add_child(recipe_book)
	debug_panel = DebugPanel.new()
	debug_panel.hud = self
	add_child(debug_panel)
	Events.toast.connect(_on_toast)
	Events.alert.connect(_on_alert)
	Events.money_changed.connect(_on_money)
	Events.reputation_changed.connect(_on_reputation)
	Events.orders_changed.connect(_refresh_tickets)
	Events.phase_changed.connect(_on_phase)
	Events.day_results.connect(func(r): results.show_results(r))
	Events.catalog_requested.connect(func(p, tab): catalog.open_for(p, tab))
	GuideCard.attach(self)   # hook: T1 (the guide card, today's checklist, the test kitchen tools)
	_nav = UINav.attach(self)
	for m in [catalog, pause_menu, results, paper]:
		_nav.track(m)
	# Toasts draw over the catalog, so what a purchase did is seen.
	move_child(_toasts, get_child_count() - 1)


# -----------------------------------------------------------------------------
# Layout
# -----------------------------------------------------------------------------

func _build_top_left() -> void:
	var p := UITheme.panel()
	_top_left = p
	p.position = Vector2(SIDE, 16)
	p.custom_minimum_size = Vector2(250, 0)
	add_child(p)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 0)
	p.add_child(v)
	var row := HBoxContainer.new()
	v.add_child(row)
	_day_label = UITheme.heading("DAY 1", 30)
	row.add_child(_day_label)
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(sp)
	_clock_label = UITheme.label("8:00am", 24, "bold")
	row.add_child(_clock_label)
	_phase_label = UITheme.label("Morning Prep", 18, "bold", Pal.UI_ACCENT)
	v.add_child(_phase_label)
	_theme_label = UITheme.label("", 16, "bold", Pal.UI_INK_SOFT)
	_theme_label.visible = false
	v.add_child(_theme_label)
	_day_bar = DayBar.new()
	_day_bar.hud = self
	_day_bar.custom_minimum_size = Vector2(230, 18)
	v.add_child(_day_bar)
	# The hazard line: its own card under the clock, amber while it is
	# coming (with a draining bar), red while it bites.
	_hazard = PanelContainer.new()
	_hazard.visible = false
	_hazard.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hazard.custom_minimum_size = Vector2(250, 0)
	add_child(_hazard)
	var hv := VBoxContainer.new()
	hv.add_theme_constant_override("separation", 4)
	_hazard.add_child(hv)
	var hr := HBoxContainer.new()
	hr.add_theme_constant_override("separation", UITheme.GAP_S)
	hv.add_child(hr)
	var icon := UIArt.Glyph.make("warn", 26)
	icon.name = "Icon"
	hr.add_child(icon)
	_hazard_label = UITheme.label("", UITheme.SMALL, "bold", UITheme.INK)
	_hazard_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hazard_label.custom_minimum_size = Vector2(170, 0)
	_hazard_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hr.add_child(_hazard_label)
	_hazard_bar = ProgressBar.new()
	_hazard_bar.show_percentage = false
	_hazard_bar.max_value = 1.0
	_hazard_bar.custom_minimum_size = Vector2(0, 8)
	_hazard_fill = StyleBoxFlat.new()
	_hazard_fill.set_corner_radius_all(4)
	_hazard_bar.add_theme_stylebox_override("fill", _hazard_fill)
	hv.add_child(_hazard_bar)


func _build_top_right() -> void:
	var p := UITheme.panel()
	_top_right = p
	p.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	p.position = Vector2(-SIDE, 16)   # right edge 18 px in; grows leftwards
	p.custom_minimum_size = Vector2(220, 0)
	p.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	add_child(p)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 2)
	p.add_child(v)
	var row := HBoxContainer.new()
	v.add_child(row)
	_money_label = UITheme.heading("$0", 32, Pal.UI_MONEY)
	row.add_child(_money_label)
	_money_delta = UITheme.label("", 18, "bold", Pal.UI_MONEY)
	_money_delta.modulate.a = 0.0
	_money_delta.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(_money_delta)
	var srow := HBoxContainer.new()
	v.add_child(srow)
	_stars = StarMeter.new()
	srow.add_child(_stars)
	_star_delta = UITheme.label("", 17, "bold", Pal.UI_BAD)
	_star_delta.modulate.a = 0.0
	srow.add_child(_star_delta)
	_streak = UITheme.label("", 16, "bold", Pal.UI_GOOD)
	_streak.visible = false
	v.add_child(_streak)


## Order rail along the top, between the clock card and the money card: one
## card per table, most impatient first.
func _build_tickets() -> void:
	_tickets = HBoxContainer.new()
	_tickets.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	_tickets.offset_left = 292
	_tickets.offset_right = -252   # clear of the money card
	_tickets.offset_top = TOP
	_tickets.alignment = BoxContainer.ALIGNMENT_CENTER
	_tickets.add_theme_constant_override("separation", int(TICKET_GAP))
	_tickets.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_tickets)


func _build_alerts() -> void:
	_alerts = VBoxContainer.new()
	_alerts.position = Vector2(SIDE, 150)
	_alerts.add_theme_constant_override("separation", 6)
	_alerts.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_alerts)


## Tips and notices stack in the right-hand column, newest at the bottom,
## never over the middle of the restaurant.
func _build_toasts() -> void:
	_toasts = VBoxContainer.new()
	_toasts.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_toasts.position = Vector2(-SIDE - RIGHT_W, 120)
	_toasts.custom_minimum_size = Vector2(RIGHT_W, 0)
	_toasts.add_theme_constant_override("separation", 6)
	_toasts.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_toasts)


func _build_banner() -> void:
	_banner = UITheme.heading("", 64)
	_banner.set_anchors_preset(Control.PRESET_CENTER)
	_banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner.position = Vector2(-500, -170)
	_banner.custom_minimum_size = Vector2(1000, 0)
	_banner.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_banner.add_theme_constant_override("outline_size", 18)
	_banner.add_theme_color_override("font_outline_color", Pal.UI_INK)
	_banner.modulate.a = 0.0
	_banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_banner)


func _build_chips() -> void:
	_chips = HBoxContainer.new()
	_chips.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_chips.offset_left = SIDE
	_chips.offset_right = -SIDE
	_chips.offset_top = -40
	_chips.offset_bottom = -40
	_chips.grow_vertical = Control.GROW_DIRECTION_BEGIN   # taller cards grow upwards
	_chips.alignment = BoxContainer.ALIGNMENT_CENTER
	_chips.add_theme_constant_override("separation", 10)
	_chips.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_chips)
	_join_hint = UITheme.over_scene(UITheme.label("", UITheme.CAPTION, "bold", Color(1, 1, 1, 0.92)), 6)
	_join_hint.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_join_hint.offset_left = SIDE
	_join_hint.offset_right = -SIDE
	_join_hint.offset_top = -30
	_join_hint.offset_bottom = -8
	_join_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_join_hint.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_join_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_join_hint)


## The Today panel (and the Evening one): open when the day starts, folded to
## a strip a few seconds later or as soon as someone moves. The overview
## button (or a click) opens it again.
func _build_forecast() -> void:
	_forecast = UITheme.panel(Color("fbf4e6"))
	_forecast.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_forecast.offset_left = -SIDE - RIGHT_W
	_forecast.offset_right = -SIDE
	_forecast.offset_top = 120
	_forecast.custom_minimum_size = Vector2(RIGHT_W, 0)
	_forecast.mouse_filter = Control.MOUSE_FILTER_STOP
	_forecast.gui_input.connect(func(e: InputEvent):
		if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
			open_today(not _today_open))
	add_child(_forecast)
	var v := VBoxContainer.new()
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_forecast.add_child(v)
	_today_full = VBoxContainer.new()
	_today_full.add_theme_constant_override("separation", 4)
	_today_full.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(_today_full)
	_today_strip = VBoxContainer.new()
	_today_strip.add_theme_constant_override("separation", 2)
	_today_strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(_today_strip)
	_forecast_body = _today_full


# -----------------------------------------------------------------------------
# Updates
# -----------------------------------------------------------------------------

func _process(delta: float) -> void:
	if world == null or world.day == null:
		return
	var d := world.day
	var calm := Settings.reduce_flashing()
	_day_label.text = "DAY %d" % d.day
	_clock_label.text = GameConst.clock_text(d.hour)
	var phase_text := d.phase_name()
	if d.paper_pending():
		phase_text = "Pick today's story"
		_phase_label.add_theme_color_override("font_color", Pal.UI_ACCENT)
	elif d.phase == GameConst.Phase.MORNING:
		# The doors open by themselves: count down to it.
		phase_text = "Prep · opens in %s" % GameConst.countdown(d.prep_left)
		var hurry := d.prep_left <= 15.0 and (calm or fmod(Time.get_ticks_msec() * 0.001, 0.6) < 0.3)
		_phase_label.add_theme_color_override("font_color", Pal.UI_BAD if hurry else Pal.UI_ACCENT)
	elif d.phase == GameConst.Phase.SERVICE and d.is_rush():
		phase_text = "RUSH HOUR!"
		_phase_label.add_theme_color_override("font_color", Pal.UI_BAD)
	else:
		_phase_label.add_theme_color_override("font_color", Pal.UI_ACCENT if d.phase != GameConst.Phase.SERVICE else Pal.UI_GOOD)
	_phase_label.text = phase_text
	var tn := world.theme_node
	var tl: String = tn.status_line() if tn and tn.has_method("status_line") else ""
	# The hazard has its own card; the line under the clock keeps the rest.
	var hz := _hazards()
	var hz_text: String = hz.status_text() if hz else ""
	if hz_text != "" and tl.begins_with(hz_text):
		tl = tl.substr(hz_text.length()).strip_edges()
	if not world.tour.is_empty():
		tl = Tour.status_line(world.tour, d.day) + ("\n" + tl if tl != "" else "")
	_theme_label.visible = tl != ""
	_theme_label.text = tl
	_update_hazard(hz, hz_text)
	_day_bar.queue_redraw()
	# Money count-up
	var target := world.economy.money
	if absf(_shown_money - target) > 0.5:
		_shown_money = lerpf(_shown_money, target, clampf(delta * 6.0, 0, 1))
	else:
		_shown_money = target
	_money_label.text = GameConst.money(_shown_money)
	_money_label.add_theme_color_override("font_color", Pal.UI_MONEY if target >= 0 else Pal.UI_BAD)
	_stars.value = world.economy.reputation
	var sk := world.day.streak
	_streak.visible = sk >= 2 and d.phase in [GameConst.Phase.SERVICE, GameConst.Phase.CLOSING]
	if _streak.visible:
		_streak.text = "STREAK ×%d · tips +%d%%" % [sk, roundi(world.day.tip_bonus() * 100.0)]
	Sandbox.dress_hud(self)   # hook: T1
	_update_chips()
	_forecast.visible = (d.phase == GameConst.Phase.MORNING or d.phase == GameConst.Phase.EVENING) and not paper.visible \
		and not (world.sandbox and world.sandbox.active)   # a test kitchen has no day to plan
	_toasts.visible = not paper.visible and not pause_menu.visible and not results.visible
	if _forecast.visible:
		_update_today(delta)
		if Engine.get_process_frames() % 30 == 0:
			_refresh_forecast()
	_stack_left()
	_keep_clear()
	# Tips and toasts sit under the money card, the Today panel, or the order
	# cards, whichever reaches furthest down.
	var ty := _top_right.position.y + _top_right.size.y + 10.0
	_forecast.position.y = ty
	if _forecast.visible:
		ty += _forecast.size.y + 10.0
	if _tickets.get_child_count() > 0:
		ty = maxf(ty, _tickets.position.y + _tickets.get_combined_minimum_size().y + 12.0)
	_toasts.position.y = ty


## The place's hazard system, if this place has one.
func _hazards() -> PlaceHazards:
	if world.disasters == null or not ("hazards" in world.disasters):
		return null
	return world.disasters.hazards as PlaceHazards


func _update_hazard(hz: PlaceHazards, text: String) -> void:
	var on := hz != null and text != "" and hz.phase != PlaceHazards.Phase.NONE
	_hazard.visible = on
	if not on:
		_hazard_phase = -1
		return
	if hz.phase != _hazard_phase:
		_hazard_phase = hz.phase
		_hazard_full = maxf(hz.left, 1.0)
		var active := hz.phase == PlaceHazards.Phase.ACTIVE
		_hazard.add_theme_stylebox_override("panel", UITheme.card(UITheme.BAD_TINT if active else UITheme.WARN_TINT, UITheme.BAD if active else UITheme.WARN, 12, 3))
		_hazard_fill.bg_color = UITheme.BAD if active else UITheme.WARN
		(_hazard.find_child("Icon", true, false) as UIArt.Glyph).kind = "bad" if active else "warn"
		_hazard.pivot_offset = Vector2(0, 20)
		if not Settings.reduce_flashing():
			_hazard.scale = Vector2(0.7, 0.7)
			create_tween().tween_property(_hazard, "scale", Vector2.ONE, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_hazard_full = maxf(_hazard_full, hz.left)
	_hazard_label.text = text
	_hazard_bar.value = clampf(hz.left / _hazard_full, 0.0, 1.0)


## The left column: clock card, then the hazard card, then alerts.
func _stack_left() -> void:
	var y := _top_left.position.y + _top_left.size.y + 10.0
	if _hazard.visible:
		_hazard.position = Vector2(SIDE, y)
		_hazard.size.x = _top_left.size.x
		y += _hazard.size.y + 8.0
	_alerts.position = Vector2(SIDE, y)


func _on_money(_amount: float, delta: float) -> void:
	if absf(delta) < 0.5:
		return
	_money_delta.text = " %s%s" % ["+" if delta > 0 else "", GameConst.money(delta)]
	_money_delta.add_theme_color_override("font_color", Pal.UI_MONEY if delta > 0 else Pal.UI_BAD)
	_money_delta.modulate.a = 1.0
	var tw := create_tween()
	tw.tween_interval(1.0)
	tw.tween_property(_money_delta, "modulate:a", 0.0, 0.6)
	if Settings.reduce_flashing():
		return
	var tw2 := create_tween()
	_money_label.pivot_offset = _money_label.size * 0.5
	tw2.tween_property(_money_label, "scale", Vector2.ONE * 1.15, 0.08)
	tw2.tween_property(_money_label, "scale", Vector2.ONE, 0.2)


## Reputation moves show next to the stars: green up, red down (with a
## shake), so it's obvious what a walkout or a great meal did. The sign and
## the number say it too, for anyone who can't tell red from green.
func _on_reputation(v: float, d: float) -> void:
	_stars.value = v
	if absf(d) < 0.005:
		return
	_star_delta.text = " %s%.2f★" % ["+" if d > 0 else "−", absf(d)]
	_star_delta.add_theme_color_override("font_color", Pal.UI_GOOD if d > 0 else Pal.UI_BAD)
	_star_delta.modulate.a = 1.0
	var tw := create_tween()
	tw.tween_interval(1.6)
	tw.tween_property(_star_delta, "modulate:a", 0.0, 0.8)
	if absf(d) >= 0.05 and not Settings.reduce_flashing():
		_stars.pivot_offset = _stars.size * 0.5
		_stars.modulate = Color(1.0, 0.55, 0.5) if d < 0 else Color(0.7, 1.0, 0.7)
		var pulse := create_tween()
		pulse.tween_property(_stars, "scale", Vector2.ONE * 1.2, 0.1)
		pulse.tween_property(_stars, "scale", Vector2.ONE, 0.25)
		pulse.parallel().tween_property(_stars, "modulate", Color.WHITE, 0.9)


func _on_phase(phase: int) -> void:
	if phase == GameConst.Phase.MORNING or phase == GameConst.Phase.EVENING:
		_today_open = true
		_today_pinned = false
		_today_t = TODAY_FOLD
		_today_from.clear()
	_refresh_forecast()
	if phase == GameConst.Phase.SERVICE:
		_forecast.visible = false
	if phase != GameConst.Phase.RESULTS:
		results.visible = false


# -----------------------------------------------------------------------------
# The Today panel
# -----------------------------------------------------------------------------

## Is the Today (or Evening) panel folded to its strip?
func today_folded() -> bool:
	return not _today_full.visible


## Opens the panel (`pin`: it stays open until folded again) or folds it.
func open_today(pin: bool) -> void:
	_today_open = pin
	_today_pinned = pin
	_today_t = TODAY_FOLD
	_apply_today()


func _update_today(delta: float) -> void:
	if _today_open and not _today_pinned and not is_modal_open():
		_today_t -= delta
		var moved := false
		for p in world.players():
			if not p.is_local():
				continue
			if not _today_from.has(p):
				_today_from[p] = p.global_position
			elif (p.global_position - (_today_from[p] as Vector3)).length() > 0.75:
				moved = true
		if _today_t <= 0.0 or moved:
			_today_open = false
	_apply_today()


func _apply_today() -> void:
	var full := _today_open or (world.camera and world.camera.overview)
	if _today_full.visible != full:
		_today_full.visible = full
		_today_strip.visible = not full
		_forecast.reset_size()


func _refresh_forecast() -> void:
	for box in [_today_full, _today_strip]:
		for c in box.get_children():
			box.remove_child(c)
			c.queue_free()
	var d := world.day
	var fc: Dictionary = world.replicator.shared.get(&"forecast", {})
	var w := RIGHT_W - 30.0
	var p1: int = Inputs.p1_device if Inputs.p1_device >= 0 else Inputs.KB_A
	if d.phase == GameConst.Phase.MORNING:
		_today_full.add_child(_today_head("Today", "Fold", p1))
		var story := d.headline()
		if not story.is_empty():
			_today_full.add_child(UITheme.para("In the paper: %s" % String(story["title"]), 17, "bold", Pal.UI_ACCENT, w))
		var groups: int = fc.get("g", 0)
		_today_full.add_child(UITheme.label("Expected: ~%d groups" % groups, 18, "bold"))
		var rush := _rush_text(fc)
		if rush != "":
			_today_full.add_child(UITheme.para("Rushes: " + rush, 17, "body", Pal.UI_BAD, w))
		var gl := _goal_rows()
		if not gl.is_empty():
			_today_full.add_child(UITheme.label("Goals", 18, "bold", Pal.UI_ACCENT))
			for g in gl:
				var row := HBoxContainer.new()
				row.add_theme_constant_override("separation", 6)
				var box := UIArt.Glyph.make("tick" if g[1] else "box", 18)
				box.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
				row.add_child(box)
				row.add_child(UITheme.para(String(g[0]), 16, "bold", Pal.UI_INK, w - 24.0))
				_today_full.add_child(row)
		for e in fc.get("f", []):
			_today_full.add_child(UITheme.para("• " + String(e), 16, "body", Pal.UI_WARN.darkened(0.25), w))
		CareerNotes.add_to(_today_full, fc.get("n", []), 16, w)   # hook: P1 (seats, easing, rent, warnings)
		var mode := world.location.supply_mode if world.location else "truck"
		var morning_tip := "Unload the truck, stock the fridge and prep food. Ready early? Hold USE on the OPEN sign. Otherwise the doors open by themselves when the countdown runs out."
		if mode == "market":
			morning_tip = "Shop at the depot market on the platform, stock the fridges and prep food: the train leaves when the countdown runs out."
		elif mode == "grow":
			morning_tip = "Harvest the planters, print what you need and prep food: the doors open when the countdown runs out."
		_today_full.add_child(UITheme.para(morning_tip, UITheme.CAPTION, "regular", Pal.UI_INK_SOFT, w))
		# The strip: groups, rushes, goals as ticks, the rent in one line.
		var top := _today_head("Today", "Details", p1)
		_today_strip.add_child(top)
		_today_strip.add_child(UITheme.label("Expected ~%d groups" % groups, UITheme.CAPTION, "bold", Pal.UI_INK))
		if rush != "":
			var ll := UITheme.label("Rush: " + rush, UITheme.CAPTION, "bold", Pal.UI_BAD.darkened(0.1))
			ll.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			ll.custom_minimum_size = Vector2(w, 0)
			_today_strip.add_child(ll)
		if not gl.is_empty():
			var ticks := HBoxContainer.new()
			ticks.add_theme_constant_override("separation", 4)
			var done := 0
			for g in gl:
				ticks.add_child(UIArt.Glyph.make("tick" if g[1] else "box", 16))
				done += 1 if g[1] else 0
			ticks.add_child(UITheme.label(" %d of %d goals" % [done, gl.size()], UITheme.CAPTION, "bold", Pal.UI_ACCENT))
			_today_strip.add_child(ticks)
		var rent := _rent_note(fc.get("n", []))
		if rent != "":
			var rl := UITheme.label(rent, UITheme.CAPTION, "bold", Pal.UI_INK_SOFT)
			rl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			rl.custom_minimum_size = Vector2(w, 0)
			_today_strip.add_child(rl)
	elif d.phase == GameConst.Phase.EVENING:
		_today_full.add_child(_today_head("Evening", "Fold", p1))
		var truck := world.location == null or world.location.supply_mode == "truck"
		var evening_tip := "Order tomorrow's supplies at the manager's desk: the truck only brings what you order. "
		if not truck:
			evening_tip = "Buy equipment, staff and upgrades at the manager's desk. "
		var rot_dev: int = Inputs.p1_device if Inputs.p1_device >= 0 else Inputs.KB_A
		_today_full.add_child(UITheme.para(evening_tip + "GRAB furniture to pick it up (hold GRAB if something is on it), %s to rotate. Expand at the FOR SALE signs. When you're ready, hold USE on the OPEN sign: lights out, and the next morning's prep starts." % Inputs.glyph(rot_dev, "alt"), UITheme.CAPTION, "regular", Pal.UI_INK_SOFT, w))
		var order_line := ""
		var order_bad := false
		if truck:
			if world.deliveries.ordered_crates() == 0:
				order_line = "Nothing ordered for tomorrow!"
				order_bad = true
			else:
				order_line = "Tomorrow's delivery: %d crates, %s" % [world.deliveries.ordered_crates(), GameConst.money(world.deliveries.order_cost())]
		if order_line != "":
			_today_full.add_child(UITheme.para(order_line, 17, "bold", Pal.UI_BAD if order_bad else Pal.UI_INK, w))
		CareerNotes.add_to(_today_full, fc.get("n", []), 16, w)   # hook: P1 (tomorrow: rent, easing, warnings)
		_today_strip.add_child(_today_head("Evening", "Details", p1))
		if order_line != "":
			var ol := UITheme.label(("! " if order_bad else "") + order_line, UITheme.CAPTION, "bold", Pal.UI_BAD if order_bad else Pal.UI_INK)
			ol.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			ol.custom_minimum_size = Vector2(w, 0)
			_today_strip.add_child(ol)
		var rent2 := _rent_note(fc.get("n", []))
		if rent2 != "":
			var rl2 := UITheme.label(rent2, UITheme.CAPTION, "bold", Pal.UI_INK_SOFT)
			rl2.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			rl2.custom_minimum_size = Vector2(w, 0)
			_today_strip.add_child(rl2)
	_today_full.visible = true
	_today_strip.visible = false
	_apply_today()
	_forecast.reset_size.call_deferred()   # a panel never keeps the height of what it showed before


## The panel's title row: the word, and the button that opens or folds it.
func _today_head(title: String, verb: String, dev: int) -> Control:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 6)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var t := UITheme.heading(title, 24 if verb == "Fold" else 20)
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(t)
	var g := InputGlyph.make(dev, "back", 22.0)
	h.add_child(g)
	var l := UITheme.label(verb, UITheme.CAPTION, "bold", Pal.UI_INK_SOFT)
	l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(l)
	return h


func _rush_text(fc: Dictionary) -> String:
	var rh: Array = fc.get("rh", [])
	var hours := []
	for h in rh:
		hours.push_back(GameConst.clock_text(float(h)).replace(":00", ""))
	return ", ".join(hours)


## Today's goals as [text, done]: the host's own list (which knows what is
## done), else the shared forecast's words.
func _goal_rows() -> Array:
	var out := []
	if Net.is_authority() and not world.day.goals.is_empty():
		for g in world.day.goals:
			out.push_back(["%s (+%s)" % [String(g["text"]), GameConst.money(float(g["reward"]))], bool(g.get("done", false))])
		return out
	var fc: Dictionary = world.replicator.shared.get(&"forecast", {})
	for t in fc.get("goals", []):
		out.push_back([String(t), false])
	return out


## The career note about rent, if there is one, for the strip.
func _rent_note(notes: Array) -> String:
	for n in notes:
		var text := String(n[0]) if n is Array and not (n as Array).is_empty() else String(n)
		if "rent" in text.to_lower():
			return text
	return ""


# -----------------------------------------------------------------------------
# Tickets
# -----------------------------------------------------------------------------

func _refresh_tickets() -> void:
	# Group dishes by table; the group's patience is shared by its tickets.
	var tables := {}
	for t in world.orders.tickets:
		var n := int(t["table"])
		if not tables.has(n):
			tables[n] = {"table": n, "patience": float(t["patience"]), "dishes": {}}
		var e: Dictionary = tables[n]
		e["patience"] = minf(e["patience"], float(t["patience"]))
		var code := RecipeManager.order_code({"recipe": t["recipe"], "extras": t.get("extras", [])})
		e["dishes"][code] = int(e["dishes"].get(code, 0)) + 1
	var list := tables.values()
	list.sort_custom(func(a, b): return a["patience"] < b["patience"] or (a["patience"] == b["patience"] and a["table"] < b["table"]))
	# As many slips as fit the rail; the rest are counted on a "+N" card.
	var shown := []
	var used := 0.0
	for i in list.size():
		var wdt := PaperTicket.estimate_width(list[i]["dishes"]) + TICKET_GAP
		var room := _tickets.size.x - (90.0 if i < list.size() - 1 else 0.0)
		if used + wdt > room and not shown.is_empty():
			break
		used += wdt
		shown.push_back(list[i])
	# Rebuild only when the set of tables or dishes changes; otherwise just
	# move the patience bars.
	var key := ""
	for e in shown:
		key += "%d:%s;" % [e["table"], JSON.stringify(e["dishes"])]
	key += "+%d" % (list.size() - shown.size())
	if key != _ticket_key:
		_ticket_key = key
		_ticket_bars.clear()
		for c in _tickets.get_children():
			c.queue_free()
		for e in shown:
			var ticket := PaperTicket.make(e)
			_ticket_bars[int(e["table"])] = ticket
			_tickets.add_child(ticket)
		if list.size() > shown.size():
			var more := PanelContainer.new()
			more.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
			more.add_theme_stylebox_override("panel", UITheme.card(Pal.UI_INK, Pal.UI_INK, 12, 3))
			var ml := UITheme.label("+%d\ntables" % (list.size() - shown.size()), 22, "display", Pal.UI_PAPER)
			ml.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			more.add_child(ml)
			_tickets.add_child(more)
	for e in shown:
		_set_ticket_patience(int(e["table"]), float(e["patience"]))



## The HUD must never hide the game: the camera frames the restaurant in
## the space between the top band (clock, tickets, money) and the player
## chips, and anything a local player walks behind fades out.
func _keep_clear() -> void:
	var vh := get_viewport_rect().size.y
	if vh <= 0.0:
		return
	var top := maxf(TOP + PaperTicket.BAND, _top_left.position.y + _top_left.size.y) + 6.0
	world.camera.safe_top = top / vh
	world.camera.safe_bottom = BOTTOM_BAND / vh
	var spots: Array[Vector2] = []
	var cam := world.camera
	for p in world.players():
		if p.is_local() and not cam.is_position_behind(p.global_position):
			spots.push_back(cam.unproject_position(p.global_position + Vector3(0, 0.9, 0)))
	var panels: Array = [_top_left, _top_right, _forecast, _toasts, _alerts, _hazard]
	panels.append_array(_tickets.get_children())
	for c in panels:
		var ctl := c as Control
		if ctl == null or not ctl.visible:
			continue
		var r := ctl.get_global_rect().grow(36.0)
		var covered := false
		for sp in spots:
			if r.has_point(sp):
				covered = true
				break
		var want := 0.22 if covered else 1.0
		ctl.modulate.a = move_toward(ctl.modulate.a, want, get_process_delta_time() * 5.0)


func _set_ticket_patience(table: int, pat: float) -> void:
	var t: PaperTicket = _ticket_bars.get(table)
	if t and is_instance_valid(t):
		t.set_patience(pat)


## Something needs doing now (a fire, no plates): a red card with a "!"
## sign under the clock, until it is dealt with.
func _on_alert(id: StringName, text: String, active: bool) -> void:
	if not active:
		if _alert_rows.has(id):
			_alert_rows[id].queue_free()
			_alert_rows.erase(id)
		return
	var row: PanelContainer = _alert_rows.get(id)
	if row == null:
		row = PanelContainer.new()
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_theme_stylebox_override("panel", UITheme.card(UITheme.BAD_TINT, Pal.UI_BAD, 10, 3))
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", UITheme.GAP_S)
		row.add_child(h)
		h.add_child(UIArt.Glyph.make("bad", 22))
		var l := UITheme.label(text, 18, "bold", Pal.UI_BAD.darkened(0.15))
		l.name = "Text"
		h.add_child(l)
		_alerts.add_child(row)
		_alert_rows[id] = row
		row.pivot_offset = Vector2(0, 16)
		if not Settings.reduce_flashing():
			row.scale = Vector2(0.6, 0.6)
			create_tween().tween_property(row, "scale", Vector2.ONE, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	else:
		(row.find_child("Text", true, false) as Label).text = text


func _on_toast(text: String, kind: StringName, color: Color) -> void:
	if kind == &"big":
		_banner.text = text
		_banner.add_theme_color_override("font_color", color if color.a > 0 else Pal.UI_PAPER)
		_banner.pivot_offset = _banner.size * 0.5
		_banner.scale = Vector2(0.5, 0.5) if not Settings.reduce_flashing() else Vector2.ONE
		_banner.modulate.a = 1.0
		var tw := create_tween()
		tw.tween_property(_banner, "scale", Vector2.ONE, 0.35).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tw.tween_interval(1.6)
		tw.tween_property(_banner, "modulate:a", 0.0, 0.5)
		return
	var bg := UITheme.CARD
	var border := Pal.UI_INK
	var icon := "info"
	match kind:
		&"warning":
			bg = UITheme.WARN_TINT
			border = Pal.UI_WARN
			icon = "warn"
		&"error":
			bg = UITheme.BAD_TINT
			border = Pal.UI_BAD
			icon = "bad"
		&"tip":
			bg = UITheme.ACCENT_TINT
			border = Pal.UI_ACCENT
			icon = "tip"
	var p := PanelContainer.new()
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_theme_stylebox_override("panel", UITheme.card(bg, border, 10, 3))
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", UITheme.GAP_S)
	p.add_child(h)
	var g := UIArt.Glyph.make(icon, 20)
	g.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	h.add_child(g)
	var l := UITheme.label(text, UITheme.SMALL, "bold")
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.custom_minimum_size = Vector2(RIGHT_W - 60.0, 0)
	h.add_child(l)
	_toasts.add_child(p)
	while _toasts.get_child_count() > MAX_TOASTS:
		var old := _toasts.get_child(0)
		_toasts.remove_child(old)
		old.queue_free()
	p.modulate.a = 0.0
	var tw2 := p.create_tween()
	tw2.tween_property(p, "modulate:a", 1.0, 0.2)
	tw2.tween_interval(9.0 if kind == &"tip" else 4.5)
	tw2.tween_property(p, "modulate:a", 0.0, 0.5)
	tw2.tween_callback(p.queue_free)


func _update_chips() -> void:
	var live := {}
	var locals := []
	for p in world.players():
		if p.is_local():
			locals.push_back(p)
	# Cards share the bottom edge: narrower when there are many players.
	var room := get_viewport_rect().size.x - SIDE * 2.0
	var per := clampf((room - 10.0 * maxf(locals.size() - 1, 0)) / maxf(locals.size(), 1), 200.0, 290.0)
	for p in locals:
		live[p] = true
		var chip: PlayerChip = _chip_rows.get(p)
		if chip == null:
			chip = PlayerChip.new()
			chip.player = p
			_chips.add_child(chip)
			_chip_rows[p] = chip
		chip.set_width(per)
		chip.update_hint(world.interaction.hint_for(p))
	for p in _chip_rows.keys():
		if not live.has(p):
			if is_instance_valid(_chip_rows[p]):
				_chip_rows[p].queue_free()
			_chip_rows.erase(p)
	_join_hint.text = Inputs.hud_hint_line(world.players().size(), Net.is_authority())   # hook: F3 (real bindings)


func is_modal_open() -> bool:
	return results.visible or catalog.visible or pause_menu.visible or paper.visible




## Inner class: the day's progress bar. Rush hours are hatched (a pattern as
## well as a colour), the time so far is filled teal, and a notch marks now.
class DayBar extends Control:
	var hud: HUD

	func _draw() -> void:
		if hud == null or hud.world == null:
			return
		var d := hud.world.day
		var fmt := hud.world.format
		var r := Rect2(Vector2(0, 4), Vector2(size.x, size.y - 6))
		var bg := StyleBoxFlat.new()
		bg.bg_color = Color(0, 0, 0, 0.1)
		bg.set_corner_radius_all(5)
		draw_style_box(bg, r)
		if fmt == null:
			return
		var span := float(fmt.close_hour - fmt.open_hour)
		var t := 0.0
		if d.phase == GameConst.Phase.SERVICE:
			t = clampf((d.hour - fmt.open_hour) / span, 0.0, 1.0)
		elif d.phase >= GameConst.Phase.CLOSING:
			t = 1.0
		if t > 0.0:
			var fill := StyleBoxFlat.new()
			fill.bg_color = Color(Pal.UI_ACCENT, 0.85)
			fill.set_corner_radius_all(5)
			draw_style_box(fill, Rect2(r.position, Vector2(maxf(r.size.x * t, 10.0), r.size.y)))
		var fc: Dictionary = hud.world.replicator.shared.get(&"forecast", {})
		for h in fc.get("rh", []):
			var x0 := (float(h) - fmt.open_hour) / span * size.x
			var zone := Rect2(Vector2(x0, r.position.y), Vector2(size.x / span, r.size.y))
			draw_rect(zone, Color(Pal.UI_BAD, 0.28), true)
			var x := zone.position.x - zone.size.y
			while x < zone.end.x:
				var a := Vector2(maxf(x, zone.position.x), zone.end.y - (maxf(x, zone.position.x) - x))
				var b := Vector2(minf(x + zone.size.y, zone.end.x), zone.end.y - (minf(x + zone.size.y, zone.end.x) - x))
				draw_line(a, b, Color(Pal.UI_BAD, 0.9), 1.5, true)
				x += 5.0
		var edge := StyleBoxFlat.new()
		edge.draw_center = false
		edge.border_color = Pal.UI_INK
		edge.set_border_width_all(2)
		edge.set_corner_radius_all(5)
		draw_style_box(edge, r)
		if t > 0.0 and t < 1.0:
			var nx := r.position.x + r.size.x * t
			draw_colored_polygon(PackedVector2Array([Vector2(nx - 5, 0), Vector2(nx + 5, 0), Vector2(nx, 6)]), Pal.UI_INK)
