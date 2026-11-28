extends Node
## Headless test of the Pizza Parlor and Bar & Grill menus (package C2,
## docs/dev/MENUS.md, "Pizza Parlor and Bar"): every dish of both made from raw
## supplies with the real interactions and served to a guest who ordered it;
## learning and toggling; the dessert round in each; the machine rules on every
## new appliance; guest weights for every cookbook dish of all four types;
## the recipe book's pages; and the Equipment tab showing only what a
## restaurant type can use.
## Run: tools/dev/gd.sh test menu2_test

var failures := 0
var checks := 0
var main: Node
var w: GameWorld
var p: PlayerCharacter
var _log: Array[String] = []
var _placed := {}

const PARLOR_DISHES := [&"pizza", &"salad", &"soda", &"garlic_bread", &"lemonade", &"bruschetta", &"gelato", &"pizza_slice", &"spaghetti", &"tiramisu", &"calzone"]
const BAR_DISHES := [&"beer", &"soda", &"wings", &"fries", &"ale", &"onion_rings", &"nachos", &"mint_fizz", &"corn_dog", &"fried_ice_cream", &"sunset", &"brownie"]
const NEW_APPLIANCES := [&"pasta_pot", &"dough_board", &"batter_station", &"cocktail_shaker", &"chiller", &"broiler", &"ale_tap"]


func _ready() -> void:
	Saves.active_slot = "menu2_test"
	Saves.delete()
	Engine.time_scale = 4.0
	seed(20261129)
	main = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await get_tree().process_frame
	await t_data()
	await t_weights_and_pages()
	await t_cookbook(&"pizza_parlor", &"garlic_bread", &"calzone", &"spaghetti")
	await t_cookbook(&"bar", &"ale", &"brownie", &"sunset")
	await t_every_dish(&"pizza_parlor", PARLOR_DISHES)
	await t_every_dish(&"bar", BAR_DISHES)
	await t_dessert_round(&"pizza_parlor", &"pizza", &"gelato")
	await t_dessert_round(&"bar", &"wings", &"brownie")
	await t_machines_parlor()
	await t_machines_bar()
	await t_equipment_tab()
	print("")
	print("==== %d checks, %d failures ====" % [checks, failures])
	for l in _log:
		print(l)
	Saves.delete()
	Engine.time_scale = 1.0
	get_tree().quit(1 if failures > 0 else 0)


# -----------------------------------------------------------------------------
# Helpers (the same ones tests/menu_test.gd uses)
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


func free_counter() -> Fixture:
	for f in w.grid.fixtures_of(&"counter"):
		if f.primary_slot() and f.primary_slot().item == null:
			return f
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


## A clean plate off the rack. This test never washes up, so when the rack has
## run out a new one appears.
func take_plate() -> DishItem:
	put_down()
	grab(fixture(&"plate_rack"))
	if held_dish() == null:
		p.hold(w.spawn_item(&"dishware"))
	return held_dish()


func take_cup() -> DishItem:
	put_down()
	grab(fixture(&"mug_rack"))
	if held_dish() == null:
		p.hold(w.spawn_item(&"dishware", {"p": 0, "m": 1}))
	return held_dish()


func hold_new(id: StringName) -> Item:
	put_down()
	var it := w.spawn_item(id)
	p.hold(it)
	return it


## A fixture of `def_id` in the kitchen (placed next to the plate rack the
## first time).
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


func _everything_on() -> void:
	w.format.menu_cap = 14
	w.day.day = 30
	w.economy.change_reputation(5.0 - w.economy.reputation)
	w.economy.earn(5000.0, "test")
	for id in w.format.cookbook:
		w.orders.learn(id)
		w.orders.set_on_menu(id, true)


func _open_quiet() -> void:
	w.debug_command("start_service", [])
	await wait(0.3)
	w.customers.schedule.clear()
	w.customers.clear_all()
	w.stats.set_source(&"test:patient", {&"patience": {"mul": 20.0}})


func _tidy_tables() -> void:
	for t in w.grid.all_fixtures():
		var st := t.get_component("SeatingTable") as SeatingTable
		if st == null or w.customers.group_at_table(t) != null:
			continue
		for s in t.slots:
			if s.item:
				w.despawn(s.item)
		st.messy = false


func guest(arch := &"regular_folks", size := 1) -> CustomerGroup:
	_tidy_tables()
	w.day.elapsed = minf(w.day.elapsed, 20.0)
	var g := w.customers.spawn_group(Content.archetype(arch), true, Vector2i(-99999, 0), size)
	await until(func(): return g.state == CustomerGroup.State.READY, 60.0)
	return g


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


func _texts(n: Node) -> String:
	var out := ""
	if n is Label:
		out += (n as Label).text + "\n"
	elif n is Button:
		out += (n as Button).text + "\n"
	for c in n.get_children():
		out += _texts(c)
	return out


## A model key that some builder knows (ModelsFood, ModelsFood2, ...).
func _has_model(key: StringName) -> bool:
	var b := MeshBuilder.new()
	return ModelsFood.build(key, b) or ModelsFood2.build(key, b) or ModelsMenu2.build(key, b) or ModelsProps.build(key, b) \
		or ModelsKitchen.build(key, b) or ModelsMenuKit.build(key, b)


# -----------------------------------------------------------------------------
# Data
# -----------------------------------------------------------------------------

func t_data() -> void:
	print("[data]")
	for fid in [&"pizza_parlor", &"bar"]:
		var f: RestaurantFormatDef = Content.formats[fid]
		var all := f.menu + f.cookbook
		check(all.size() >= 10, "%s has %d dishes" % [fid, all.size()])
		var desserts := 0
		var starters := 0
		var drinks := 0
		var days := {}
		for id in all:
			var r := Content.recipe(id)
			check(r != null, "%s: %s exists" % [fid, id])
			if r == null:
				continue
			desserts += 1 if r.course == "dessert" else 0
			starters += 1 if r.course == "starter" else 0
			drinks += 1 if r.course == "drink" else 0
			if f.cookbook.has(id):
				check(r.learn_price > 0.0 and not r.prep_steps.is_empty() and r.description != "", "%s costs %s to learn, has steps and a description" % [id, GameConst.money(r.learn_price)])
				check(r.unlock_day <= 14, "%s unlocks by day 14 (day %d, %.1f stars)" % [id, r.unlock_day, r.learn_stars])
				days[r.unlock_day] = true
			check(r.price >= 3.0 and r.eat_time > 0.0, "%s is priced at %s" % [id, GameConst.money(r.price)])
			for c in r.required + r.optional:
				check(Content.item(c) != null, "%s: ingredient %s exists" % [id, c])
			for fx in r.needs:
				check(Content.fixture(fx) != null, "%s: appliance %s exists" % [id, fx])
		check(desserts >= 2 and starters >= 2, "%s: %d desserts, %d starters, %d drinks" % [fid, desserts, starters, drinks])
		check(days.size() >= 5, "%s: the cookbook is paced over %d different days" % [fid, days.size()])
		# Everything raw can be bought here.
		var sold := []
		for s in Content.supplies_for(f):
			sold.push_back(s.item_id)
		var missing := []
		for id in all:
			var r2 := Content.recipe(id)
			for c in r2.required + r2.optional:
				for b in Content.base_ingredients(c):
					var batch := Content.item(b)
					var parts: Array = batch.ingredients() if batch and not batch.ingredients().is_empty() else [b]
					for part in parts:
						var base := Content.base_ingredient(part)
						if not sold.has(base) and not missing.has(base):
							missing.push_back(base)
		check(missing.is_empty(), "%s: the supplier sells everything the cookbook needs %s" % [fid, missing])
		# The whole cookbook's supplies can be reached on the train and in orbit:
		# every raw ingredient is sold, grown or printed (printers print anything).
		var raw_ok := true
		for id in Content.menu_ingredients(f):
			var s2 := Content.supply_for_item(id)
			if s2 == null and Content.item(id).grow_seconds <= 0.0:
				raw_ok = false
		check(raw_ok, "%s: every starter ingredient is sold or grown" % fid)
	# Cold chain: perishable stock comes cold; shelf-stable stock doesn't.
	var cold_bad := []
	for fid2 in [&"pizza_parlor", &"bar"]:
		for sid in Content.formats[fid2].supplies:
			var s: SupplyDef = Content.supplies[sid]
			var it := Content.item(s.item_id)
			if it == null or sid in [&"supply_tomatoes", &"supply_lettuce", &"supply_beef"]:
				continue
			if s.needs_cold != it.perishable or (s.container == "crate_cold") != s.needs_cold:
				cold_bad.push_back(sid)
	check(cold_bad.is_empty(), "perishable stock comes in a cold crate, nothing else does %s" % [cold_bad])
	# Every picture has a model: foods, vessels, plate pieces, appliances.
	var missing_models := []
	for cid in Content.items:
		var d: ItemDef = Content.items[cid]
		if d.item_class != "food":
			continue
		var keys := [d.model, d.base_model, d.vessel, d.mug_fill]
		if d.vessel_levels:
			for q in [1, 2, 3]:
				keys.push_back(StringName("%s_%d" % [d.vessel, q]))
		if d.cut_model != &"":
			for q in range(1, d.portions + 1):
				keys.push_back(StringName("%s_%d" % [d.cut_model, q]))
		if not d.fill_with.is_empty():
			keys.push_back(StringName(String(d.model) + "_fill"))
		for style in d.plating:
			var spec: Dictionary = d.plating[style]
			for k in ["model", "base", "cap"]:
				if spec.has(k):
					keys.push_back(StringName(spec[k]))
		for k in keys:
			if k != &"" and not _has_model(k) and not missing_models.has(k):
				missing_models.push_back(k)
	check(missing_models.is_empty(), "every food, glass and plate piece has a model %s" % [missing_models])
	for fid in NEW_APPLIANCES:
		var fd := Content.fixture(fid)
		check(fd != null and fd.scene != null and ModelsMenu2.build(fd.model, MeshBuilder.new()), "appliance %s with a scene and a model" % fid)
		check(fd != null and fd.description != "" and fd.price > 0.0, "%s has a price (%s) and a description" % [fid, GameConst.money(fd.price) if fd else "?"])
	# Plating: a tiramisu is stacked in order, each course reads as its own style.
	check(DishPlating.style_of([{"id": &"ladyfingers"}, {"id": &"mascarpone"}]) == &"tiramisu", "sponge makes a tiramisu")
	check(DishPlating.style_of([{"id": &"tortilla_chips"}, {"id": &"nacho_cheese"}]) == &"nachos", "chips make nachos")
	check(DishPlating.style_of([{"id": &"spaghetti"}, {"id": &"sauce"}]) == &"pasta", "pasta is laid out as pasta")
	var vessels := {}
	for dr in [&"beer", &"soda", &"ale", &"mint_fizz", &"sunset", &"lemonade"]:
		vessels[DishPlating.vessel_key([{"id": dr}])] = true
	check(vessels.size() == 6, "six drinks, six different glasses %s" % [vessels.keys()])
	var tira := Content.recipe(&"tiramisu")
	check(tira.layered and tira.is_partial([&"ladyfingers", &"mascarpone"]) and not tira.is_partial([&"mascarpone"]), "a tiramisu is only layered in order")
	# The new cook profiles have a perfect stage that is not a trap.
	for pid in [&"spaghetti", &"mascarpone", &"nacho_cheese", &"onion_rings", &"fried_scoop", &"brownie_tray", &"calzone", &"pizza_pie", &"mint_fizz"]:
		var pr := Content.item(pid).cook_profile
		check(pr != null and pr.stage_quality[pr.perfect_stage] >= 1.0 and pr.stage_ends[pr.perfect_stage] - (0.0 if pr.perfect_stage == 0 else pr.stage_ends[pr.perfect_stage - 1]) >= 0.3, "%s has a fair perfect window" % pid)


func t_weights_and_pages() -> void:
	print("[weights and pages]")
	for fid in [&"diner", &"coffee_shop", &"pizza_parlor", &"bar"]:
		var f: RestaurantFormatDef = Content.formats[fid]
		var lacking := []
		for id in f.cookbook:
			var n := 0
			for a in f.archetypes:
				var arch := Content.archetype(a)
				if arch and (arch.recipe_weights.has(String(id)) or arch.recipe_weights.has(id)):
					n += 1
			if n < 2:
				lacking.push_back("%s (%d)" % [id, n])
		check(lacking.is_empty(), "%s: every cookbook dish has a guest weight in at least two kinds of guest %s" % [fid, lacking])
		var weights_ok := true
		for a in f.archetypes:
			for k in Content.archetype(a).recipe_weights:
				var wv := float(Content.archetype(a).recipe_weights[k])
				if wv <= 0.0 or wv > 8.0 or Content.recipe(StringName(k)) == null:
					weights_ok = false
		check(weights_ok, "%s: guest weights are sane and name real dishes" % fid)
		# Every dish's page in the recipe book has rows, and every picture key resolves.
		var bad := []
		for id in f.menu + f.cookbook:
			var rows := RecipeBook.recipe_rows(Content.recipe(id))
			if rows.is_empty():
				bad.push_back("%s: no rows" % id)
			for row in rows:
				for st in row["steps"]:
					var key: String = st.get("icon", "")
					if key == "":
						continue
					var kind := key.get_slice(":", 0)
					var rid := StringName(key.get_slice(":", 1))
					var good := true
					match kind:
						"item", "cooked": good = Content.item(rid) != null
						"station": good = Content.fixture(rid) != null
						"recipe": good = Content.recipe(rid) != null
					if not good:
						bad.push_back("%s: %s" % [id, key])
		check(bad.is_empty(), "%s: every dish has a recipe-book page with real pictures %s" % [fid, bad])
	# The page hint shows the real binding.
	var book_key := RecipeBook._book_key()
	check(book_key == Inputs.glyph(Inputs.p1_device, "recipe_book") and book_key != "?" and book_key != "", "the recipe book's key is the real binding (%s)" % book_key)


# -----------------------------------------------------------------------------
# The cookbook: learning, the gates, the menu
# -----------------------------------------------------------------------------

func t_cookbook(fid: StringName, cheap: StringName, late: StringName, stars: StringName) -> void:
	await _start(fid)
	print("[cookbook %s]" % fid)
	var om := w.orders
	check(om.active == w.format.menu and om.learned.is_empty(), "a new %s opens with its starter menu %s" % [fid, om.active])
	check(om.learn_lock_reason(cheap) == "" or om.learn_lock_reason(cheap) == "Not enough money", "the cheap first dish %s is open from day 1 (%s)" % [cheap, om.learn_lock_reason(cheap)])
	check(om.learn_lock_reason(late).begins_with("From day"), "%s waits for a later day (%s)" % [late, om.learn_lock_reason(late)])
	w.day.day = 30
	check(om.learn_lock_reason(stars).begins_with("Needs"), "%s needs stars (%s)" % [stars, om.learn_lock_reason(stars)])
	check(om.learn_lock_reason(&"tomato_soup") == "Not in this cookbook", "a %s can't learn a diner's soup" % fid)
	w.day.day = 1
	w.economy.charge(w.economy.money - 10.0, "test")
	check(not om.learn(cheap) and om.learn_lock_reason(cheap) == "Not enough money", "can't learn %s with $10" % cheap)
	w.economy.earn(3000.0, "test")
	var money := w.economy.money
	var price := Content.recipe(cheap).learn_price
	var appeal0 := w.stats.mul(&"menu_appeal")
	Net.request("learn_dish", [String(cheap)])
	check(om.learned.has(cheap) and absf(w.economy.money - (money - price)) < 0.01, "learned %s for %s" % [cheap, GameConst.money(price)])
	check(om.is_active(cheap) and RecipeManager.menu.has(cheap), "it goes straight on the menu")
	check(w.stats.mul(&"menu_appeal") > appeal0 + 0.05 and w.stats.mul(&"menu_spend") > 1.02, "one more dish: more appeal (%.2f) and spend (%.2f)" % [w.stats.mul(&"menu_appeal"), w.stats.mul(&"menu_spend")])
	Net.request("menu_dish", [String(cheap), false])
	check(not om.is_active(cheap) and om.learned.has(cheap), "taken off the menu, still learned")
	Net.request("menu_dish", [String(cheap), true])
	check(om.is_active(cheap), "and back on")
	# Fill the menu: the starters plus five dishes make eight; the next one rests.
	w.day.day = 30
	w.economy.change_reputation(4.0 - w.economy.reputation)
	var cb := w.format.cookbook
	for id in cb:
		om.learn(id)
	check(om.active.size() == 8 and om.learned.size() == cb.size(), "the menu is full at eight with all %d dishes learned" % cb.size())
	check(om.menu_lock_reason(cb[cb.size() - 1], true).begins_with("The menu is full") or om.is_active(cb[cb.size() - 1]), "a ninth dish waits: %s" % om.menu_lock_reason(cb[cb.size() - 1], true))
	# Everything today's menu needs is sold here: by the truck, at the train's
	# markets (both read supplies_for) and in orbit (planters grow it, printers print anything).
	var sold := Content.supplies_for(w.format).map(func(sp): return sp.item_id)
	var unsold := []
	for ing in Content.menu_ingredients(w.format):
		if not sold.has(ing):
			unsold.push_back(ing)
	check(unsold.is_empty(), "the supplier sells every ingredient of today's menu %s" % [unsold])
	# The Menu tab lists them.
	w.hud.catalog.open_for(p, "menu")
	await wait(0.2)
	var text := _texts(w.hud.catalog._content)
	check(text.contains("Your menu: 8 of 8 dishes"), "the Menu tab says the menu is full")
	w.hud.catalog.close()
	# Courses: first-round orders never include dessert; dessert comes in round two.
	var dessert_ids := w.format.cookbook.filter(func(id): return Content.recipe(id).is_dessert())
	if not om.is_active(dessert_ids[0]):
		om.set_on_menu(om.active[om.active.size() - 1], false)
		om.set_on_menu(dessert_ids[0], true)
	var got := {}
	for i in 600:
		for o in w.customers.choose_orders(Content.archetype(w.format.archetypes[i % w.format.archetypes.size()]), false)["orders"]:
			got[o["recipe"]] = true
	var desserts := w.format.cookbook.filter(func(id): return Content.recipe(id).is_dessert())
	var no_dessert := true
	for d in desserts:
		if got.has(d):
			no_dessert = false
	check(no_dessert, "no dessert in the first round")
	var o := w.customers.choose_dessert(Content.archetype(w.format.archetypes[0]))
	check(not o.is_empty() and Content.recipe(o["recipe"]).is_dessert() and int(o["round"]) == 2, "dessert orders come in round two (%s)" % o.get("recipe", ""))


# -----------------------------------------------------------------------------
# Every dish, from raw supplies, served to a guest who ordered it
# -----------------------------------------------------------------------------

func t_every_dish(fid: StringName, dishes: Array) -> void:
	await _start(fid)
	_everything_on()
	w.format.dessert_chance = {"*": 0.0}
	await _open_quiet()
	for dish in dishes:
		await _one_dish(dish)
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
		&"pizza": return await make_pizza(ex)
		&"salad": return await make_salad(ex)
		&"soda": return await make_soda(ex)
		&"garlic_bread": return await make_garlic_bread(ex)
		&"lemonade": return await make_shaken(&"lemonade", [&"lemon", &"lemon", &"sugar"])
		&"bruschetta": return await make_bruschetta(ex)
		&"gelato": return await make_gelato(ex)
		&"pizza_slice": return await make_pizza_slice(ex)
		&"spaghetti": return await make_spaghetti(ex)
		&"tiramisu": return await make_tiramisu(ex)
		&"calzone": return await make_calzone(ex)
		&"beer": return await make_tap_drink(&"beer_tap", &"beer", &"")
		&"wings": return await make_wings(ex)
		&"fries": return await make_fries(ex)
		&"ale": return await make_tap_drink(&"ale_tap", &"ale", &"ale_keg")
		&"onion_rings": return await make_onion_rings(ex)
		&"nachos": return await make_nachos(ex)
		&"mint_fizz": return await make_shaken(&"mint_fizz", [&"rum", &"lime", &"mint"])
		&"corn_dog": return await make_corn_dog(ex)
		&"fried_ice_cream": return await make_fried_ice_cream(ex)
		&"sunset": return await make_shaken(&"sunset", [&"rum", &"orange", &"cherries"])
		&"brownie": return await make_brownie(ex)
	return null


# --- Pizza Parlor ----------------------------------------------------------------

func make_pizza(extras: Array) -> DishItem:
	hold_new(&"dough")
	grab(fixture(&"plate_rack"))
	var pizza := held_dish()
	var ids := [&"sauce", &"cheese"] + extras
	for id in ids:
		var c: Fixture = chop(&"mushroom") if id == &"mushroom_sliced" else stage(id)
		if p.held() != pizza:
			put_down()
			p.hold(pizza.slot.take() if pizza.slot else pizza)
		grab(c)
	var oven := fixture(&"oven")
	grab(oven)
	await until(func(): return Content.item(&"dough").cook_profile.stage_index(float(pizza.content_on(&"oven").get("ck", 0.0))) == 1, 20.0)
	grab(oven)
	return pizza


func make_salad(_extras: Array) -> DishItem:
	var a := chop(&"lettuce")
	var b := chop(&"tomato")
	take_plate()
	grab(a)
	grab(b)
	return held_dish()


func make_soda(_extras: Array) -> DishItem:
	var mug := take_cup()
	var sf := fixture(&"soda_fountain")
	grab(sf)
	await until(func(): return mug.content_ids().has(&"soda") and mug.quality() >= 0.95, 10.0)
	grab(sf)
	return mug


func _toast(id: StringName) -> Fixture:
	var toaster := place(&"toaster")
	var tc := toaster.get_component("Toaster") as Toaster
	hold_new(id)
	grab(toaster)
	use(toaster)
	check(tc.down, "the lever is down on the %s" % id)
	await until(func(): return not tc.down, 14.0)
	return toaster


func make_garlic_bread(_extras: Array) -> DishItem:
	var toaster := await _toast(&"ciabatta")
	var butter := stage(&"garlic_butter")
	take_plate()
	grab(toaster)
	grab(butter)
	return held_dish()


func make_bruschetta(_extras: Array) -> DishItem:
	var toaster := await _toast(&"ciabatta")
	var tom := chop(&"roma")
	var basil := stage(&"basil")
	take_plate()
	grab(toaster)
	grab(tom)
	grab(basil)
	return held_dish()


func _freezer_loaded(tub_id: StringName) -> Fixture:
	var fz := place(&"ice_cream_freezer")
	var ic := fz.get_component("IceCreamFreezer") as IceCreamFreezer
	var t := ic.tub()
	if t == null or t.def_id != tub_id or t.portions_left() < 3:
		if t:
			w.despawn(t)
		hold_new(tub_id)
		grab(fz)
	return fz


func make_gelato(_extras: Array) -> DishItem:
	var fz := _freezer_loaded(&"gelato_tub")
	var plate := take_plate()
	check(query(fz, GameConst.Verb.USE).get("hold", false), "scooping gelato is a hold")
	use(fz, 1.0)
	check(plate.content_ids() == [&"gelato"], "a scoop of gelato on the plate")
	return plate


func make_pizza_slice(_extras: Array) -> DishItem:
	var oven := fixture(&"oven")
	var stand := place(&"dessert_stand")
	var shell := stage(&"pizza_tray")
	for id in [&"sauce", &"cheese", &"pepperoni"]:
		var c := stage(id)
		grab(c)
		grab(shell)
	await get_tree().process_frame
	var pie := shell.primary_slot().item as FoodItem
	check(pie != null and pie.def_id == &"pizza_pie", "the tray became a whole unbaked pizza")
	grab(shell)
	check(query(stand).get("blocked", false), "the stand wants it baked first")
	grab(oven)
	await until(func(): return pie.stage() == 1, 20.0)
	grab(oven)
	check(p.held() == pie, "took the golden pizza out")
	grab(stand)
	check(pie.needs_cutting(), "the whole pizza is on the stand")
	use(stand, pie.def.cut_work + 0.1)
	check(not pie.needs_cutting() and pie.portions_left() == 6, "cut into six")
	var plate := take_plate()
	grab(stand)
	check(pie.portions_left() == 5, "five slices left")
	return plate


func make_spaghetti(extras: Array) -> DishItem:
	var pot := place(&"pasta_pot")
	var pc := pot.get_component("PastaPot") as PastaPot
	hold_new(&"spaghetti")
	grab(pot)
	var nest := pc._nest(1)
	check(nest != null, "the nest is in a basket")
	check(query(pot, GameConst.Verb.USE).get("hold", false), "lifting the basket is a hold")
	await until(func(): return nest.stage() == 2, 20.0)
	check(nest.stage() == 2, "it is Al Dente")
	put_down()
	check(query(pot).get("blocked", false), "the pasta can't be taken before the basket is lifted")
	use(pot, PastaPot.LIFT_TIME + 0.1)
	check(pc.drained.has(1), "the basket is lifted: drained")
	var ck := nest.cook
	await wait(1.0)
	check(is_equal_approx(nest.cook, ck), "drained pasta stops cooking")
	var plate := take_plate()
	grab(pot)
	check(plate.content_ids() == [&"spaghetti"], "the plate took the spaghetti")
	grab(stage(&"sauce"))
	for e in extras:
		grab(stage(e))
	return plate


func make_tiramisu(_extras: Array) -> DishItem:
	var chiller := place(&"chiller")
	var plate := take_plate()
	var s1 := stage(&"ladyfingers")
	var s2 := stage(&"mascarpone")
	var s3 := stage(&"cocoa_dust")
	check(not plate.can_receive(s2.primary_slot().item), "mascarpone can't go on before the sponge")
	grab(s1)
	grab(s2)
	grab(s3)
	check(plate.content_ids() == [&"ladyfingers", &"mascarpone", &"cocoa_dust"], "three layers in order")
	check(plate.quality() < 0.5, "unchilled it is runny (%.2f)" % plate.quality())
	grab(chiller)
	check(chiller.primary_slot().item == plate, "the plate is in the chill cabinet")
	var mc := Content.item(&"mascarpone").cook_profile
	await until(func(): return mc.stage_index(float(plate.content_on(&"chill").get("ck", 0.0))) == 2, 30.0)
	grab(chiller)
	check(p.held() == plate, "took the set tiramisu out")
	return plate


func make_calzone(_extras: Array) -> DishItem:
	var board := place(&"dough_board")
	var wb := board.get_component("WorkBoard") as WorkBoard
	var oven := fixture(&"oven")
	var shell := stage(&"calzone_base")
	for id in [&"cheese", &"pepperoni"]:
		var c := stage(id)
		grab(c)
		grab(shell)
	await get_tree().process_frame
	var filled := shell.primary_slot().item as FoodItem
	check(filled != null and filled.def_id == &"calzone_open", "the dough is filled")
	grab(shell)
	check(p.held() == filled, "picked up the filled dough")
	grab(board)
	check(wb.piece() == filled, "on the dough board")
	check(query(board, GameConst.Verb.USE).get("hold", false), "folding is a hold")
	use(board, 0.6)
	check(wb.piece() == filled and filled.chop > 0.0, "partly folded: the work is kept")
	use(board, 1.2)
	check(wb.piece() != null and wb.piece().def_id == &"calzone", "folded into a calzone")
	grab(board)
	var calzone := p.held() as FoodItem
	check(calzone != null and calzone.def_id == &"calzone", "took the calzone")
	grab(oven)
	check(oven.primary_slot().item == calzone, "the calzone is in the oven")
	await until(func(): return calzone.stage() == 1, 20.0)
	grab(oven)
	check(p.held() == calzone and calzone.stage() == 1, "took the golden calzone out (%s)" % calzone.display_name())
	var c := free_counter()
	grab(c)
	var plate := take_plate()
	grab(c)
	check(plate.content_ids() == [&"calzone"], "the plate took the calzone")
	return plate


# --- Shaken drinks (both restaurants) -----------------------------------------------

func make_shaken(drink: StringName, ingredients: Array) -> DishItem:
	var sh := place(&"cocktail_shaker")
	var sc := sh.get_component("Shaker") as Shaker
	if sc.batch():
		w.despawn(sc.batch())   # the last shaker's second glass: tip it out
	for id in ingredients:
		hold_new(id)
		check(query(sh).get("label", "").begins_with("Add"), "the shaker takes %s" % id)
		grab(sh)
	put_down()
	check(query(sh, GameConst.Verb.USE).get("hold", false), "shaking is a hold")
	use(sh, 0.8)
	check(sc.batch() == null and sc.work > 0.0, "a short shake: the work is kept")
	use(sh, 3.0)
	var b := sc.batch()
	check(b != null and b.portions_left() == 2, "a shaker of two %s" % drink)
	var cup := take_cup()
	check(query(sh).get("label", "").begins_with("Strain"), "strain it (%s)" % query(sh).get("label", ""))
	grab(sh)
	check(cup.content_ids() == [drink] and b.portions_left() == 1, "strained into a clean glass: one left")
	return cup


# --- Bar & Grill -----------------------------------------------------------------

func make_tap_drink(tap_id: StringName, drink: StringName, keg: StringName) -> DishItem:
	var tap := place(tap_id)
	if keg != &"":
		var bc := tap.get_component("CoffeeBrewer") as CoffeeBrewer
		if bc.beans <= 0:
			hold_new(keg)
			grab(tap)
			check(bc.beans > 0, "the keg is loaded into the %s" % tap_id)
	var mug := take_cup()
	grab(tap)
	await until(func(): return mug.content_ids().has(drink) and mug.quality() >= 0.95, 12.0)
	grab(tap)
	return mug


func make_wings(extras: Array) -> DishItem:
	hold_new(&"wings")
	var fryer := fixture(&"fryer")
	grab(fryer)
	await until(func(): return (fryer.primary_slot().item as FoodItem).stage() == 2, 20.0)
	take_plate()
	grab(fryer)
	for e in extras:
		grab(stage(e))
	return held_dish()


func make_fries(_extras: Array) -> DishItem:
	var c := chop(&"potato")
	grab(c)
	var fryer := fixture(&"fryer")
	grab(fryer)
	await until(func(): return (fryer.primary_slot().item as FoodItem).stage() == 2, 20.0)
	take_plate()
	grab(fryer)
	return held_dish()


## Takes the coated food off `station` and fries it until `stage`, then plates it.
func _fry_from(station: Fixture, fried_id: StringName, stage_wanted: int) -> void:
	var wb := station.get_component("WorkBoard") as WorkBoard
	check(wb.piece() != null and wb.piece().def_id == fried_id, "coated: %s" % fried_id)
	grab(station)
	var fryer := fixture(&"fryer")
	grab(fryer)
	var item := fryer.primary_slot().item as FoodItem
	check(item != null and item.def_id == fried_id, "%s in the fryer" % fried_id)
	await until(func(): return item.stage() == stage_wanted, 20.0)


func make_onion_rings(_extras: Array) -> DishItem:
	var sliced := chop(&"onion")
	var station := place(&"batter_station")
	grab(sliced)
	grab(station)
	check(query(station, GameConst.Verb.USE).get("hold", false), "coating is a hold")
	use(station, 1.6)
	await _fry_from(station, &"onion_rings", 2)
	take_plate()
	grab(fixture(&"fryer"))
	return held_dish()


func make_corn_dog(extras: Array) -> DishItem:
	var station := place(&"batter_station")
	hold_new(&"sausage")
	grab(station)
	use(station, 1.6)
	await _fry_from(station, &"corn_dog", 2)
	take_plate()
	grab(fixture(&"fryer"))
	for e in extras:
		grab(stage(e))
	return held_dish()


func make_nachos(extras: Array) -> DishItem:
	var broiler := place(&"broiler")
	var plate := take_plate()
	var chips := stage(&"tortilla_chips")
	var cheese := stage(&"nacho_cheese")
	var extra_cs := []
	for e in extras:
		extra_cs.push_back(chop(&"jalapeno"))
		if p.held() != plate:
			put_down()
			p.hold(plate.slot.take() if plate.slot else plate)
	grab(chips)
	grab(cheese)
	for c in extra_cs:
		grab(c)
	check(plate.content_ids().has(&"nacho_cheese") and plate.content_ids().has(&"tortilla_chips"), "chips and cheese on the plate")
	check(plate.quality() < 0.5, "cold cheese isn't good yet (%.2f)" % plate.quality())
	grab(broiler)
	check(broiler.primary_slot().item == plate, "the plate is under the broiler")
	var bp := Content.item(&"nacho_cheese").cook_profile
	await until(func(): return bp.stage_index(float(plate.content_on(&"broil").get("ck", 0.0))) == 2, 20.0)
	grab(broiler)
	check(p.held() == plate, "took the melted nachos out")
	return plate


func make_fried_ice_cream(extras: Array) -> DishItem:
	var fz := _freezer_loaded(&"vanilla_tub")
	var station := place(&"batter_station")
	put_down()
	use(fz, 0.8)
	check(p.held() != null and p.held().def_id == &"vanilla_scoop", "a vanilla scoop in hand")
	grab(station)
	use(station, 1.2)
	await _fry_from(station, &"fried_scoop", 1)
	take_plate()
	grab(fixture(&"fryer"))
	for e in extras:
		grab(stage(e))
	return held_dish()


func make_brownie(extras: Array) -> DishItem:
	var bowl := place(&"mixing_bowl")
	var oven := place(&"oven")
	var stand := place(&"dessert_stand")
	for id in [&"flour", &"egg", &"cocoa"]:
		hold_new(id)
		grab(bowl)
	use(bowl, 2.7)
	grab(bowl)
	var tray := p.held() as FoodItem
	check(tray != null and tray.def_id == &"brownie_tray", "whisked a brownie tray")
	grab(oven)
	await until(func(): return tray.stage() == 1, 20.0)
	grab(oven)
	grab(stand)
	use(stand, tray.def.cut_work + 0.1)
	check(tray.portions_left() == 6 and not tray.needs_cutting(), "cut into six")
	var plate := take_plate()
	grab(stand)
	if extras.has(&"vanilla_scoop"):
		use(_freezer_loaded(&"vanilla_tub"), 0.8)
	return plate


# -----------------------------------------------------------------------------
# The dessert round
# -----------------------------------------------------------------------------

func _perfect(r: RecipeDef, extras: Array) -> DishItem:
	var contents := []
	for id in r.required + extras:
		var d := Content.item(id)
		contents.push_back({"id": String(id), "ck": perfect_ck(id) if d.cook_profile else 0.0})
	return w.spawn_item(&"dishware", {"p": 0 if r.container == "mug" else 1, "m": 1 if r.container == "mug" else 0, "c": contents}) as DishItem


func t_dessert_round(fid: StringName, main_dish: StringName, dessert: StringName) -> void:
	await _start(fid)
	print("[dessert round %s]" % fid)
	_everything_on()
	await _open_quiet()
	w.stats.clear_source(&"test:patient")
	w.format.dessert_chance = {"*": 1.0}
	check(RecipeManager.has_course("dessert"), "%s has a dessert on the menu" % fid)
	var g := await guest(&"regular_folks", 2)
	check(g.state == CustomerGroup.State.READY and g.meal_round == 1, "a table of two, first round")
	order(g, main_dish)
	for m in g.members:
		for o in m.orders:
			check(not Content.recipe(o["recipe"]).is_dessert(), "first round: %s" % o["recipe"])
	for m in g.members:
		for o in m.orders:
			put_down()
			p.hold(_perfect(Content.recipe(o["recipe"]), o.get("extras", [])))
			grab(m.seat_table)
	var rev1 := g.revenue
	check(rev1 > 0.0, "first round paid for (%s)" % GameConst.money(rev1))
	await until(func(): return g.meal_round == 2, 40.0)
	await until(func(): return g.state == CustomerGroup.State.READY, 10.0)
	check(g.status_text() == "Ready to order dessert!", "the table asks for dessert: %s" % g.status_text())
	var money0 := w.economy.money
	use(g.members[0].seat_table)
	check(g.state == CustomerGroup.State.WAITING_FOOD, "dessert ordered")
	var wanted: Array = []
	for m in g.members:
		for o in m.orders:
			if int(o.get("round", 1)) == 2:
				wanted.push_back(o["recipe"])
	check(wanted.size() == g.members.size() and wanted.all(func(x): return Content.recipe(x).is_dessert()), "each guest wants a dessert %s" % [wanted])
	# Their drinks' empty cups sit in front of them too.
	for mm in g.members:
		var mst := mm.seat_table.get_component("SeatingTable") as SeatingTable
		var cup_slot := mst.side_slot(mm.seat_side, 1)
		if cup_slot.item == null:
			cup_slot.put(w.spawn_item(&"dishware", {"p": 0, "m": 1, "dt": true}))
	for m in g.members:
		for o in m.orders:
			if o.get("served", false):
				continue
			put_down()
			p.hold(_perfect(Content.recipe(o["recipe"]), o.get("extras", [])))
			grab(m.seat_table)
	check(g.revenue > rev1, "dessert adds to the bill (%s -> %s)" % [GameConst.money(rev1), GameConst.money(g.revenue)])
	await until(func(): return g.is_leaving(), 40.0)
	check(g.is_leaving() and not g.upset, "they finished dessert, paid and left happy")
	check(w.economy.money >= money0 + g.revenue - rev1 - 0.01, "paid for both rounds")
	check(int(w.day.stats.get("desserts", 0)) == g.members.size(), "%d desserts counted" % int(w.day.stats.get("desserts", 0)))
	w.debug_command("end_service", [])
	w.format.dessert_chance = {}


# -----------------------------------------------------------------------------
# Machines: auto_insert / auto_extract release finished food only
# -----------------------------------------------------------------------------

func t_machines_parlor() -> void:
	await _start(&"pizza_parlor")
	print("[machines: pizza parlor]")
	_everything_on()
	# Pasta pot: nests in, two baskets, lifts itself at Al Dente, only cooked pasta out.
	var pot := place(&"pasta_pot")
	var pc := pot.get_component("PastaPot") as PastaPot
	check(Automation.try_insert(pot, w.spawn_item(&"spaghetti")) and Automation.try_insert(pot, w.spawn_item(&"spaghetti")), "a belt drops two nests in the pasta pot")
	check(not Automation.try_insert(pot, w.spawn_item(&"spaghetti")), "a third nest is refused: both baskets are full")
	check(not Automation.try_insert(pot, w.spawn_item(&"dough")), "dough is refused")
	check(Automation.try_extract(pot) == null and Automation.peek_key(pot) == "", "nothing comes out raw")
	await until(func(): return not pc.drained.is_empty(), 25.0)
	check(not pc.drained.is_empty(), "a machine-fed pot lifted its own basket")
	var saved := pot.get_state()
	var was := pc.drained.duplicate()
	pc.drained.clear()
	pot.set_state(saved)
	check(pc.drained == was and pc.machine_fed, "a lifted basket survives a save and load")
	var nest := Automation.try_extract(pot) as FoodItem
	check(nest != null and nest.def_id == &"spaghetti" and nest.stage() >= 2, "Al Dente spaghetti comes out (%s)" % (nest.display_name() if nest else "nothing"))
	# A basket the player lifted too early is firm: machines leave it.
	w.despawn(pc._nest(2) if pc._nest(2) else pc._nest(1))
	hold_new(&"spaghetti")
	grab(pot)
	var slot_i := 1 if pc._nest(1) else 2
	var early := pc._nest(slot_i)
	await until(func(): return early.stage() == 1, 15.0)
	use(pot, PastaPot.LIFT_TIME + 0.1)
	check(pc.drained.has(slot_i) and early.stage() == 1, "lifted while Firm")
	check(Automation.try_extract(pot) == null, "a machine doesn't take firm pasta")
	grab(pot)
	check(p.held() == early, "a player can take it")
	put_down()
	# Left in the water too long it turns to mush.
	hold_new(&"spaghetti")
	grab(pot)
	var mush := pc._nest(1) if pc._nest(1) else pc._nest(2)
	await until(func(): return mush.stage() == 4, 40.0)
	check(mush.quality() <= 0.0, "forgotten in the pot it is mush (%s)" % mush.def.cook_profile.stage_name(mush.cook))
	# Dough board: a filled round in, folded by the board itself, only the calzone out.
	var board := place(&"dough_board")
	var wb := board.get_component("WorkBoard") as WorkBoard
	check(not Automation.try_insert(board, w.spawn_item(&"spaghetti")), "the board refuses what it can't work on")
	check(not Automation.try_insert(board, w.spawn_item(&"calzone_base")), "a bare round is refused until it is filled")
	check(Automation.try_insert(board, w.spawn_item(&"calzone_open")), "a filled round is loaded by a machine")
	check(Automation.try_extract(board) == null, "nothing comes out half-folded")
	await until(func(): return wb.piece() != null and wb.piece().def_id == &"calzone", 15.0)
	var cz := Automation.try_extract(board) as FoodItem
	check(cz != null and cz.def_id == &"calzone", "the board folded it by itself and releases the calzone")
	# Chill cabinet: a built tiramisu in, only a set one out.
	var chiller := place(&"chiller")
	var plain := w.spawn_item(&"dishware") as DishItem
	check(not Automation.try_insert(chiller, plain), "an empty plate isn't taken for chilling")
	var tira := w.spawn_item(&"dishware", {"p": 1, "m": 0, "c": [{"id": "ladyfingers", "ck": 0.0}, {"id": "mascarpone", "ck": 0.0}, {"id": "cocoa_dust", "ck": 0.0}]}) as DishItem
	check(Automation.try_insert(chiller, tira), "a built tiramisu goes into the cabinet")
	check(Automation.try_extract(chiller) == null and Automation.peek_key(chiller) == "", "it stays until it is Set")
	var mc := Content.item(&"mascarpone").cook_profile
	await until(func(): return mc.stage_index(float(tira.content_on(&"chill").get("ck", 0.0))) == 2, 30.0)
	check(Automation.try_extract(chiller) == tira and tira.quality() >= 0.95, "a Set tiramisu is released (%.2f)" % tira.quality())
	# Shaker: loaded by a machine it shakes by itself; glasses only come out strained.
	var sh := place(&"cocktail_shaker")
	var sc := sh.get_component("Shaker") as Shaker
	for id in [&"lemon", &"lemon", &"sugar"]:
		check(Automation.try_insert(sh, w.spawn_item(id)), "a belt feeds the shaker %s" % id)
	var glass := w.spawn_item(&"dishware", {"p": 0, "m": 1}) as DishItem
	check(not Automation.try_insert(sh, glass), "no glass while it is still being shaken")
	await until(func(): return sc.batch() != null, 20.0)
	check(sc.batch() != null, "it shook by itself")
	# A4: straining is kept as a hand step: machines never bring the glass.
	check(not Automation.try_insert(sh, glass), "a machine can't bring the glass: \"%s\"" % Automation.refusal(sh, glass))
	sc.ready_batch().give_portion(glass)   # what a person straining does
	check(glass.recipe() != null and glass.recipe().id == &"lemonade" and Automation.try_extract(sh) == null, "strained by hand into a lemonade; nothing comes out by machine")
	# Left alone, the ice melts: flat, and nothing is released from it.
	await until(func(): return sc.batch() == null or sc.batch().quality() <= 0.0, 40.0)
	check(sc.batch() != null and sc.batch().quality() <= 0.0, "left alone it goes flat")
	check(not Automation.try_insert(sh, w.spawn_item(&"dishware", {"p": 0, "m": 1})), "a flat shaker is refused glasses")
	check(query(sh).get("label", "") == "Tip it out", "tip it out")
	grab(sh)
	check(sc.batch() == null, "an empty shaker again")
	# Soda and the freezer's gelato keep working (existing machines).
	var fz := place(&"ice_cream_freezer")
	check(Automation.try_insert(fz, w.spawn_item(&"gelato_tub")), "a gelato tub loaded by machine")
	var pl := w.spawn_item(&"dishware") as DishItem
	check(Automation.try_insert(fz, pl), "a plate parked for a scoop")
	await until(func(): return not pl.contents.is_empty(), 8.0)
	check(Automation.try_extract(fz) == pl and pl.content_ids() == [&"gelato"], "a scooped plate of gelato comes out")


func t_machines_bar() -> void:
	await _start(&"bar")
	print("[machines: bar]")
	_everything_on()
	# Ale tap: a keg loads the hopper; a cup only leaves with a full pour.
	var tap := place(&"ale_tap")
	check(Automation.try_insert(tap, w.spawn_item(&"ale_keg")), "a belt loads a keg into the ale tap")
	check(not Automation.try_insert(tap, w.spawn_item(&"keg")), "a lager keg doesn't fit the ale tap")
	var mug := w.spawn_item(&"dishware", {"p": 0, "m": 1}) as DishItem
	check(Automation.try_insert(tap, mug), "a cup goes under the tap")
	check(Automation.try_extract(tap) == null, "not before it's poured")
	await until(func(): return mug.content_ids().has(&"ale") and mug.quality() >= 0.95, 12.0)
	check(Automation.try_extract(tap) == mug and mug.recipe() != null and mug.recipe().id == &"ale", "a full stein of ale comes out")
	# Batter station: raw in, coated by itself, only the coated food out.
	var st := place(&"batter_station")
	var wb := st.get_component("WorkBoard") as WorkBoard
	check(not Automation.try_insert(st, w.spawn_item(&"onion")), "a whole onion isn't coated")
	check(Automation.try_insert(st, w.spawn_item(&"sausage")), "a sausage is loaded")
	check(not Automation.try_insert(st, w.spawn_item(&"onion_sliced")), "one thing at a time")
	check(Automation.try_extract(st) == null, "nothing out while it is raw")
	await until(func(): return wb.piece() != null and wb.piece().def_id == &"corn_dog", 15.0)
	var cd := Automation.try_extract(st) as FoodItem
	check(cd != null and cd.def_id == &"corn_dog" and cd.stage() == 0, "the station coated it by itself")
	# Broiler: a plate of nachos in, only melted nachos out.
	var br := place(&"broiler")
	var bare := w.spawn_item(&"dishware") as DishItem
	check(not Automation.try_insert(br, bare), "an empty plate isn't taken")
	var nachos := w.spawn_item(&"dishware", {"p": 1, "m": 0, "c": [{"id": "tortilla_chips", "ck": 0.0}, {"id": "nacho_cheese", "ck": 0.0}]}) as DishItem
	check(Automation.try_insert(br, nachos), "a plate of nachos goes under the broiler")
	check(Automation.try_extract(br) == null, "nothing until the cheese melts")
	var bp := Content.item(&"nacho_cheese").cook_profile
	await until(func(): return bp.stage_index(float(nachos.content_on(&"broil").get("ck", 0.0))) == 2, 20.0)
	check(Automation.try_extract(br) == nachos and nachos.quality() >= 0.95, "melted nachos come out (%.2f)" % nachos.quality())
	# Shaker with the bar's cocktails.
	var sh := place(&"cocktail_shaker")
	var sc := sh.get_component("Shaker") as Shaker
	for id in [&"rum", &"orange", &"cherries"]:
		check(Automation.try_insert(sh, w.spawn_item(id)), "the shaker takes %s" % id)
	await until(func(): return sc.batch() != null, 20.0)
	var glass := w.spawn_item(&"dishware", {"p": 0, "m": 1}) as DishItem
	check(not Automation.try_insert(sh, glass), "a machine can't bring the glass (A4: straining is a person's)")
	sc.ready_batch().give_portion(glass)
	check(glass.recipe() != null and glass.recipe().id == &"sunset", "strained by hand: a sunset")
	# Fried ice cream: a scoop is coated by the station, then fried for seconds only.
	var fz := place(&"ice_cream_freezer")
	check(Automation.try_insert(fz, w.spawn_item(&"vanilla_tub")), "a vanilla tub loaded by machine")
	var sc2 := w.spawn_item(&"vanilla_scoop") as FoodItem
	check(Automation.try_insert(st, sc2), "a scoop is loaded onto the batter station")
	await until(func(): return wb.piece() != null and wb.piece().def_id == &"fried_scoop", 15.0)
	var fs := Automation.try_extract(st) as FoodItem
	check(fs != null and fs.def_id == &"fried_scoop", "coated ice cream comes out of the station")
	var fryer := fixture(&"fryer")
	check(Automation.try_insert(fryer, fs), "and goes into the fryer")
	check(Automation.try_extract(fryer) == null, "the fryer keeps it until it is crisp")
	await until(func(): return fs.stage() == 1, 15.0)
	check(Automation.try_extract(fryer) == fs, "crisp: out it comes")
	# Brownie tray: baked, then cut on the stand as before.
	var oven := place(&"oven")
	var tray := w.spawn_item(&"brownie_tray") as FoodItem
	check(Automation.try_insert(oven, tray), "a brownie tray goes in the oven")
	check(Automation.try_extract(oven) == null, "it stays until fudgy")
	await until(func(): return tray.stage() == 1, 20.0)
	check(Automation.try_extract(oven) == tray, "a fudgy tray comes out")


# -----------------------------------------------------------------------------
# The Equipment tab shows only what the restaurant type can use
# -----------------------------------------------------------------------------

func t_equipment_tab() -> void:
	var rows := {
		&"diner": {"yes": ["Soup Pot", "Waffle Iron", "Blender"], "no": ["Pasta Pot", "Ale Tap", "Cocktail Shaker", "Batter Station", "Chill Cabinet", "Broiler", "Dough Board", "Milk Pan"]},
		&"coffee_shop": {"yes": ["Milk Pan", "Toaster", "Blender"], "no": ["Pasta Pot", "Ale Tap", "Cocktail Shaker", "Batter Station", "Soup Pot", "Waffle Iron", "Broiler"]},
		&"pizza_parlor": {"yes": ["Pasta Pot", "Dough Board", "Chill Cabinet", "Cocktail Shaker", "Toaster", "Dessert Stand", "Ice Cream Freezer", "Pizza Oven"],
			"no": ["Ale Tap", "Batter Station", "Broiler", "Soup Pot", "Waffle Iron", "Milk Pan", "Blender", "Mixing Bowl"]},
		&"bar": {"yes": ["Ale Tap", "Cocktail Shaker", "Batter Station", "Broiler", "Dessert Stand", "Ice Cream Freezer", "Mixing Bowl", "Pizza Oven"],
			"no": ["Pasta Pot", "Dough Board", "Chill Cabinet", "Toaster", "Soup Pot", "Waffle Iron", "Milk Pan", "Blender"]},
	}
	for fid in rows:
		await _start(fid)
		print("[equipment tab %s]" % fid)
		w.economy.earn(5000.0, "test")
		w.hud.catalog.open_for(p, "equipment")
		await wait(0.3)
		var text := _texts(w.hud.catalog._content)
		for name in rows[fid]["yes"]:
			check(text.contains(name), "%s sells a %s" % [fid, name])
		for name in rows[fid]["no"]:
			check(not text.contains(name), "%s doesn't list a %s" % [fid, name])
		check(text.contains("Counter") and text.contains("Deep Fryer"), "%s still sells the everyday kit" % fid)
		w.hud.catalog.close()
		# The supplier's daily deals never push an appliance the type can't use.
		var bad := []
		for i in 20:
			w.day.day = 1 + i
			w.build.rep_calls = i % 4
			w.build.roll_deals(false)
			for id in w.build.deals:
				if not CatalogUI.appliance_offered(Content.fixture(id), w.format):
					bad.push_back(id)
		check(bad.is_empty(), "%s: no deals on appliances it can't use %s" % [fid, bad])
