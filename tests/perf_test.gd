extends Node
## Performance regression test (package Q1). Headless, a few minutes. It
## checks things that do NOT depend on how fast or busy this machine is:
##   * the heavy scenario (a grown Main Street at dinner: six players, a full
##     dining room, four helpers and the self-running burger line) stays
##     under fixed counts of nodes and objects, and its path searches per
##     game second stay few (nothing searches paths every frame);
##   * an idle restaurant, hosted online, sends next to nothing (bytes per
##     game second, from what the host would broadcast);
##   * one clock: forced slow frames (about 6 a second) and a long stall give
##     the day, a patty on the grill and a waiting guest exactly the game time
##     the players' movement gets, and a stall never costs more than the
##     engine's step cap; a tap shorter than a frame is not lost;
##   * PerfProbe is off in a normal game and nearly free.
## No wall-clock assertions. docs/dev/PERFORMANCE.md explains the limits.
## Run: tools/dev/gd.sh test perf_test   (--only=<name> runs just those)

const TU := preload("res://tests/test_util.gd")
const AD := preload("res://tests/autodiner_layout.gd")

## Limits for the heavy scenario (measured: about 2,000 nodes, 5,800
## objects, 5 path searches per game second; the limits leave room for
## content to grow, not for a leak or a search every frame).
const MAX_NODES := 3500
const MAX_OBJECTS := 11000
const MAX_PATHS_PER_S := 30.0
## An idle hosted restaurant: bytes per game second the host would send to
## each joiner (measured about 60-150 B/s: the clock and a heartbeat).
const MAX_IDLE_BYTES_PER_S := 1500.0

var failures := 0
var checks := 0
var main: Node
var w: GameWorld
var _log: Array[String] = []
var _only := ""
var _slow_ms := 0
var _phys := 0.0
var _proc := 0.0


func _ready() -> void:
	Saves.active_slot = "perf_test"
	Settings.autosave = false
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--only="):
			_only = a.substr(7)
	Saves.delete()
	Engine.time_scale = 1.0
	process_priority = -1000
	main = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await get_tree().process_frame
	var tests := [t_probe_off, t_clock, t_tap, t_heavy, t_idle_net]
	for t in tests:
		if _only == "" or String(t.get_method()).contains(_only):
			await t.call()
	print("")
	print("==== %d checks, %d failures ====" % [checks, failures])
	for l in _log:
		print(l)
	PerfProbe.on = false
	Saves.delete()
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


func _physics_process(delta: float) -> void:
	_phys += delta


func _process(delta: float) -> void:
	_proc += delta
	if _slow_ms > 0:
		OS.delay_usec(_slow_ms * 1000)


func _open(loc := "main_street", fmt := "diner") -> void:
	main.start_offline(false, {"location": loc, "format": fmt})
	await TU.until(get_tree(), func(): return GameWorld.current != null and not GameWorld.current.players().is_empty(), 30.0, "the restaurant to open")
	w = GameWorld.current
	w.day.auto_open = false


# -----------------------------------------------------------------------------
# The sampling switch
# -----------------------------------------------------------------------------

func t_probe_off() -> void:
	print("[the sampling switch]")
	check(not PerfProbe.on, "PerfProbe is off in a normal game")
	PerfProbe.reset()
	var t0 := PerfProbe.t0()
	PerfProbe.add(&"x", t0)
	PerfProbe.count(&"y")
	check(t0 == 0 and PerfProbe.totals.is_empty() and PerfProbe.counts.is_empty(), "with it off, probes store nothing")


# -----------------------------------------------------------------------------
# One clock
# -----------------------------------------------------------------------------

## Game seconds of grilling the patty has had (its cook value over the rate).
func _cook_s(patty: FoodItem, grill: Fixture) -> float:
	if patty == null or not is_instance_valid(patty):
		return 0.0
	var ck := grill.get_component("Cooker") as Cooker
	return patty.cook / maxf(patty.def.cook_profile.rate * ck.speed * Stats.mul_of(w, &"cook_speed"), 0.0001)


func _wait_s(g: CustomerGroup) -> float:
	return g._wait_total - g._wait_left if g else 0.0


## One window: {phys, proc, day, cook, wait, walk} in game seconds.
func _window(seconds: float, slow_ms: int, patty: FoodItem, grill: Fixture, g: CustomerGroup, p: PlayerCharacter) -> Dictionary:
	var c0 := _cook_s(patty, grill)
	var g0 := _wait_s(g)
	var d0 := w.day.elapsed
	var x0 := p.global_position.x
	_phys = 0.0
	_proc = 0.0
	_slow_ms = slow_ms
	var frames0 := Engine.get_process_frames()
	var steps0 := Engine.get_physics_frames()
	await TU.sim(get_tree(), seconds)
	_slow_ms = 0
	var frames := maxi(Engine.get_process_frames() - frames0, 1)
	return {"phys": _phys, "proc": _proc, "day": w.day.elapsed - d0, "cook": _cook_s(patty, grill) - c0, "wait": _wait_s(g) - g0,
		"steps_per_frame": float(Engine.get_physics_frames() - steps0) / frames}


func t_clock() -> void:
	print("[one clock: slow frames and a long stall]")
	await _open()
	w.debug_command("start_service", [])
	w.customers.schedule.clear()
	w.customers.clear_all()
	var grill: Fixture = w.grid.fixtures_of(&"grill")[0]
	var s := grill.slot(0)
	if s.item:
		w.despawn(s.item)
	var patty := w.spawn_item(&"patty", {}, {"slot": [grill.net_id, 0]}) as FoodItem
	var g := w.customers.spawn_group(Content.archetype(&"regular_folks"), true)
	var p: PlayerCharacter = w.players()[0]
	await TU.sim(get_tree(), 0.5)
	var fast := await _window(2.0, 0, patty, grill, g, p)
	# About 6 frames a second: each frame needs 9-10 steps, the engine runs 8.
	var slow := await _window(2.0, 150, patty, grill, g, p)
	check(slow["steps_per_frame"] > 6.0, "the slow window really was slow (%.1f physics steps a frame)" % slow["steps_per_frame"])
	for k in ["day", "cook", "wait"]:
		var rf: float = fast[k] / maxf(fast["phys"], 0.001)
		var rs: float = slow[k] / maxf(slow["phys"], 0.001)
		check(absf(rf - rs) < 0.02 and rf > 0.1, "%s advances with the players' clock at any frame rate (%.3f per game second fast, %.3f slow)" % [k, rf, rs])
	check(absf(slow["proc"] - slow["phys"]) / slow["phys"] < 0.1, "_process and _physics_process got the same game time on slow frames (%.2f / %.2f s)" % [slow["proc"], slow["phys"]])
	# A long stall: one 1.2 s frame.
	var steps0 := Engine.get_physics_frames()
	var d0 := w.day.elapsed
	var c0 := _cook_s(patty, grill)
	await get_tree().process_frame
	_slow_ms = 1200
	await get_tree().process_frame
	_slow_ms = 0
	await get_tree().process_frame
	var steps := Engine.get_physics_frames() - steps0
	var cap := Engine.max_physics_steps_per_frame
	check(steps <= cap + 3, "a 1.2 s stall costs at most the step cap (%d steps over three frames, cap %d)" % [steps, cap])
	check(w.day.elapsed - d0 <= (cap + 3) * TU.step() + 0.001 and _cook_s(patty, grill) - c0 <= (cap + 3) * TU.step() + 0.01,
		"the day and the grill lost no more than that to the stall (day %.2f s, grill %.2f s)" % [w.day.elapsed - d0, _cook_s(patty, grill) - c0])
	check(GameClock.catchup() >= 1.0 and GameClock.catchup() <= GameClock.MAX_FRAME / (float(cap) / Engine.physics_ticks_per_second) + 0.001, "a client's catch-up is bounded (%.2f)" % GameClock.catchup())


## A press and release inside one frame (a quick tap on a slow machine) is
## still seen by the next physics step.
func t_tap() -> void:
	print("[a tap shorter than a frame]")
	if w == null:
		await _open()
	var codes: Array = Inputs.binding_codes(Inputs.KB_A, "grab")
	if codes.is_empty():
		check(false, "player one has a GRAB key")
		return
	var down := InputEventKey.new()
	down.physical_keycode = int(codes[0])
	down.pressed = true
	var up := down.duplicate() as InputEventKey
	up.pressed = false
	await get_tree().process_frame
	Input.parse_input_event(down)
	Input.parse_input_event(up)
	Input.flush_buffered_events()
	check(not Input.is_physical_key_pressed(int(codes[0])), "the key is already up again")
	await get_tree().physics_frame
	check(Inputs.read(Inputs.KB_A)["grab"], "the next physics step still sees the GRAB press")
	await get_tree().physics_frame
	await get_tree().physics_frame
	check(not Inputs.read(Inputs.KB_A)["grab"], "and only that step: it is not held down after")


# -----------------------------------------------------------------------------
# The heavy scenario
# -----------------------------------------------------------------------------

func t_heavy() -> void:
	print("[the heavy scenario: counts]")
	TU.fast_time(4.0)
	seed(4242)
	await _open()
	AD.unlock_all(w)
	AD.grow(w)
	w.economy.money = 100000.0
	w.orders.learn(&"burger")
	w.orders.set_on_menu(&"burger", true)
	var menu: Array[StringName] = [&"burger"]
	RecipeManager.menu = menu
	var built := AD.build_diner(w)
	check(not built.is_empty(), "the self-running line fits")
	for st in [&"waiter", &"busser", &"dish_hand", &"stocker"]:
		w.staff.hire(st)
	while w.players().size() < 6:
		w.add_local_player(Inputs.PAD_BASE + 10 + w.players().size())
	var ps := w.players()
	for i in ps.size():
		(ps[i] as PlayerCharacter).input_override = true
	w.debug_command("start_service", [])
	w.day.held = true
	var archs := [&"regular_folks", &"family", &"work_crew", &"date", &"business", &"tourists"]
	for k in w.customers.table_count() + 2:
		w.customers.spawn_group(Content.archetype(archs[k % archs.size()]), true)
	await TU.sim(get_tree(), 10.0)
	PerfProbe.reset()
	PerfProbe.on = true
	var t := 0.0
	var peak_nodes := 0
	var peak_objects := 0
	while t < 30.0:
		for i in ps.size():
			var a := t * (0.6 + 0.13 * i) + i
			(ps[i] as PlayerCharacter).set_input(Vector2(sin(a), cos(a * 0.7)).normalized() * 0.8, false, false, false, false)
		await TU.sim(get_tree(), 0.5)
		t += 0.5
		if int(t * 2.0) % 6 == 0:
			var n := 0
			for gr in w.customers.groups:
				if gr.state != CustomerGroup.State.LEAVING:
					n += 1
			if n < w.customers.table_count():
				w.customers.spawn_group(Content.archetype(archs[randi() % archs.size()]), true)
		peak_nodes = maxi(peak_nodes, int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)))
		peak_objects = maxi(peak_objects, int(Performance.get_monitor(Performance.OBJECT_COUNT)))
	PerfProbe.on = false
	var paths := float(PerfProbe.counts.get(&"nav.paths", 0)) / t
	var guests := 0
	for gr in w.customers.groups:
		guests += gr.members.size()
	print("  (heavy: %d players, %d guests, %d staff, %d fixtures)" % [w.players().size(), guests, w.staff.workers().size(), w.grid.all_fixtures().size()])
	check(guests >= 12, "the dining room is busy (%d guests)" % guests)
	check(peak_nodes < MAX_NODES, "nodes stay under %d (peak %d)" % [MAX_NODES, peak_nodes])
	check(peak_objects < MAX_OBJECTS, "objects stay under %d (peak %d)" % [MAX_OBJECTS, peak_objects])
	check(int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)) == 0, "no orphan nodes (%d)" % int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)))
	check(paths < MAX_PATHS_PER_S, "path searches stay few: %.1f per game second (limit %.0f)" % [paths, MAX_PATHS_PER_S])
	check(int(PerfProbe.counts.get(&"nav.rebuilds", 0)) <= 2, "the walking grid is not rebuilt while nothing is built (%d)" % int(PerfProbe.counts.get(&"nav.rebuilds", 0)))
	TU.slow_time()


# -----------------------------------------------------------------------------
# An idle restaurant online
# -----------------------------------------------------------------------------

func t_idle_net() -> void:
	print("[an idle hosted restaurant]")
	main.return_to_menu()
	await get_tree().process_frame
	Net.sim_measure = true
	main.start_host({"location": "main_street", "format": "diner"})
	await TU.until(get_tree(), func(): return GameWorld.current != null and not GameWorld.current.players().is_empty(), 30.0, "the hosted restaurant")
	w = GameWorld.current
	if not Net.is_hosting():
		check(false, "could host on this machine (%s)" % Net.host_error)
		return
	w.day.auto_open = false
	await TU.sim(get_tree(), 3.0)
	Net.traffic.clear()
	await TU.sim(get_tree(), 10.0)
	var total := 0
	var kinds := []
	for k in Net.traffic:
		total += int(Net.traffic[k])
		kinds.push_back("%s %d" % [k, int(Net.traffic[k])])
	var per_s := total / 10.0
	print("  (idle broadcasts in 10 game s: %s)" % ", ".join(kinds))
	check(per_s < MAX_IDLE_BYTES_PER_S, "an idle restaurant sends little: %.0f bytes per game second (limit %.0f)" % [per_s, MAX_IDLE_BYTES_PER_S])
	Net.sim_measure = false
	main.return_to_menu()
	await get_tree().process_frame
