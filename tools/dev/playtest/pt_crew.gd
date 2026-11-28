class_name PlaytestCrew
extends Node
## The simulated crew (docs/dev/BALANCE.md): 1-6 PlaytestBots sharing one
## restaurant. The crew is the shared head a real crew talks with: who takes
## which job (`next_job`, a priority list with a lean by role), what is
## claimed (a grill, a ticket, a counter), and the day's numbers. It never
## acts on the world itself; only its bots do, through PlayerCharacters.

## Roles by player slot: what each one leans towards (anyone does anything
## when there is nothing of their own to do).
const ROLES := {
	1: ["any"],
	2: ["cook", "front"],
	3: ["cook", "front", "cook"],
	4: ["cook", "front", "cook", "back"],
	5: ["cook", "front", "cook", "back", "cook"],
	6: ["cook", "front", "cook", "back", "cook", "front"],
}
const PREFS := {
	"cook": ["dish", "prep", "refill", "stir", "unheat"],
	"front": ["order", "clear", "wipe", "serve", "wash"],
	"back": ["wash", "clear", "mop", "trash", "stock", "wipe", "refill", "market"],
}
## Spare chopped extras kept ready on counters (per kind).
const PREP_SPARES := 2

var w: GameWorld
var bots: Array = []
var claims := {}            ## Object -> bot
var order_claims := {}      ## order id -> bot
var group_claims := {}      ## group id -> bot
var batch_maker := {}       ## batch item id -> bot
var fails := {}             ## order id -> count
var clock := 0.0            ## game seconds since the crew started
var skill := "average"
var verbose := false
var day_log: Array = []
## Today's numbers (reset each morning).
var served_orders := 0
var max_wait := 0.0
var rush_orders := 0
var _fixture_cache: Array = []
var _cache_epoch := -1
var _running := false


func setup(world: GameWorld, n: int, sk: String, seed_v: int) -> void:
	w = world
	skill = sk
	var players: Array = w.players()
	while players.size() < n:
		var pl := w.add_local_player(200 + players.size())
		if pl == null:
			break
		players = w.players()
	var roles: Array = ROLES.get(n, ROLES[6])
	for i in players.size():
		var bot := PlaytestBot.new()
		bot.name = "Bot%d" % i
		add_child(bot)
		bot.setup(self, w, players[i], i, sk, hash([seed_v, "bot", i]))
		bot.role = String(roles[mini(i, roles.size() - 1)]) if n > 1 else "any"
		bots.push_back(bot)
	# The day re-plans itself for the new crew size (DayManager._check_crew).


func start() -> void:
	if _running:
		return
	_running = true
	for bot in bots:
		bot.last_step = clock
		_run(bot, bot.gen)


func stop_all() -> void:
	_running = false


var probe := false


func _physics_process(delta: float) -> void:
	if probe and int(clock / 2.0) != int((clock + delta) / 2.0):
		print("PROBE %.0f %d pf=%d f=%d" % [clock, randi() % 100000, Engine.get_physics_frames(), Engine.get_process_frames()])
	if int(clock / 2.0) != int((clock + delta) / 2.0) and w and is_instance_valid(w):
		count_spoiled()
	clock += delta
	if w and is_instance_valid(w) and w.day and w.day.phase in [GameConst.Phase.SERVICE, GameConst.Phase.CLOSING]:
		for o in w.orders.orders:
			max_wait = maxf(max_wait, w.day.elapsed - float(o.get("created", w.day.elapsed)))
		_watch_walkouts()
	if _running and w and is_instance_valid(w) and w.day and w.day.phase in [GameConst.Phase.MORNING, GameConst.Phase.SERVICE, GameConst.Phase.CLOSING]:
		_watchdog()


## A bot whose job stopped advancing (a coroutine that never resumed) gets a
## fresh loop; counted, so a report can say how often it happened.
var hangs := 0


func _watchdog() -> void:
	for bot in bots:
		if bot.alive() and clock - bot.last_step > 6.0:
			hangs += 1
			print("PLAYTEST bot%d hung in %s (%s), restarted" % [bot.idx, bot.label, _job_desc(bot.job) if not bot.job.is_empty() else ""])
			release_all(bot)
			bot.job = {}
			bot._waiting_at = ""
			bot.gen += 1
			bot.last_step = clock
			_run(bot, bot.gen)


## Where tables walked out: at the door (no table), waiting to order, or
## waiting for food (the state each group was in just before it got upset).
var lost_at := {"door": 0, "order": 0, "food": 0}
var _group_state := {}


func _watch_walkouts() -> void:
	for g in w.customers.groups:
		if not is_instance_valid(g):
			continue
		var id := g.get_instance_id()
		if g.upset:
			if _group_state.has(id):
				var st: int = _group_state[id]
				var k := "food" if st in [CustomerGroup.State.WAITING_FOOD, CustomerGroup.State.EATING] else ("order" if st in [CustomerGroup.State.SEATING, CustomerGroup.State.BROWSING, CustomerGroup.State.READY] else "door")
				lost_at[k] = int(lost_at[k]) + 1
				_group_state.erase(id)
		elif not g.is_leaving():
			_group_state[id] = g.state


func reset_day() -> void:
	hangs = 0
	lost_at = {"door": 0, "order": 0, "food": 0}
	_group_state.clear()
	recipe_fails.clear()
	spoiled_warm = 0
	no_room = 0
	served_orders = 0
	max_wait = 0.0
	rush_orders = 0
	fails.clear()
	for b in bots:
		b.t_service = 0.0
		b.t_busy = 0.0
		b.t_wait = 0.0
		b.waits.clear()
		b.burnt = 0
		b.binned = 0
		b.mistakes = 0


func log_line(s: String) -> void:
	if verbose:
		print("[crew %.1f] %s" % [clock, s])


# -----------------------------------------------------------------------------
# Claims
# -----------------------------------------------------------------------------

func claim(o: Object, bot: Node) -> void:
	if o:
		claims[o] = bot


func release(o: Object, bot: Node) -> void:
	if o and claims.get(o) == bot:
		claims.erase(o)


func release_all(bot: Node) -> void:
	for k in claims.keys():
		if claims[k] == bot:
			claims.erase(k)
	for k in order_claims.keys():
		if order_claims[k] == bot:
			order_claims.erase(k)
	for k in group_claims.keys():
		if group_claims[k] == bot:
			group_claims.erase(k)
	for k in batch_maker.keys():
		if batch_maker[k] == bot:
			batch_maker.erase(k)


func claimed_by_other(o: Object, bot: Node) -> bool:
	if not claims.has(o):
		return false
	var c = claims[o]
	if not is_instance_valid(c):
		claims.erase(o)
		return false
	return c != bot


# -----------------------------------------------------------------------------
# The bots' loop
# -----------------------------------------------------------------------------

func _run(bot: PlaytestBot, gen: int) -> void:
	while _running and bot.alive() and bot.gen == gen:
		var ph := w.day.phase
		if not (ph in [GameConst.Phase.MORNING, GameConst.Phase.SERVICE, GameConst.Phase.CLOSING]):
			bot.stop()
			await bot.wait_s(0.25)
			continue
		var j := next_job(bot)
		if j.is_empty():
			bot.job = {}
			bot.label = "idle"
			if bot.held():
				await bot.clear_hands()
			await bot.wait_s(0.3)
			continue
		bot.job = j
		bot.label = String(j["t"])
		_claim_job(j, bot)
		var c0 := clock
		log_line("bot%d start %s %s held=%s" % [bot.idx, j["t"], _job_desc(j), bot.held().def_id if bot.held() else &"-"])
		await run_job(bot, j)
		log_line("bot%d done %s in %.1fs held=%s" % [bot.idx, j["t"], clock - c0, bot.held().def_id if bot.alive() and bot.held() else &"-"])
		_release_job(j, bot)
		release_all(bot)   # nothing stays claimed once a job is over
		bot.job = {}
		if not bot.alive():
			break
		await bot.wait_s(bot.jitter(float(bot.skill["think"])))
	if bot.gen == gen:
		bot.stop()


func _job_desc(j: Dictionary) -> String:
	if j.has("o"):
		return "%s%s" % [j["o"]["recipe"], j["o"].get("extras", [])]
	if j.has("f") and is_instance_valid(j["f"]) and j["f"] is Fixture:
		return String((j["f"] as Fixture).def_id)
	if j.has("c") and is_instance_valid(j["c"]):
		return String((j["c"] as Item).display_name())
	if j.has("id"):
		return String(j["id"])
	return ""


func _claim_job(j: Dictionary, bot: Node) -> void:
	if j.has("o"):
		order_claims[int(j["o"]["id"])] = bot
	if j.has("g"):
		group_claims[(j["g"] as CustomerGroup).id] = bot
	if j.has("f") and is_instance_valid(j["f"]):
		claim(j["f"], bot)


func _release_job(j: Dictionary, bot: Node) -> void:
	if j.has("o"):
		order_claims.erase(int(j["o"]["id"]))
	if j.has("g") and is_instance_valid(j["g"]):
		group_claims.erase((j["g"] as CustomerGroup).id)
	if j.has("f") and is_instance_valid(j["f"]):
		release(j["f"], bot)


func run_job(bot: PlaytestBot, j: Dictionary) -> void:
	match String(j["t"]):
		"fire": await job_fire(bot, j["f"])
		"stir": await job_stir(bot, j["f"])
		"unheat": await job_unheat(bot, j["f"])
		"order": await job_order(bot, j["g"])
		"dish": await job_dish(bot, j["o"])
		"wash": await wash_now(bot, "")
		"clear": await job_clear(bot)
		"wipe": await bot.use(j["f"], "Wipe", 4.0)
		"repair": await bot.use(j["f"], "Repair", 12.0)
		"mop": await job_mop(bot, j["m"])
		"trash": await job_trash(bot, j["f"])
		"stock": await job_stock(bot, j["c"])
		"refill": await refill(bot, j["f"])
		"prep": await job_prep(bot, j)
		"market": await job_market(bot, j)
		"plant": await job_plant(bot, j["f"], StringName(j["crop"]))
		"bin": await job_bin(bot, j["f"])
		"serve": await job_serve(bot, j["f"])
		"tidy": await job_tidy(bot, j)
		"hands": await bot.clear_hands()


## The next thing for `bot` to do, by a simple priority list (lower first),
## leaning to the bot's role, nearest first among equals.
func next_job(bot: PlaytestBot) -> Dictionary:
	var cands: Array = []
	var ph := w.day.phase
	var service := ph == GameConst.Phase.SERVICE or ph == GameConst.Phase.CLOSING
	var pos := bot.p.global_position
	if bot.held() and not (bot.held() is DishItem and Serving.is_finished(bot.held())):
		cands.push_back({"t": "hands", "pr": 0.4})
	for f in fixtures():
		var fl := f.get_component("Flammable") as Flammable
		if fl and fl.burning:
			cands.push_back({"t": "fire", "f": f, "pr": 0.0})
			continue
		if claimed_by_other(f, bot):
			continue
		var sp := f.get_component("SimmerPot") as SimmerPot
		if sp and sp.batch() and sp.batch().def.cook_profile and sp.batch().quality() > 0.0:
			var pr := sp.batch().def.cook_profile
			if sp.batch().cook > pr.stage_ends[pr.perfect_stage] - 0.18:
				cands.push_back({"t": "stir", "f": f, "pr": 0.5})
		var ck := cooker_of(f)
		if ck and ck.cooking_item():
			var it := ck.cooking_item()
			var cp := it.def.cook_profile
			if it.stage() >= cp.perfect_stage and not claims.has(f):
				cands.push_back({"t": "unheat", "f": f, "pr": 0.8 if it.quality() > 0.0 else 0.3})
		elif not claims.has(f) and (f.get_component("Toaster") or f.get_component("WaffleIron") or f.get_component("PastaPot")) and leftover(f):
			cands.push_back({"t": "unheat", "f": f, "pr": 1.0})
		var br := f.get_component("Breakable") as Breakable
		if br and br.broken and _matters(f):
			cands.push_back({"t": "repair", "f": f, "pr": 2.6})
		var tb := f.get_component("TrashBin") as TrashBin
		if tb and not tb.outdoor_dumpster and tb.fill >= tb.capacity - 1:
			cands.push_back({"t": "trash", "f": f, "pr": 2.9})
		var st := f.get_component("SeatingTable") as SeatingTable
		if st:
			var g := st.group()
			if st.messy and (g == null or g.is_leaving()):
				cands.push_back({"t": "wipe", "f": f, "pr": 1.7 if _queue_waiting() else 2.4})
	if service:
		for g in w.customers.groups:
			if g.can_take_order() and not group_claims.has(g.id) and not g.has_pad():
				cands.push_back({"t": "order", "g": g, "pr": 1.0 - (1.0 - g.patience) * 0.6, "at": g.tables[0] if not g.tables.is_empty() else null})
		var oldest := INF
		for o in w.orders.orders:
			if order_claims.has(int(o["id"])) or int(fails.get(int(o["id"]), 0)) >= 2 or not order_open(o):
				continue
			var age: float = w.day.elapsed - float(o.get("created", 0.0))
			cands.push_back({"t": "dish", "o": o, "pr": 2.0 - minf(age, 120.0) / 200.0})
		var sv := _serve_job(bot)
		if not sv.is_empty():
			cands.push_back(sv)
	# Clearing and washing up, in service and in the morning (last night's
	# tables are still there when the doors open).
	if _dirty_table(bot) != null:
		cands.push_back({"t": "clear", "pr": (1.5 if _queue_waiting() else 2.2) if service else 1.8})
	var low_plates := _rack_count("plate") <= 2 or _rack_count("mug") <= 1
	if (low_plates and _sink_dirty() > 0) or _sink_dirty() >= 8 or (not service and _sink_dirty() > 0):
		cands.push_back({"t": "wash", "pr": 1.2 if low_plates else (2.8 if service else 1.9)})
	if service:
		for m in get_tree().get_nodes_in_group(&"messes"):
			if is_instance_valid(m) and not claims.has(m) and w.grid.is_inside(GameConst.world_to_cell((m as Node3D).global_position)):
				cands.push_back({"t": "mop", "m": m, "f": m, "pr": 3.0})
				break
	for c in w.loose_items():
		if c is CrateItem and (c as CrateItem).count > 0 and not c.spoiled and not claims.has(c) and _stockable(c as CrateItem):
			cands.push_back({"t": "stock", "c": c, "f": c, "pr": 1.5 if not service else 3.3})
	for f in fixtures():
		var cb := f.get_component("CoffeeBrewer") as CoffeeBrewer
		if cb and cb.beans <= 1 and not claims.has(f) and _on_menu_product(cb.product) and find_crate(cb.refill, pos) != null:
			cands.push_back({"t": "refill", "f": f, "pr": 2.4 if cb.beans <= 0 else 3.6})
	var pj := _prep_job(bot, service)
	if not pj.is_empty():
		cands.push_back(pj)
	var mk := _market_job(bot)
	if not mk.is_empty():
		cands.push_back(mk)
	var pl := _plant_job(bot)
	if not pl.is_empty():
		cands.push_back(pl)
	var bj := _bin_job(bot)
	if not bj.is_empty():
		cands.push_back(bj)
	var tj := _tidy_job(bot, service)
	if not tj.is_empty():
		cands.push_back(tj)
	if cands.is_empty():
		return {}
	var best: Dictionary = {}
	var best_s := INF
	var prefs: Array = PREFS.get(bot.role, [])
	for c in cands:
		var s := float(c["pr"])
		if not prefs.is_empty() and not prefs.has(c["t"]) and c["t"] != "fire" and c["t"] != "hands":
			s += 1.5
		var tgt = c.get("f", c.get("at"))
		if tgt != null and is_instance_valid(tgt) and tgt is Node3D:
			s += (tgt as Node3D).global_position.distance_to(pos) * 0.02
		if s < best_s:
			best_s = s
			best = c
	return best


func _matters(f: Fixture) -> bool:
	return cooker_of(f) != null or f.get_component("CoffeeBrewer") != null or f.get_component("Sink") != null or f.def.category == "storage" or station_of(f) != null or f.get_component("Dishwasher") != null


func _queue_waiting() -> bool:
	for g in w.customers.groups:
		if g.state == CustomerGroup.State.QUEUED or g.state == CustomerGroup.State.ARRIVING:
			return true
	return false


func order_open(o: Dictionary) -> bool:
	var g = o.get("group")
	if g == null or not is_instance_valid(g):
		return false
	if (g as CustomerGroup).is_leaving():
		return false
	for x in w.orders.orders:
		if int(x["id"]) == int(o.get("id", -1)):
			return true
	return false


## Dishes that went wrong today, by recipe (the evening takes a dish that
## keeps failing off the menu, as a person would cross it off the board).
var recipe_fails := {}


func note_fail(o: Dictionary, why: String) -> void:
	if o.has("id"):
		fails[int(o["id"])] = int(fails.get(int(o["id"]), 0)) + 1
	var rid := StringName(o.get("recipe", ""))
	if rid != &"":
		recipe_fails[rid] = int(recipe_fails.get(rid, 0)) + 1
	log_line("dish %s failed: %s" % [o.get("recipe", "?"), why])


# -----------------------------------------------------------------------------
# Finding things
# -----------------------------------------------------------------------------

func fixtures() -> Array:
	var frame := Engine.get_physics_frames()
	if _cache_epoch != w.machines.epoch or _fixture_cache.is_empty() or frame != _cache_frame:
		_cache_epoch = w.machines.epoch
		_cache_frame = frame
		_fixture_cache = w.grid.all_fixtures().filter(func(f): return is_instance_valid(f) and not f.lifted)
	return _fixture_cache


var _cache_frame := -1


## The fixture's component of a class or any subclass (get_component only
## matches the exact class: a soup pot is a SimmerPot, not a MenuStation).
## A cooker within sight of `bot` whose food is a few seconds from catching
## fire and that nobody else is seeing to.
func fire_risk(bot: Node) -> Fixture:
	for f in fixtures():
		var ck := cooker_of(f)
		if ck == null or ck.safe or claimed_by_other(f, bot):
			continue
		var it := ck.cooking_item()
		if it == null or it.def.cook_profile.fire_at <= 0.0:
			continue
		if it.cook >= it.def.cook_profile.fire_at - 0.25 and f.global_position.distance_to(bot.p.global_position) < 9.0:
			return f
	return null


## Spoiled, or cooked past saving (raw or cold food is not ruined: it
## just isn't done yet).
static func ruined(it: FoodItem) -> bool:
	if it == null:
		return false
	if it.spoiled:
		return true
	var p := it.def.cook_profile
	return p != null and it.quality() <= 0.0 and it.stage() > p.perfect_stage


static func cooker_of(f: Fixture) -> Cooker:
	for c in f.components:
		if c is Cooker:
			return c
	return null


static func station_of(f: Fixture) -> MenuStation:
	for c in f.components:
		if c is MenuStation:
			return c
	return null


func with_comp(comp: String) -> Array:
	var frame := Engine.get_physics_frames()
	if frame != _comp_frame:
		_comp_frame = frame
		_comp_cache.clear()
	if not _comp_cache.has(comp):
		_comp_cache[comp] = fixtures().filter(func(f): return f.get_component(comp) != null)
	return _comp_cache[comp]


var _comp_frame := -1
var _comp_cache := {}


## Worktops a person can stand at (some counters are boxed in by stations).
func counters() -> Array:
	if _counter_epoch != w.machines.epoch:
		_counter_epoch = w.machines.epoch
		_counter_cache = fixtures().filter(func(f): return (f.def_id == &"counter" or f.def_id == &"pass_counter") and StaffBrain.access_cell(w, f, f.global_position).x > -9999)
	return _counter_cache.filter(func(f): return is_instance_valid(f) and not f.lifted)


var _counter_cache: Array = []
var _counter_epoch := -1


func bins() -> Array:
	var out := with_comp("TrashBin").filter(func(f): return not (f.get_component("TrashBin") as TrashBin).outdoor_dumpster)
	return out


func rack(kind: String) -> Fixture:
	for f in with_comp("DishRack"):
		if (f.get_component("DishRack") as DishRack).kind == kind:
			return f
	return null


func _rack_count(kind: String) -> int:
	var f := rack(kind)
	return (f.get_component("DishRack") as DishRack).count if f else 0


func sink() -> Fixture:
	var s := with_comp("Sink")
	return s[0] if not s.is_empty() else null


func _sink_dirty() -> int:
	var s := sink()
	return (s.get_component("Sink") as Sink).dirty_total() if s else 0


func nearest(arr: Array, pos: Vector3) -> Node3D:
	var best: Node3D = null
	var bd := INF
	for n in arr:
		var d := (n as Node3D).global_position.distance_to(pos)
		if d < bd:
			bd = d
			best = n
	return best


## A crate of `id` with something in it: on a shelf (the fixture is what you
## USE) or on the floor (the crate itself).
func find_crate(id: StringName, pos: Vector3) -> Node3D:
	var cands := []
	for f in fixtures():
		if f.def.category != "storage" and f.def_id != &"counter":
			continue
		var s: ItemSlot = f.primary_slot()
		if s and s.item is CrateItem:
			var cr := s.item as CrateItem
			if cr.content_id == id and cr.count > 0 and not cr.spoiled:
				cands.push_back(f)
	for it in w.loose_items():
		if it is CrateItem and (it as CrateItem).content_id == id and (it as CrateItem).count > 0 and not it.spoiled and not claims.has(it):
			if _reachable_item(it):
				cands.push_back(it)
	return nearest(cands, pos)


## On this side of the platform edge (the train leaves things behind) and
## somewhere a person can walk to.
func _reachable_item(it: Item) -> bool:
	var c := GameConst.world_to_cell(it.global_position)
	if w.location.theme == "train" and not w.grid.is_inside(c):
		return with_comp("MarketStall").size() > 0
	return w.grid.in_lot(c)


## Units of `id` in crates. `keeping`: only those that will last till
## tomorrow's service (food that spoils counts only if it is in the cold).
func stock_units(id: StringName, keeping := false) -> int:
	var n := 0
	for it in w.items_in_world():
		if it is CrateItem and (it as CrateItem).content_id == id and not it.spoiled:
			if keeping and (it as CrateItem).is_perishable() and not it.is_cold():
				continue
			n += (it as CrateItem).count
	return n


## A ready-made `id` lying loose on a counter that nobody has claimed.
func find_loose_ready(id: StringName, bot: Node) -> Fixture:
	var best: Fixture = null
	var bd := INF
	var from: Vector3 = bot.p.global_position if bot else Vector3.ZERO
	for f in counters():
		if claimed_by_other(f, bot) or claims.has(f):
			continue
		var it: Item = f.primary_slot().item if f.primary_slot() else null
		if it is FoodItem and it.def_id == id and not it.spoiled and (it as FoodItem).quality() > 0.0:
			var fi := it as FoodItem
			if fi.def.cook_profile and PlaytestCook.how(id).get("k") == "cook" and fi.stage() < fi.def.cook_profile.perfect_stage:
				continue
			var d: float = f.global_position.distance_to(from)
			if d < bd:
				bd = d
				best = f
	return best


func free_station(comp: StringName, bot: Node) -> Fixture:
	var cands := []
	for f in with_comp(String(comp)):
		if claimed_by_other(f, bot) or not f.is_working() or f.is_blocked():
			continue
		match String(comp):
			"Processor":
				var pc := f.get_component("Processor") as Processor
				if pc.automatic or f.primary_slot().item != null:
					continue
			"Mixer":
				var mx := f.get_component("Mixer") as Mixer
				if not mx.added.is_empty() or (f.slots.size() > 0 and f.primary_slot().item != null):
					continue
		cands.push_back(f)
	return nearest(cands, bot.p.global_position) as Fixture


func free_workboard(tag: StringName, bot: Node) -> Fixture:
	var cands := []
	for f in with_comp("WorkBoard"):
		var wb := f.get_component("WorkBoard") as WorkBoard
		if wb.tag == tag and wb.piece() == null and not claimed_by_other(f, bot) and f.is_working():
			cands.push_back(f)
	return nearest(cands, bot.p.global_position) as Fixture


## An appliance free to cook something on `heat` (or a whole dish, `plate`).
func free_heat(heat: StringName, bot: Node, plate := false) -> Fixture:
	var cands := []
	for f in fixtures():
		if claimed_by_other(f, bot) or f.is_blocked():
			continue
		match heat:
			&"toast":
				var tc := f.get_component("Toaster") as Toaster
				if tc and not tc.down and tc._loaded().is_empty():
					cands.push_back(f)
			&"boil":
				var pp := f.get_component("PastaPot") as PastaPot
				if pp:
					var free := 0
					for s in pp._slots():
						if s.item == null:
							free += 1
					if free > 0:
						cands.push_back(f)
			&"waffle":
				var wi := f.get_component("WaffleIron") as WaffleIron
				if wi and wi.waffle() == null:
					cands.push_back(f)
			_:
				var ck := cooker_of(f)
				if ck and ck.heat == heat:
					var s: ItemSlot = f.slot(ck.slot_index)
					if s and s.item == null:
						cands.push_back(f)
	return nearest(cands, bot.p.global_position) as Fixture


func free_pourer(product: StringName, bot: Node) -> Fixture:
	var cands := []
	for f in with_comp("CoffeeBrewer"):
		var cb := f.get_component("CoffeeBrewer") as CoffeeBrewer
		if cb.product == product and not claimed_by_other(f, bot) and f.slot(cb.slot_index) and f.slot(cb.slot_index).item == null:
			cands.push_back(f)
	return nearest(cands, bot.p.global_position) as Fixture


func _on_menu_product(product: StringName) -> bool:
	for r in RecipeManager.menu_recipes():
		if r.required.has(product):
			return true
	return false


## Could `id` be had right now, from stock or by making it? (A quick look
## through the routes, not a promise.)
func can_source(id: StringName, depth := 0) -> bool:
	if depth > 6:
		return true
	var h := PlaytestCook.how(id)
	match String(h.get("k", "")):
		"pour":
			var d := Content.item(id)
			for f in with_comp("CoffeeBrewer"):
				var cb := f.get_component("CoffeeBrewer") as CoffeeBrewer
				if cb.product == id and (cb.beans > 0 or can_source(cb.refill, depth + 1)):
					return true
			return false
		"portion":
			return find_batch(StringName(h["batch"])) != null or can_source_raw(StringName(h["batch"]), depth + 1)
		"waffle":
			return can_source_raw(StringName(h["from"]), depth + 1)
	return can_source_raw(id, depth)


func can_source_raw(id: StringName, depth := 0) -> bool:
	if depth > 6:
		return true
	if find_loose_ready(id, null) != null:
		return true
	var rt := PlaytestCook.raw(id)
	match String(rt.get("k", "")):
		"crate":
			if find_crate(id, Vector3.ZERO) != null or _stall_for(id) != null:
				return true
			for f in with_comp("Grower"):
				if (f.get_component("Grower") as Grower).crop == id:
					return true
			for f in with_comp("FoodPrinter"):
				if (f.get_component("FoodPrinter") as FoodPrinter).choices().has(id):
					return true
			return false
		"chop", "board":
			return can_source_raw(StringName(rt["from"]), depth + 1)
		"fill":
			var sh := Content.item(StringName(rt["shell"]))
			if not can_source_raw(sh.id, depth + 1):
				return false
			for x in sh.fill_with:
				if not can_source_raw(x, depth + 1):
					return false
			return true
		"mix":
			for x in Content.item(id).mixed_from:
				if not can_source_raw(x, depth + 1):
					return false
			return true
		"station":
			for x in Content.item(id).made_of:
				if not can_source_raw(x, depth + 1):
					return false
			return true
		"portion":
			return find_batch(StringName(rt["batch"])) != null or can_source_raw(StringName(rt["batch"]), depth + 1)
	return false


## Waits for a free station (`finder` returns one or null), claiming it.
## The wait counts as queueing at `tag` (the bottleneck column).
func wait_free(bot: PlaytestBot, tag: String, finder: Callable, max_s: float) -> Fixture:
	var t := 0.0
	while bot.alive() and t <= max_s:
		var f: Fixture = finder.call()
		if f:
			claim(f, bot)
			bot._waiting_at = ""
			return f
		bot._waiting_at = "queue:" + tag
		# While waiting for the heat: food somebody left on it comes off.
		if bot.held() == null and int(t / 0.5) != int((t + bot.dt()) / 0.5):
			for g in fixtures():
				if not claimed_by_other(g, bot) and leftover(g):
					claim(g, bot)
					await job_unheat(bot, g)
					release(g, bot)
					break
		await bot.step()
		t += bot.dt()
	bot._waiting_at = ""
	return null


# -----------------------------------------------------------------------------
# Supplies
# -----------------------------------------------------------------------------

## One unit of a raw `id` into empty hands: from a crate, a planter or the
## food printer; failing that a rush order (and the dish tries again later).
func take_supply(bot: PlaytestBot, id: StringName) -> bool:
	for attempt in 2:
		var src := find_crate(id, bot.p.global_position)
		if src:
			if await bot.use(src, "Take"):
				return bot.held() != null and bot.held().def_id == id
			continue
		for f in with_comp("Grower"):
			var g := f.get_component("Grower") as Grower
			if g.crop == id and g.stock > 0 and not claimed_by_other(f, bot):
				if await bot.grab(f, "Harvest"):
					return true
		var pr := with_comp("FoodPrinter")
		if not pr.is_empty():
			var f2: Fixture = pr[0]
			var fp := f2.get_component("FoodPrinter") as FoodPrinter
			if fp.choices().has(id):
				var got: Fixture = await wait_free(bot, "printer", func(): return f2 if not claimed_by_other(f2, bot) else null, 30.0)
				if got:
					var n := 0
					while fp.selected != id and n < 16:
						if not await bot.use(f2, "Print"):
							break
						n += 1
					await bot.wait_until(func(): return fp.stock > 0 or fp.selected != id, 12.0, "printer")
					var ok := fp.selected == id and await bot.grab(f2, "Take")
					release(f2, bot)
					if ok:
						return true
		if not await _market_buy(bot, id):
			if verbose:
				var seen := []
				for it in w.items_in_world():
					if it is CrateItem and (it as CrateItem).content_id == id:
						seen.push_back("%s n=%d sp=%s at %s holder=%s" % [it.display_name(), (it as CrateItem).count, it.spoiled, it.global_position, it.holder()])
				log_line("no %s to take: %s" % [id, seen])
			break
	if w.day.phase == GameConst.Phase.SERVICE and w.location.supply_mode == "truck" and stock_units(id) == 0 and not _rush_pending(id):
		var s := Content.supply_for_item(id)
		if s and w.economy.can_afford(w.deliveries.rush_price(s)):
			w.deliveries.rush_order(s.id, 1)
			rush_orders += 1
			log_line("rush order %s" % id)
	return false


func _rush_pending(id: StringName) -> bool:
	for d in w.deliveries.pending:
		for e in d.get("items", []):
			var s := Content.supply(StringName(e.get("supply", "")))
			if s and s.item_id == id:
				return true
	return false


## The train: buy a crate of `id` at an open stall and stock it.
func _market_buy(bot: PlaytestBot, id: StringName) -> bool:
	var stall := _stall_for(id)
	if stall == null:
		return false
	if not await bot.grab(stall, "Buy"):
		return false
	await stock_held(bot)
	return true


func _stall_for(id: StringName) -> Fixture:
	for f in with_comp("MarketStall"):
		var ms := f.get_component("MarketStall") as MarketStall
		var s := ms._supply()
		if s and s.item_id == id and ms.stock > 0 and w.economy.can_afford(ms.cost()):
			return f
	return null


## Somewhere to keep a crate: an empty shelf or fridge (cold first for food
## that spoils).
## Somewhere to keep a crate: first a crate of the same food with room
## (pour it in), then an empty fridge for food that spoils, else a shelf.
func storage_for(cr: CrateItem, bot: Node) -> Fixture:
	var pos: Vector3 = bot.p.global_position if bot else cr.global_position
	var want_cold := cr.is_perishable()
	var cold: Array = []
	var any: Array = []
	for f in fixtures():
		if f.def.category != "storage" or claimed_by_other(f, bot) or not _usable_storage(f):
			continue
		var s: ItemSlot = f.primary_slot()
		if s == null:
			continue
		var other := s.item as CrateItem
		if other and other != cr and cr.count > 0 and other.can_receive(cr):
			return f
		if s.item != null or not s.accepts_item(cr):
			continue
		any.push_back(f)
		if s.is_cold():
			cold.push_back(f)
	if want_cold and not cold.is_empty():
		return nearest(cold, pos) as Fixture
	var warm := any.filter(func(f): return not cold.has(f))
	if not warm.is_empty():
		return nearest(warm, pos) as Fixture
	return nearest(any, pos) as Fixture


## On the train the baggage car is cut off from the galley while it runs
## (until the through-car is built): shelves there are no use in service.
func _usable_storage(f: Fixture) -> bool:
	if w.location.theme != "train" or w.grid.built_expansions.has(&"galley_through"):
		return true
	return String(w.grid.room_at(f.cell).get("id", "")) != "baggage"


## Seconds a crate of this keeps out of the cold (INF if it keeps).
static func keeps_for(cr: CrateItem) -> float:
	var d := cr.content_def()
	if d == null or not d.perishable:
		return INF
	return d.spoil_seconds


func _stockable(cr: CrateItem) -> bool:
	if not w.grid.is_inside(GameConst.world_to_cell(cr.global_position)):
		return true   # on the platform or outside: bring it in
	# Already inside: worth moving off the dock if a shelf or fridge has room.
	var c := GameConst.world_to_cell(cr.global_position)
	return w.grid.delivery_zone.has(c) and storage_for(cr, null) != null


func stock_held(bot: PlaytestBot) -> void:
	var cr := bot.held() as CrateItem
	if cr == null:
		return
	if cr.is_perishable() and cr.count > 0:
		await _swap_into_cold(bot, cr)
		if bot.held() != cr:
			return
	for k in 2:
		var f := storage_for(cr, bot)
		if f == null:
			break
		claim(f, bot)
		await bot.grab(f)
		release(f, bot)
		if bot.held() != cr:
			break
		if cr.count > 0 and cr.is_perishable():
			# What didn't fit in the old crate: another cold spot, or a swap.
			await _swap_into_cold(bot, cr)
			if bot.held() != cr:
				return
			continue
		if cr.count > 0:
			break
	if bot.held() == cr and cr.count <= 0:
		await dump_held(bot)
		return
	if bot.held() == cr and _free_counters() > 3:
		# No shelf in reach: a spare worktop in the kitchen will do.
		var c := bot.free_counter(bot.p.global_position, true)
		if c and String(w.grid.room_at(c.cell).get("id", "")) == "kitchen":
			await bot.grab(c, "Put down")
		if c:
			release(c, bot)
	if bot.held() == cr:
		# Nowhere to keep it: back on the dock, where it is out of the way.
		await _to_dock(bot)


## Food that spoils fast and no fridge free: the fridge's slowest-spoiling
## crate comes out to a shelf (set this one down a moment to do it).
func _swap_into_cold(bot: PlaytestBot, cr: CrateItem) -> void:
	var have_cold := false
	var victim: Fixture = null
	var worst := keeps_for(cr) * 1.5
	for f in fixtures():
		if f.def.category != "storage" or claimed_by_other(f, bot) or f.primary_slot() == null or not f.primary_slot().is_cold():
			continue
		var other := f.primary_slot().item as CrateItem
		if other == null:
			have_cold = true
			continue
		if other.content_id == cr.content_id and other.can_receive(cr):
			return
		if keeps_for(other) > worst:
			worst = keeps_for(other)
			victim = f
	if have_cold or victim == null:
		return
	var shelf: Fixture = null
	for f in fixtures():
		if f.def.category == "storage" and f.primary_slot() and f.primary_slot().item == null and not f.primary_slot().is_cold() and not claimed_by_other(f, bot):
			shelf = f
	claim(victim, bot)
	if not await bot.go_to(victim):
		release(victim, bot)
		return
	bot.stop()
	w.interaction._drop(bot.p)
	await bot.step()
	if await bot.grab(victim, "Pick up"):
		if shelf:
			await bot.grab(shelf, "Put down")
		if bot.held():
			await _to_dock(bot)
	if bot.held() == null and is_instance_valid(cr) and cr.is_loose() and await bot.grab(cr, "Pick up"):
		await bot.grab(victim, "Put down")
	release(victim, bot)


func job_stock(bot: PlaytestBot, cr: CrateItem) -> void:
	if not is_instance_valid(cr) or not cr.is_loose():
		return
	if storage_for(cr, bot) == null and w.grid.is_inside(GameConst.world_to_cell(cr.global_position)):
		log_line("stock: nowhere for %s (null-bot says %s)" % [cr.display_name(), storage_for(cr, null)])
		return
	if await bot.grab(cr, "Pick up"):
		await stock_held(bot)


func refill(bot: PlaytestBot, m: Fixture) -> bool:
	var cb := m.get_component("CoffeeBrewer") as CoffeeBrewer
	if cb == null or cb.refill == &"":
		return false
	if bot.held():
		await bot.clear_hands()
	if not await take_supply(bot, cb.refill):
		return false
	return await bot.grab(m, "Load")


# -----------------------------------------------------------------------------
# Batches
# -----------------------------------------------------------------------------

## A station or counter holding a ready batch of `bid` with portions left.
func find_batch(bid: StringName) -> Fixture:
	for f in fixtures():
		var fz := f.get_component("IceCreamFreezer") as IceCreamFreezer
		if fz:
			var t := fz.tub()
			if t and t.def_id == bid and not t.spoiled and t.portions_left() > 0:
				return f
			continue
		var ms := station_of(f)
		if ms:
			var rb := ms.ready_batch()
			if rb and rb.def_id == bid:
				return f
			continue
		if f.def_id == &"counter" or f.def_id == &"pass_counter":
			var it: Item = f.primary_slot().item if f.primary_slot() else null
			if it is FoodItem and it.def_id == bid:
				var fi := it as FoodItem
				if fi.portions_left() > 0 and not fi.spoiled and not fi.needs_cutting() and (fi.def.cook_profile == null or (fi.stage() >= fi.def.cook_profile.perfect_stage and fi.quality() > 0.0)):
					return f
	return null


func ensure_batch(bot: PlaytestBot, bid: StringName, ctx: PlaytestDish) -> Fixture:
	var f := find_batch(bid)
	if f:
		return f
	var other = batch_maker.get(bid)
	if other != null and other != bot and is_instance_valid(other) and (other as PlaytestBot).alive():
		await bot.wait_until(func(): return find_batch(bid) != null or not batch_maker.has(bid), 60.0, "batch")
		f = find_batch(bid)
		if f:
			return f
	batch_maker[bid] = bot
	log_line("bot%d makes a batch of %s" % [bot.idx, bid])
	f = await _make_batch(bot, bid, ctx)
	log_line("bot%d batch of %s -> %s" % [bot.idx, bid, f])
	if batch_maker.get(bid) == bot:
		batch_maker.erase(bid)
	return f


func _make_batch(bot: PlaytestBot, bid: StringName, ctx: PlaytestDish) -> Fixture:
	var d := Content.item(bid)
	if d == null:
		return null
	if bot.held():
		await bot.clear_hands()
	if d.has_tag("tub"):
		var fz: Fixture = await wait_free(bot, "freezer", func(): return _free_freezer(bot), 30.0)
		if fz == null:
			return null
		var ic := fz.get_component("IceCreamFreezer") as IceCreamFreezer
		if ic.tub() and (ic.tub().spoiled or ic.tub().portions_left() <= 0):
			await bot.grab(fz, "Throw")
		if ic.tub() == null and await take_supply(bot, bid):
			await bot.grab(fz, "Load")
		release(fz, bot)
		return find_batch(bid)
	if d.made_at != &"":
		var st: Fixture = await wait_free(bot, String(d.made_at), func(): return _free_menu_station(d.made_at, bot), 40.0)
		if st == null:
			log_line("batch %s: no free %s" % [bid, d.made_at])
			return null
		var ms := station_of(st)
		if ms.batch() and ruined(ms.batch()):
			await bot.grab(st, "Tip")
		var left := d.made_of.duplicate()
		for x in ms.added:
			left.erase(x)
		for x in left:
			if not await ctx.obtain(x):
				log_line("batch %s: couldn't get %s" % [bid, x])
				release(st, bot)
				return null
			if not await bot.grab(st, "Add"):
				log_line("batch %s: %s won't go in (%s)" % [bid, x, bot.query(st, GameConst.Verb.GRAB)])
				release(st, bot)
				return null
		if st.get_component("Blender") or st.get_component("Shaker"):
			await bot.use(st, "", 8.0, func(): return ms.batch() != null)
		await bot.wait_until(func(): return ms.ready_batch() != null or (ms.batch() and ruined(ms.batch())), 40.0, String(st.def_id))
		log_line("batch %s at %s: batch %s ready %s added %s left %s" % [bid, st.def_id, ms.batch().display_name() if ms.batch() else "none", ms.ready_batch(), ms.added, left])
		release(st, bot)
		return find_batch(bid)
	var ok := false
	if not d.mixed_from.is_empty():
		ok = await ctx.mix(bid, 0)
	elif PlaytestCook.shell_for(bid) != &"":
		ok = await ctx.fill_shell(bid, PlaytestCook.shell_for(bid), 0)
	if not ok:
		return null
	if d.cook_profile:
		var oven: Fixture = await wait_free(bot, String(d.cook_profile.heat), func(): return free_heat(d.cook_profile.heat, bot), 40.0)
		if oven == null:
			await bot.clear_hands()
			return null
		var tray := bot.held() as FoodItem
		if not await bot.grab(oven):
			release(oven, bot)
			return null
		await bot.wait_until(func(): return not is_instance_valid(tray) or tray.stage() >= tray.def.cook_profile.perfect_stage, 40.0, String(oven.def_id))
		await bot.grab(oven, "Pick up")
		release(oven, bot)
		if bot.held() != tray:
			return null
	if d.cut_work > 0.0:
		var stand: Fixture = await wait_free(bot, "stand", func(): return _free_stand(bot), 40.0)
		if stand == null:
			await bot.clear_hands()
			return null
		var ds := stand.get_component("DessertStand") as DessertStand
		if await bot.grab(stand, "Put it on"):
			await bot.use(stand, "Cut", 8.0, func(): return ds.cake() == null or not ds.cake().needs_cutting())
		release(stand, bot)
		return find_batch(bid)
	var spot := await bot.park()
	if spot:
		release(spot, bot)
	return find_batch(bid)


func _free_freezer(bot: Node) -> Fixture:
	for f in with_comp("IceCreamFreezer"):
		if claimed_by_other(f, bot):
			continue
		var t := (f.get_component("IceCreamFreezer") as IceCreamFreezer).tub()
		if t == null or t.spoiled or t.portions_left() <= 0:
			return f
	return null


func _free_menu_station(kind: StringName, bot: Node) -> Fixture:
	var cands := []
	for f in fixtures():
		var ms := station_of(f)
		if ms == null:
			continue
		if ms.kind != kind or claimed_by_other(f, bot) or not f.is_working():
			continue
		var b := ms.batch()
		if b == null or ruined(b):
			cands.push_back(f)
	return nearest(cands, bot.p.global_position) as Fixture


func _free_stand(bot: Node) -> Fixture:
	for f in with_comp("DessertStand"):
		var ds := f.get_component("DessertStand") as DessertStand
		if not claimed_by_other(f, bot) and ds.cake() == null:
			return f
	return null


## A portion of the batch at `src`: onto the dish in hand, or (no dish) into
## the hands (a scoop to coat).
func take_portion(bot: PlaytestBot, src: Fixture, d: DishItem) -> bool:
	if d == null:
		if bot.held():
			await bot.clear_hands()
		await bot.use(src, "", 4.0, func(): return bot.held() != null)
		return bot.held() != null
	var before := d.contents.size()
	var grew := func(): return is_instance_valid(d) and d.contents.size() > before
	var q := bot.query(src, GameConst.Verb.GRAB)
	await bot.go_to(src)
	q = bot.query(src, GameConst.Verb.GRAB)
	var lbl := String(q.get("label", ""))
	if not q.is_empty() and not q.get("blocked", false) and not lbl.begins_with("Put") and not lbl.begins_with("Pick"):
		await bot.grab(src)
		if grew.call():
			return true
	await bot.use(src, "", 4.0, grew)
	return grew.call()


# -----------------------------------------------------------------------------
# Front of house
# -----------------------------------------------------------------------------

func job_order(bot: PlaytestBot, g: CustomerGroup) -> void:
	if not is_instance_valid(g) or not g.can_take_order() or g.tables.is_empty():
		return
	var t: Fixture = g.tables[0]
	if await bot.use(t, "Take order"):
		# Reading what they want.
		await bot.wait_s(bot.jitter(float(bot.skill["read"])))


func job_dish(bot: PlaytestBot, o: Dictionary) -> void:
	if not order_open(o):
		return
	await bot.clear_hands()
	await bot.wait_s(bot.jitter(float(bot.skill["read"]) * 0.5))
	var dj := PlaytestDish.new(bot, o)
	var ok := await dj.make_and_serve()
	if ok:
		served_orders += 1


## A finished dish waiting on a counter for a guest who can take it now.
func _serve_job(bot: Node) -> Dictionary:
	for f in counters():
		if claims.has(f):
			continue
		var it: Item = f.primary_slot().item if f.primary_slot() else null
		if it is DishItem and Serving.is_finished(it) and _taker(it as DishItem) != null:
			return {"t": "serve", "f": f, "pr": 1.3}
	return {}


## The table of a guest who can take `d` right now (a free place in front
## of them), or null.
func _taker(d: DishItem) -> Fixture:
	for e in Serving.wanters(w, d):
		var m := e["m"] as Customer
		if m and m.group and m.seat_table and m.group.find_member_for(d, m.seat_table) == m:
			return m.seat_table
	return null


func job_serve(bot: PlaytestBot, f: Fixture) -> void:
	await bot.clear_hands()
	if await bot.grab(f, "Pick up"):
		if not await serve_held(bot):
			await _park_dish(bot)


## The dish in hand to the guest who ordered it (or anyone waiting for it).
## If they have no room for it yet (a third dish for one guest), it waits on
## a counter for later and this returns false.
func serve_held(bot: PlaytestBot, o: Dictionary = {}) -> bool:
	var d := bot.held() as DishItem
	if d == null:
		return false
	for attempt in 3:
		var table: Fixture = null
		if not o.is_empty() and order_open(o) and is_instance_valid(o.get("member")):
			table = (o["member"] as Customer).seat_table
		if table == null:
			var ws := Serving.wanters(w, d)
			ws.sort_custom(func(a, b2): return (1 if a["exact"] else 0) > (1 if b2["exact"] else 0))
			for e in ws:
				var m := e["m"] as Customer
				if m and m.seat_table:
					table = m.seat_table
					break
		if table == null:
			break
		if await bot.grab(table, "Serve"):
			if bot.held() != d:
				return true
		elif String(bot.query(table, GameConst.Verb.GRAB).get("label", "")).begins_with("Nobody"):
			no_room += 1
			break
		o = {}
	if bot.held() == d and Serving.wanters(w, d).size() > 0:
		await _park_dish(bot)
	return false


## Perishable crates that went off outside the cold today.
var spoiled_warm := 0
var _seen_spoiled := {}


func count_spoiled() -> void:
	for it in w.items_in_world():
		if it is CrateItem and it.spoiled and (it as CrateItem).is_perishable() and not _seen_spoiled.has(it.get_instance_id()):
			_seen_spoiled[it.get_instance_id()] = true
			spoiled_warm += 1


## Counts dishes a guest had ordered but had no place in front of them for.
var no_room := 0


func _park_dish(bot: PlaytestBot) -> void:
	var best: Fixture = null
	for f in counters():
		if f.def_id == &"pass_counter" and f.primary_slot().item == null and not claims.has(f):
			best = f
	if best and await bot.grab(best, "Put down"):
		return
	var spot := await bot.park()
	if spot:
		release(spot, bot)


func _dirty_table(bot: Node) -> Fixture:
	var cands := []
	for f in with_comp("SeatingTable"):
		var st := f.get_component("SeatingTable") as SeatingTable
		if claimed_by_other(f, bot) or not st.has_dirty_dishes():
			continue
		var g := st.group()
		if g == null or g.is_leaving() or g.state == CustomerGroup.State.EATING or g.meal_round == 2:
			cands.push_back(f)
	return nearest(cands, bot.p.global_position) as Fixture


func job_clear(bot: PlaytestBot) -> void:
	await bot.clear_hands()
	for k in 3:
		var t := _dirty_table(bot)
		if t == null:
			break
		var pile := bot.held() as DishItem
		if pile and pile.count() >= DishItem.SAFE_STACK:
			break
		claim(t, bot)
		await bot.grab(t, "Clear")
		release(t, bot)
	if bot.held():
		await put_dirty_away(bot)


func put_dirty_away(bot: PlaytestBot) -> void:
	var d := bot.held() as DishItem
	if d == null or not d.dirty:
		return
	for f in with_comp("Dishwasher"):
		if await bot.grab(f, "Load"):
			if bot.held() == null:
				return
	var s := sink()
	if s == null:
		return
	if not await bot.grab(s, "Put in sink"):
		# Full: wash some, then try again.
		var park: Fixture = await bot.park()
		await wash_now(bot, "")
		if park:
			await bot.grab(park, "Pick up")
			release(park, bot)
			await bot.grab(s, "Put in sink")


func put_clean_away(bot: PlaytestBot) -> void:
	var d := bot.held() as DishItem
	if d == null or d.dirty or not d.contents.is_empty():
		return
	for kind in ["plate", "mug"]:
		var rk := rack(kind)
		if rk and bot.held() and ((kind == "plate" and (bot.held() as DishItem).plates > 0) or (kind == "mug" and (bot.held() as DishItem).mugs > 0)):
			await bot.grab(rk, "Put")


## Washes what is in the sink (clearing tables into it first if it is empty
## and `kind` is short), and puts the clean dishes away.
func wash_now(bot: PlaytestBot, kind: String) -> void:
	var s := sink()
	if s == null:
		return
	if claimed_by_other(s, bot):
		await bot.wait_until(func(): return not claimed_by_other(s, bot), 20.0, "queue:sink")
	var sk := s.get_component("Sink") as Sink
	if bot.held():
		await bot.clear_hands()
	if sk.dirty_total() == 0 and sk.clean_total() == 0:
		await job_clear(bot)
	claim(s, bot)
	if sk.dirty_total() > 0:
		await bot.use(s, "Wash", 30.0, func(): return sk.dirty_total() == 0)
	if sk.clean_total() > 0:
		await bot.grab(s, "Take clean")
	release(s, bot)
	if bot.held():
		await put_clean_away(bot)
		if bot.held():
			await bot.park()


func job_fire(bot: PlaytestBot, f: Fixture) -> void:
	var fl := f.get_component("Flammable") as Flammable
	if bot.held() and not (bot.held() is ToolItem and bot.held().def_id == &"extinguisher"):
		await bot.clear_hands()
	if bot.held() == null:
		var stand := _tool_stand(&"extinguisher")
		if stand == null or not await bot.grab(stand, "Pick up"):
			return
	await bot.go_to(f)
	bot.face(f)
	var t := 0.0
	var to := f.global_position - bot.p.global_position
	to.y = 0
	log_line("bot%d fire: holding %s, %.2f m, facing %.2f" % [bot.idx, bot.held().display_name() if bot.held() else "nothing", to.length(), bot.p.facing_dir().dot(to.normalized())])
	while bot.alive() and fl.burning and t < 20.0:
		bot.face(f)
		bot.p.set_input(Vector2.ZERO, false, true, false, false)
		await bot.step()
		t += bot.dt()
	bot.stop()
	# What caught fire comes off the heat at once, or it lights again: the
	# extinguisher goes down for a moment.
	var burnt_food := false
	if is_instance_valid(f) and not fl.burning:
		for sl in f.slots:
			if sl.item is FoodItem and ruined(sl.item as FoodItem):
				burnt_food = true
	if burnt_food:
		var ext := bot.held()
		w.interaction._drop(bot.p)
		await bot.step()
		if await bot.grab(f, "Pick up"):
			bot.burnt += 1
			await bot.bin_held()
		if is_instance_valid(ext) and (ext as Item).is_loose() and bot.held() == null:
			await bot.grab(ext as Item, "Pick up")
	await return_tool(bot)


func _tool_stand(tool: StringName) -> Fixture:
	for f in with_comp("ToolRack"):
		var s: ItemSlot = f.primary_slot()
		if s and s.item is ToolItem and s.item.def_id == tool:
			return f
	return null


func return_tool(bot: PlaytestBot) -> void:
	var tool := bot.held() as ToolItem
	if tool == null:
		return
	for f in with_comp("ToolRack"):
		var s: ItemSlot = f.primary_slot()
		if s and s.item == null and s.can_hold(tool):
			if await bot.grab(f, "Put down"):
				return
	await bot.park()


func job_mop(bot: PlaytestBot, m: Node3D) -> void:
	if not is_instance_valid(m):
		return
	await bot.clear_hands()
	var stand := _tool_stand(&"mop")
	if stand == null or not await bot.grab(stand, "Pick up"):
		return
	for k in 4:
		if not is_instance_valid(m):
			var more := get_tree().get_nodes_in_group(&"messes")
			if more.is_empty():
				break
			m = nearest(more, bot.p.global_position)
			if m == null or m.global_position.distance_to(bot.p.global_position) > 6.0:
				break
		await bot.go_to(m)
		var t := 0.0
		while bot.alive() and is_instance_valid(m) and t < 8.0:
			bot.face(m)
			bot.p.set_input(Vector2.ZERO, false, true, false, false)
			await bot.step()
			t += bot.dt()
		bot.stop()
	await return_tool(bot)


func job_trash(bot: PlaytestBot, f: Fixture) -> void:
	await bot.clear_hands()
	if await bot.grab(f, "Take out"):
		await dump_trash(bot)


## Into the dumpster, whatever it is (a crate there's no room for).
func dump_held(bot: PlaytestBot) -> void:
	for f in with_comp("TrashBin"):
		if (f.get_component("TrashBin") as TrashBin).outdoor_dumpster:
			if await bot.grab(f):
				return


func dump_trash(bot: PlaytestBot) -> void:
	for f in with_comp("TrashBin"):
		if (f.get_component("TrashBin") as TrashBin).outdoor_dumpster:
			if await bot.grab(f):
				return
	await bot.park()


func job_stir(bot: PlaytestBot, f: Fixture) -> void:
	var sp := f.get_component("SimmerPot") as SimmerPot
	if bot.held():
		var spot := await bot.park()
		await _stir(bot, f, sp)
		if spot:
			await bot.grab(spot, "Pick up")
			release(spot, bot)
		return
	await _stir(bot, f, sp)


func _stir(bot: PlaytestBot, f: Fixture, sp: SimmerPot) -> void:
	await bot.use(f, "Stir", 4.0, func():
		var bb := sp.batch()
		if bb == null or bb.def.cook_profile == null:
			return true
		var pr := bb.def.cook_profile
		return bb.cook < pr.stage_ends[pr.perfect_stage - 1] + 0.25)


## Food left on the heat with nobody minding it: off onto a counter (or into
## the bin, if it burnt).
## Food done (or past it) on the heat that no dish is waiting for: a
## cooker, a toaster that popped, a waffle iron, a pasta basket.
func leftover(f: Fixture) -> bool:
	var ck := cooker_of(f)
	if ck and ck.cooking_item():
		var it := ck.cooking_item()
		return it.stage() >= it.def.cook_profile.perfect_stage
	var tc := f.get_component("Toaster") as Toaster
	if tc:
		return not tc.down and not tc._loaded().is_empty()
	var wi := f.get_component("WaffleIron") as WaffleIron
	if wi:
		return wi.waffle() != null and (wi.flipped or wi.waffle().stage() >= 1)
	var pp := f.get_component("PastaPot") as PastaPot
	if pp:
		for s in pp._slots():
			var n := s.item as FoodItem
			if n and n.stage() >= n.def.cook_profile.perfect_stage:
				return true
	return false


func job_unheat(bot: PlaytestBot, f: Fixture) -> void:
	await bot.clear_hands()
	if not leftover(f):
		return
	var wi := f.get_component("WaffleIron") as WaffleIron
	if wi and not wi.flipped:
		await bot.use(f, "Flip")
		return
	var pp := f.get_component("PastaPot") as PastaPot
	if pp and pp.drained.is_empty():
		await bot.use(f, "Lift", 3.0, func(): return not pp.drained.is_empty())
	if not await bot.grab(f) or bot.held() == null:
		return
	if bot.held() is FoodItem and ruined(bot.held() as FoodItem):
		bot.burnt += 1
		await bot.bin_held()
		return
	var spot := await bot.park()
	if spot:
		release(spot, bot)


## Storage kept usable: empty crates off the shelves to the dock (the driver
## takes them back), spoiled crates to the dumpster, and food that spoils
## into the cold when a fridge holds something that doesn't.
func _tidy_job(bot: Node, service: bool) -> Dictionary:
	var pr := 1.3 if not service else 2.6
	for f in fixtures():
		if f.def.category != "storage" or claims.has(f):
			continue
		var cr := f.primary_slot().item as CrateItem if f.primary_slot() else null
		if cr == null:
			continue
		if cr.count <= 0 or cr.spoiled:
			return {"t": "tidy", "f": f, "what": "out", "pr": pr}
		if f.primary_slot().is_cold():
			for it in w.items_in_world():
				if it is CrateItem and (it as CrateItem).is_perishable() and (it as CrateItem).count > 0 and not it.spoiled and not it.is_cold() and keeps_for(it as CrateItem) * 1.5 < keeps_for(cr):
					return {"t": "tidy", "f": f, "what": "swap", "pr": pr + 0.3}
	# Food that spoils, sitting warm (on a shelf or the floor) while a fridge is free.
	var free_cold := false
	for f in fixtures():
		if f.def.category == "storage" and f.primary_slot() and f.primary_slot().item == null and f.primary_slot().is_cold() and not claims.has(f):
			free_cold = true
	if free_cold:
		for it in w.items_in_world():
			if it is CrateItem and (it as CrateItem).is_perishable() and (it as CrateItem).count > 0 and not it.spoiled and not it.is_cold() and not claims.has(it):
				var holder = it.holder()
				if it.is_loose() and _reachable_item(it):
					return {"t": "tidy", "f": it, "what": "chill", "pr": pr + 0.1}
				if holder is Fixture and (holder as Fixture).def.category == "storage" and not claims.has(holder):
					return {"t": "tidy", "f": holder, "what": "chill", "pr": pr + 0.1}
	for it in w.loose_items():
		if it is CrateItem and (it.spoiled or ((it as CrateItem).count <= 0 and not w.grid.delivery_zone.has(GameConst.world_to_cell(it.global_position)))) and not claims.has(it):
			return {"t": "tidy", "f": it, "what": "loose", "pr": pr + 0.4}
	return {}


func job_tidy(bot: PlaytestBot, j: Dictionary) -> void:
	await bot.clear_hands()
	var t: Node3D = j["f"]
	if not await bot.grab(t, "Pick up"):
		return
	var cr := bot.held() as CrateItem
	if cr == null:
		return
	if cr.spoiled:
		for f in with_comp("TrashBin"):
			if (f.get_component("TrashBin") as TrashBin).outdoor_dumpster and await bot.grab(f):
				return
	if j.get("what", "") == "chill":
		await stock_held(bot)
		return
	if cr.count <= 0:
		for f in with_comp("TrashBin"):
			if (f.get_component("TrashBin") as TrashBin).outdoor_dumpster and await bot.grab(f):
				return
		await _to_dock(bot)
		return
	# A crate that keeps, moved out of the fridge for one that doesn't.
	var shelf: Fixture = null
	for f in fixtures():
		if f.def.category == "storage" and f.primary_slot() and f.primary_slot().item == null and not f.primary_slot().is_cold() and not claims.has(f):
			shelf = f
	if shelf and await bot.grab(shelf, "Put down"):
		return
	await _to_dock(bot)


## Sets what is in hand down on a free cell of the loading dock (the
## driver collects empty crates there); never in a walkway.
func _to_dock(bot: PlaytestBot) -> void:
	var zone := w.grid.delivery_zone
	var best := Vector2i(-9999, 0)
	var bd := INF
	for c in zone:
		if not w.grid.walkable(c) or bot._heavy_at(c, null):
			continue
		var d := GameConst.cell_center(c).distance_to(bot.p.global_position)
		if d < bd:
			bd = d
			best = c
	if best.x <= -9999:
		# A full dock: into the dumpster rather than in somebody's way.
		await dump_held(bot)
		if bot.held():
			await bot.park()
		return
	# Stand next to the free dock cell, facing it, and set it down there.
	var stand := Vector2i(-9999, 0)
	for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		var n: Vector2i = best + d
		if w.grid.walkable(n) and not bot._heavy_at(n, null) and not w.grid.wall_between(best, n):
			stand = n
			break
	if stand.x <= -9999:
		await dump_held(bot)
		return
	var path := bot.plan_path(stand, null)
	if not path.is_empty():
		await bot._follow(path, bot.p)
	bot.stop()
	await bot.step()
	var to := GameConst.cell_center(best) - bot.p.global_position
	to.y = 0
	if to.length() > 0.01:
		bot.p.facing = to.normalized()
	w.interaction._drop(bot.p)
	await bot.step()


## Out of something mid-service on Main Street: a rush order (once a minute
## per ingredient), as a person would phone the supplier.
var _rushed := {}


func rush_for(id: StringName) -> void:
	if w.day.phase != GameConst.Phase.SERVICE or w.location.supply_mode != "truck":
		return
	var raws: Array[StringName] = []
	PlaytestCook._collect(id, raws, 0)
	for x in raws:
		if stock_units(x) > 0 or _rush_pending(x) or clock - float(_rushed.get(x, -999.0)) < 60.0:
			continue
		var sp := Content.supply_for_item(x)
		if sp and w.economy.can_afford(w.deliveries.rush_price(sp)) and w.deliveries.rush_order(sp.id, 1):
			_rushed[x] = clock
			rush_orders += 1
			log_line("rush order %s" % x)


## Burnt or spoiled food lying on counters: in the bin.
func _bin_job(bot: Node) -> Dictionary:
	for f in counters():
		if claims.has(f):
			continue
		var it: Item = f.primary_slot().item if f.primary_slot() else null
		if it is FoodItem and ruined(it as FoodItem):
			return {"t": "bin", "f": f, "pr": 3.4}
		if it is DishItem and not (it as DishItem).contents.is_empty() and Serving.wanters(w, it as DishItem).is_empty() and RecipeManager.dish_quality(it as DishItem) <= 0.0:
			return {"t": "bin", "f": f, "pr": 3.4}
	return {}


func job_bin(bot: PlaytestBot, f: Fixture) -> void:
	await bot.clear_hands()
	if await bot.grab(f, "Pick up"):
		await bot.bin_held()


# -----------------------------------------------------------------------------
# Prep ahead
# -----------------------------------------------------------------------------

## Chopped extras kept ready, a few at a time (they spoil and are thrown out
## at night, so not too many).
func _prep_job(bot: PlaytestBot, service: bool) -> Dictionary:
	if bot.skill_name == "novice" and service:
		return {}
	var want := {}
	for r in RecipeManager.menu_recipes():
		if r.is_dessert():
			continue
		for c in r.required + r.optional:
			var rt := PlaytestCook.raw(c)
			if String(rt.get("k", "")) == "chop" and String(PlaytestCook.how(c).get("k", "")) == "hand":
				want[c] = true
	for c in want:
		var have := 0
		for f in counters():
			var it: Item = f.primary_slot().item if f.primary_slot() else null
			if it is FoodItem and it.def_id == c and not it.spoiled:
				have += 1
		var spare := PREP_SPARES if not service else 1
		if have < spare and _free_counters() > 2 and not claims.has(StringName("prep:" + String(c))):
			return {"t": "prep", "id": c, "pr": 4.5 if service else 2.0}
	return {}


func _free_counters() -> int:
	var n := 0
	for f in counters():
		if f.primary_slot() and f.primary_slot().item == null and not claims.has(f):
			n += 1
	return n


func job_prep(bot: PlaytestBot, j: Dictionary) -> void:
	var key := StringName("prep:" + String(j["id"]))
	claims[key] = bot
	var ctx := PlaytestDish.new(bot, {"recipe": ""})
	if await ctx.obtain(StringName(j["id"])):
		var spot := await bot.park()
		if spot:
			release(spot, bot)
	claims.erase(key)


# -----------------------------------------------------------------------------
# Places: the train's markets, the station's planters
# -----------------------------------------------------------------------------

## The crew's shopping list for the train's depot market: crates it plans to
## have for the day (see PlaytestBuyer.plan_supplies).
var market_list := {}


func _market_job(bot: Node) -> Dictionary:
	if market_list.is_empty() or with_comp("MarketStall").is_empty():
		return {}
	for id in market_list:
		if int(market_list[id]) <= 0:
			continue
		if claims.has(StringName("market:" + String(id))):
			continue
		if _stall_for(StringName(id)) == null:
			continue
		var pr := 1.0 if w.day.phase == GameConst.Phase.MORNING else 2.6
		return {"t": "market", "id": id, "pr": pr}
	return {}


func job_market(bot: PlaytestBot, j: Dictionary) -> void:
	var id := StringName(j["id"])
	var key := StringName("market:" + String(id))
	claims[key] = bot
	await bot.clear_hands()
	if await _market_buy(bot, id):
		market_list[id] = int(market_list.get(id, 0)) - 1
	else:
		market_list[id] = 0
	claims.erase(key)


## Planters grow what the menu needs most that can grow; set each one once.
var plant_plan := {}         ## Fixture -> crop


func _plant_job(bot: Node) -> Dictionary:
	for f in plant_plan:
		if not is_instance_valid(f) or claims.has(f):
			continue
		var g := (f as Fixture).get_component("Grower") as Grower
		if g and g.crop != plant_plan[f] and g.crops().has(plant_plan[f]):
			return {"t": "plant", "f": f, "crop": plant_plan[f], "pr": 1.2}
	return {}


func job_plant(bot: PlaytestBot, f: Fixture, crop: StringName) -> void:
	var g := f.get_component("Grower") as Grower
	await bot.clear_hands()
	var n := 0
	while g.crop != crop and n < 12:
		if not await bot.use(f, "Grow"):
			break
		n += 1
