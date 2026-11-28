class_name DayManager
extends Node
## The daily loop runs on its own; the restaurant doesn't wait for anyone:
##   MORNING (prep against the clock: deliveries, chopping, arranging; the
##            doors open automatically when prep time runs out)
##   → SERVICE (timed; customers arrive in predictable waves)
##   → CLOSING (doors shut, finish the last tables; the day ends by itself
##              once the last guests are gone)
##   → RESULTS (the day's ledger)
##   → EVENING (calm planning: buy equipment, expand, set tomorrow's order)
##   → next MORNING
## Phase changes drive music, lighting, ambience and UI.

var world: GameWorld
var day := 1
var phase := GameConst.Phase.MORNING
var hour := 8.0
var elapsed := 0.0            ## seconds since opening
var stats := {}
var last_results := {}
var _sync_t := 0.0
var _was_rush := false
var prep_total := 120.0       ## seconds of morning prep before the doors open
var prep_left := 120.0
var auto_open := true         ## false: tests and debug hold the morning
var _close_t := 0.0           ## seconds the dining room has been empty while closing
var _closing_t := 0.0         ## seconds since closing time
var _warned := {}
var streak := 0               ## happy groups in a row; raises tips until someone walks out
var goals: Array = []         ## today's goals: {id, text, target, reward, done}
## The Morning Paper: {offers: [headline...], pick: index, -1 not yet, -2 binned}
var paper := {}
var today := {}               ## the chosen headline's effects (see MorningPaper)
var _booked := {"seen": 0, "lost": 0, "party_happy": false}
## hook: T1. The guided first day (and the test kitchen) hold the clock: no
## countdown, no closing time, no scheduled guests or events, no rating change.
var held := false

## Last orders: guests still here this long after closing are shown out.
const CLOSING_LIMIT := 150.0


func _ready() -> void:
	world = get_parent().get_parent() as GameWorld


func setup_new() -> void:
	day = 1
	world.career.begin_new()
	_begin_morning(true)


## Saves are only taken at safe points (see Saves.can_save_now): a morning,
## the day's results, or an evening. The phase is kept so loading resumes
## exactly there; nothing from service or closing is ever written.
func save_data() -> Dictionary:
	var d := {"day": day, "phase": phase_key(), "paper": paper, "today": today, "streak": streak}
	match phase:
		GameConst.Phase.MORNING:
			d["prep_left"] = snappedf(prep_left, 0.1)
		GameConst.Phase.RESULTS, GameConst.Phase.EVENING:
			d["results"] = last_results
	return d


## "morning" / "results" / "evening" (the phases a save can hold); mid-day
## phases name themselves but are never saved.
func phase_key() -> String:
	match phase:
		GameConst.Phase.MORNING: return "morning"
		GameConst.Phase.SERVICE: return "service"
		GameConst.Phase.CLOSING: return "closing"
		GameConst.Phase.RESULTS: return "results"
	return "evening"


func load_data(d: Dictionary) -> void:
	day = maxi(int(d.get("day", 1)), 1)
	streak = maxi(int(d.get("streak", 0)), 0)
	var sp = d.get("paper", {})
	var st = d.get("today", {})
	match String(d.get("phase", "morning")):
		"results", "evening":
			_resume_day_end(String(d["phase"]), sp if sp is Dictionary else {}, st if st is Dictionary else {}, d.get("results", {}) if d.get("results") is Dictionary else {})
			return
	_begin_morning(false, true)
	if d.has("prep_left"):
		prep_left = clampf(float(d["prep_left"]), 5.0, prep_total)
	# A story already picked (or binned) this morning stays picked: its
	# bookings come back, its one-off cash or crates were saved already.
	if sp is Dictionary and sp.get("offers") is Array and not (sp["offers"] as Array).is_empty() and int(sp.get("pick", -1)) != -1:
		paper = sp
		today = st if st is Dictionary else {}
		_plan_story(today)
		_publish_paper()


## Resuming after the day is done: its takings, wages and verdicts were
## applied before the save, so nothing is replayed. "results" shows the
## day's ledger again (with its Continue / tour buttons); "evening" goes
## straight to planning, with tomorrow's order as it was.
func _resume_day_end(key: String, sp: Dictionary, st: Dictionary, results: Dictionary) -> void:
	paper = sp
	today = st   # e.g. a clearance sale lasts until tomorrow morning
	_reset_stats()
	_warned.clear()
	world.build.roll_deals()
	last_results = results
	if key == "results" and not results.is_empty():
		phase = GameConst.Phase.RESULTS
		hour = float(world.format.close_hour) + 1.0
		world.replicator.publish(&"results", results)
		Events.day_results.emit.call_deferred(results)
	else:
		phase = GameConst.Phase.EVENING
		hour = evening_hour()
	_publish_paper()
	_publish_forecast()
	_phase_changed()
	Events.notify("Welcome back — the end of day %d" % day if phase == GameConst.Phase.RESULTS else "Welcome back — evening of day %d" % day, &"info")


func _reset_stats() -> void:
	stats = {
		"revenue": 0.0, "expenses": 0.0, "people_served": 0, "groups_served": 0,
		"groups_lost": 0, "balked": 0, "orders_missed": 0, "refused": 0,
		"sat_sum": 0.0, "sat_n": 0, "waste": 0, "waste_cost": 0.0,
		"ingredients_used": {}, "prepped": 0, "dishes_washed": 0, "repairs": 0, "fires": 0,
		"rep_start": world.economy.reputation if world.economy else 0.0,
		"rep_walkouts": 0.0, "lost_sales": 0.0, "best_streak": 0, "milestone_cash": 0.0,
		"groups_planned": world.customers.schedule.size() if world.customers else 0,
	}


# -----------------------------------------------------------------------------
# Phase transitions (authority)
# -----------------------------------------------------------------------------

## `from_load`: resuming a saved morning — the delivery was already ordered
## (and paid for) before the save, and is restored by the DeliveryManager.
func _begin_morning(first_day: bool, from_load := false) -> void:
	phase = GameConst.Phase.MORNING
	hour = morning_hour()
	elapsed = 0.0
	# A bit longer on day one, while everyone finds their way around. (The
	# OPEN sign opens early whenever you're ready.)
	prep_total = Difficulty.factor("prep_seconds") + (20.0 if day == 1 else 0.0)
	prep_left = prep_total
	_warned.clear()
	today = {}
	paper = {}
	_booked = {"seen": 0, "lost": 0, "party_happy": false}
	_reset_stats()
	world.career.on_morning()
	# Today's guests are planned for whoever is in the crew now; players who
	# join or leave before the doors open re-plan it (see _check_crew), later
	# changes count from the next morning.
	world.career.set_crew(Career.count_crew(world))
	# Events come from the run's seed (the event manager draws from the global
	# random stream), and from the demand day, so a tour's later places get
	# the later days' events.
	seed(Career.day_seed(world, "events", day))
	world.disasters.plan_day(Career.demand_day(world, day))
	world.customers.plan_day(day, world.economy.reputation)
	stats["groups_planned"] = world.customers.schedule.size()
	if not from_load:
		world.deliveries.morning_delivery(first_day)
	world.staff.on_new_day()
	world.build.roll_deals()
	_pick_goals()
	if world.career.start_day_review():
		# The Grand Review replaces the paper: one story, already chosen.
		var h := world.career.review_headline()
		paper = {"offers": [h], "pick": 0}
		today = (h["fx"] as Dictionary).duplicate()
		_plan_story(today)
	elif day >= MorningPaper.FIRST_DAY:
		paper = {"offers": MorningPaper.offers(world, day), "pick": -1}
	_publish_paper()
	_publish_forecast()
	_phase_changed()
	if from_load:
		Events.notify("Welcome back — Day %d" % day, &"info")
		return
	if world.career.review == "today":
		Events.notify("The Grand Review is today!", &"big", Pal.UI_STAR)
	elif day > 1 or not first_day:
		Events.notify("Day %d — the delivery truck is here" % day, &"info")
	Saves.autosave(world)


## Someone flipped the sign before the countdown ran out: the first guests
## are already at the door, and in they come.
func open_early() -> void:
	if phase != GameConst.Phase.MORNING:
		return
	if not _warned.has("guests") and not held:   # hook: T1
		_warned["guests"] = true
		world.customers.early_arrival()
	open_restaurant()


func open_restaurant() -> void:
	if phase != GameConst.Phase.MORNING:
		return
	if paper_pending():
		paper["pick"] = -2   # nobody picked a story: the paper goes in the bin
		_publish_paper()
	world.build.drop_all_carried()
	phase = GameConst.Phase.SERVICE
	hour = float(world.format.open_hour)
	elapsed = 0.0
	Audio.play_ui(&"open_sign")
	world.lighting.flash_open()
	Events.notify("We're OPEN!", &"big", Pal.UI_GOOD)
	_phase_changed()


func _begin_closing() -> void:
	phase = GameConst.Phase.CLOSING
	_close_t = 0.0
	_closing_t = 0.0
	world.customers.on_closing()
	world.deliveries.on_closing()
	Audio.play_ui(&"day_end")
	Events.notify("Closing time — finish the last tables", &"big", Pal.UI_WARN)
	_phase_changed()


func can_finish_day() -> bool:
	return phase == GameConst.Phase.CLOSING and world.customers.active_groups() == 0


func finish_day() -> void:
	if phase != GameConst.Phase.CLOSING:
		return
	world.build.drop_all_carried()
	_discard_leftovers()
	world.staff.pay_wages()
	_check_goals(true)
	# Rent, loan, the review, trouble, tomorrow's easing, milestones; then
	# tomorrow is planned for whoever is in the crew now.
	var career := world.career.on_day_end()
	world.career.set_crew(Career.count_crew(world))
	var r := build_results()
	r["career"] = career
	r["tomorrow"] = _tomorrow(r)
	_headline_results(r)
	_tour_results(r)
	last_results = r
	phase = GameConst.Phase.RESULTS
	world.replicator.publish(&"results", r)
	Events.day_results.emit(r)
	_phase_changed()
	Saves.autosave(world)   # hook: F1 safe point: the day is settled


# -----------------------------------------------------------------------------
# The Morning Paper
# -----------------------------------------------------------------------------

func paper_pending() -> bool:
	return phase == GameConst.Phase.MORNING and not paper.get("offers", []).is_empty() and int(paper.get("pick", -1)) == -1


func headline() -> Dictionary:
	var i := int(paper.get("pick", -1))
	var offers: Array = paper.get("offers", [])
	return offers[i] if i >= 0 and i < offers.size() else {}


## Authority: the crew picked story `i` from this morning's paper (-1 bins
## it: an ordinary day).
func choose_headline(i: int) -> void:
	if not paper_pending() or i >= paper["offers"].size():
		return
	if i < 0:
		paper["pick"] = -2
		Audio.play_ui(&"ui_back")
		_publish_paper()
		return
	paper["pick"] = i
	var h: Dictionary = paper["offers"][i]
	today = (h["fx"] as Dictionary).duplicate()
	var fx := today
	if fx.has("cash"):
		world.economy.earn(float(fx["cash"]), "Newspaper ad")
	if fx.has("free"):
		var items := []
		for k in int(fx.get("crates", 1)):
			items.push_back({"supply": String(fx["free"])})
		world.deliveries.schedule_extra(items, 5.0, "Farmer's surplus")
	_plan_story(fx)
	Audio.play_ui(&"ui_confirm")
	Events.notify(String(h["title"]), &"big", Pal.UI_ACCENT)
	Events.notify("Today's story: %s" % String(h["text"]), &"tip")
	_publish_paper()


## Re-plans today's guests for a story: more or fewer of them, and bookings.
func _plan_story(fx: Dictionary) -> void:
	if fx.has("groups_mult") or fx.has("burst") or fx.has("party") or fx.has("critic") or fx.has("critics"):
		var cm := world.customers
		cm.plan_day(day, world.economy.reputation, float(fx.get("groups_mult", 1.0)))
		var at := float(fx.get("hour", world.format.open_hour + 1))
		if fx.has("burst"):
			var arch := "tourists" if world.format.archetypes.has(&"tourists") else "regular_folks"
			for k in int(fx["burst"]):
				cm.add_booking(at + 0.03 * k, arch, "booking")
		if fx.has("party"):
			cm.add_booking(at + 0.4, "family" if world.format.archetypes.has(&"family") else "regular_folks", "party")
		if fx.has("critic"):
			cm.add_booking(at + 0.6, "critic", "")
		if fx.has("critics"):
			# The Grand Review: critics spread through the day.
			var span := float(world.format.close_hour - world.format.open_hour)
			var n := int(fx["critics"])
			for k in n:
				cm.add_booking(world.format.open_hour + span * (k + 0.7) / (n + 0.5), "critic", "")
		stats["groups_planned"] = cm.schedule.size()
		_publish_forecast()


## The prep panel's forecast: today's guests, rushes, goals, events, and the
## career's notes (seats, easing, rent, warnings). In the evening the notes
## are about tomorrow.
func _publish_forecast() -> void:
	if world.replicator == null:
		return
	var cm := world.customers
	var morning := phase == GameConst.Phase.MORNING
	world.replicator.publish(&"forecast", {"f": world.disasters.forecast.duplicate(), "g": cm.schedule.size(), "rh": cm.rush_hours(),
		"goals": goals.map(func(g): return "%s (+%s)" % [g["text"], GameConst.money(g["reward"])]),
		"n": world.career.notes(morning, cm.plan_info), "crew": world.career.crew})


## Host, morning: the crew changed before the doors opened (someone joined or
## left): plan today's guests again for the new crew. Once the first guests
## have arrived nothing is re-planned; the next morning counts.
func _check_crew() -> void:
	if phase != GameConst.Phase.MORNING or _warned.has("guests") or world.customers.active_groups() > 0:
		return
	var n := Career.count_crew(world)
	if n == world.career.crew:
		return
	world.career.set_crew(n)
	world.customers.plan_day(day, world.economy.reputation)
	_plan_story(today)
	_pick_goals()
	stats["groups_planned"] = world.customers.schedule.size()
	_publish_forecast()
	Events.notify("Today's guests re-planned for a crew of %d" % n, &"info")


func _publish_paper() -> void:
	if world.replicator:
		world.replicator.publish(&"paper", {"paper": paper, "today": today})


func apply_shared_paper(d: Dictionary) -> void:
	paper = d.get("paper", {})
	today = d.get("today", {})


func rep_mult() -> float:
	if held:   # hook: T1
		return 0.0
	return float(today.get("rep_mult", 1.0))


func tips_mult() -> float:
	return float(today.get("tips_mult", 1.0))


func equip_mult() -> float:
	return float(today.get("equip_mult", 1.0))


## How often guests pick `r` today (a craze, a heatwave for drinks).
func recipe_weight(r: RecipeDef) -> float:
	var w := 1.0
	if String(today.get("recipe", "")) == String(r.id):
		w *= float(today.get("weight", 1.0))
	if r.container == "mug":
		w *= float(today.get("drinks", 1.0))
	return w


func price_mult(r: RecipeDef) -> float:
	var m := 1.0
	if String(today.get("recipe", "")) == String(r.id):
		m *= float(today.get("price", 1.0))
	if r.container == "mug":
		m *= float(today.get("drink_price", 1.0))
	return m


## Bookings pay their bonus at the end of the day if they went well.
func _headline_results(r: Dictionary) -> void:
	var h := headline()
	if h.is_empty():
		return
	var line := ""
	var good := true
	if today.has("burst"):
		var n := int(today["burst"])
		if _booked["lost"] == 0 and _booked["seen"] >= n:
			world.economy.earn(float(today["bonus"]), "Coach party bonus")
			line = "Every coach group served: +%s" % GameConst.money(float(today["bonus"]))
		else:
			good = false
			line = "Coach party: %d of %d groups served, so no bonus" % [_booked["seen"], n]
	elif today.has("party"):
		if _booked["party_happy"]:
			world.economy.earn(float(today["bonus"]), "Birthday party bonus")
			line = "The birthday party loved it: +%s" % GameConst.money(float(today["bonus"]))
		else:
			good = false
			line = "The birthday party didn't go well: no bonus"
	r["headline"] = {"title": String(h["title"]), "line": line, "good": good}
	r["money"] = snappedf(world.economy.money, 0.01)


## Franchise Tour: count the day toward the run and, on a leg's last day
## (or a struck run), give the verdict.
func _tour_results(r: Dictionary) -> void:
	var t := world.tour
	if t.is_empty():
		return
	t["earned"] = float(t.get("earned", 0.0)) + maxf(float(r.get("revenue", 0.0)), 0.0)
	var rep := world.economy.reputation
	var v := Tour.verdict(t, day, rep)
	var nl := Tour.next_location(t)
	if v == "complete":
		nl = Tour.LEGS[0]   # where the endless tour would go next
	var nt := t.duplicate()
	nt["leg"] = Tour.leg(t) + 1
	r["tour"] = {
		"leg": Tour.leg(t), "legs": Tour.LEGS.size(), "day": day, "days": Tour.DAYS,
		"target": Tour.target(t), "rep": snappedf(rep, 0.01), "verdict": v,
		"place": Tour.place_name(Tour.location(t)), "next": Tour.place_name(nl) if nl != &"" else "",
		"next_target": Tour.target(nt), "loop": Tour.is_loop(t),
		"score": Tour.score(t, rep), "strike": t.get("strike", false),
	}
	world.replicator.publish(&"tour", t)


## One Strike: a table walked out, so the tour ends tonight.
func _strike_out() -> void:
	if phase == GameConst.Phase.SERVICE:
		world.customers.send_everyone_home()
		_begin_closing()
	if phase == GameConst.Phase.CLOSING:
		finish_day()


func continue_from_results() -> void:
	if phase != GameConst.Phase.RESULTS or world.career.closed:
		return   # a closed restaurant goes no further: retry the day or accept it
	phase = GameConst.Phase.EVENING
	hour = evening_hour()
	Events.notify("Evening — plan tomorrow: expand, buy, rearrange", &"info")
	_publish_forecast()   # the evening's notes are about tomorrow
	_phase_changed()
	Saves.autosave(world)   # hook: F1 safe point: the start of the evening


func start_next_day() -> void:
	if phase != GameConst.Phase.EVENING or world.career.closed:
		return
	world.build.drop_all_carried()
	_discard_leftovers()   # nothing prepped in the evening keeps overnight either
	day += 1
	_begin_morning(false)


func _discard_leftovers() -> void:
	# Prepared food doesn't keep overnight; whole ingredients in crates do.
	for it in world.items_in_world():
		if it is FoodItem:
			var f := it as FoodItem
			var prepared := f.cook > 0.0 or f.def.has_tag("prepared") or f.spoiled
			if prepared:
				stats_add(&"waste", 1, f.def_id)
				stats_add(&"waste_cost", f.def.unit_cost)
				world.despawn(f)
		elif it is DishItem:
			var d := it as DishItem
			if not d.contents.is_empty():
				for c in d.contents:
					stats_add(&"waste", 1, c["id"])
				d.make_dirty()


func build_results() -> Dictionary:
	var sat: float = stats["sat_sum"] / maxf(stats["sat_n"], 1)
	var used := []
	var ing: Dictionary = stats["ingredients_used"]
	for k in ing:
		if ing[k] > 0:
			used.push_back({"id": String(k), "name": Content.display_name(k), "n": ing[k]})
	used.sort_custom(func(a, b): return a["n"] > b["n"])
	return {
		"day": day,
		"revenue": snappedf(stats["revenue"], 0.01),
		"expenses": snappedf(stats["expenses"], 0.01),
		"profit": snappedf(stats["revenue"] - stats["expenses"], 0.01),
		"people_served": stats["people_served"],
		"groups_served": stats["groups_served"],
		"groups_lost": stats["groups_lost"],
		"balked": stats["balked"],
		"orders_missed": stats["orders_missed"],
		"refused": stats["refused"],
		"satisfaction": snappedf(sat, 0.01),
		"waste": stats["waste"],
		"waste_cost": snappedf(stats["waste_cost"], 0.01),
		"ingredients": used,
		"dishes_washed": stats["dishes_washed"],
		"repairs": stats["repairs"],
		"fires": stats["fires"],
		"reputation": snappedf(world.economy.reputation, 0.01),
		"reputation_delta": snappedf(world.economy.reputation - stats["rep_start"], 0.01),
		"money": snappedf(world.economy.money, 0.01),
		"rep_walkouts": snappedf(stats.get("rep_walkouts", 0.0), 0.01),
		"lost_sales": snappedf(stats.get("lost_sales", 0.0), 0.01),
		"best_streak": stats.get("best_streak", 0),
		"desserts": int(stats.get("desserts", 0)), "desserts_missed": int(stats.get("desserts_missed", 0)), "perfect": int(stats.get("perfect", 0)),   # hook: V3 (the results screen shows them)
		"groups_planned": stats.get("groups_planned", 0),
		"groups_tomorrow": int(world.customers.planned_groups(day + 1, world.economy.reputation)["n"]),
		"goals": goals.map(func(g): return {"text": g["text"], "reward": g["reward"], "done": g["done"]}),
		"rep_start": snappedf(float(stats.get("rep_start", world.economy.reputation)), 0.01),
		"milestone_cash": snappedf(float(stats.get("milestone_cash", 0.0)), 0.01),
		"seed": world.career.run_seed,
	}


## Tomorrow at a glance, and why: {"groups", "why": [...], "notes": [...]}.
func _tomorrow(r: Dictionary) -> Dictionary:
	var info := world.customers.planned_groups(day + 1, world.economy.reputation)
	var c := world.career
	return {"groups": int(info["n"]), "crew": c.crew,
		"why": c.tomorrow_reasons(int(info["n"]), int(r.get("groups_planned", 0)), float(r.get("reputation_delta", 0.0)), info),
		"notes": c.notes(false, info)}


# -----------------------------------------------------------------------------
# Stats
# -----------------------------------------------------------------------------

func stats_add(key: StringName, amount: float, sub: StringName = &"") -> void:
	if stats.is_empty():
		return
	var k := String(key)
	if k == "ingredients_used":
		var d: Dictionary = stats["ingredients_used"]
		d[sub] = d.get(sub, 0) + amount
		return
	stats[k] = stats.get(k, 0) + amount


# -----------------------------------------------------------------------------
# Daily goals: two small targets each morning, paid when the day ends
# -----------------------------------------------------------------------------

func _pick_goals() -> void:
	goals.clear()
	var rng := Career.rng(world, "goals", day)
	var people := 0
	for e in world.customers.schedule:
		people += 2
	var serve_n := maxi(4, int(round(people * 0.55)))
	var pool := [
		{"id": "serve", "text": "Serve %d guests" % serve_n, "target": serve_n, "reward": 50.0},
		{"id": "no_walkouts", "text": "Nobody walks out", "target": 0, "reward": 60.0},
		{"id": "perfect", "text": "Serve %d perfect dishes" % maxi(3, serve_n / 2), "target": maxi(3, serve_n / 2), "reward": 45.0},
		{"id": "streak", "text": "A streak of 5 happy tables", "target": 5, "reward": 55.0},
		{"id": "no_waste", "text": "Waste at most 3 ingredients", "target": 3, "reward": 40.0},
	]
	if day <= 1:
		pool = pool.slice(0, 3)   # simple ones on the first day
	for i in range(pool.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp = pool[i]
		pool[i] = pool[j]
		pool[j] = tmp
	for k in 2:
		var g: Dictionary = pool[k].duplicate()
		g["done"] = false
		goals.push_back(g)


## Marks goals reached so far (`final`: the day is over, so "nobody walked
## out" and "little waste" can be judged, and rewards are paid).
func _check_goals(final := false) -> void:
	for g in goals:
		if g["done"]:
			continue
		var ok := false
		match String(g["id"]):
			"serve": ok = int(stats.get("people_served", 0)) >= int(g["target"])
			"perfect": ok = int(stats.get("perfect", 0)) >= int(g["target"])
			"streak": ok = int(stats.get("best_streak", 0)) >= int(g["target"])
			"no_walkouts": ok = final and int(stats.get("groups_lost", 0)) == 0 and int(stats.get("people_served", 0)) > 0
			"no_waste": ok = final and int(stats.get("waste", 0)) <= int(g["target"]) and int(stats.get("people_served", 0)) > 0
		if ok:
			g["done"] = true
			if not final:
				Events.notify("Goal done: %s! (+%s tonight)" % [g["text"], GameConst.money(g["reward"])], &"big", Pal.UI_GOOD)
				Audio.play_ui(&"level_up")
	if final:
		for g in goals:
			if g["done"]:
				world.economy.earn(float(g["reward"]), "Goal: %s" % g["text"])


## Tips go up with every happy table in a row (up to +50%).
func tip_bonus() -> float:
	return 0.1 * mini(streak, 5)


func record_group(g: CustomerGroup, satisfaction: float, upset: bool) -> void:
	var weight := g.archetype.reputation_weight
	if upset:
		# Walking out costs: reputation (fewer guests tomorrow), the sale, and
		# the streak. Say so, loudly, so it's clear what went wrong.
		stats["groups_lost"] += 1
		# (an easy day after a rough one softens this, never to nothing: see Career.EASE)
		var loss := 0.12 * weight * Difficulty.factor("rep_loss") * rep_mult() * Stats.mul_of(world, &"rep_loss")
		world.economy.change_reputation(-loss)
		if g.tag != "":
			_booked["lost"] += 1
		stats["rep_walkouts"] = stats.get("rep_walkouts", 0.0) + loss
		var lost := g.unserved_value()
		stats["lost_sales"] = stats.get("lost_sales", 0.0) + lost
		var who := g.label()
		var msg := "%s walked out!  −%.2f★" % [who, loss]
		if lost >= 1.0:
			msg += "  (lost %s)" % GameConst.money(lost)
		if streak >= 2:
			msg += "  · streak lost"
		Events.notify(msg, &"error")
		streak = 0
		_publish()
		if world.tour.get("strike", false) and not world.tour.get("struck", false):
			world.tour["struck"] = true
			Events.notify("One strike! The tour ends tonight.", &"big", Pal.UI_BAD)
			_strike_out.call_deferred()
		Events.customer_left.emit(false, g.members[0].global_position if not g.members.is_empty() else Vector3.ZERO)
		return
	if satisfaction >= 0.6:
		streak += 1
		Audio.play_at(&"customer_happy", g.members[0].global_position if not g.members.is_empty() else Vector3.ZERO, -4.0)  # hook: W1
		stats["best_streak"] = maxi(int(stats.get("best_streak", 0)), streak)
		if streak in [3, 5, 8, 12, 20]:
			Events.notify("Hot streak ×%d — tips +%d%%" % [streak, roundi(tip_bonus() * 100.0)], &"big", Pal.UI_GOOD)
		_publish()
	stats["groups_served"] += 1
	stats["people_served"] += g.members.size()
	_check_goals()
	stats["sat_sum"] += satisfaction * g.members.size()
	stats["sat_n"] += g.members.size()
	var rep := (satisfaction - 0.62) * 0.09 * weight
	if rep < 0.0:
		rep *= Difficulty.factor("rep_loss") * Stats.mul_of(world, &"rep_loss")
	world.economy.change_reputation(rep * rep_mult())
	if g.tag == "booking":
		_booked["seen"] += 1
	elif g.tag == "party" and satisfaction >= 0.6:
		_booked["party_happy"] = true
	Events.customer_left.emit(true, g.members[0].global_position if not g.members.is_empty() else Vector3.ZERO)


func record_balk(people: int) -> void:
	stats["balked"] = stats.get("balked", 0) + people
	world.economy.change_reputation(-0.01 * people)


# -----------------------------------------------------------------------------
# Tick
# -----------------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	if world == null or not Net.is_authority():
		return
	match phase:
		GameConst.Phase.MORNING:
			if auto_open and not paper_pending() and not held:   # hook: T1
				prep_left = maxf(prep_left - delta, 0.0)
			hour = morning_hour() + 3.0 * (1.0 - prep_left / maxf(prep_total, 1.0))
			for w in [30, 10]:
				if prep_left <= w and not _warned.has(w) and prep_total > w + 5:
					_warned[w] = true
					Events.notify("Doors open in %d seconds!" % w, &"big" if w == 10 else &"warning", Pal.UI_WARN)
					Audio.play_ui(&"timer_ring")
			if prep_left <= 14.0 and not _warned.has("guests"):
				_warned["guests"] = true
				world.customers.early_arrival()
			if prep_left <= 0.0:
				open_restaurant()
		GameConst.Phase.SERVICE:
			if not held:   # hook: T1
				elapsed += delta
			var span := float(world.format.close_hour - world.format.open_hour)
			hour = world.format.open_hour + span * elapsed / world.format.service_seconds
			if hour >= world.format.close_hour:
				hour = world.format.close_hour
				_begin_closing()
			var rush := world.customers.is_rush_hour(hour)
			if rush != _was_rush:
				_was_rush = rush
				if rush:
					Events.notify("RUSH HOUR!", &"big", Pal.UI_BAD)
					Audio.play_ui(&"timer_ring")
				_phase_changed()
		GameConst.Phase.CLOSING:
			hour = minf(hour + delta / 30.0, world.format.close_hour + 2.0)
			_closing_t += delta
			if _closing_t > CLOSING_LIMIT and world.customers.active_groups() > 0:
				Events.notify("Last orders long gone: the remaining guests head home", &"info")
				world.customers.send_everyone_home()
			if can_finish_day():
				_close_t += delta
				if _close_t >= 3.0:
					finish_day()
			else:
				_close_t = 0.0
		GameConst.Phase.EVENING:
			hour = minf(hour + delta / 90.0, evening_hour() + 2.0)
	world.lighting.set_hour(hour)
	_sync_t -= delta
	if _sync_t <= 0.0:
		_sync_t = 0.5
		_publish()
		_check_crew()


## The clock follows the restaurant's hours: a coffee shop's prep starts
## before dawn, a bar's evening planning happens after midnight.
## hook: T1. The test kitchen opens and closes its doors at will, without
## the rest of a day's transitions.
func set_phase_quietly(p: int) -> void:
	phase = p
	if p == GameConst.Phase.MORNING:
		hour = morning_hour()
	elif p == GameConst.Phase.SERVICE:
		hour = float(world.format.open_hour)
		elapsed = 0.0
	_phase_changed()


func morning_hour() -> float:
	return world.format.open_hour - 3.0


func evening_hour() -> float:
	return maxf(world.format.close_hour + 0.5, 21.5)


func is_rush() -> bool:
	return phase == GameConst.Phase.SERVICE and _was_rush


func _phase_changed() -> void:
	world.lighting.set_hour(hour)
	_publish()
	Events.phase_changed.emit(phase)
	_update_music()


func _update_music() -> void:
	match phase:
		GameConst.Phase.MORNING:
			Audio.set_music_state(&"prep")
		GameConst.Phase.SERVICE:
			Audio.set_music_state(&"rush" if _was_rush else &"service")
		GameConst.Phase.CLOSING, GameConst.Phase.RESULTS, GameConst.Phase.EVENING:
			Audio.set_music_state(&"closing")


func _publish() -> void:
	if world.replicator:
		world.replicator.publish(&"day", {"d": day, "p": phase, "h": snappedf(hour, 0.01), "e": snappedf(elapsed, 0.1), "r": _was_rush, "pl": snappedf(prep_left, 0.1), "sk": streak})


func apply_shared(d: Dictionary) -> void:
	var old_phase := phase
	var old_rush := _was_rush
	day = d.get("d", day)
	phase = d.get("p", phase)
	hour = d.get("h", hour)
	elapsed = d.get("e", elapsed)
	_was_rush = d.get("r", false)
	prep_left = d.get("pl", prep_left)
	streak = d.get("sk", streak)
	world.lighting.set_hour(hour)
	if old_phase != phase or old_rush != _was_rush:
		Events.phase_changed.emit(phase)
		_update_music()
	Events.clock_changed.emit(hour)


func phase_name() -> String:
	return GameConst.PHASE_NAMES[phase]
