class_name Tour
## The Franchise Tour: one kind of restaurant taken across all three places,
## Main Street, then the Dining Car Express, then the Orbital Galley. Each
## leg lasts DAYS days; finish it at or above the leg's star target and you
## franchise to the next place, taking your money and your name (reputation)
## with you. Miss it and the tour ends there. With One Strike on, a single
## table walking out ends the tour that night.
##
## Demand keeps growing across the places (Career.demand_day): the second
## place opens as busy as the first one ended, so the tour reaches the busy
## game. After the third place the crew can carry on into the endless tour:
## the places come round again, each goal a little higher, until a goal is
## missed.
##
## The state is a plain Dictionary on GameWorld.tour (empty in Career):
## {leg, strike, earned, struck, loop, seed, difficulty}. It is saved and
## shared with clients.

const LEGS: Array[StringName] = [&"main_street", &"express", &"orbital"]
const DAYS := 4
const TARGETS := [1.5, 2.1, 2.7]
const LOOP_STEP := 0.3             ## each endless leg's goal is this much higher
const LOOP_MAX_TARGET := 4.8
const FRANCHISE_BONUS := 300.0     ## per leg reached (up to the third): the new place's opening budget
const SCORE_PER_STAR := 250.0


static func start(strike: bool) -> Dictionary:
	return {"leg": 0, "strike": strike, "earned": 0.0}


## The leg being played: 0..2 are the three places, 3 and up the endless tour.
static func leg(t: Dictionary) -> int:
	return maxi(int(t.get("leg", 0)), 0)


static func is_loop(t: Dictionary) -> bool:
	return leg(t) >= LEGS.size()


static func location(t: Dictionary) -> StringName:
	return LEGS[leg(t) % LEGS.size()]


## The next place, or &"" after the third unless the run carries on.
static func next_location(t: Dictionary) -> StringName:
	if leg(t) + 1 < LEGS.size() or t.get("loop", false) or is_loop(t):
		return LEGS[(leg(t) + 1) % LEGS.size()]
	return &""


static func target(t: Dictionary) -> float:
	var l := leg(t)
	if l < TARGETS.size():
		return TARGETS[l]
	return minf(float(TARGETS[TARGETS.size() - 1]) + LOOP_STEP * (l - TARGETS.size() + 1), LOOP_MAX_TARGET)


## Days of demand already behind the crew at the start of this leg.
static func demand_offset(t: Dictionary) -> int:
	return leg(t) * DAYS


static func place_name(id: StringName) -> String:
	var l: LocationDef = Content.locations.get(id)
	return l.display_name if l else String(id)


## "" while the leg is still going, else "franchised" (on to the next
## place), "complete" (the third place done: finish, or carry on endlessly),
## "missed" (below the star target) or "struck" (One Strike).
static func verdict(t: Dictionary, day: int, rep: float) -> String:
	if t.get("struck", false):
		return "struck"
	if day < DAYS:
		return ""
	if rep + 0.001 < target(t):
		return "missed"
	return "complete" if leg(t) == LEGS.size() - 1 else "franchised"


static func is_over(v: String) -> bool:
	return v in ["missed", "struck", "complete"]


## The state for the next leg; `money` and `rep` travel with it.
static func next_leg(t: Dictionary, money: float, rep: float) -> Dictionary:
	var n := t.duplicate()
	n["leg"] = leg(t) + 1
	n["money"] = money + FRANCHISE_BONUS * mini(leg(t) + 1, LEGS.size())
	n["rep"] = rep
	n.erase("struck")
	return n


static func score(t: Dictionary, rep: float) -> int:
	return roundi(float(t.get("earned", 0.0)) + SCORE_PER_STAR * rep * (leg(t) + 1))


## Top-left HUD line: "Tour 1/3 · day 2 of 4 · goal 1.5★", or
## "Endless tour, place 5 · day 2 of 4 · goal 3.3★".
static func status_line(t: Dictionary, day: int) -> String:
	var s := ""
	if is_loop(t):
		s = "Endless tour, place %d · day %d of %d · goal %.1f★" % [leg(t) + 1, mini(day, DAYS), DAYS, target(t)]
	else:
		s = "Tour %d/%d · day %d of %d · goal %.1f★" % [leg(t) + 1, LEGS.size(), mini(day, DAYS), DAYS, target(t)]
	if t.get("strike", false):
		s += " · One Strike"
	return s


static func best_score() -> int:
	return Profile.best_tour()


## A finished run's score: true if it's the best yet (kept in the profile).
static func record(score_value: int, legs := 0) -> bool:
	return Profile.record_tour(score_value, legs)
