class_name CatalogUI
extends Control
## The manager's desk: buy equipment (delivered as boxes to the loading dock),
## order supplies for tomorrow (one-off or auto) or rush them, hire staff, buy
## upgrades and expansions. Fully navigable with keyboard or gamepad.

var hud: HUD
var player: PlayerCharacter
var _tabs: HBoxContainer
var _content: VBoxContainer
var _scroll: ScrollContainer
var _money: Label
var _tab := "equipment"
var _refresh_t := 0.0

const TABS := [["menu", "Menu"], ["equipment", "Equipment"], ["supplies", "Supplies"], ["staff", "Staff"], ["upgrades", "Upgrades"], ["workshop", "Workshop"], ["expansions", "Expansions"]]
## Upgrade families, in the order the Upgrades tab shows them.
const UPGRADE_FAMILIES := [
	["kitchen", "Kitchen", "Faster cooking, chopping and washing up."],
	["service", "Service", "Happier guests, bigger tips, more dishware."],
	["supply", "Supply", "Cheaper crates, quicker rush orders, fresher food."],
	["building", "Building", "Fires, repairs, trash and mess."],
	["staff", "Staff", "Quicker, cheaper hired help."],
	["machines", "Machines", "Faster belts, arms and choppers. Buy their plans in the Workshop first."],
]
var _hooked_world: GameWorld
var _rebuild_queued := false


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	visible = false
	var dim := ColorRect.new()
	dim.color = Color(0.08, 0.07, 0.1, 0.45)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var card := UITheme.panel()
	card.custom_minimum_size = Vector2(980, 640)
	center.add_child(card)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	card.add_child(v)
	var head := HBoxContainer.new()
	v.add_child(head)
	head.add_child(UITheme.heading("Supplier Catalog", 36))
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(sp)
	_money = UITheme.heading("$0", 30, Pal.UI_MONEY)
	head.add_child(_money)
	var close_btn := UITheme.button("Close ✕", close)
	head.add_child(close_btn)
	_tabs = HBoxContainer.new()
	_tabs.add_theme_constant_override("separation", 6)
	v.add_child(_tabs)
	for t in TABS:
		var id: String = t[0]
		var b := UITheme.button(t[1], func(): _select(id))
		b.toggle_mode = true
		b.name = id
		_tabs.add_child(b)
	_scroll = ScrollContainer.new()
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.follow_focus = true   # keyboard / gamepad selection scrolls the list
	v.add_child(_scroll)
	_content = VBoxContainer.new()
	_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_content.add_theme_constant_override("separation", 8)
	_scroll.add_child(_content)
	# Keep the whole row of the selected button in view, not just the button.
	get_viewport().gui_focus_changed.connect(_on_focus_changed)


func open_for(p: Node, tab := "") -> void:
	player = p as PlayerCharacter
	visible = true
	Audio.play_ui(&"ui_confirm")
	_select(tab if tab != "" else (_tab if _tab != "menu" else "equipment"))


func close() -> void:
	visible = false
	player = null
	Audio.play_ui(&"ui_back")


func blocks(p: PlayerCharacter) -> bool:
	return visible and p == player


func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed("ui_cancel") or event.is_action_pressed("pause"):
		close()
		get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	if not visible or hud == null:
		return
	_money.text = GameConst.money(hud.world.economy.money)
	_refresh_t -= delta
	if _refresh_t <= 0.0:
		_refresh_t = 0.5
		_update_affordability()


func _select(id: String) -> void:
	_tab = id
	_hook_world()
	for b in _tabs.get_children():
		(b as Button).button_pressed = b.name == id
	for c in _content.get_children():
		_content.remove_child(c)
		c.queue_free()
	match id:
		"menu": _build_menu()
		"equipment": _build_equipment()
		"supplies": _build_supplies()
		"staff": _build_staff()
		"upgrades": _build_upgrades()
		"workshop": _build_workshop()
		"expansions": _build_expansions()
	var first := _first_button(_content)
	if first:
		_focus_later(first)
	else:
		(_tabs.get_child(0) as Button).grab_focus.call_deferred()


func _on_focus_changed(c: Control) -> void:
	if not visible or c == null or not _content.is_ancestor_of(c):
		return
	var row: Control = c
	while row.get_parent() != _content and row.get_parent() != null:
		row = row.get_parent() as Control
	_scroll_to_row.call_deferred(row)


## Once the layout has settled: rows near the top keep the hints and
## headings above them in view; others scroll just enough to show the row.
func _scroll_to_row(row: Control) -> void:
	await get_tree().process_frame
	if not is_instance_valid(row) or not _content.is_ancestor_of(row):
		return
	if row.position.y + row.size.y <= _scroll.size.y:
		_scroll.scroll_vertical = 0
	else:
		_scroll.ensure_control_visible(row)


func _first_button(n: Node) -> Button:
	for c in n.get_children():
		if c is Button and not (c as Button).disabled:
			return c
		var r := _first_button(c)
		if r:
			return r
	return null


## A catalog row: icon, title, description and the buy button. `title_extra`
## sits right of the title (level pips); `extra` goes under the description.
func _row(icon_key: String, title: String, desc: String, right: Control, extra: Control = null, title_extra: Control = null) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", UITheme.card(Color("fffaf0"), Pal.UI_INK_SOFT, 10, 2, false))
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 12)
	p.add_child(h)
	var tex := IconRenderer.get_icon(icon_key)
	var tr := TextureRect.new()
	tr.custom_minimum_size = Vector2(72, 72)
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	tr.texture = tex
	h.add_child(tr)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if title_extra:
		var th := HBoxContainer.new()
		th.add_theme_constant_override("separation", 12)
		th.add_child(UITheme.label(title, 22, "bold"))
		title_extra.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		th.add_child(title_extra)
		v.add_child(th)
	else:
		v.add_child(UITheme.label(title, 22, "bold"))
	var d := UITheme.label(desc, 16, "regular", Pal.UI_INK_SOFT)
	d.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(d)
	if extra:
		v.add_child(extra)
	h.add_child(v)
	right.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(right)
	_content.add_child(p)
	return p


func _buy_button(text: String, price: float, cb: Callable, enabled := true) -> Button:
	var b := UITheme.button("%s  %s" % [text, GameConst.money(price)], cb)
	b.custom_minimum_size = Vector2(170, 0)
	b.set_meta(&"price", price)
	b.disabled = not enabled
	return b


## Upgrades and plans bought by anyone (or arriving from the host) redraw
## the tabs that show them, keeping the selected button where it was.
func _hook_world() -> void:
	if hud == null or hud.world == null or _hooked_world == hud.world:
		return
	_hooked_world = hud.world
	hud.world.build.purchases_changed.connect(func():
		if not _rebuild_queued:
			_rebuild_queued = true   # several purchases in one frame: one redraw
			_rebuild_keep_focus.call_deferred())


func _rebuild_keep_focus() -> void:
	_rebuild_queued = false
	if not visible or not _tab in ["upgrades", "workshop", "equipment"]:
		return
	var focus := get_viewport().gui_get_focus_owner()
	var idx := _all_buttons(_content).find(focus)
	var scroll := _scroll.scroll_vertical
	_select(_tab)
	_scroll.scroll_vertical = scroll
	var btns := _all_buttons(_content)
	if idx >= 0 and btns.size() > 0:
		_focus_later(btns[mini(idx, btns.size() - 1)])


## Focus a button next frame, if it is still on screen by then.
func _focus_later(b: Control) -> void:
	(func():
		if is_instance_valid(b) and b.is_inside_tree() and b.is_visible_in_tree():
			b.grab_focus()).call_deferred()


func _update_affordability() -> void:
	for b in _all_buttons(_content):
		if b.has_meta(&"price") and not b.has_meta(&"locked"):
			b.disabled = hud.world.economy.money < float(b.get_meta(&"price"))


func _all_buttons(n: Node) -> Array:
	var out := []
	for c in n.get_children():
		if c is Button:
			out.push_back(c)
		out.append_array(_all_buttons(c))
	return out


# -----------------------------------------------------------------------------
# Tabs
# -----------------------------------------------------------------------------

func _build_equipment() -> void:
	var w := hud.world
	var defs: Array = Content.sorted_values(Content.fixtures)
	defs.sort_custom(func(a, b): return a.category < b.category or (a.category == b.category and a.price < b.price))
	var last_cat := ""
	var theme := w.location.theme if w.location else "street"
	# What the dining room's decor does right now.
	var summary := w.customers.decor_summary() if w.customers else ""
	var info := UITheme.label("Your decor: " + summary if summary != "" else
		"Decor in the dining room helps: plants (patience), jukebox (eat faster), wall art (tips), rugs (less mess). Benches let waiting guests sit.",
		17, "body", Pal.UI_ACCENT if summary != "" else Pal.UI_INK_SOFT)
	info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_content.add_child(info)
	_build_deals()
	var hidden_parts := {}   ## category -> parts waiting on plans
	for fd in defs:
		if fd.purchasable and (fd.only_theme == "" or fd.only_theme == theme) and not w.build.fixture_unlocked(fd) and appliance_offered(fd, w.format):   # hook: C2
			hidden_parts[fd.category] = int(hidden_parts.get(fd.category, 0)) + 1
	for fd in defs:
		if not fd.purchasable or (fd.only_theme != "" and fd.only_theme != theme):
			continue
		if not appliance_offered(fd, w.format):   # hook: C2 (only what this kind of restaurant can use)
			continue
		if not w.build.fixture_unlocked(fd):
			continue   # plans not bought yet: see the Workshop
		if fd.category != last_cat:
			last_cat = fd.category
			_content.add_child(UITheme.heading(fd.category.capitalize(), 22, Pal.UI_ACCENT))
			if hidden_parts.has(fd.category):
				_content.add_child(_workshop_hint(int(hidden_parts[fd.category])))
				hidden_parts.erase(fd.category)
		var locked: bool = fd.unlock_day > w.day.day or fd.unlock_reputation > w.economy.reputation
		var id: StringName = fd.id
		var b := _buy_button("Buy", w.build.price_of(fd), func(): Net.request("buy_fixture", [String(id)]), not locked)
		if locked:
			b.text = "Day %d · %.1f★" % [fd.unlock_day, fd.unlock_reputation]
			b.set_meta(&"locked", true)
		_row("fixture:%s" % fd.id, fd.display_name + ("  · DEAL" if w.build.is_deal(fd.id) else ""), fd.description, b)
	# A family whose every part still needs plans gets its heading here.
	for cat in hidden_parts:
		_content.add_child(UITheme.heading(String(cat).capitalize(), 22, Pal.UI_ACCENT))
		_content.add_child(_workshop_hint(int(hidden_parts[cat])))


## Menu appliances (the ones some dish needs: soup pots, pasta pots, ale
## taps ...) are only offered to a restaurant type whose starter menu or
## cookbook uses them, or that starts out with one. Everyday kit that no dish
## names (counters, fryers, sinks) is offered to everyone. # hook: C2
static func appliance_offered(fd: FixtureDef, format: RestaurantFormatDef) -> bool:
	if fd == null or format == null:
		return true
	var named := false
	for r in Content.recipes.values():
		if (r as RecipeDef).needs.has(fd.id):
			named = true
			break
	if not named or format.stations.has(fd.id):
		return true
	for id in format.menu + format.cookbook:
		var rd := Content.recipe(id)
		if rd and rd.needs.has(fd.id):
			return true
	return false


func _workshop_hint(n: int) -> Control:
	var l := UITheme.label("%d more %s once you buy the plans in the Workshop." % [n, "part" if n == 1 else "parts"], 16, "regular", Pal.UI_INK_SOFT)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l


## Today's supplier deals, and the rep's phone number.
func _build_deals() -> void:
	var w := hud.world
	var box := PanelContainer.new()
	box.add_theme_stylebox_override("panel", UITheme.card(Color("fdf0d2"), Pal.UI_WARN, 12, 3, false))
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	box.add_child(v)
	v.add_child(UITheme.heading("Today's deals · %s" % w.build.supplier_name(), 22, Pal.UI_INK))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	v.add_child(row)
	for id in w.build.deals:
		var fd := Content.fixture(id)
		if fd == null or not appliance_offered(fd, w.format):   # hook: C2
			continue
		var card := PanelContainer.new()
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		card.add_theme_stylebox_override("panel", UITheme.card(Color("fffaf0"), Pal.UI_INK_SOFT, 10, 2, false))
		var cv := VBoxContainer.new()
		card.add_child(cv)
		var top := HBoxContainer.new()
		cv.add_child(top)
		var tr := TextureRect.new()
		tr.custom_minimum_size = Vector2(56, 56)
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		tr.texture = IconRenderer.get_icon("fixture:%s" % fd.id)
		top.add_child(tr)
		var nv := VBoxContainer.new()
		nv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var nl := UITheme.label(fd.display_name, 18, "bold")
		nl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		nv.add_child(nl)
		var was := UITheme.label("was %s" % GameConst.money(roundf(fd.price * w.day.equip_mult())), 15, "regular", Pal.UI_INK_SOFT)
		nv.add_child(was)
		top.add_child(nv)
		var fid: StringName = fd.id
		var b := _buy_button("Buy", w.build.price_of(fd), func(): Net.request("buy_fixture", [String(fid)]))
		b.custom_minimum_size = Vector2(0, 0)
		cv.add_child(b)
		row.add_child(card)
	var foot := HBoxContainer.new()
	v.add_child(foot)
	var sub := UITheme.label("%d%% off these today only. Not what you need? The rep can swap them." % roundi((1.0 - BuildManager.DEAL_MULT) * 100.0), 15, "regular", Pal.UI_INK_SOFT)
	sub.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	foot.add_child(sub)
	var call := _buy_button("Call the rep", w.build.rep_call_price(), func():
		Net.request("call_rep")
		_refresh_later_tab("equipment"))
	call.custom_minimum_size = Vector2(220, 0)
	foot.add_child(call)
	_content.add_child(box)


## The Menu tab (package C1, docs/dev/MENUS.md): what's on today's menu,
## dishes learned but resting, the cookbook to learn from, and the menu
## board (cross out-of-stock ingredients off).
func _build_menu() -> void:
	var w := hud.world
	var om := w.orders
	if not om.menu_changed.is_connected(_on_menu_changed):
		om.menu_changed.connect(_on_menu_changed)
	var extra := om.extra_dishes()
	var head := UITheme.heading("Your menu: %d of %d dishes" % [om.active.size(), om.menu_cap()], 24, Pal.UI_ACCENT)
	_content.add_child(head)
	var why := UITheme.label("Every dish beyond your %d starters brings more guests (+%d%% each) and bigger bills (+%d%% each), but it needs its own stock, its own steps and sometimes its own equipment. Desserts bring tables back for a second round. Change the menu before you open." % [om.starters().size(), roundi(OrderManager.APPEAL_PER_DISH * 100), roundi(OrderManager.SPEND_PER_DISH * 100)], 16, "regular", Pal.UI_INK_SOFT)
	why.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_content.add_child(why)
	if extra > 0:
		_content.add_child(_info_line("Right now: +%d%% guests, +%d%% on every bill." % [roundi(OrderManager.APPEAL_PER_DISH * 100 * extra), roundi(OrderManager.SPEND_PER_DISH * 100 * extra)], Pal.UI_INK))
	var resting: Array[StringName] = []
	var to_learn: Array[StringName] = []
	for id in om.all_dishes():
		if om.is_active(id):
			continue
		if om.is_learned(id):
			resting.push_back(id)
		else:
			to_learn.push_back(id)
	for course in RecipeManager.COURSE_ORDER:
		var first := true
		for id in om.active:
			var r := Content.recipe(id)
			if r == null or r.course != course:
				continue
			if first:
				_content.add_child(UITheme.heading(RecipeManager.course_name(course) + "s", 20, Pal.UI_INK))
				first = false
			_dish_row(r, "on")
	if not resting.is_empty():
		_content.add_child(UITheme.heading("Learned, not on the menu", 20, Pal.UI_INK))
		for id in resting:
			_dish_row(Content.recipe(id), "resting")
	if not to_learn.is_empty():
		_content.add_child(UITheme.heading("Cookbook: dishes to learn", 22, Pal.UI_ACCENT))
		for id in to_learn:
			_dish_row(Content.recipe(id), "learn")
	_content.add_child(UITheme.heading("Out of stock? Cross it off", 22, Pal.UI_ACCENT))
	var hint := UITheme.label("Out of something? Cross it off and guests stop ordering it (dishes that need it come off the menu; it's left off as an extra). Guests who wanted it are a little disappointed, but that beats waiting for food that never comes.", 16, "regular", Pal.UI_INK_SOFT)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_content.add_child(hint)
	_build_menu_board()


func _on_menu_changed() -> void:
	if visible and _tab == "menu":
		_refresh_later_tab("menu")


## One dish in the Menu tab. `state`: "on" (on the menu), "resting"
## (learned, off the menu) or "learn" (in the cookbook).
func _dish_row(r: RecipeDef, state: String) -> void:
	var w := hud.world
	var om := w.orders
	var id: StringName = r.id
	var b: Button
	match state:
		"on":
			if om.is_starter(id):
				b = UITheme.button("Starter dish", func(): pass)
				b.disabled = true
			else:
				b = UITheme.button("On the menu · take off", func():
					Net.request("menu_dish", [String(id), false])
					_refresh_later_tab("menu"))
				var off_why := om.menu_lock_reason(id, false)
				b.disabled = off_why != ""
				if off_why != "":
					b.tooltip_text = off_why
		"resting":
			var on_why := om.menu_lock_reason(id, true)
			b = UITheme.button("Put on the menu" if on_why == "" else on_why, func():
				Net.request("menu_dish", [String(id), true])
				_refresh_later_tab("menu"))
			b.disabled = on_why != ""
		_:
			var lw := om.learn_lock_reason(id)
			b = _buy_button("Learn", r.learn_price, func():
				Net.request("learn_dish", [String(id)])
				_refresh_later_tab("menu"), lw == "")
			if lw != "" and lw != "Not enough money":
				b.text = lw
				b.set_meta(&"locked", true)
	b.custom_minimum_size = Vector2(250, 0)
	var info := VBoxContainer.new()
	info.add_theme_constant_override("separation", 0)
	var parts := []
	for c in r.required:
		var n := Content.display_name(c).to_lower()
		if not parts.has(n):
			parts.push_back(n)
	var line := "%s · %s" % [RecipeManager.course_name(r.course), ", ".join(parts)]
	if not r.optional.is_empty():
		var ex := []
		for c in r.optional:
			ex.push_back(Content.display_name(c).to_lower())
		line += " (extra: %s)" % ", ".join(ex)
	info.add_child(_info_line(line, Pal.UI_INK))
	if not r.needs.is_empty():
		var have := []
		var missing := []
		for fid in r.needs:
			var fd := Content.fixture(fid)
			if fd == null:
				continue
			if w.grid.fixtures_of(fid).is_empty():
				missing.push_back(fd.display_name)
			else:
				have.push_back(fd.display_name)
		if not missing.is_empty():
			info.add_child(_info_line("Needs: %s (buy under Equipment)" % ", ".join(missing), Pal.UI_BAD if state == "on" else Pal.UI_INK_SOFT))
		elif not have.is_empty():
			info.add_child(_info_line("Made with: %s (you have it)" % ", ".join(have), Pal.UI_INK_SOFT))
	var desc := r.description if r.description != "" else " · ".join(r.prep_steps)
	_row("recipe:%s" % id, "%s  %s" % [r.display_name, GameConst.money(r.price)], desc, b, info)


## The menu board: cross ingredients off so guests stop ordering them.
func _build_menu_board() -> void:
	var w := hud.world
	for ing in Content.menu_ingredients(w.format):
		var id: StringName = ing
		var off := w.orders.is_struck(id)
		var uses := []
		for rid in RecipeManager.menu_ids(w.format):
			var r := Content.recipe(rid)
			if r == null:
				continue
			for c in r.required:
				if Content.base_ingredients(c).has(id) and not uses.has(r.ticket_name()):
					uses.push_back(r.ticket_name())
			for c in r.optional:
				if Content.base_ingredients(c).has(id):
					uses.push_back("%s (extra)" % r.ticket_name())
		var b := UITheme.button("Crossed off — put back" if off else "On the menu — cross off", func():
			Net.request("strike", [String(id), not off])
			_refresh_later_tab("menu"))
		b.custom_minimum_size = Vector2(270, 0)
		if off:
			b.add_theme_color_override("font_color", Pal.UI_BAD)
		var desc := "In: %s · in stock: %d" % [", ".join(uses), w.inventory.units(id)]
		var title := Content.display_name(id) + ("  ✕ OFF" if off else "")
		_row("item:%s" % id, title, desc, b)


func _build_supplies() -> void:
	var w := hud.world
	var mode := w.location.supply_mode if w.location else "truck"
	if mode != "truck":
		var txt := "There is no delivery truck on the train. When it stops, market stalls open on the platform: GRAB a stall to buy a crate, then carry it aboard before the whistle. Every stop sells different things, and one item is always a DEAL. The depot market in the morning sells everything."
		if mode == "grow":
			txt = "Nothing gets delivered in orbit. Hydroponic planters grow vegetables for free (USE to pick the crop, GRAB to harvest). The food printer prints everything else, one portion at a time, for credits (USE to choose, GRAB to take). Buy more of both under Equipment."
		var info := UITheme.label(txt, 18, "regular", Pal.UI_INK)
		info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_content.add_child(info)
		return
	var hint := UITheme.label("The truck brings only what you order here, next morning (paid on delivery). Tick Auto to have it come every day. Rush orders cost %d%% more and arrive in under a minute." % roundi((DeliveryManager.RUSH_MARKUP - 1.0) * Stats.mul_of(w, &"rush_markup") * 100), 16, "regular", Pal.UI_INK_SOFT)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_content.add_child(hint)
	var total := UITheme.label("Tomorrow's delivery: %s" % GameConst.money(w.deliveries.order_cost()), 18, "bold")
	if w.deliveries.ordered_crates() == 0:
		total.text = "Tomorrow's delivery: nothing ordered yet!"
		total.add_theme_color_override("font_color", Pal.UI_BAD)
	_content.add_child(total)
	for s in Content.supplies_for(w.format):
		var sd := s as SupplyDef
		var id: StringName = sd.id
		var box := HBoxContainer.new()
		box.add_theme_constant_override("separation", 6)
		var qty: int = w.deliveries.order.get(id, 0)
		var minus := UITheme.button("−", func():
			Net.request("standing", [String(id), -1])
			_refresh_later())
		var lbl := UITheme.label("%d" % qty, 24, "display")
		lbl.custom_minimum_size = Vector2(32, 0)
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		var plus := UITheme.button("+", func():
			Net.request("standing", [String(id), 1])
			_refresh_later())
		var auto := CheckBox.new()
		auto.text = "Auto"
		auto.tooltip_text = "Order this every day"
		auto.button_pressed = w.deliveries.is_auto(id)
		auto.toggled.connect(func(on: bool):
			Net.request("auto_order", [String(id), on])
			_refresh_later())
		var rush := _buy_button("Rush ×1", w.deliveries.rush_price(sd), func(): Net.request("rush_order", [String(id), 1]))
		box.add_child(minus)
		box.add_child(lbl)
		box.add_child(plus)
		box.add_child(auto)
		box.add_child(rush)
		var stock := w.inventory.units(sd.item_id)
		var desc := "%d per %s · %s each · in stock: %d%s" % [sd.quantity, sd.container.replace("_", " "), GameConst.money(w.deliveries.supply_price(sd)), stock, " · keep cold!" if sd.needs_cold else ""]
		_row("item:%s" % sd.item_id, sd.display_name, desc, box)


func _refresh_later() -> void:
	get_tree().create_timer(0.15).timeout.connect(func():
		if visible and _tab == "supplies":
			var focus := get_viewport().gui_get_focus_owner()
			var idx := _all_buttons(_content).find(focus)
			_select("supplies")
			var btns := _all_buttons(_content)
			if idx >= 0 and idx < btns.size():
				(btns[idx] as Button).grab_focus.call_deferred())


func _build_staff() -> void:
	var w := hud.world
	var hint := UITheme.label("Staff handle repetitive work so you can handle the chaos. Wages are paid at the end of each day.", 16, "regular", Pal.UI_INK_SOFT)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_content.add_child(hint)
	for s in Content.sorted_values(Content.staff):
		var sd := s as StaffDef
		var id: StringName = sd.id
		var locked := sd.unlock_day > w.day.day
		var b := _buy_button("Hire", sd.hire_cost, func(): Net.request("hire", [String(id)]), not locked)
		if locked:
			b.text = "Day %d" % sd.unlock_day
			b.set_meta(&"locked", true)
		_row("staff:%s" % sd.id, sd.display_name, "%s\nWage: %s/day" % [sd.description, GameConst.money(sd.daily_wage * Stats.mul_of(w, &"staff_wage"))], b)
	var current := w.staff.workers()
	if not current.is_empty():
		_content.add_child(UITheme.heading("Your team", 22, Pal.UI_ACCENT))
		for wk in current:
			var worker := wk as Worker
			var nid: int = worker.net_id
			var d := UITheme.button("Let go", func():
				Net.request("dismiss", [nid])
				_refresh_later_tab("staff"))
			_row("staff:%s" % worker.def_id, worker.display_name(), worker.status_text(), d)


func _refresh_later_tab(t: String) -> void:
	get_tree().create_timer(0.2).timeout.connect(func():
		if visible and _tab == t:
			_select(t))


## Upgrades by family. Each row shows its level, what the next level does
## and, if it can't be bought yet, why.
func _build_upgrades() -> void:
	var w := hud.world
	var hint := UITheme.label("Upgrades stay with this restaurant. Each level adds to the one before.", 16, "regular", Pal.UI_INK_SOFT)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_content.add_child(hint)
	var by_family := {}
	for u in Content.sorted_values(Content.upgrades):
		var ud := u as UpgradeDef
		if not w.build.upgrade_offered(ud):
			continue
		var fam := ud.category if UPGRADE_FAMILIES.any(func(f): return f[0] == ud.category) else "other"
		if not by_family.has(fam):
			by_family[fam] = []
		by_family[fam].push_back(ud)
	var families := UPGRADE_FAMILIES.duplicate()
	families.push_back(["other", "Other", ""])
	for fam in families:
		var list: Array = by_family.get(fam[0], [])
		if list.is_empty():
			continue
		list.sort_custom(func(a, b): return a.price_for(1) < b.price_for(1) or (a.price_for(1) == b.price_for(1) and String(a.id) < String(b.id)))
		var head := HBoxContainer.new()
		head.add_theme_constant_override("separation", 12)
		head.add_child(UITheme.heading(fam[1], 22, Pal.UI_ACCENT))
		var sub := UITheme.label(fam[2], 15, "regular", Pal.UI_INK_SOFT)
		sub.size_flags_vertical = Control.SIZE_SHRINK_END
		head.add_child(sub)
		_content.add_child(head)
		for ud in list:
			_upgrade_row(ud)


func _upgrade_row(ud: UpgradeDef) -> void:
	var w := hud.world
	var id: StringName = ud.id
	var lvl := w.build.upgrade_level(id)
	var maxed := ud.is_maxed(lvl)
	var why := w.build.upgrade_lock_reason(ud)
	var verb := "Buy" if lvl == 0 or ud.unlimited() else "Level %d" % (lvl + 1)
	var b := _buy_button(verb, w.build.upgrade_price(ud), func(): Net.request("buy_upgrade", [String(id)]), why == "")
	if why != "":
		b.text = why if why.length() <= 16 else "Locked"
		b.set_meta(&"locked", true)
		b.disabled = true
	var info := VBoxContainer.new()
	info.add_theme_constant_override("separation", 0)
	var pips: Control = null
	if ud.unlimited():
		info.add_child(_info_line("Each one: %s" % ud.describe_level(1).to_lower(), Pal.UI_INK))
		if lvl > 0:
			pips = UITheme.label("bought %d so far" % lvl, 15, "regular", Pal.UI_ACCENT)
	else:
		if ud.max_level > 1:
			pips = _pips(lvl, ud.max_level)
		if lvl > 0:
			info.add_child(_info_line("Now: %s" % ud.describe_level(lvl).to_lower(), Pal.UI_ACCENT))
		if not maxed:
			info.add_child(_info_line("%s: %s" % ["Next level" if lvl > 0 else "Buy it", ud.describe_level(lvl + 1).to_lower()], Pal.UI_INK))
	if why != "" and not maxed:
		var extra := ""
		if why.contains("★"):
			extra = " (you have %s)" % BuildManager.stars_text(snappedf(w.economy.reputation, 0.1))
		info.add_child(_info_line("Locked: %s%s." % [why.substr(0, 1).to_lower() + why.substr(1), extra], Pal.UI_BAD))
	var icon := ud.icon if ud.icon != "" else "model:flatpack"
	_row(icon, ud.display_name, ud.description, b, info, pips)


func _info_line(text: String, color: Color) -> Label:
	var l := UITheme.label(text, 16, "body", color)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l


## Level pips: one box per level, filled up to `level`.
func _pips(level: int, max_level: int) -> Control:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 4)
	for i in max_level:
		var p := Panel.new()
		p.custom_minimum_size = Vector2(22, 12)
		var sb := StyleBoxFlat.new()
		sb.bg_color = Pal.UI_ACCENT if i < level else Color("fffaf0")
		sb.border_color = Pal.UI_ACCENT if i < level else Pal.UI_INK_SOFT
		sb.set_border_width_all(2)
		sb.set_corner_radius_all(4)
		p.add_theme_stylebox_override("panel", sb)
		p.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		h.add_child(p)
	var l := UITheme.label("  level %d of %d" % [level, max_level], 15, "regular", Pal.UI_INK_SOFT)
	h.add_child(l)
	return h


# -----------------------------------------------------------------------------
# Workshop: plans for machine parts
# -----------------------------------------------------------------------------

const WORKSHOP_COLUMNS := 3

## Plans as a tree read left to right: step 1 needs nothing, each later step
## needs plans from an earlier one. Steps sit side by side, joined by arrows,
## three to a band. A "next up" card says what to aim for.
func _build_workshop() -> void:
	var w := hud.world
	var hint := UITheme.label("Buy the plans for a part once, then order as many as you like under Equipment. Later plans need earlier ones, and more stars.", 16, "regular", Pal.UI_INK_SOFT)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_content.add_child(hint)
	var plans: Array = []
	for b in Content.sorted_values(Content.blueprints):
		if w.build.blueprint_offered(b):
			plans.push_back(b)
	if plans.is_empty():
		_content.add_child(UITheme.label("No plans for sale here yet.", 18, "bold"))
		return
	var steps := {}
	for b in plans:
		steps[b.id] = _plan_step(b, {})
	plans.sort_custom(func(x, y): return steps[x.id] < steps[y.id] or (steps[x.id] == steps[y.id] and (x.price < y.price or (x.price == y.price and String(x.id) < String(y.id)))))
	_content.add_child(_next_up(plans))
	var deepest := 0
	for b in plans:
		deepest = maxi(deepest, steps[b.id])
	var band: HBoxContainer
	for st in range(1, deepest + 1):
		if (st - 1) % WORKSHOP_COLUMNS == 0:
			band = HBoxContainer.new()
			band.add_theme_constant_override("separation", 6)
			_content.add_child(band)
		else:
			band.add_child(_arrow())
		var col := VBoxContainer.new()
		col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		col.add_theme_constant_override("separation", 8)
		band.add_child(col)
		var head := VBoxContainer.new()
		head.add_theme_constant_override("separation", -4)
		head.add_child(UITheme.heading("Step %d" % st, 22, Pal.UI_ACCENT))
		head.add_child(UITheme.label("Starter parts" if st == 1 else "Needs plans from step %d" % (st - 1), 15, "regular", Pal.UI_INK_SOFT))
		col.add_child(head)
		for b in plans:
			if steps[b.id] == st:
				col.add_child(_plan_card(b))
	# Fill the last band so its columns keep the same width as the others.
	if band and deepest % WORKSHOP_COLUMNS != 0:
		for i in WORKSHOP_COLUMNS - deepest % WORKSHOP_COLUMNS:
			var pad := Control.new()
			pad.custom_minimum_size = Vector2(26, 0)
			band.add_child(pad)
			var spacer := Control.new()
			spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			band.add_child(spacer)


## A chevron between two steps of the tree.
func _arrow() -> Control:
	var a := Control.new()
	a.custom_minimum_size = Vector2(26, 0)
	a.draw.connect(func():
		var y := 80.0
		a.draw_colored_polygon(PackedVector2Array([Vector2(6, y - 12), Vector2(22, y), Vector2(6, y + 12)]), Pal.UI_ACCENT))
	return a


func _plan_step(b: BlueprintDef, seen: Dictionary) -> int:
	if seen.has(b.id):
		return 1   # a loop in the data: don't hang
	seen[b.id] = true
	var deepest := 0
	for r in b.requires:
		var rb := Content.blueprint(r)
		if rb:
			deepest = maxi(deepest, _plan_step(rb, seen))
	seen.erase(b.id)
	return deepest + 1


## What to buy next: the cheapest plans that can be bought now, or else the
## nearest locked ones and what they wait for.
func _next_up(plans: Array) -> Control:
	var w := hud.world
	var box := PanelContainer.new()
	box.add_theme_stylebox_override("panel", UITheme.card(Color("e6f2ef"), Pal.UI_ACCENT, 12, 3, false))
	var text := ""
	var open: Array = plans.filter(func(b): return w.build.blueprint_lock_reason(b) == "")
	var waiting: Array = plans.filter(func(b): return not w.build.has_blueprint(b.id) and w.build.blueprint_lock_reason(b) != "")
	if not open.is_empty():
		open.sort_custom(func(a, b): return a.price < b.price)
		text = "Next up: the %s plans, %s. They unlock %s." % [open[0].display_name, GameConst.money(open[0].price), _unlock_names(open[0])]
	elif not waiting.is_empty():
		text = "Next up: the %s plans. %s." % [waiting[0].display_name, w.build.blueprint_lock_reason(waiting[0])]
	else:
		text = "You own every plan sold here. More parts come with bigger kitchens and new places."
	var l := UITheme.label(text, 18, "bold", Pal.UI_INK)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(l)
	return box


func _unlock_names(b: BlueprintDef) -> String:
	var names: Array[String] = []
	for fid in b.unlocks:
		var fd := Content.fixture(fid)
		if fd:
			names.push_back(fd.display_name)
	return ", ".join(names) if not names.is_empty() else "nothing yet"


func _plan_card(b: BlueprintDef) -> Control:
	var w := hud.world
	var owned := w.build.has_blueprint(b.id)
	var why := w.build.blueprint_lock_reason(b)
	var bg := Color("eaf5ea") if owned else (Color("fffaf0") if why == "" else Color("f1ece4"))
	var border := Pal.UI_GOOD if owned else (Pal.UI_ACCENT if why == "" else Pal.UI_INK_SOFT)
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", UITheme.card(bg, border, 10, 2, false))
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 4)
	card.add_child(v)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 8)
	v.add_child(top)
	var tr := TextureRect.new()
	tr.custom_minimum_size = Vector2(56, 56)
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	tr.texture = IconRenderer.get_icon(b.icon_key())
	if not owned and why != "":
		tr.modulate = Color(1, 1, 1, 0.55)
	top.add_child(tr)
	var nv := VBoxContainer.new()
	nv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var nl := UITheme.label(b.display_name, 19, "bold")
	nl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	nv.add_child(nl)
	var ul := UITheme.label(("Unlocked: %s" if owned else "Unlocks: %s") % _unlock_names(b), 15, "body", Pal.UI_GOOD if owned else Pal.UI_ACCENT)
	ul.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	nv.add_child(ul)
	top.add_child(nv)
	var d := UITheme.label(b.description, 14, "regular", Pal.UI_INK_SOFT)
	d.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(d)
	var ups: Array[String] = []
	for u in Content.sorted_values(Content.upgrades):
		if (u as UpgradeDef).requires_blueprint == b.id and w.build.upgrade_offered(u):
			ups.push_back(u.display_name)
	if not ups.is_empty():
		var upl := UITheme.label("Upgrades for it: %s" % ", ".join(ups), 14, "body", Pal.UI_INK_SOFT)
		upl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		v.add_child(upl)
	var id: StringName = b.id
	var btn := _buy_button("Buy plans", b.price, func(): Net.request("buy_blueprint", [String(id)]), why == "")
	btn.custom_minimum_size = Vector2(0, 0)
	if why != "":
		btn.text = "Owned" if owned else why
		btn.set_meta(&"locked", true)
		btn.disabled = true
	v.add_child(btn)
	return card


func _build_expansions() -> void:
	var w := hud.world
	var calm := w.is_calm()
	var hint := UITheme.label("Expansions are built between services. You can also buy them at the FOR SALE signs around the building.", 16, "regular", Pal.UI_INK_SOFT)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_content.add_child(hint)
	var avail := w.build.available_expansions()
	if avail.is_empty():
		_content.add_child(UITheme.label("Nothing left to build here — for now.", 18, "bold"))
	for e in avail:
		var id: StringName = e.id
		var b := _buy_button("Build", e.price, func():
			Net.request("buy_expansion", [String(id)])
			_refresh_later_tab("expansions"), calm)
		if e.unlock_day > w.day.day:
			b.text = "Day %d" % e.unlock_day
			b.set_meta(&"locked", true)
			b.disabled = true
		elif e.unlock_stars > w.economy.reputation + 0.001:  # hook: L1
			b.text = "Needs %s" % BuildManager.stars_text(e.unlock_stars)  # hook: L1
			b.set_meta(&"locked", true)  # hook: L1
			b.disabled = true  # hook: L1
		elif not calm:
			b.text = "After closing"
			b.set_meta(&"locked", true)
		_row("model:for_sale_sign", e.display_name, e.description, b)
