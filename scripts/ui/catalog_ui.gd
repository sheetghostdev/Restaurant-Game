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
	["kitchen", "Kitchen", "Faster hands, quicker washing up, bigger racks."],
	["service", "Service", "Happier guests, bigger tips, fuller rooms, dearer dishes."],
	["supply", "Supply", "Cheaper crates, quicker vans, fresher food, better deals."],
	["building", "Building", "Rent, building costs, decor, fires and repairs."],
	["staff", "Staff", "Quicker, cheaper hired help, and each job's own skill."],
	["machines", "Machines", "Faster parts. Buy their plans in the Workshop first."],
]
var _hooked_world: GameWorld
var _rebuild_queued := false
var _card: PanelContainer


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	visible = false
	add_child(UITheme.shade(0.5))
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var card := UITheme.panel()
	card.custom_minimum_size = Vector2(980, 640)
	center.add_child(card)
	_card = card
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
	close_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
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
	_detail = _build_detail()   # hook: U1 (the Workshop's strip under the tree)
	v.add_child(_detail)
	_content = VBoxContainer.new()
	_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_content.add_theme_constant_override("separation", 8)
	_scroll.add_child(_content)
	v.add_child(UINav.hint_bar([["tabs_left", ""], ["tabs_right", "Tabs"], ["accept", "Buy or choose"], ["back", "Close"]]))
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
		return
	# Shoulder buttons (or Page Up / Down) switch tabs.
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
		next_tab(dir)
		get_viewport().set_input_as_handled()


## The tab DIR steps along (wrapping), keeping focus inside the catalog.
func next_tab(dir: int) -> void:
	var ids: Array = TABS.map(func(t): return t[0])
	var i := ids.find(_tab)
	_select(ids[posmod(i + dir, ids.size())])
	Audio.play_ui(&"ui_tab")


func _process(delta: float) -> void:
	if not visible or hud == null:
		return
	_money.text = "Free" if is_free() else GameConst.money(hud.world.economy.money)
	_refresh_t -= delta
	if _refresh_t <= 0.0:
		_refresh_t = 0.5
		_update_affordability()


func _select(id: String) -> void:
	_tab = id
	_hook_world()
	for b in _tabs.get_children():
		(b as Button).button_pressed = b.name == id
		UITheme.tab_style(b as Button, b.name == id)
	for c in _content.get_children():
		_content.remove_child(c)
		c.queue_free()
	_focus_pref = null
	_detail.visible = id == "workshop"
	match id:
		"menu": _build_menu()
		"equipment": _build_equipment()
		"supplies": _build_supplies()
		"staff": _build_staff()
		"upgrades": _build_upgrades()
		"workshop": _build_workshop()
		"expansions": _build_expansions()
	var first := _focus_pref as Button if is_instance_valid(_focus_pref) else _first_button(_content)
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
	h.add_child(_with_note(right))
	_content.add_child(p)
	return p


## The buy button with its "$40 short" line under it.
func _with_note(right: Control) -> Control:
	right.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	if not (right is Button and (right.has_meta(&"price") or right.has_meta(&"cost"))):
		return right
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 2)
	col.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	col.add_child(right)
	var note := UITheme.label("", UITheme.CAPTION, "bold", Pal.UI_BAD.darkened(0.15))
	note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	note.visible = false
	col.add_child(note)
	right.set_meta(&"afford", note)
	_afford_note(right as Button)
	return col


func _buy_button(text: String, price: float, cb: Callable, enabled := true) -> Button:
	var b := UITheme.button("%s  %s" % [text, price_text(price)], cb)
	b.custom_minimum_size = Vector2(170, 0)
	b.set_meta(&"price", 0.0 if is_free() else price)
	b.disabled = not enabled
	return b


## In a Test Kitchen everything is free, and says so.
func is_free() -> bool:
	return hud != null and hud.world != null and hud.world.sandbox != null and hud.world.sandbox.active


func price_text(price: float) -> String:
	return "Free" if is_free() or price <= 0.0 else GameConst.money(price)


## Under a buy button: "$40 short" when you can't afford it yet, so it is
## said in words and not only by the button fading.
func _afford_note(b: Button) -> void:
	var note: Label = b.get_meta(&"afford") if b.has_meta(&"afford") else null
	if note == null or not is_instance_valid(note):
		return
	var price := float(b.get_meta(&"price")) if b.has_meta(&"price") else float(b.get_meta(&"cost", 0.0))
	var short := price - hud.world.economy.money
	var locked := b.has_meta(&"locked")
	note.visible = not locked and short > 0.001 and not is_free()
	if note.visible:
		note.text = "%s short" % GameConst.money(ceilf(short))


## Things that opened today (a plan bought, a day or a star reached) get a
## NEW tag. What was open is noted when the day starts.
var _open_at_start := {}
var _start_day := -1


func _note_open_today() -> void:
	var w := hud.world
	if w == null or _start_day == w.day.day:
		return
	_start_day = w.day.day
	_open_at_start = {"plans": {}, "best": w.build.stars_best()}
	for b in Content.blueprints.values():
		if w.build.has_blueprint(b.id):
			_open_at_start["plans"][b.id] = true


func is_new_fixture(fd: FixtureDef) -> bool:
	var w := hud.world
	if w == null or w.day.day <= 1 or is_free():
		return false
	_note_open_today()
	if fd.unlock_day == w.day.day and fd.unlock_day > 1:
		return true
	if fd.unlock_reputation > float(_open_at_start.get("best", 0.0)) + 0.001 and fd.unlock_reputation <= w.build.stars_best() + 0.001:
		return true
	for b in Content.blueprints.values():
		if fd.id in (b as BlueprintDef).unlocks and w.build.has_blueprint(b.id) and not (_open_at_start["plans"] as Dictionary).has(b.id):
			return true
	return false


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
		elif b.has_meta(&"cost"):   # hook: U1 (upgrades and plans stay focusable; they just dim)
			b.modulate = Color.WHITE if hud.world.economy.money >= float(b.get_meta(&"cost")) - 0.001 else Color(1, 1, 1, 0.62)
		_afford_note(b)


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
	if not is_free():   # (deals mean nothing when everything is free)
		_build_deals()
	var hidden_parts := {}   ## category -> parts waiting on plans
	var learned := equipment_dishes(w)
	for fd in defs:
		if fd.purchasable and (fd.only_theme == "" or fd.only_theme == theme) and not w.build.fixture_unlocked(fd) and appliance_offered(fd, w.format, learned):   # hook: C2
			hidden_parts[fd.category] = int(hidden_parts.get(fd.category, 0)) + 1
	for fd in defs:
		if not fd.purchasable or (fd.only_theme != "" and fd.only_theme != theme):
			continue
		if not appliance_offered(fd, w.format, learned):   # hook: C2 (only what this kind of restaurant can use)
			continue
		if not w.build.fixture_unlocked(fd):
			continue   # plans not bought yet: see the Workshop
		if fd.category != last_cat:
			last_cat = fd.category
			_content.add_child(UITheme.heading(fd.category.capitalize(), 22, Pal.UI_ACCENT))
			if hidden_parts.has(fd.category):
				_content.add_child(_workshop_hint(int(hidden_parts[fd.category])))
				hidden_parts.erase(fd.category)
		var why := fixture_lock_reason(fd)
		var locked := why != ""
		var id: StringName = fd.id
		var b := _buy_button("Buy", w.build.price_of(fd), func(): Net.request("buy_fixture", [String(id)]), not locked)
		var extra: Control = null
		if locked:
			b.text = "Day %d" % fd.unlock_day if fd.unlock_day > w.day.day else "%s needed" % BuildManager.stars_text(fd.unlock_reputation)
			b.set_meta(&"locked", true)
			extra = _lock_line(why)
		var tags: Control = null
		if w.build.is_deal(fd.id) or (not locked and is_new_fixture(fd)):
			tags = HBoxContainer.new()
			tags.add_theme_constant_override("separation", 6)
			if not locked and is_new_fixture(fd):
				tags.add_child(UITheme.tag("NEW"))
			if w.build.is_deal(fd.id):
				tags.add_child(UITheme.tag("DEAL", Pal.UI_WARN))
		_row("fixture:%s" % fd.id, fd.display_name, fd.description, b, extra, tags)
	# A family whose every part still needs plans gets its heading here.
	for cat in hidden_parts:
		_content.add_child(UITheme.heading(String(cat).capitalize(), 22, Pal.UI_ACCENT))
		_content.add_child(_workshop_hint(int(hidden_parts[cat])))


## Menu appliances (the ones some dish needs: soup pots, pasta pots, ale
## taps, mixing bowls ...) are only offered to a restaurant type that has a
## dish needing them: on its starter menu, in its cookbook or learned, or that
## starts out with one. A dish needs an appliance if it names it, or if one of
## its ingredients is made in it (a batter whisked in the mixing bowl, a
## soup simmered in the pot). Everyday kit that no dish needs (counters,
## fryers, sinks) is offered to everyone. # hook: C2
static func appliance_offered(fd: FixtureDef, format: RestaurantFormatDef, learned: Array = []) -> bool:
	if fd == null or format == null:
		return true
	var named := false
	for r in Content.recipes.values():
		if dish_needs(r as RecipeDef, fd.id):
			named = true
			break
	if not named or format.stations.has(fd.id):
		return true
	for id in format.menu + format.cookbook + learned:
		var rd := Content.recipe(StringName(id))
		if rd and dish_needs(rd, fd.id):
			return true
	return false


## The appliance kinds that make an item, by ItemDef.made_at.
const MADE_AT := {&"pot": &"soup_pot", &"pan": &"milk_pan", &"blender": &"blender", &"shaker": &"cocktail_shaker"}


## Does making this dish take that appliance, named or through an ingredient?
static func dish_needs(r: RecipeDef, fixture_id: StringName) -> bool:
	if r == null:
		return false
	if r.needs.has(fixture_id):
		return true
	for id in r.required + r.optional:
		if _item_needs(StringName(id), fixture_id, 0):
			return true
	return false


static func _item_needs(id: StringName, fixture_id: StringName, depth: int) -> bool:
	var d := Content.item(id)
	if d == null or depth > 4:
		return false
	if not d.mixed_from.is_empty() and fixture_id == &"mixing_bowl":
		return true
	if d.made_at != &"" and MADE_AT.get(d.made_at, &"") == fixture_id:
		return true
	for src in d.mixed_from + d.made_of:
		if _item_needs(StringName(src), fixture_id, depth + 1):
			return true
	# A portion (a muffin, a slice) comes out of its batch (the tray, the pie).
	var batch := RecipeBook.batch_of(id)
	if batch and batch.id != id and _item_needs(batch.id, fixture_id, depth + 1):
		return true
	return false


## Every dish this restaurant has learned (its starters and cookbook are
## covered by the format itself).
static func equipment_dishes(w: GameWorld) -> Array:
	return w.orders.learned.duplicate() if w and w.orders else []


## Why a piece of equipment can't be bought yet ("" if it can). Stars are
## the best rating this restaurant has reached, not today's.
func fixture_lock_reason(fd: FixtureDef) -> String:
	var w := hud.world
	if fd.unlock_day > w.day.day:
		return "Opens on day %d (today is day %d)." % [fd.unlock_day, w.day.day]
	if fd.unlock_reputation > w.build.stars_best() + 0.001:
		return "Needs a best rating of %s. Your best so far is %s." % [BuildManager.stars_text(fd.unlock_reputation), BuildManager.stars_text(snappedf(w.build.stars_best(), 0.1))]
	return ""


## A padlock and the reason, under a locked row's description.
func _lock_line(why: String) -> Control:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 6)
	h.add_child(UIArt.Glyph.make("lock", 18))
	var l := UITheme.label(why, UITheme.CAPTION, "bold", Pal.UI_BAD.darkened(0.15))
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(l)
	return h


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
		if fd == null or not appliance_offered(fd, w.format, equipment_dishes(w)):   # hook: C2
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
		var wage := "No wages in the test kitchen" if is_free() else "Wage: %s/day" % GameConst.money(sd.daily_wage * Stats.mul_of(w, &"staff_wage"))
		_row("staff:%s" % sd.id, sd.display_name, "%s\n%s" % [sd.description, wage], b, _lock_line("Can be hired from day %d (today is day %d)." % [sd.unlock_day, w.day.day]) if locked else null)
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


# -----------------------------------------------------------------------------
# Upgrades (package U1: families, filters, level pips, what's next)
# -----------------------------------------------------------------------------

## Dimmed when you can't afford it yet; still reachable with the keyboard.
func _style_cost(b: Button, cost: float) -> void:
	b.set_meta(&"cost", cost)
	if hud and hud.world:
		b.modulate = Color.WHITE if hud.world.economy.money >= cost - 0.001 else Color(1, 1, 1, 0.62)


## A button that can always be focused. Locked or unaffordable, pressing it
## says why instead of doing nothing.
func _gate_button(text: String, cb: Callable, cost := -1.0, size := 20) -> Button:
	var b := UITheme.button(text, cb, size)
	b.custom_minimum_size = Vector2(170, 0)
	if cost >= 0.0:
		_style_cost(b, cost)
	return b


## Upgrades by family. Chips at the top pick Ready (what can be bought now),
## All, or one family; each row shows its level, what the next level does
## and, if it can't be bought yet, why.
func _build_upgrades() -> void:
	var w := hud.world
	var all: Array = []
	for u in Content.sorted_values(Content.upgrades):
		if w.build.upgrade_offered(u):
			all.push_back(u)
	var ready: Array = all.filter(func(u): return _upgrade_ready(u))
	# Chips.
	var chips := HFlowContainer.new()
	chips.add_theme_constant_override("h_separation", 5)
	chips.add_theme_constant_override("v_separation", 5)
	_content.add_child(chips)
	if _up_filter != "ready" and _up_filter != "all" and not UPGRADE_FAMILIES.any(func(f): return f[0] == _up_filter):
		_up_filter = "ready"
	var chip_defs: Array = [["ready", "Ready (%d)" % ready.size()], ["all", "All (%d)" % all.size()]]
	for f in UPGRADE_FAMILIES:
		if all.any(func(u): return u.category == f[0]):
			chip_defs.push_back([f[0], f[1]])
	var focus_chip: Button = null
	for cd in chip_defs:
		var cid: String = cd[0]
		var cb := UITheme.button(cd[1], func(): set_upgrade_filter(cid), 17)
		cb.tooltip_text = _chip_tip(cid, all)
		cb.toggle_mode = true
		cb.button_pressed = cid == _up_filter
		cb.name = "chip_" + cid
		cb.set_meta(&"chip", cid)
		chips.add_child(cb)
		if cid == _up_filter:
			focus_chip = cb
	_content.add_child(_upgrade_hint(all, ready))
	# Rows.
	var shown := 0
	for fam in UPGRADE_FAMILIES:
		if _up_filter != "ready" and _up_filter != "all" and _up_filter != fam[0]:
			continue
		var list: Array = all.filter(func(u): return u.category == fam[0] and (_up_filter != "ready" or _upgrade_ready(u)))
		if list.is_empty():
			continue
		list.sort_custom(func(a, b): return a.price_for(1) < b.price_for(1) or (a.price_for(1) == b.price_for(1) and String(a.id) < String(b.id)))
		var got := 0
		var max_l := 0
		for u in all:
			if u.category == fam[0] and not (u as UpgradeDef).unlimited():
				got += w.build.upgrade_level(u.id)
				max_l += u.max_level
		var head := HBoxContainer.new()
		head.add_theme_constant_override("separation", 12)
		head.add_child(UITheme.heading(fam[1], 22, Pal.UI_ACCENT))
		head.add_child(UITheme.label("%d of %d levels" % [got, max_l], 15, "bold", Pal.UI_GOOD if got == max_l else Pal.UI_INK_SOFT))
		var sub := UITheme.label(fam[2], 15, "regular", Pal.UI_INK_SOFT)
		sub.size_flags_vertical = Control.SIZE_SHRINK_END
		sub.clip_text = true
		sub.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		head.add_child(sub)
		_content.add_child(head)
		for ud in list:
			_upgrade_row(ud)
			shown += 1
	if shown == 0:
		var none := UITheme.label("Nothing is open right now. Come back after the next service, or look at All.", 18, "bold", Pal.UI_INK)
		none.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_content.add_child(none)
	# Focus: the chip just pressed, else the first thing to buy.
	_focus_pref = focus_chip
	if not _focus_chip_pending:
		for b in _all_buttons(_content):
			if (b as Button).has_meta(&"upgrade") and not (b as Button).has_meta(&"locked"):
				_focus_pref = b
				break
	_focus_chip_pending = false


var _up_filter := "ready"
var _focus_pref: Control = null
var _focus_chip_pending := false


## Picks Ready, All or a family (keyboard, gamepad or mouse); focus stays on
## the chip that was pressed.
func set_upgrade_filter(id: String) -> void:
	_up_filter = id
	if _tab == "upgrades" and visible:
		_focus_chip_pending = true
		_select("upgrades")
		_scroll.scroll_vertical = 0


## Hover text for a chip: how much of that family is bought.
func _chip_tip(id: String, all: Array) -> String:
	var w := hud.world
	if id == "ready":
		return "Everything you can buy right now (money aside)."
	if id == "all":
		return "Every upgrade, open or not."
	var got := 0
	var max_l := 0
	for u in all:
		if u.category == id and not (u as UpgradeDef).unlimited():
			got += w.build.upgrade_level(u.id)
			max_l += u.max_level
	return "%d of %d levels bought." % [got, max_l]


func _upgrade_ready(u: UpgradeDef) -> bool:
	var w := hud.world
	return not u.is_maxed(w.build.upgrade_level(u.id)) and w.build.upgrade_lock_reason(u) == ""


## What to buy now, what to save for, what opens next.
func _upgrade_hint(all: Array, ready: Array) -> Control:
	var w := hud.world
	var box := PanelContainer.new()
	box.add_theme_stylebox_override("panel", UITheme.card(Color("e6f2ef"), Pal.UI_ACCENT, 12, 3, false))
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 2)
	box.add_child(v)
	var money := w.economy.money
	var now: Array = ready.filter(func(u): return w.build.upgrade_price(u) <= money)
	now.sort_custom(func(a, b): return w.build.upgrade_price(a) > w.build.upgrade_price(b))
	var later: Array = ready.filter(func(u): return w.build.upgrade_price(u) > money)
	later.sort_custom(func(a, b): return w.build.upgrade_price(a) < w.build.upgrade_price(b))
	var locked: Array = all.filter(func(u): return not u.is_maxed(w.build.upgrade_level(u.id)) and w.build.upgrade_lock_reason(u) != "")
	locked.sort_custom(func(a, b): return a.price_for(1) < b.price_for(1))
	var lines: Array[String] = []
	if not now.is_empty():
		var names: Array[String] = []
		for u in now.slice(0, 3):
			names.push_back("%s (%s)" % [u.display_name, price_text(w.build.upgrade_price(u))])
		lines.push_back("You can buy now: %s." % ", ".join(names))
	else:
		lines.push_back("Nothing you can afford right now.")
	if not later.is_empty():
		var g: UpgradeDef = later[0]
		lines.push_back("Save for: %s, %s. %s." % [g.display_name, price_text(w.build.upgrade_price(g)), g.describe_level(w.build.upgrade_level(g.id) + 1)])
	var opens := locked.filter(func(u): return (w.build.upgrade_lock_reason(u).contains("★") or w.build.upgrade_lock_reason(u).begins_with("From day")))
	if not opens.is_empty():
		var o: UpgradeDef = opens[0]
		lines.push_back("Opens next: %s (%s)." % [o.display_name, w.build.upgrade_lock_reason(o).to_lower().replace("needs ", "needs ")])
	for l in lines:
		var lb := UITheme.label(l, 16, "bold" if l == lines[0] else "regular", Pal.UI_INK)
		lb.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		v.add_child(lb)
	return box


func _upgrade_row(ud: UpgradeDef) -> void:
	var w := hud.world
	var id: StringName = ud.id
	var lvl := w.build.upgrade_level(id)
	var maxed := ud.is_maxed(lvl)
	var why := w.build.upgrade_lock_reason(ud)
	var icon := ud.icon if ud.icon != "" else "model:flatpack"
	if maxed or why != "":
		_compact_upgrade_row(ud, icon, lvl, maxed, why)
		return
	var opened_today := lvl == 0 and _opened_today(ud.unlock_day, ud.unlock_stars, ud.requires_blueprint)
	var verb := "Buy" if lvl == 0 or ud.unlimited() else "Level %d" % (lvl + 1)
	var price := w.build.upgrade_price(ud)
	var b := _gate_button("%s  %s" % [verb, price_text(price)], func(): Net.request("buy_upgrade", [String(id)]), price)
	b.set_meta(&"upgrade", id)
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
		info.add_child(_info_line("%s: %s" % ["Next level" if lvl > 0 else "Buy it", ud.describe_level(lvl + 1).to_lower()], Pal.UI_ACCENT if lvl > 0 else Pal.UI_INK))
	if opened_today:
		var tags := HBoxContainer.new()
		tags.add_theme_constant_override("separation", 8)
		tags.add_child(UITheme.tag("NEW"))
		if pips:
			tags.add_child(pips)
		pips = tags
	_upgrade_card(icon, ud.display_name, ud.description, b, info, pips)


## Did something open today (its day came, the best rating reached its
## stars today, or its plans were bought today)?
func _opened_today(day: int, stars: float, plans: StringName) -> bool:
	var w := hud.world
	if w == null or w.day.day <= 1 or is_free():
		return false
	_note_open_today()
	if day > 1 and day == w.day.day:
		return true
	if stars > float(_open_at_start.get("best", 0.0)) + 0.001 and stars <= w.build.stars_best() + 0.001:
		return true
	return plans != &"" and w.build.has_blueprint(plans) and not (_open_at_start["plans"] as Dictionary).has(plans)


## A row like the other tabs' but tighter, so more upgrades fit on screen.
func _upgrade_card(icon_key: String, title: String, desc: String, right: Control, extra: Control, title_extra: Control) -> void:
	var p := PanelContainer.new()
	var st := UITheme.card(Color("fffaf0"), Pal.UI_INK_SOFT, 10, 2, false)
	st.content_margin_top = 6
	st.content_margin_bottom = 6
	p.add_theme_stylebox_override("panel", st)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 12)
	p.add_child(h)
	var tr := TextureRect.new()
	tr.custom_minimum_size = Vector2(56, 56)
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	tr.texture = IconRenderer.get_icon(icon_key)
	tr.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(tr)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 0)
	var th := HBoxContainer.new()
	th.add_theme_constant_override("separation", 12)
	th.add_child(UITheme.label(title, 20, "bold"))
	if title_extra:
		title_extra.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		th.add_child(title_extra)
	v.add_child(th)
	var d := UITheme.label(desc, 15, "regular", Pal.UI_INK_SOFT)
	d.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(d)
	if extra:
		v.add_child(extra)
	h.add_child(v)
	h.add_child(_with_note(right))
	_content.add_child(p)


## One slim line for something fully upgraded or not open yet.
func _compact_upgrade_row(ud: UpgradeDef, icon: String, lvl: int, maxed: bool, why: String) -> void:
	var id: StringName = ud.id
	var w := hud.world
	var p := PanelContainer.new()
	var bg := Color("eaf5ea") if maxed else Color("f1ece4")
	p.add_theme_stylebox_override("panel", UITheme.card(bg, Pal.UI_GOOD if maxed else Pal.UI_INK_SOFT, 10, 2, false))
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 12)
	p.add_child(h)
	var tr := TextureRect.new()
	tr.custom_minimum_size = Vector2(40, 40)
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	tr.texture = IconRenderer.get_icon(icon)
	if not maxed:
		tr.modulate = Color(1, 1, 1, 0.5)
	h.add_child(tr)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 0)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 12)
	top.add_child(UITheme.label(ud.display_name, 19, "bold", Pal.UI_INK if maxed else Pal.UI_INK_SOFT))
	if ud.max_level > 1:
		var pp := _pips(lvl, ud.max_level, false)
		pp.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		top.add_child(pp)
	v.add_child(top)
	if maxed:
		v.add_child(_info_line("Now: %s" % ud.describe_level(lvl).to_lower(), Pal.UI_GOOD))
	else:
		v.add_child(_info_line("Locked. %s" % _gate_text(why, w), Pal.UI_BAD))
		v.add_child(_info_line("Next: %s" % ud.describe_level(lvl + 1).to_lower(), Pal.UI_INK_SOFT))
	h.add_child(v)
	var b := _gate_button("Fully upgraded" if maxed else _short_lock(why), func():
		if not maxed:
			Events.notify("%s: %s" % [ud.display_name, why], &"error"), -1.0, 17)
	b.set_meta(&"locked", true)
	b.set_meta(&"upgrade", id)
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(b)
	_content.add_child(p)


## A word or two for a button: "Day 6", "2.5★", or just "Locked".
func _short_lock(why: String) -> String:
	if why.begins_with("From day"):
		return why.replace("From day", "Day")
	if why.contains("★"):
		return why.replace("Needs ", "")
	return "Locked"


## The whole reason, with where you stand when it is about stars.
func _gate_text(why: String, w: GameWorld) -> String:
	if why.contains("★"):
		return "%s. Your best rating so far is %s." % [why, BuildManager.stars_text(snappedf(w.build.stars_best(), 0.1))]
	return why + "."


func _info_line(text: String, color: Color) -> Label:
	var l := UITheme.label(text, 16, "body", color)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l


## Level pips: one box per level, filled up to `level`.
func _pips(level: int, max_level: int, words := true) -> Control:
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
	var l := UITheme.label(("  level %d of %d" % [level, max_level]) if words else " %d/%d" % [level, max_level], 15, "regular", Pal.UI_INK_SOFT)
	h.add_child(l)
	return h


# -----------------------------------------------------------------------------
# Workshop: plans for machine parts, in branches (package U1)
# -----------------------------------------------------------------------------

## The branches of the plan tree, in the order they are drawn.
const WORKSHOP_BRANCHES := [
	["moving", "Moving", "Belts and arms that carry things from place to place."],
	["feeding", "Feeding", "Hoppers and dispensers that hand out food and dishes one at a time."],
	["deciding", "Deciding", "Filters, sorters and valves that choose what goes where."],
	["making", "Making", "Machines that chop, stir, scoop and put whole dishes together."],
	["serving", "Serving", "Boards, passes and belts that get dishes to guests and back."],
	["place", "Only here", "Parts that only this place has."],
]
const TILE_SIZE := Vector2(134, 86)

var _detail: PanelContainer
var _detail_icon: TextureRect
var _detail_title: Label
var _detail_tag: Label
var _detail_text: Label
var _detail_unlocks: Label
var _detail_needs: HFlowContainer
var _detail_state: Label
var _shown_plan: StringName = &""


## Built once with the card: the strip under the plan tree that says what a
## plan does, what it needs and what happens if you press it.
func _build_detail() -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", UITheme.card(Color("fffaf0"), Pal.UI_ACCENT, 12, 3, false))
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 12)
	p.add_child(h)
	_detail_icon = TextureRect.new()
	_detail_icon.custom_minimum_size = Vector2(76, 76)
	_detail_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_detail_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_detail_icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(_detail_icon)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 1)
	h.add_child(v)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 10)
	_detail_title = UITheme.label("", 21, "bold")
	_detail_tag = UITheme.label("", 15, "regular", Pal.UI_INK_SOFT)
	_detail_tag.size_flags_vertical = Control.SIZE_SHRINK_END
	top.add_child(_detail_title)
	top.add_child(_detail_tag)
	v.add_child(top)
	_detail_text = UITheme.label("", 16, "regular", Pal.UI_INK)
	_detail_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(_detail_text)
	_detail_unlocks = UITheme.label("", 15, "body", Pal.UI_ACCENT)
	_detail_unlocks.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(_detail_unlocks)
	_detail_needs = HFlowContainer.new()
	_detail_needs.add_theme_constant_override("h_separation", 10)
	v.add_child(_detail_needs)
	_detail_state = UITheme.label("", 16, "bold")
	v.add_child(_detail_state)
	p.visible = false
	return p


## What the strip says for `b`: its words, its parts, what it needs (green
## when you have it, red when you don't) and what pressing it will do.
func _show_plan(b: BlueprintDef) -> void:
	if _detail == null or hud == null or hud.world == null:
		return
	var w := hud.world
	_shown_plan = b.id
	_detail_icon.texture = IconRenderer.get_icon(b.icon_key())
	_detail_title.text = b.display_name
	var branch := _branch_name(b.branch)
	_detail_tag.text = "%s plans · %s" % [branch, price_text(b.price)]
	_detail_text.text = b.description
	_detail_unlocks.text = "Gives you: %s" % _unlock_names(b)
	var ups: Array[String] = []
	for u in Content.sorted_values(Content.upgrades):
		if (u as UpgradeDef).requires_blueprint == b.id and w.build.upgrade_offered(u):
			ups.push_back(u.display_name)
	if not ups.is_empty():
		_detail_unlocks.text += "   ·   Upgrades for it: %s" % ", ".join(ups)
	for c in _detail_needs.get_children():
		_detail_needs.remove_child(c)
		c.queue_free()
	var owned := w.build.has_blueprint(b.id)
	var needs: Array = _plan_needs(b)
	if not needs.is_empty():
		_detail_needs.add_child(UITheme.label("To buy:", 15, "body", Pal.UI_INK_SOFT))
	for n in needs:
		var l := UITheme.label(n["text"] if n["met"] else "Needs " + n["text"], 15, "body", Pal.UI_GOOD if n["met"] else Pal.UI_BAD)
		_detail_needs.add_child(l)
	_detail_needs.visible = not owned and not needs.is_empty()
	var why := w.build.blueprint_lock_reason(b)
	if owned:
		_detail_state.text = "You own these plans. Order the parts under Equipment."
		_detail_state.add_theme_color_override("font_color", Pal.UI_GOOD)
	elif why == "":
		var afford := w.economy.money >= b.price - 0.001
		_detail_state.text = "Press to buy for %s." % price_text(b.price) if afford else "Ready to buy for %s: you have %s." % [price_text(b.price), GameConst.money(w.economy.money)]
		_detail_state.add_theme_color_override("font_color", Pal.UI_ACCENT if afford else Pal.UI_WARN)
	else:
		_detail_state.text = "Locked. %s" % _gate_text(why, w)
		_detail_state.add_theme_color_override("font_color", Pal.UI_BAD)


## Each thing a plan waits for: {text, met}.
func _plan_needs(b: BlueprintDef) -> Array:
	var w := hud.world
	var out := []
	if b.unlock_day > 1:
		out.push_back({"text": "day %d" % b.unlock_day, "met": w.day.day >= b.unlock_day})
	if b.unlock_stars > 0.0:
		var met := w.build.stars_best() + 0.001 >= b.unlock_stars
		out.push_back({"text": "%s (best so far %s)" % [BuildManager.stars_text(b.unlock_stars), BuildManager.stars_text(snappedf(w.build.stars_best(), 0.1))] if not met else BuildManager.stars_text(b.unlock_stars), "met": met})
	for r in b.requires:
		var rb := Content.blueprint(r)
		out.push_back({"text": "%s plans" % (rb.display_name if rb else String(r)), "met": w.build.has_blueprint(r)})
	return out


func _branch_name(id: String) -> String:
	for br in WORKSHOP_BRANCHES:
		if br[0] == id:
			return br[1]
	return id.capitalize()


## The text of the strip, for tests.
func workshop_detail_text() -> String:
	var out: Array[String] = []
	if _detail:
		_collect_labels(_detail, out)
	return "\n".join(out)


func _collect_labels(n: Node, out: Array[String]) -> void:
	for c in n.get_children():
		if c is Label and (c as Label).is_visible_in_tree() and (c as Label).text != "":
			out.push_back((c as Label).text)
		_collect_labels(c, out)


## Every plan tile on screen.
func _plan_buttons() -> Array:
	return _all_buttons(_content).filter(func(b): return (b as Button).has_meta(&"plan"))


func card_panel() -> Control:
	return _card


## The plan tree: one row of tiles for each branch, left to right in the order
## to buy them, with an arrow where a tile needs the one before it. The strip
## under the tree tells the story of whichever tile is highlighted.
func _build_workshop() -> void:
	var w := hud.world
	var hint := UITheme.label("Buy the plans for a part once, then order as many as you like under Equipment. Highlight a plan to read about it; press it to buy.", 16, "regular", Pal.UI_INK_SOFT)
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
	_content.add_child(_next_up(plans))
	var tiles: Array[Button] = []
	var branches: Array = WORKSHOP_BRANCHES.duplicate()
	if plans.any(func(b): return not WORKSHOP_BRANCHES.any(func(x): return x[0] == b.branch)):
		branches.push_back(["", "More plans", "Plans that don't belong to a branch yet."])   # a branch added later still shows up
	for br in branches:
		var list: Array = plans.filter(func(b): return b.branch == br[0] or (br[0] == "" and not WORKSHOP_BRANCHES.any(func(x): return x[0] == b.branch)))
		if list.is_empty():
			continue
		list.sort_custom(func(x, y): return steps[x.id] < steps[y.id] or (steps[x.id] == steps[y.id] and (x.price < y.price or (x.price == y.price and String(x.id) < String(y.id)))))
		var own := 0
		for b in list:
			if w.build.has_blueprint(b.id):
				own += 1
		var sect := VBoxContainer.new()
		sect.add_theme_constant_override("separation", 4)
		var head := HBoxContainer.new()
		head.add_theme_constant_override("separation", 12)
		var title: String = br[1]
		var blurb: String = br[2]
		if br[0] == "place":
			title = "Only on %s" % (w.location.display_name if w.location else "this street")
			blurb = "Parts this place has and nowhere else."
		head.add_child(UITheme.heading(title, 22, Pal.UI_ACCENT))
		head.add_child(UITheme.label("%d of %d owned" % [own, list.size()], 15, "bold", Pal.UI_GOOD if own == list.size() else Pal.UI_INK_SOFT))
		var bl := UITheme.label(blurb, 15, "regular", Pal.UI_INK_SOFT)
		bl.size_flags_vertical = Control.SIZE_SHRINK_END
		head.add_child(bl)
		sect.add_child(head)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 0)
		sect.add_child(row)
		var prev: BlueprintDef = null
		for b in list:
			row.add_child(_chevron(prev != null and prev.id in b.requires))
			var tile := _plan_tile(b)
			row.add_child(tile)
			tiles.push_back(tile)
			prev = b
		_content.add_child(sect)
	# Focus starts on the first plan you can buy now (top to bottom), else the first you could.
	var focus_tile: Button = null
	for t in tiles:
		var tb := Content.blueprint(t.get_meta(&"plan"))
		if w.build.blueprint_lock_reason(tb) == "":
			if tb.price <= w.economy.money:
				focus_tile = t
				break
			if focus_tile == null:
				focus_tile = t
	_focus_pref = focus_tile
	if focus_tile:
		var fb: BlueprintDef = Content.blueprint(focus_tile.get_meta(&"plan"))
		_show_plan(fb)


## The little arrow between two tiles when the second needs the first.
func _chevron(linked: bool) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(18, TILE_SIZE.y)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if linked:
		c.draw.connect(func():
			var y := c.size.y * 0.5
			c.draw_colored_polygon(PackedVector2Array([Vector2(4, y - 9), Vector2(15, y), Vector2(4, y + 9)]), Pal.UI_ACCENT))
	return c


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


## What to buy next, and what to aim for.
func _next_up(plans: Array) -> Control:
	var w := hud.world
	var box := PanelContainer.new()
	box.add_theme_stylebox_override("panel", UITheme.card(Color("e6f2ef"), Pal.UI_ACCENT, 12, 3, false))
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 2)
	box.add_child(v)
	var open: Array = plans.filter(func(b): return w.build.blueprint_lock_reason(b) == "")
	var waiting: Array = plans.filter(func(b): return not w.build.has_blueprint(b.id) and w.build.blueprint_lock_reason(b) != "")
	var lines: Array[String] = []
	if not open.is_empty():
		open.sort_custom(func(a, b): return a.price < b.price)
		var o: BlueprintDef = open[0]
		var afford: Array = open.filter(func(b): return b.price <= w.economy.money)
		if afford.is_empty():
			lines.push_back("Next up: the %s plans, %s. They give you %s." % [o.display_name, price_text(o.price), _unlock_names(o)])
		else:
			afford.sort_custom(func(a, b): return a.price > b.price)
			var a: BlueprintDef = afford[0]
			lines.push_back("Next up: the %s plans, %s. They give you %s." % [a.display_name, price_text(a.price), _unlock_names(a)])
	if not waiting.is_empty():
		waiting.sort_custom(func(a, b): return a.unlock_stars < b.unlock_stars or (a.unlock_stars == b.unlock_stars and a.price < b.price))
		var g: BlueprintDef = waiting[0]
		lines.push_back("Aim for: the %s plans. %s" % [g.display_name, _gate_text(w.build.blueprint_lock_reason(g), w)])
	if lines.is_empty():
		lines.push_back("You own every plan sold here. More parts come with bigger kitchens and new places.")
	for l in lines:
		var lb := UITheme.label(l, 17 if l == lines[0] else 16, "bold" if l == lines[0] else "regular", Pal.UI_INK)
		lb.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		v.add_child(lb)
	return box


func _unlock_names(b: BlueprintDef) -> String:
	var names: Array[String] = []
	for fid in b.unlocks:
		var fd := Content.fixture(fid)
		if fd:
			names.push_back(fd.display_name)
	return ", ".join(names) if not names.is_empty() else "nothing yet"


## One plan on the tree: its picture, name and what is stopping you (or the
## price). Always focusable; locked tiles explain themselves when pressed.
func _plan_tile(b: BlueprintDef) -> Button:
	var w := hud.world
	var owned := w.build.has_blueprint(b.id)
	var why := w.build.blueprint_lock_reason(b)
	var open := not owned and why == ""
	var bg := Color("eaf5ea") if owned else (Color("fffaf0") if open else Color("f1ece4"))
	var border := Pal.UI_GOOD if owned else (Pal.UI_ACCENT if open else Pal.UI_INK_SOFT)
	var btn := Button.new()
	btn.custom_minimum_size = TILE_SIZE
	btn.clip_text = true
	btn.set_meta(&"plan", b.id)
	btn.name = "plan_%s" % b.id
	var normal := UITheme.card(bg, border, 10, 3 if open else 2, false)
	var hover := UITheme.card(bg.lightened(0.35), border, 10, 3, false)
	var focus := UITheme.card(Color("fff2cf"), Pal.UI_ACCENT, 10, 5)
	for s in [normal, hover, focus]:
		s.content_margin_left = 6
		s.content_margin_right = 6
		s.content_margin_top = 4
		s.content_margin_bottom = 4
	btn.add_theme_stylebox_override("normal", normal)
	btn.add_theme_stylebox_override("hover", hover)
	btn.add_theme_stylebox_override("pressed", hover)
	btn.add_theme_stylebox_override("focus", focus)
	btn.add_theme_stylebox_override("disabled", normal)
	var v := VBoxContainer.new()
	v.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	v.offset_left = 6
	v.offset_right = -6
	v.offset_top = 4
	v.offset_bottom = -4
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_theme_constant_override("separation", 0)
	btn.add_child(v)
	var top := HBoxContainer.new()
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_theme_constant_override("separation", 4)
	v.add_child(top)
	var tr := TextureRect.new()
	tr.custom_minimum_size = Vector2(34, 34)
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tr.texture = IconRenderer.get_icon(b.icon_key())
	tr.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	if not owned and not open:
		tr.modulate = Color(1, 1, 1, 0.5)
	top.add_child(tr)
	var nl := UITheme.label(b.display_name, 14, "bold", Pal.UI_INK if (owned or open) else Pal.UI_INK_SOFT)
	nl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	nl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	nl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	nl.clip_text = false
	nl.max_lines_visible = 2
	top.add_child(nl)
	var state := "Owned" if owned else (price_text(b.price) if open else _tile_reason(b, why))
	var color := Pal.UI_GOOD if owned else (Pal.UI_ACCENT if open else Pal.UI_BAD)
	var sl := UITheme.label(state, 14, "bold", color)
	sl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sl.max_lines_visible = 2
	v.add_child(sl)
	if open:
		_style_cost(btn, b.price)
	var id: StringName = b.id
	btn.pressed.connect(func():
		_show_plan(Content.blueprint(id))
		if hud.world.build.has_blueprint(id):
			return
		var lock := hud.world.build.blueprint_lock_reason(Content.blueprint(id))
		if lock != "":
			Audio.play_ui(&"error")
			Events.notify("%s: %s" % [Content.blueprint(id).display_name, lock], &"error")
		else:
			Net.request("buy_blueprint", [String(id)]))
	btn.focus_entered.connect(func():
		_show_plan(Content.blueprint(id))
		Audio.play_ui(&"ui_move", -6.0))
	btn.mouse_entered.connect(func(): _show_plan(Content.blueprint(id)))
	return btn


## What stops a tile, in a word or two.
func _tile_reason(b: BlueprintDef, why: String) -> String:
	var w := hud.world
	if b.unlock_day > w.day.day:
		return "Day %d" % b.unlock_day
	if b.unlock_stars > w.build.stars_best() + 0.001:
		return BuildManager.stars_text(b.unlock_stars)
	for r in b.requires:
		if not w.build.has_blueprint(r):
			var rb := Content.blueprint(r)
			return "Needs " + (rb.display_name if rb else String(r))
	return why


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
		var b := _buy_button("Build", w.build.expansion_price(e), func():   # hook: U1
			Net.request("buy_expansion", [String(id)])
			_refresh_later_tab("expansions"), calm)
		if e.unlock_day > w.day.day:
			b.text = "Day %d" % e.unlock_day
			b.set_meta(&"locked", true)
			b.disabled = true
		elif e.unlock_stars > w.build.stars_best() + 0.001:  # hook: L1, U1
			b.text = "Needs %s" % BuildManager.stars_text(e.unlock_stars)  # hook: L1
			b.set_meta(&"locked", true)  # hook: L1
			b.disabled = true  # hook: L1
		elif not calm:
			b.text = "After closing"
			b.set_meta(&"locked", true)
		var why := ""
		if e.unlock_day > w.day.day:
			why = "Opens on day %d (today is day %d)." % [e.unlock_day, w.day.day]
		elif e.unlock_stars > w.build.stars_best() + 0.001:
			why = "Needs a best rating of %s. Your best so far is %s." % [BuildManager.stars_text(e.unlock_stars), BuildManager.stars_text(snappedf(w.build.stars_best(), 0.1))]
		elif not calm:
			why = "Building work waits until the doors are closed."
		_row("model:for_sale_sign", e.display_name, e.description, b, _lock_line(why) if why != "" else null)
