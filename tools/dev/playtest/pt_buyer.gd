class_name PlaytestBuyer
extends RefCounted
## The crew's evening and morning decisions (docs/dev/BALANCE.md, "The
## buying policy"). A stand-in for a sensible player, not an optimiser:
##
## Supplies: tomorrow's ingredients are today's use scaled to tomorrow's
## planned guests, plus a quarter, less what is in stock (the truck), or the
## same list bought at the depot market in the morning (the train). The
## station's planters grow the most-used growable ingredients.
##
## Purchases, one rule a night, in this order, keeping back a reserve (the
## next delivery plus the next rent plus $60):
## 1. dining room space, when yesterday's seats capped the day;
## 2. the cheapest dish it can learn and cook (buying the appliance it
##    needs, which a bot then unpacks in the kitchen), while the menu has room;
## 3. the cheapest open upgrade from a short list of ones that help a crew
##    by hand (UNLOCKS.md's "hands first" list), at most one level a night;
## 4. a helper (dish hand, then busser, then waiter) when a crew of one or
##    two had more than a quarter of its tables walk out two days running.
## It does not build machine lines (see BALANCE.md: not done).

const HANDS_FIRST := [&"sharp_knives", &"warm_welcome", &"pro_scrubbers", &"door_snacks", &"big_bin_bags", &"comfy_shoes",
	&"hot_burners", &"deep_racks", &"quick_bills", &"smart_uniforms", &"loyalty_card", &"more_plates", &"more_mugs",
	&"wipe_clean_tables", &"fire_safe_hoods", &"neighbourhood_ads", &"dessert_trolley", &"friendly_landlord", &"fine_china"]
const HELPERS := [&"dish_hand", &"busser", &"waiter"]
const SAFETY := 1.25

var w: GameWorld
var crew: PlaytestCrew
var enabled := true
var bought_today: Array[String] = []
var _bad_days := 0
var _last_dish_day := -9
var _last_used := {}


func setup(world: GameWorld, c: PlaytestCrew, on: bool) -> void:
	w = world
	crew = c
	enabled = on


## Units of each raw supply needed for `groups` groups, from what was used
## today (or a guess from the menu on day one).
func units_needed(groups: int) -> Dictionary:
	var used: Dictionary = w.day.stats.get("ingredients_used", {})
	var today := maxi(int(w.day.stats.get("groups_served", 0)) + int(w.day.stats.get("groups_lost", 0)), 1)
	var out := {}
	for k in used:
		if int(used[k]) > 0:
			out[StringName(k)] = ceil(float(used[k]) * float(groups) / today * SAFETY)
	# Dishes nobody ordered yet (just learned): a little of each.
	for r in RecipeManager.menu_recipes():
		for s in PlaytestCook.supplies_for(r):
			if not out.has(s):
				out[s] = maxf(3.0, float(groups) * 0.4)
	return out


func _crates(id: StringName, units: float) -> int:
	var s := Content.supply_for_item(id)
	if s == null:
		return 0
	var have := crew.stock_units(id, true)
	return clampi(int(ceil(maxf(units - have, 0.0) / maxf(s.quantity, 1))), 0, w.deliveries.order_limit())


func morning() -> void:
	bought_today.clear()
	match w.location.supply_mode:
		"market":
			# The depot market: buy what the day needs (it sells four of each).
			var groups := int(w.customers.plan_info.get("n", 6))
			var need := units_needed(groups)
			crew.market_list.clear()
			for id in need:
				var n := mini(_crates(id, float(need[id])), 4)
				if n > 0:
					crew.market_list[id] = n
		"grow":
			_plan_planters()


func _plan_planters() -> void:
	var growers := crew.with_comp("Grower")
	if growers.is_empty():
		return
	var g0 := growers[0].get_component("Grower") as Grower
	var crops := g0.crops()
	if crops.is_empty():
		return
	var need := units_needed(int(w.customers.plan_info.get("n", 6)))
	crops.sort_custom(func(a, b): return float(need.get(a, 0.0)) > float(need.get(b, 0.0)))
	crew.plant_plan.clear()
	for i in growers.size():
		crew.plant_plan[growers[i]] = crops[i % crops.size()]


## The evening: tomorrow's order, then at most one purchase. Returns what
## was spent.
func evening() -> float:
	var money0 := w.economy.money
	var tomorrow := w.customers.planned_groups(w.day.day + 1, w.economy.reputation)
	if enabled:
		await _shop(tomorrow)
		tomorrow = w.customers.planned_groups(w.day.day + 1, w.economy.reputation)
	if w.location.supply_mode == "truck":
		var need := units_needed(int(tomorrow["n"]))
		for id in need:
			var s := Content.supply_for_item(id)
			if s:
				w.deliveries.set_order(s.id, _crates(id, float(need[id])))
	return maxf(money0 - w.economy.money, 0.0)


func _reserve() -> float:
	var r := w.deliveries.order_cost() + 60.0
	if w.career.rent_applies() and w.career.rent_day(w.day.day + 1) - w.day.day <= 2:
		r += w.career.rent_amount()
	return r


func _spendable() -> float:
	return w.economy.money - _reserve()


func _shop(tomorrow: Dictionary) -> void:
	var r: Dictionary = w.day.last_results
	var lost := int(r.get("groups_lost", 0))
	var served := int(r.get("groups_served", 0))
	_bad_days = _bad_days + 1 if lost > 0 and float(lost) / maxf(lost + served, 1) > 0.25 else 0
	# 1. Seats.
	if int(tomorrow.get("wanted", 0)) > int(tomorrow.get("cap", 0)):
		var e := _cheapest_dining_room()
		if e and w.build.expansion_price(e) <= _spendable():
			if w.build.buy_expansion(e.id):
				bought_today.push_back("room:%s" % e.id)
				return
	# 2. A fridge, when the menu has more kinds of food that spoil than there
	# are cold places to keep them (or food spoiled today for want of one).
	crew.log_line("evening: spoiled_warm %d cold_short %s spendable %.0f" % [crew.spoiled_warm, _cold_short(), _spendable()])
	if (crew.spoiled_warm > 0 or _cold_short()) and w.location.supply_mode != "grow":
		var fd := Content.fixture(&"fridge")
		if fd and w.build.price_of(fd) <= _spendable() and await _install(&"fridge"):
			return
	# A learned dish that kept going wrong comes off the menu for now.
	for rid in crew.recipe_fails:
		if int(crew.recipe_fails[rid]) >= 3 and not w.orders.is_starter(rid) and w.orders.is_active(rid):
			if w.orders.set_on_menu(rid, false):
				bought_today.push_back("off:%s" % rid)
	# 3. A dish, after a good day (few walkouts), at most one every other day.
	var good_day := lost == 0 or float(lost) / maxf(lost + served, 1) < 0.15
	if good_day and w.day.day - _last_dish_day >= 2 and w.orders.active.size() < w.orders.menu_cap():
		var dish := await _learn_a_dish()
		if dish != "":
			_last_dish_day = w.day.day
			bought_today.push_back("dish:%s" % dish)
			return
	# 4. An upgrade.
	var best: UpgradeDef = null
	var best_p := INF
	for id in HANDS_FIRST:
		var u := Content.upgrade(id)
		if u == null or not w.build.upgrade_offered(u) or w.build.upgrade_lock_reason(u) != "":
			continue
		# More dishware only while there is little of it.
		if id == &"more_plates" and _dishware("plate") >= 16:
			continue
		if id == &"more_mugs" and _dishware("mug") >= 12:
			continue
		var price := w.build.upgrade_price(u)
		if price < best_p and price <= _spendable():
			best_p = price
			best = u
	if best and w.build.buy_upgrade(best.id):
		bought_today.push_back("up:%s" % best.id)
		return
	# 5. A helper for a small crew that keeps losing tables.
	if crew.bots.size() <= 2 and _bad_days >= 2:
		for id in HELPERS:
			var sd: StaffDef = Content.staff.get(id)
			var have := w.staff.workers().filter(func(x): return (x as Worker).staff_def == sd).size()
			if sd and have == 0 and sd.unlock_day <= w.day.day and sd.hire_cost + sd.daily_wage * 3.0 <= _spendable():
				if w.staff.hire(id):
					bought_today.push_back("hire:%s" % id)
					return


## Kinds of quick-spoiling food today's menu needs (under ten minutes out
## of the cold) against cold places to keep a crate.
func _cold_short() -> bool:
	var kinds := {}
	for r in RecipeManager.menu_recipes():
		for s in PlaytestCook.supplies_for(r, r.optional):
			var d := Content.item(s)
			if d and d.perishable and d.spoil_seconds * Difficulty.factor("spoil") < 1200.0:
				kinds[s] = true
	var cold := 0
	for f in crew.fixtures():
		if f.def.category == "storage" and f.primary_slot() and f.primary_slot().is_cold():
			cold += 1
	return kinds.size() > cold


## Plates (or cups) the restaurant owns: racks, sink, tables, hands.
func _dishware(kind: String) -> int:
	var n := 0
	for f in crew.fixtures():
		var r := f.get_component("DishRack") as DishRack
		if r and r.kind == kind:
			n += r.count
		var sk := f.get_component("Sink") as Sink
		if sk:
			n += (sk.dirty_plates + sk.clean_plates) if kind == "plate" else (sk.dirty_mugs + sk.clean_mugs)
	for it in w.items_in_world():
		if it is DishItem:
			n += (it as DishItem).plates if kind == "plate" else (it as DishItem).mugs
	return n


func _cheapest_dining_room() -> ExpansionDef:
	var best: ExpansionDef = null
	for e in w.build.available_expansions():
		if e.grows_room != &"" or e.starter_fixtures.filter(func(s): return String(s.get("def", "")) == "table").is_empty():
			continue
		if e.unlock_day > w.day.day + 1 or e.unlock_stars > w.build.stars_best() + 0.001:
			continue
		if best == null or e.price < best.price:
			best = e
	return best


## Learns the cheapest open cookbook dish whose appliances are here or can
## be bought and fitted tonight. Returns its id, or "".
func _learn_a_dish() -> String:
	var cands := []
	for id in w.format.cookbook:
		if w.orders.is_learned(id) or w.orders.learn_lock_reason(id) not in ["", "Not enough money"]:
			continue
		var r := Content.recipe(id)
		var missing := _missing_appliances(r)
		var cost := r.learn_price
		for fid in missing:
			var fd := Content.fixture(fid)
			cost += w.build.price_of(fd) if fd else 9999.0
		cands.push_back({"id": id, "cost": cost, "missing": missing})
	cands.sort_custom(func(a, b): return float(a["cost"]) < float(b["cost"]))
	for c in cands:
		if float(c["cost"]) > _spendable():
			continue
		var ok := true
		for fid in c["missing"]:
			if not await _install(fid):
				ok = false
				break
		if not ok:
			return ""
		crew.log_line("learn %s (missing %s, cost %.0f)" % [c["id"], c["missing"], c["cost"]])
		if w.orders.learn(StringName(c["id"])):
			return String(c["id"])
	return ""


func _missing_appliances(r: RecipeDef) -> Array:
	var out := []
	for fid in r.needs:
		if w.grid.fixtures_of(fid).filter(func(f): return not f.lifted).is_empty():
			out.push_back(fid)
	return out


## Buys `fid` and has the first bot carry the package into the kitchen and
## unpack it against a wall where it blocks nothing.
func _install(fid: StringName) -> bool:
	if not w.build.buy_fixture(fid):
		crew.log_line("can't buy %s" % fid)
		return false
	bought_today.push_back("kit:%s" % fid)
	var bot: PlaytestBot = crew.bots[0]
	var pkg: PackageItem = null
	var t := 0.0
	while t < 90.0:
		for it in w.loose_items():
			if it is PackageItem and (it as PackageItem).fixture_def() and (it as PackageItem).fixture_def().id == fid:
				pkg = it
		if pkg:
			break
		await bot.step()
		t += bot.dt()
	if pkg == null:
		return false
	if bot.held():
		await bot.clear_hands()
	if not await bot.grab(pkg, "Pick up"):
		return false
	var spot := _install_spot(Content.fixture(fid))
	crew.log_line("install %s at %s" % [fid, spot])
	if spot.is_empty():
		w.interaction._drop(bot.p)
		return false
	var stand: Vector2i = spot["stand"]
	var cell: Vector2i = spot["cell"]
	var path := bot.plan_path(stand, null)
	if not path.is_empty() or GameConst.world_to_cell(bot.p.global_position) == stand:
		await bot._follow(path, bot.p)
	bot.stop()
	await bot.step()
	var to := GameConst.cell_center(cell) - bot.p.global_position
	to.y = 0
	bot.p.facing = to.normalized()
	bot.p.rotation.y = atan2(bot.p.facing.x, bot.p.facing.z)
	await bot.react()
	var ok := w.build.try_unpack(bot.p)
	await bot.step()
	if not ok and bot.held():
		w.interaction._drop(bot.p)
	return ok


## A free kitchen cell against a wall with a free floor cell in front of it
## (the stand cell), whose taking keeps every station reachable.
func _install_spot(fd: FixtureDef) -> Dictionary:
	var g := w.grid
	var ki := -1
	for i in g.rooms.size():
		var rt = g.rooms[i].get("type", "")
		if String(g.rooms[i].get("id", "")) == "kitchen" or String(rt) in ["kitchen", "galley", "space_galley"]:
			ki = i
			break
	if ki < 0:
		return {}
	var rect: Rect2i = g.rooms[ki]["rect"]
	var dirs := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
	for z in range(rect.position.y, rect.end.y):
		for x in range(rect.position.x, rect.end.x):
			var c := Vector2i(x, z)
			if g.room_index(c) != ki or not w.build.can_place_at(c, fd):
				continue
			var walls := 0
			var stand := Vector2i(-9999, 0)
			for d in dirs:
				var n: Vector2i = c + d
				if g.wall_between(c, n) or g.room_index(n) != ki:
					walls += 1
				elif g.walkable(n) and g.fixture_at(n) == null:
					stand = n
			if walls == 0 or stand.x <= -9999:
				continue
			if _keeps_paths(c, stand):
				return {"cell": c, "stand": stand}
	return {}


## Would a fixture on `c` leave every station and the door reachable?
func _keeps_paths(c: Vector2i, from: Vector2i) -> bool:
	var g := w.grid
	for f in crew.fixtures():
		var ac := StaffBrain.access_cell(w, f, GameConst.cell_center(from))
		if ac.x <= -9999 or ac == c:
			continue
		# A cheap check: the access cell keeps a free neighbour that isn't c.
		var free_n := 0
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var n: Vector2i = ac + d
			if n != c and g.walkable(n) and not g.wall_between(ac, n):
				free_n += 1
		if free_n == 0:
			return false
	return true
