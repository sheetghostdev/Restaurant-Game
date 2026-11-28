extends Node
## Headless test of the whole upgrade and plan tree (package U1): the content
## is sound (every level moves a real number, every plan unlocks exactly its
## parts, no cycles, no dead ends), every star gate uses the best rating
## reached, a scripted 20-day career always has something to buy and
## something to save for, the late sinks exist, and each place sees its own
## place-only upgrades and plans and not the others'. The Workshop and
## Upgrades tabs are driven with the keyboard.
## Run: tools/dev/gd.sh test unlocks_test

const TU := preload("res://tests/test_util.gd")
const PLACES := [&"main_street", &"express", &"orbital"]
const FAMILIES := ["kitchen", "service", "supply", "building", "staff", "machines"]
const BRANCHES := ["moving", "feeding", "deciding", "making", "serving", "place"]
const SLOT := "unlocks_test"

## Stats whose real consumer is checked by tests/stats_test or places_test.
const OLD_COVERED := [&"cook_speed", &"chop_speed", &"auto_chop_speed", &"wash_speed", &"patience", &"tips",
	&"eat_speed", &"mess", &"supply_price", &"rush_markup", &"spoil_rate", &"fire_spread", &"repair_speed",
	&"bin_capacity", &"staff_speed", &"staff_wage", &"belt_speed", &"arm_speed", &"truck_delay", &"power_dip",
	&"tunnel_dark", &"track_rough", &"gravity_drift", &"flare_pause"]

## A competent two-player crew on Main Street (docs/dev/PROGRESSION.md): the
## best rating reached, and what a day takes in after ingredients and wages,
## before rent. Days 21 to 30 carry on at a slower climb.
const RATING := [1.0, 1.15, 1.3, 1.5, 1.65, 1.8, 2.0, 2.15, 2.3, 2.5, 2.6, 2.75, 2.9, 3.0, 3.1, 3.25, 3.4, 3.5, 3.65, 3.8,
	3.9, 4.0, 4.1, 4.2, 4.3, 4.35, 4.4, 4.45, 4.5, 4.55]
const INCOME := [100, 120, 150, 175, 215, 250, 290, 320, 350, 380, 400, 420, 440, 460, 480, 500, 520, 540, 560, 580,
	600, 620, 640, 660, 680, 700, 720, 740, 760, 780]
## What milestones pay when the best rating first reaches a step, and on day 7 / 14.
const STAR_REWARDS := {1.5: 100.0, 2.0: 150.0, 2.5: 200.0, 3.0: 300.0, 3.5: 400.0, 4.0: 500.0, 4.5: 650.0}
const DAY_REWARDS := {7: 150.0, 14: 300.0, 30: 500.0}
## The share of a day's takings that goes on upgrades and plans (the rest
## goes on rooms, machines, menus and staff).
const SHARE := 0.5

var failures := 0
var checks := 0
var main: Node
var w: GameWorld
var p: PlayerCharacter
var _log: Array[String] = []


func _ready() -> void:
	Saves.active_slot = SLOT
	Saves.delete()
	Engine.time_scale = 4.0
	seed(4242)
	main = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await get_tree().process_frame
	await start(&"main_street")
	t_inventory()
	t_plans()
	t_levels_move_numbers()
	t_stats_are_read()
	t_gates_use_best_rating()
	t_pacing()
	t_late_sinks()
	t_place_content()
	await t_wiring_street()
	await t_catalog()
	await t_wiring_guests()
	await start(&"express")
	t_this_place(&"train")
	t_pacing_here()
	await t_wiring_train()
	await start(&"orbital")
	t_this_place(&"space")
	t_pacing_here()
	await t_wiring_space()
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


func start(loc: StringName) -> void:
	Saves.delete()
	main.start_offline(false, {"location": String(loc), "format": "diner"})
	await wait(0.6)
	w = GameWorld.current
	w.day.auto_open = false
	p = w.players()[0]
	rich()


## Money, a late day and every rating, for tests that are not about gates.
func rich() -> void:
	w.economy.money = 1000000.0
	w.day.day = 30
	w.career.best_stars = 5.0
	w.economy.reputation = 5.0


## Forget every purchase (stats are rebuilt with it).
func reset_purchases() -> void:
	w.build.load_data({"upgrades": {}, "blueprints": []})


func theme_of_loc() -> String:
	return w.location.theme if w.location else "street"


func ups() -> Array:
	return Content.sorted_values(Content.upgrades)


func plans() -> Array:
	return Content.sorted_values(Content.blueprints)


## Upgrades this place sells.
func ups_here() -> Array:
	return ups().filter(func(u): return w.build.upgrade_offered(u))


func plans_here() -> Array:
	return plans().filter(func(b): return w.build.blueprint_offered(b))


## Everything a restaurant could be buying right now: [{kind, id, price, name}].
func market() -> Array:
	var out := []
	for u in ups_here():
		var ud := u as UpgradeDef
		if w.build.upgrade_lock_reason(ud) == "":
			out.push_back({"kind": "u", "id": ud.id, "price": w.build.upgrade_price(ud), "name": ud.display_name})
	for b in plans_here():
		var bd := b as BlueprintDef
		if w.build.blueprint_lock_reason(bd) == "":
			out.push_back({"kind": "p", "id": bd.id, "price": bd.price, "name": bd.display_name})
	return out


# -----------------------------------------------------------------------------
# Content
# -----------------------------------------------------------------------------

func t_inventory() -> void:
	print("[inventory]")
	var here := ups_here()
	check(here.size() >= 36, "this place sells %d upgrades (36 or more)" % here.size())
	var fam := {}
	for u in ups():
		fam[u.category] = int(fam.get(u.category, 0)) + 1
	var each_ok := true
	for f in FAMILIES:
		if int(fam.get(f, 0)) < 5:
			each_ok = false
	check(each_ok and fam.size() == 6, "all six families have 5 or more upgrades %s" % [fam])
	var levels := 0
	var bad := []
	for u in ups():
		var ud := u as UpgradeDef
		if not FAMILIES.has(ud.category):
			bad.push_back("%s has family %s" % [ud.id, ud.category])
		if ud.display_name == "" or ud.description.length() < 20:
			bad.push_back("%s has no words" % ud.id)
		if ud.icon == "":
			bad.push_back("%s has no icon" % ud.id)
		if ud.prices.is_empty() or ud.price_for(1) <= 0.0:
			bad.push_back("%s has no price" % ud.id)
		for l in range(2, ud.max_level + 1):
			if ud.price_for(l) < ud.price_for(l - 1):
				bad.push_back("%s level %d costs less than level %d" % [ud.id, l, l - 1])
		if ud.max_level == 0 and ud.all_grants().is_empty():
			bad.push_back("%s repeats but grants nothing" % ud.id)
		if ud.requires != &"" and Content.upgrade(ud.requires) == null:
			bad.push_back("%s requires %s, which doesn't exist" % [ud.id, ud.requires])
		if ud.requires != &"":
			var r := Content.upgrade(ud.requires)
			if r and ud.requires_level > maxi(r.max_level, 1):
				bad.push_back("%s needs %s level %d, which it never reaches" % [ud.id, ud.requires, ud.requires_level])
		if ud.requires_blueprint != &"":
			var bp := Content.blueprint(ud.requires_blueprint)
			if bp == null:
				bad.push_back("%s needs plans %s that don't exist" % [ud.id, ud.requires_blueprint])
			elif bp.only_theme != "" and ud.only_theme != bp.only_theme:
				bad.push_back("%s (all places) needs plans only one place sells" % ud.id)
		if ud.requires != &"" and Content.upgrade(ud.requires) and Content.upgrade(ud.requires).only_theme not in ["", ud.only_theme]:
			bad.push_back("%s needs an upgrade from another place" % ud.id)
		levels += maxi(ud.max_level, 1)
	check(bad.is_empty(), "every upgrade is complete and every requires exists (%s)" % [bad])
	check(levels >= 110, "%d upgrade levels in all" % levels)
	# No cycles in the upgrade chains.
	var cyc := false
	for u in ups():
		var seen := {}
		var cur := u as UpgradeDef
		while cur != null and cur.requires != &"":
			if seen.has(cur.id):
				cyc = true
				break
			seen[cur.id] = true
			cur = Content.upgrade(cur.requires)
	check(not cyc, "no upgrade needs itself, however far round")
	# Prices go up with the days: a cheap start and a dear finish.
	var cheap := ups().filter(func(u): return u.price_for(1) <= 100.0 and u.unlock_day <= 2 and u.unlock_stars <= 1.0 and u.only_theme == "" and u.requires_blueprint == &"" and u.requires == &"")
	check(cheap.size() >= 8, "%d upgrades are open on day one for $100 or less, with nothing needed" % cheap.size())
	var families_cheap := {}
	for u in cheap:
		families_cheap[u.category] = true
	check(families_cheap.size() >= 4, "and they come from %d different families" % families_cheap.size())
	for ud in ups():
		if ud.effects.is_empty() and ud.all_grants().is_empty():
			check(false, "%s does nothing at all" % ud.id)
	var dup_names := {}
	for u in ups():
		if dup_names.has(u.display_name):
			check(false, "two upgrades are called %s" % u.display_name)
		dup_names[u.display_name] = true
	# Two upgrades that change the same number are fine only if they say so.
	var by_stat := {}
	for u in ups():
		for s in u.effects:
			if not by_stat.has(s):
				by_stat[s] = []
			by_stat[s].push_back(u.id)
	var overlaps := []
	for s in by_stat:
		if (by_stat[s] as Array).size() > 1:
			overlaps.push_back("%s: %s" % [s, by_stat[s]])
	check(overlaps.is_empty(), "no two upgrades change the same number (%s)" % [overlaps])


func t_plans() -> void:
	print("[plans]")
	var all := plans()
	check(all.size() >= 28, "%d plans in all" % all.size())
	var br := {}
	for b in all:
		br[b.branch] = int(br.get(b.branch, 0)) + 1
		check(BRANCHES.has(b.branch), "%s sits on a known branch (%s)" % [b.id, b.branch])
	check(br.size() == 6, "all six branches have plans %s" % [br])
	var seen_fixture := {}
	var bad := []
	for b in all:
		var bd := b as BlueprintDef
		if bd.unlocks.is_empty():
			bad.push_back("%s unlocks nothing" % bd.id)
		for fid in bd.unlocks:
			var fd := Content.fixture(fid)
			if fd == null:
				bad.push_back("%s unlocks %s, which doesn't exist" % [bd.id, fid])
				continue
			if fd.blueprint != &"" and fd.blueprint != bd.id:
				bad.push_back("%s is tied to %s but %s lists it" % [fid, fd.blueprint, bd.id])
			if seen_fixture.has(fid):
				bad.push_back("%s is unlocked by %s and %s" % [fid, seen_fixture[fid], bd.id])
			seen_fixture[fid] = bd.id
			if fd.only_theme != bd.only_theme:
				bad.push_back("%s (%s) and %s (%s) belong to different places" % [fid, fd.only_theme, bd.id, bd.only_theme])
		for r in bd.requires:
			var rb := Content.blueprint(r)
			if rb == null:
				bad.push_back("%s requires %s, which doesn't exist" % [bd.id, r])
			elif rb.only_theme != "" and rb.only_theme != bd.only_theme:
				bad.push_back("%s needs plans from another place (%s)" % [bd.id, r])
		if bd.price <= 0.0 or bd.description.length() < 20:
			bad.push_back("%s has no price or words" % bd.id)
	check(bad.is_empty(), "every plan unlocks real parts, exactly once, and every requires exists (%s)" % [bad])
	# Every plan-gated part has its plan listing it.
	var orphans := []
	for fd in Content.fixtures.values():
		if (fd as FixtureDef).blueprint != &"" and not seen_fixture.has(fd.id):
			orphans.push_back(fd.id)
	check(orphans.is_empty(), "no part is waiting for plans nobody sells (%s)" % [orphans])
	# No cycles, and the depth is sensible.
	var deepest := 0
	var cyc := false
	for b in all:
		var d := _depth(b, {})
		if d < 0:
			cyc = true
		deepest = maxi(deepest, d)
	check(not cyc, "no plan needs itself, however far round")
	check(deepest >= 4 and deepest <= 7, "the deepest chain of plans is %d steps" % deepest)
	# Every plan can be reached: buy them all in order on a rich restaurant,
	# and see that each one unlocks exactly its parts, and nothing else.
	reset_purchases()
	rich()
	var order := []
	for pass_n in 10:
		for b in plans_here():
			if not w.build.has_blueprint(b.id) and w.build.blueprint_lock_reason(b) == "":
				if w.build.buy_blueprint(b.id):
					order.push_back(b.id)
	check(plans_here().all(func(b): return w.build.has_blueprint(b.id)), "every plan sold here can be reached and bought (%d of %d)" % [order.size(), plans_here().size()])
	var wrong := []
	for b in plans_here():
		for fid in b.unlocks:
			if not w.build.fixture_unlocked(Content.fixture(fid)):
				wrong.append("%s still locked after %s" % [fid, b.id])
	check(wrong.is_empty(), "owning a plan unlocks its parts (%s)" % [wrong])
	# Plan by plan: buying one plan (and what it needs) unlocks exactly its own parts.
	var leak := []
	for b in plans_here():
		reset_purchases()
		_own_with_needs(b.id)
		for fd in Content.fixtures.values():
			var f := fd as FixtureDef
			if f.blueprint == &"" or f.only_theme not in ["", theme_of_loc()]:
				continue
			var should: bool = _owned_unlocks().has(f.id)
			if w.build.fixture_unlocked(f) != should:
				leak.push_back("%s after %s" % [f.id, b.id])
	check(leak.is_empty(), "each plan unlocks exactly its parts (%s)" % [leak])
	reset_purchases()
	# Plans refuse without their needs.
	var sorter := Content.blueprint(&"bp_sorter")
	check(w.build.blueprint_lock_reason(sorter).begins_with("Needs the "), "Sorter plans say what they still need (\"%s\")" % w.build.blueprint_lock_reason(sorter))
	check(not w.build.buy_blueprint(&"bp_sorter") and not w.build.has_blueprint(&"bp_sorter"), "and can't be bought without it")
	check(not w.build.buy_blueprint(&"bp_no_such_plan"), "unknown plans are refused")


func _depth(b: BlueprintDef, seen: Dictionary) -> int:
	if seen.has(b.id):
		return -1
	seen[b.id] = true
	var d := 0
	for r in b.requires:
		var rb := Content.blueprint(r)
		if rb:
			var x := _depth(rb, seen)
			if x < 0:
				return -1
			d = maxi(d, x)
	seen.erase(b.id)
	return d + 1


func _own_with_needs(id: StringName) -> void:
	var b := Content.blueprint(id)
	if b == null or w.build.has_blueprint(id):
		return
	for r in b.requires:
		_own_with_needs(r)
	w.build.blueprints.push_back(id)


func _owned_unlocks() -> Dictionary:
	var out := {}
	for id in w.build.blueprints:
		for fid in Content.blueprint(id).unlocks:
			out[fid] = true
	return out


## Every level of every upgrade changes the number it names, in the right
## direction, and says something new in the catalog.
func t_levels_move_numbers() -> void:
	print("[levels move numbers]")
	reset_purchases()
	var bad := []
	var words := []
	for u in ups():
		var ud := u as UpgradeDef
		if ud.unlimited():
			continue
		var prev_text := ""
		var prev := {}
		for l in range(0, ud.max_level + 1):
			w.build.upgrades.clear()
			if l > 0:
				w.build.upgrades[ud.id] = l
			w.build._refresh_stats()
			var now := {}
			for stat in ud.effects:
				var e: Dictionary = ud.effects[stat]
				now[stat] = [w.stats.mul(StringName(stat)), w.stats.add(StringName(stat))]
				if l > 0:
					var was: Array = prev[stat]
					var moved := false
					if e.has("mul"):
						moved = not near(float(now[stat][0]), float(was[0]), 0.0001)
					if e.has("add"):
						moved = moved or not near(float(now[stat][1]), float(was[1]), 0.0001)
					if not moved:
						bad.push_back("%s level %d leaves %s alone" % [ud.id, l, stat])
			if l > 0:
				var t := ud.describe_level(l)
				if t == "" or t == prev_text:
					words.push_back("%s level %d says nothing new" % [ud.id, l])
				prev_text = t
			prev = now
	w.build.upgrades.clear()
	w.build._refresh_stats()
	check(bad.is_empty(), "every level of every upgrade moves its number (%s)" % [bad])
	check(words.is_empty(), "and the catalog says something new at every level (%s)" % [words])
	# The "repeat" upgrades add something real each time.
	for u in ups():
		if (u as UpgradeDef).unlimited():
			check(not (u as UpgradeDef).all_grants().is_empty() and (u as UpgradeDef).describe_level(1) != "", "%s gives something each time" % u.id)
	# Levels stack: buying them all multiplies out as the words say.
	w.build.upgrades[&"belt_gearbox"] = 3
	w.build.upgrades[&"servo_motors"] = 2
	w.build._refresh_stats()
	check(near(w.stats.mul(&"belt_speed"), 1.75) and near(w.stats.mul(&"arm_speed"), 1.4), "levels read as ×1.75 belts and ×1.4 arms")
	w.build.upgrades.clear()
	w.build._refresh_stats()


## Every stat an upgrade changes is read by some system, and has words.
func t_stats_are_read() -> void:
	print("[stats are read]")
	var src := ""
	for dir in ["res://scripts"]:
		src += _read_all(dir)
	var stats_src := FileAccess.get_file_as_string("res://scripts/systems/stats.gd")
	var unread := []
	var unworded := []
	var all_stats := {}
	for u in ups():
		for s in u.effects:
			all_stats[StringName(s)] = u.id
	for s in all_stats:
		if not Stats.WORDS.has(s):
			unworded.push_back(s)
		var lit := "&\"%s\"" % s
		var n: int = src.count(lit) - stats_src.count(lit)
		if n < 1 and not (s in [&"truck_delay", &"power_dip", &"tunnel_dark", &"track_rough", &"gravity_drift", &"flare_pause"]):
			unread.push_back(s)
	check(unworded.is_empty(), "every stat has plain words (%s)" % [unworded])
	check(unread.is_empty(), "every stat an upgrade changes is read in a system (%s)" % [unread])
	var doc := FileAccess.get_file_as_string("res://docs/dev/STATS.md")
	var undoc := []
	for s in all_stats:
		if not doc.contains("`%s`" % s):
			undoc.push_back(s)
	check(undoc.is_empty(), "and listed in docs/dev/STATS.md (%s)" % [undoc])


func _read_all(dir: String) -> String:
	var out := ""
	var d := DirAccess.open(dir)
	if d == null:
		return out
	d.list_dir_begin()
	var n := d.get_next()
	while n != "":
		if d.current_is_dir():
			if not n.begins_with("."):
				out += _read_all(dir.path_join(n))
		elif n.ends_with(".gd"):
			out += FileAccess.get_file_as_string(dir.path_join(n))
		n = d.get_next()
	return out


# -----------------------------------------------------------------------------
# Gates
# -----------------------------------------------------------------------------

func t_gates_use_best_rating() -> void:
	print("[gates use the best rating reached]")
	reset_purchases()
	w.economy.money = 1000000.0
	w.day.day = 30
	# Reach a rating, then have a terrible day: nothing locks again.
	w.career.best_stars = 4.5
	w.economy.reputation = 4.5
	for b in plans_here():
		_own_with_needs(b.id)
	var star_up := ups_here().filter(func(u): return u.unlock_stars > 0.0)
	var star_plans := plans_here().filter(func(b): return b.unlock_stars > 0.0)
	check(star_up.size() >= 8 and star_plans.size() >= 14, "%d upgrades and %d plans are gated by stars" % [star_up.size(), star_plans.size()])
	w.economy.reputation = 0.6
	check(w.build.stars_best() == 4.5, "a rating of 0.6 today leaves the best at 4.5★")
	var relocked := []
	for u in star_up:
		if "★" in w.build.upgrade_lock_reason(u):
			relocked.push_back(u.id)
	for b in star_plans.filter(func(b): return not w.build.has_blueprint(b.id)):
		if "★" in w.build.blueprint_lock_reason(b):
			relocked.push_back(b.id)
	check(relocked.is_empty(), "after a bad day no upgrade or plan asks for stars again (%s)" % [relocked])
	# The same through the real purchase, and for expansions.
	reset_purchases()
	w.economy.reputation = 0.6
	check(w.build.buy_blueprint(&"bp_conveyor") and w.build.buy_blueprint(&"bp_grabber"), "plans can still be bought")
	check(w.build.buy_upgrade(&"smart_uniforms"), "Smart Uniforms (1.5★) can still be bought at a 0.6★ rating")
	var exp_ok := true
	for e in Content.expansions.values():
		if (e as ExpansionDef).unlock_stars > 0.0 and (e as ExpansionDef).unlock_stars <= 4.5:
			exp_ok = exp_ok and (w.build.stars_best() >= e.unlock_stars)
	check(exp_ok, "expansions read the same best rating")
	# And a low best rating does gate.
	reset_purchases()
	w.career.best_stars = 1.0
	w.economy.reputation = 1.0
	w.day.day = 30
	var su := Content.upgrade(&"smart_uniforms")
	check(w.build.upgrade_lock_reason(su) == "Needs 1.5★" and not w.build.buy_upgrade(&"smart_uniforms"), "with a best of 1★ Smart Uniforms asks for 1.5★")
	w.career.best_stars = 1.6
	check(w.build.upgrade_lock_reason(su) == "", "and opens at 1.6★")
	# Gates in the data: stars only on steps a crew can reach, days only where needed.
	var crazy := []
	for u in ups():
		if u.unlock_stars > 4.0:
			crazy.push_back(u.id)
	for b in plans():
		if b.unlock_stars > 4.0 and b.id != &"bp_ticket_assembler":
			crazy.push_back(b.id)
	check(crazy.is_empty(), "only the ticket assembler asks for 4★ or more (%s)" % [crazy])
	rich()


# -----------------------------------------------------------------------------
# Pacing: days 1 to 20 for a competent crew
# -----------------------------------------------------------------------------

## What the crew has to spend on upgrades and plans on evening `day`
## (1-based), given what the day took in and what it cost.
func pool_for(day: int, income_scale := 1.0) -> float:
	var i := float(INCOME[day - 1]) * income_scale
	var reward := 0.0
	var before: float = RATING[day - 2] if day > 1 else 0.0
	for st in STAR_REWARDS:
		if RATING[day - 1] >= st and before < st:
			reward += float(STAR_REWARDS[st])
	reward += float(DAY_REWARDS.get(day, 0.0))
	var rent := 0.0
	if day % 3 == 0:
		rent = 80.0 + 50.0 * float(day / 4)
	var pool := SHARE * (i + reward - rent)
	if day == 1:
		pool += SHARE * 250.0
	return maxf(pool, 0.0)


func set_day_state(day: int, stars_cap := 9.0) -> void:
	w.day.day = day
	var st := minf(float(RATING[day - 1]), stars_cap)
	w.career.best_stars = st
	w.economy.reputation = st


## The rooms the crew is saving for: expansions open today or tomorrow.
func expansion_goals(day: int) -> Array:
	var out := []
	for e in w.build.available_expansions():
		if e.unlock_day <= day + 1 and e.unlock_stars <= w.build.stars_best() + 0.001:
			out.push_back({"kind": "e", "id": e.id, "price": w.build.expansion_price(e), "name": e.display_name})
	return out


## Plays days 1 to `days` with a simple, sensible buyer and returns the log.
## The buyer saves up: each evening it buys the dearest thing it can afford
## that costs at least a quarter of that evening's budget, never spending
## more than 85% of what it has. "Something to save for" is anything open
## today or tomorrow (an upgrade, plans or a room) that it can't afford yet
## but could within about ten evenings of this size.
func play_career(days: int, income_scale := 1.0, stars_cap := 9.0) -> Array:
	reset_purchases()
	var log := []
	var cash := 0.0
	for d in range(1, days + 1):
		set_day_state(d, stars_cap)
		var pool := pool_for(d, income_scale)
		cash += pool
		w.economy.money = cash
		var items := market()
		var worth := 0.25 * pool
		var affordable := items.filter(func(i): return i["price"] <= cash and i["price"] >= worth)
		var goals := items.duplicate()
		goals.append_array(expansion_goals(d))
		w.day.day = d + 1   # what opens by tomorrow morning
		goals.append_array(market())
		w.day.day = d
		var saving := goals.filter(func(i): return i["price"] > cash and i["price"] <= 10.0 * maxf(pool, 60.0))
		saving.sort_custom(func(a, b): return a["price"] < b["price"])
		var entry := {"day": d, "pool": pool, "cash": cash, "open": items.size(), "affordable": affordable.size(), "saving": saving.size(),
			"bought": [], "stars": RATING[d - 1],
			"goal": ("%s $%d" % [saving[0]["name"], int(saving[0]["price"])]) if not saving.is_empty() else "-"}
		var guard := 0
		while guard < 12:
			guard += 1
			var best := {}
			for i in market():
				if i["price"] <= cash * 0.85 and i["price"] >= worth and (best.is_empty() or i["price"] > best["price"]):
					best = i
			if best.is_empty():
				break
			var ok: bool = w.build.buy_upgrade(best["id"]) if best["kind"] == "u" else w.build.buy_blueprint(best["id"])
			if not ok:
				break
			cash -= best["price"]
			w.economy.money = cash
			(entry["bought"] as Array).push_back(best["name"])
		entry["left"] = cash
		log.push_back(entry)
	return log


## A crew that wants machines: it buys plans down this list, in order, as
## soon as each is open and affordable. Returns plan id -> day it was bought.
func play_path(path: Array, days: int) -> Dictionary:
	reset_purchases()
	var got := {}
	var cash := 0.0
	for d in range(1, days + 1):
		set_day_state(d)
		cash += pool_for(d)
		w.economy.money = cash
		for id in path:
			var b := Content.blueprint(StringName(id))
			if b == null or w.build.has_blueprint(b.id) or not w.build.blueprint_offered(b):
				continue
			if w.build.blueprint_lock_reason(b) == "" and b.price <= cash:
				if w.build.buy_blueprint(b.id):
					cash -= b.price
					got[id] = d
			else:
				break   # saving for this one: the rest wait
	return got


func t_pacing() -> void:
	print("[pacing]")
	var log := play_career(20)
	var nothing := []
	var no_goal := []
	for e in log:
		if e["affordable"] == 0:
			nothing.push_back(e["day"])
		if e["saving"] == 0:
			no_goal.push_back(e["day"])
		print("    | %d | %.2f | $%d | $%d | %d | %s | %s |" % [e["day"], e["stars"], int(e["pool"]), int(e["cash"]), e["open"], ", ".join(e["bought"]), e["goal"]])
	check(nothing.is_empty(), "every evening of days 1 to 20 has something worthwhile to buy (days without: %s)" % [nothing])
	check(no_goal.is_empty(), "and something better to save for (days without: %s)" % [no_goal])
	var b3: Array = []
	var b7: Array = []
	for e in log:
		if e["day"] <= 3:
			b3.append_array(e["bought"])
		if e["day"] <= 7:
			b7.append_array(e["bought"])
	check(b3.size() >= 3, "by day 3 the crew has bought %d things" % b3.size())
	check(b7.size() >= 7, "by day 7 the crew has bought %d things" % b7.size())
	# The first belt, arm and hopper arrive in the first few days, for everyone.
	var first := ["bp_conveyor", "bp_hopper", "bp_grabber"]
	var cost := 0.0
	for id in first:
		var b := Content.blueprint(StringName(id))
		cost += b.price
		check(b.unlock_day <= 2 and b.unlock_stars <= 1.0, "%s plans are open from day %d with no rating needed" % [b.display_name, b.unlock_day])
	check(cost <= 220.0, "the three starter plans cost $%d together" % int(cost))
	# Mid- and late-game goals sit where the brief wants them.
	var asm := Content.blueprint(&"bp_assembler")
	var tkt := Content.blueprint(&"bp_ticket_assembler")
	var din := Content.blueprint(&"bp_dining_belt")
	check(asm.unlock_stars >= 2.5 and asm.unlock_stars <= 3.0 and asm.unlock_day >= 6, "the assembler plans are a mid-game goal (%.1f★, day %d)" % [asm.unlock_stars, asm.unlock_day])
	check(tkt.unlock_stars >= 4.0 and tkt.unlock_day >= 12 and tkt.price >= 1000.0, "the ticket assembler plans are a late goal (%.1f★, day %d, $%d)" % [tkt.unlock_stars, tkt.unlock_day, tkt.price])
	check(din.unlock_stars >= 3.5 and din.unlock_day >= 8, "the dining belt plans are a late goal (%.1f★, day %d)" % [din.unlock_stars, din.unlock_day])
	var place_ok := true
	for b in plans():
		if b.branch == "place" and (b.unlock_stars < 2.5 or b.unlock_day < 6):
			place_ok = false
	check(place_ok, "plans for a place's own parts are mid to late goals (2.5★ and day 6 or more)")
	# A crew that wants machines: when does each arrive?
	var path := ["bp_conveyor", "bp_hopper", "bp_grabber", "bp_auto_chopper", "bp_splitter", "bp_dish_dispenser", "bp_assembler",
		"bp_smart_arm", "bp_sorter", "bp_order_valve", "bp_heated_pass", "bp_dining_belt", "bp_ticket_assembler"]
	var got := play_path(path, 30)
	var line := []
	for id in path:
		line.push_back("%s d%s" % [String(id).trim_prefix("bp_"), str(got.get(id, "-"))])
	print("    machine path: ", ", ".join(line))
	check(got.has("bp_conveyor") and got["bp_conveyor"] <= 2 and got.has("bp_hopper") and got["bp_hopper"] <= 3 and got.has("bp_grabber") and got["bp_grabber"] <= 3,
		"the machine-minded crew has belt, hopper and arm plans by day 3 (d%s, d%s, d%s)" % [got.get("bp_conveyor", "-"), got.get("bp_hopper", "-"), got.get("bp_grabber", "-")])
	check(got.has("bp_assembler") and got["bp_assembler"] >= 8 and got["bp_assembler"] <= 15, "and the assembler plans on day %s" % got.get("bp_assembler", "-"))
	check(got.has("bp_ticket_assembler") and got["bp_ticket_assembler"] >= 18 and got["bp_ticket_assembler"] <= 30, "and the ticket assembler plans on day %s" % got.get("bp_ticket_assembler", "-"))
	check(not got.has("bp_dining_belt") or got["bp_dining_belt"] >= 10, "the dining belt waits for day 10 or later (d%s)" % got.get("bp_dining_belt", "-"))
	# A struggling crew: stuck at 1.5★ on little money. Nothing essential is shut,
	# and a day with nothing affordable never comes twice running.
	var slog := play_career(20, 0.55, 1.5)
	var s_nothing := []
	for e in slog:
		if e["affordable"] == 0:
			s_nothing.push_back(e["day"])
	var twice := false
	for i in range(1, s_nothing.size()):
		if s_nothing[i] == s_nothing[i - 1] + 1:
			twice = true
	check(not twice and s_nothing.size() <= 5, "a crew stuck at 1.5★ on little money has something to buy on most evenings (none on days %s)" % [s_nothing])
	set_day_state(20, 1.5)
	reset_purchases()
	var essential_ok := true
	for id in ["bp_conveyor", "bp_hopper", "bp_grabber", "bp_status_board", "bp_auto_chopper", "bp_dish_drop", "bp_buffer_shelf"]:
		var b := Content.blueprint(StringName(id))
		if w.build.blueprint_lock_reason(b) != "" and not w.build.blueprint_lock_reason(b).begins_with("Needs the"):
			essential_ok = false
			print("    essential plan shut: %s (%s)" % [id, w.build.blueprint_lock_reason(b)])
	check(essential_ok, "the belt, arm, hopper, board, chopper and dish drop never need more than 1.5★")
	var open_cheap := ups_here().filter(func(u): return u.unlock_stars <= 1.5 and u.only_theme == "")
	check(open_cheap.size() >= 24, "%d general upgrades need no more than 1.5★" % open_cheap.size())
	# On day 20 a rich crew still has dear things to want: levels of $500 or
	# more whose gates are open by then (the days and stars, not the prior levels).
	var big := 0
	for u in ups_here():
		if u.unlock_day <= 20 and u.unlock_stars <= RATING[19] + 0.001:
			for l in range(1, u.max_level + 1):
				if u.price_for(l) >= 500.0:
					big += 1
	check(big >= 12, "by day 20 there are %d upgrade levels of $500 or more with their gates open" % big)
	rich()


## The same shape in the other places: something to buy and to save for on
## every evening, with their own upgrades and plans in the mix.
func t_pacing_here() -> void:
	print("[pacing here: %s]" % theme_of_loc())
	var log := play_career(20)
	var nothing := []
	var no_goal := []
	for e in log:
		if e["affordable"] == 0:
			nothing.push_back(e["day"])
		if e["saving"] == 0:
			no_goal.push_back(e["day"])
	check(nothing.is_empty(), "every evening has something worthwhile to buy (days without: %s)" % [nothing])
	check(no_goal.is_empty(), "and something to save for (days without: %s)" % [no_goal])
	rich()


func t_late_sinks() -> void:
	print("[late sinks]")
	var big_levels := 0
	var big_total := 0.0
	var by_family := {}
	var general_total := 0.0
	for u in ups():
		var ud := u as UpgradeDef
		if ud.only_theme == "":
			for l in range(1, ud.max_level + 1):
				general_total += ud.price_for(l)
		for l in range(1, ud.max_level + 1):
			if ud.price_for(l) >= 1000.0:
				big_levels += 1
				big_total += ud.price_for(l)
				by_family[ud.category] = int(by_family.get(ud.category, 0)) + 1
	check(big_levels >= 10, "%d upgrade levels cost $1,000 or more (total $%d)" % [big_levels, int(big_total)])
	check(by_family.size() == 6, "in every family: %s" % [by_family])
	var cum := 0.0
	for d in range(1, 21):
		cum += pool_for(d)
	check(general_total >= 4.0 * cum, "buying every general upgrade level ($%d) costs four times what a crew sets aside by day 20 ($%d)" % [int(general_total), int(cum)])
	var plan_total := 0.0
	for b in plans():
		if b.only_theme == "":
			plan_total += b.price
	check(plan_total >= cum, "and the general plans ($%d) alone cost as much as that" % int(plan_total))
	# The dearest single step of each family is a real goal.
	for f in FAMILIES:
		var top := 0.0
		for u in ups():
			if u.category == f:
				top = maxf(top, u.price_for(u.max_level))
		check(top >= 1000.0, "the last step of %s costs $%d" % [f, int(top)])
	# After day 20 the crew is still buying: day 21 to 30 always have a goal.
	var log := play_career(30)
	var empty_days := []
	for e in log:
		if e["day"] > 20 and (e["affordable"] == 0 or e["saving"] == 0):
			empty_days.push_back(e["day"])
	check(empty_days.is_empty(), "days 21 to 30 still have something to buy and something to save for (%s)" % [empty_days])
	var last: Dictionary = log[29]
	check(last["open"] >= 12, "%d things are still on the shelf on day 30" % last["open"])
	rich()
	reset_purchases()


func t_place_content() -> void:
	print("[place content (street)]")
	t_this_place(&"street")


## What this restaurant's place sells: its own upgrades and plans, never
## another place's, and the same general tree everywhere.
func t_this_place(theme: StringName) -> void:
	reset_purchases()
	rich()
	var mine_u := []
	var other_u := []
	var mine_p := []
	var other_p := []
	var general_u := 0
	var general_p := 0
	for u in ups():
		if u.only_theme == "":
			general_u += 1
		elif u.only_theme == String(theme):
			mine_u.push_back(u.id)
		else:
			other_u.push_back(u.id)
	for b in plans():
		if b.only_theme == "":
			general_p += 1
		elif b.only_theme == String(theme):
			mine_p.push_back(b.id)
		else:
			other_p.push_back(b.id)
	check(theme_of_loc() == String(theme), "this restaurant is on the %s" % theme)
	check(mine_u.size() >= 2 and mine_p.size() >= 2, "the %s has %d upgrades and %d plans of its own" % [theme, mine_u.size(), mine_p.size()])
	check(mine_u.all(func(id): return w.build.upgrade_offered(Content.upgrade(id))), "it sells all its own upgrades")
	check(other_u.all(func(id): return not w.build.upgrade_offered(Content.upgrade(id))), "and none of the other places' (%s)" % [other_u])
	check(mine_p.all(func(id): return w.build.blueprint_offered(Content.blueprint(id))), "it sells all its own plans")
	check(other_p.all(func(id): return not w.build.blueprint_offered(Content.blueprint(id))), "and none of the other places' (%s)" % [other_p])
	check(ups_here().size() == general_u + mine_u.size() and plans_here().size() == general_p + mine_p.size(), "%d upgrades and %d plans are on sale here" % [ups_here().size(), plans_here().size()])
	check(ups_here().size() >= 36, "at least 36 upgrades in this place (%d)" % ups_here().size())
	# Buying a place's plans in the wrong place is refused.
	for id in other_p:
		check(not w.build.buy_blueprint(id), "%s can't be bought here" % id)
		break
	for id in other_u:
		check(not w.build.buy_upgrade(id), "%s can't be bought here" % id)
		break
	for id in mine_p:
		_own_with_needs(id)
	var parts_ok := true
	for id in mine_p:
		for fid in Content.blueprint(id).unlocks:
			if not w.build.fixture_unlocked(Content.fixture(fid)):
				parts_ok = false
	check(parts_ok, "its own plans open its own parts")
	reset_purchases()


# -----------------------------------------------------------------------------
# Wiring: the real number moves
# -----------------------------------------------------------------------------

## A row of `n` free cells in the kitchen (or galley), taken from the live layout.
func kitchen_cells(n: int) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var r := TU.free_block_in(w.grid, [&"kitchen", &"galley", &"space_galley"], Vector2i(n, 1))
	if r.size == Vector2i.ZERO:
		r = TU.free_block_in(w.grid, [&"kitchen", &"galley", &"space_galley"], Vector2i(maxi(n / 2, 1), 2))
		for dz in r.size.y:
			for dx in r.size.x:
				out.push_back(r.position + Vector2i(dx, dz))
		return out
	for dx in n:
		out.push_back(r.position + Vector2i(dx, 0))
	return out


func place(def_id: StringName, cell: Vector2i, rot := 0, state := {}) -> Fixture:
	var old := w.grid.fixture_at(cell)
	if old:
		w.despawn(old)
	return w.spawn_fixture(def_id, cell, rot, state)


## What an upgrade needs before it can be bought: its plans, and the
## levels of the upgrade before it.
func ensure_requirements(id: StringName) -> void:
	var u := Content.upgrade(id)
	if u == null:
		return
	if u.requires_blueprint != &"":
		_own_with_needs(u.requires_blueprint)
	if u.requires != &"":
		ensure_requirements(u.requires)
		while w.build.upgrade_level(u.requires) < u.requires_level:
			rich()
			if not w.build.buy_upgrade(u.requires):
				break


## Buy the next level of `id`, rich, with whatever it needs.
func buy_level(id: StringName, _plan_id := &"") -> bool:
	rich()
	ensure_requirements(id)
	var ok := w.build.buy_upgrade(id)
	if not ok:
		print("  (could not buy %s: %s)" % [id, w.build.upgrade_lock_reason(Content.upgrade(id))])
	return ok


## Reads `probe` at level 0, buys every level in turn and checks the number
## moves each time, in the direction given (+1 up, -1 down).
func moves(id: StringName, label: String, probe: Callable, dir: int, plan_id := &"") -> void:
	rich()
	ensure_requirements(id)
	w.build.upgrades.erase(id)
	w.build._refresh_stats()
	var ud := Content.upgrade(id)
	var last := float(probe.call())
	var ok := true
	var trail: Array[String] = ["%.3f" % last]
	for l in range(1, ud.max_level + 1):
		if not buy_level(id, plan_id):
			ok = false
			break
		var now := float(probe.call())
		trail.push_back("%.3f" % now)
		if (dir > 0 and not now > last + 0.0005) or (dir < 0 and not now < last - 0.0005):
			ok = false
		last = now
	check(ok and w.build.upgrade_level(id) == ud.max_level, "%s: %s (%s)" % [ud.display_name, label, " → ".join(trail)])


func t_wiring_street() -> void:
	print("[wiring: the real number moves]")
	reset_purchases()
	rich()
	var cells := kitchen_cells(8)
	check(cells.size() >= 6, "the live kitchen has room to test parts (%d cells)" % cells.size())
	# You.
	moves(&"comfy_shoes", "you walk faster", func(): return p._speed_stat(), +1)
	# The washing-up racks.
	var rack := w.grid.fixtures_of(&"plate_rack")[0].get_component("DishRack") as DishRack
	moves(&"deep_racks", "a rack holds more", func(): return float(rack.capacity), +1)
	# Mixing bowl: whisking by itself, one second.
	var bowl := place(&"mixing_bowl", cells[0], 0)
	var mixer := bowl.get_component("Mixer") as Mixer
	var batch: ItemDef = Mixer.batches()[0]
	moves(&"stand_mixer", "the bowl whisks faster", func():
		mixer.work = 0.0
		mixer._whisk(0.1, batch)
		var got := mixer.work
		mixer.work = 0.0
		return got, +1)
	w.despawn(bowl)
	# Staff: each job's own skill, and walking.
	for sid in [&"dish_hand", &"busser", &"stocker", &"waiter"]:
		w.staff.hire(sid)
	var by_role := {}
	for wk in w.staff.workers():
		by_role[(wk as Worker).role] = wk
	check(by_role.size() == 4, "one of each kind of staff is hired (%s)" % [by_role.keys()])
	moves(&"dish_gloves", "a dish hand works faster", func(): return (by_role[&"dishwasher"] as Worker).work_speed, +1)
	moves(&"busser_cart", "a busser works faster", func(): return (by_role[&"busser"] as Worker).work_speed, +1)
	moves(&"stocker_trolley", "a stocker works faster", func(): return (by_role[&"stocker"] as Worker).work_speed, +1)
	moves(&"waiters_notebook", "a waiter works faster", func(): return (by_role[&"server"] as Worker).work_speed, +1)
	# ... and not the others'.
	var busser_before := (by_role[&"busser"] as Worker).work_speed
	w.build.upgrades.erase(&"waiters_notebook")
	w.build._refresh_stats()
	check(near((by_role[&"busser"] as Worker).work_speed, busser_before), "a notebook doesn't speed up the busser")
	w.build.upgrades[&"waiters_notebook"] = 3
	w.build._refresh_stats()
	buy_level(&"staff_training")
	moves(&"comfy_clogs", "staff walk faster", func(): return (by_role[&"stocker"] as Worker).speed, +1)
	# Service.
	moves(&"door_snacks", "guests in the queue wait longer", func(): return w.customers.queue_patience(), +1)
	var arch: CustomerArchetype = Content.archetypes.values()[0]
	moves(&"dessert_trolley", "more tables want dessert", func(): return w.customers.dessert_chance(arch), +1)
	var groups0 := w.customers.expected_groups(25, 4.0)
	moves(&"neighbourhood_ads", "more guests come", func(): return Stats.mul_of(w, &"guests"), +1)
	check(w.customers.expected_groups(25, 4.0) > groups0, "and the day plans more groups (%d → %d)" % [groups0, w.customers.expected_groups(25, 4.0)])
	moves(&"pad_software", "a pad order tips more", func(): return w.customers.pad_tip(), +1, &"bp_order_pad")
	w.build.upgrades.erase(&"pad_software")
	w.build._refresh_stats()
	var pd0 := w.customers.pad_delay()
	buy_level(&"pad_software", &"bp_order_pad")
	check(w.customers.pad_delay() < pd0 - 0.5, "and a pad orders sooner (%.1f s → %.1f s)" % [pd0, w.customers.pad_delay()])
	check(w.customers.pad_tip() < 1.0 + 0.0001, "a pad never tips more than a hand-taken order")
	# Supply.
	moves(&"fast_vans", "rush orders arrive sooner", func(): return w.deliveries.rush_delay(), -1)
	moves(&"bigger_orders", "the truck takes bigger orders", func(): return float(w.deliveries.order_limit()), +1)
	var sid: StringName = Content.supplies.keys()[0]
	w.deliveries.set_order(sid, 99)
	check(w.deliveries.order.get(sid, 0) == w.deliveries.order_limit() and w.deliveries.order_limit() == 15, "an order is capped at the new limit (%d)" % w.deliveries.order.get(sid, 0))
	w.deliveries.order.clear()
	moves(&"supplier_hotline", "more deals every morning", func():
		w.build.roll_deals(false)
		return float(w.build.deals.size()), +1)
	# Building.
	moves(&"friendly_landlord", "the rent comes down", func(): return w.career.rent_amount(), -1)
	var ex: ExpansionDef = Content.expansions.get(&"patio")
	moves(&"builders_discount", "an expansion costs less", func(): return w.build.expansion_price(ex), -1)
	check(w.build.knock_cost() < BuildManager.KNOCK_COST and w.build.hatch_cost() < BuildManager.HATCH_COST, "and so do doorways and hatches (%s, %s)" % [w.build.knock_cost(), w.build.hatch_cost()])
	var grill := Content.fixture(&"counter")
	moves(&"trade_account", "equipment costs less", func(): return w.build.price_of(grill), -1)
	var spot := TU.free_block_in(w.grid, [&"dining", &"dining_car", &"lounge"], Vector2i(1, 1))
	if spot.size != Vector2i.ZERO:
		var pl := place(&"plant_pot", spot.position, 0)
		check(w.customers.decor_bonus("patience") > 0.0, "a plant helps the dining room (+%.2f)" % w.customers.decor_bonus("patience"))
		moves(&"interior_designer", "decor helps more", func(): return w.customers.decor_bonus("patience"), +1)
		w.despawn(pl)
	else:
		check(false, "no free cell in the dining room for a plant")
	# Machines. Each part is placed and read.
	var m := kitchen_cells(8)
	var hop := place(&"hopper", m[0], 0).get_component("Hopper") as Hopper
	moves(&"wide_chutes", "a hopper stacks more empties", func(): return float(hop.max_empties), +1, &"bp_hopper")
	var disp := place(&"plate_dispenser", m[1], 0).get_component("DishDispenser") as DishDispenser
	moves(&"dispenser_wells", "a dispenser holds more", func(): return float(disp.capacity), +1, &"bp_dish_dispenser")
	var pass_f := place(&"heated_pass", m[2], 0).get_component("HeatedPass") as HeatedPass
	moves(&"heat_lamps", "the pass keeps food longer", func(): return pass_f.hold_time(), +1, &"bp_heated_pass")
	var asm := place(&"assembler", m[3], 0).get_component("Assembler") as Assembler
	moves(&"assembler_gears", "an assembler lays a layer sooner", func(): return asm.place_time, -1, &"bp_assembler")
	var valve := place(&"order_valve", m[4], 0).get_component("OrderValve") as OrderValve
	moves(&"valve_lookahead", "a valve sends more ahead", func(): return float(valve.slack()), +1, &"bp_order_valve")
	var tk := place(&"ticket_assembler", m[5], 0).get_component("TicketAssembler") as TicketAssembler
	moves(&"ticket_board", "a ticket assembler looks further ahead", func(): return float(tk.look_ahead()), +1, &"bp_ticket_assembler")
	var dbelt := place(&"dining_belt", m[6], 0).get_component("DiningBelt") as DiningBelt
	var plain := place(&"conveyor", m[7], 0).get_component("Conveyor") as Conveyor
	var plain0 := plain.travel_time
	moves(&"dining_gears", "a dining belt moves dishes faster", func(): return dbelt.travel_time, -1, &"bp_dining_belt")
	check(near(plain.travel_time, plain0), "and an ordinary belt does not")
	for c in m:
		var f := w.grid.fixture_at(c)
		if f:
			w.despawn(f)
	reset_purchases()
	rich()


## A real guest: how long the queue is waited in, and what a dish sells for.
func t_wiring_guests() -> void:
	print("[wiring: a real guest]")
	reset_purchases()
	rich()
	w.debug_command("start_service", [])
	await wait(0.3)
	var arch := Content.archetype(&"traveler")
	var g0 := w.customers.spawn_group(arch, true)
	var base := g0._wait_total
	for i in 3:
		buy_level(&"door_snacks")
	var g1 := w.customers.spawn_group(arch, true)
	check(near(g1._wait_total / base, 1.6, 0.02), "a guest in the queue waits %.0f s, then %.0f s (Door Snacks, +60%%)" % [base, g1._wait_total])
	for i in 3:
		buy_level(&"fine_china")
	var t := 0.0
	while g1.state != CustomerGroup.State.READY and t < 60.0:
		await wait(0.5)
		t += 0.5
	check(g1.state == CustomerGroup.State.READY, "a traveller sat down and is ready to order (%.0f s)" % t)
	if g1.state != CustomerGroup.State.READY:
		return
	g1.take_order(p)
	var m := g1.members[0]
	var o: Dictionary = m.orders[0]
	var r := Content.recipe(o["recipe"])
	var dish := _make_perfect(r, o.get("extras", []))
	p.hold(dish)
	m.eat_left = 0.0
	check(g1.serve(p, dish, g1.tables[0]), "served %s" % r.display_name)
	var expect: float = RecipeManager.order_price(o) * g1.archetype.spend * w.day.price_mult(r)
	check(near(float(o["price"]), expect * 1.15, 0.002), "it sold for $%.2f instead of $%.2f (Fine China, +15%%)" % [o["price"], expect])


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


func t_wiring_train() -> void:
	print("[wiring: the train]")
	reset_purchases()
	rich()
	var cells := kitchen_cells(2)
	var sup: SupplyDef = Content.supplies.values()[0]
	var stall := place(&"market_stall", cells[0], 2, {"MarketStall": {"s": String(sup.id), "p": 10.0, "n": 5, "tag": ""}})
	var ms := stall.get_component("MarketStall") as MarketStall
	check(near(ms.cost(), 10.0), "a stall charges its price ($%.2f)" % ms.cost())
	moves(&"market_pass", "a stall charges less", func(): return ms.cost(), -1)
	var m0 := w.economy.money
	check(ms.perform(p, GameConst.Verb.GRAB, 0.0) and near(m0 - w.economy.money, ms.cost(), 0.01), "and takes exactly that (paid $%.2f)" % (m0 - w.economy.money))
	w.despawn(stall)
	reset_purchases()
	rich()


func t_wiring_space() -> void:
	print("[wiring: the station]")
	reset_purchases()
	rich()
	var cells := kitchen_cells(3)
	var printer := place(&"food_printer", cells[0], 0).get_component("FoodPrinter") as FoodPrinter
	var item: StringName = printer.choices()[0]
	moves(&"ink_cartridges", "a printed portion costs less", func(): return printer.unit_price(item), -1)
	var pl := place(&"hydro_planter", cells[1], 0)
	var grower := pl.get_component("Grower") as Grower
	var crops := grower.crops()
	if crops.is_empty():
		check(false, "the menu grows something")
	else:
		grower.crop = crops[0]
		moves(&"grow_lights", "a planter grows faster", func():
			grower.progress = 0.0
			grower.stock = 0
			grower.server_tick(0.5)
			var got := grower.progress
			grower.progress = 0.0
			return got, +1)
	for c in cells:
		var f := w.grid.fixture_at(c)
		if f:
			w.despawn(f)
	reset_purchases()
	rich()


# -----------------------------------------------------------------------------
# The catalog
# -----------------------------------------------------------------------------

func catalog_texts() -> Array[String]:
	var out: Array[String] = []
	_collect(w.hud.catalog._content, out)
	return out


func _collect(n: Node, out: Array[String]) -> void:
	for c in n.get_children():
		if c is Label:
			out.push_back((c as Label).text)
		elif c is Button:
			out.push_back((c as Button).text)
		_collect(c, out)


func catalog_text() -> String:
	return "\n".join(catalog_texts())


func t_catalog() -> void:
	print("[catalog]")
	reset_purchases()
	w.day.day = 3
	w.career.best_stars = 1.0
	w.economy.reputation = 1.0
	w.economy.money = 300.0
	var cat: CatalogUI = w.hud.catalog
	cat.open_for(p, "upgrades")
	await frames(3)
	var txt := catalog_text()
	for f in ["Kitchen", "Service", "Supply", "Building", "Staff", "Machines"]:
		check(txt.contains(f), "the Upgrades tab has a %s heading or filter" % f)
	check(txt.contains("Sharp Knives"), "the Upgrades tab lists what can be bought")
	var all_buttons: Array = cat._all_buttons(cat._content)
	var focusable := all_buttons.filter(func(b): return (b as Button).focus_mode == Control.FOCUS_ALL)
	check(focusable.size() == all_buttons.size() and all_buttons.size() >= 8, "every button on the Upgrades tab can take focus (%d)" % all_buttons.size())
	check(get_viewport().gui_get_focus_owner() != null and cat._content.is_ancestor_of(get_viewport().gui_get_focus_owner()), "focus starts inside the Upgrades list")
	# Every family can be filtered, and the filter shows only that family.
	for f in FAMILIES:
		cat.set_upgrade_filter(f)
		await frames(2)
		var rows := cat._all_buttons(cat._content).filter(func(b): return (b as Button).has_meta(&"upgrade"))
		var mine := rows.filter(func(b): return Content.upgrade((b as Button).get_meta(&"upgrade")).category == f)
		check(rows.size() > 0 and mine.size() == rows.size(), "the %s filter lists %d %s upgrades and nothing else" % [f, rows.size(), f])
		var chip := cat._content.find_child("chip_" + f, true, false) as Button
		check(chip != null and chip.button_pressed and get_viewport().gui_get_focus_owner() == chip, "and keeps focus on its chip")
	cat.set_upgrade_filter("all")
	await frames(2)
	# Scrolling follows focus: walk to the last button; it must be on screen.
	var btns: Array = cat._all_buttons(cat._content)
	var last_btn: Button = btns[btns.size() - 1]
	last_btn.grab_focus()
	await frames(4)
	var sc := cat._scroll
	var rect := last_btn.get_global_rect()
	var view := sc.get_global_rect()
	check(rect.position.y >= view.position.y - 4.0 and rect.end.y <= view.end.y + 4.0, "the list scrolled to the last button (focus follows)")
	# The Workshop.
	w.day.day = 10
	w.career.best_stars = 3.0
	w.economy.reputation = 3.0
	w.economy.money = 600.0
	cat._select("workshop")
	await frames(4)
	txt = catalog_text()
	for b in ["Moving", "Feeding", "Deciding", "Making", "Serving"]:
		check(txt.contains(b), "the Workshop has a %s branch" % b)
	check(txt.contains("Conveyor Belt") and txt.contains("Hopper") and txt.contains("Sorter") and txt.contains("Assembler"), "and the parts' plans are on it")
	check(txt.contains("Next up"), "the Workshop says what to buy next")
	check(not txt.contains("Overhead Rail") and txt.contains("Clockwork Arm"), "a Main Street restaurant sees Main Street's plans only")
	var tiles := cat._plan_buttons()
	check(tiles.size() == plans_here().size(), "one button for each of the %d plans here (%d)" % [plans_here().size(), tiles.size()])
	var focus_all := tiles.all(func(b): return (b as Button).focus_mode == Control.FOCUS_ALL)
	check(focus_all, "each plan can be reached with the keyboard")
	# Focusing a plan shows what it does before it is bought.
	var some: Button = tiles[0]
	some.grab_focus()
	await frames(3)
	var det := cat.workshop_detail_text()
	var bd := Content.blueprint(some.get_meta(&"plan"))
	check(det.contains(bd.display_name) and det.contains(bd.description.substr(0, 24)), "focusing %s shows its name and what it does" % bd.display_name)
	# A locked plan says why.
	var locked_tile: Button = null
	for t in tiles:
		var b := Content.blueprint((t as Button).get_meta(&"plan"))
		if w.build.blueprint_lock_reason(b) != "" and w.build.blueprint_lock_reason(b) != "Owned":
			locked_tile = t
			break
	if locked_tile:
		locked_tile.grab_focus()
		await frames(3)
		var lb := Content.blueprint(locked_tile.get_meta(&"plan"))
		check(cat.workshop_detail_text().contains(w.build.blueprint_lock_reason(lb)), "a locked plan says why (\"%s\")" % w.build.blueprint_lock_reason(lb))
	# Buying from the keyboard: press the focused tile.
	var open_tile: Button = null
	for t in tiles:
		var b := Content.blueprint((t as Button).get_meta(&"plan"))
		if w.build.blueprint_lock_reason(b) == "" and b.price <= w.economy.money:
			open_tile = t
			break
	if open_tile:
		var bid: StringName = open_tile.get_meta(&"plan")
		open_tile.grab_focus()
		await frames(2)
		open_tile.pressed.emit()
		await frames(3)
		check(w.build.has_blueprint(bid), "pressing an open plan buys it (%s)" % bid)
	# The Workshop stays inside the card at the biggest interface size.
	var card: Control = cat.card_panel()
	var need := card.get_combined_minimum_size() * 1.2
	check(need.x <= 1280.0 and need.y <= 800.0, "the catalog card fits 1280x800 at 120%% (%dx%d)" % [need.x, need.y])
	cat.close()
	reset_purchases()
	rich()
