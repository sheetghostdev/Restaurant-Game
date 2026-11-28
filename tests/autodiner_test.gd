extends Node
## Headless proof that a restaurant can run itself (package X1): the whole
## chain from crates to the table and the plates back, with nobody touching
## anything once the layout is built and the doors open.
##   * Main Street diner: guests order on pads, a ticket assembler builds
##     exactly the ordered burgers from crates through valves, the grill and
##     the auto-choppers, plates from a dispenser, a dining belt carries them
##     out, guests take theirs, eat and pay, the busser clears to a dish drop,
##     the dishwasher sends clean plates back to the dispenser. A whole
##     service, real guests walking in.
##   * The same on the train (coffee shop) and the station (bar).
##   * A partly automated kitchen: machines cook, the waiter carries from a
##     heated pass, a player takes the orders.
##   * A dessert round through pads and the belt.
##   * The two known gaps, and throughput numbers.
## Positions come from the live layout (tests/autodiner_layout.gd). The host
## simulation is stepped by hand (sim()), seeded.
## Run: tools/dev/gd.sh test autodiner_test   (--only=<name> runs just those)

const TU := preload("res://tests/test_util.gd")
const AD := preload("res://tests/autodiner_layout.gd")

var failures := 0
var checks := 0
var main: Node
var w: GameWorld
var p: PlayerCharacter
var place_id := ""
var _log: Array[String] = []
var _only := ""
## --seed=N shifts every seed (to try the same runs with other guests).
var _seed := 0
## Throughput results, printed at the end for docs/dev/MACHINES.md.
var _numbers: Array[String] = []


func _ready() -> void:
	Saves.active_slot = "autodiner_test"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--only="):
			_only = a.substr(7)
		if a.begins_with("--seed="):
			_seed = int(a.substr(7))
	Saves.delete()
	Engine.time_scale = 1.0
	main = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await get_tree().process_frame
	var tests := [t_diner_service, t_gaps, t_many_tickets, t_partial, t_dessert, t_train, t_station, t_throughput, t_shapes, t_lamps_late]
	for t in tests:
		if _only == "" or String(t.get_method()).contains(_only):
			await t.call()
	print("")
	for n in _numbers:
		print("NUMBERS ", n)
	print("==== %d checks, %d failures ====" % [checks, failures])
	for l in _log:
		print(l)
	Saves.delete()
	Engine.time_scale = 1.0
	get_tree().quit(1 if failures > 0 else 0)


# -----------------------------------------------------------------------------
# Helpers
# -----------------------------------------------------------------------------

func check(cond: bool, msg: String) -> void:
	checks += 1
	if cond:
		print("  ok   ", msg)
	else:
		failures += 1
		print("  FAIL ", msg)
		_log.push_back("FAIL: [%s] %s" % [place_id, msg])


func wait(sec: float) -> void:
	await get_tree().create_timer(sec).timeout


func start_place(loc: String, fmt: String, menu: Array) -> void:
	place_id = "%s/%s" % [loc, fmt]
	print("[%s]" % place_id)
	seed(7071 + _seed)
	main.start_offline(false, {"location": loc, "format": fmt})
	await wait(0.8)
	w = GameWorld.current
	p = w.players()[0]
	w.day.auto_open = false
	w.economy.money = 100000.0
	AD.unlock_all(w)
	for id in menu:
		w.orders.learn(StringName(id))
		w.orders.set_on_menu(StringName(id), true)
	var arr: Array[StringName] = []
	for id in menu:
		arr.push_back(StringName(id))
	RecipeManager.menu = arr
	manual()
	park_player()


## The player stands on the delivery dock and touches nothing.
func park_player() -> void:
	var c: Vector2i = w.grid.delivery_zone[0] if not w.grid.delivery_zone.is_empty() else Vector2i(-3, -3)
	p.global_position = GameConst.cell_center(c)
	p.velocity = Vector3.ZERO
	if p.held():
		w.despawn(p.held())


## Opens the doors with nobody in the schedule: the test sends the guests.
func open_service() -> void:
	w.debug_command("start_service", [])
	w.customers.schedule.clear()
	w.customers.clear_all()


## The test runs the host's simulation itself (sim()).
func manual() -> void:
	w.set_physics_process(false)
	w.machines.set_physics_process(false)
	w.customers.set_physics_process(false)
	w.day.set_physics_process(false)
	w.disasters.set_physics_process(false)
	if w.theme_node:
		w.theme_node.set_physics_process(false)
		w.theme_node.set_process(false)


func _step(dt: float) -> void:
	for e in w.entities.values():
		if is_instance_valid(e) and e.is_inside_tree() and not e.is_queued_for_deletion():
			e.server_tick(dt)
	w.machines.tick(dt)
	w.customers._physics_process(dt)
	if w.day.phase == GameConst.Phase.SERVICE:
		w.day._physics_process(dt)
	else:
		w.day.elapsed += dt


func sim(sec: float, dt := 1.0 / 30.0) -> void:
	for i in int(round(sec / dt)):
		_step(dt)


func sim_until(cond: Callable, limit: float, dt := 1.0 / 30.0) -> float:
	var t := 0.0
	while t < limit:
		if cond.call():
			return t
		_step(dt)
		t += dt
	return t if cond.call() else -1.0


func mach(f: Fixture) -> Machine:
	for c in f.components:
		if c is Machine:
			return c
	return null


func hire(id: StringName, at: Vector3) -> Worker:
	w.staff.hire(id)
	var ws := w.staff.workers()
	var wk: Worker = ws[ws.size() - 1]
	wk.global_position = at
	wk.path.clear()
	return wk


## Every plate and cup: loose, in hands, on tables and belts, in racks,
## dispensers, sinks, dishwashers and dish drops.
func dishware() -> int:
	var n := 0
	for e in w.entities.values():
		if is_instance_valid(e) and not e.is_queued_for_deletion() and e is DishItem:
			n += (e as DishItem).count()
	for f in w.grid.all_fixtures():
		for c in f.components:
			if c is DishRack:
				n += (c as DishRack).count
			elif c is DishDispenser:
				n += (c as DishDispenser).count
			elif c is Sink:
				n += (c as Sink).dirty_total() + (c as Sink).clean_total()
			elif c is Dishwasher:
				n += (c as Dishwasher).total()
			elif c is DishDrop:
				n += (c as DishDrop).total()
	return n


## Units of food anywhere: in crates, loose or on things, on clean dishes,
## and the scoops left in tubs. Drinks are left out (`DRINKS`): a bag of
## beans or a keg turns into many pours inside the machine.
func food_units() -> int:
	var n := 0
	for e in w.entities.values():
		if not is_instance_valid(e) or e.is_queued_for_deletion():
			continue
		if e is CrateItem:
			var cd := (e as CrateItem).content_def()
			if cd and not DRINKS.has(cd.id):
				n += (e as CrateItem).count * (cd.portions if cd.portions > 0 and cd.has_tag("tub") else 1)
		elif e is FoodItem:
			var fi := e as FoodItem
			if not DRINKS.has(fi.def_id):
				n += fi.portions_left() if fi.def.portions > 0 and fi.def.has_tag("tub") else 1
		elif e is DishItem and not (e as DishItem).dirty:
			for id in (e as DishItem).content_ids():
				if not DRINKS.has(id):
					n += 1
	return n


## What drink machines are filled with and pour.
const DRINKS := [&"coffee_beans", &"coffee", &"keg", &"beer", &"soda_syrup", &"soda", &"milk"]


## Watches the tickets: every one that appears, how it went, what it was.
class Ledger:
	var seen := {}        ## id -> {code, pad, member, group}
	var open_ids := {}
	var served := 0
	var served_units := 0
	var missed := 0
	var codes := {}       ## code -> count
	var wrong := 0

	func poll(w: GameWorld) -> void:
		var now := {}
		for o in w.orders.orders:
			var id := int(o["id"])
			now[id] = true
			if not seen.has(id):
				var code := MakingRules.code_of(o["recipe"], o.get("extras", []))
				var pad := false
				var m: Customer = o["member"]
				if is_instance_valid(m):
					for mo in m.orders:
						if mo["recipe"] == o["recipe"] and mo.get("pad", false):
							pad = true
				seen[id] = {"code": code, "pad": pad, "member": m, "round": int(o.get("round", 1))}
				codes[code] = int(codes.get(code, 0)) + 1
		for id in open_ids:
			if now.has(id):
				continue
			var e: Dictionary = seen[id]
			var m: Customer = e["member"]
			var ok := false
			if is_instance_valid(m):
				for mo in m.orders:
					if mo.get("served", false) and MakingRules.code_of(mo["recipe"], mo.get("extras", [])) == e["code"] and not mo.get("_counted", false):
						mo["_counted"] = true
						ok = true
						break
			if ok:
				served += 1
				for cid in MakingRules.needs(e["code"]):
					if not DRINKS.has(cid):
						served_units += 1
			else:
				missed += 1
		open_ids = now

	func pads() -> int:
		var n := 0
		for id in seen:
			if seen[id]["pad"]:
				n += 1
		return n


# -----------------------------------------------------------------------------
# Main Street: the self-running diner, a whole service
# -----------------------------------------------------------------------------

## Groups that walk in during the service: [seconds after opening, archetype, size].
const DINER_GUESTS := [
	[4.0, &"regular_folks", 2], [20.0, &"date", 2], [38.0, &"traveler", 1], [55.0, &"business", 2],
	[80.0, &"regular_folks", 3], [105.0, &"date", 2], [130.0, &"work_crew", 3], [160.0, &"regular", 1],
	[185.0, &"regular_folks", 2], [215.0, &"tourists", 3], [250.0, &"business", 2],
]


func t_diner_service() -> void:
	await start_place("main_street", "diner", [&"burger"])
	var built := AD.build_diner(w)
	check(not built.is_empty(), "the self-running diner fits the live Main Street plan")
	if built.is_empty():
		return
	print(AD.ascii(w, AD.picture_rect(w, built)))
	var parts: Dictionary = built["parts"]
	var walk := AD.walk_problems(w, parts)
	check(walk.is_empty(), "people can walk the kitchen: staff reach the dining room, the dish drop and every hopper %s" % [walk])
	# The busser walks in from the loading dock like any new hire.
	w.staff.hire(&"busser")
	open_service()
	var r := await run_service(built, DINER_GUESTS)
	check_service(r, "burgers")
	var mins := 0.0
	for gid in r["left"]:
		mins += (float(r["left"][gid]) - float(r["seated"].get(gid, r["left"][gid]))) / 60.0
	if not r["left"].is_empty():
		_visit = {"dishes": float(r["ledger"].seen.size()) / r["groups"].size(), "minutes": mins / r["left"].size()}
	check(r["ledger"].codes.size() >= 3, "guests asked for different burgers, with and without the extras: %s" % [r["ledger"].codes])
	_tables_clean(built["tables"])


## Runs a service with nobody touching anything: `guests` walk in off the
## street at their times ([seconds, archetype, size]); stops once the day is
## closing and everyone has gone, then lets the last plates come home.
## opts: "limit" (seconds), "player" (Callable(t) run each step: what a
## player does in a partly automated kitchen), "plates" (the dispenser role).
func run_service(built: Dictionary, guests: Array, opts := {}) -> Dictionary:
	var parts: Dictionary = built["parts"]
	seed(int(opts.get("seed", 7072)) + _seed)
	var disp := mach(parts[opts.get("plates", "dispenser")]) as DishDispenser
	var r := {
		"plates0": disp.count if disp else 0, "ware0": dishware(), "food0": food_units(), "money0": w.economy.money,
		"ledger": Ledger.new(), "groups": [], "seated": {}, "left": {}, "touched": false, "ware_bad": 0, "parts": parts, "disp": disp,
		"lamps": {},
	}
	var homes0 := {}
	for role in parts:
		var dd := mach(parts[role]) as DishDispenser
		if dd:
			homes0[role] = dd.count
	r["homes0"] = homes0
	var ledger: Ledger = r["ledger"]
	var player: Callable = opts.get("player", Callable())
	var next := 0
	var t := 0.0
	var dt := 1.0 / 30.0
	var log_t := 0.0
	var limit: float = opts.get("limit", 720.0)
	while t < limit:
		if next < guests.size() and t >= guests[next][0] and w.day.phase == GameConst.Phase.SERVICE:
			var e: Array = guests[next]
			var g := w.customers.spawn_group(Content.archetype(e[1]), true, Vector2i(-99999, 0), e[2])
			if g:
				r["groups"].push_back(g)
			next += 1
		_step(dt)
		t += dt
		for g in r["groups"]:
			var gid: int = (g as CustomerGroup).id
			if not r["seated"].has(gid) and (g as CustomerGroup).state >= CustomerGroup.State.BROWSING:
				r["seated"][gid] = t
			if not r["left"].has(gid) and (g as CustomerGroup).is_leaving():
				r["left"][gid] = t
		if player.is_valid():
			player.call(t)
		if opts.has("watch"):
			(opts["watch"] as Callable).call(t)
		var missed0 := ledger.missed
		ledger.poll(w)
		if ledger.missed > missed0 and missed0 == 0:
			print("    FIRST MISS at t=%.0f" % t)
			_dump(parts)
		if not player.is_valid() and p.held() != null:
			r["touched"] = true
		log_t += dt
		if fmod(t, 5.0) < dt:
			# How the lamps read across the line, every five seconds (A4).
			for role in parts:
				var lm := mach(parts[role])
				if lm and lm.lamp != Machine.Lamp.OFF:
					r["lamps"][lm.lamp] = int(r["lamps"].get(lm.lamp, 0)) + 1
		if log_t >= 30.0:
			log_t = 0.0
			print("    t=%.0f tickets=%d served=%d missed=%d%s" % [t, w.orders.orders.size(), ledger.served, ledger.missed, _lamps(parts) if opts.get("verbose", false) else ""])
			for wk in w.staff.workers():
				print("      staff %s at %s: %s" % [(wk as Worker).role, GameConst.world_to_cell((wk as Worker).global_position), (wk as Worker).status_text()])
			if dishware() != r["ware0"]:
				r["ware_bad"] += 1
		if w.day.phase == GameConst.Phase.CLOSING and w.customers.active_groups() == 0 and next >= guests.size():
			break
	# Let the last plates (and cups) come home.
	var homes := {}
	for role in parts:
		var dd := mach(parts[role]) as DishDispenser
		if dd:
			homes[dd] = int(r["homes0"][role])
	sim_until(func():
		for dd in homes:
			if home(dd as DishDispenser) != homes[dd]:
				return false
		return true, 120.0)
	ledger.poll(w)
	var walked := 0
	for g in r["groups"]:
		if g.upset:
			walked += 1
	r["walked"] = walked
	r["t"] = t
	print("    after %.0fs: %d groups, %d tickets, %d served, %d missed; %s" % [t, r["groups"].size(), ledger.seen.size(), ledger.served, ledger.missed, ledger.codes])
	return r


## The dishes a dispenser holds, plus an empty one waiting in the valve in
## front of it for a ticket (it is the dispenser's, held on purpose).
func home(dd: DishDispenser) -> int:
	var n := dd.count
	var f := w.grid.fixture_at(dd.fixture.front_cell())
	if f and f.get_component("OrderValve") and f.primary_slot().item is DishItem and (f.primary_slot().item as DishItem).contents.is_empty():
		n += (f.primary_slot().item as DishItem).count()
	return n


## The checks every self-running service must pass.
func check_service(r: Dictionary, what: String, pads := true) -> void:
	var ledger: Ledger = r["ledger"]
	var groups: Array = r["groups"]
	check(groups.size() >= 3, "%s: %d groups walked in off the street" % [what, groups.size()])
	if pads:
		check(ledger.seen.size() >= groups.size() and ledger.pads() == ledger.seen.size(), "%s: every order was placed on a pad (%d of %d)" % [what, ledger.pads(), ledger.seen.size()])
	check(ledger.seen.size() > 0 and ledger.served == ledger.seen.size() and ledger.missed == 0, "%s: every ticket was made and reached the guest who ordered it (%d of %d)" % [what, ledger.served, ledger.seen.size()])
	check(r["walked"] == 0, "%s: nobody walked out (%d did)" % [what, r["walked"]])
	check(int(w.day.stats.get("refused", 0)) == 0, "%s: no guest was given the wrong thing" % what)
	check(not r["touched"], "%s: no player touched anything" % what)
	check(w.economy.money > r["money0"], "%s: the day's money went up (%s -> %s)" % [what, GameConst.money(r["money0"]), GameConst.money(w.economy.money)])
	check(dishware() == r["ware0"] and r["ware_bad"] == 0, "%s: no dish made or lost, all service (%d / %d)" % [what, dishware(), r["ware0"]])
	var disp: DishDispenser = r["disp"]
	if disp:
		check(home(disp) == r["plates0"], "%s: every dish ended up clean and back in the dispenser (%d of %d)" % [what, home(disp), r["plates0"]])
	var food1 := food_units()
	check(food1 + ledger.served_units == r["food0"], "%s: no food made or lost: %d left + %d eaten = %d at the start" % [what, food1, ledger.served_units, r["food0"]])
	var red := _red(r["parts"])
	check(red.is_empty(), "%s: no machine ended the day on red %s" % [what, red])
	# A4: on a healthy line almost every lamp is calm (working or standing
	# by); amber is kept for a part that has waited longer than it should.
	var lit: Dictionary = r["lamps"]
	var n := 0
	for k in lit:
		n += int(lit[k])
	var share := func(l: int) -> float: return 100.0 * float(lit.get(l, 0)) / maxf(n, 1)
	var line := "%.0f%% working, %.0f%% standing by, %.0f%% amber, %.0f%% red" % [share.call(Machine.Lamp.GO), share.call(Machine.Lamp.IDLE), share.call(Machine.Lamp.WAIT), share.call(Machine.Lamp.STOP)]
	_numbers.push_back("lamps over the %s service: %s" % [what, line])
	check(n > 0 and share.call(Machine.Lamp.WAIT) <= 15.0 and share.call(Machine.Lamp.STOP) <= 5.0, "%s: the lamps read calm on a healthy line (%s)" % [what, line])


func _tables_clean(tables: Array) -> void:
	var dirty := 0
	for tf in tables:
		for s in (tf as Fixture).slots:
			if s.item:
				dirty += 1
	check(dirty == 0, "every table cleared (%d left)" % dirty)


## "role: lamp why" for every part on red.
func _red(parts: Dictionary) -> Array:
	var out := []
	for role in parts:
		var f: Fixture = parts[role]
		var m := mach(f)
		if m and m.lamp == Machine.Lamp.STOP:
			out.push_back("%s: %s" % [role, m.why])
	return out


## Everything on every part, for a failing run's log.
func _dump(parts: Dictionary) -> void:
	for role in parts:
		var f: Fixture = parts[role]
		var items := []
		for s in f.slots:
			if s.item:
				items.push_back(Automation.kind_key(s.item) if not (s.item is CrateItem) else "crate:%d" % (s.item as CrateItem).count)
		var m := mach(f)
		print("      %-16s %s %s" % [role, items, ("[%d] %s" % [m.lamp, m.status_text()]) if m else ""])
	print("      tickets: %s" % [MakingRules.open_orders(w).map(func(o): return o["code"])])


func _lamps(parts: Dictionary) -> String:
	var s := ""
	for role in ["ta", "scoop", "fudge_valve", "patty_valve", "patty_arm", "dispenser"]:
		var f: Fixture = parts.get(role)
		var m := mach(f) if f else null
		if m:
			s += "\n      %s[%s] %s" % [role, ["off", "go", "wait", "stop", "idle"][clampi(int(m.lamp), 0, 4)], m.status_text()]
	return s


# -----------------------------------------------------------------------------
# The two known gaps (reported by the making package)
# -----------------------------------------------------------------------------

var _ticket := 5000


func add_ticket(code: String) -> int:
	_ticket += 1
	var o := RecipeManager.parse_code(code)
	var ex: Array[StringName] = []
	for e in o["extras"]:
		ex.push_back(StringName(e))
	w.orders.orders.push_back({"id": _ticket, "group": null, "member": null, "recipe": o["recipe"], "extras": ex,
		"table": 1, "created": float(_ticket), "round": 1})
	return _ticket


func perfect(id: StringName) -> Item:
	var d := Content.item(id)
	var ck := 0.0
	if d.cook_profile:
		var pr := d.cook_profile
		ck = (pr.stage_ends[pr.perfect_stage - 1] + pr.stage_ends[pr.perfect_stage]) * 0.5
	return w.spawn_item(id, {"ck": ck})


## A bare block of kitchen floor to build test rigs on.
func rig_area(size: Vector2i) -> Rect2i:
	AD.clear_room(w, &"kitchen")
	return TU.free_block(w.grid, &"kitchen", size, 1)


func t_gaps() -> void:
	await start_place("main_street", "diner", [&"burger"])
	open_service()
	var area := rig_area(Vector2i(5, 6))
	check(area.size != Vector2i.ZERO, "room in the kitchen for the test rigs")
	if area.size == Vector2i.ZERO:
		return
	var o := area.position
	var S := 0
	var E := 1
	# --- Gap 1: the finished dish waits in the out spot. ---
	print("[gap 1: a finished dish nobody has taken]")
	var a := AD.place(w, &"assembler", o + Vector2i(2, 1), S)
	var am := mach(a) as Assembler
	am.set_job("burger")
	var disp := AD.place(w, &"plate_dispenser", o + Vector2i(1, 1), E)
	(mach(disp) as DishDispenser).count = 3
	var back := o + Vector2i(2, 0)
	for id in [&"bun", &"patty"]:
		Automation.try_insert(a, perfect(id), back)
	var t := sim_until(func(): return am.out_slot().item != null, 20.0)
	sim(0.2)
	check(t >= 0.0 and MakingRules.example_code(am.out_slot().item as DishItem) == "burger", "with nothing in front, the burger waits in its out spot (%.1fs)" % t)
	check(am.lamp == Machine.Lamp.IDLE and am.why.begins_with("Done: take"), "calm at first, and says so: \"%s\"" % am.why)   # A4: was amber at once
	for id in [&"bun", &"patty"]:
		Automation.try_insert(a, perfect(id), back)
	t = sim_until(func(): return am.dish() != null and am.remaining().is_empty(), 20.0)
	check(t >= 0.0, "it still takes the next plate and builds the next burger meanwhile (%.1fs)" % t)
	check((mach(disp) as DishDispenser).count == 1 and am.why.begins_with("Done: take"), "two plates out of three used; the lamp still says what to do: \"%s\"" % am.why)
	sim(am.late_after)
	check(am.lamp == Machine.Lamp.WAIT and am.why.begins_with("Done: take"), "amber once nobody has taken it for %.0f s: \"%s\"" % [am.late_after, am.why])   # A4
	w.despawn(am.machine_extract(Automation.NO_CELL))
	t = sim_until(func(): return am.out_slot().item != null and MakingRules.example_code(am.out_slot().item as DishItem) == "burger", 10.0)
	check(t >= 0.0, "take the first and the second is ready at once (%.1fs)" % t)
	AD.clear_room(w, &"kitchen")
	# --- Gap 2: one belt bringing three kinds into one assembler. ---
	print("[gap 2: three kinds on one belt]")
	a = AD.place(w, &"assembler", o + Vector2i(2, 3), S)
	am = mach(a) as Assembler
	am.set_job("burger+lettuce_chopped+tomato_sliced")
	AD.place(w, &"counter", o + Vector2i(2, 4), 0)
	var belts := []
	for z in 3:
		belts.push_back(AD.place(w, &"conveyor", o + Vector2i(2, z), S))
	disp = AD.place(w, &"plate_dispenser", o + Vector2i(1, 3), E)
	(mach(disp) as DishDispenser).count = 3
	Automation.try_insert(a, perfect(&"patty"), o + Vector2i(3, 3))
	var queue := [&"bun", &"bun", &"bun", &"lettuce_chopped", &"tomato_sliced"]
	t = 0.0
	while t < 30.0:
		if not queue.is_empty() and (belts[0] as Fixture).primary_slot().item == null:
			(belts[0] as Fixture).primary_slot().put(w.spawn_item(queue.pop_front()))
		sim(0.25)
		t += 0.25
	var head := mach(belts[2])
	check(am.out_slot().item == null, "a plain assembler fed buns faster than lettuce on one belt jams: no burger")
	check(head.lamp == Machine.Lamp.STOP and head.why.contains("already has enough burger bun") and head.why.contains("waiting for"), "the belt at its door is red and says exactly what is wrong: \"%s\"" % head.why)
	AD.clear_room(w, &"kitchen")


## The fixed half of gap 2: a ticket assembler with valves on one shared belt
## and more open tickets than it can gather for at once (it used to jam).
func t_many_tickets() -> void:
	print("[gap 2: many tickets, one shared belt, valves]")
	await start_place("main_street", "diner", [&"burger"])
	var built := AD.build_diner(w)
	if built.is_empty():
		check(false, "the diner fits")
		return
	open_service()
	var parts: Dictionary = built["parts"]
	var codes := ["burger+lettuce_chopped+tomato_sliced", "burger+lettuce_chopped", "burger", "burger+tomato_sliced",
		"burger+lettuce_chopped+tomato_sliced", "burger+lettuce_chopped", "burger+tomato_sliced", "burger"]
	var made := await _rush(built, codes, 240.0)
	var want := codes.duplicate()
	want.sort()
	var got: Array = made["codes"]
	got.sort()
	check(got == want, "eight tickets at once, more than its tray holds: every one made exactly (%d of 8, %.0fs)" % [got.size(), made["t"]])
	check(_red(parts).is_empty(), "and nothing on the line went red %s" % [_red(parts)])


## Puts `codes` on the ticket rail at once and takes each dish off the end of
## the dining belt as it arrives (the guest who ordered it), clearing its
## ticket. {"codes": made, "t": seconds, "first": seconds to the first}.
func _rush(built: Dictionary, codes: Array, limit: float) -> Dictionary:
	var parts: Dictionary = built["parts"]
	for c in codes:
		add_ticket(c)
	var made := []
	var belts: Array = built["belts"]
	var end: Fixture = belts[belts.size() - 1]
	var t := 0.0
	var first := -1.0
	var stuck := 0.0
	while t < limit and made.size() < codes.size():
		sim(0.25)
		t += 0.25
		var d := end.primary_slot().item as DishItem
		if d:
			var code := MakingRules.example_code(d)
			made.push_back(code)
			if first < 0.0:
				first = t
			for i in w.orders.orders.size():
				if MakingRules.code_of(w.orders.orders[i]["recipe"], w.orders.orders[i]["extras"]) == code:
					w.orders.orders.remove_at(i)
					break
			w.despawn(d)
			(mach(parts["dispenser"]) as DishDispenser).count += 1   # the plate comes home
		var red := _red(parts)
		stuck = stuck + 0.25 if not red.is_empty() else 0.0
		if stuck > 20.0:
			print("    stuck: %s" % [red])
			_dump(parts)
			break
	return {"codes": made, "t": t, "first": first}


# -----------------------------------------------------------------------------
# A partly automated kitchen: machines cook, the waiter carries, a player
# takes the orders (and now and then carries a dish off the pass himself)
# -----------------------------------------------------------------------------

const PARTIAL_GUESTS := [
	[4.0, &"regular_folks", 2], [25.0, &"date", 2], [50.0, &"traveler", 1], [75.0, &"business", 2],
	[100.0, &"regular_folks", 2], [130.0, &"date", 2], [160.0, &"regular", 1], [190.0, &"regular_folks", 2],
]


func t_partial() -> void:
	await start_place("main_street", "diner", [&"burger"])
	var built := AD.build_diner(w)
	if built.is_empty():
		check(false, "the diner fits")
		return
	# No dining belt: the line ends on a heated pass by the dining room wall.
	var fr: Dictionary = built["frame"]
	for b in built["belts"]:
		w.despawn(b)
	var pas := AD.place(w, &"heated_pass", fr["d"], GameConst.rot_from_dir(-fr["f"]))
	built["parts"]["pass"] = pas
	for tf in built["tables"]:
		(tf.get_component("SeatingTable") as SeatingTable).set_pad(false)
	w.customers.mark_tables_dirty()
	w.staff.hire(&"waiter")
	w.staff.hire(&"busser")
	open_service()
	var waiter: Worker = null
	for wk in w.staff.workers():
		if (wk as Worker).role == &"server":
			waiter = wk
	var st := {"orders": 0, "by_hand": 0, "waiter_held": {}, "player_held": {}, "busy": 0.0, "grabbed": 0}
	var hp := pas.get_component("HeatedPass") as HeatedPass
	var player := func(t: float) -> void:
		if waiter and waiter.held() is DishItem and Serving.is_finished(waiter.held()):
			st["waiter_held"][waiter.held().get_instance_id()] = true
		# Take every order: walk up to the table and press USE.
		for g in w.customers.groups:
			if g.state == CustomerGroup.State.READY and not g.members.is_empty():
				var tf: Fixture = g.members[0].seat_table
				_stand_by(tf)
				if w.interaction._perform(tf, p, GameConst.Verb.USE, 0.0):
					st["orders"] += 1
				park_player()
				return
		st["busy"] -= 1.0 / 30.0
		if st["busy"] > 0.0:
			return
		# Now and then the player carries a dish off the pass himself.
		if hp.held_count() > 0 and st["grabbed"] < 3 and fmod(t, 45.0) < 1.0:
			_stand_by(pas)
			if w.interaction._perform(pas, p, GameConst.Verb.GRAB, 0.0) and p.held() is DishItem:
				st["grabbed"] += 1
				var d := p.held() as DishItem
				st["player_held"][d.get_instance_id()] = true
				for e in Serving.wanters(w, d):
					var m: Customer = e["m"]
					_stand_by(m.seat_table)
					if m.group.serve(p, d, m.seat_table):
						st["by_hand"] += 1
						break
			st["busy"] = 1.0
		park_player()
	var r := await run_service(built, PARTIAL_GUESTS, {"player": player})
	check_service(r, "partly automated", false)
	check(st["orders"] == r["groups"].size(), "the player took every table's order by hand (%d of %d)" % [st["orders"], r["groups"].size()])
	check(st["by_hand"] >= 1 and st["grabbed"] == st["by_hand"], "and carried %d dishes from the pass to their guests himself" % st["by_hand"])
	var both := 0
	for k in st["player_held"]:
		if st["waiter_held"].has(k):
			both += 1
	check(both == 0, "the waiter and the player never went for the same dish (%d held by both)" % both)
	check(r["ledger"].served - st["by_hand"] >= 3, "the waiter carried the rest from the heated pass (%d)" % (r["ledger"].served - st["by_hand"]))


## Puts the player on the free cell next to `f`, facing it.
func _stand_by(f: Fixture) -> void:
	var dirs: Array = [f.front_dir()]
	dirs.append_array(TU.SIDES)
	for d in dirs:
		var c: Vector2i = f.cell + d
		if w.grid.walkable(c) and w.grid.fixture_at(c) == null and not w.grid.wall_between(f.cell, c):
			p.global_position = GameConst.cell_center(c) - Vector3(d.x, 0, d.y) * 0.15
			p.velocity = Vector3.ZERO
			var to := f.global_position - p.global_position
			p.rotation.y = atan2(to.x, to.z)
			p.facing = Vector3(to.x, 0, to.z).normalized()
			return


# -----------------------------------------------------------------------------
# A dessert round through the pads and the belt
# -----------------------------------------------------------------------------

const DESSERT_GUESTS := [
	[4.0, &"date", 2], [30.0, &"regular_folks", 2], [60.0, &"family", 3], [95.0, &"date", 2],
]


func t_dessert() -> void:
	await start_place("main_street", "diner", [&"burger", &"sundae"])
	w.format.dessert_chance = {"*": 1.0}
	var built := AD.build_diner(w)
	if built.is_empty():
		check(false, "the diner fits")
		return
	w.staff.hire(&"busser")
	open_service()
	var desserts0 := int(w.day.stats.get("desserts", 0))
	var r := await run_service(built, DESSERT_GUESTS)
	check_service(r, "dessert round")
	var second := 0
	var off_pad := 0
	for id in r["ledger"].seen:
		var e: Dictionary = r["ledger"].seen[id]
		if int(e["round"]) == 2:
			second += 1
			if e["code"] == "sundae" and e["pad"]:
				off_pad += 1
	check(second >= 3 and off_pad == second, "%d sundaes ordered on the pads in a second round" % second)
	check(int(w.day.stats.get("desserts", 0)) - desserts0 == second, "every one scooped, built and taken off the belt (%d)" % (int(w.day.stats.get("desserts", 0)) - desserts0))


# -----------------------------------------------------------------------------
# The same idea in the other places
# -----------------------------------------------------------------------------

const CAFE_GUESTS := [
	[4.0, &"regular_folks", 2], [30.0, &"date", 2], [60.0, &"traveler", 1], [90.0, &"business", 2],
	[125.0, &"regular_folks", 2], [160.0, &"date", 2], [200.0, &"regular", 1], [240.0, &"business", 2],
]


## The Dining Car Express coffee shop: coffee and croissants, the line out
## over the galley's aisle on an overhead rail, croissants in the larder.
func t_train() -> void:
	await start_place("express", "coffee_shop", [&"coffee", &"croissant"])
	var built := AD.build_cafe(w)
	check(not built.is_empty(), "train: the self-running coffee shop fits the live galley")
	if built.is_empty():
		return
	print(AD.ascii(w, AD.picture_rect(w, built)))
	var parts: Dictionary = built["parts"]
	var rail: Fixture = parts["out"]
	check(w.grid.walkable(rail.cell), "train: the overhead rail keeps the galley aisle open to walk")
	w.staff.hire(&"busser")
	open_service()
	var over := {"n": 0, "last": null}
	var cups := mach(parts["cups"]) as DishDispenser
	var cups0 := cups.count
	var watch := func(_t: float) -> void:
		var it: Item = rail.primary_slot().item
		if it and it != over["last"]:
			over["last"] = it
			over["n"] += 1
	var r := await run_service(built, CAFE_GUESTS, {"watch": watch})
	check_service(r, "train coffee shop")
	var codes: Dictionary = r["ledger"].codes
	check(codes.has("coffee") and (codes.has("croissant") or codes.has("croissant+jam")), "train: coffee and croissants were both ordered and served: %s" % [codes])
	check(over["n"] >= r["ledger"].served, "train: every dish rode the overhead rail over the aisle (%d)" % over["n"])
	check(home(cups) == cups0, "train: every cup came back to the cup dispenser through the sorter (%d of %d)" % [home(cups), cups0])
	var larder: Node = parts["croissant_larder"].get_component("LarderHopper")
	check(larder != null, "train: the croissants came out of the ice-box larder")
	_tables_clean(built["tables"])


const BAR_GUESTS := [
	[4.0, &"regular_folks", 2], [30.0, &"work_crew", 2], [60.0, &"traveler", 1], [90.0, &"regular_folks", 2],
	[125.0, &"date", 2], [160.0, &"regular", 1], [200.0, &"work_crew", 2], [240.0, &"regular_folks", 2],
]


## The Orbital Galley bar: beer and wings, every dish through a pneumatic
## tube across the station, a tractor pad by the dish drop.
func t_station() -> void:
	await start_place("orbital", "bar", [&"beer", &"wings"])
	var built := AD.build_bar(w)
	check(not built.is_empty(), "station: the self-running bar fits the live galley and lounge")
	if built.is_empty():
		return
	print(AD.ascii(w, AD.picture_rect(w, built)))
	var parts: Dictionary = built["parts"]
	w.staff.hire(&"busser")
	open_service()
	var tube_in := mach(parts["tube"]) as LinkedPort
	var beer_in := mach(parts["beer_tube"]) as LinkedPort
	var sent := {"n": 0, "last": null, "beer": null}
	var pad: Fixture = parts["pad"]
	var stray := {"it": null, "home": false}
	var cups := mach(parts["cups"]) as DishDispenser
	var cups0 := cups.count
	var watch := func(t: float) -> void:
		var it: Item = tube_in.in_slot().item
		if it and it != sent["last"]:
			sent["last"] = it
			sent["n"] += 1
		var bt: Item = beer_in.in_slot().item
		if bt and bt != sent["beer"]:
			sent["beer"] = bt
			sent["n"] += 1
		# Half way through, a gravity hiccup knocks a plate off the
		# dispenser onto the floor near the pad (the plate is the
		# dispenser's: nothing is made).
		if stray["it"] == null and t > 120.0 and (mach(parts["dispenser"]) as DishDispenser).count > 2:
			(mach(parts["dispenser"]) as DishDispenser).count -= 1
			var d := w.spawn_item(&"dishware", {"p": 1, "dt": true}, {"none": true})
			d.place_on_floor(pad.global_position + Vector3(1.2, 0, 0.6))
			stray["it"] = d
	var r := await run_service(built, BAR_GUESTS, {"watch": watch})
	# The stray plate counted as the dispenser's: it should be back there too.
	check_service(r, "station bar")
	var codes: Dictionary = r["ledger"].codes
	check(codes.has("beer") and (codes.has("wings") or codes.has("wings+dip")), "station: beer and wings were both ordered and served: %s" % [codes])
	check(sent["n"] >= r["ledger"].served, "station: every dish went through the pneumatic tube to the lounge (%d)" % sent["n"])
	check(stray["it"] != null and (not is_instance_valid(stray["it"]) or not (stray["it"] as Item).is_loose()), "station: the tractor pad gathered a plate a gravity hiccup knocked on the floor, into the dish drop")
	if home(cups) != cups0:
		for e in w.entities.values():
			if e is DishItem and (e as DishItem).mugs > 0:
				print("    a cup: %s on %s" % [Automation.kind_key(e), (e as DishItem).holder()])
	check(home(cups) == cups0, "station: every cup came back to the cup dispenser through the sorter (%d of %d)" % [home(cups), cups0])
	_tables_clean(built["tables"])


# -----------------------------------------------------------------------------
# Throughput: how fast the Main Street line makes burgers
# -----------------------------------------------------------------------------

const RUSH := ["burger+lettuce_chopped+tomato_sliced", "burger", "burger+lettuce_chopped", "burger+tomato_sliced",
	"burger", "burger+lettuce_chopped+tomato_sliced", "burger+tomato_sliced", "burger+lettuce_chopped",
	"burger", "burger+lettuce_chopped", "burger+lettuce_chopped+tomato_sliced", "burger+tomato_sliced",
	"burger+lettuce_chopped", "burger", "burger+tomato_sliced", "burger+lettuce_chopped+tomato_sliced"]

## What one table asks of the kitchen, from the whole-service run: dishes a
## visit and minutes a visit (sat down to gone).
var _visit := {"dishes": 0.0, "minutes": 0.0}


## Max out every upgrade that speeds up `stats`, straight from the upgrade
## definitions (tests don't depend on prices or gates).
func max_upgrades(stats: Array) -> Array:
	var got := []
	for u in Content.upgrades.values():
		var ud := u as UpgradeDef
		for st in stats:
			if ud.effects.has(st) and not got.has(ud.id):
				w.build.upgrades[ud.id] = ud.max_level
				got.push_back(ud.id)
	w.build._refresh_stats()
	return got


func t_throughput() -> void:
	print("[throughput]")
	var rows := []
	for setup in [[], [&"belt_speed", &"arm_speed"], [&"belt_speed", &"arm_speed", &"cook_speed", &"auto_chop_speed"]]:
		await start_place("main_street", "diner", [&"burger"])
		var built := AD.build_diner(w, 12)
		if built.is_empty():
			check(false, "the diner fits")
			return
		var ups := max_upgrades(setup)
		open_service()
		# Enough stock for a long rush.
		for role in ["beef_hopper", "beef_hopper2", "bun_hopper", "lettuce_hopper", "tomato_hopper"]:
			var cr := (built["parts"][role] as Fixture).primary_slot().item as CrateItem
			cr.count = cr.capacity
		var r := await _rush(built, RUSH, 600.0)
		var n: int = r["codes"].size()
		var span: float = r["t"] - r["first"]
		var rate := (n - 1) * 60.0 / maxf(span, 0.1)
		var label := "base speeds" if setup.is_empty() else "maxed: %s" % ", ".join(setup.map(func(s): return "%s x%.2f" % [s, w.stats.mul(s)]))
		check(n == RUSH.size(), "%s: all %d queued burgers made (%.0fs)" % [label, RUSH.size(), r["t"]])
		rows.push_back([label, rate, r["first"]])
	for row in rows:
		var tables: float = row[1] * _visit["minutes"] / maxf(_visit["dishes"], 0.1) if _visit["dishes"] > 0.0 else 0.0
		_numbers.push_back("%s: %.1f burgers a minute once running (first after %.0f s); keeps up with about %.0f tables (a table: %.1f dishes a visit, %.1f min a visit)" % [row[0], row[1], row[2], tables, _visit["dishes"], _visit["minutes"]])
	check(rows.size() == 3 and rows[1][1] > rows[0][1], "the belt and arm upgrades make it faster (%.1f -> %.1f a minute)" % [rows[0][1], rows[1][1]] if rows.size() >= 2 else "three runs")


# -----------------------------------------------------------------------------
# Other shapes (package A4): the parts combine in more than one way
# -----------------------------------------------------------------------------

## Builds `rig` on a bare kitchen floor, stocks it, puts `codes` on the rail
## at once and takes each finished dish off the rig's end counter (the guest
## who ordered it). {"codes", "t", "first", "parts"}.
func run_rig(rig: Array, stock: Dictionary, codes: Array, limit: float, every := 0.0) -> Dictionary:
	AD.clear_room(w, &"kitchen")
	var o := TU.free_block(w.grid, &"kitchen", AD.rig_size(rig), 0)
	if o.size == Vector2i.ZERO:
		AD.grow(w)
		AD.clear_room(w, &"kitchen")
		o = TU.free_block(w.grid, &"kitchen", AD.rig_size(rig), 0)
	if o.size == Vector2i.ZERO:
		return {}
	var parts := AD.build_rig(w, o.position, rig)
	AD.stock_rig(w, parts, stock)
	for role in parts:
		var dd := mach(parts[role]) as DishDispenser
		if dd:
			dd.count = 12
	# All at once, or (every > 0) one ticket every `every` seconds.
	var queue := codes.duplicate()
	var next_t := 0.0
	var end: Fixture = parts["end"]
	var made := []
	var t := 0.0
	var first := -1.0
	while t < limit and made.size() < codes.size():
		while not queue.is_empty() and t >= next_t:
			add_ticket(queue.pop_front())
			next_t = t + every if every > 0.0 else 0.0
		sim(0.25)
		t += 0.25
		for es in end.slots:
			var d := es.item as DishItem
			if d == null or not Serving.is_finished(d):
				continue
			var code := MakingRules.example_code(d)
			made.push_back(code)
			if first < 0.0:
				first = t
			for i in w.orders.orders.size():
				if MakingRules.code_of(w.orders.orders[i]["recipe"], w.orders.orders[i]["extras"]) == code:
					w.orders.orders.remove_at(i)
					break
			w.despawn(d)
	if made.size() < codes.size():
		_dump(parts)
	w.orders.orders.clear()
	return {"codes": made, "t": t, "first": first, "parts": parts}


## "n a minute once running" from a rig run.
func _rate(r: Dictionary) -> float:
	var n: int = r["codes"].size()
	return (n - 1) * 60.0 / maxf(float(r["t"]) - float(r["first"]), 0.1) if n > 1 else 0.0


func _plans_line(rig: Array) -> String:
	var ids := []
	for e in rig:
		if not ids.has(e[2]):
			ids.push_back(e[2])
	var pl := AD.plans_for(ids)
	return "plans %s (%s)" % [", ".join(pl["plans"]), GameConst.money(pl["price"])]


func _sorted(a: Array) -> Array:
	var b := a.duplicate()
	b.sort()
	return b


func t_shapes() -> void:
	print("[other shapes]")
	# Pizza Parlor: two ovens shared by a splitter.
	await start_place("main_street", "pizza_parlor", [&"pizza"])
	open_service()
	var codes := ["pizza", "pizza", "pizza", "pizza", "pizza", "pizza"]
	var r := run_rig(AD.PIZZA_RIG, AD.PIZZA_STOCK, codes, 300.0)
	check(not r.is_empty() and r["codes"] == codes, "pizza: a splitter shares raw pizzas between two ovens, both bake, the belts merge: %d of %d (%.0fs)" % [r.get("codes", []).size(), codes.size(), r.get("t", 0.0)])
	if not r.is_empty():
		_numbers.push_back("pizza line (splitter, two ovens): %.1f pizzas a minute once running, first after %.0f s; %s" % [_rate(r), r["first"], _plans_line(AD.PIZZA_RIG)])
	# Coffee Shop: one machine pours coffee and lattes, cups from a dispenser.
	await start_place("main_street", "coffee_shop", [&"coffee", &"latte"])
	open_service()
	codes = ["latte", "coffee", "latte", "coffee", "coffee", "latte"]
	r = run_rig(AD.CAFE_RIG, AD.CAFE_RIG_STOCK, codes, 300.0, 8.0)
	check(not r.is_empty() and _sorted(r["codes"]) == _sorted(codes), "coffee: cups from a dispenser, milk added by a ticket assembler, one coffee machine pours both: %s (%.0fs)" % [r.get("codes", []), r.get("t", 0.0)])
	if not r.is_empty():
		_numbers.push_back("coffee line (cup dispenser, assembler, one machine for both): %.1f drinks a minute once running, first after %.0f s; %s" % [_rate(r), r["first"], _plans_line(AD.CAFE_RIG)])
	# Bar: wings with and without dip from the fryer, beer from the tap.
	await start_place("main_street", "bar", [&"wings", &"beer"])
	open_service()
	codes = ["wings+dip", "beer", "wings", "beer", "wings+dip", "wings", "beer", "wings+dip"]
	r = run_rig(AD.BAR_RIG, AD.BAR_RIG_STOCK, codes, 300.0)
	check(not r.is_empty() and _sorted(r["codes"]) == _sorted(codes), "bar: wings from the fryer with dip through a valve, beer from the tap, one belt out: %s (%.0fs)" % [r.get("codes", []), r.get("t", 0.0)])
	if not r.is_empty():
		_numbers.push_back("bar line (fryer and tap, two branches merging): %.1f dishes a minute once running, first after %.0f s; %s" % [_rate(r), r["first"], _plans_line(AD.BAR_RIG)])
	# Gap: a strained drink from the shaker, a cup from a dispenser.
	await start_place("main_street", "pizza_parlor", [&"lemonade"])
	open_service()
	# Straining is kept as a hand step (Automation.hand_step): the shaker is
	# fed and shakes by itself, the cup dispenser beside it waits, a person
	# strains, and the arm takes nothing half-done.
	codes = ["lemonade"]
	r = run_rig(AD.LEMONADE_RIG, AD.LEMONADE_STOCK, codes, 25.0)
	if not r.is_empty():
		var shf: Fixture = r["parts"]["shaker"]
		var sk := shf.get_component("Shaker") as Shaker
		var cups := mach(r["parts"]["cups"]) as DishDispenser
		check(sk.batch() != null and r["codes"].is_empty() and cups.count == 12 and cups.why.contains("only for a person"), "lemonade: fed by hoppers the shaker shakes by itself; the cup dispenser waits (\"%s\")" % cups.why)
		_stand_by(shf)
		p.hold(w.spawn_item(&"dishware", {"p": 0, "m": 1}))
		w.interaction._perform(shf, p, GameConst.Verb.GRAB, 0.0)
		var g := p.held() as DishItem
		check(g != null and g.recipe() != null and g.recipe().id == &"lemonade", "and a person strains it into a glass: the one hand step")
		if p.held():
			w.despawn(p.take_held())
		park_player()
	# Gap: fried ice cream, the scoop handed loose to the batter station.
	await start_place("main_street", "bar", [&"fried_ice_cream"])
	open_service()
	codes = ["fried_ice_cream+fudge", "fried_ice_cream", "fried_ice_cream+fudge"]
	r = run_rig(AD.FRIED_RIG, AD.FRIED_STOCK, codes, 300.0)
	check(not r.is_empty() and _sorted(r["codes"]) == _sorted(codes), "fried ice cream: scoop arm to the batter station, the fryer, a ticket assembler: %s (%.0fs)" % [r.get("codes", []), r.get("t", 0.0)])
	if not r.is_empty():
		_numbers.push_back("fried ice cream (scoop arm, batter station, fryer, assembler): %.1f a minute, first after %.0f s; %s" % [_rate(r), r["first"], _plans_line(AD.FRIED_RIG)])
		sim(30.0)
		var board := (r["parts"]["board"] as Fixture).get_component("WorkBoard") as WorkBoard
		check(board.piece() == null, "and with no ticket left the scoop arm scoops nothing more (nothing melts on the board)")
	AD.clear_room(w, &"kitchen")


# -----------------------------------------------------------------------------
# Lamps: calm while standing by, amber only once late (package A4)
# -----------------------------------------------------------------------------

func t_lamps_late() -> void:
	print("[lamps]")
	await start_place("main_street", "diner", [&"burger"])
	open_service()
	var area := rig_area(Vector2i(4, 3))
	if area.size == Vector2i.ZERO:
		check(false, "room for the lamp rig")
		return
	var o := area.position
	var belt := AD.place(w, &"conveyor", o + Vector2i(1, 1), 1)
	var full := AD.place(w, &"counter", o + Vector2i(2, 1), 0)
	full.primary_slot().put(w.spawn_item(&"bun"))
	var bm := mach(belt)
	sim(0.2)
	check(bm.lamp == Machine.Lamp.IDLE and bm.is_calm(), "an empty belt is standing by: calm blue (\"%s\")" % bm.why)
	belt.primary_slot().put(w.spawn_item(&"tomato"))
	sim(1.5)
	check(bm.lamp == Machine.Lamp.STOP and bm.why.contains("full"), "a belt that can't hand on to a full counter is red: \"%s\"" % bm.why)
	# A valve holding on purpose stays calm however long it holds.
	var v := AD.place(w, &"order_valve", o + Vector2i(1, 2), 1)
	AD.place(w, &"counter", o + Vector2i(2, 2), 0)
	v.primary_slot().put(w.spawn_item(&"bun"))
	sim(60.0)
	check(mach(v).lamp == Machine.Lamp.IDLE and mach(v).why.contains("no ticket needs it"), "a valve holding with no ticket stays calm after a minute: \"%s\"" % mach(v).why)
	# A plain assembler waiting for food turns amber only after late_after.
	var a := AD.place(w, &"assembler", o + Vector2i(0, 0), 0)
	var am := mach(a) as Assembler
	am.set_job("burger")
	sim(1.0)
	check(am.lamp == Machine.Lamp.IDLE, "an assembler waiting for a plate is calm at first: \"%s\"" % am.why)
	sim(am.late_after)
	check(am.lamp == Machine.Lamp.WAIT, "and amber once it has waited %.0f s: \"%s\"" % [am.late_after, am.why])
	# Shapes: each state has its own bulb, so colour is never the only clue.
	var shapes := {}
	for l in [Machine.Lamp.IDLE, Machine.Lamp.WAIT, Machine.Lamp.STOP]:
		shapes[Machine.lamp_shape(l)] = true
	check(shapes.size() == 3, "standing by, late and stopped each have their own lamp shape")
	check(Machine.LAMP_COLORS.size() == 5 and Machine.LAMP_COLORS[Machine.Lamp.IDLE] != Machine.LAMP_COLORS[Machine.Lamp.WAIT], "and standing by has its own colour")
	AD.clear_room(w, &"kitchen")
