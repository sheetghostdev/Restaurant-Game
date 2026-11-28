extends Node
## Headless test of progression (package P1): crew-size scaling and the seats
## cap, the comeback rule, milestones, rent, failing (warning, final notice,
## the loan, closure, retrying), the Grand Review and legendary, the profile
## (medals, reload, a damaged file), run seeds, per-restaurant difficulty and
## the Franchise Tour's continuity and endless loop.
## Run: tools/dev/gd.sh test progress_test

var failures := 0
var checks := 0
var main: Node
var w: GameWorld
var _log: Array[String] = []

const PROFILE := "user://progress_test_profile.json"


func _ready() -> void:
	Saves.active_slot = "progress_test"
	Saves.delete()
	Saves.delete("progress_test_retry")
	_wipe_profile()
	Profile.use_path(PROFILE)
	Engine.time_scale = 4.0
	main = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await get_tree().process_frame
	await t_scaling()
	await t_seats_cap()
	await t_crew_changes()
	await t_comeback()
	await t_milestones()
	await t_rent()
	await t_fail_path()
	await t_ending()
	await t_profile()
	await t_seeds()
	await t_difficulty()
	await t_tour()
	print("")
	print("==== %d checks, %d failures ====" % [checks, failures])
	for l in _log:
		print(l)
	Saves.delete()
	Saves.delete("progress_test_retry")
	_wipe_profile()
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


func wait(sec: float) -> void:
	await get_tree().create_timer(sec).timeout


## Waits (real time, up to `limit` s) until `cond` holds: physics can lag
## behind timers on a busy machine.
func wait_until(cond: Callable, limit := 4.0) -> void:
	var t := 0.0
	while not cond.call() and t < limit:
		await get_tree().create_timer(0.1, true, false, true).timeout
		t += 0.1


func _wipe_profile() -> void:
	var dir := DirAccess.open("user://")
	if dir == null:
		return
	for f in dir.get_files():
		if f.begins_with("progress_test_profile"):
			dir.remove(f)


func start(setup := {}) -> void:
	var s := {"location": "main_street", "format": "diner", "seed": "4242", "difficulty": 1}
	s.merge(setup, true)
	main.start_offline(false, s)
	await wait(0.6)
	w = GameWorld.current
	w.day.auto_open = false


## Plays the current day straight to its results (no guests unless the test
## added some).
func finish_day() -> Dictionary:
	w.day.auto_open = false
	if w.day.phase == GameConst.Phase.MORNING:
		w.debug_command("start_service", [])
		await wait(0.2)
	w.debug_command("end_service", [])
	await wait(0.3)
	w.debug_command("end_service", [])
	await wait(0.4)
	return w.day.last_results


## Results → evening → the next morning.
func next_day() -> void:
	if w.day.phase == GameConst.Phase.RESULTS:
		w.day.continue_from_results()
	if w.day.phase == GameConst.Phase.EVENING:
		w.day.start_next_day()
	await wait(0.2)
	w.day.auto_open = false


## A group that walked out (`happy` false) or was served at `sat`.
func group_result(happy: bool, sat := 0.9) -> void:
	var g := w.customers.spawn_group(Content.archetype(&"regular_folks"), true)
	w.day.record_group(g, sat, not happy)


func t_scaling() -> void:
	print("[crew scaling]")
	await start()
	var inc := true
	var pat := true
	for n in range(2, 7):
		inc = inc and Career.crew_guests(n) > Career.crew_guests(n - 1) and Career.growth_cap(n) > Career.growth_cap(n - 1)
		pat = pat and Career.crew_patience(n) <= Career.crew_patience(n - 1)
	check(inc, "more players: more guests and a higher ceiling on growth")
	check(pat and Career.crew_patience(1) > 1.0 and Career.crew_patience(6) < 1.0, "a solo player's guests are more patient, a crowd's less")
	var cm := w.customers
	var day1 := []
	var fits := true
	for n in range(1, 7):
		w.career.set_crew(n)
		var p := cm.planned_groups(1, 1.0)
		day1.push_back(int(p["n"]))
		fits = fits and int(p["wanted"]) <= int(p["cap"])
	print("     day 1 groups for 1..6 players: ", day1)
	var rising := true
	for i in range(1, day1.size()):
		rising = rising and day1[i] >= day1[i - 1]
	check(rising and day1[5] > day1[0] * 2, "day one grows with the crew %s" % str(day1))
	check(day1[0] >= 3 and day1[0] <= 5, "solo day one is gentle (%d groups)" % day1[0])
	check(day1[5] >= 10, "six players have work for everyone on day one (%d groups)" % day1[5])
	check(fits, "the starting dining room seats day one's guests for every crew size (cap %d)" % cm.seat_cap())
	w.career.set_crew(1)
	check(is_equal_approx(w.stats.mul(&"patience"), Career.crew_patience(1)) and is_equal_approx(w.stats.mul(&"guests"), Career.crew_guests(1)), "crew size goes through the stats (source \"crew\")")
	# Solo, days 1–14, the rating climbing from 1 to 3 stars: never more than a
	# skilled cook alone can serve.
	var solo := []
	for d in range(1, 15):
		solo.push_back(int(cm.planned_groups(d, 1.0 + 2.0 * (d - 1) / 13.0)["n"]))
	print("     solo days 1..14: ", solo)
	check(solo.max() <= 10 and solo[13] > solo[0], "solo stays playable to day 14 without staff (at most %d groups)" % solo.max())
	w.career.set_crew(6)
	var six := cm.planned_groups(14, 3.0)
	check(int(six["wanted"]) > int(six["cap"]) and int(six["n"]) == int(six["cap"]), "six players on day 14 outgrow the starting tables: capped at %d (wanted %d)" % [six["n"], six["wanted"]])
	w.career.set_crew(1)


func t_seats_cap() -> void:
	print("[seats cap]")
	var cm := w.customers
	var full := cm.seat_cap()
	check(full == int(floor(cm.table_count() * w.format.service_seconds / Career.SEAT_TURN_SECONDS)), "the cap is tables × service ÷ %ds (%d tables: %d groups)" % [int(Career.SEAT_TURN_SECONDS), cm.table_count(), full])
	# Take all but one table cluster away.
	var keep := cm.clusters()[0]["tables"] as Array
	for f in w.grid.all_fixtures().duplicate():
		if f.get_component("SeatingTable") and not keep.has(f):
			w.despawn(f)
	cm.mark_tables_dirty()
	await wait(0.1)
	check(cm.table_count() == 1 and cm.seat_cap() == Career.MIN_GROUPS + 1, "one table left: %d groups a day" % cm.seat_cap())
	w.career.set_crew(4)
	cm.plan_day(6, 3.0)
	w.day._publish_forecast()
	var fc: Dictionary = w.replicator.shared.get(&"forecast", {})
	var said := (fc.get("n", []) as Array).any(func(n): return String(n[0]).contains("tables"))
	check(cm.schedule.size() == cm.seat_cap() and said, "a big day is capped by the seats, and the forecast says so (%d groups)" % cm.schedule.size())
	w.career.set_crew(1)


func t_crew_changes() -> void:
	print("[crew joins and leaves]")
	await start()
	var before := w.customers.schedule.size()
	check(w.career.crew == 1, "a solo morning is planned for one")
	var p2 := w.add_local_player(Inputs.PAD_BASE + 1)
	await wait_until(func(): return w.career.crew == 2)
	check(w.career.crew == 2 and w.customers.schedule.size() > before, "a second player joining before opening re-plans the day (%d → %d groups)" % [before, w.customers.schedule.size()])
	w.debug_command("start_service", [])
	await wait(0.2)
	var during := w.customers.schedule.size()
	var p3 := w.add_local_player(Inputs.PAD_BASE + 2)
	await wait(0.4)
	check(w.career.crew == 2 and w.customers.schedule.size() == during, "a third joining mid-service changes nothing today")
	var r := await finish_day()
	check(int(r.get("career", {}).get("crew", 0)) == 2 and w.career.crew == 3, "tomorrow is planned for three (today was two)")
	var why := ", ".join(r.get("tomorrow", {}).get("why", []))
	check(why.contains("crew of 3"), "and the results say so (%s)" % why)
	w.despawn(p3)
	w.despawn(p2)
	await next_day()
	await wait(0.3)
	check(w.career.crew == 1, "players who left aren't planned for the next morning")


func t_comeback() -> void:
	print("[a way back]")
	await start()
	await next_day()   # day 2
	w.debug_command("start_service", [])
	await wait(0.2)
	var rep0 := w.economy.reputation
	for k in 3:
		group_result(false)
	var loss_normal := (rep0 - w.economy.reputation) / 3.0
	var normal_tomorrow := w.customers.expected_groups(3, w.economy.reputation)
	var r := await finish_day()
	var ease: Dictionary = r.get("career", {}).get("ease", {})
	check(int(ease.get("level", 0)) == 1 and String(ease.get("why", "")) != "", "three walkouts: tomorrow is eased (%s)" % ease.get("why", ""))
	check(w.stats.has_source(&"comeback") and w.stats.mul(&"guests") < Career.crew_guests(1) and w.stats.mul(&"patience") > Career.crew_patience(1), "fewer, more patient guests (stats source \"comeback\")")
	check(int(r["groups_tomorrow"]) < normal_tomorrow or int(r["groups_tomorrow"]) == Career.MIN_GROUPS, "tomorrow's forecast is smaller (%d, not %d)" % [r["groups_tomorrow"], normal_tomorrow])
	var notes: Array = r.get("tomorrow", {}).get("notes", [])
	check(notes.any(func(n): return String(n[0]).contains("easy day")), "and the results say why, and how to get back")
	await next_day()   # day 3, eased
	var fc: Dictionary = w.replicator.shared.get(&"forecast", {})
	check((fc.get("n", []) as Array).any(func(n): return String(n[0]).begins_with("Easy day")), "the morning forecast explains the easy day")
	w.debug_command("start_service", [])
	await wait(0.2)
	var rep1 := w.economy.reputation
	group_result(false)
	var loss_eased := rep1 - w.economy.reputation
	check(loss_eased > 0.0 and loss_eased < loss_normal * 0.95, "a walkout still costs stars on an easy day, just less (%.3f vs %.3f)" % [loss_eased, loss_normal])
	for k in 3:
		group_result(true, 0.95)
	var rep2 := w.economy.reputation
	r = await finish_day()
	var cr: Dictionary = r.get("career", {})
	check(cr.has("bounced") and w.economy.reputation > rep2 + Career.BOUNCE_REP - 0.01, "served well with one walkout: bounced back (+%.2f★)" % Career.BOUNCE_REP)
	check(int(cr.get("ease", {}).get("level", 9)) == 0 and not w.stats.has_source(&"comeback"), "and the easing lets go: a normal day tomorrow")
	check(Profile.is_unlocked(&"badge_heart"), "bouncing back unlocks the Heart Pin")


func t_milestones() -> void:
	print("[milestones]")
	await start()
	var cash := w.economy.money
	w.economy.change_reputation(0.55)
	check(w.career.has_milestone("stars_1_5"), "1.5★ reached: Rising Star")
	check(absf(w.economy.money - cash - 100.0) < 0.01, "it pays its reward on the spot")
	var pop := w.hud.get_node_or_null("MilestonePopup") as MilestonePopup
	check(pop != null and pop.is_showing(), "with a celebration on screen")
	check(Profile.is_unlocked(&"hat_cap"), "and unlocks the Diner Cap")
	cash = w.economy.money
	w.economy.change_reputation(-0.2)
	w.economy.change_reputation(0.2)
	check(absf(w.economy.money - cash) < 0.01 and w.career.today_milestones.size() == 1, "dropping below and climbing back doesn't fire it again")
	w.economy.change_reputation(2.0 - w.economy.reputation)
	check(w.career.has_milestone("stars_2") and Profile.medal("main_street", "diner") != "", "2★: a bronze medal for the Diner on Main Street (%s)" % Profile.medal("main_street", "diner"))
	check(is_equal_approx(w.career.stars_reached(), 2.0), "stars_reached() is the best rating so far (for unlock gates)")
	w.day.day = 7
	w.career.served_total = 99
	w.debug_command("start_service", [])
	await wait(0.2)
	group_result(true, 0.8)
	cash = w.economy.money
	var r := await finish_day()
	var ids: Array = r.get("career", {}).get("milestones", []).map(func(m): return m["id"])
	check("day_7" in ids and "served_100" in ids, "day 7 and the 100th guest: First Week and 100 Guests (%s)" % str(ids))
	check(float(r.get("milestone_cash", 0.0)) >= 250.0 - 0.01, "the day's milestone rewards are on the results (%s)" % GameConst.money(float(r.get("milestone_cash", 0.0))))
	w.economy.change_reputation(0.01)
	check(w.career.reached.size() == 4, "each milestone fires once (%d reached)" % w.career.reached.size())
	check(Saves.save_game(w), "saved")
	main.start_offline(true)
	await wait(0.6)
	w = GameWorld.current
	check(w.career.has_milestone("day_7") and w.career.has_milestone("stars_2") and w.career.served_total >= 100, "milestones survive save and load")


func t_rent() -> void:
	print("[rent]")
	await start()
	check(w.career.rent_day() == Career.RENT_EVERY, "the first rent is due on day %d" % Career.RENT_EVERY)
	var fc: Dictionary = w.replicator.shared.get(&"forecast", {})
	check((fc.get("n", []) as Array).any(func(n): return String(n[0]).contains("rent")), "the forecast shows when rent is due")
	await finish_day()
	await next_day()
	await finish_day()
	await next_day()
	var amt := w.career.rent_amount()
	var cash := w.economy.money
	var r := await finish_day()
	check(absf(float(r.get("career", {}).get("rent", {}).get("paid", 0.0)) - amt) < 0.01, "day 3 ends with the rent: %s" % GameConst.money(amt))
	check(w.economy.money < cash - amt + 0.01 and w.economy.ledger.any(func(e): return e["label"] == "Rent"), "charged to the till (on the ledger)")
	check(int(r["career"]["rent_next"]["day"]) == 2 * Career.RENT_EVERY, "next rent: day %d" % int(r["career"]["rent_next"]["day"]))
	w.grid.built_expansions.push_back(&"patio")
	check(is_equal_approx(w.career.rent_amount(), amt + Career.RENT_PER_EXPANSION), "a bigger building, a bigger rent (%s)" % GameConst.money(w.career.rent_amount()))
	w.grid.built_expansions.pop_back()
	await next_day()
	r = await finish_day()
	check(not r.get("career", {}).has("rent"), "no rent on day 4")


func t_fail_path() -> void:
	print("[failing, recoverably]")
	await start()
	w.economy.money = -500.0
	var r := await finish_day()
	check(String(r["career"]["trouble"]["state"]) == "", "day one never counts")
	await next_day()
	w.economy.money = -500.0
	r = await finish_day()
	check(String(r["career"]["trouble"]["state"]) == "warning" and String(r["career"]["trouble"]["reason"]) == "debt", "deep in debt at the end of day 2: a warning")
	await next_day()
	w.economy.money = -500.0
	r = await finish_day()
	check(String(r["career"]["trouble"]["state"]) == "warning" and int(r["career"]["trouble"]["days_left"]) == 2, "a second day: still a warning (%d days left)" % int(r["career"]["trouble"]["days_left"]))
	await next_day()
	w.economy.money = -500.0
	r = await finish_day()
	check(String(r["career"]["trouble"]["state"]) == "final" and r["career"]["trouble"]["loan_offer"], "a third: the final notice, and the bank offers a loan")
	check(w.hud.results.visible and is_instance_valid(w.hud.results._loan_btn), "the results offer the loan")
	var cash := w.economy.money
	Net.request("career_loan")
	await wait(0.1)
	check(w.career.loan_taken and absf(w.economy.money - cash - Career.LOAN_CASH) < 0.01 and w.career.trouble_days == 0, "the loan: +%s and a clean slate" % GameConst.money(Career.LOAN_CASH))
	Net.request("career_loan")
	await wait(0.1)
	check(absf(w.economy.money - cash - Career.LOAN_CASH) < 0.01, "only once")
	await next_day()
	r = await finish_day()
	check(int(r["career"].get("loan_paid", {}).get("left", -1)) == Career.LOAN_DAYS - 1, "repaid a night at a time (%d left)" % int(r["career"].get("loan_paid", {}).get("left", -1)))
	# In trouble again, with no loan left: four days and it closes.
	for k in Career.CLOSE_AT:
		await next_day()
		w.economy.money = -900.0
		r = await finish_day()
	var closing_day := w.day.day
	check(String(r["career"]["trouble"]["state"]) == "closed" and w.career.closed, "four days in trouble in a row: closed")
	check(not r["career"]["trouble"]["loan_offer"], "no second loan")
	check(w.hud.results._continue.text.begins_with("Try today again"), "the results offer to try the day again")
	w.day.continue_from_results()
	check(w.day.phase == GameConst.Phase.RESULTS, "a closed restaurant can't carry on into the evening")
	check(Saves.has_save(w.career.retry_slot()), "this morning's save is kept for the retry")
	Net.request("career_retry")
	await wait(1.0)
	w = GameWorld.current
	check(w != null and w.day.day == closing_day and w.day.phase == GameConst.Phase.MORNING, "retry: back to the morning of day %d" % closing_day)
	check(w != null and not w.career.closed and w.career.trouble_days == Career.FINAL_NOTICE_AT, "on its final notice, one more chance")
	w.day.auto_open = false
	w.economy.money = -900.0
	r = await finish_day()
	check(w.career.closed, "still in debt that night: closed again")
	var closures := int(Profile.lifetime().get("closures", 0))
	Net.request("career_close")
	await wait(0.6)
	check(GameWorld.current == null or GameWorld.current.is_queued_for_deletion(), "accepting it goes back to the title")
	check(not Saves.has_save() and not Saves.has_save("progress_test_retry"), "the restaurant's saves are gone")
	check(int(Profile.lifetime().get("closures", 0)) == closures + 1, "the profile counts the closure")
	var rec: Dictionary = Profile.restaurants()[0]
	check(String(rec.get("outcome", "")) == "closed" and int(rec.get("days", 0)) == closing_day, "and records how far it got (day %d, %s)" % [int(rec.get("days", 0)), rec.get("outcome", "")])


func t_ending() -> void:
	print("[the Grand Review]")
	await start()
	w.economy.reputation = 4.9
	w.economy.change_reputation(0.08)
	check(w.career.has_milestone("stars_5"), "five stars reached")
	var r := await finish_day()
	check(w.career.review == "tomorrow" and r["career"].get("review_next", false), "the Grand Review is booked for tomorrow")
	await next_day()
	check(w.career.review == "today" and String(w.day.headline().get("id", "")) == "grand_review" and not w.day.paper_pending(), "review day: it replaces the paper")
	var critics := w.customers.schedule.filter(func(e): return e[1] == "critic").size()
	check(critics >= Career.REVIEW_CRITICS and w.day.rep_mult() == 2.0, "three critics booked, reviews count double (%d critics)" % critics)
	# Fail it first: two walkouts.
	w.debug_command("start_service", [])
	await wait(0.2)
	group_result(false)
	group_result(false)
	group_result(true, 0.9)
	w.economy.reputation = 5.0
	r = await finish_day()
	check(String(r["career"]["review"]["state"]) == "failed" and not w.career.legendary, "two walkouts: the review is failed")
	check(w.career.review == "", "and it isn't re-booked the same night")
	await next_day()
	w.economy.reputation = 5.0
	r = await finish_day()
	check(w.career.review == "tomorrow", "back at five stars: booked again")
	await next_day()
	w.debug_command("start_service", [])
	await wait(0.2)
	for k in 3:
		group_result(true, 0.95)
	var cash := w.economy.money
	r = await finish_day()
	check(String(r["career"]["review"]["state"]) == "passed" and w.career.legendary, "every table happy: passed, the restaurant is legendary")
	check(w.career.has_milestone("legendary") and w.economy.money >= cash + 1500.0 - 0.01, "with its own milestone and reward")
	check(Profile.medal("main_street", "diner") == "gold" and Profile.is_unlocked(&"hat_crown"), "a gold medal and the Golden Crown")
	var pop := w.hud.get_node_or_null("MilestonePopup") as MilestonePopup
	check(pop != null and pop.is_showing(), "celebrated on screen")
	await next_day()
	check(w.day.phase == GameConst.Phase.MORNING and not w.career.closed and w.career.review == "", "and play continues the next morning")


func t_profile() -> void:
	print("[profile]")
	Profile.flush()
	check(FileAccess.file_exists(PROFILE), "the profile is written to disk")
	var days := int(Profile.lifetime().get("days", 0))
	check(days > 10 and int(Profile.lifetime().get("guests", 0)) > 0, "lifetime: %d days, %d guests" % [days, int(Profile.lifetime().get("guests", 0))])
	Profile.load_profile()
	check(Profile.last_status == Profile.ST_OK and Profile.medal("main_street", "diner") == "gold" and int(Profile.lifetime()["days"]) == days, "it reloads: medals and stats intact")
	# Damage it: the backup is used.
	Profile.save_profile()
	Profile.save_profile()   # the backup is now this same profile
	var f := FileAccess.open(PROFILE, FileAccess.WRITE)
	f.store_string("{ this is not json")
	f.close()
	Profile.load_profile()
	check(Profile.last_status == Profile.ST_BACKUP and Profile.medal("main_street", "diner") == "gold", "a damaged profile falls back to the backup")
	var kept := DirAccess.get_files_at("user://") as PackedStringArray
	check(Array(kept).any(func(n): return n.begins_with("progress_test_profile.damaged")), "and the damaged file is kept aside")
	# Damage both: a fresh profile, never a crash.
	for p in [PROFILE, PROFILE.get_basename() + ".bak.json"]:
		var g := FileAccess.open(p, FileAccess.WRITE)
		g.store_string("garbage")
		g.close()
	Profile.load_profile()
	check(Profile.last_status == Profile.ST_DAMAGED and Profile.medals().is_empty(), "both damaged: a fresh profile")
	check(Profile.save_profile() and Profile.load_profile() == Profile.ST_OK, "which saves and loads cleanly")
	# The old best Tour score in the settings moves across.
	Settings._values["best_tour"] = 777
	_wipe_profile()
	Profile.load_profile()
	check(Profile.best_tour() == 777 and Tour.best_score() == 777, "the settings' best Tour score is migrated")
	Settings._values["best_tour"] = 0
	# Cosmetics and choices.
	check(Profile.cosmetics_unlocked().size() == Profile.DEFAULTS.size(), "a new profile has only the defaults")
	check(not Profile.set_choice(0, "hat", &"hat_crown"), "a locked hat can't be chosen")
	Profile.unlock_cosmetic(&"hat_crown")
	check(Profile.set_choice(2, "hat", &"hat_crown") and Profile.choice(2, "hat") == &"hat_crown" and Profile.choice(0, "hat") == &"hat_none", "each player picks their own (player 3 wears the crown)")
	check(not Profile.set_choice(1, "apron", &"hat_crown"), "a hat isn't an apron")
	check(Profile.award_medal("express", "bar", "silver") == "silver" and Profile.award_medal("express", "bar", "bronze") == "", "medals only go up")


## Everything a seed decides, for one restaurant on a few days.
func _run_fingerprint() -> Array:
	var out := []
	for d in range(2, 7):
		out.push_back(MorningPaper.offers(w, d).map(func(h): return h["id"] + str(h.get("fx", {}).get("hour", ""))))
	var saved_day := w.day.day
	w.day.day = 3
	w.day._pick_goals()
	out.push_back(w.day.goals.map(func(g): return g["id"]))
	w.build.deals.clear()   # (a new roll avoids the deals it replaces)
	w.build.roll_deals()
	out.push_back(w.build.deals.duplicate())
	w.day.day = saved_day
	w.customers.plan_day(4, 2.0)
	out.push_back(w.customers.schedule.map(func(e): return "%s@%.2f" % [e[1], e[0]]))
	seed(Career.day_seed(w, "events", 5))
	w.disasters.plan_day(5)
	out.push_back(w.disasters.today.map(func(e): return "%s@%.2f" % [e["id"], e["hour"]]))
	return out


func t_seeds() -> void:
	print("[seeds]")
	await start({"seed": "hello"})
	check(w.career.run_seed == Career.parse_seed("hello") and w.career.run_seed > 0, "a typed seed (a word works too): %d" % w.career.run_seed)
	check(int(Saves.meta().get("seed", 0)) == w.career.run_seed, "the seed is in the save's metadata")
	w.career.run_seed = 111
	var a := _run_fingerprint()
	var a2 := _run_fingerprint()
	w.career.run_seed = 222
	var b := _run_fingerprint()
	check(a == a2, "same seed, same run (paper, goals, deals, guests, events)")
	check(a != b, "different seed, different run")
	var differ := 0
	for i in a.size():
		if a[i] != b[i]:
			differ += 1
	check(differ >= 3, "and most of it differs (%d of %d parts)" % [differ, a.size()])
	w.career.run_seed = 111
	var name_a := _run_fingerprint()
	w.restaurant_name = "Somewhere Else"
	check(_run_fingerprint() == name_a, "the restaurant's name no longer decides the run")
	await start({"seed": ""})
	var s1 := w.career.run_seed
	await start({"seed": ""})
	check(s1 > 0 and w.career.run_seed > 0 and w.career.run_seed != s1, "no seed given: a new random one each time (%d, %d)" % [s1, w.career.run_seed])


func t_difficulty() -> void:
	print("[per-restaurant difficulty]")
	Settings._values["difficulty"] = Difficulty.NORMAL
	await start({"difficulty": Difficulty.RELAXED})
	check(w.difficulty_started == Difficulty.RELAXED and Difficulty.level() == Difficulty.RELAXED, "started on Relaxed while the setting says Normal")
	Settings._values["difficulty"] = Difficulty.HECTIC
	check(Difficulty.level() == Difficulty.RELAXED and is_equal_approx(Difficulty.factor("patience"), Difficulty.PRESETS[0]["patience"]), "changing the setting doesn't change this restaurant")
	check(Saves.save_game(w) and int(Saves.meta().get("difficulty", -1)) == Difficulty.RELAXED, "the save records Relaxed")
	main.start_offline(true)
	await wait(0.6)
	w = GameWorld.current
	check(Difficulty.level() == Difficulty.RELAXED, "and loading it plays on Relaxed again")
	await start({"difficulty": -1})
	check(Difficulty.level() == Difficulty.HECTIC, "a new restaurant with no choice takes the setting (Hectic)")
	Settings._values["difficulty"] = Difficulty.NORMAL


func t_tour() -> void:
	print("[tour: continuity and the endless loop]")
	main.start_offline(false, {"mode": "tour", "format": "diner", "seed": "77", "difficulty": 1})
	await wait(0.6)
	w = GameWorld.current
	w.day.auto_open = false
	var seed0 := w.career.run_seed
	check(int(w.tour.get("seed", 0)) == seed0, "the tour keeps its seed in its state")
	var leg0_day4 := w.customers.expected_groups(Tour.DAYS, 2.0)
	w.tour["leg"] = 1
	var leg1_day1 := w.customers.expected_groups(1, 2.0)
	w.tour["leg"] = 2
	var leg2_day1 := w.customers.expected_groups(1, 2.0)
	check(Career.demand_day(w, 1) == 2 * Tour.DAYS + 1, "the third place opens on demand day %d" % Career.demand_day(w, 1))
	check(leg1_day1 >= leg0_day4 and leg2_day1 >= leg1_day1, "demand keeps growing across places (%d → %d → %d)" % [leg0_day4, leg1_day1, leg2_day1])
	check(Tour.TARGETS[1] > Tour.TARGETS[0] and Tour.TARGETS[2] > Tour.TARGETS[1], "goals rise with the busier places %s" % str(Tour.TARGETS))
	# The third place, done: carry on endlessly.
	w.day.day = Tour.DAYS
	w.economy.reputation = Tour.TARGETS[2] + 0.2
	var r := await finish_day()
	check(String(r["tour"]["verdict"]) == "complete", "the third place's goal reached: tour complete")
	check(w.hud.results._continue.text.begins_with("Keep touring"), "the results offer the endless tour")
	Net.request("tour_loop")
	await wait(0.8)
	w = GameWorld.current
	w.day.auto_open = false
	check(Tour.is_loop(w.tour) and Tour.leg(w.tour) == 3 and w.location.id == Tour.LEGS[0], "the endless tour starts again on %s" % w.location.display_name)
	check(Tour.target(w.tour) > Tour.TARGETS[2] and w.career.run_seed == seed0, "with a higher goal (%.1f★) and the same seed" % Tour.target(w.tour))
	check(Career.demand_day(w, 1) == 3 * Tour.DAYS + 1, "still counting demand (day %d)" % Career.demand_day(w, 1))
	w.day.day = Tour.DAYS
	w.economy.reputation = Tour.target(w.tour) + 0.1
	r = await finish_day()
	check(String(r["tour"]["verdict"]) == "franchised", "an endless leg passed: on to the next place")
	Net.request("tour_next")
	await wait(0.8)
	w = GameWorld.current
	w.day.auto_open = false
	check(Tour.leg(w.tour) == 4 and w.location.id == Tour.LEGS[1], "the train, again")
	w.day.day = Tour.DAYS
	w.economy.reputation = Tour.target(w.tour) - 0.5
	r = await finish_day()
	var score := int(r["tour"]["score"])
	check(String(r["tour"]["verdict"]) == "missed" and score > 0, "a goal missed ends it, with a score (%d)" % score)
	check(Profile.best_tour() >= score and int(Profile.data.get("best_tour_leg", 0)) == 5, "the profile keeps the best score and how far it went")
	Net.request("tour_end")
	await wait(0.5)
