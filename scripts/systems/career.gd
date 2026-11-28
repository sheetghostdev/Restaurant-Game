class_name Career
extends Node
## The shape of a restaurant's life: how busy a day is for the crew playing
## it, a way back when service collapses, milestones, rent, failing (with a
## warning, a final notice and one bank loan), the Grand Review that makes a
## restaurant legendary, and the run's random seed.
##
## Lives at GameWorld/Systems/Career (saved under "Career"). The host decides
## everything; clients get the state on the "career" channel and milestone
## moments on the one-off "milestone" channel. Every number is listed, with
## the reasoning behind it, in docs/dev/PROGRESSION.md.

signal changed

# -----------------------------------------------------------------------------
# Crew-size scaling
# -----------------------------------------------------------------------------

## Guests and patience for a crew of 1..6 players (index = players − 1).
const CREW_GUESTS := [0.70, 1.00, 1.28, 1.50, 1.68, 1.85]
const CREW_PATIENCE := [1.25, 1.10, 1.00, 0.95, 0.92, 0.90]
## Demand grows by this much a day (the "demand day": a tour keeps counting
## across its places), up to a ceiling that is higher for bigger crews.
const GROWTH_PER_DAY := 0.16
const GROWTH_CAP_SOLO := 1.7
const GROWTH_CAP_PER_PLAYER := 0.18
## Fewest groups on any day.
const MIN_GROUPS := 3
## A table cluster turns over about once this many seconds of service: the
## dining room can't seat more groups than clusters × service ÷ this.
const SEAT_TURN_SECONDS := 100.0

# -----------------------------------------------------------------------------
# A way back
# -----------------------------------------------------------------------------

## A day is "struggling" when the rating fell by this much, or when at least
## STRUGGLE_MIN_LOST groups walked out and they were this share of everyone.
const STRUGGLE_REP_DROP := 0.25
const STRUGGLE_WALKOUT_SHARE := 0.35
const STRUGGLE_MIN_LOST := 2
## Easing levels: fewer guests, more patient ones, and walkouts cost less
## (but still cost). Level 0 is a normal day.
const EASE := [
	{},
	{"guests": 0.8, "patience": 1.15, "rep_loss": 0.8},
	{"guests": 0.65, "patience": 1.3, "rep_loss": 0.65},
]
## An eased day served well ("bouncing back"): at most this many walkouts,
## this satisfaction or better, earns a bonus.
const BOUNCE_MAX_LOST := 1
const BOUNCE_MIN_SAT := 0.6
const BOUNCE_REP := 0.15

# -----------------------------------------------------------------------------
# Rent (Career only)
# -----------------------------------------------------------------------------

const RENT_EVERY := 3                  ## due at the end of day 3, 6, 9...
const RENT_BASE := 80.0
const RENT_PER_EXPANSION := 50.0       ## each room built on

# -----------------------------------------------------------------------------
# Failing, recoverably (Career only)
# -----------------------------------------------------------------------------

const DEBT_LIMIT := -300.0             ## money below this at the end of a day: trouble
const ZERO_RATING := 0.25              ## rating at or below this at the end of a day: trouble
const TROUBLE_FROM_DAY := 2            ## day 1 never counts
const FINAL_NOTICE_AT := 3             ## days in trouble in a row: final notice (loan offered)
const CLOSE_AT := 4                    ## days in trouble in a row: closed
const LOAN_CASH := 600.0
const LOAN_RATING := 0.8               ## the loan pays for a relaunch: the rating goes up to this
const LOAN_DAYS := 10
const LOAN_PER_DAY := 80.0             ## repaid at the end of each day: $800 for $600

# -----------------------------------------------------------------------------
# The ending (Career only)
# -----------------------------------------------------------------------------

const REVIEW_AT := 4.95                ## the rating that books the Grand Review
const REVIEW_MAX_LOST := 1
const REVIEW_MIN_SAT := 0.75
const REVIEW_MIN_REP := 4.5
const REVIEW_GUESTS := 1.2
const REVIEW_CRITICS := 3

## Milestones: each fires once per restaurant, pays its reward on the spot and
## may unlock a cosmetic (see Profile.COSMETICS) or a medal. Other packages
## gate unlocks on star milestones (stars_reached / has_milestone).
const MILESTONES := [
	{"id": "stars_1_5", "kind": "stars", "at": 1.5, "title": "Rising Star", "text": "People are starting to talk about you.", "reward": 100.0, "cosmetic": "hat_cap"},
	{"id": "stars_2", "kind": "stars", "at": 2.0, "title": "Two Stars", "text": "A proper neighbourhood spot.", "reward": 150.0, "cosmetic": "apron_red", "medal": "bronze"},
	{"id": "stars_2_5", "kind": "stars", "at": 2.5, "title": "Local Favourite", "text": "Regulars bring their friends now.", "reward": 200.0, "cosmetic": "hat_bandana"},
	{"id": "stars_3", "kind": "stars", "at": 3.0, "title": "Three Stars", "text": "Worth crossing town for.", "reward": 300.0, "cosmetic": "apron_blue"},
	{"id": "stars_3_5", "kind": "stars", "at": 3.5, "title": "Talk of the Town", "text": "Everyone has an opinion about your food.", "reward": 400.0, "cosmetic": "hat_beret", "medal": "silver"},
	{"id": "stars_4", "kind": "stars", "at": 4.0, "title": "Four Stars", "text": "Booked out most nights.", "reward": 500.0, "cosmetic": "apron_striped"},
	{"id": "stars_4_5", "kind": "stars", "at": 4.5, "title": "Destination Dining", "text": "People plan trips around a meal here.", "reward": 650.0, "cosmetic": "hat_toque"},
	{"id": "stars_5", "kind": "stars", "at": 4.95, "title": "Five Stars", "text": "The Grand Review is coming tomorrow.", "reward": 800.0, "cosmetic": "badge_star"},
	{"id": "day_7", "kind": "day", "at": 7, "title": "First Week", "text": "Seven days open and still standing.", "reward": 150.0, "cosmetic": "apron_green"},
	{"id": "day_14", "kind": "day", "at": 14, "title": "Two Weeks Strong", "text": "The neighbours can't remember the place before you.", "reward": 300.0, "cosmetic": "hat_paper"},
	{"id": "day_30", "kind": "day", "at": 30, "title": "A Month of Service", "text": "A fixture of the street.", "reward": 500.0, "cosmetic": "badge_calendar"},
	{"id": "served_100", "kind": "served", "at": 100, "title": "100 Guests", "text": "A hundred people fed.", "reward": 100.0, "cosmetic": "hat_propeller"},   # hook: V1
	{"id": "served_500", "kind": "served", "at": 500, "title": "500 Guests", "text": "Half a thousand happy-ish customers.", "reward": 250.0, "cosmetic": "apron_denim"},
	{"id": "served_1000", "kind": "served", "at": 1000, "title": "1,000 Guests", "text": "A thousand meals out of this kitchen.", "reward": 400.0, "cosmetic": "hat_tall"},
	{"id": "legendary", "kind": "ending", "at": 0, "title": "Legendary!", "text": "The Grand Review is in: this restaurant is legendary.", "reward": 1500.0, "cosmetic": "hat_crown", "medal": "gold"},
]

var world: GameWorld
## The run's random seed: the Morning Paper, deals, goals, events and the
## guest schedule come from it (see rng()), never from the restaurant's name.
var run_seed := 0
var crew := 1                     ## players today's guests were planned for
var best_stars := 0.0             ## highest rating this restaurant has reached
var reached := {}                 ## milestone id -> day reached
var today_milestones: Array = []  ## [{id, title, reward, cosmetic}] reached today
var served_total := 0             ## guests served, all days
var trouble_days := 0             ## days in a row ending in deep debt or at zero stars
var trouble_reason := ""          ## "debt" or "rating"
var loan_taken := false
var loan_left := 0                ## repayments still to come
var closed := false
var ease := 0                     ## today's easing level (0: a normal day)
var ease_why := ""
var review := ""                  ## "", "tomorrow" or "today"
var review_armed_day := 0         ## the day a failed review was judged (no re-booking that night)
var legendary := false
var legendary_day := 0

static var _net: CareerNet


func _ready() -> void:
	world = get_parent().get_parent() as GameWorld
	if _net == null:
		_net = CareerNet.new()
	_net.register()
	if world and world.hud:
		var pop := MilestonePopup.new()
		pop.name = "MilestonePopup"
		world.hud.add_child.call_deferred(pop)


# -----------------------------------------------------------------------------
# Starting a restaurant
# -----------------------------------------------------------------------------

## Main, just before GameWorld.start_new: the new-game screen's seed and
## difficulty (a Tour keeps one seed and one difficulty for every place, so
## they are written into its state).
func prepare(setup: Dictionary, tour: Dictionary = {}) -> void:
	var s = setup.get("seed", tour.get("seed", 0))
	run_seed = parse_seed(s) if (s is String) else int(s)
	if run_seed <= 0:
		run_seed = new_seed()
	if not tour.is_empty():
		tour["seed"] = run_seed
	var lvl := int(setup.get("difficulty", tour.get("difficulty", -1)))
	if lvl < 0:
		lvl = Difficulty.setting_level()
	world.difficulty_started = clampi(lvl, 0, Difficulty.PRESETS.size() - 1)
	if not tour.is_empty():
		tour["difficulty"] = world.difficulty_started


## DayManager.setup_new: day one of a new restaurant.
func begin_new() -> void:
	if run_seed <= 0:
		run_seed = new_seed()
	if world.difficulty_started < 0:
		world.difficulty_started = Difficulty.setting_level()
	best_stars = world.economy.reputation
	reached.clear()
	today_milestones.clear()
	served_total = 0
	trouble_days = 0
	loan_taken = false
	loan_left = 0
	closed = false
	ease = 0
	review = ""
	legendary = false
	_apply_ease()
	publish()


static func new_seed() -> int:
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	return rng.randi_range(100000, 999999)


## A typed seed: digits are used as they are; anything else is hashed, so a
## word works as a seed too. Always 1..2^31.
static func parse_seed(text: String) -> int:
	var t := text.strip_edges()
	if t == "":
		return 0
	if t.is_valid_int():
		var v := absi(int(t)) % 2147483647
		return v if v > 0 else 1
	return (absi(hash(t.to_lower())) % 2147483646) + 1


## The run seed of `w` (a stable fallback for worlds without one).
static func seed_of(w: GameWorld) -> int:
	if w != null and w.career != null and w.career.run_seed > 0:
		return w.career.run_seed
	return 1


## A random stream for one purpose on one day ("paper", "goals", "deals",
## "events", "guests"): the same seed gives the same run.
static func rng(w: GameWorld, purpose: String, day: int, extra = 0) -> RandomNumberGenerator:
	var r := RandomNumberGenerator.new()
	r.seed = day_seed(w, purpose, day, extra)
	return r


static func day_seed(w: GameWorld, purpose: String, day: int, extra = 0) -> int:
	return hash([seed_of(w), purpose, day, extra])


# -----------------------------------------------------------------------------
# Crew scaling
# -----------------------------------------------------------------------------

static func count_crew(w: GameWorld) -> int:
	return clampi(w.players().size(), 1, GameConst.MAX_PLAYERS) if w else 1


static func crew_guests(n: int) -> float:
	return float(CREW_GUESTS[clampi(n, 1, CREW_GUESTS.size()) - 1])


static func crew_patience(n: int) -> float:
	return float(CREW_PATIENCE[clampi(n, 1, CREW_PATIENCE.size()) - 1])


static func growth_cap(n: int) -> float:
	return GROWTH_CAP_SOLO + GROWTH_CAP_PER_PLAYER * (clampi(n, 1, GameConst.MAX_PLAYERS) - 1)


static func growth(n: int, demand_day: int) -> float:
	return minf(1.0 + (demand_day - 1) * GROWTH_PER_DAY, growth_cap(n))


## The day demand grows from: a Tour keeps counting across its places, so
## the second place opens as busy as the first one ended.
static func demand_day(w: GameWorld, day: int) -> int:
	if w == null or w.tour.is_empty():
		return day
	return day + Tour.demand_offset(w.tour)


## Host: plan today's guests for a crew of `n` (stats source "crew").
func set_crew(n: int) -> void:
	crew = clampi(n, 1, GameConst.MAX_PLAYERS)
	if world.stats:
		world.stats.set_source(&"crew", {&"guests": {"mul": crew_guests(crew)}, &"patience": {"mul": crew_patience(crew)}})
	publish()


func crew_count() -> int:
	return crew


# -----------------------------------------------------------------------------
# Milestones
# -----------------------------------------------------------------------------

static func milestone(id: String) -> Dictionary:
	for m in MILESTONES:
		if String(m["id"]) == id:
			return m
	return {}


func has_milestone(id: String) -> bool:
	return reached.has(id)


## The highest rating this restaurant has reached: what star unlock gates
## should compare with (a bad day doesn't take unlocks away).
func stars_reached() -> float:
	return maxf(best_stars, world.economy.reputation if world and world.economy else 0.0)


## Host: called on every rating change (EconomyManager).
func on_reputation(rep: float) -> void:
	if not Net.is_authority() or world == null or world.day == null:
		return
	if world.sandbox and world.sandbox.active:   # hook: T1 (the test kitchen earns nothing)
		return
	if rep > best_stars:
		best_stars = rep
	if not world.tour.is_empty() or closed:
		return
	for m in MILESTONES:
		if String(m["kind"]) == "stars" and rep + 0.001 >= float(m["at"]) and not reached.has(m["id"]):
			_reach(m)


func _check_counts() -> void:
	if not world.tour.is_empty():
		return
	for m in MILESTONES:
		var k := String(m["kind"])
		if reached.has(m["id"]):
			continue
		if (k == "day" and world.day.day >= int(m["at"])) or (k == "served" and served_total >= int(m["at"])):
			_reach(m)


## A milestone is reached: pay it, remember it, celebrate it on every screen.
func _reach(m: Dictionary) -> void:
	var id := String(m["id"])
	reached[id] = world.day.day
	var entry := {"id": id, "title": String(m["title"]), "text": String(m["text"]), "reward": float(m["reward"]), "cosmetic": String(m.get("cosmetic", "")), "medal": String(m.get("medal", ""))}
	today_milestones.push_back(entry)
	if float(m["reward"]) > 0.0:
		world.economy.earn(float(m["reward"]), "Milestone: %s" % String(m["title"]))
	if world.day.stats.has("milestone_cash"):
		world.day.stats["milestone_cash"] = float(world.day.stats["milestone_cash"]) + float(m["reward"])
	var shown := entry.duplicate()
	shown["loc"] = String(world.location.id) if world.location else ""
	shown["fmt"] = String(world.format.id) if world.format else ""
	shown["name"] = world.restaurant_name
	world.replicator.publish(&"milestone", shown)
	show_milestone(shown)
	publish()


## Every peer: the celebration, and the profile records the unlock.
static func show_milestone(d: Dictionary) -> void:
	Profile.on_milestone(d)
	var w := GameWorld.current
	if w == null or w.hud == null:
		return
	var pop := w.hud.get_node_or_null("MilestonePopup") as MilestonePopup
	if pop:
		pop.celebrate(d)
	else:
		Events.notify("Milestone: %s" % String(d.get("title", "")), &"big", Pal.UI_STAR)


# -----------------------------------------------------------------------------
# Rent
# -----------------------------------------------------------------------------

func rent_amount() -> float:
	var ex := world.grid.built_expansions.size() if world.grid else 0
	return roundf((RENT_BASE + RENT_PER_EXPANSION * ex) * Stats.mul_of(world, &"rent"))   # hook: U1 (Friendly Landlord)


## The next day whose end brings the rent (today if it's due tonight).
func rent_day(from_day := -1) -> int:
	var d := world.day.day if from_day < 0 else from_day
	return int(ceil(float(d) / RENT_EVERY)) * RENT_EVERY


func rent_applies() -> bool:
	return world.tour.is_empty()


# -----------------------------------------------------------------------------
# The day's end (host): what the career makes of it
# -----------------------------------------------------------------------------

## DayManager.finish_day, after wages and goals and before the results are
## built: pay the rent and the loan, judge the review, count trouble, pick
## tomorrow's easing, check milestones. Returns the results' "career" part.
func on_day_end() -> Dictionary:
	var d := world.day
	var st: Dictionary = d.stats
	var day := d.day
	var career_mode := world.tour.is_empty()
	var out := {"mode": "career" if career_mode else "tour"}
	served_total += int(st.get("people_served", 0))
	var served := int(st.get("groups_served", 0))
	var lost := int(st.get("groups_lost", 0))
	var sat := float(st.get("sat_sum", 0.0)) / maxf(float(st.get("sat_n", 0)), 1.0)
	# An eased day served well: the crowd forgives you.
	if ease > 0 and served > 0 and lost <= BOUNCE_MAX_LOST and sat >= BOUNCE_MIN_SAT:
		world.economy.change_reputation(BOUNCE_REP)
		out["bounced"] = BOUNCE_REP
		Profile.unlock_cosmetic("badge_heart")
	# The Grand Review's verdict.
	if review == "today":
		var rep_now := world.economy.reputation
		var ok := lost <= REVIEW_MAX_LOST and sat >= REVIEW_MIN_SAT and rep_now + 0.001 >= REVIEW_MIN_REP and served > 0
		out["review"] = {"state": "passed" if ok else "failed", "lost": lost, "sat": snappedf(sat, 0.01), "rep": snappedf(rep_now, 0.01)}
		review = ""
		review_armed_day = day
		if ok and not legendary:
			legendary = true
			legendary_day = day
			_reach(milestone("legendary"))
	if career_mode:
		# Rent, due every few days.
		var due := rent_day(day)
		if due == day:
			var amt := rent_amount()
			world.economy.charge(amt, "Rent")
			out["rent"] = {"paid": amt}
			Audio.play_ui(&"rent_paid")  # hook: W1
		var next_day := rent_day(day + 1)
		out["rent_next"] = {"day": next_day, "amount": rent_amount()}
		# The bank loan, repaid a little each night.
		if loan_left > 0:
			loan_left -= 1
			world.economy.charge(LOAN_PER_DAY, "Loan repayment (%d of %d)" % [LOAN_DAYS - loan_left, LOAN_DAYS])
			out["loan_paid"] = {"amount": LOAN_PER_DAY, "left": loan_left}
			if loan_left == 0:
				Audio.play_ui(&"loan_repaid")  # hook: W1
	_check_counts()
	if career_mode:
		out["trouble"] = _judge_trouble(day)
	# Tomorrow: ease off a struggling crew, step back when it's going better.
	out["ease"] = _judge_ease(st, served, lost)
	# Five stars books the Grand Review for tomorrow.
	if career_mode and not legendary and not closed and review == "" and review_armed_day != day and world.economy.reputation + 0.001 >= REVIEW_AT:
		review = "tomorrow"
	if review == "tomorrow":
		out["review_next"] = true
	if world.economy.reputation > best_stars:
		best_stars = world.economy.reputation
	out["milestones"] = today_milestones.duplicate(true)
	out["best"] = snappedf(best_stars, 0.01)
	out["legendary"] = legendary
	out["served_total"] = served_total
	out["crew"] = crew
	out["seed"] = run_seed
	if closed:
		_keep_retry_copy()
	publish()
	return out


func _judge_trouble(day: int) -> Dictionary:
	var money := world.economy.money
	var rep := world.economy.reputation
	var debt := money < DEBT_LIMIT
	var zero := rep <= ZERO_RATING
	if day >= TROUBLE_FROM_DAY and (debt or zero):
		trouble_days += 1
		trouble_reason = "debt" if debt else "rating"
	else:
		trouble_days = 0
		trouble_reason = ""
	var state := ""
	if trouble_days >= CLOSE_AT:
		closed = true
		state = "closed"
	elif trouble_days >= FINAL_NOTICE_AT:
		state = "final"
	elif trouble_days > 0:
		state = "warning"
	return {"state": state, "reason": trouble_reason, "days": trouble_days, "days_left": maxi(CLOSE_AT - trouble_days, 0),
		"loan_offer": state == "final" and not loan_taken, "money": snappedf(money, 0.01), "rep": snappedf(rep, 0.01)}


func _judge_ease(st: Dictionary, served: int, lost: int) -> Dictionary:
	var rep_drop := float(st.get("rep_start", world.economy.reputation)) - world.economy.reputation
	var share := float(lost) / maxf(served + lost, 1)
	var why := ""
	if rep_drop >= STRUGGLE_REP_DROP:
		why = "your rating fell %.2f★ today" % rep_drop
	elif lost >= STRUGGLE_MIN_LOST and share >= STRUGGLE_WALKOUT_SHARE:
		why = "%d of %d tables walked out" % [lost, served + lost]
	var before := ease
	if why != "":
		ease = mini(ease + 1, EASE.size() - 1)
		ease_why = why
	elif ease > 0:
		ease -= 1
		if ease == 0:
			ease_why = ""
	_apply_ease()
	var fx: Dictionary = EASE[ease]
	return {"level": ease, "before": before, "why": ease_why if ease > 0 else "", "guests": float(fx.get("guests", 1.0)), "patience": float(fx.get("patience", 1.0))}


## Stats source "comeback": fewer, more forgiving guests while easing.
func _apply_ease() -> void:
	if world == null or world.stats == null:
		return
	if ease <= 0:
		world.stats.clear_source(&"comeback")
		return
	var fx: Dictionary = EASE[ease]
	world.stats.set_source(&"comeback", {
		&"guests": {"mul": float(fx["guests"])},
		&"patience": {"mul": float(fx["patience"])},
		&"rep_loss": {"mul": float(fx["rep_loss"])},
	})


# -----------------------------------------------------------------------------
# The Grand Review
# -----------------------------------------------------------------------------

## DayManager._begin_morning: a booked review becomes today's.
func start_day_review() -> bool:
	if review == "tomorrow":
		review = "today"
		publish()
	return review == "today"


func review_headline() -> Dictionary:
	var at := float(world.format.open_hour) + 1.0
	return {"id": "grand_review", "kind": "Review", "title": "The Grand Review",
		"text": "The country's top critics are coming, %d of them, and they're bringing friends. Reviews count double. Let at most %d table walk out, keep them happy, and stay above %.1f★: pass, and this restaurant is legendary." % [REVIEW_CRITICS, REVIEW_MAX_LOST, REVIEW_MIN_REP],
		"fx": {"rep_mult": 2.0, "groups_mult": REVIEW_GUESTS, "critics": REVIEW_CRITICS, "hour": at}}


# -----------------------------------------------------------------------------
# The bank loan, closure and retrying
# -----------------------------------------------------------------------------

func can_take_loan() -> bool:
	return world.tour.is_empty() and not loan_taken and not closed and trouble_days >= FINAL_NOTICE_AT


## Host: the bank's bail-out, once per restaurant.
func take_loan() -> bool:
	if not can_take_loan():
		return false
	loan_taken = true
	loan_left = LOAN_DAYS
	world.economy.earn(LOAN_CASH, "Bank loan")
	if world.economy.reputation < LOAN_RATING:
		world.economy.change_reputation(LOAN_RATING - world.economy.reputation)
	trouble_days = 0
	trouble_reason = ""
	Audio.play_ui(&"loan_taken")  # hook: W1
	Events.notify("Loan taken: +%s and a fresh start. %s a night for %d nights." % [GameConst.money(LOAN_CASH), GameConst.money(LOAN_PER_DAY), LOAN_DAYS], &"big", Pal.UI_GOOD)
	publish()
	return true


func retry_slot() -> String:
	return "%s_retry" % Saves.active_slot


## Closed: keep this morning's save (still the slot's newest file, as the
## results haven't been saved yet) so "retry from this morning" can use it.
func _keep_retry_copy() -> void:
	if Saves.has_save():
		Saves.copy_slot(Saves.active_slot, retry_slot(), true)


func can_retry() -> bool:
	return closed and Saves.has_save(retry_slot())


## Host: put this morning's save back and reopen it.
func retry_day() -> bool:
	if not can_retry():
		return false
	if not Saves.copy_slot(retry_slot(), Saves.active_slot, true):
		return false
	world.get_tree().call_group.call_deferred(&"main", "reload_slot")
	return true


## Host: accept the closure. The profile keeps the record; the save goes.
func accept_closure() -> void:
	if not closed:
		return
	Profile.record_closure()
	Saves.delete(retry_slot())
	var note := "%s closed after %d days, best rating %.1f★. Its record is in your profile." % [world.restaurant_name, world.day.day, best_stars]
	world.get_tree().call_group.call_deferred(&"main", "close_restaurant", note)


## A new morning: last night's retry copy is no longer needed.
func on_morning() -> void:
	today_milestones.clear()
	if not closed and Saves.has_save(retry_slot()):
		Saves.delete(retry_slot())


# -----------------------------------------------------------------------------
# What the forecast and the results say
# -----------------------------------------------------------------------------

## Short lines for the morning forecast panel (`morning`) or the evening one.
func notes(morning: bool, cap_info: Dictionary = {}) -> Array:
	var out := []
	var day := world.day.day
	if morning:
		out.push_back(["Planned for a crew of %d (more players, more guests)" % crew, "soft"])
	if morning and int(cap_info.get("wanted", 0)) > int(cap_info.get("cap", 9999)):
		out.push_back(["Only %d tables: %d groups can be seated (%d wanted to come). More tables, more guests." % [int(cap_info.get("tables", 0)), int(cap_info["cap"]), int(cap_info["wanted"])], "warn"])
	if review == "today" and morning:
		out.push_back(["The Grand Review is today: at most %d walkout, keep them happy." % REVIEW_MAX_LOST, "accent"])
	elif review == "tomorrow":
		out.push_back(["Tomorrow: the Grand Review.", "accent"])
	if ease > 0:
		var fx: Dictionary = EASE[ease]
		out.push_back(["%s day: %d%% fewer guests, %d%% more patient (%s). Serve them well for +%.2f★." % ["Easy" if morning else "Tomorrow is an easy", roundi((1.0 - float(fx["guests"])) * 100.0), roundi((float(fx["patience"]) - 1.0) * 100.0), ease_why, BOUNCE_REP], "good"])
	if rent_applies():
		var rd := rent_day(day if morning else day + 1)
		if rd == (day if morning else day + 1):
			out.push_back(["Rent %s due %s" % [GameConst.money(rent_amount()), "tonight" if morning else "tomorrow night"], "warn"])
		else:
			out.push_back(["Next rent: %s on day %d" % [GameConst.money(rent_amount()), rd], "soft"])
	if loan_left > 0:
		out.push_back(["Loan: %s a night, %d nights left" % [GameConst.money(LOAN_PER_DAY), loan_left], "soft"])
	if trouble_days >= FINAL_NOTICE_AT:
		out.push_back(["FINAL NOTICE: %s by tonight or the restaurant closes." % _fix_text(), "bad"])
	elif trouble_days > 0:
		out.push_back(["Warning: %s within %d days." % [_fix_text(), CLOSE_AT - trouble_days], "bad"])
	return out


func _fix_text() -> String:
	if trouble_reason == "rating":
		return "get the rating above %.1f★" % ZERO_RATING
	return "get above %s" % GameConst.money(DEBT_LIMIT)


## Why tomorrow looks the way it does, for the results screen.
func tomorrow_reasons(groups: int, today_groups: int, rep_delta: float, cap_info: Dictionary) -> Array:
	var out := []
	if rep_delta > 0.005:
		out.push_back("your rating went up %.2f★" % rep_delta)
	elif rep_delta < -0.005:
		out.push_back("your rating fell %.2f★" % -rep_delta)
	var next_dd := demand_day(world, world.day.day + 1)
	if growth(crew, next_dd) > growth(crew, next_dd - 1) + 0.001:
		out.push_back("word keeps spreading")
	out.push_back("planned for a crew of %d" % crew)
	if ease > 0:
		out.push_back("an easy day after a rough one")
	if int(cap_info.get("wanted", 0)) > int(cap_info.get("cap", 9999)):
		out.push_back("only %d tables (%d wanted to come)" % [int(cap_info.get("tables", 0)), int(cap_info["wanted"])])
	if review == "tomorrow":
		out.push_back("the Grand Review")
	return out


# -----------------------------------------------------------------------------
# Saves and sharing
# -----------------------------------------------------------------------------

func save_data() -> Dictionary:
	return {
		"seed": run_seed, "crew": crew, "best": snappedf(best_stars, 0.001), "reached": reached.duplicate(),
		"served": served_total, "trouble": trouble_days, "trouble_reason": trouble_reason,
		"loan_taken": loan_taken, "loan_left": loan_left, "closed": closed,
		"ease": ease, "ease_why": ease_why, "review": review, "review_day": review_armed_day,
		"legendary": legendary, "legendary_day": legendary_day, "today": today_milestones.duplicate(true),
	}


func load_data(d: Dictionary) -> void:
	run_seed = int(d.get("seed", 0))
	if run_seed <= 0:
		# Saves from before seeds: a stable seed from the restaurant's name.
		run_seed = (absi(hash(world.restaurant_name if world else "")) % 899999) + 100000
	crew = clampi(int(d.get("crew", 1)), 1, GameConst.MAX_PLAYERS)
	best_stars = float(d.get("best", world.economy.reputation if world and world.economy else 0.0))
	reached = d.get("reached", {}) if d.get("reached") is Dictionary else {}
	if not d.has("seed") and world and world.economy:
		# A save from before milestones: the stars it already has count as
		# reached (unpaid), so loading it doesn't shower it with rewards.
		for m in MILESTONES:
			if String(m["kind"]) == "stars" and world.economy.reputation + 0.001 >= float(m["at"]):
				reached[String(m["id"])] = 0
	served_total = maxi(int(d.get("served", 0)), 0)
	trouble_days = maxi(int(d.get("trouble", 0)), 0)
	trouble_reason = String(d.get("trouble_reason", ""))
	loan_taken = bool(d.get("loan_taken", false))
	loan_left = clampi(int(d.get("loan_left", 0)), 0, LOAN_DAYS)
	closed = bool(d.get("closed", false))
	ease = clampi(int(d.get("ease", 0)), 0, EASE.size() - 1)
	ease_why = String(d.get("ease_why", ""))
	review = String(d.get("review", ""))
	if not (review in ["", "tomorrow", "today"]):
		review = ""
	review_armed_day = int(d.get("review_day", 0))
	legendary = bool(d.get("legendary", false))
	legendary_day = int(d.get("legendary_day", 0))
	today_milestones = d.get("today", []) if d.get("today") is Array else []
	if world and world.stats:
		world.stats.set_source(&"crew", {&"guests": {"mul": crew_guests(crew)}, &"patience": {"mul": crew_patience(crew)}})
	_apply_ease()
	publish()


func publish() -> void:
	changed.emit()
	if world and world.replicator and Net.is_authority():
		world.replicator.publish(&"career", shared_state())


func shared_state() -> Dictionary:
	return {"seed": run_seed, "crew": crew, "best": snappedf(best_stars, 0.001), "reached": reached.keys(),
		"trouble": trouble_days, "reason": trouble_reason, "loan": loan_taken, "loan_left": loan_left,
		"closed": closed, "ease": ease, "why": ease_why, "review": review, "legendary": legendary}


func apply_shared(d: Dictionary) -> void:
	run_seed = int(d.get("seed", run_seed))
	crew = int(d.get("crew", crew))
	best_stars = float(d.get("best", best_stars))
	reached.clear()
	for k in d.get("reached", []):
		reached[String(k)] = 0
	trouble_days = int(d.get("trouble", 0))
	trouble_reason = String(d.get("reason", ""))
	loan_taken = bool(d.get("loan", false))
	loan_left = int(d.get("loan_left", 0))
	closed = bool(d.get("closed", false))
	ease = int(d.get("ease", 0))
	ease_why = String(d.get("why", ""))
	review = String(d.get("review", ""))
	legendary = bool(d.get("legendary", false))
	changed.emit()


## The Career's channels and requests, kept on a plain object so the static
## registries never point into a freed node.
class CareerNet extends RefCounted:
	func register() -> void:
		Replicator.register_channel(&"career", _on_career)
		Replicator.register_channel(&"milestone", _on_milestone, false)
		if not Net.has_request("career_loan"):
			Net.register_request("career_loan", _loan, {"host_only": true, "phases": [GameConst.Phase.RESULTS, GameConst.Phase.EVENING, GameConst.Phase.MORNING]})
			Net.register_request("career_retry", _retry, {"host_only": true, "phases": [GameConst.Phase.RESULTS]})
			Net.register_request("career_close", _close, {"host_only": true, "phases": [GameConst.Phase.RESULTS]})
			Net.register_request("tour_loop", _tour_loop, {"host_only": true, "phases": [GameConst.Phase.RESULTS]})

	func _w() -> GameWorld:
		return GameWorld.current

	func _on_career(d: Dictionary) -> void:
		if _w() and _w().career:
			_w().career.apply_shared(d)

	func _on_milestone(d: Dictionary) -> void:
		Career.show_milestone(d)

	func _loan(_a: Array, _from: int) -> void:
		if _w() and _w().career:
			_w().career.take_loan()

	func _retry(_a: Array, _from: int) -> void:
		if _w() and _w().career:
			_w().career.retry_day()

	func _close(_a: Array, _from: int) -> void:
		if _w() and _w().career:
			_w().career.accept_closure()

	## The third place is done: carry on into the endless tour.
	func _tour_loop(_a: Array, _from: int) -> void:
		var w := _w()
		if w == null or w.tour.is_empty():
			return
		if String((w.day.last_results.get("tour", {}) as Dictionary).get("verdict", "")) != "complete":
			return
		w.tour["loop"] = true
		w.get_tree().call_group.call_deferred(&"main", "start_next_leg")
