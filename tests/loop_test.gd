extends Node
## Package A4: the whole loop, unattended. A restaurant whose standing order
## arrives every morning on the truck, whose Stocker carries the crates from
## the loading dock onto shelves and into the machines' hoppers, whose line
## makes every dish, whose Busser clears to a dish drop and dishwasher, runs
## two whole days in a row. Nobody touches anything except the steps the game
## insists a person takes, which are counted and named:
##   * the morning paper (the prep countdown waits for a story to be picked
##     or binned),
##   * "Continue" on the results screen,
##   * "Start the next day" in the evening.
## The setup (building the line, setting what each hopper holds, the standing
## order, hiring, crossing dishes the line can't make off the menu board) is
## done once, on the first evening, as a player would.
## Positions come from the live floor plan (tests/autodiner_layout.gd). The
## simulation is stepped by hand (sim()), seeded, in simulated time.
## Run: tools/dev/gd.sh test loop_test   (--only=<name> runs one)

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
var _seed := 0
var _ticked: Array[Node] = []
var _numbers: Array[String] = []
## The steps a person took, by name.
var human := {}


func _ready() -> void:
	Saves.active_slot = "loop_test"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--only="):
			_only = a.substr(7)
		if a.begins_with("--seed="):
			_seed = int(a.substr(7))
	Saves.delete()
	Engine.time_scale = 1.0
	main = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	# What went wrong, in the game's own words.
	Events.toast.connect(func(text: String, kind: StringName, _c: Color) -> void:
		if kind in [&"error", &"warning"] and w and w.day:
			print("    ! %s (%s, %.1fh)" % [text, w.day.phase_name(), w.day.hour]))
	await get_tree().process_frame
	var tests := [t_hopper_rules, t_stocker_rules, t_main_street]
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


func start_place(loc: String, fmt: String) -> void:
	place_id = "%s/%s" % [loc, fmt]
	print("[%s]" % place_id)
	seed(9091 + _seed)
	main.start_offline(false, {"location": loc, "format": fmt, "seed": 424242 + _seed})   # a fixed run: the same days every time
	await wait(0.8)
	w = GameWorld.current
	p = w.players()[0]
	human = {}
	manual()
	seed(9092 + _seed)   # what happened in the real frames before this is behind us
	park_player()


## The test steps every system itself, in the order the engine would, so a
## day runs in simulated time and never depends on the wall clock.
func manual() -> void:
	_ticked.clear()
	var nodes: Array[Node] = [w]
	nodes.append_array(w.get_node("Systems").get_children())
	if w.theme_node:
		nodes.push_back(w.theme_node)
	for n in nodes:
		if n.has_method("_physics_process") and n.is_physics_processing():
			n.set_physics_process(false)
			_ticked.push_back(n)
	if w.theme_node:
		w.theme_node.set_process(false)
	if _only != "":
		print("    stepping: %s" % [_ticked.map(func(n): return n.name)])


func _step(dt: float) -> void:
	for n in _ticked:
		if is_instance_valid(n):
			n._physics_process(dt)


## No engine frame passes while the test simulates (visual effects draw
## random numbers per frame, which would make runs differ).
func sim(sec: float, dt := 1.0 / 30.0) -> void:
	for i in int(round(sec / dt)):
		_step(dt)


func sim_until(cond: Callable, limit: float, dt := 1.0 / 30.0, each := Callable()) -> float:
	var t := 0.0
	while t < limit:
		if cond.call():
			return t
		_step(dt)
		t += dt
		if each.is_valid():
			each.call(t)
	return t if cond.call() else -1.0


## The player stands on the loading dock and touches nothing.
func park_player() -> void:
	var c: Vector2i = w.grid.delivery_zone[0] if not w.grid.delivery_zone.is_empty() else Vector2i(-3, -3)
	p.global_position = GameConst.cell_center(c) + Vector3(0, 0, 0.4)
	p.velocity = Vector3.ZERO
	if p.held():
		w.despawn(p.held())


func mach(f: Fixture) -> Machine:
	for c in f.components:
		if c is Machine:
			return c
	return null


func hop(f: Fixture) -> Hopper:
	for c in f.components:
		if c is Hopper:
			return c
	return null


## A person pressed something the game insists a person presses.
func person(step: String) -> void:
	human[step] = int(human.get(step, 0)) + 1


func stocker() -> Worker:
	for wk in w.staff.workers():
		if (wk as Worker).role == &"stocker":
			return wk
	return null


# -----------------------------------------------------------------------------
# The hopper remembers what it holds
# -----------------------------------------------------------------------------

func t_hopper_rules() -> void:
	await start_place("main_street", "diner")
	w.day.auto_open = false
	AD.unlock_all(w)
	AD.clear_room(w, &"kitchen")
	var area := TU.free_block(w.grid, &"kitchen", Vector2i(3, 3), 1)
	check(area.size != Vector2i.ZERO, "room in the kitchen for a hopper")
	if area.size == Vector2i.ZERO:
		return
	var o := area.position
	var f := AD.place(w, &"hopper", o + Vector2i(1, 1), 0)
	AD.place(w, &"counter", o + Vector2i(1, 2), 0)
	var h := hop(f)
	sim(0.2)
	check(h.holds == &"" and mach(f).lamp == Machine.Lamp.IDLE, "a new hopper holds nothing yet and stands by: \"%s\"" % h.status_text())
	# USE holding a crate sets it.
	_stand_by(f)
	var cr := w.spawn_crate(&"supply_tomatoes", 8, {"none": true})
	p.hold(cr)
	var q := f.interact_query(p, GameConst.Verb.USE)
	check(q.get("label", "") == "Hold tomatoes here", "USE with a crate in hand offers \"%s\"" % q.get("label", ""))
	w.interaction._perform(f, p, GameConst.Verb.USE, 0.0)
	check(h.holds == &"tomato" and p.held() == cr, "and sets it, keeping the crate in hand")
	# A crate of something else is refused, by hand and by machine.
	var other := w.spawn_crate(&"supply_buns", 12, {"none": true})
	w.despawn(p.take_held())
	p.hold(other)
	q = f.interact_query(p, GameConst.Verb.GRAB)
	check(q.get("blocked", false) and String(q.get("label", "")).contains("tomatoes"), "a crate of buns is refused by hand: \"%s\"" % q.get("label", ""))
	check(not Automation.try_insert(f, other, Automation.NO_CELL), "and by a machine: \"%s\"" % Automation.refusal(f, other))
	w.despawn(p.take_held())
	# Loaded: it shows how many are left and warns before it runs dry.
	var tom := w.spawn_crate(&"supply_tomatoes", 8, {"slot": [f.net_id, 0]})
	sim(0.1)
	check(mach(f).lamp == Machine.Lamp.GO and h.status_text().contains("8 tomatoes left"), "loaded, it says how many are left: \"%s\"" % h.status_text())
	var low_seen := ""
	var t := 0.0
	while t < 40.0 and h.stock_left() > 0:
		# Someone keeps taking what comes down the chute.
		var c := w.grid.fixture_at(o + Vector2i(1, 2))
		if c.primary_slot().item:
			w.despawn(c.primary_slot().item)
		sim(0.25)
		t += 0.25
		if low_seen == "" and mach(f).lamp == Machine.Lamp.WAIT:
			low_seen = "%d left: %s" % [h.stock_left(), h.status_text()]
	check(low_seen != "" and low_seen.contains("Running low"), "the lamp turns amber while some are still left (%s)" % low_seen)
	sim(0.5)
	check(tom.count == 0 and mach(f).lamp == Machine.Lamp.WAIT and h.why.begins_with("Empty"), "empty: amber, and it says so: \"%s\"" % h.why)
	check(h.holds == &"tomato", "and it still remembers tomatoes")
	# Saved with the fixture.
	var st: Dictionary = h.get_state()
	check(String(st.get("h", "")) == "tomato", "what it holds is saved (key h)")
	var f2 := AD.place(w, &"hopper", o + Vector2i(0, 1), 0)
	hop(f2).set_state(st)
	check(hop(f2).holds == &"tomato", "and loads")
	# USE with empty hands forgets it (only while empty).
	q = f.interact_query(p, GameConst.Verb.USE)
	check(q.get("label", "") == "Forget tomatoes", "USE with empty hands on an empty hopper: \"%s\"" % q.get("label", ""))
	w.interaction._perform(f, p, GameConst.Verb.USE, 0.0)
	check(h.holds == &"", "and forgets it")
	# A crate put in teaches it.
	w.spawn_crate(&"supply_beef", 12, {"slot": [f2.net_id, 0]})
	var f3 := AD.place(w, &"cold_hopper", o + Vector2i(2, 1), 0)
	var cr3 := w.spawn_crate(&"supply_lettuce", 8, {"none": true})
	check(Automation.try_insert(f3, cr3, Automation.NO_CELL) and hop(f3).holds == &"lettuce", "a hopper that isn't set learns from the first crate put in")
	AD.clear_room(w, &"kitchen")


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
# The Stocker's rules, one at a time
# -----------------------------------------------------------------------------

func t_stocker_rules() -> void:
	await start_place("main_street", "diner")
	w.day.auto_open = false
	AD.unlock_all(w)
	AD.clear_room(w, &"kitchen")
	_clear_storage()
	var area := TU.free_block(w.grid, &"kitchen", Vector2i(4, 3), 1)
	if area.size == Vector2i.ZERO:
		check(false, "room in the kitchen")
		return
	var o := area.position
	var hb := AD.place(w, &"hopper", o + Vector2i(1, 1), 0)
	var hp := AD.place(w, &"cold_hopper", o + Vector2i(2, 1), 0)
	var hw := AD.place(w, &"hopper", o + Vector2i(3, 1), 0)
	hop(hb).set_holds(&"bun")
	hop(hp).set_holds(&"patty")
	hop(hw).set_holds(&"patty")   # a warm hopper set to cold food
	var shelves := _storage(false)
	var fridges := _storage(true)
	check(shelves.size() >= 2 and fridges.size() >= 1, "the live plan has shelves (%d) and fridges (%d)" % [shelves.size(), fridges.size()])
	# One carton of buns on a shelf: the reserve. The hopper is running low
	# (3 left), but the Stocker leaves the last carton for people.
	var reserve := w.spawn_crate(&"supply_buns", 12, {"slot": [shelves[0].net_id, 0]})
	w.spawn_crate(&"supply_buns", 3, {"slot": [hb.net_id, 0]})
	w.staff.hire(&"stocker")
	var sk := stocker()
	sim(25.0)
	check(hop(hb).is_low() and reserve.slot != null and reserve.slot.owner_entity == shelves[0], "running low, the hopper still doesn't get the last carton: it stays for people cooking by hand (%s)" % sk.status_text())
	# Down to its last bun, while a player is making a burger by hand: still not.
	(hb.slot(0).item as CrateItem).count = 0
	p.hold(w.spawn_item(&"bun"))
	sim(20.0)
	check(reserve.slot != null and reserve.slot.owner_entity == shelves[0], "down to the last bun while a player holds one: still left on the shelf")
	# Nobody is cooking with buns by hand and the line would stop: it goes in.
	w.despawn(p.take_held())
	var t: float = sim_until(func(): return hop(hb).units_left() > 0, 60.0)
	check(t >= 0.0 and hop(hb).crate() == reserve, "nobody cooking with buns and the line about to stop: the last carton goes to the line (%.0fs)" % t)
	# Two on the shelves: the part-used one goes first, the full one stays.
	(hb.slot(0).item as CrateItem).count = 2
	w.spawn_crate(&"supply_buns", 5, {"slot": [shelves[1].net_id, 0]})
	w.spawn_crate(&"supply_buns", 12, {"slot": [shelves[0].net_id, 0]})
	t = sim_until(func(): return hop(hb).units_left() > 2, 60.0)
	sim(4.0)
	check(t >= 0.0 and hop(hb).units_left() == 7 and _count_in_storage(&"bun") == 1, "with two, the part-used one is poured in and the full one stays (%.0fs, %d in the hopper)" % [t, hop(hb).units_left()])
	# Beef: into the cold hopper, never the warm one set to patties.
	w.spawn_crate(&"supply_beef", 12, {"slot": [fridges[0].net_id, 0]})
	if fridges.size() > 1:
		w.spawn_crate(&"supply_beef", 12, {"slot": [fridges[1].net_id, 0]})
	else:
		w.spawn_crate(&"supply_beef", 12, {"slot": [shelves[2].net_id, 0]})
	t = sim_until(func(): return hop(hp).units_left() > 0, 60.0)
	sim(10.0)
	check(t >= 0.0 and hop(hw).crate() == null, "patties go into the cold hopper (%.0fs), never into a warm one" % t)
	# Not on the menu: it doesn't carry it.
	hop(hb).set_holds(&"bun")
	var hf := AD.place(w, &"hopper", o + Vector2i(0, 1), 0)
	hop(hf).set_holds(&"fudge")
	w.spawn_crate(&"supply_fudge", 12, {"slot": [shelves[3].net_id, 0]})
	w.spawn_crate(&"supply_fudge", 12, {"slot": [shelves[4].net_id, 0]})
	sim(30.0)
	check(hop(hf).crate() == null, "fudge isn't on today's menu: it stays on the shelf")
	# Deliveries: a dock crate for a low hopper goes straight in.
	var dock: Vector2i = w.grid.delivery_zone[0]
	var cr := w.spawn_crate(&"supply_buns", 12, {"floor": [GameConst.cell_center(dock).x, 0.0, GameConst.cell_center(dock).z, 0.0]})
	w.despawn(hop(hb).crate())
	t = sim_until(func(): return hop(hb).crate() == cr, 90.0)
	check(t >= 0.0, "an empty hopper gets the delivered carton straight from the dock (%.0fs: %s)" % [t, sk.status_text()])
	# Empties under a hopper go back to the dock.
	var es := hb.slot(hop(hb).empties_slot)
	w.spawn_crate(&"supply_buns", 0, {"slot": [hb.net_id, hop(hb).empties_slot]})
	t = sim_until(func(): return es.item == null, 60.0)
	sim(8.0)
	var on_dock := 0
	for it in w.items_root.get_children():
		if it is CrateItem and (it as CrateItem).count == 0 and (it as CrateItem).is_loose() and w.grid.room_type_at(GameConst.world_to_cell((it as CrateItem).global_position)) and w.grid.room_type_at(GameConst.world_to_cell((it as CrateItem).global_position)).id == &"loading":
			on_dock += 1
	check(t >= 0.0 and on_dock >= 1, "empty crates under a hopper go back to the dock for the driver (%d there)" % on_dock)
	AD.clear_room(w, &"kitchen")


func _clear_storage() -> void:
	w.deliveries.pending.clear()   # no opening stock in this one
	for f in w.grid.all_fixtures():
		if f.def.category == "storage":
			for s in f.slots:
				if s.item:
					w.despawn(s.item)
	for it in w.items_root.get_children():
		if it is CrateItem:
			w.despawn(it)


## Shelves (cold = false) or cold storage, nearest the kitchen first.
func _storage(cold: bool) -> Array:
	var out := []
	for f in w.grid.all_fixtures():
		if f.def.category == "storage" and not f.lifted and f.primary_slot() and f.primary_slot().is_cold() == cold:
			out.push_back(f)
	return out


func _count_in_storage(id: StringName) -> int:
	var n := 0
	for f in w.grid.all_fixtures():
		if f.def.category == "storage" and f.primary_slot() and f.primary_slot().item is CrateItem:
			var c := f.primary_slot().item as CrateItem
			if c.content_id == id and c.count > 0:
				n += 1
	return n


# -----------------------------------------------------------------------------
# Main Street: two whole days, nobody touching anything
# -----------------------------------------------------------------------------

## The standing order a player would set for this line (crates a day).
const DINER_ORDER := {&"supply_beef": 1, &"supply_buns": 1, &"supply_lettuce": 1, &"supply_tomatoes": 1}


func t_main_street() -> void:
	await start_place("main_street", "diner")
	# Day 1 is the day the line gets built: its service goes by with the
	# doors open and nobody sent in, then the player sets up in the evening.
	w.customers.schedule.clear()
	w.staff.hire(&"stocker")
	var t1: float = sim_until(func(): return w.day.phase == GameConst.Phase.SERVICE, 400.0)
	check(t1 >= 0.0, "day 1 opens by itself after the prep countdown")
	w.customers.schedule.clear()
	w.day.elapsed = w.format.service_seconds
	t1 = sim_until(func(): return w.day.phase == GameConst.Phase.RESULTS, 300.0)
	check(t1 >= 0.0, "and closes")
	w.day.continue_from_results()
	# --- The first evening: everything a player sets up, once. ---
	AD.unlock_all(w)
	var built := AD.build_line(w, AD.loop_plan(), {}, {"belt_len": 8, "dishes": {"dispenser": 12}})
	check(not built.is_empty(), "the line fits the live Main Street plan")
	if built.is_empty():
		return
	var parts: Dictionary = built["parts"]
	AD.set_holds(parts, AD.LOOP_HOLDS)
	print(AD.ascii(w, AD.picture_rect(w, built)))
	var walk := AD.walk_problems(w, parts)
	check(walk.is_empty(), "people (and the Stocker) can reach every hopper from the dock %s" % [walk])
	# The line makes burgers and salads; fries and coffee come off the menu
	# board (the potatoes and coffee beans are crossed off).
	w.orders.set_struck(&"potato", true)
	w.orders.set_struck(&"coffee_beans", true)
	# Two more fridges in the storeroom: the reserve of every cold food, and room for the morning delivery.
	_add_fridges(2)
	for k in DINER_ORDER:
		w.deliveries.set_order(k, DINER_ORDER[k])
		w.deliveries.set_auto(k, true)
	w.staff.hire(&"busser")
	# A restaurant that has been going a while (its plans needed stars and
	# days): three stars, a little money in the bank.
	w.economy.change_reputation(3.0 - w.economy.reputation)
	w.economy.money = 1500.0
	park_player()
	var money0 := w.economy.money
	var days := []
	for day_i in 2:
		w.day.start_next_day()
		person("start the next day (evening)")
		var r := run_day(built, "day %d" % w.day.day)
		days.push_back(r)
		if day_i == 0:
			w.day.continue_from_results()
			person("continue from the results")
	# --- The checks ---
	for r in days:
		var lbl: String = r["label"]
		check(r["opened"], "%s: the doors opened by themselves" % lbl)
		check(r["groups"] >= 4, "%s: %d groups came in" % [lbl, r["groups"]])
		check(r["seen"] > 0 and r["served"] == r["seen"] and r["missed"] == 0, "%s: every ticket was made and reached its guest (%d of %d)" % [lbl, r["served"], r["seen"]])
		check(r["lost"] - r["lost_line"] == 0, "%s: nobody who sat down walked out (%d did)" % [lbl, r["lost"] - r["lost_line"]])
		check(r["lost_line"] <= 1, "%s: at most one group gave up in the line for want of a table big enough (%d)" % [lbl, r["lost_line"]])
		check(r["refused"] == 0, "%s: nobody was given the wrong thing" % lbl)
		check(r["red"].is_empty(), "%s: nothing on red at close %s" % [lbl, r["red"]])
		check(not r["touched"], "%s: no player touched anything" % lbl)
		check(r["fed"] >= 2, "%s: the Stocker filled hoppers %d times" % [lbl, r["fed"]])
		_numbers.push_back("%s: %d groups, %d tickets served of %d, %d walked out, profit %s (revenue %s, expenses %s), Stocker fed hoppers %d times, hoppers ran dry %d times" % [lbl, r["groups"], r["served"], r["seen"], r["lost"], GameConst.money(r["profit"]), GameConst.money(r["revenue"]), GameConst.money(r["expenses"]), r["fed"], r["dry"]])
	var last: Dictionary = days[days.size() - 1]
	check(last["dock"] <= 1, "stock is sane at the end of day 2: %d full crates left lying on the dock" % last["dock"])
	check(last["starved"].is_empty(), "no food on the line has run dry at the end of day 2 %s (hoppers standing empty: %s)" % [last["starved"], last["empty"]])
	check(last["spoiled"] == 0, "no crate went off (%d)" % last["spoiled"])
	check(last["stored"] <= 12, "nothing piles up: %d crates in storage and hoppers %s" % [last["stored"], last["stock"]])
	check(w.economy.money > money0, "the money went up over the two days (%s -> %s)" % [GameConst.money(money0), GameConst.money(w.economy.money)])
	var steps := []
	for k in human:
		steps.push_back("%s x%d" % [k, human[k]])
	_numbers.push_back("Main Street, the human steps: %s" % ", ".join(steps))
	check(human.keys().size() <= 3, "the only things a person did: %s" % [steps])


## Extra fridges in the storeroom (bought, as a player would).
func _add_fridges(n: int) -> void:
	var rr := TU.room_rect(w.grid, &"storage")
	var added := 0
	for z in range(rr.position.y, rr.end.y):
		for x in range(rr.position.x, rr.end.x):
			var c := Vector2i(x, z)
			if added >= n:
				return
			# Against a wall, out of the way: a cell whose neighbour inside
			# the room is free keeps the room walkable.
			if not TU.is_free(w.grid, c) or w.grid.room_at(c).get("id", "") != "storage":
				continue
			var inside := c + Vector2i(0, 1) if z == rr.position.y else c + Vector2i(0, -1)
			if z != rr.position.y and z != rr.end.y - 1:
				continue
			if not TU.is_free(w.grid, inside):
				continue
			var f := w.spawn_fixture(&"fridge", c, 0 if z == rr.position.y else 2)
			if f and AD.walk_problems(w, {}).is_empty():
				added += 1
			elif f:
				w.despawn(f)


## Runs one day from its morning: the paper (a person bins it or picks a
## story), the doors open by themselves, guests come as the game plans them,
## closing, results. Nobody else touches anything.
func run_day(built: Dictionary, label: String) -> Dictionary:
	var parts: Dictionary = built["parts"]
	print("[%s]" % label)
	var r := {"label": label, "opened": false, "touched": false, "fed": 0, "dry": 0, "lost_line": 0}
	var hoppers := []
	for role in parts:
		var h := hop(parts[role])
		if h and h.holds != &"":
			hoppers.push_back(h)
	var last_units := {}
	var was_dry := {}
	for h in hoppers:
		last_units[h] = h.stock_left()
	var ledger := Ledger.new()
	var log_t := [0.0]
	var told := {}
	var watch := func(t: float) -> void:
		ledger.poll(w)
		for g in w.customers.groups:
			var cg := g as CustomerGroup
			if cg.upset and not told.has(cg.id):
				told[cg.id] = true
				if cg.members.is_empty() or cg.members[0].seat_table == null:
					r["lost_line"] += 1   # never got a table: the dining room, not the food
				var tf: Fixture = cg.members[0].seat_table if not cg.members.is_empty() else null
				var what := []
				for m in cg.members:
					for o in (m as Customer).orders:
						what.push_back("%s%s" % [o["recipe"], " (served)" if o.get("served", false) else ""])
				print("    walked out: %s, %d people, table %s (pad %s), orders %s, tickets now %s" % [cg.label(), cg.members.size(), tf.cell if tf else "none",
					(tf.get_component("SeatingTable") as SeatingTable).pad if tf and tf.get_component("SeatingTable") else "?", what, MakingRules.open_orders(w).map(func(o): return o["code"])])
		for h in hoppers:
			var n: int = (h as Hopper).stock_left()
			if n > int(last_units[h]):
				r["fed"] += 1
			last_units[h] = n
			var dry := n <= 0
			if dry and not was_dry.get(h, false):
				r["dry"] += 1
			was_dry[h] = dry
		if p.held() != null:
			r["touched"] = true
		log_t[0] += 1.0 / 30.0
		if log_t[0] >= 60.0:
			log_t[0] = 0.0
			print("    %s t=%.0f tickets=%d served=%d stock=%s" % [w.day.phase_name(), t, w.orders.orders.size(), ledger.served, _stock_line(hoppers)])
			for wk in w.staff.workers():
				print("      %s: %s" % [(wk as Worker).role, (wk as Worker).status_text()])
	# Trouble (a jammed belt, a broken grill, a grease fire) always needs a
	# person with their hands: these are two quiet days. What the day had
	# planned is named in the log.
	var trouble := []
	for ev in w.disasters.today.duplicate():
		var ed: EventDef = Content.events.get(StringName(ev["id"]))
		if ed and ed.kind == "disaster":
			trouble.push_back(String(ev["id"]))
			w.disasters.today.erase(ev)
	r["trouble"] = trouble
	if not trouble.is_empty():
		print("    (left out today: %s)" % [trouble])
	# The morning: the paper waits for a person.
	print("    morning: standing order %s (auto %s), on the road %d, money %s" % [w.deliveries.order, w.deliveries.auto_order.keys(), w.deliveries.pending.size(), GameConst.money(w.economy.money)])
	sim(1.0)
	if w.day.paper_pending():
		w.day.choose_headline(-1)
		person("bin the morning paper (or pick a story)")
	var t0: float = sim_until(func(): return w.day.phase == GameConst.Phase.SERVICE, 600.0, 1.0 / 30.0, watch)
	r["opened"] = t0 >= 0.0
	var t: float = sim_until(func(): return w.day.phase == GameConst.Phase.RESULTS, 2400.0, 1.0 / 30.0, watch)
	check(t >= 0.0, "%s: the day ran to the results (%.0fs)" % [label, t])
	ledger.poll(w)
	var res: Dictionary = w.day.last_results
	r["groups"] = int(res.get("groups_served", 0)) + int(res.get("groups_lost", 0))
	r["lost"] = int(res.get("groups_lost", 0))
	r["refused"] = int(res.get("refused", 0))
	r["profit"] = float(res.get("profit", 0.0))
	r["revenue"] = float(res.get("revenue", 0.0))
	r["expenses"] = float(res.get("expenses", 0.0))
	r["seen"] = ledger.seen.size()
	r["served"] = ledger.served
	r["missed"] = ledger.missed
	var red := []
	for role in parts:
		var m := mach(parts[role])
		if m and m.lamp == Machine.Lamp.STOP:
			red.push_back("%s: %s" % [role, m.why])
	r["red"] = red
	# Stock at the end of the day.
	var dock := 0
	var spoiled := 0
	var stored := 0
	var stock := {}
	for it in w.items_root.get_children():
		if it is CrateItem and (it as CrateItem).count > 0:
			var cr := it as CrateItem
			if cr.spoiled:
				spoiled += 1
			if cr.is_loose():
				dock += 1
	for f in w.grid.all_fixtures():
		for s in f.slots:
			var cr2 := s.item as CrateItem
			if cr2 and cr2.count > 0:
				if cr2.spoiled:
					spoiled += 1
				stored += 1
				stock[String(cr2.content_id)] = int(stock.get(String(cr2.content_id), 0)) + cr2.count
	r["dock"] = dock
	r["spoiled"] = spoiled
	r["stored"] = stored
	r["stock"] = stock
	# A food is starved when none of its hoppers has anything left (a second
	# hopper of the same food may stand empty: the Stocker fills it from
	# storage beyond the reserve, or once the line is about to stop).
	var by_food := {}
	var empty := []
	for h in hoppers:
		var hh := h as Hopper
		by_food[hh.holds] = int(by_food.get(hh.holds, 0)) + hh.stock_left()
		if hh.stock_left() <= 0:
			empty.push_back(String(hh.holds))
	var starved := []
	for id in by_food:
		if int(by_food[id]) <= 0:
			starved.push_back(String(id))
	r["starved"] = starved
	r["empty"] = empty
	print("    %s: %d groups, %d of %d tickets, profit %s, stock %s, dock %d" % [label, r["groups"], r["served"], r["seen"], GameConst.money(r["profit"]), stock, dock])
	var spent := {}
	for e in w.economy.ledger:
		if float(e["amount"]) < 0.0:
			spent[e["label"]] = snappedf(float(spent.get(e["label"], 0.0)) - float(e["amount"]), 0.01)
	print("    spent: %s" % [spent])
	if r["served"] < r["seen"] or r["lost"] > 0:
		_dump(parts)
	return r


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


func _stock_line(hoppers: Array) -> String:
	var bits := []
	for h in hoppers:
		bits.push_back("%s:%d" % [(h as Hopper).holds, (h as Hopper).stock_left()])
	return " ".join(bits)


## Watches the tickets: every one that appears and whether its guest got it.
class Ledger:
	var seen := {}
	var open_ids := {}
	var served := 0
	var missed := 0

	func poll(w: GameWorld) -> void:
		var now := {}
		for o in w.orders.orders:
			var id := int(o["id"])
			now[id] = true
			if not seen.has(id):
				seen[id] = {"code": MakingRules.code_of(o["recipe"], o.get("extras", [])), "member": o["member"]}
		for id in open_ids:
			if now.has(id):
				continue
			var e: Dictionary = seen[id]
			var m: Customer = e["member"]
			var ok := false
			if is_instance_valid(m):
				for mo in m.orders:
					if mo.get("served", false) and MakingRules.code_of(mo["recipe"], mo.get("extras", [])) == e["code"] and not mo.get("_lc", false):
						mo["_lc"] = true
						ok = true
						break
			if ok:
				served += 1
			else:
				missed += 1
		open_ids = now
