extends Node
## Headless test of the interface (package V3, docs/dev/INTERFACE.md):
##   - every screen opens and closes without errors, in each phase of the day;
##   - nothing on a screen is cut off or pokes out of the window at 1280×720,
##     1280×800 and 1920×1080 (the tree is walked and each control's rect is
##     compared with the window, its container and its text);
##   - the HUD's panels never overlap, with 4 local players at 1280×720 and 6
##     at 1920×1080;
##   - focus is never empty while a panel is open, survives opening and
##     closing, and can be driven with keyboard or gamepad presses; Back
##     closes the top panel;
##   - the Today panel folds to its strip; the results screen tells the day
##     and skips with one press;
##   - client-only states: no Save button, "Waiting for the host…";
##   - a Test Kitchen's prices read Free; equipment is gated on the best
##     rating; the equipment filter keeps every appliance a dish needs;
##   - the neutral names (Slicing Stand, Deck Oven) and the smallest text.
## Waits are on conditions in game time, never on the wall clock.
## Run: tools/dev/gd.sh test interface_test

const SIZES := [Vector2i(1280, 720), Vector2i(1280, 800), Vector2i(1920, 1080)]

var failures := 0
var checks := 0
var main: Node
var w: GameWorld
var _log: Array[String] = []


func _ready() -> void:
	Saves.active_slot = "interface_test"
	Saves.delete()
	Settings.autosave = false
	main = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await frames(2)
	await t_title()
	await t_names_and_rules()
	await t_hud()
	await t_today_strip()
	await t_modals()
	await t_results()
	await t_catalog()
	await t_client_states()
	await t_test_kitchen()
	print("")
	print("==== %d checks, %d failures ====" % [checks, failures])
	for l in _log:
		print(l)
	get_tree().root.size = Vector2i(1600, 900)
	Engine.time_scale = 1.0
	Saves.delete()
	get_tree().quit(1 if failures > 0 else 0)


func check(cond: bool, msg: String) -> void:
	checks += 1
	if cond:
		print("  ok   ", msg)
	else:
		failures += 1
		print("  FAIL ", msg)
		_log.push_back("FAIL: " + msg)


func frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


## Waits until `cond` holds, for at most `limit` seconds of game time.
func until(cond: Callable, limit := 10.0) -> bool:
	var t := 0.0
	while t < limit:
		if cond.call():
			return true
		await get_tree().process_frame
		t += get_process_delta_time()
	return bool(cond.call())


## Lets `sec` seconds of game time pass.
func pass_time(sec: float) -> void:
	var t := 0.0
	while t < sec:
		await get_tree().process_frame
		t += get_process_delta_time()


func set_window(s: Vector2i) -> void:
	get_tree().root.size = s
	await frames(3)


func focus() -> Control:
	return get_viewport().gui_get_focus_owner()


func press(action: String) -> void:
	var e := InputEventAction.new()
	e.action = action
	e.pressed = true
	Input.parse_input_event(e)
	await frames(2)
	var r := InputEventAction.new()
	r.action = action
	r.pressed = false
	Input.parse_input_event(r)
	await frames(1)


func press_pad(button: JoyButton) -> void:
	var e := InputEventJoypadButton.new()
	e.device = 0
	e.button_index = button
	e.pressed = true
	Input.parse_input_event(e)
	await frames(2)
	var r := InputEventJoypadButton.new()
	r.device = 0
	r.button_index = button
	r.pressed = false
	Input.parse_input_event(r)
	await frames(1)


# -----------------------------------------------------------------------------
# Layout: nothing cut off, nothing outside the window
# -----------------------------------------------------------------------------

## What is wrong with the layout under `root`: controls outside the window
## (or outside their scroll area sideways), and text wider than its label or
## button.
func problems(root: Control) -> Array:
	var out := []
	var vp := root.get_viewport().get_visible_rect().grow(1.0)
	_walk(root, vp, false, out)
	return out


func _walk(c: Control, vp: Rect2, in_scroll: bool, out: Array) -> void:
	if not c.is_visible_in_tree() or out.size() > 6:
		return
	if c.scale != Vector2.ONE or c.rotation != 0.0 or c.modulate.a < 0.05:
		return   # mid-animation, or faded out
	var r := c.get_global_rect()
	if r.size.x > 0.5 and r.size.y > 0.5:
		var inside := r.position.x >= vp.position.x and r.end.x <= vp.end.x
		if not in_scroll:
			inside = inside and r.position.y >= vp.position.y and r.end.y <= vp.end.y
		if not inside:
			out.push_back("%s \"%s\" sticks out: %s (window %s)" % [c.get_class(), _text_of(c).left(30), r, vp])
	if c is Label:
		var l := c as Label
		if l.text != "" and l.autowrap_mode == TextServer.AUTOWRAP_OFF and l.text_overrun_behavior == TextServer.OVERRUN_NO_TRIMMING:
			var need := _text_w(l.get_theme_font("font"), l.text, l.get_theme_font_size("font_size"))
			if need > l.size.x + 2.0:
				out.push_back("Label \"%s\" is cut: needs %d px, has %d" % [l.text.left(30), need, l.size.x])
	elif c is Button and not (c is OptionButton):
		var b := c as Button
		if b.text != "" and b.text_overrun_behavior == TextServer.OVERRUN_NO_TRIMMING and b.get_child_count() == 0:
			var sb := b.get_theme_stylebox("normal")
			var need2 := _text_w(b.get_theme_font("font"), b.text, b.get_theme_font_size("font_size")) + (sb.content_margin_left + sb.content_margin_right if sb else 0.0)
			if b.icon:
				need2 += b.icon.get_width()
			if need2 > b.size.x + 2.0:
				out.push_back("Button \"%s\" is cut: needs %d px, has %d" % [b.text.left(30), need2, b.size.x])
	var scroll := in_scroll or c is ScrollContainer
	if c is ScrollContainer:
		# Its content may be taller (it scrolls), never wider than the box.
		var box := r.grow(1.0)
		for ch in c.get_children():
			if ch is Control and (ch as Control).is_visible_in_tree():
				var cr := (ch as Control).get_global_rect()
				if cr.size.x > box.size.x + 12.0:   # (a scroll bar's width of slack)
					out.push_back("%s is wider than its scroll box (%d > %d)" % [ch.get_class(), cr.size.x, box.size.x])
	for ch in c.get_children():
		if ch is Control:
			_walk(ch, vp, scroll, out)


func _text_w(f: Font, text: String, size: int) -> float:
	var m := 0.0
	for line in text.split("\n"):
		m = maxf(m, f.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x)
	return m


func _text_of(c: Control) -> String:
	if c is Label:
		return (c as Label).text
	if c is Button:
		return (c as Button).text
	return c.name


## Labels under `root` with text smaller than the smallest size allowed.
func tiny_text(root: Node) -> Array:
	var out := []
	for l in _labels(root):
		if l.is_visible_in_tree() and l.text != "" and l.get_theme_font_size("font_size") < UITheme.CAPTION:
			out.push_back("\"%s\" at %d px" % [l.text.left(24), l.get_theme_font_size("font_size")])
	return out


func _labels(n: Node) -> Array:
	var out := []
	for c in n.get_children():
		if c is Label:
			out.push_back(c)
		out.append_array(_labels(c))
	return out


## Checks `root` at every window size.
func layout_ok(root: Control, what: String) -> void:
	for s in SIZES:
		await set_window(s)
		await frames(2)
		var p := problems(root)
		check(p.is_empty(), "%s fits at %dx%d %s" % [what, s.x, s.y, "" if p.is_empty() else str(p)])
	await set_window(Vector2i(1600, 900))


## Focus is on something visible inside `panel`.
func focus_in(panel: Control, what: String) -> void:
	await frames(2)
	var f := focus()
	check(f != null and panel.is_ancestor_of(f) and f.is_visible_in_tree(), "%s has focus (%s)" % [what, f.get_class() + " \"" + _text_of(f).left(24) + "\"" if f else "nothing"])


# -----------------------------------------------------------------------------
# The title screen
# -----------------------------------------------------------------------------

func t_title() -> void:
	print("[title screen]")
	main.show_menu()
	await frames(3)
	var menu: MainMenu = main.menu
	check(menu != null and menu._logo is GameLogo and menu._logo.is_visible_in_tree(), "the title screen shows the logo")
	check(ProjectSettings.get_setting("application/config/icon") == "res://icon.svg" and load("res://icon.svg") != null, "the app icon is set and loads")
	var foot_ok := false
	for l in _labels(menu):
		if (l as Label).text.begins_with("v%s" % ProjectSettings.get_setting("application/config/version")):
			foot_ok = (l as Label).is_visible_in_tree()
	check(foot_ok, "the version is in a corner")
	# The backdrop's blur follows the tilt-shift setting.
	Settings.set_value("tilt_shift", false)
	await frames(1)
	check(menu._cam.attributes == null, "no backdrop blur with tilt-shift off")
	Settings.set_value("tilt_shift", true)
	await frames(1)
	check(menu._cam.attributes is CameraAttributesPractical and (menu._cam.attributes as CameraAttributesPractical).dof_blur_far_enabled, "the miniature blur with tilt-shift on")
	await focus_in(menu._left, "the title menu")
	await layout_ok(menu._left, "the title menu")
	check(tiny_text(menu._left).is_empty(), "no text on the title menu is below %d px %s" % [UITheme.CAPTION, tiny_text(menu._left)])
	# Keyboard alone: down moves along the menu and never loses focus.
	var before := focus()
	await press("ui_down")
	check(focus() != null and focus() != before and menu._left.is_ancestor_of(focus()), "down moves the selection")
	await press("ui_up")
	check(focus() == before, "and up comes back")
	# An endless tour's slot never reads "leg 4 of 3".
	var info := {"status": Saves.ST_OK, "tour": {"leg": 3}, "place": "Main Street", "type": "Diner", "stars": 3.1, "saved_at": "", "message": ""}
	var txt := menu._slot_detail_text(info)
	check(not "of 3" in txt and "Endless tour" in txt, "an endless tour's slot reads \"%s\"" % txt)
	info["tour"] = {"leg": 1}
	check("leg 2 of 3" in menu._slot_detail_text(info), "a tour slot reads its leg")
	# Settings: every tab fits; Back closes it and focus comes home.
	menu._show_settings(true)
	var card: Control = menu._settings.get_meta(&"card")
	await focus_in(card, "the settings")
	for i in SettingsPanel.BUILTIN_TABS.size():
		menu._settings._show_tab(i)
		await frames(2)
		var p := problems(card)
		check(p.is_empty(), "settings tab %s fits %s" % [SettingsPanel.BUILTIN_TABS[i], "" if p.is_empty() else str(p)])
	menu._settings._show_tab(1)
	await frames(2)
	var aa := false
	for l in _labels(card):
		if "2x is drawn as 4x" in (l as Label).text and (l as Label).is_visible_in_tree():
			aa = true
	check(aa, "the graphics tab says 2x is drawn as 4x with tilt-shift")
	menu._settings._show_tab(3)
	await frames(2)
	var diff := false
	for l in _labels(card):
		if (l as Label).text == "Difficulty for new restaurants":
			diff = true
	check(diff, "the difficulty says it is for new restaurants")
	menu._settings.focus_first()
	await press("ui_cancel")
	check(not card.visible and menu._left.visible, "Back closes the settings")
	await frames(2)
	check(focus() != null and menu._left.is_ancestor_of(focus()), "and focus returns to the menu")
	# The new-game screen.
	menu._new_game()
	await focus_in(menu._new_panel, "the new-game screen")
	await layout_ok(menu._new_panel, "the new-game screen")
	await press("ui_cancel")
	check(not menu._new_panel.visible and menu._left.visible, "Back closes the new-game screen")
	await frames(2)
	check(focus() != null and focus().is_visible_in_tree(), "and focus is back on the menu")
	# The profile.
	menu.show_profile(true)
	await frames(3)
	await focus_in(menu._profile, "the profile")
	await layout_ok(menu._profile, "the profile")
	await press("ui_cancel")
	check(not menu._profile.visible, "Back closes the profile")
	# Playing together.
	for m in ["host", "join"]:
		menu._open_lobby(m)
		await frames(3)
		await focus_in(menu._lobby, "the %s screen" % m)
		await layout_ok(menu._lobby, "the %s screen" % m)
		await press("ui_cancel")
		await frames(2)
		check(not is_instance_valid(menu._lobby) or not menu._lobby.visible, "Back closes the %s screen" % m)
	await frames(2)
	check(focus() != null and focus().is_visible_in_tree(), "focus is never lost on the title screen")


# -----------------------------------------------------------------------------
# Names, the equipment rule
# -----------------------------------------------------------------------------

func t_names_and_rules() -> void:
	print("[names and rules]")
	check(Content.fixture(&"dessert_stand").display_name == "Slicing Stand", "the stand that cuts pies and pizzas is the Slicing Stand")
	check(Content.fixture(&"oven").display_name == "Deck Oven", "the oven is the Deck Oven")
	var bad := []
	for f in Content.fixtures.values():
		if (f as FixtureDef).display_name in ["Dessert Stand", "Pizza Oven"]:
			bad.push_back(f.id)
	check(bad.is_empty(), "no fixture keeps an old name %s" % [bad])
	# The equipment filter keeps every appliance any of the type's dishes
	# needs, named or through an ingredient.
	var bowl := Content.fixture(&"mixing_bowl")
	check(CatalogUI.dish_needs(Content.recipe(&"brownie"), &"mixing_bowl"), "the brownie needs the mixing bowl")
	check(CatalogUI.dish_needs(Content.recipe(&"muffin"), &"mixing_bowl"), "a muffin needs the mixing bowl (its tray is whisked)")
	check(CatalogUI.dish_needs(Content.recipe(&"tomato_soup"), &"soup_pot"), "soup needs the soup pot")
	check(CatalogUI.appliance_offered(bowl, Content.formats[&"bar"]), "the bar (brownies) sells the mixing bowl")
	var diner: RestaurantFormatDef = Content.formats[&"diner"]
	check(CatalogUI.appliance_offered(bowl, diner, [&"brownie"]), "a diner that learned the brownie sells the mixing bowl")
	var missing := []
	for fmt in Content.formats.values():
		var f := fmt as RestaurantFormatDef
		for id in f.menu + f.cookbook:
			var r := Content.recipe(id)
			if r == null:
				continue
			for fd in Content.fixtures.values():
				if (fd as FixtureDef).purchasable and CatalogUI.dish_needs(r, fd.id) and not CatalogUI.appliance_offered(fd, f):
					missing.push_back("%s/%s/%s" % [f.id, id, fd.id])
	check(missing.is_empty(), "every appliance a dish needs is offered to its restaurant type %s" % [missing])


# -----------------------------------------------------------------------------
# The HUD
# -----------------------------------------------------------------------------

func start(setup := {}) -> void:
	main.start_offline(false, setup if not setup.is_empty() else {"location": "main_street", "format": "diner"})
	await until(func(): return GameWorld.current != null and GameWorld.current.hud != null, 5.0)
	w = GameWorld.current
	w.day.auto_open = false
	await frames(5)


func hud_panels() -> Array:
	var h := w.hud
	var out := [h._top_left, h._top_right, h._forecast, h._hazard, h._alerts, h._join_hint]
	for c in h._toasts.get_children():
		out.push_back(c)
	for c in h._chips.get_children():
		out.push_back(c)
	if h._tickets.get_child_count() > 0:
		out.push_back(h._tickets)
	var gc := h.get_node_or_null("GuideChecklist")
	if gc:
		out.push_back(gc)
	return out.filter(func(c): return c is Control and (c as Control).is_visible_in_tree() and (c as Control).get_global_rect().size.x > 1.0)


func overlaps() -> Array:
	var ps := hud_panels()
	var out := []
	for i in ps.size():
		for j in range(i + 1, ps.size()):
			var a := (ps[i] as Control).get_global_rect().grow(-2.0)
			var b := (ps[j] as Control).get_global_rect().grow(-2.0)
			if a.intersects(b):
				out.push_back("%s × %s" % [_text_of(ps[i]).left(18), _text_of(ps[j]).left(18)])
	return out


func t_hud() -> void:
	print("[HUD]")
	await start()
	await until(func(): return w.day.phase == GameConst.Phase.MORNING, 5.0)
	for i in 3:
		w.add_local_player(Inputs.PAD_BASE + 1 + i)
	Events.notify("A tip for the morning.", &"tip")
	Events.notify("Something to watch.", &"warning")
	w.hud.open_today(true)
	await frames(6)
	await set_window(Vector2i(1280, 720))
	await frames(4)
	var o := overlaps()
	check(o.is_empty(), "nothing overlaps at 1280x720 with 4 players, Today open %s" % [o])
	var p := problems(w.hud)
	check(p.is_empty(), "the HUD fits 1280x720 %s" % [p])
	var col_r: float = w.hud._top_right.get_global_rect().end.x
	check(absf(w.hud._forecast.get_global_rect().end.x - col_r) < 2.0 and absf(w.hud._toasts.get_global_rect().end.x - col_r) < 2.0, "the Today panel and the toasts line up under the money card, at the right edge")
	check(w.hud._forecast.get_global_rect().position.x > get_viewport().get_visible_rect().size.x * 0.7, "and stay out of the middle of the screen")
	check(w.hud._chips.get_child_count() == 4, "four player cards")
	for i in 2:
		w.add_local_player(Inputs.PAD_BASE + 4 + i)
	await set_window(Vector2i(1920, 1080))
	await frames(6)
	o = overlaps()
	check(o.is_empty(), "nothing overlaps at 1920x1080 with 6 players %s" % [o])
	p = problems(w.hud)
	check(p.is_empty(), "the HUD fits 1920x1080 with 6 players %s" % [p])
	await set_window(Vector2i(1280, 800))
	await frames(4)
	p = problems(w.hud)
	check(p.is_empty(), "the HUD fits 1280x800 %s" % [p])
	check(tiny_text(w.hud).is_empty(), "no HUD text below %d px %s" % [UITheme.CAPTION, tiny_text(w.hud)])
	await set_window(Vector2i(1600, 900))
	# Service with order tickets: the slips fit the rail, a face and a bar each.
	w.debug_command("start_service", [])
	await until(func(): return w.day.phase == GameConst.Phase.SERVICE, 5.0)
	w.orders.tickets.clear()
	for t in 3:
		w.orders.tickets.push_back({"table": t + 1, "recipe": w.format.menu[t % w.format.menu.size()], "patience": 0.2 + 0.3 * t, "extras": []})
	w.hud._refresh_tickets()
	await frames(4)
	# (Real guests may order meanwhile: count what the orders say.)
	var tables := {}
	for t in w.orders.tickets:
		tables[int(t["table"])] = true
	var slips := w.hud._tickets.get_children().filter(func(c): return c is PaperTicket and not c.is_queued_for_deletion())
	check(slips.size() == tables.size() or (slips.size() >= 3 and slips.size() < tables.size()), "a slip per table (%d slips, %d tables)" % [slips.size(), tables.size()])
	var low: PaperTicket = w.hud._ticket_bars.get(1)
	check(low != null and low._bar is PaperTicket.PatienceBar and low._bar.value < 0.25 and low._bar._state() == 2, "the impatient table's bar is in the low state (face and hatch)")
	check(not slips.is_empty() and (slips[0] as PaperTicket)._bar.value <= 0.2 + 0.001, "the most impatient table comes first")
	for s in SIZES:
		await set_window(s)
		await frames(3)
		o = overlaps()
		check(o.is_empty(), "service HUD with tickets: no overlaps at %dx%d %s" % [s.x, s.y, o])
	await set_window(Vector2i(1600, 900))
	# Money changes still move the number with reduced flashing, without the pulse.
	Settings.set_value("reduce_flashing", true)
	w.economy.earn(25.0, "test")
	await frames(2)
	check(w.hud._money_label.scale == Vector2.ONE and w.hud._money_delta.text.contains("25"), "with reduced flashing the money says +$25 without the pulse")
	Settings.set_value("reduce_flashing", false)
	w.orders.tickets.clear()
	w.hud._refresh_tickets()


# -----------------------------------------------------------------------------
# The Today panel folds
# -----------------------------------------------------------------------------

func t_today_strip() -> void:
	print("[Today strip]")
	main.return_to_menu()
	await frames(4)
	await start()
	await until(func(): return w.day.phase == GameConst.Phase.MORNING and w.hud._forecast.visible, 5.0)
	w.hud._on_phase(GameConst.Phase.MORNING)
	await frames(3)
	check(not w.hud.today_folded(), "the Today panel opens with the morning")
	var full_h := w.hud._forecast.size.y
	check(await until(func(): return w.hud.today_folded(), HUD.TODAY_FOLD + 2.0), "it folds to a strip after a few seconds")
	await frames(3)
	check(w.hud._forecast.size.y < full_h * 0.7, "the strip is much smaller (%d px vs %d)" % [w.hud._forecast.size.y, full_h])
	check(w.hud._today_strip.get_child_count() >= 2, "the strip has the day in brief")
	w.hud.open_today(true)
	await frames(2)
	check(not w.hud.today_folded(), "it can be opened again")
	w.hud._on_phase(GameConst.Phase.MORNING)
	await frames(2)
	w.players()[0].global_position += Vector3(1.5, 0, 0)
	check(await until(func(): return w.hud.today_folded(), 1.0), "moving folds it at once")
	w.camera.overview = true
	await frames(2)
	check(not w.hud.today_folded(), "the overview shows it whole")
	w.camera.overview = false
	await frames(2)
	check(w.hud.today_folded(), "and it folds back after")


# -----------------------------------------------------------------------------
# Modal screens in each phase
# -----------------------------------------------------------------------------

func t_modals() -> void:
	print("[pause, recipe book, catalog in each phase]")
	for phase in ["morning", "service", "evening"]:
		match phase:
			"service":
				w.debug_command("start_service", [])
				await until(func(): return w.day.phase == GameConst.Phase.SERVICE, 5.0)
			"evening":
				w.debug_command("end_service", [])
				await until(func(): return w.day.phase == GameConst.Phase.RESULTS, 5.0)
				w.hud.results._finish_anim()
				Net.request("continue_results")
				await until(func(): return w.day.phase == GameConst.Phase.EVENING, 5.0)
		await frames(2)
		var pm := w.hud.pause_menu
		pm.open()
		await focus_in(pm, "pause (%s)" % phase)
		check(pm._save_btn.visible, "the host sees Save (%s)" % phase)
		await layout_ok(pm, "the pause menu (%s)" % phase)
		await press("ui_down")
		check(focus() != null and pm.is_ancestor_of(focus()), "down stays in the pause menu")
		if phase == "service":
			pm._save()
			check(pm._save_note.visible and not pm._save_note.text.begins_with("Saved"), "mid-day Save says why it can't, never \"saved\" (%s)" % pm._save_note.text)
		pm._toggle_settings()
		await focus_in(pm._settings, "the pause menu's settings")
		await press("ui_cancel")
		check(pm.visible and not pm._settings.visible, "Back closes the settings first")
		await frames(2)
		check(focus() == pm._settings_btn, "and focus is back on the Settings button")
		await press("ui_cancel")
		check(not pm.visible, "then Back resumes")
		w.hud.recipe_book.open()
		await frames(2)
		await layout_ok(w.hud.recipe_book, "the recipe book (%s)" % phase)
		var hint_ok := w.hud.recipe_book._glyph_box.get_child_count() == 1 and w.hud.recipe_book._glyph_box.get_child(0) is InputGlyph
		check(hint_ok, "the recipe book shows the page button")
		await press("ui_cancel")
		check(not w.hud.recipe_book.visible, "Back closes the recipe book")
	check(w.day.phase == GameConst.Phase.EVENING, "it is evening")
	# A long menu: every page of the book fits the screen (drawn smaller if
	# it must be).
	w.format.menu_cap = 16
	for id in w.format.cookbook:
		if not w.orders.learned.has(id):
			w.orders.learned.push_back(id)
		if not w.orders.active.has(id):
			w.orders.active.push_back(id)
	w.orders._menu_updated()
	var rb := w.hud.recipe_book
	rb.open()
	check(rb.pages() > 1, "a long menu has several pages (%d)" % rb.pages())
	for pg in rb.pages():
		rb.page = pg
		rb._rebuild()
		for sz in SIZES:
			await set_window(sz)
			await frames(3)
			var box: Rect2 = rb._card.get_global_transform() * Rect2(Vector2.ZERO, rb._card.size)
			check(get_viewport().get_visible_rect().grow(1.0).encloses(box), "recipe book page %d fits at %dx%d (drawn at %d%%) %s" % [pg + 1, sz.x, sz.y, roundi(rb.fit_scale() * 100.0), str(box)])
	await set_window(Vector2i(1600, 900))
	rb.close()


# -----------------------------------------------------------------------------
# The results screen
# -----------------------------------------------------------------------------

func t_results() -> void:
	print("[results]")
	w.day.start_next_day()
	await until(func(): return w.day.phase == GameConst.Phase.MORNING, 5.0)
	w.debug_command("start_service", [])
	await until(func(): return w.day.phase == GameConst.Phase.SERVICE, 5.0)
	w.day.stats["desserts"] = 3
	w.day.stats["desserts_missed"] = 1
	w.day.stats["people_served"] = 6
	w.debug_command("end_service", [])
	var rs := w.hud.results
	check(await until(func(): return rs.visible, 5.0), "the results screen opens")
	check(rs.is_animating() and not rs._buttons_row.visible, "the day is told before the buttons appear")
	await focus_in(rs, "the results (while it plays)")
	check(focus() == rs._skip, "Skip has the focus meanwhile")
	var r: Dictionary = w.day.last_results
	check(int(r.get("desserts", -1)) == 3 and int(r.get("desserts_missed", -1)) == 1, "the day's desserts are in the results")
	var found := false
	for l in _labels(rs):
		if "Desserts served" in (l as Label).text:
			found = true
	check(found, "desserts served and missed are shown")
	check(ResultsScreen.best_moment(r) != "", "the best moment has a line (%s)" % ResultsScreen.best_moment(r))
	# One press skips.
	var k := InputEventKey.new()
	k.keycode = KEY_SPACE
	k.physical_keycode = KEY_SPACE
	k.pressed = true
	Input.parse_input_event(k)
	await frames(3)
	check(not rs.is_animating() and rs._buttons_row.visible, "one press skips to the end")
	await frames(2)
	check(focus() == rs._continue, "and the main button has focus")
	await layout_ok(rs._card, "the results")
	# Left alone, it plays out by itself.
	rs.show_results(r)
	check(await until(func(): return not rs.is_animating(), 12.0), "the story ends by itself")
	await frames(2)
	check(focus() == rs._continue, "then the main button has focus")


# -----------------------------------------------------------------------------
# The catalog
# -----------------------------------------------------------------------------

func t_catalog() -> void:
	print("[catalog]")
	var rs := w.hud.results
	rs._finish_anim()
	Net.request("continue_results")
	await until(func(): return w.day.phase == GameConst.Phase.EVENING, 5.0)
	var cat := w.hud.catalog
	var p: PlayerCharacter = w.players()[0]
	for t in CatalogUI.TABS:
		cat.open_for(p, t[0])
		await frames(3)
		await focus_in(cat, "the %s tab" % t[1])
		await layout_ok(cat._card, "the %s tab" % t[1])
	# Shoulder buttons switch tabs; focus stays inside.
	cat.open_for(p, "equipment")
	await frames(2)
	await press_pad(JOY_BUTTON_RIGHT_SHOULDER)
	check(cat._tab == "supplies", "the right shoulder button goes to the next tab (%s)" % cat._tab)
	await frames(2)
	check(focus() != null and cat.is_ancestor_of(focus()), "focus stays in the catalog")
	check(UINav.device >= Inputs.PAD_BASE, "the hints follow the gamepad once it is used")
	await press("ui_page_up")
	check(cat._tab == "equipment", "Page Up goes back")
	# Can't afford: said in words.
	w.economy.money = 5.0
	cat._update_affordability()
	await frames(2)
	var short := false
	for l in _labels(cat._content):
		if (l as Label).is_visible_in_tree() and (l as Label).text.ends_with(" short"):
			short = true
	check(short, "a price you can't afford says how much you're short")
	w.economy.money = 5000.0
	# Equipment is gated on the best rating, not today's.
	var fd := FixtureDef.new()
	fd.unlock_reputation = 2.0
	w.economy.reputation = 1.0
	w.career.best_stars = 2.5
	check(cat.fixture_lock_reason(fd) == "", "the best rating so far opens equipment (today's is lower)")
	w.career.best_stars = 1.2
	check(cat.fixture_lock_reason(fd).contains("best"), "locked equipment says why (%s)" % cat.fixture_lock_reason(fd))
	# Things that opened today get a NEW tag.
	var fresh := FixtureDef.new()
	fresh.unlock_day = w.day.day
	check(w.day.day > 1 and cat.is_new_fixture(fresh), "equipment that opened today is marked NEW")
	fresh.unlock_day = 1
	check(not cat.is_new_fixture(fresh), "and older equipment is not")
	await press("ui_cancel")
	check(not cat.visible, "Back closes the catalog")


# -----------------------------------------------------------------------------
# Client-only states
# -----------------------------------------------------------------------------

## A peer that says it is a connected client (and sends nothing), so the
## screens behave as on a joining player's machine.
class FakeClient extends MultiplayerPeerExtension:
	func _get_unique_id() -> int: return 7
	func _is_server() -> bool: return false
	func _get_connection_status() -> MultiplayerPeer.ConnectionStatus: return MultiplayerPeer.CONNECTION_CONNECTED
	func _poll() -> void: pass
	func _get_available_packet_count() -> int: return 0
	func _get_packet_script() -> PackedByteArray: return PackedByteArray()
	func _put_packet_script(_p: PackedByteArray) -> Error: return OK
	func _get_max_packet_size() -> int: return 1 << 20
	func _get_packet_peer() -> int: return 1
	func _get_packet_mode() -> MultiplayerPeer.TransferMode: return MultiplayerPeer.TRANSFER_MODE_RELIABLE
	func _get_packet_channel() -> int: return 0
	func _get_transfer_channel() -> int: return 0
	func _set_transfer_channel(_c: int) -> void: pass
	func _get_transfer_mode() -> MultiplayerPeer.TransferMode: return MultiplayerPeer.TRANSFER_MODE_RELIABLE
	func _set_transfer_mode(_m: MultiplayerPeer.TransferMode) -> void: pass
	func _set_target_peer(_p: int) -> void: pass
	func _is_server_relay_supported() -> bool: return false
	func _close() -> void: pass
	func _disconnect_peer(_p: int, _f: bool) -> void: pass
	func _set_refuse_new_connections(_e: bool) -> void: pass
	func _is_refusing_new_connections() -> bool: return true


func t_client_states() -> void:
	print("[as a joining player]")
	var mp := get_tree().get_multiplayer()
	var keep := mp.multiplayer_peer
	mp.multiplayer_peer = FakeClient.new()
	check(not Net.is_authority(), "this machine acts as a client")
	var pm := w.hud.pause_menu
	pm.open()
	await frames(2)
	check(not pm._save_btn.visible, "no Save button for a joining player")
	await focus_in(pm, "the client's pause menu")
	pm.close()
	var r: Dictionary = w.day.last_results.duplicate(true)
	r["tour"] = {"verdict": "franchised", "next": "the Dining Car", "place": "Main Street", "rep": 2.0, "target": 1.5}
	var phase := w.day.phase
	w.day.phase = GameConst.Phase.RESULTS   # (the screen shows only at the results)
	w.hud.results.show_results(r)
	check(w.hud.results._continue.text == "Waiting for the host…" and w.hud.results._continue.disabled, "the client waits for the host to choose")
	w.hud.results._finish_anim()
	await frames(2)
	check(focus() != null and w.hud.results.is_ancestor_of(focus()), "focus stays on the results card")
	w.hud.results.visible = false
	w.day.phase = phase
	mp.multiplayer_peer = keep
	check(Net.is_authority(), "back to the host's own game")


# -----------------------------------------------------------------------------
# The test kitchen
# -----------------------------------------------------------------------------

func t_test_kitchen() -> void:
	print("[test kitchen]")
	main.return_to_menu()
	await frames(4)
	main.start_offline(false, {"location": "main_street", "format": "diner", "mode": "kitchen"})
	await until(func(): return GameWorld.current != null and GameWorld.current.sandbox != null and GameWorld.current.sandbox.active, 5.0)
	w = GameWorld.current
	await frames(5)
	var cat := w.hud.catalog
	for tab in ["equipment", "staff", "upgrades", "expansions"]:
		cat.open_for(w.players()[0], tab)
		await frames(3)
		var priced := []
		for b in cat._all_buttons(cat._content):
			var t := (b as Button).text
			if t.contains("$"):
				priced.push_back(t)
		check(priced.is_empty(), "test kitchen %s: prices read Free %s" % [tab, priced.slice(0, 3)])
	var free := false
	for b in cat._all_buttons(cat._content):
		free = free or (b as Button).text.contains("Free")
	check(free, "and say so")
	cat.close()
	main.return_to_menu()
	await frames(3)
	Sandbox.restore_slot()
