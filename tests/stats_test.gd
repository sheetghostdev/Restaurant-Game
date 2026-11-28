extends Node
## Headless test of stats, levelled upgrades and blueprints (package F4):
## sources combine, every upgrade changes the real number it claims (belt
## travel time, chop progress, tip amount...), levels, prices and gates,
## blueprints hide parts and gate orders, the catalog shows it, and levels
## and plans survive save/load (old saves too).
## Run: tools/dev/gd.sh test stats_test

var failures := 0
var checks := 0
var main: Node
var w: GameWorld
var p: PlayerCharacter
var _log: Array[String] = []

const CELLS := [Vector2i(17, 2), Vector2i(17, 3), Vector2i(17, 4), Vector2i(17, 5)]


func _ready() -> void:
	Saves.active_slot = "stats_test"
	Saves.delete()
	Engine.time_scale = 4.0
	seed(1234)
	main = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await get_tree().process_frame
	main.start_offline(false, {"location": "main_street", "format": "diner"})
	await wait(0.6)
	w = GameWorld.current
	p = w.players()[0]
	w.day.auto_open = false
	check(w.stats != null and w.get_node_or_null("Systems/Stats") == w.stats, "the Stats node lives under Systems")
	t_sources()
	t_levels_and_prices()
	t_gates()
	await t_blueprints()
	t_effects()
	await t_service_effects()
	t_network()
	await t_save_load()
	t_old_saves()
	print("")
	print("==== %d checks, %d failures ====" % [checks, failures])
	for l in _log:
		print(l)
	Saves.delete()
	Engine.time_scale = 1.0
	get_tree().quit(1 if failures > 0 else 0)


func check(cond: bool, msg: String) -> void:
	checks += 1
	if cond:
		print("  ok   ", msg)
	else:
		failures += 1
		print("  FAIL ", msg)
		_log.push_back("FAIL: " + msg)


func near(a: float, b: float, eps := 0.001) -> bool:
	return absf(a - b) <= eps * maxf(1.0, absf(b))


func wait(sec: float) -> void:
	await get_tree().create_timer(sec).timeout


func frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


## Plenty of money, a later day and enough stars for anything.
func rich() -> void:
	w.economy.money = 100000.0
	w.day.day = 6
	w.economy.reputation = 4.5


## Buys one level and says so.
func buy(id: StringName) -> bool:
	var ok := w.build.buy_upgrade(id)
	if not ok:
		print("  (could not buy %s: %s)" % [id, w.build.upgrade_lock_reason(Content.upgrade(id))])
	return ok


## A fresh fixture on the test cells (whatever stood there is removed).
func place(def_id: StringName, cell: Vector2i, rot := 0) -> Fixture:
	var old := w.grid.fixture_at(cell)
	if old:
		w.despawn(old)
	return w.spawn_fixture(def_id, cell, rot)


func clear_cells() -> void:
	for c in CELLS:
		var f := w.grid.fixture_at(c)
		if f:
			w.despawn(f)


# -----------------------------------------------------------------------------

func t_sources() -> void:
	print("[sources]")
	var s := w.stats
	var fired := [0]
	var cb := func(): fired[0] += 1
	s.changed.connect(cb)
	check(s.mul(&"nothing") == 1.0 and s.add(&"nothing") == 0.0, "unknown stats are neutral (×1, +0)")
	s.set_source(&"test:a", {&"belt_speed": {"mul": 1.5}, &"bin_capacity": {"add": 2}})
	s.set_source(&"test:b", {&"belt_speed": {"mul": 2.0}, &"bin_capacity": {"add": 3.0}})
	check(near(s.mul(&"belt_speed"), 3.0) and near(s.add(&"bin_capacity"), 5.0), "multipliers multiply (1.5 × 2 = %.2f), additions add (2 + 3 = %.1f)" % [s.mul(&"belt_speed"), s.add(&"bin_capacity")])
	s.set_source(&"test:b", {"belt_speed": {"mul": 0.5}})
	check(near(s.mul(&"belt_speed"), 0.75) and near(s.add(&"bin_capacity"), 2.0), "setting a source again replaces it (string keys are fine)")
	s.clear_source(&"test:a")
	check(near(s.mul(&"belt_speed"), 0.5) and s.add(&"bin_capacity") == 0.0, "clearing a source removes only its part")
	s.set_source(&"test:c", {&"tips": {"mul": 1.2}})
	s.clear_sources("test:")
	check(s.mul(&"belt_speed") == 1.0 and s.mul(&"tips") == 1.0 and not s.sources.keys().any(func(k): return String(k).begins_with("test:")), "clearing by prefix removes the lot")   # (the crew-size source stays: P1)
	check(fired[0] == 6, "changed fires once per real change (%d)" % fired[0])
	s.clear_source(&"never_there")
	check(fired[0] == 6, "and not for nothing")
	s.changed.disconnect(cb)
	check(Stats.mul_of(null, &"belt_speed") == 1.0 and Stats.add_of(null, &"bin_capacity") == 0.0, "no world: neutral")
	check(Stats.describe(&"belt_speed", 1.25) == "belts run 25% faster" and Stats.describe(&"supply_price", 0.9) == "supplies cost 10% less" and Stats.describe(&"bin_capacity", 1.0, 4.0) == "bins hold 4 more", "stats read in plain words")


func t_levels_and_prices() -> void:
	print("[levels and prices]")
	var hb := Content.upgrade(&"hot_burners")
	check(hb != null and hb.max_level == 3 and hb.price_for(1) == 120.0 and hb.price_for(2) == 340.0 and hb.price_for(3) == 1100.0, "Hotter Burners: three levels at $120, $340, $1,100")
	w.economy.money = 5000.0
	var m0 := w.economy.money
	check(w.build.upgrade_price(hb) == 120.0 and buy(&"hot_burners") and w.build.upgrade_level(&"hot_burners") == 1, "bought level 1")
	check(near(w.economy.money, m0 - 120.0), "it cost $120")
	check(near(w.stats.mul(&"cook_speed"), 1.12), "food cooks 12%% faster (×%.2f)" % w.stats.mul(&"cook_speed"))
	check(w.build.upgrade_price(hb) == 340.0 and buy(&"hot_burners") and buy(&"hot_burners"), "levels 2 and 3")
	check(near(w.economy.money, m0 - 1560.0) and near(w.stats.mul(&"cook_speed"), 1.36), "paid $1,560 in all; ×%.2f" % w.stats.mul(&"cook_speed"))
	check(not w.build.buy_upgrade(&"hot_burners") and w.build.upgrade_level(&"hot_burners") == 3 and w.build.upgrade_lock_reason(hb) == "Fully upgraded", "no level 4")
	check(hb.describe_level(2) == "Food cooks 24% faster", "level words: %s" % hb.describe_level(2))
	# Unlimited grants: the existing plate and cup upgrades.
	var rack := w.grid.fixtures_of(&"plate_rack")[0].get_component("DishRack") as DishRack
	var before := rack.count
	w.economy.money = 1000.0
	check(buy(&"more_plates") and buy(&"more_plates") and rack.count == before + 12, "Six More Plates, twice: +12 plates on the rack (%d → %d)" % [before, rack.count])
	check(w.build.upgrade_level(&"more_plates") == 2 and w.build.upgrade_price(Content.upgrade(&"more_plates")) == 40.0, "bought again and again at $40")
	var mug := w.grid.fixtures_of(&"mug_rack")[0].get_component("DishRack") as DishRack
	var mb := mug.count
	check(buy(&"more_mugs") and mug.count == mb + 4, "Four More Cups: +4 cups")
	var cats := {}
	for u in Content.upgrades.values():
		if (u as UpgradeDef).max_level != 0:
			cats[u.category] = int(cats.get(u.category, 0)) + 1
	var levelled := 0
	for c in cats:
		levelled += int(cats[c])
	check(levelled >= 14 and cats.size() == 6, "%d levelled upgrades across all six families %s" % [levelled, cats])
	for u in Content.upgrades.values():
		var ud := u as UpgradeDef
		if ud.unlimited():
			continue
		for stat in ud.effects:
			if not Stats.WORDS.has(StringName(stat)):
				check(false, "%s changes %s, which has no words" % [ud.id, stat])
		if ud.describe_level(1) == "":
			check(false, "%s says nothing about level 1" % ud.id)
	var affordable := Content.upgrades.values().filter(func(u): return u.price_for(1) <= 100.0)
	check(affordable.size() >= 5, "something affordable on a day-one budget (%d upgrades at $100 or less)" % affordable.size())


func t_gates() -> void:
	print("[gates]")
	w.day.day = 1
	w.economy.reputation = 1.0
	w.economy.money = 5000.0
	var su := Content.upgrade(&"smart_uniforms")
	check(w.build.upgrade_lock_reason(su) == "Needs 1.5★" and not w.build.buy_upgrade(&"smart_uniforms"), "Smart Uniforms needs 1.5★ (at 1★: \"%s\")" % w.build.upgrade_lock_reason(su))
	w.economy.reputation = 1.6
	check(w.build.upgrade_lock_reason(su) == "" and buy(&"smart_uniforms"), "and can be bought at 1.6★")
	var qb := Content.upgrade(&"quick_bills")
	check(w.build.upgrade_lock_reason(qb) == "From day 3", "Quick Bills waits for day 3")
	w.day.day = 3
	check(w.build.upgrade_lock_reason(qb) == "Needs Warm Welcome level 1" and not w.build.buy_upgrade(&"quick_bills"), "then needs Warm Welcome (\"%s\")" % w.build.upgrade_lock_reason(qb))
	check(buy(&"warm_welcome") and buy(&"quick_bills"), "Warm Welcome first, then Quick Bills")
	var sc := Content.upgrade(&"staff_canteen")
	w.economy.reputation = 2.2
	check(w.build.upgrade_lock_reason(sc) == "Needs Staff Training level 1", "Staff Canteen needs Staff Training")
	var bg := Content.upgrade(&"belt_gearbox")
	check(w.build.upgrade_lock_reason(bg) == "Needs the Conveyor Belt plans" and not w.build.buy_upgrade(&"belt_gearbox"), "Belt Gearbox needs the belt plans")
	check(not w.build.buy_upgrade(&"no_such_upgrade"), "unknown upgrades are refused")
	w.economy.money = 10.0
	check(not w.build.buy_upgrade(&"sharp_knives") and w.build.upgrade_level(&"sharp_knives") == 0, "no money, no knives")


func catalog_text() -> String:
	var out: Array[String] = []
	_collect_text(w.hud.catalog._content, out)
	return "\n".join(out)


func _collect_text(n: Node, out: Array[String]) -> void:
	for c in n.get_children():
		if c is Label:
			out.push_back((c as Label).text)
		elif c is Button:
			out.push_back((c as Button).text)
		_collect_text(c, out)


func t_blueprints() -> void:
	print("[blueprints]")
	w.day.day = 1
	w.economy.reputation = 1.0
	w.economy.money = 5000.0
	var conv := Content.fixture(&"conveyor")
	check(conv.blueprint == &"bp_conveyor" and Content.fixture(&"grabber").blueprint == &"bp_grabber" and Content.fixture(&"auto_chopper").blueprint == &"bp_auto_chopper", "the three machine parts are tied to their plans")
	check(Array(Content.blueprint(&"bp_grabber").requires) == [&"bp_conveyor"] and Array(Content.blueprint(&"bp_auto_chopper").requires) == [&"bp_grabber"], "a small tree: belt, then arm, then chopper")
	check(not w.build.fixture_unlocked(conv) and not w.build.buy_fixture(&"conveyor"), "no belts without their plans")
	w.day.day = 5
	var leaked := false
	for i in 12:
		w.build.roll_deals(false)
		for id in w.build.deals:
			if not w.build.fixture_unlocked(Content.fixture(id)):
				leaked = true
	check(not leaked, "parts without plans are never on special")
	w.day.day = 1
	var hud_cat: CatalogUI = w.hud.catalog
	hud_cat.open_for(p, "equipment")
	await frames(2)
	check(not catalog_text().contains("Conveyor Belt") and catalog_text().contains("Workshop"), "the catalog hides the belt and points to the Workshop")
	check(get_viewport().gui_get_focus_owner() != null and hud_cat._content.is_ancestor_of(get_viewport().gui_get_focus_owner()), "keyboard focus starts on a catalog button")
	check(w.build.blueprint_lock_reason(Content.blueprint(&"bp_conveyor")) == "From day 2" and not w.build.buy_blueprint(&"bp_conveyor"), "belt plans from day 2")
	w.day.day = 2
	var m0 := w.economy.money
	check(w.build.buy_blueprint(&"bp_conveyor") and w.build.has_blueprint(&"bp_conveyor") and near(w.economy.money, m0 - 40.0), "bought the belt plans for $40")
	await frames(3)
	check(catalog_text().contains("Conveyor Belt"), "the belt appears in the open catalog")
	check(w.build.buy_fixture(&"conveyor"), "and can be ordered")
	check(not w.build.buy_blueprint(&"bp_conveyor"), "plans are bought once")
	var gp := Content.blueprint(&"bp_grabber")
	check(w.build.blueprint_lock_reason(gp) == "", "arm plans are for sale from day 2 with no rating needed")
	var bs := Content.blueprint(&"bp_buffer_shelf")
	w.day.day = 3
	check(w.build.blueprint_lock_reason(bs) == "Needs 1.5★", "buffer shelf plans need 1.5★")
	w.economy.reputation = 1.6
	check(w.build.blueprint_lock_reason(bs) == "" and not w.build.buy_fixture(&"buffer_shelf") and not w.build.buy_fixture(&"grabber"), "then they're for sale, and the parts still aren't")
	var ac := Content.blueprint(&"bp_auto_chopper")
	w.day.day = 3
	w.economy.reputation = 2.5
	check(w.build.blueprint_lock_reason(ac) == "Needs the Grabber Arm plans" and not w.build.buy_blueprint(&"bp_auto_chopper"), "chopper plans need the arm plans first")
	hud_cat._select("workshop")
	await frames(2)
	var txt := catalog_text()
	check(txt.contains("Moving") and txt.contains("Making") and txt.contains("Next up: the "), "the Workshop draws the branches and says what's next")
	check(w.build.buy_blueprint(&"bp_grabber") and w.build.buy_blueprint(&"bp_auto_chopper"), "bought the arm and chopper plans")
	# The rest of the machine tree (package A1's parts).
	rich()
	w.day.day = 20   # hook: A2, U1 (the plans go up to day 14 and 4★, six steps deep)
	for pass_n in 6:   # plans that need other plans come in a later pass
		for b in Content.blueprints.values():
			if not w.build.has_blueprint((b as BlueprintDef).id):
				w.build.buy_blueprint((b as BlueprintDef).id)
	hud_cat._select("workshop")
	await frames(3)
	check(catalog_text().contains("own every plan"), "the Workshop says when everything is owned")
	check(w.build.buy_fixture(&"grabber") and w.build.buy_fixture(&"auto_chopper"), "arms and choppers can be ordered")
	hud_cat._select("upgrades")
	hud_cat.set_upgrade_filter("all")
	await frames(2)
	txt = catalog_text()
	check(txt.contains("Kitchen") and txt.contains("Machines") and txt.contains("3/3") and txt.contains("Fully upgraded"), "the Upgrades tab groups families and shows levels")
	check(txt.contains("Next level: tips are 20% bigger"), "and what the next level does")
	hud_cat.close()


## Each upgrade measurably changes what it says: measure, buy one level,
## measure again. Everything is ticked by hand inside one frame, so the
## running game can't interfere.
func t_effects() -> void:
	print("[effects]")
	rich()
	clear_cells()
	# Belt speed: the real time an item takes to cross a belt.
	var belt := place(&"conveyor", CELLS[1], 0)
	var dst := place(&"counter", CELLS[2], 0)
	var travel := func() -> float:
		var it := w.spawn_item(&"bun", {}, {"slot": [belt.net_id, 0]})
		var cv := belt.get_component("Conveyor") as Conveyor
		cv.t = 0.0
		var t := 0.0
		while belt.primary_slot().item != null and t < 10.0:
			cv.machine_tick(0.01)   # machines tick from the registry (A1)
			t += 0.01
		w.despawn(it)
		return t
	var t0: float = travel.call()
	check(buy(&"belt_gearbox"), "bought the Belt Gearbox")
	var t1: float = travel.call()
	check(near(t0, 1.1, 0.02) and near(t1, 1.1 / 1.25, 0.02), "a bun crosses a belt in %.2fs, then %.2fs (1.1s / 1.25)" % [t0, t1])
	w.despawn(belt)
	w.despawn(dst)
	# Arm speed.
	var arm := place(&"grabber", CELLS[1], 0)
	var gr := arm.get_component("Grabber") as Grabber
	var i0 := gr.interval
	w.build.buy_blueprint(&"bp_grabber")
	check(buy(&"servo_motors"), "bought Servo Motors")
	check(near(i0, 1.4) and near(gr.interval, 1.4 / 1.2), "a grabber swings every %.2fs, then %.2fs" % [i0, gr.interval])
	w.despawn(arm)
	# Cook speed (Hotter Burners is already level 3 from the price test).
	var grill := place(&"grill", CELLS[1], 0)
	var patty := w.spawn_item(&"patty", {}, {"slot": [grill.net_id, 0]}) as FoodItem
	var ck := grill.get_component("Cooker") as Cooker
	patty.cook = 0.0
	ck.server_tick(1.0)
	var rate := Content.item(&"patty").cook_profile.rate
	check(near(patty.cook, rate * 1.36), "a patty cooks %.4f a second, not %.4f (×1.36)" % [patty.cook, rate])
	w.despawn(patty)
	# Fire spread and repairs, on the same grill.
	var fl := grill.get_component("Flammable") as Flammable
	fl.ignite()
	fl._spread_t = 0.0
	fl.server_tick(1.0)
	var s0 := fl._spread_t
	check(buy(&"fire_safe_hoods"), "bought Fire-safe Hoods")
	fl._spread_t = 0.0
	fl.server_tick(1.0)
	check(near(s0, 1.0) and near(fl._spread_t, 0.75), "a fire creeps toward its neighbour %.2f, then %.2f a second" % [s0, fl._spread_t])
	fl.extinguish(99.0)
	var br := grill.get_component("Breakable") as Breakable
	br.break_down()
	br.perform(p, GameConst.Verb.USE, 0.5)
	var r0 := br.progress
	check(buy(&"pro_toolkit"), "bought the Pro Toolkit")
	br.progress = 0.0
	br.perform(p, GameConst.Verb.USE, 0.5)
	check(r0 > 0.0 and near(br.progress / r0, 1.3), "repairs: %.3f, then %.3f per half second (×1.3)" % [r0, br.progress])
	br.fix()
	w.despawn(grill)
	# Chop speed (by hand) and auto-chop speed.
	var board := place(&"cutting_board", CELLS[1], 0)
	var lettuce := w.spawn_item(&"lettuce", {}, {"slot": [board.net_id, 0]}) as FoodItem
	var pr := board.get_component("Processor") as Processor
	pr.perform(p, GameConst.Verb.USE, 0.1)
	var c0 := lettuce.chop
	lettuce.chop = 0.0
	check(buy(&"sharp_knives"), "bought Sharp Knives")
	pr.perform(p, GameConst.Verb.USE, 0.1)
	check(c0 > 0.0 and near(lettuce.chop / c0, 1.2), "chopping: %.3f, then %.3f per tenth of a second (×1.2)" % [c0, lettuce.chop])
	w.despawn(lettuce)
	w.despawn(board)
	var chopper := place(&"auto_chopper", CELLS[1], 0)
	var tomato := w.spawn_item(&"tomato", {}, {"slot": [chopper.net_id, 0]}) as FoodItem
	var apr := chopper.get_component("Processor") as Processor
	apr.server_tick(0.5)
	var a0 := tomato.chop
	tomato.chop = 0.0
	w.build.buy_blueprint(&"bp_auto_chopper")
	check(buy(&"hardened_blades"), "bought Hardened Blades")
	apr.server_tick(0.5)
	check(near(a0, 0.5 * apr.auto_speed) and near(tomato.chop / a0, 1.3), "an auto-chopper: %.3f, then %.3f per half second (×1.3)" % [a0, tomato.chop])
	w.despawn(tomato)
	w.despawn(chopper)
	# Washing up: the sink by hand and the dishwasher.
	var sink := place(&"sink", CELLS[1], 0)
	var sk := sink.get_component("Sink") as Sink
	sk.dirty_plates = 3
	sk.progress = 0.0
	sk.perform(p, GameConst.Verb.USE, 0.2)
	var w0 := sk.progress
	sk.progress = 0.0
	var dw := place(&"dishwasher", CELLS[2], 0)
	var dws := dw.get_component("Dishwasher") as Dishwasher
	dws.state = Dishwasher.State.RUNNING
	dws.t = 0.0
	dws.server_tick(1.0)
	var d0 := dws.t
	check(buy(&"pro_scrubbers"), "bought Pro Scrubbers")
	sk.perform(p, GameConst.Verb.USE, 0.2)
	dws.t = 0.0
	dws.server_tick(1.0)
	check(w0 > 0.0 and near(sk.progress / w0, 1.2) and near(d0, 1.0) and near(dws.t, 1.2), "washing: sink %.3f → %.3f, dishwasher %.2f → %.2f a second" % [w0, sk.progress, d0, dws.t])
	dws.state = Dishwasher.State.LOADING
	w.despawn(sink)
	w.despawn(dw)
	# Bin capacity.
	var bin := place(&"trash_bin", CELLS[1], 0)
	var tb := bin.get_component("TrashBin") as TrashBin
	var b0 := tb.capacity
	check(buy(&"big_bin_bags") and buy(&"big_bin_bags"), "bought Bigger Bin Bags twice")
	check(b0 == 12 and tb.capacity == 20, "a bin holds %d, then %d" % [b0, tb.capacity])
	w.despawn(bin)
	# Spoilage: a crate on the warm dock, and a loose patty.
	var crate := w.spawn_crate(&"supply_beef", 4, {"floor": [21.5, 0.0, 7.5, 0.0]})
	var loose := w.spawn_item(&"patty", {}, {"floor": [20.5, 0.0, 7.5, 0.0]})
	crate.spoil_time = 0.0
	loose.spoil_time = 0.0
	crate.server_tick(10.0)
	loose.server_tick(10.0)
	var sp0 := crate.spoil_time
	var sl0 := loose.spoil_time
	check(buy(&"ice_packs"), "bought Ice Packs")
	crate.spoil_time = 0.0
	loose.spoil_time = 0.0
	crate.server_tick(10.0)
	loose.server_tick(10.0)
	check(sp0 > 0.0 and near(crate.spoil_time / sp0, 0.85) and near(loose.spoil_time / sl0, 0.85), "food out of the cold ages %.2fs, then %.2fs in 10s" % [sp0, crate.spoil_time])
	w.despawn(crate)
	w.despawn(loose)
	# Supplier prices and the rush surcharge, paid for real.
	var beef := Content.supply(&"supply_beef")
	w.deliveries.order.clear()
	w.deliveries.set_order(&"supply_beef", 2)
	var oc0 := w.deliveries.order_cost()
	var m0 := w.economy.money
	w.deliveries.rush_order(&"supply_beef", 1)
	var rush0 := m0 - w.economy.money
	check(near(oc0, beef.price * 2.0) and near(rush0, beef.price * 1.5), "beef: $%.2f for two, $%.2f rushed" % [oc0, rush0])
	check(buy(&"loyalty_card") and buy(&"loyalty_card"), "Supplier Loyalty Card, level 2")
	check(buy(&"courier_contract"), "and the Courier Contract")
	m0 = w.economy.money
	w.deliveries.rush_order(&"supply_beef", 1)
	var rush1 := m0 - w.economy.money
	check(near(w.deliveries.order_cost(), beef.price * 2.0 * 0.9), "two crates now cost $%.2f (10%% less)" % w.deliveries.order_cost())
	check(near(rush1, beef.price * 0.9 * (1.0 + 0.5 * 0.7)), "a rushed crate costs $%.2f (surcharge 35%%, not 50%%)" % rush1)
	w.deliveries.order.clear()
	w.deliveries.pending.clear()
	# Staff: speed and wages.
	w.economy.money = 100000.0
	check(w.staff.hire(&"dish_hand"), "hired a dish hand")
	var worker := w.staff.workers()[0] as Worker
	var ws0 := worker.work_speed
	var wk0 := worker.speed
	m0 = w.economy.money
	w.staff.pay_wages()
	var wage0 := m0 - w.economy.money
	check(buy(&"staff_training"), "bought Staff Training")
	check(near(ws0, 0.6) and near(worker.work_speed, 0.66) and near(worker.speed, wk0 * 1.1), "the dish hand works at %.2f, then %.2f, and walks 10%% faster" % [ws0, worker.work_speed])
	check(buy(&"staff_canteen"), "bought the Staff Canteen")
	m0 = w.economy.money
	w.staff.pay_wages()
	check(near(wage0, 35.0) and near(m0 - w.economy.money, 31.5), "wages: $%.2f, then $%.2f" % [wage0, m0 - w.economy.money])
	w.staff.dismiss(worker)
	clear_cells()


## Guests: patience, tips, eating time and mess, through a real table.
func t_service_effects() -> void:
	print("[service effects]")
	rich()
	w.debug_command("start_service", [])
	await wait(0.3)
	var g := w.customers.spawn_group(Content.archetype(&"traveler"), true)
	g._set_wait(100.0)
	var p0 := g._wait_total
	var lvl := w.build.upgrade_level(&"warm_welcome")
	check(buy(&"warm_welcome"), "Warm Welcome, level %d" % (lvl + 1))
	g._set_wait(100.0)
	check(near(g._wait_total / p0, (1.0 + 0.1 * (lvl + 1)) / (1.0 + 0.1 * lvl)), "a guest's patience: %.1fs, then %.1fs" % [p0, g._wait_total])
	var t := 0.0
	while g.state != CustomerGroup.State.READY and t < 40.0:
		await wait(0.5)
		t += 0.5
	check(g.state == CustomerGroup.State.READY, "a traveller sat down (%.0fs)" % t)
	if g.state != CustomerGroup.State.READY:
		return
	g.take_order(p)
	var m := g.members[0]
	var table: Fixture = g.tables[0]
	var cm := w.customers
	var o: Dictionary = m.orders[0]
	var r := Content.recipe(o["recipe"])
	var dish := _make_perfect(r, o.get("extras", []))
	p.hold(dish)
	m.eat_left = 0.0
	check(g.serve(p, dish, table), "served %s" % r.display_name)
	var sat: float = o["satisfaction"]
	var tips_now := w.stats.mul(&"tips")
	var expect_tip: float = float(o["price"]) * 0.25 * g.archetype.tip * sat * sat * (1.0 + w.day.tip_bonus() + cm.decor_bonus("tips")) * w.day.tips_mult()
	check(near(tips_now, 1.1) and near(float(o["tip"]), expect_tip * 1.1), "the tip is $%.2f: Smart Uniforms add 10%% to $%.2f" % [o["tip"], expect_tip])
	var expect_eat: float = r.eat_time / g.archetype.eat_speed / (1.0 + cm.decor_bonus("eat_speed"))
	check(near(m.eat_total, expect_eat / 1.08), "eating takes %.2fs instead of %.2fs (Quick Bills)" % [m.eat_total, expect_eat])
	# Mess: the same 200 dice rolls, before and after Wipe-clean Tables.
	var st := table.get_component("SeatingTable") as SeatingTable
	var count := func() -> int:
		var n := 0
		for i in 200:
			seed(1000 + i)
			st.messy = false
			g._pay()
			n += 1 if st.messy else 0
		return n
	var n0: int = count.call()
	check(buy(&"wipe_clean_tables") and buy(&"wipe_clean_tables"), "Wipe-clean Tables, level 2")
	var n1: int = count.call()
	check(n0 >= 10 and n1 < n0 and n1 >= int(n0 * 0.55), "messy tables in 200 meals: %d, then %d (30%% less likely)" % [n0, n1])
	st.messy = false
	seed(1234)


func _make_perfect(r: RecipeDef, extras: Array = []) -> DishItem:
	var contents := []
	for id in r.required + extras:
		var d := Content.item(id)
		var ckv := 0.0
		if d.cook_profile:
			var pr := d.cook_profile
			ckv = (pr.stage_ends[pr.perfect_stage - 1] + pr.stage_ends[pr.perfect_stage]) * 0.5
		contents.push_back({"id": String(id), "ck": ckv})
	return w.spawn_item(&"dishware", {"p": 0 if r.container == "mug" else 1, "m": 1 if r.container == "mug" else 0, "c": contents}) as DishItem


## What clients get: the stats and the purchases, through the same data the
## replicator ships.
func t_network() -> void:
	print("[network]")
	var sd: Dictionary = w.replicator.shared.get(&"stats", {})
	var other := Stats.new()
	other.apply_shared(sd)
	var same := not sd.is_empty()
	for stat in [&"cook_speed", &"belt_speed", &"tips", &"supply_price", &"bin_capacity"]:
		same = same and near(other.mul(stat), w.stats.mul(stat)) and near(other.add(stat), w.stats.add(stat))
	check(same, "a client's stats match the host's (cook ×%.2f, bins +%d)" % [other.mul(&"cook_speed"), int(other.add(&"bin_capacity"))])
	other.free()
	var ud: Dictionary = w.replicator.shared.get(&"upgrades", {})
	var bm := BuildManager.new()
	var fired := [0]
	bm.purchases_changed.connect(func(): fired[0] += 1)
	bm.apply_shared_upgrades(ud)
	check(bm.upgrade_level(&"hot_burners") == 3 and bm.has_blueprint(&"bp_grabber") and fired[0] == 1, "a client's catalog sees levels and plans")
	bm.free()


func t_save_load() -> void:
	print("[save and load]")
	var levels := w.build.upgrades.duplicate()
	var plans := w.build.blueprints.duplicate()
	var cook := w.stats.mul(&"cook_speed")
	var bins := w.stats.add(&"bin_capacity")
	# Saves only happen at safe points: step the day on to one.
	for i in 4:
		if Saves.can_save_now(w):
			break
		w.debug_command("end_service", [])
		await wait(0.3)
	w.build.rep_calls = 2
	w.build.roll_deals(false)
	var deals := w.build.deals.duplicate()
	check(Saves.save_game(w), "saved")
	main.start_offline(true)
	await wait(0.8)
	w = GameWorld.current
	p = w.players()[0]
	check(w.build.rep_calls == 2 and w.build.deals == deals and not deals.is_empty(), "the rep's calls and today's deals came back (%d calls, %d deals)" % [w.build.rep_calls, w.build.deals.size()])
	check(w.build.upgrades == levels, "upgrade levels came back (%d upgrades)" % levels.size())
	check(w.build.blueprints == plans, "and the plans")
	check(near(w.stats.mul(&"cook_speed"), cook) and near(w.stats.add(&"bin_capacity"), bins), "stats were rebuilt from them (cook ×%.2f, bins +%d)" % [w.stats.mul(&"cook_speed"), int(w.stats.add(&"bin_capacity"))])
	check(w.build.fixture_unlocked(Content.fixture(&"auto_chopper")), "owned plans still unlock their parts")


func t_old_saves() -> void:
	print("[old saves]")
	w.build.load_data({})
	check(w.build.rep_calls == 2, "an old save without deals leaves the rep's calls alone")
	check(w.build.upgrades.is_empty() and w.stats.mul(&"cook_speed") == 1.0, "{} loads: nothing owned, stats neutral")
	w.build.load_data({"upgrades": {"extra_plates": 1}})
	check(w.build.upgrade_level(&"more_plates") == 1, "an old {\"upgrades\": {\"extra_plates\": 1}} loads as one More Plates")
	w.build.load_data({"upgrades": {"more_plates": 3, "more_mugs": 1, "gone_upgrade": 2}})
	check(w.build.upgrade_level(&"more_plates") == 3 and w.build.upgrade_level(&"more_mugs") == 1 and not w.build.upgrades.has(&"gone_upgrade"), "old repeat counts become levels; unknown ids are skipped")
	w.build.load_data({"upgrades": {"hot_burners": 9}, "blueprints": ["bp_conveyor", "bp_nonsense"]})
	check(w.build.upgrade_level(&"hot_burners") == 3 and Array(w.build.blueprints) == [&"bp_conveyor"], "levels are capped and unknown plans skipped")
	# A save from before plans: the machines already built keep theirs.
	clear_cells()
	var belt := place(&"conveyor", CELLS[1], 0)
	w.build.load_data({"upgrades": {}})
	check(w.build.has_blueprint(&"bp_conveyor") and not w.build.has_blueprint(&"bp_grabber"), "a pre-plans save with a belt keeps the belt plans")
	w.despawn(belt)
	var chop := place(&"auto_chopper", CELLS[1], 0)
	w.build.load_data({"upgrades": {}})
	check(w.build.has_blueprint(&"bp_auto_chopper") and w.build.has_blueprint(&"bp_grabber") and w.build.has_blueprint(&"bp_conveyor"), "and one with an auto-chopper keeps the whole branch")
	w.despawn(chop)
