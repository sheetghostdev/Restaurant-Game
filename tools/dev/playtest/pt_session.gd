class_name PlaytestSession
extends Node
## Plays one restaurant for a number of days with a simulated crew and
## returns one row of numbers per day (docs/dev/BALANCE.md). Used by the
## matrix runner (tools/dev/playtest/runner.tscn), tests/soak_test and
## tests/balance_test.
##
## cfg: place, type, crew (1-6), skill (expert/average/novice), days, seed,
## difficulty (0-2, default Normal), buy (the evening buying policy, default
## on), verbose, max_day_s (game seconds before a day is called stuck).

const COLUMNS := ["place", "type", "crew", "skill", "seed", "day", "groups_planned", "groups_wanted", "seat_cap", "groups_served",
	"walkouts", "balked", "walkout_share", "satisfaction", "rating_before", "rating_after", "income", "costs", "rent",
	"bought", "cash", "dishes_served", "dishes_per_min", "idle_share", "idle_by_bot", "wait_share", "max_ticket_wait",
	"burnt", "refused", "waste", "mistakes", "rush_orders", "bottleneck", "ease", "trouble", "milestones", "menu",
	"purchases", "fires", "no_room", "lost_door", "lost_order", "lost_food", "hangs", "game_s", "wall_s"]

var main: Node
var w: GameWorld
var crew: PlaytestCrew
var buyer: PlaytestBuyer
var cfg := {}
var rows: Array = []
var closed_on := 0
var _slot_n := 0


static func cfg_from_args(args: PackedStringArray, defaults := {}) -> Dictionary:
	var c := defaults.duplicate()
	for a in args:
		if not a.begins_with("--") or not a.contains("="):
			continue
		var kv := a.substr(2).split("=", true, 1)
		var v: Variant = kv[1]
		if String(v).is_valid_int():
			v = int(v)
		elif String(v).is_valid_float():
			v = float(v)
		c[kv[0]] = v
	return c


## Sets up a deterministic game clock: every physics step is 1/60 of a game
## second, `scale` steps per frame-time (so results don't depend on speed).
static func set_speed(scale: float) -> void:
	var s := maxf(scale, 1.0)
	Engine.physics_ticks_per_second = int(60 * s)
	Engine.time_scale = s
	Engine.max_physics_steps_per_frame = maxi(8, int(ceil(s * 2.0)))


func run(c: Dictionary) -> Array:
	cfg = c
	rows.clear()
	closed_on = 0
	if main == null:
		main = load("res://scenes/main.tscn").instantiate()
		add_child(main)
		await get_tree().process_frame
	_slot_n += 1
	Saves.active_slot = "playtest_%d_%d" % [OS.get_process_id(), _slot_n]
	Saves.delete()
	var place := String(cfg.get("place", "main_street"))
	var type := String(cfg.get("type", "diner"))
	var seed_v := int(cfg.get("seed", 1234))
	seed(seed_v)
	PlaytestCook.clear_cache()
	main.start_offline(false, {"format": type, "location": place, "seed": str(seed_v), "difficulty": int(cfg.get("difficulty", Difficulty.NORMAL))})
	for i in 3:
		await get_tree().physics_frame
	w = GameWorld.current
	w.interaction.rng.seed = seed_v
	crew = PlaytestCrew.new()
	crew.name = "Crew"
	add_child(crew)
	crew.verbose = bool(cfg.get("verbose", false))
	crew.probe = int(cfg.get("probe", 0)) != 0
	crew.setup(w, int(cfg.get("crew", 1)), String(cfg.get("skill", "average")), seed_v)
	buyer = PlaytestBuyer.new()
	buyer.setup(w, crew, bool(cfg.get("buy", true)))
	crew.start()
	var days := int(cfg.get("days", 1))
	for d in days:
		var row := await _play_day()
		rows.push_back(row)
		if bool(cfg.get("print", true)):
			print("PLAYTEST %s" % JSON.stringify(row))
		if w.career.closed or row.is_empty():
			closed_on = w.day.day
			break
		if d < days - 1:
			await _evening()
	crew.stop_all()
	for i in 10:
		await get_tree().physics_frame
	crew.queue_free()
	crew = null
	Saves.delete()
	return rows


func _wait_phase(phases: Array, max_s: float) -> bool:
	var t := 0.0
	while not (w.day.phase in phases) and t < max_s:
		await get_tree().physics_frame
		t += Engine.time_scale / float(Engine.physics_ticks_per_second)
	return w.day.phase in phases


func _play_day() -> Dictionary:
	var wall0 := Time.get_ticks_msec()
	var clock0 := crew.clock
	crew.reset_day()
	var rep0 := w.economy.reputation
	var money0 := w.economy.money
	var info := w.customers.plan_info.duplicate()
	if w.day.paper_pending():
		w.day.choose_headline(-1)   # same footing for every run: an ordinary day
	buyer.morning()
	if crew.verbose:
		_dump_stock("morning")
	var max_s := float(cfg.get("max_day_s", 1500.0))
	if not await _wait_phase([GameConst.Phase.RESULTS], max_s):
		push_warning("PLAYTEST: day %d did not end in %.0f s (phase %s)" % [w.day.day, max_s, w.day.phase_name()])
		if w.day.phase == GameConst.Phase.SERVICE:
			w.day.elapsed = w.format.service_seconds
		await _wait_phase([GameConst.Phase.CLOSING], 30.0)
		w.customers.send_everyone_home()
		await _wait_phase([GameConst.Phase.RESULTS], 300.0)
	var r: Dictionary = w.day.last_results
	var row := _row(r, rep0, money0, info, Time.get_ticks_msec() - wall0, crew.clock - clock0)
	# A sensible player takes the bank's loan on a final notice.
	var tr: Dictionary = (r.get("career", {}) as Dictionary).get("trouble", {})
	if bool(tr.get("loan_offer", false)):
		w.career.take_loan()
		row["purchases"] = String(row["purchases"]) + " loan"
	if not w.career.closed:
		w.day.continue_from_results()
	return row


func _dump_stock(when: String) -> void:
	var out := []
	for it in w.items_in_world():
		if it is CrateItem:
			var cr := it as CrateItem
			var where := "floor" if cr.is_loose() else ("cold" if cr.is_cold() else "shelf")
			out.push_back("%s:%d%s@%s" % [cr.content_id, cr.count, "(sp)" if cr.spoiled else "", where])
	print("STOCK %s day %d: %s | order %s" % [when, w.day.day, " ".join(out), w.deliveries.order])
	var where := {}
	for it in w.items_in_world():
		if it is DishItem:
			var d := it as DishItem
			var h = d.holder()
			var k := "floor" if d.is_loose() else (String((h as Fixture).def_id) if h is Fixture else (h.get_class() if h else "?"))
			k += ":dirty" if d.dirty else (":full" if not d.contents.is_empty() else ":clean")
			where[k] = int(where.get(k, 0)) + d.count()
	for f in w.grid.all_fixtures():
		var r := f.get_component("DishRack") as DishRack
		if r:
			where["rack:" + r.kind] = r.count
		var sk := f.get_component("Sink") as Sink
		if sk:
			where["sink dirty"] = sk.dirty_total()
			where["sink clean"] = sk.clean_total()
	print("DISHES %s day %d: %s" % [when, w.day.day, where])


func _evening() -> void:
	await _wait_phase([GameConst.Phase.EVENING], 20.0)
	var spent := await buyer.evening()
	if crew.verbose:
		_dump_stock("evening")
	if not rows.is_empty():
		rows[rows.size() - 1]["bought"] = snappedf(spent, 0.01)
		rows[rows.size() - 1]["purchases"] = String(rows[rows.size() - 1]["purchases"]) + " " + " ".join(buyer.bought_today)
	w.day.start_next_day()
	await _wait_phase([GameConst.Phase.MORNING], 10.0)


func _row(r: Dictionary, rep0: float, money0: float, info: Dictionary, wall_ms: int, game_s: float) -> Dictionary:
	var idle := []
	var idle_sum := 0.0
	var wait_sum := 0.0
	var waits := {}
	var burnt := 0
	var mistakes := 0
	for b in crew.bots:
		if b.t_service < 1.0:
			print("PLAYTEST bot%d no service time: alive=%s job=%s label=%s" % [b.idx, b.alive(), b.job.get("t", "-"), b.label])
		var svc := maxf(b.t_service, 1.0)
		var share := clampf(1.0 - b.t_busy / svc, 0.0, 1.0)
		idle.push_back("%.2f" % share)
		idle_sum += share
		wait_sum += b.t_wait / svc
		burnt += b.burnt
		mistakes += b.mistakes
		for k in b.waits:
			waits[k] = float(waits.get(k, 0.0)) + float(b.waits[k])
	var neck := ""
	var nv := 0.0
	for k in waits:
		if float(waits[k]) > nv:
			nv = float(waits[k])
			neck = "%s(%.0fs)" % [k, nv]
	var served := int(r.get("groups_served", 0))
	var lost := int(r.get("groups_lost", 0))
	var career: Dictionary = r.get("career", {})
	var rent := float((career.get("rent", {}) as Dictionary).get("paid", 0.0))
	var ms := []
	for m in career.get("milestones", []):
		ms.push_back(String(m.get("id", "")))
	var svc_min := float(w.format.service_seconds) / 60.0
	var n := maxi(crew.bots.size(), 1)
	return {
		"place": String(w.location.id), "type": String(w.format.id), "crew": crew.bots.size(), "skill": crew.skill,
		"seed": int(cfg.get("seed", 0)), "day": int(r.get("day", w.day.day)),
		"groups_planned": int(r.get("groups_planned", 0)), "groups_wanted": int(info.get("wanted", 0)), "seat_cap": int(info.get("cap", 0)),
		"groups_served": served, "walkouts": lost, "balked": int(r.get("balked", 0)),
		"walkout_share": snappedf(float(lost) / maxf(served + lost, 1), 0.001),
		"satisfaction": float(r.get("satisfaction", 0.0)), "rating_before": snappedf(rep0, 0.01), "rating_after": float(r.get("reputation", 0.0)),
		"income": float(r.get("revenue", 0.0)), "costs": float(r.get("expenses", 0.0)), "rent": rent, "bought": 0.0,
		"cash": snappedf(w.economy.money, 0.01), "dishes_served": crew.served_orders,
		"dishes_per_min": snappedf(crew.served_orders / svc_min, 0.01),
		"idle_share": snappedf(idle_sum / n, 0.01), "idle_by_bot": "|".join(idle), "wait_share": snappedf(wait_sum / n, 0.01),
		"max_ticket_wait": snappedf(crew.max_wait, 0.1), "burnt": burnt, "refused": int(r.get("refused", 0)),
		"waste": int(r.get("waste", 0)), "mistakes": mistakes, "rush_orders": crew.rush_orders, "bottleneck": neck,
		"ease": int((career.get("ease", {}) as Dictionary).get("level", 0)),
		"trouble": String((career.get("trouble", {}) as Dictionary).get("state", "")),
		"milestones": " ".join(ms), "menu": " ".join(RecipeManager.menu.map(func(x): return String(x))),
		"purchases": "", "fires": int(r.get("fires", 0)), "no_room": crew.no_room,
		"lost_door": int(crew.lost_at["door"]), "lost_order": int(crew.lost_at["order"]), "lost_food": int(crew.lost_at["food"]), "hangs": crew.hangs,
		"game_s": snappedf(game_s, 0.1), "wall_s": snappedf(wall_ms / 1000.0, 0.1),
	}


static func csv_line(row: Dictionary) -> String:
	var out := []
	for k in COLUMNS:
		var v = row.get(k, "")
		var s := str(v)
		if s.contains(",") or s.contains("\""):
			s = "\"%s\"" % s.replace("\"", "\"\"")
		out.push_back(s)
	return ",".join(out)


static func append_csv(path: String, rows_in: Array) -> void:
	var exists := FileAccess.file_exists(path)
	var f := FileAccess.open(path, FileAccess.READ_WRITE if exists else FileAccess.WRITE)
	if f == null:
		push_error("PLAYTEST: can't write %s" % path)
		return
	if exists:
		f.seek_end()
	else:
		f.store_line(",".join(COLUMNS))
	for r in rows_in:
		f.store_line(csv_line(r))
	f.close()
