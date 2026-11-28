extends Node
## Headless test of menus (package C1, docs/dev/MENUS.md): every dish of the
## Diner and the Coffee Shop made from raw supplies with the real
## interactions and served to a guest who ordered it; learning dishes and
## choosing the menu; the menu cap; menu_appeal and guest numbers; the
## dessert round end to end (order, serve, pay, and giving up on dessert);
## the machine rules on the new appliances; plating from data; save/load of
## the cookbook and an old save without one.
## Run: tools/dev/gd.sh test menu_test

var failures := 0
var checks := 0
var main: Node
var w: GameWorld
var p: PlayerCharacter
var _log: Array[String] = []
var _placed := {}

const DINER_DISHES := [&"burger", &"fries", &"salad", &"coffee", &"tomato_soup", &"club_sandwich", &"waffles", &"sundae", &"apple_pie", &"milkshake"]
const CAFE_DISHES := [&"coffee", &"latte", &"croissant", &"muffin", &"hot_chocolate", &"smoothie", &"bagel", &"parfait", &"cheesecake", &"affogato"]


func _ready() -> void:
	Saves.active_slot = "menu_test"
	Saves.delete()
	Engine.time_scale = 4.0
	seed(20261128)
	main = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await get_tree().process_frame
	await t_data()
	await t_cookbook()
	await t_every_dish(&"diner", DINER_DISHES)
	await t_every_dish(&"coffee_shop", CAFE_DISHES)
	await t_dessert_round()
	await t_machines()
	await t_saves()
	print("")
	print("==== %d checks, %d failures ====" % [checks, failures])
	for l in _log:
		print(l)
	Saves.delete()
	Engine.time_scale = 1.0
	get_tree().quit(1 if failures > 0 else 0)


# -----------------------------------------------------------------------------
# Helpers
# -----------------------------------------------------------------------------

func check(cond: bool, msg: String) -> void:
	checks += 1
	if cond:
		print("  ok   ", msg)
	else:
		failures += 1
		print("  FAIL ", msg)
		_log.push_back("FAIL: [%s] %s" % [w.format.id if w and w.format else "?", msg])


func wait(sec: float) -> void:
	await get_tree().create_timer(sec).timeout


## Waits (game time) until `cond` is true, up to `max_s`. Returns cond().
func until(cond: Callable, max_s: float) -> bool:
	var t := 0.0
	while not cond.call() and t < max_s:
		await wait(0.2)
		t += 0.2
	return cond.call()


func fixture(def_id: StringName, i := 0) -> Fixture:
	var arr := w.grid.fixtures_of(def_id)
	arr.sort_custom(func(a, b): return a.cell.x < b.cell.x or (a.cell.x == b.cell.x and a.cell.y < b.cell.y))
	return arr[i] if i < arr.size() else null


func approach(t: Node3D) -> void:
	var front := Vector3(0, 0, 1)
	if t is Fixture:
		front = (t as Fixture).front_vec()
	p.global_position = t.global_position + front * 0.85
	p.global_position.y = 0
	var to := t.global_position - p.global_position
	p.rotation.y = atan2(to.x, to.z)
	p.facing = Vector3(sin(p.rotation.y), 0, cos(p.rotation.y))


func grab(t: Node3D) -> bool:
	approach(t)
	return w.interaction._perform(t, p, GameConst.Verb.GRAB, 0.0)


func query(t: Node3D, verb := GameConst.Verb.GRAB) -> Dictionary:
	approach(t)
	return w.interaction._query(t, p, verb)


## USE, held for `hold` seconds (in one go, as one long press).
func use(t: Node3D, hold := 0.0) -> bool:
	approach(t)
	if hold <= 0.0:
		return w.interaction._perform(t, p, GameConst.Verb.USE, 0.0)
	var ok := false
	var tt := 0.0
	while tt < hold:
		ok = w.interaction._perform(t, p, GameConst.Verb.USE, 1.0 / 60.0) or ok
		tt += 1.0 / 60.0
	return ok


## USE held across real physics frames (the machine keeps ticking).
func use_frames(t: Node3D, seconds: float) -> void:
	approach(t)
	var tt := 0.0
	while tt < seconds:
		w.interaction._perform(t, p, GameConst.Verb.USE, get_physics_process_delta_time())
		await get_tree().physics_frame
		tt += get_physics_process_delta_time()


func free_counter() -> Fixture:
	for f in w.grid.fixtures_of(&"counter"):
		if f.primary_slot() and f.primary_slot().item == null:
			return f
	# Out of worktops: lay another one.
	return place(&"counter", true)


## Puts a fresh `id` on a free counter and returns that counter.
func stage(id: StringName) -> Fixture:
	var c := free_counter()
	w.spawn_item(id, {}, {"slot": [c.net_id, 0]})
	return c


func put_down() -> void:
	if p.held():
		grab(free_counter())


func held_dish() -> DishItem:
	return p.held() as DishItem


func take_plate() -> DishItem:
	put_down()
	grab(fixture(&"plate_rack"))
	return held_dish()


func take_cup() -> DishItem:
	put_down()
	grab(fixture(&"mug_rack"))
	return held_dish()


func hold_new(id: StringName) -> Item:
	put_down()
	var it := w.spawn_item(id)
	p.hold(it)
	return it


## A fixture of `def_id` in the kitchen (placed next to the grill / oven
## the first time).
func place(def_id: StringName, fresh := false) -> Fixture:
	if not fresh and _placed.has(def_id) and is_instance_valid(_placed[def_id]):
		return _placed[def_id]
	if not fresh and not w.grid.fixtures_of(def_id).is_empty():
		return fixture(def_id)
	var fd := Content.fixture(def_id)
	var anchor := fixture(&"plate_rack").cell
	var c := w.build.nearest_free(anchor + Vector2i(0, 2), fd, null)
	var f := w.spawn_fixture(def_id, c, 0)
	_placed[def_id] = f
	return f


## Chops `raw` on a cutting board; the chopped food ends up on a counter.
func chop(raw: StringName) -> Fixture:
	var board := fixture(&"cutting_board")
	if board == null:
		board = place(&"cutting_board")
	hold_new(raw)
	use(board)
	var it := board.primary_slot().item as FoodItem
	use(board, (it.def.chop_work if it else 1.5) + 0.1)
	grab(board)
	var c := free_counter()
	grab(c)
	return c


func perfect_ck(id: StringName) -> float:
	var pr := Content.item(id).cook_profile
	return (pr.stage_ends[pr.perfect_stage - 1] + pr.stage_ends[pr.perfect_stage]) * 0.5


func _start(fid: StringName) -> void:
	print("[%s]" % fid)
	_placed.clear()
	main.start_offline(false, {"format": String(fid)})
	await wait(0.6)
	w = GameWorld.current
	p = w.players()[0]
	w.day.auto_open = false


## Learns and switches on every dish in this restaurant's cookbook (a test
## shortcut: room for all of them, day 3, two stars and the money).
func _everything_on() -> void:
	w.format.menu_cap = 12
	w.day.day = 3
	w.economy.change_reputation(2.0 - w.economy.reputation)
	w.economy.earn(5000.0, "test")
	for id in w.format.cookbook:
		w.orders.learn(id)
		w.orders.set_on_menu(id, true)


## Opens for service with no guests but ours, patient ones.
func _open_quiet() -> void:
	w.debug_command("start_service", [])
	await wait(0.3)
	w.customers.schedule.clear()
	w.customers.clear_all()
	w.stats.set_source(&"test:patient", {&"patience": {"mul": 20.0}})


## Clears dirty dishes and crumbs off every table so guests can sit.
func _tidy_tables() -> void:
	for t in w.grid.all_fixtures():
		var st := t.get_component("SeatingTable") as SeatingTable
		if st == null or w.customers.group_at_table(t) != null:
			continue
		for s in t.slots:
			if s.item:
				w.despawn(s.item)
		st.messy = false


## A seated guest (one person) ready to order.
func guest(arch := &"regular_folks", size := 1) -> CustomerGroup:
	_tidy_tables()
	w.day.elapsed = minf(w.day.elapsed, 20.0)
	var g := w.customers.spawn_group(Content.archetype(arch), true, Vector2i(-99999, 0), size)
	await until(func(): return g.state == CustomerGroup.State.READY, 60.0)
	return g


## The guest orders `dish` (today's menu narrowed to it while they choose,
## so the real ordering code picks it). Desserts are ordered in the dessert
## round.
func order(g: CustomerGroup, dish: StringName) -> Dictionary:
	var keep := RecipeManager.menu.duplicate()
	RecipeManager.menu = [dish] as Array[StringName]
	if Content.recipe(dish).is_dessert():
		g.meal_round = 2
		g._dessert_for.assign(g.members)
	var table: Fixture = g.members[0].seat_table
	use(table)
	RecipeManager.menu = keep
	var m := g.members[0]
	return m.orders.back() if not m.orders.is_empty() else {}


# -----------------------------------------------------------------------------
# Data
# -----------------------------------------------------------------------------

func t_data() -> void:
	print("[data]")
	for fid in [&"diner", &"coffee_shop"]:
		var f: RestaurantFormatDef = Content.formats[fid]
		var all := f.menu + f.cookbook
		check(all.size() >= 10, "%s has %d dishes" % [fid, all.size()])
		var desserts := 0
		var starters := 0
		for id in all:
			var r := Content.recipe(id)
			check(r != null, "%s: %s exists" % [fid, id])
			if r == null:
				continue
			desserts += 1 if r.course == "dessert" else 0
			starters += 1 if r.course == "starter" else 0
			if f.cookbook.has(id):
				check(r.learn_price > 0.0 and not r.prep_steps.is_empty(), "%s costs %s to learn and has steps" % [id, GameConst.money(r.learn_price)])
			for c in r.required + r.optional:
				check(Content.item(c) != null, "%s: ingredient %s exists" % [id, c])
			for fx in r.needs:
				check(Content.fixture(fx) != null, "%s: appliance %s exists" % [id, fx])
		check(desserts >= 2 and starters >= 2, "%s: %d desserts, %d starters" % [fid, desserts, starters])
		# Every raw ingredient of every dish can be bought here.
		var sold := []
		for s in Content.supplies_for(f):
			sold.push_back(s.item_id)
		var missing := []
		for id in all:
			var r2 := Content.recipe(id)
			for c in r2.required + r2.optional:
				for b in Content.base_ingredients(c):
					var raw := b
					var batch := Content.item(raw)
					var parts: Array = batch.ingredients() if batch and not batch.ingredients().is_empty() else [raw]
					for part in parts:
						var base := Content.base_ingredient(part)
						if not sold.has(base) and not missing.has(base):
							missing.push_back(base)
		check(missing.is_empty(), "%s: the supplier sells everything the cookbook needs %s" % [fid, missing])
	# Every new food has a model, every new appliance a scene and a model.
	for id in Content.items:
		var d: ItemDef = Content.items[id]
		var b := MeshBuilder.new()
		if d.model != &"" and d.item_class == "food":
			check(ModelsFood.build(d.model, b) or ModelsKitchen.build(d.model, b) or ModelsProps.build(d.model, b), "a model for %s (%s)" % [id, d.model])
	for fid in [&"soup_pot", &"milk_pan", &"blender", &"ice_cream_freezer", &"dessert_stand", &"toaster", &"waffle_iron"]:
		var fd := Content.fixture(fid)
		check(fd != null and fd.scene != null and ModelsMenuKit.build(fd.model, MeshBuilder.new()), "appliance %s with a scene and a model" % fid)
	# Plating comes from data: the styles still pick what they always did.
	var burger := [{"id": &"bun"}, {"id": &"patty"}, {"id": &"tomato_sliced"}]
	check(DishPlating.style_of(burger) == &"burger", "a bun makes a burger stack")
	check(DishPlating.style_of([{"id": &"dough"}, {"id": &"sauce"}]) == &"pizza", "dough makes a pizza")
	check(DishPlating.style_of([{"id": &"lettuce_chopped"}]) == &"salad", "lettuce alone is a salad")
	check(DishPlating.style_of([{"id": &"croissant"}, {"id": &"jam"}]) == &"ring", "a croissant and jam sit side by side")
	var root := Node3D.new()
	var parts2: Array[Node3D] = []
	DishPlating.lay_out(burger, root, parts2)
	var ys := {}
	for n in root.get_children():
		ys[String(n.name)] = n.position.y
	check(absf(float(ys.get("bun_bottom", -1)) - 0.03) < 0.001 and absf(float(ys.get("patty", -1)) - 0.075) < 0.001 and absf(float(ys.get("tomato_sliced", -1)) - 0.125) < 0.001 and absf(float(ys.get("bun_top", -1)) - 0.155) < 0.001,
		"the burger stacks exactly as before: bun 0.03, patty 0.075, tomato 0.125, top 0.155 (%s)" % ys)
	root.free()
	check(DishPlating.vessel_key([{"id": &"milkshake"}]) == &"shake_glass" and DishPlating.vessel_key([{"id": &"beer", "ck": 0.8}]) == &"beer_pint", "drinks with their own glass")
	# Layered dishes go together in order only.
	var club := Content.recipe(&"club_sandwich")
	check(club.is_partial([&"bread", &"cheese"]) and not club.is_partial([&"bread", &"lettuce_chopped"]), "a club sandwich only stacks in order")
	check(club.is_satisfied_by([&"bread", &"cheese", &"tomato_sliced", &"lettuce_chopped", &"bread"]) and not club.is_satisfied_by([&"bread", &"cheese", &"tomato_sliced", &"lettuce_chopped"]), "and needs both slices of toast")


# -----------------------------------------------------------------------------
# The cookbook: learning, choosing, the cap, appeal
# -----------------------------------------------------------------------------

func t_cookbook() -> void:
	await _start(&"diner")
	print("[cookbook]")
	var om := w.orders
	check(om.active == w.format.menu, "a new diner opens with its starter menu %s" % [om.active])
	check(RecipeManager.menu == w.format.menu, "and guests order from it")
	check(om.learned.is_empty(), "nothing learned yet")
	var appeal0 := w.stats.mul(&"menu_appeal")
	check(is_equal_approx(appeal0, 1.0), "menu_appeal starts at 1.0")
	# Guest counts are whole numbers and scale with crew size, so one dish's
	# +6% shows on some days and rounds away on others: compare a range.
	var groups0 := []
	for d in range(1, 15):
		groups0.push_back(w.customers.expected_groups(d, 3.0))
	# Gates: day, stars, money.
	check(om.learn_lock_reason(&"club_sandwich").begins_with("From day"), "the club sandwich waits for day 2 (%s)" % om.learn_lock_reason(&"club_sandwich"))
	check(om.learn_lock_reason(&"waffles").begins_with("Needs"), "waffles need stars (%s)" % om.learn_lock_reason(&"waffles"))
	w.economy.charge(w.economy.money - 10.0, "test")
	check(not om.learn(&"tomato_soup") and om.learn_lock_reason(&"tomato_soup") == "Not enough money", "can't learn soup with $10")
	check(om.learn_lock_reason(&"pizza") == "Not in this cookbook", "a diner can't learn pizza")
	w.economy.earn(2000.0, "test")
	var money := w.economy.money
	Net.request("learn_dish", ["tomato_soup"])
	check(om.learned.has(&"tomato_soup") and absf(w.economy.money - (money - 60.0)) < 0.01, "learned tomato soup for $60")
	check(om.is_active(&"tomato_soup") and RecipeManager.menu.has(&"tomato_soup"), "it goes straight on the menu")
	check(w.stats.mul(&"menu_appeal") > appeal0 + 0.05 and w.stats.mul(&"menu_spend") > 1.02, "one more dish: more appeal (%.2f) and spend (%.2f)" % [w.stats.mul(&"menu_appeal"), w.stats.mul(&"menu_spend")])
	var groups1 := []
	var more := 0
	var fewer := 0
	for d in range(1, 15):
		var g := w.customers.expected_groups(d, 3.0)
		groups1.push_back(g)
		more += int(g > groups0[d - 1])
		fewer += int(g < groups0[d - 1])
	check(more > 0 and fewer == 0, "and more guests are expected over days 1-14 (%s -> %s)" % [groups0, groups1])
	Net.request("menu_dish", ["tomato_soup", false])
	check(not om.is_active(&"tomato_soup") and om.learned.has(&"tomato_soup"), "taken off the menu, still learned")
	check(is_equal_approx(w.stats.mul(&"menu_appeal"), 1.0) and w.customers.expected_groups(5, 3.0) == groups0[4], "appeal back to normal")
	check(not om.set_on_menu(&"burger", false), "starters stay on the menu")
	check(not om.set_on_menu(&"sundae", true), "can't serve a dish before learning it")
	Net.request("menu_dish", ["tomato_soup", true])
	# The cap: 8 dishes.
	w.day.day = 3
	w.economy.change_reputation(2.0 - w.economy.reputation)
	for id in [&"club_sandwich", &"waffles", &"sundae", &"apple_pie"]:
		om.learn(id)
	check(om.active.size() == 8, "four starters and four learned dishes fill the menu (%d)" % om.active.size())
	check(om.learn(&"milkshake") and not om.is_active(&"milkshake"), "a dish learned with the menu full rests in the cookbook")
	check(om.menu_lock_reason(&"milkshake", true).begins_with("The menu is full"), "the menu is full: %s" % om.menu_lock_reason(&"milkshake", true))
	check(om.set_on_menu(&"waffles", false) and om.set_on_menu(&"milkshake", true), "swap waffles for milkshakes")
	check(is_equal_approx(w.stats.mul(&"menu_appeal"), 1.0 + 4 * OrderManager.APPEAL_PER_DISH), "four extra dishes: appeal %.2f" % w.stats.mul(&"menu_appeal"))
	check(Content.menu_for(w.format, 3).size() == 8 and Content.menu_ingredients(w.format).has(&"fudge") and Content.menu_ingredients(w.format).has(&"ice_cream_tub"), "the menu board knows the new dishes (fudge, ice cream) %s" % [Content.menu_ingredients(w.format)])
	# Courses: guests order mains and starters, never dessert in the first round.
	var got := {}
	for i in 400:
		for o in w.customers.choose_orders(Content.archetype(w.format.archetypes[i % w.format.archetypes.size()]), false)["orders"]:
			got[o["recipe"]] = true
	check(not got.has(&"sundae") and not got.has(&"apple_pie"), "no dessert in the first round %s" % [got.keys()])
	check(got.has(&"tomato_soup") and got.has(&"club_sandwich") and got.has(&"milkshake"), "the new starters, mains and drinks are ordered")
	var o := w.customers.choose_dessert(Content.archetype(&"family"))
	check(not o.is_empty() and Content.recipe(o["recipe"]).is_dessert() and int(o["round"]) == 2, "dessert orders come in round two (%s)" % o.get("recipe", ""))
	# No changes once the doors are open.
	w.debug_command("start_service", [])
	await wait(0.2)
	check(not om.set_on_menu(&"milkshake", false) and om.menu_lock_reason(&"milkshake", false) == "Change the menu before opening", "the menu is fixed during service")
	# The Menu tab draws it all.
	w.hud.catalog.open_for(p, "menu")
	await wait(0.2)
	var text := _texts(w.hud.catalog._content)
	check(text.contains("Your menu: 8 of 8 dishes") and text.contains("Learned, not on the menu") and text.contains("Waffles"), "the Menu tab lists the menu and the cookbook")
	w.hud.catalog.close()


func _texts(n: Node) -> String:
	var out := ""
	if n is Label:
		out += (n as Label).text + "\n"
	elif n is Button:
		out += (n as Button).text + "\n"
	for c in n.get_children():
		out += _texts(c)
	return out


# -----------------------------------------------------------------------------
# Every dish, from raw supplies, served to a guest who ordered it
# -----------------------------------------------------------------------------

func t_every_dish(fid: StringName, dishes: Array) -> void:
	await _start(fid)
	_everything_on()
	w.format.dessert_chance = {"*": 0.0}   # one round each here; desserts are tested below
	await _open_quiet()
	for dish in dishes:
		await _one_dish(dish)
	w.format.menu_cap = 8
	w.stats.clear_source(&"test:patient")


func _one_dish(dish: StringName) -> void:
	print("  -- %s" % dish)
	put_down()
	var g := await guest()
	if g.state != CustomerGroup.State.READY:
		check(false, "a guest sat down for %s" % dish)
		return
	var o := order(g, dish)
	check(not o.is_empty() and o["recipe"] == dish, "the guest ordered %s %s" % [dish, o.get("extras", [])])
	if o.is_empty():
		return
	var ticket := false
	for t in w.orders.tickets:
		if StringName(t["recipe"]) == dish:
			ticket = true
	check(ticket, "a ticket for %s" % dish)
	var d: DishItem = await _make(dish, o.get("extras", []))
	check(d != null and d.recipe() != null and d.recipe().id == dish, "made %s (%s)" % [dish, d.display_name() if d else "nothing"])
	if d == null:
		return
	check(d.quality() >= 0.9, "%s is good (%.2f)" % [dish, d.quality()])
	check(RecipeManager.is_exact(o, d), "exactly as ordered")
	if p.held() != d:
		put_down()
		p.hold(d.slot.take() if d.slot else d)
	var rev := g.revenue
	var ok := grab(g.members[0].seat_table)
	check(ok and o.get("served", false) and g.revenue > rev, "served %s: %s" % [dish, GameConst.money(g.revenue)])


func _make(dish: StringName, ex: Array) -> DishItem:
	match dish:
		&"burger": return await make_burger(ex)
		&"fries": return await make_fries(ex)
		&"salad": return await make_salad(ex)
		&"coffee": return await make_coffee(ex)
		&"tomato_soup": return await make_tomato_soup(ex)
		&"club_sandwich": return await make_club_sandwich(ex)
		&"waffles": return await make_waffles(ex)
		&"sundae": return await make_sundae(ex)
		&"apple_pie": return await make_apple_pie(ex)
		&"milkshake": return await make_milkshake(ex)
		&"latte": return await make_latte(ex)
		&"croissant": return await make_croissant(ex)
		&"muffin": return await make_muffin(ex)
		&"hot_chocolate": return await make_hot_chocolate(ex)
		&"smoothie": return await make_smoothie(ex)
		&"bagel": return await make_bagel(ex)
		&"parfait": return await make_parfait(ex)
		&"cheesecake": return await make_cheesecake(ex)
		&"affogato": return await make_affogato(ex)
	return null


# --- Diner ---------------------------------------------------------------------

func make_burger(extras: Array) -> DishItem:
	hold_new(&"patty")
	var grill := fixture(&"grill")
	grab(grill)
	await until(func(): return (grill.primary_slot().item as FoodItem).stage() == 2, 15.0)
	var bun := stage(&"bun")
	var plate := take_plate()
	grab(bun)
	grab(grill)
	for e in extras:
		var raw := &"lettuce" if e == &"lettuce_chopped" else &"tomato"
		put_down()
		var c := chop(raw)
		p.hold(plate.slot.take())
		grab(c)
	return plate


func make_fries(_extras: Array) -> DishItem:
	var c := chop(&"potato")
	grab(c)
	var fryer := fixture(&"fryer")
	grab(fryer)
	await until(func(): return (fryer.primary_slot().item as FoodItem).stage() == 2, 15.0)
	take_plate()
	grab(fryer)
	return held_dish()


func make_salad(_extras: Array) -> DishItem:
	var a := chop(&"lettuce")
	var b := chop(&"tomato")
	take_plate()
	grab(a)
	grab(b)
	return held_dish()


func make_coffee(_extras: Array) -> DishItem:
	var mug := take_cup()
	var cm := fixture(&"coffee_machine")
	grab(cm)
	await until(func(): return mug.content_ids().has(&"coffee") and mug.quality() >= 0.95, 10.0)
	grab(cm)
	return mug


## Two tomatoes and a milk in the soup pot; it heats; ladle a bowl.
func make_tomato_soup(_extras: Array) -> DishItem:
	var pot := place(&"soup_pot")
	var sp := pot.get_component("SimmerPot") as SimmerPot
	for id in [&"tomato", &"tomato", &"milk"]:
		hold_new(id)
		check(query(pot).get("label", "").begins_with("Add"), "the pot takes %s" % id)
		grab(pot)
	var b := sp.batch()
	check(b != null and b.def_id == &"soup_pot" and b.portions_left() == 4, "a pot of four soups")
	await until(func(): return sp.batch().stage() == 2, 12.0)
	var plate := take_plate()
	check(query(pot).get("label", "") == "Ladle tomato soup", "ladle it (%s)" % query(pot).get("label", ""))
	grab(pot)
	check(sp.batch() and sp.batch().portions_left() == 3, "three bowls left")
	return plate


## Toast two slices, chop, then stack in order.
func make_club_sandwich(_extras: Array) -> DishItem:
	var toaster := place(&"toaster")
	var tc := toaster.get_component("Toaster") as Toaster
	for i in 2:
		hold_new(&"bread")
		grab(toaster)
	use(toaster)
	check(tc.down, "the lever is down")
	await until(func(): return not tc.down, 12.0)
	var toasts := tc._loaded()
	check(not tc.down and toasts.size() == 2 and toasts[0].stage() == 2, "it popped up golden by itself")
	var tom := chop(&"tomato")
	var let := chop(&"lettuce")
	var cheese := stage(&"cheese")
	var plate := take_plate()
	grab(toaster)
	check(plate.content_ids() == [&"bread"], "first slice of toast down")
	check(not plate.can_receive(let.primary_slot().item), "lettuce can't go on before the cheese and tomato")
	grab(cheese)
	grab(tom)
	grab(let)
	grab(toaster)
	return plate


## Batter in the iron, flip it at the beep, take it out golden.
func make_waffles(extras: Array) -> DishItem:
	var iron := place(&"waffle_iron")
	var wi := iron.get_component("WaffleIron") as WaffleIron
	hold_new(&"waffle_batter")
	grab(iron)
	check(wi.waffle() != null, "the batter is in")
	check(query(iron, GameConst.Verb.USE).get("blocked", false), "too early to flip")
	await until(func(): return wi.waffle().stage() == 1, 10.0)
	check(query(iron, GameConst.Verb.USE).get("label", "") == "Flip!", "it beeps: flip!")
	use(iron)
	check(wi.flipped, "flipped")
	await until(func(): return wi.waffle().stage() == wi.waffle().def.cook_profile.perfect_stage, 10.0)
	take_plate()
	grab(iron)
	for e in extras:
		grab(stage(e))
	return held_dish()


func _freezer_loaded() -> Fixture:
	var fz := place(&"ice_cream_freezer")
	var ic := fz.get_component("IceCreamFreezer") as IceCreamFreezer
	if ic.tub() == null or ic.tub().portions_left() < 2:
		if ic.tub():
			w.despawn(ic.tub())
		hold_new(&"ice_cream_tub")
		grab(fz)
	return fz


## A scoop onto a plate (hold USE), then fudge.
func make_sundae(_extras: Array) -> DishItem:
	var fz := _freezer_loaded()
	var fudge := stage(&"fudge")
	var plate := take_plate()
	check(query(fz, GameConst.Verb.USE).get("hold", false), "scooping is a hold")
	use(fz, 0.8)
	check(plate.content_ids().has(&"ice_cream"), "a scoop on the plate")
	grab(fudge)
	return plate


## Slice apples, fill a shell, bake it whole, cut six slices, plate one.
func make_apple_pie(extras: Array) -> DishItem:
	var oven := place(&"oven")
	var stand := place(&"dessert_stand")
	var a1 := chop(&"apple")
	var a2 := chop(&"apple")
	var shell := stage(&"pie_shell")
	grab(a1)
	grab(shell)
	check((shell.primary_slot().item as FoodItem).filled.size() == 1, "half filled")
	grab(a2)
	grab(shell)
	await get_tree().process_frame
	var pie := shell.primary_slot().item as FoodItem
	check(pie != null and pie.def_id == &"apple_pie", "the shell became an unbaked apple pie")
	grab(shell)
	check(query(stand).get("blocked", false), "the stand wants it baked first")
	grab(oven)
	await until(func(): return pie.stage() == 1, 15.0)
	grab(oven)
	check(p.held() == pie, "took the golden pie out")
	grab(stand)
	var ds := stand.get_component("DessertStand") as DessertStand
	check(ds.cake() == pie and pie.needs_cutting(), "the whole pie is on the stand")
	use(stand, pie.def.cut_work + 0.1)
	check(not pie.needs_cutting() and pie.portions_left() == 6, "cut into six")
	var plate := take_plate()
	grab(stand)
	check(pie.portions_left() == 5, "five slices left")
	if extras.has(&"ice_cream"):
		use(_freezer_loaded(), 0.8)
	return plate


## Scoop into the blender, add milk, hold the lid while it blends, pour.
func make_milkshake(_extras: Array) -> DishItem:
	var fz := _freezer_loaded()
	var bl := place(&"blender")
	var bc := bl.get_component("Blender") as Blender
	put_down()
	use(fz, 0.8)
	check(p.held() and p.held().def_id == &"ice_cream", "a scoop in hand")
	grab(bl)
	hold_new(&"milk")
	grab(bl)
	use(bl, 2.5)
	check(bc.batch() != null and bc.batch().def_id == &"shake_jug", "blended a jug of milkshake")
	var cup := take_cup()
	grab(bl)
	return cup


# --- Coffee shop ---------------------------------------------------------------

func make_latte(_extras: Array) -> DishItem:
	var milk := stage(&"milk")
	var mug := take_cup()
	grab(milk)
	var cm := fixture(&"coffee_machine")
	grab(cm)
	await until(func(): return mug.content_ids().has(&"coffee") and mug.quality() >= 0.95, 10.0)
	grab(cm)
	return mug


func make_croissant(extras: Array) -> DishItem:
	hold_new(&"croissant")
	var oven := fixture(&"oven")
	grab(oven)
	await until(func(): return (oven.primary_slot().item as FoodItem).stage() == 1, 12.0)
	grab(oven)
	grab(fixture(&"plate_rack"))
	for e in extras:
		grab(stage(e))
	return held_dish()


func make_muffin(_extras: Array) -> DishItem:
	var bowl := fixture(&"mixing_bowl")
	for id in [&"flour", &"egg"]:
		hold_new(id)
		grab(bowl)
	use(bowl, 2.6)
	grab(bowl)
	var tray := p.held() as FoodItem
	var oven := fixture(&"oven")
	grab(oven)
	await until(func(): return tray.stage() == 1, 14.0)
	grab(oven)
	var c := free_counter()
	grab(c)
	take_plate()
	use(c)
	return held_dish()


func make_hot_chocolate(_extras: Array) -> DishItem:
	var pan := place(&"milk_pan")
	var sp := pan.get_component("SimmerPot") as SimmerPot
	for id in [&"milk", &"cocoa"]:
		hold_new(id)
		grab(pan)
	check(sp.batch() != null and sp.batch().def_id == &"cocoa_pan", "a pan of cocoa")
	await until(func(): return sp.batch().stage() == 2, 10.0)
	var mug := take_cup()
	grab(pan)
	return mug


func make_smoothie(_extras: Array) -> DishItem:
	var bl := place(&"blender")
	var bc := bl.get_component("Blender") as Blender
	for id in [&"banana", &"berries", &"yogurt"]:
		hold_new(id)
		grab(bl)
	use(bl, 2.7)
	check(bc.batch() != null and bc.batch().def_id == &"smoothie_jug", "blended a smoothie")
	var cup := take_cup()
	grab(bl)
	return cup


func make_bagel(_extras: Array) -> DishItem:
	var toaster := place(&"toaster")
	var tc := toaster.get_component("Toaster") as Toaster
	hold_new(&"bagel")
	grab(toaster)
	use(toaster)
	await until(func(): return not tc.down, 12.0)
	var cc := stage(&"cream_cheese")
	take_plate()
	grab(toaster)
	grab(cc)
	return held_dish()


func make_parfait(_extras: Array) -> DishItem:
	var y := stage(&"yogurt")
	var b := stage(&"berries")
	var g := stage(&"granola")
	var cup := take_cup()
	check(not cup.can_receive(g.primary_slot().item), "granola can't go in first")
	grab(y)
	grab(b)
	grab(g)
	return cup


func make_cheesecake(extras: Array) -> DishItem:
	var bowl := fixture(&"mixing_bowl")
	for id in [&"biscuits", &"cream_cheese", &"egg"]:
		hold_new(id)
		grab(bowl)
	use(bowl, 2.6)
	grab(bowl)
	var cake := p.held() as FoodItem
	check(cake != null and cake.def_id == &"cheesecake", "whisked a cheesecake")
	var oven := fixture(&"oven")
	grab(oven)
	await until(func(): return cake.stage() == 1, 15.0)
	grab(oven)
	var stand := place(&"dessert_stand")
	grab(stand)
	use(stand, cake.def.cut_work + 0.1)
	var plate := take_plate()
	grab(stand)
	for e in extras:
		grab(stage(e))
	return plate


func make_affogato(_extras: Array) -> DishItem:
	var fz := _freezer_loaded()
	var cup := take_cup()
	use(fz, 0.8)
	check(cup.content_ids() == [&"ice_cream"], "a scoop in the mug")
	var cm := fixture(&"coffee_machine")
	grab(cm)
	await until(func(): return cup.content_ids().has(&"coffee") and cup.quality() >= 0.9, 10.0)
	grab(cm)
	return cup


# -----------------------------------------------------------------------------
# The dessert round
# -----------------------------------------------------------------------------

func _perfect(r: RecipeDef, extras: Array) -> DishItem:
	var contents := []
	for id in r.required + extras:
		var d := Content.item(id)
		contents.push_back({"id": String(id), "ck": perfect_ck(id) if d.cook_profile else 0.0})
	return w.spawn_item(&"dishware", {"p": 0 if r.container == "mug" else 1, "m": 1 if r.container == "mug" else 0, "c": contents}) as DishItem


func _serve_all(g: CustomerGroup) -> void:
	for m in g.members:
		for o in m.orders:
			if o.get("served", false):
				continue
			put_down()
			p.hold(_perfect(Content.recipe(o["recipe"]), o.get("extras", [])))
			grab(m.seat_table)


func t_dessert_round() -> void:
	await _start(&"diner")
	print("[dessert round]")
	w.economy.earn(1000.0, "test")
	w.orders.learn(&"tomato_soup")
	w.orders.learn(&"sundae")
	await _open_quiet()
	w.stats.clear_source(&"test:patient")
	w.format.dessert_chance = {"*": 1.0}
	var g := await guest(&"regular_folks", 2)
	check(g.state == CustomerGroup.State.READY and g.meal_round == 1, "a table of two, first round")
	order(g, &"burger")
	check(g.state == CustomerGroup.State.WAITING_FOOD, "they ordered")
	var first := 0
	for m in g.members:
		for o in m.orders:
			check(not Content.recipe(o["recipe"]).is_dessert(), "first round: %s" % o["recipe"])
			first += 1
	_serve_all(g)
	var rev1 := g.revenue
	check(rev1 > 0.0, "first round paid for (%s)" % GameConst.money(rev1))
	var money0 := w.economy.money
	await until(func(): return g.meal_round == 2, 40.0)
	check(g.meal_round == 2 and g.state in [CustomerGroup.State.BROWSING, CustomerGroup.State.READY], "after their mains they think about dessert (%s)" % g.status_text())
	await until(func(): return g.state == CustomerGroup.State.READY, 10.0)
	check(g.status_text() == "Ready to order dessert!", "the table says so: %s" % g.status_text())
	check(g.patience > 0.9 and g._wait_total < CustomerManager.ORDER_PATIENCE * 1.5, "a fresh but shorter wait (%.0fs)" % g._wait_total)
	check(not g.is_leaving() and w.economy.money == money0, "nobody has paid yet")
	use(g.members[0].seat_table)
	check(g.state == CustomerGroup.State.WAITING_FOOD, "dessert ordered")
	var dessert_tickets := w.orders.tickets.filter(func(t): return int(t.get("round", 1)) == 2)
	check(dessert_tickets.size() == g.members.size(), "a dessert ticket each (%d)" % dessert_tickets.size())
	var st := g.members[0].seat_table.get_component("SeatingTable") as SeatingTable
	check(st.has_dirty_dishes(), "their empty plates are still on the table")
	var dessert_id: StringName = g.members[0].orders.back()["recipe"]
	# Their drink's empty cup too: both places in front of them are taken.
	for mm in g.members:
		var mst := mm.seat_table.get_component("SeatingTable") as SeatingTable
		var cup_slot := mst.side_slot(mm.seat_side, 1)
		if cup_slot.item == null:
			cup_slot.put(w.spawn_item(&"dishware", {"p": 0, "m": 1, "dt": true}))
	put_down()
	p.hold(_perfect(Content.recipe(dessert_id), []))
	check(query(g.members[0].seat_table).get("label", "").begins_with("Serve"), "serving dessert over the empty plate")
	grab(g.members[0].seat_table)
	check(p.held() is DishItem and (p.held() as DishItem).dirty, "served it and took the empty plate away")
	put_down()
	_serve_all(g)
	check(g.revenue > rev1, "dessert adds to the bill (%s -> %s)" % [GameConst.money(rev1), GameConst.money(g.revenue)])
	var lost := int(w.day.stats.get("groups_lost", 0))
	await until(func(): return g.is_leaving(), 40.0)
	check(g.is_leaving() and not g.upset, "they finished dessert, paid and left happy")
	check(w.economy.money >= money0 + g.revenue - 0.01, "paid for both rounds (+%s)" % GameConst.money(w.economy.money - money0))
	check(int(w.day.stats.get("desserts", 0)) == 2 and int(w.day.stats.get("groups_lost", 0)) == lost, "two desserts counted, nobody lost")
	# Giving up on dessert: the second wait runs out.
	print("[dessert walkout]")
	var g2 := await guest(&"regular_folks", 1)
	use(g2.members[0].seat_table)
	_serve_all(g2)
	await until(func(): return g2.meal_round == 2 and g2.state == CustomerGroup.State.READY, 40.0)
	use(g2.members[0].seat_table)
	check(g2.state == CustomerGroup.State.WAITING_FOOD and g2.meal_round == 2, "waiting for dessert")
	var rev2 := g2.revenue
	var money2 := w.economy.money
	var missed := int(w.day.stats.get("orders_missed", 0))
	lost = int(w.day.stats.get("groups_lost", 0))
	g2._wait_left = 0.05
	await wait(0.3)
	check(g2.is_leaving() and not g2.upset, "they gave up on dessert and left")
	check(int(w.day.stats.get("groups_lost", 0)) == lost, "not counted as a walkout: the meal was served")
	check(absf(w.economy.money - money2 - rev2) < 0.01, "they paid in full for what they ate (%s)" % GameConst.money(rev2))
	check(int(w.day.stats.get("orders_missed", 0)) == missed + 1 and w.orders.tickets.filter(func(t): return int(t.get("round", 1)) == 2).is_empty(), "the dessert ticket is gone, counted as missed")
	check(g2.satisfaction_sum / maxf(g2.satisfaction_n, 1) < 0.95, "a little disappointed")
	# A walkout in the first round is still a walkout.
	var g3 := await guest(&"regular_folks", 1)
	use(g3.members[0].seat_table)
	g3._wait_left = 0.05
	await wait(0.3)
	check(g3.upset and int(w.day.stats.get("groups_lost", 0)) == lost + 1, "a first-round walkout still counts")
	# No dessert on the menu: nobody waits for one.
	w.debug_command("end_service", [])
	w.format.dessert_chance = {}


# -----------------------------------------------------------------------------
# Machines: auto_insert / auto_extract release finished food only
# -----------------------------------------------------------------------------

func t_machines() -> void:
	await _start(&"diner")
	print("[machines]")
	_everything_on()
	var pot := place(&"soup_pot")
	for id in [&"tomato", &"tomato", &"milk"]:
		check(Automation.try_insert(pot, w.spawn_item(id)), "a belt feeds the pot %s" % id)
	var plate := w.spawn_item(&"dishware") as DishItem
	check(not Automation.try_insert(pot, plate), "no plate until it simmers")
	check(Automation.try_extract(pot) == null, "nothing comes out of a cold pot")
	var sp := pot.get_component("SimmerPot") as SimmerPot
	await until(func(): return sp.batch().stage() == 2, 12.0)
	check(Automation.try_insert(pot, plate), "a plate arrives while it simmers")
	var out := Automation.try_extract(pot)
	check(out == plate and plate.recipe() != null and plate.recipe().id == &"tomato_soup", "and leaves with soup")
	# Left alone, the pot boils over.
	await until(func(): return sp.batch() == null or sp.batch().quality() <= 0.0, 20.0)
	var spills := 0
	for e in w.entities.values():
		if e is Mess:
			spills += 1
	check(sp.batch() and sp.batch().quality() <= 0.0 and spills > 0, "unattended, it boiled over onto the floor")
	check(query(pot).get("label", "") == "Tip it out", "tip it out")
	grab(pot)
	check(sp.batch() == null, "an empty pot again")
	# Stirring keeps a pot simmering.
	for id in [&"tomato", &"tomato", &"milk"]:
		hold_new(id)
		grab(pot)
	await until(func(): return sp.batch().stage() == 3, 20.0)
	await use_frames(pot, 2.0)
	check(sp.batch().stage() == 2, "stirring calmed it back to a simmer (%s)" % sp.batch().display_name())
	# Toaster: bread in, toast out, only when popped.
	var toaster := place(&"toaster")
	check(Automation.try_insert(toaster, w.spawn_item(&"bread")), "a belt drops bread in the toaster")
	check(Automation.try_extract(toaster) == null, "no toast before it pops")
	var tc := toaster.get_component("Toaster") as Toaster
	await until(func(): return not tc.down, 12.0)
	var toast := Automation.try_extract(toaster) as FoodItem
	check(toast != null and toast.stage() == 2, "golden toast comes out")
	# Waffle iron: flips itself when a machine loads it.
	var iron := place(&"waffle_iron")
	check(Automation.try_insert(iron, w.spawn_item(&"waffle_batter")), "batter poured in by machine")
	check(Automation.try_extract(iron) == null, "nothing out while it cooks")
	var wi := iron.get_component("WaffleIron") as WaffleIron
	await until(func(): return wi.flipped, 15.0)
	check(wi.flipped, "it turned itself over")
	await until(func(): return wi.waffle() != null and wi.waffle().stage() >= 3, 10.0)
	var waf := Automation.try_extract(iron) as FoodItem
	check(waf != null and waf.stage() == 3, "a golden waffle comes out")
	# A player who forgets to flip burns it.
	hold_new(&"waffle_batter")
	grab(iron)
	await until(func(): return wi.waffle().quality() <= 0.0, 20.0)
	check(wi.waffle().quality() <= 0.0, "unflipped, the bottom burnt")
	grab(iron)
	put_down()
	# Freezer: tub and plates in, scooped plates out.
	var fz := place(&"ice_cream_freezer")
	check(Automation.try_insert(fz, w.spawn_item(&"ice_cream_tub")), "a tub loaded by machine")
	var pl2 := w.spawn_item(&"dishware") as DishItem
	check(Automation.try_insert(fz, pl2), "a plate parked for a scoop")
	check(Automation.try_extract(fz) == null, "not before it's scooped")
	await until(func(): return not pl2.contents.is_empty(), 6.0)
	check(Automation.try_extract(fz) == pl2 and pl2.content_ids() == [&"ice_cream"], "scooped plate comes out")
	# Melting: out of the freezer, a scoop is ruined in under a minute.
	var c := free_counter()
	c.primary_slot().put(pl2)
	await until(func(): return pl2.quality() <= 0.0, 60.0)
	check(pl2.quality() <= 0.0 and RecipeManager.worst_stage(pl2) == "Melted", "the scoop melted (%s)" % RecipeManager.worst_stage(pl2))
	# Blender: loaded by machine it blends on low, never pops.
	var bl := place(&"blender")
	check(Automation.try_insert(bl, w.spawn_item(&"ice_cream")) and Automation.try_insert(bl, w.spawn_item(&"milk")), "ice cream and milk fed in")
	var bc := bl.get_component("Blender") as Blender
	await until(func(): return bc.batch() != null, 15.0)
	check(bc.batch() != null, "it blended by itself on low")
	var mug := w.spawn_item(&"dishware", {"p": 0, "m": 1}) as DishItem
	# A4: pouring the shake is kept as a hand step: machines never hold the glass.
	check(not Automation.try_insert(bl, mug), "a machine can't hold the glass under the jug: \"%s\"" % Automation.refusal(bl, mug))
	put_down()
	p.hold(mug)
	grab(bl)
	check(mug.recipe() != null and mug.recipe().id == &"milkshake", "a person pours the milkshake")
	put_down()
	# A player who lets go of the lid: it flies off.
	w.despawn(bc.batch())
	for id in [&"ice_cream", &"milk"]:
		hold_new(id)
		grab(bl)
	use(bl, 0.8)
	await wait(0.8)
	check(bc.added.is_empty() and bc.work == 0.0, "let go mid-blend: the lid flew off and the jug emptied")
	# Dessert stand: a whole baked pie in, plated slices out.
	var stand := place(&"dessert_stand")
	var pie := w.spawn_item(&"apple_pie", {"ck": perfect_ck(&"apple_pie")}) as FoodItem
	check(not Automation.try_insert(stand, w.spawn_item(&"apple_pie")), "an unbaked pie is refused")
	# A4: cutting is kept as a hand step: only a person puts the whole pie on.
	check(not Automation.try_insert(stand, pie), "a machine can't deliver the whole pie: \"%s\"" % Automation.refusal(stand, pie))
	put_down()
	p.hold(pie)
	grab(stand)
	use(stand, 3.0)
	var pl3 := w.spawn_item(&"dishware") as DishItem
	check(Automation.try_insert(stand, pl3), "a plate waits for a slice")
	await until(func(): return not pie.needs_cutting(), 10.0)
	await wait(0.3)
	check(Automation.try_extract(stand) == pl3 and pl3.recipe() != null and pl3.recipe().id == &"apple_pie", "a plated slice comes out")
	check(Automation.try_extract(stand) == null, "and nothing else")


# -----------------------------------------------------------------------------
# Saves
# -----------------------------------------------------------------------------

func reload() -> bool:
	main._hide_menu()
	var ok: bool = main._launch(true)
	await wait(0.6)
	w = GameWorld.current
	if w:
		w.day.auto_open = false
		p = w.players()[0]
	return ok


func t_saves() -> void:
	Saves.delete()
	await _start(&"coffee_shop")
	print("[saves]")
	w.economy.earn(1000.0, "test")
	w.orders.learn(&"hot_chocolate")
	w.orders.learn(&"smoothie")
	w.orders.set_on_menu(&"hot_chocolate", false)
	check(Saves.save_game(w), "saved in the morning")
	check(await reload(), "and loaded")
	check(w.orders.learned.has(&"hot_chocolate") and w.orders.learned.has(&"smoothie"), "both dishes still learned")
	check(w.orders.is_active(&"smoothie") and not w.orders.is_active(&"hot_chocolate"), "the smoothie is on, the hot chocolate resting")
	check(RecipeManager.menu.has(&"smoothie") and is_equal_approx(w.stats.mul(&"menu_appeal"), 1.0 + OrderManager.APPEAL_PER_DISH), "the loaded menu takes effect (appeal %.2f)" % w.stats.mul(&"menu_appeal"))
	var shared: Dictionary = w.replicator.shared.get(&"cookbook", {})
	check(Array(shared.get("a", [])).has("smoothie"), "the cookbook is published for clients")
	# A client applying it ends up with the same menu.
	var keep := RecipeManager.menu.duplicate()
	RecipeManager.menu = [] as Array[StringName]
	w.orders.apply_shared_cookbook(shared)
	check(RecipeManager.menu == keep, "a client applying it gets the same menu")
	# An old save without a cookbook: the starter menu.
	var data := Saves.load_data()
	(data["systems"] as Dictionary).erase("Orders")
	Saves.write_data(data)
	check(await reload(), "an old save loads")
	check(w.orders.active == w.format.menu and w.orders.learned.is_empty() and RecipeManager.menu == w.format.menu, "with the starter menu %s" % [w.orders.active])
	# Unknown dishes in a save are skipped.
	w.orders.load_data({"l": ["smoothie", "flying_saucer"], "a": ["coffee", "latte", "croissant", "muffin", "smoothie", "flying_saucer"]})
	check(w.orders.learned == ([&"smoothie"] as Array[StringName]) and w.orders.active.has(&"smoothie") and not w.orders.active.has(&"flying_saucer"), "unknown dishes are skipped")
