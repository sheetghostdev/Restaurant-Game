extends Node
## Balance regression test (package B1, docs/dev/BALANCE.md): a few short,
## seeded days played by the simulated crew (tools/dev/playtest), each held
## to a band wide enough for an honest bot and narrow enough to catch a
## change that breaks the economy (guests, patience, prices, rent).
## Everything waits on the game's own phases in simulated time; positions
## all come from the live layout. A few minutes.
## Run: tools/dev/gd.sh test balance_test

var failures := 0
var checks := 0
var _log: Array[String] = []
var session: PlaytestSession


func _ready() -> void:
	PlaytestSession.set_speed(8.0)
	session = PlaytestSession.new()
	add_child(session)
	await _scenario("average solo Diner, Main Street, days 1-2",
		{"place": "main_street", "type": "diner", "crew": 1, "skill": "average", "days": 2, "seed": 11}, _solo_diner)
	await _scenario("average four-player Pizza Parlor, Main Street, day 1",
		{"place": "main_street", "type": "pizza_parlor", "crew": 4, "skill": "average", "days": 1, "seed": 11}, _four_pizza)
	await _scenario("novice solo Coffee Shop on the train, day 1",
		{"place": "express", "type": "coffee_shop", "crew": 1, "skill": "novice", "days": 1, "seed": 12}, _novice_train)
	print("")
	print("==== %d checks, %d failures ====" % [checks, failures])
	for l in _log:
		print(l)
	Engine.time_scale = 1.0
	Engine.physics_ticks_per_second = 60
	get_tree().quit(1 if failures > 0 else 0)


func check(cond: bool, msg: String) -> void:
	checks += 1
	if cond:
		print("  ok   ", msg)
	else:
		failures += 1
		print("  FAIL ", msg)
		_log.push_back("FAIL: %s" % msg)


func _scenario(title: String, cfg: Dictionary, judge: Callable) -> void:
	print("[%s]" % title)
	cfg["print"] = false
	var rows: Array = await session.run(cfg)
	for r in rows:
		print("  day %d: %d of %d groups served, %d walked out, %.2f★ -> %.2f★, sat %.2f, $%.0f in, cash $%.0f, %d dishes, idle %s" % [
			r["day"], r["groups_served"], r["groups_served"] + r["walkouts"], r["walkouts"], r["rating_before"], r["rating_after"],
			r["satisfaction"], r["income"], r["cash"], r["dishes_served"], r["idle_by_bot"]])
	check(rows.size() == int(cfg["days"]), "%d day(s) played to the end" % int(cfg["days"]))
	if rows.size() == int(cfg["days"]):
		judge.call(rows)


## A solo cook can feed day one's guests, and the rating doesn't collapse.
func _solo_diner(rows: Array) -> void:
	var d1: Dictionary = rows[0]
	var d2: Dictionary = rows[1]
	check(int(d1["groups_planned"]) >= 3 and int(d1["groups_planned"]) <= 6, "solo day one plans 3-6 groups (%d)" % d1["groups_planned"])
	check(float(d1["walkout_share"]) <= 0.4, "day one: at most 40%% of tables walk out (%.0f%%)" % (float(d1["walkout_share"]) * 100.0))
	check(float(d1["rating_after"]) >= 0.85, "day one ends at 0.85★ or more (%.2f)" % d1["rating_after"])
	check(float(d1["income"]) >= 50.0 and float(d1["income"]) <= 300.0, "day one takes $50-300 (%.0f)" % d1["income"])
	check(float(d2["rating_after"]) >= 0.6, "day two still at 0.6★ or more (%.2f)" % d2["rating_after"])
	check(float(d2["cash"]) >= 150.0, "money after two days and the evening's shopping: $150 or more (%.0f)" % d2["cash"])
	check(int(d1["dishes_served"]) >= 6, "a solo cook serves six dishes or more on day one (%d)" % d1["dishes_served"])


## Four players get a busier day one (crew scaling), and have work to do.
func _four_pizza(rows: Array) -> void:
	var d1: Dictionary = rows[0]
	check(int(d1["groups_planned"]) >= 6 and int(d1["groups_planned"]) <= 12, "four players: 6-12 groups planned (%d)" % d1["groups_planned"])
	check(float(d1["walkout_share"]) <= 0.4, "at most 40%% walk out (%.0f%%)" % (float(d1["walkout_share"]) * 100.0))
	check(float(d1["rating_after"]) >= 0.85, "ends day one at 0.85★ or more (%.2f)" % d1["rating_after"])
	check(float(d1["idle_share"]) <= 0.85, "the crew isn't all standing about (idle %.0f%%)" % (float(d1["idle_share"]) * 100.0))
	check(int(d1["dishes_served"]) >= 10, "ten dishes or more (%d)" % d1["dishes_served"])


## A new player alone on the train survives the first day.
func _novice_train(rows: Array) -> void:
	var d1: Dictionary = rows[0]
	check(int(d1["groups_served"]) >= 2, "a novice serves two groups or more (%d)" % d1["groups_served"])
	check(float(d1["rating_after"]) > 0.25, "and isn't at the bottom of the scale (%.2f★)" % d1["rating_after"])
	check(String(d1["trouble"]) == "", "no warning from the bank on day one (%s)" % d1["trouble"])
