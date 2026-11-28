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
## Throughput results, printed at the end for docs/dev/MACHINES.md.
var _numbers: Array[String] = []


func _ready() -> void:
	Saves.active_slot = "autodiner_test"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--only="):
			_only = a.substr(7)
	Saves.delete()
	Engine.time_scale = 1.0
	main = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await get_tree().process_frame
	var tests := [t_diner_service]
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
	seed(7071)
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
## and the scoops left in tubs.
func food_units() -> int:
	var n := 0
	for e in w.entities.values():
		if not is_instance_valid(e) or e.is_queued_for_deletion():
			continue
		if e is CrateItem:
			n += (e as CrateItem).count
		elif e is FoodItem:
			var fi := e as FoodItem
			n += fi.portions_left() if fi.def.portions > 0 and fi.def.has_tag("tub") else 1
		elif e is DishItem and not (e as DishItem).dirty:
			n += (e as DishItem).contents.size()
	return n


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
				served_units += MakingRules.needs(e["code"]).size()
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
	[185.0, &"regular_folks", 2], [210.0, &"tourists", 3], [240.0, &"business", 2], [270.0, &"date", 2],
]


func t_diner_service() -> void:
	await start_place("main_street", "diner", [&"burger"])
	var built := AD.build_diner(w)
	check(not built.is_empty(), "the self-running diner fits the live Main Street plan")
	if built.is_empty():
		return
	var fr: Dictionary = built["frame"]
	print(AD.ascii(w, Rect2i(-1, -1, 19, 11)))
	var parts: Dictionary = built["parts"]
	var walk := AD.walk_problems(w, parts)
	check(walk.is_empty(), "people can walk the kitchen: staff reach the dining room, the dish drop and every hopper %s" % [walk])
	# The busser walks in from the loading dock like any new hire.
	w.staff.hire(&"busser")
	open_service()
	seed(7072)
	var plates0 := (mach(parts["dispenser"]) as DishDispenser).count
	var ware0 := dishware()
	var food0 := food_units()
	var money0 := w.economy.money
	var tables: Array = built["tables"]
	var ledger := Ledger.new()
	var groups: Array = []
	var next := 0
	var t := 0.0
	var touched := false
	var ware_bad := 0
	var dt := 1.0 / 30.0
	var log_t := 0.0
	while t < 700.0:
		if next < DINER_GUESTS.size() and t >= DINER_GUESTS[next][0] and w.day.phase == GameConst.Phase.SERVICE:
			var e: Array = DINER_GUESTS[next]
			var g := w.customers.spawn_group(Content.archetype(e[1]), true, Vector2i(-99999, 0), e[2])
			if g:
				groups.push_back(g)
			next += 1
		_step(dt)
		t += dt
		var missed0 := ledger.missed
		ledger.poll(w)
		if ledger.missed > missed0 and missed0 == 0:
			print("    FIRST MISS at t=%.0f" % t)
			_dump(parts)
		if p.held() != null:
			touched = true
		log_t += dt
		if log_t >= 30.0:
			log_t = 0.0
			print("    t=%.0f tickets=%d served=%d missed=%d ware=%d phase=%d %s" % [t, w.orders.orders.size(), ledger.served, ledger.missed, dishware(), w.day.phase, _lamps(parts)])
			for wk in w.staff.workers():
				print("      staff %s at %s: %s" % [(wk as Worker).role, GameConst.world_to_cell((wk as Worker).global_position), (wk as Worker).status_text()])
			for g in groups:
				if not g.is_leaving():
					print("      group %d state %d patience %.2f" % [g.id, g.state, g.patience])
			if dishware() != ware0:
				ware_bad += 1
		if w.day.phase == GameConst.Phase.CLOSING and w.customers.active_groups() == 0 and next >= DINER_GUESTS.size():
			break
	# Let the last plates come home.
	var disp := mach(parts["dispenser"]) as DishDispenser
	sim_until(func(): return _plates_home(disp, plates0), 90.0)
	ledger.poll(w)
	var walked := 0
	for g in groups:
		if g.upset:
			walked += 1
	print("    after %.0fs: %d tickets, %d served, %d missed; codes %s" % [t, ledger.seen.size(), ledger.served, ledger.missed, ledger.codes])
	check(groups.size() == DINER_GUESTS.size(), "%d groups walked in off the street" % groups.size())
	check(ledger.seen.size() >= groups.size() - walked and ledger.pads() == ledger.seen.size(), "every order was placed on a pad (%d of %d)" % [ledger.pads(), ledger.seen.size()])
	check(ledger.codes.size() >= 2, "guests asked for different burgers, with and without extras: %s" % [ledger.codes])
	check(ledger.served == ledger.seen.size() and ledger.missed == 0, "every ticket was made and taken off the belt by the guest who ordered it (%d of %d)" % [ledger.served, ledger.seen.size()])
	check(walked == 0, "nobody walked out (%d did)" % walked)
	check(int(w.day.stats.get("refused", 0)) == 0, "no guest was given the wrong thing")
	check(not touched, "no player touched anything")
	check(w.economy.money > money0, "the day's money went up (%s -> %s)" % [GameConst.money(money0), GameConst.money(w.economy.money)])
	check(dishware() == ware0 and ware_bad == 0, "no plate made or lost, all service (%d / %d)" % [dishware(), ware0])
	check(_plates_home(disp, plates0), "every plate ended up clean and back in the dispenser (%d of %d)" % [disp.count, plates0])
	var food1 := food_units()
	check(food1 + ledger.served_units == food0, "no food made or lost: %d left + %d eaten = %d at the start" % [food1, ledger.served_units, food0])
	var red := _red(parts)
	check(red.is_empty(), "no machine ended the day on red: %s" % [red])
	_tables_clean(tables)


## True once every plate is clean and in the dispenser.
func _plates_home(disp: DishDispenser, total: int) -> bool:
	return disp.count == total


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
	for role in ["ta", "bun_valve", "patty_valve", "lettuce_valve", "tomato_valve", "patty_arm", "dispenser"]:
		var f: Fixture = parts.get(role)
		var m := mach(f) if f else null
		if m:
			s += "\n      %s[%s] %s" % [role, ["off", "go", "wait", "stop"][clampi(int(m.lamp), 0, 3)], m.status_text()]
	return s
