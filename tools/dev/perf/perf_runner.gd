extends Node
## Performance harness (package Q1). Builds one fixed, seeded, heavy scenario,
## lets it settle, then measures every frame for a while and writes a JSON
## report (and one PERF line). Run it through tools/dev/perf/perf.sh, which
## repeats runs and summarises them; docs/dev/PERFORMANCE.md explains the
## numbers and what they cannot tell you.
##
##   godot --headless --path . res://tools/dev/perf/perf_runner.tscn -- --scenario=rush [options]
##
## Scenarios (--scenario=):
##   street   Main Street day 1, one player, the first guests of the day
##   rush     Main Street grown as far as it goes, dinner rush: 6 players,
##            a full dining room, four helpers and the self-running burger
##            line (tests/autodiner_layout.gd)
##   train    the same on the Dining Car Express (coffee-shop line), moving,
##            through a tunnel
##   station  the same on the Orbital Galley (bar line) during a gravity hiccup
##   net      a 4-player online session: --net-host (2 players here) or
##            --net-client (2 players there), Main Street service
##   days     --days=N whole days played by the soak bots, one sample per day
##            (node, object, orphan and memory counts: the long-session check)
## Options:
##   --warm=S       real seconds to let it settle before measuring (default 8)
##   --seconds=S    real seconds measured (default 20)
##   --fps=N        cap the frame rate (Engine.max_fps, default 60; 0 = none)
##   --slow=MS      burn MS of extra CPU in every frame (a slow machine)
##   --probe        sample the game's own PerfProbe timers (per system)
##   --attribute    also time every _process/_physics_process by script
##                  (adds its own overhead: read shares, not totals)
##   --quality=P    graphics preset for rendered runs (low/medium/high/ultra)
##   --json=PATH    where the report goes (default: print only)
##   --seed=N       shifts the scenario's seed

const TU := preload("res://tests/test_util.gd")
const AD := preload("res://tests/autodiner_layout.gd")

var scenario := "rush"
var warm := 8.0
var seconds := 20.0
var fps := 60
var slow_ms := 0.0
var slow_client_ms := 0.0      ## --slow-client=MS: only the online client is slow
var walk_test := false         ## --walk: the first bot walks to and fro at full stick (speed check)
var _walk_dist := 0.0
var _walk_last := Vector3.INF
var _walk_dir := 1.0
var _walk_t := 0.0
var probe := false
var attribute := false
var quality := ""
var json_path := ""
var seed_shift := 0
var days := 10
var is_host := false
var is_client := false

var main: Node
var w: GameWorld
var _start: _FrameStart
var _end: _FrameEnd
var _bots: Array = []          ## players driven by the harness
var _t := 0.0                  ## real seconds since the scenario was built
var _measuring := false
var _frames: Array = []        ## per-frame rows
var _events: Array = []        ## [frame index, text]: what happened (phase changes...)
var _attr := {}                ## script key -> total microseconds while measuring
var _attr_n := {}              ## script key -> calls
var _spawn_t := 0.0
var _info := {}


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var kv := a.split("=", true, 1)
		var v: String = kv[1] if kv.size() > 1 else ""
		match kv[0]:
			"--scenario": scenario = v
			"--warm": warm = float(v)
			"--seconds": seconds = float(v)
			"--fps": fps = int(v)
			"--slow": slow_ms = float(v)
			"--slow-client": slow_client_ms = float(v)
			"--walk": walk_test = true
			"--no-catchup": GameClock.enabled = false
			"--probe": probe = true
			"--attribute": attribute = true
			"--quality": quality = v
			"--json": json_path = v
			"--seed": seed_shift = int(v)
			"--days": days = int(v)
			"--net-host": is_host = true
			"--net-client": is_client = true
	Settings.autosave = false
	if quality != "":
		Settings.set_value("quality_preset", quality)
	Settings.set_value("vsync", 0)
	Settings.set_value("max_fps", fps)
	Engine.max_fps = fps
	Saves.active_slot = "perf_%s%s" % [scenario, "_client" if is_client else ""]
	Saves.delete()
	seed(4242 + seed_shift)
	_start = _FrameStart.new()
	_start.runner = self
	_end = _FrameEnd.new()
	_end.runner = self
	add_child(_start)
	add_child(_end)
	main = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await get_tree().process_frame
	var ok: bool = await _build()
	if not ok:
		print("PERF FAIL: scenario %s could not be built" % scenario)
		_quit(1)
		return
	if scenario == "days":
		await _run_days()
		return
	if scenario == "hitches":
		await _run_hitches()
		return
	if scenario == "churn":
		await _run_churn()
		return
	PerfProbe.on = probe
	await _wait_real(warm)
	_begin_measure()
	await _wait_real(seconds)
	_measuring = false
	_report()
	if "--breakdown" in OS.get_cmdline_user_args() and DisplayServer.get_name() != "headless":
		await _breakdown()
	if is_host:
		await _wait_real(8.0)   # the client is still measuring
	_quit(0)


func _quit(code: int) -> void:
	PerfProbe.on = false
	Saves.delete()
	Engine.time_scale = 1.0
	get_tree().quit(code)


func _wait_real(sec: float) -> void:
	var t0 := Time.get_ticks_msec()
	while float(Time.get_ticks_msec() - t0) / 1000.0 < sec:
		await get_tree().process_frame


# -----------------------------------------------------------------------------
# Scenarios
# -----------------------------------------------------------------------------

func _build() -> bool:
	match scenario:
		"street": return await _build_street()
		"rush": return await _build_rush("main_street", "diner", [&"burger"])
		"train": return await _build_rush("express", "coffee_shop", [&"coffee", &"croissant"])
		"station": return await _build_rush("orbital", "bar", [&"beer", &"wings"])
		"net": return await _build_net()
		"days": return await _build_days()
		"hitches": return true
		"churn": return await _build_days()
	return false


func _start_place(loc: String, fmt: String) -> void:
	main.start_offline(false, {"location": loc, "format": fmt})
	await TU.until(get_tree(), func(): return GameWorld.current != null and not GameWorld.current.players().is_empty(), 30.0, "the restaurant to open")
	w = GameWorld.current


func _build_street() -> bool:
	await _start_place("main_street", "diner")
	w.day.auto_open = false
	w.debug_command("start_service", [])
	_bots = [w.players()[0]]
	return true


## A busy restaurant: grown, the place's self-running line, a full dining room
## (tables kept full by `_keep_full`), four helpers and six players.
func _build_rush(loc: String, fmt: String, menu: Array) -> bool:
	await _start_place(loc, fmt)
	w.day.auto_open = false
	AD.unlock_all(w)
	_info["expansions"] = AD.grow(w)
	w.economy.money = 100000.0
	for id in menu:
		w.orders.learn(StringName(id))
		w.orders.set_on_menu(StringName(id), true)
	var arr: Array[StringName] = []
	for id in menu:
		arr.push_back(StringName(id))
	RecipeManager.menu = arr
	var built := {}
	match loc:
		"main_street": built = AD.build_diner(w)
		"express": built = AD.build_cafe(w)
		"orbital": built = AD.build_bar(w)
	_info["line_parts"] = (built.get("parts", {}) as Dictionary).size()
	if built.is_empty():
		print("PERF: the machine line did not fit; measuring without it")
	for s in [&"waiter", &"busser", &"dish_hand", &"stocker"]:
		w.staff.hire(s)
	while w.players().size() < 6:
		w.add_local_player(Inputs.PAD_BASE + 10 + w.players().size())
	_bots = w.players()
	w.debug_command("start_service", [])
	# Dinner: the clock stands in the last rush hour of the day.
	var rush: Array = w.customers.rush_hours()
	if not rush.is_empty():
		var span := float(w.format.close_hour - w.format.open_hour)
		var hr := float(rush[rush.size() - 1]) + 0.3
		w.day.elapsed = w.format.service_seconds * (hr - w.format.open_hour) / span
	w.day.held = true
	_keep_full(true)
	match loc:
		"express":
			await _train_moving()
		"orbital":
			await TU.sim(get_tree(), 2.0)
			w.disasters.hazards.start(&"gravity_hiccup")
	_info["tables"] = w.customers.table_count()
	_info["fixtures"] = w.grid.all_fixtures().size()
	return true


## Waits for the train to be between stations, then calls a tunnel.
func _train_moving() -> void:
	var tl := w.theme_node as TrainLine
	if tl == null:
		return
	await TU.until(get_tree(), func(): return tl.state == TrainLine.State.MOVING, 120.0, "the train to move")
	w.disasters.hazards.start(&"tunnel")


## Keeps the dining room full: groups arrive whenever fewer are in than
## there are tables (plus a short queue).
func _keep_full(now := false) -> void:
	if w == null or w.customers == null or not Net.is_authority():
		return
	var target := maxi(w.customers.table_count(), 4) + 2
	var n := 0
	for g in w.customers.groups:
		if g.state != CustomerGroup.State.LEAVING:
			n += 1
	var archs := [&"regular_folks", &"family", &"work_crew", &"date", &"business", &"tourists", &"traveler"]
	var k := 0
	while n < target and k < (target if now else 1):
		var a := Content.archetype(archs[randi() % archs.size()])
		if a and w.customers.spawn_group(a, true):
			n += 1
		k += 1


func _build_net() -> bool:
	Net.sim_measure = true
	if is_host:
		main.start_host()
		w = GameWorld.current
		w.economy.setup_new(5000.0, 3.0)
		w.day.auto_open = false
		w.debug_command("start_service", [])
		w.day.held = true
		for s in [&"waiter", &"busser", &"dish_hand"]:
			w.staff.hire(s)
		w.add_local_player(Inputs.PAD_BASE + 11)
		_keep_full(true)
		var joined := await TU.until(get_tree(), func(): return w.players().size() >= 4, 240.0, "the client's two players")
		_bots = w.players().filter(func(p): return p.is_local())
		_info["peers"] = Net.ready_peers().size()
		return joined
	# The client: joins, a second person on this machine joins too.
	await _wait_real(2.0)
	main.start_join("127.0.0.1")
	if not await TU.until(get_tree(), func(): return GameWorld.current != null, 240.0, "the world from the host"):
		return false
	w = GameWorld.current
	await TU.until(get_tree(), func(): return w.players().any(func(p): return p.is_local()), 60.0, "our player")
	Inputs.device_join_requested.emit(Inputs.KB_B)
	await TU.until(get_tree(), func(): return w.players().filter(func(p): return p.is_local()).size() >= 2, 60.0, "the couch player")
	_bots = w.players().filter(func(p): return p.is_local())
	return true


func _build_days() -> bool:
	await _start_place("main_street", "diner")
	w.economy.earn(2000.0, "perf")
	w.staff.hire(&"dish_hand")
	_bots = []
	return true


# -----------------------------------------------------------------------------
# Driving the players (seeded: the same walk every run)
# -----------------------------------------------------------------------------

var _rng := RandomNumberGenerator.new()
var _plans := {}               ## player -> {"path": Array[Vector3], "wait": s, "push": Vector2}


## Players walk like people in a kitchen: along a path to somewhere in the
## building, stop there and work for a moment (a few keep leaning on the
## counter in front of them), dash now and then, then go somewhere else.
func _drive(delta: float) -> void:
	_t += delta
	if _plans.is_empty():
		_rng.seed = 777 + seed_shift
	for i in _bots.size():
		var p = _bots[i]
		if not is_instance_valid(p):
			continue
		p.input_override = true
		var pl: Dictionary = _plans.get(p, {})
		if pl.is_empty():
			pl = {"path": [], "wait": _rng.randf_range(0.0, 1.5), "push": Vector2.ZERO, "stuck": 0.0}
			_plans[p] = pl
		var mv := Vector2.ZERO
		var path: Array = pl["path"]
		if float(pl["wait"]) > 0.0:
			pl["wait"] = float(pl["wait"]) - delta
			mv = pl["push"]
			if float(pl["wait"]) <= 0.0:
				pl["path"] = _bot_path(p)
				pl["stuck"] = 0.0
		elif path.is_empty():
			pl["wait"] = _rng.randf_range(0.8, 3.0)
			var f: Vector3 = p.facing_dir()
			pl["push"] = Vector2(f.x, f.z) * 0.7 if _rng.randf() < 0.25 else Vector2.ZERO
		else:
			var to: Vector3 = (path[0] as Vector3) - p.global_position
			to.y = 0.0
			if to.length() < 0.25:
				path.remove_at(0)
			else:
				mv = Vector2(to.x, to.z).normalized()
			pl["stuck"] = float(pl["stuck"]) + delta
			if float(pl["stuck"]) > 12.0:
				pl["path"] = []
		if walk_test and i == 0:
			# To and fro along the street at full stick, turning every 0.5 s.
			_walk_t += delta
			if _walk_t > 0.5:
				_walk_t = 0.0
				_walk_dir = -_walk_dir
			mv = Vector2(_walk_dir, 0.0)
			if _measuring and _walk_last != Vector3.INF:
				var d: Vector3 = p.global_position - _walk_last
				d.y = 0.0
				_walk_dist += d.length()
			_walk_last = p.global_position
			p.set_input(mv, false, false, false, false)
			continue
		p.set_input(mv, false, false, false, mv != Vector2.ZERO and _rng.randf() < 0.004)
	if scenario in ["rush", "train", "station"] or (scenario == "net" and is_host):
		_spawn_t -= delta
		if _spawn_t <= 0.0:
			_spawn_t = 2.0
			_keep_full()


## A path to a random walkable cell of the building (not counted as the
## game's own path searches).
func _bot_path(p: Node3D) -> Array:
	var g := w.grid
	var r := g.building_bounds()
	for k in 30:
		var c := Vector2i(_rng.randi_range(r.position.x, r.end.x - 1), _rng.randi_range(r.position.y, r.end.y - 1))
		if g.is_building(c) and g.walkable(c):
			var was := PerfProbe.on
			PerfProbe.on = false
			var path: Array = g.nav.find_path(p.global_position, c)
			PerfProbe.on = was
			if not path.is_empty():
				return path
	return []


func _physics_process(delta: float) -> void:
	if w != null and is_instance_valid(w) and scenario != "days":
		_drive(delta)


# -----------------------------------------------------------------------------
# Measuring
# -----------------------------------------------------------------------------

func _begin_measure() -> void:
	_frames.clear()
	_events.clear()
	_attr.clear()
	_attr_n.clear()
	PerfProbe.reset()
	if Net.is_online() and Net.sim():
		Net.sim().reset_counters()
		Net.traffic.clear()
	_info["bytes0_t"] = Time.get_ticks_msec()
	_cpu0 = _cpu_ticks()
	_frames0 = Engine.get_process_frames()
	_measuring = true
	_end.phase0 = w.day.phase if w and w.day else -1


## Called by _FrameEnd at the end of every frame.
func on_frame(busy_us: int, proc_us: int, phys_us: int, phys_scripts_us: int, steps: int) -> void:
	_frame_busy = busy_us / 1000.0
	var sl := slow_ms if slow_client_ms <= 0.0 or not is_client else slow_client_ms
	if sl > 0.0:
		OS.delay_usec(int(sl * 1000.0))
	if not _measuring:
		PerfProbe.frame_reset()
		return
	var row := {
		"busy": busy_us,
		"proc": proc_us,
		"phys": phys_us,
		"phys_scripts": phys_scripts_us,
		"steps": steps,
	}
	if probe and not PerfProbe.frame.is_empty():
		row["probe"] = PerfProbe.frame.duplicate()
	PerfProbe.frame_reset()
	_frames.push_back(row)
	if w and is_instance_valid(w) and w.day and w.day.phase != _end.phase0:
		_events.push_back([_frames.size() - 1, "phase %s" % w.day.phase_key()])
		_end.phase0 = w.day.phase


static func _pct(sorted: Array, q: float) -> float:
	if sorted.is_empty():
		return 0.0
	var i := clampi(int(ceil(q * sorted.size())) - 1, 0, sorted.size() - 1)
	return float(sorted[i])


func _stats_of(key: String) -> Dictionary:
	var vals := []
	for f in _frames:
		vals.push_back(float(f[key]))
	vals.sort()
	var s := 0.0
	for v in vals:
		s += v
	var n := maxi(vals.size(), 1)
	return {"mean": s / n / 1000.0, "p50": _pct(vals, 0.5) / 1000.0, "p95": _pct(vals, 0.95) / 1000.0, "p99": _pct(vals, 0.99) / 1000.0, "max": (vals[vals.size() - 1] / 1000.0) if not vals.is_empty() else 0.0}


func _report() -> void:
	var rep := {
		"scenario": scenario + ("_host" if is_host else ("_client" if is_client else "")),
		"frames": _frames.size(),
		"seconds": seconds,
		"fps_cap": fps,
		"headless": DisplayServer.get_name() == "headless",
		"quality": Settings.get_value("quality_preset"),
		"busy_ms": _stats_of("busy"),
		"process_ms": _stats_of("proc"),
		"physics_ms": _stats_of("phys"),
		"physics_scripts_ms": _stats_of("phys_scripts"),
		"physics_step_ms": {"mean": _sum("phys") / maxf(_sum("steps"), 1.0) / 1000.0, "p99": _stats_of("phys")["p99"]},
		"steps_per_frame": float(_sum("steps")) / maxf(_frames.size(), 1.0),
		"cpu_ms_per_frame": (float(_cpu_ticks() - _cpu0) * 10.0 / maxf(Engine.get_process_frames() - _frames0, 1.0)) if _cpu0 >= 0 else -1.0,
		"fps": _frames.size() / maxf(seconds, 0.001),
		"nodes": Performance.get_monitor(Performance.OBJECT_NODE_COUNT),
		"objects": Performance.get_monitor(Performance.OBJECT_COUNT),
		"orphans": Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT),
		"resources": Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT),
		"memory_mb": Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0,
		"entities": w.entities.size() if w else 0,
		"players": w.players().size() if w else 0,
		"guests": _guests(),
		"info": _info,
		"walk_speed_ratio": (_walk_dist / maxf(seconds, 0.001) / PlayerCharacter.WALK_SPEED) if walk_test else -1.0,
		"hazard": ("%s phase %d" % [w.disasters.hazards.id, w.disasters.hazards.phase]) if w and w.disasters and w.disasters.hazards else "",
		"train": (TrainLine.State.keys()[(w.theme_node as TrainLine).state]) if w and w.theme_node is TrainLine else "",
		"events": _events,
	}
	if DisplayServer.get_name() != "headless":
		rep["draw_calls"] = Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
		rep["primitives"] = Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)
		rep["render_objects"] = Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME)
		rep["video_mem_mb"] = Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0
	if probe:
		var per := {}
		for k in PerfProbe.totals:
			per[String(k)] = float(PerfProbe.totals[k]) / maxf(_frames.size(), 1.0) / 1000.0
		rep["probe_ms_per_frame"] = per
		var cn := {}
		for k in PerfProbe.counts:
			cn[String(k)] = float(PerfProbe.counts[k]) / maxf(seconds, 0.001)
		rep["counts_per_s"] = cn
	if attribute:
		var at := {}
		for k in _attr:
			at[String(k)] = {"ms_per_frame": float(_attr[k]) / maxf(_frames.size(), 1.0) / 1000.0, "calls_per_frame": float(_attr_n[k]) / maxf(_frames.size(), 1.0)}
		rep["attribute"] = at
	if Net.is_online() and Net.sim():
		var el := maxf(float(Time.get_ticks_msec() - int(_info["bytes0_t"])) / 1000.0, 0.001)
		rep["net_bytes_per_s"] = {"sent": Net.sim().total_out() / el, "received": Net.sim().total_in() / el}
		var tr := {}
		for k in Net.traffic:
			tr[String(k)] = float(Net.traffic[k]) / el
		rep["net_traffic_per_s"] = tr
	# The worst frames and what was going on.
	var idx := range(_frames.size())
	idx.sort_custom(func(a, b): return _frames[a]["busy"] > _frames[b]["busy"])
	var worst := []
	for i in mini(5, idx.size()):
		var f: Dictionary = _frames[idx[i]]
		var top := {}
		if f.has("probe"):
			top = f["probe"]
		worst.push_back({"frame": idx[i], "busy_ms": f["busy"] / 1000.0, "steps": f["steps"], "probe": top})
	rep["worst"] = worst
	var b: Dictionary = rep["busy_ms"]
	print("PERF scenario=%s frames=%d fps=%.0f mean=%.2f p95=%.2f p99=%.2f max=%.2f physics=%.2f (scripts %.2f) process=%.2f steps/frame=%.2f nodes=%d objects=%d orphans=%d mem=%.0fMB%s" % [rep["scenario"], _frames.size(), rep["fps"], b["mean"], b["p95"], b["p99"], b["max"], rep["physics_ms"]["mean"], rep["physics_scripts_ms"]["mean"], rep["process_ms"]["mean"], rep["steps_per_frame"], rep["nodes"], rep["objects"], rep["orphans"], rep["memory_mb"], (" draw_calls=%d primitives=%d" % [rep["draw_calls"], rep["primitives"]]) if rep.has("draw_calls") else ""])
	if json_path != "":
		var f := FileAccess.open(json_path, FileAccess.WRITE)
		if f:
			f.store_string(JSON.stringify(rep, "  "))
			f.close()


## Rendered: what each part of the world costs to draw (hidden one at a
## time: draw calls and primitives that go away).
func _breakdown() -> void:
	var base := await _draw_counts()
	var parts := {"people": w.actors_root, "fixtures": w.fixtures_root, "items": w.items_root, "building": w.builder, "effects": w.effects_root}
	if w.theme_node:
		parts["place extras"] = w.theme_node
	for k in parts:
		var n: Node3D = parts[k]
		if n == null:
			continue
		n.visible = false
		var c := await _draw_counts()
		n.visible = true
		print("PERF DRAW %-13s draw calls %5d  primitives %7d" % [k, base[0] - c[0], base[1] - c[1]])
	print("PERF DRAW %-13s draw calls %5d  primitives %7d" % ["all", base[0], base[1]])


func _draw_counts() -> Array:
	for i in 3:
		await RenderingServer.frame_post_draw
	var dc := 0.0
	var pr := 0.0
	for i in 4:
		await RenderingServer.frame_post_draw
		dc += Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
		pr += Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)
	return [dc / 4.0, pr / 4.0]


var _cpu0 := -1
var _frames0 := 0


## CPU time this process has used (all its threads), in clock ticks, from
## /proc/self/stat (Linux); -1 elsewhere. Unlike wall time it hardly
## changes when other programs share the machine.
static func _cpu_ticks() -> int:
	var f := FileAccess.open("/proc/self/stat", FileAccess.READ)
	if f == null:
		return -1
	var txt := f.get_as_text()
	var parts := txt.substr(txt.rfind(")") + 2).split(" ")
	if parts.size() < 13:
		return -1
	return int(parts[11]) + int(parts[12])


func _sum(key: String) -> float:
	var s := 0.0
	for f in _frames:
		s += float(f[key])
	return s


func _guests() -> int:
	if w == null or w.customers == null:
		return 0
	var n := 0
	for g in w.customers.groups:
		n += g.members.size()
	return n


# -----------------------------------------------------------------------------
# Hitches: what the frames cost when something big happens
# -----------------------------------------------------------------------------

var _frame_busy := 0.0     ## ms of the last frame (kept even when not measuring)
var _hitch := {}


## The worst frame (busy ms) among the next `frames` frames.
func _worst_next(frames := 6) -> float:
	var worst := 0.0
	for i in frames:
		await get_tree().process_frame
		worst = maxf(worst, _frame_busy)
	return worst


func _note(what: String, call_ms: float, frame_ms: float) -> void:
	_hitch[what] = {"call_ms": snappedf(call_ms, 0.01), "worst_frame_ms": snappedf(frame_ms, 0.01)}
	print("PERF HITCH %-34s call %8.2f ms   worst frame %8.2f ms" % [what, call_ms, frame_ms])


func _run_hitches() -> void:
	var warm := "--prewarm" in OS.get_cmdline_user_args()
	if warm:
		# What the loading card does before the restaurant opens.
		var t0w := Time.get_ticks_usec()
		var pw := Prewarm.new()
		Prewarm.content_steps(pw)
		pw.run_all()
		print("PERF HITCH prewarm (content): %d steps, %.0f ms" % [pw.size(), (Time.get_ticks_usec() - t0w) / 1000.0])
	var models := {}
	# First appearance of every model (built on first use, then cached).
	var keys := {}
	for d in Content.items.values():
		for k in [d.model, d.base_model]:
			if k != &"":
				keys[k] = true
	for d in Content.fixtures.values():
		if d.model != &"":
			keys[d.model] = true
	var total := 0.0
	for k in keys:
		var t0 := Time.get_ticks_usec()
		Models.mesh(k)
		var ms := (Time.get_ticks_usec() - t0) / 1000.0
		models[String(k)] = ms
		total += ms
	var top := models.keys()
	top.sort_custom(func(a, b): return models[a] > models[b])
	print("PERF HITCH models: %d keys, %.0f ms to build them all; slowest: %s" % [keys.size(), total, ", ".join(top.slice(0, 8).map(func(k): return "%s %.1f" % [k, models[k]]))])
	_hitch["models_total_ms"] = total
	_hitch["models_slowest"] = top.slice(0, 10).map(func(k): return [k, models[k]])
	# A world to make things happen in: grown Main Street with its line.
	await _build_rush("main_street", "diner", [&"burger"])
	if warm:
		var t1w := Time.get_ticks_usec()
		var pw2 := Prewarm.new()
		Prewarm.world_steps(pw2, w)
		pw2.run_all()
		print("PERF HITCH prewarm (world): %d steps, %.0f ms" % [pw2.size(), (Time.get_ticks_usec() - t1w) / 1000.0])
	w.day.held = false
	await _wait_real(3.0)
	var t := 0.0
	# New guests: each is a new look (a mesh assembled for them).
	var t0 := Time.get_ticks_usec()
	var g := w.customers.spawn_group(Content.archetype(&"family"), true)
	_note("a new group of guests", (Time.get_ticks_usec() - t0) / 1000.0, await _worst_next())
	# Panels.
	var p: PlayerCharacter = w.players()[0]
	t0 = Time.get_ticks_usec()
	Events.catalog_requested.emit(p, "")
	_note("the catalog opens (first time)", (Time.get_ticks_usec() - t0) / 1000.0, await _worst_next())
	if w.hud and w.hud.catalog:
		w.hud.catalog.close()
	await _wait_real(0.5)
	t0 = Time.get_ticks_usec()
	Events.catalog_requested.emit(p, "")
	_note("the catalog opens (again)", (Time.get_ticks_usec() - t0) / 1000.0, await _worst_next())
	if w.hud and w.hud.catalog:
		w.hud.catalog.close()
	if w.hud and w.hud.recipe_book:
		t0 = Time.get_ticks_usec()
		w.hud.recipe_book.open()
		_note("the recipe book opens", (Time.get_ticks_usec() - t0) / 1000.0, await _worst_next())
		w.hud.recipe_book.close()
	await _wait_real(0.5)
	# A late joiner's snapshot (host side): every entity's record, encoded.
	t0 = Time.get_ticks_usec()
	var recs := []
	for id in w.entities:
		var e = w.entities[id]
		if is_instance_valid(e):
			recs.push_back(w.replicator.record(e))
	var bytes := var_to_bytes(recs).size()
	_note("late joiner snapshot (%d entities, %d KB)" % [recs.size(), bytes / 1024], (Time.get_ticks_usec() - t0) / 1000.0, 0.0)
	# The end of service, the results, the evening, the next morning.
	w.customers.clear_all()
	w.day.elapsed = w.format.service_seconds
	_note("service ends (closing)", 0.0, await _worst_next(10))
	await TU.until(get_tree(), func(): return w.day.can_finish_day() or w.day.phase != GameConst.Phase.CLOSING, 60.0, "the last guests to go")
	if w.day.phase == GameConst.Phase.CLOSING:
		t0 = Time.get_ticks_usec()
		w.day.finish_day()
		_note("the day's results (autosave)", (Time.get_ticks_usec() - t0) / 1000.0, await _worst_next(10))
	if w.day.phase == GameConst.Phase.RESULTS:
		t0 = Time.get_ticks_usec()
		w.day.continue_from_results()
		_note("the evening (autosave)", (Time.get_ticks_usec() - t0) / 1000.0, await _worst_next(10))
	if w.day.phase == GameConst.Phase.EVENING:
		t0 = Time.get_ticks_usec()
		w.day.start_next_day()
		_note("day rollover: the next morning", (Time.get_ticks_usec() - t0) / 1000.0, await _worst_next(10))
	# An explicit save at the safe point, in its parts.
	if Saves.can_save_now(w):
		t0 = Time.get_ticks_usec()
		var data := w.make_save()
		var t1 := Time.get_ticks_usec()
		var text := JSON.stringify(data, "\t")
		var t2 := Time.get_ticks_usec()
		Saves.write_data(data)
		var t3 := Time.get_ticks_usec()
		print("PERF HITCH save: make_save %.1f ms, to text %.1f ms, write+verify %.1f ms (%d KB)" % [(t1 - t0) / 1000.0, (t2 - t1) / 1000.0, (t3 - t1) / 1000.0, text.length() / 1024])
		_hitch["save_parts_ms"] = [(t1 - t0) / 1000.0, (t2 - t1) / 1000.0, (t3 - t1) / 1000.0]
		_hitch["save_kb"] = text.length() / 1024
	# Opening service again: the doors, the first guests.
	t0 = Time.get_ticks_usec()
	w.day.open_restaurant()
	_note("service starts", (Time.get_ticks_usec() - t0) / 1000.0, await _worst_next(10))
	if json_path != "":
		var f := FileAccess.open(json_path, FileAccess.WRITE)
		if f:
			f.store_string(JSON.stringify({"scenario": "hitches", "hitches": _hitch}, "  "))
	_quit(0)


## Guests come and go (and dishes are made and thrown away) over and over,
## nothing else: memory and objects should not climb (--days=N rounds).
func _run_churn() -> void:
	w.debug_command("start_service", [])
	w.day.held = true
	for round in days:
		for k in 8:
			w.customers.spawn_group(Content.archetype([&"family", &"tourists", &"work_crew", &"regular_folks"][k % 4]), true)
		for k in 20:
			var d := w.spawn_item(&"dishware", {"p": 1, "c": [{"id": "bun", "ck": 0.0}, {"id": "patty", "ck": 0.5}]}, {"none": true})
			d.place_on_floor(Vector3(10 + k * 0.3, 0, 6))
		await TU.sim(get_tree(), 3.0)
		for e in w.entities.values():
			if is_instance_valid(e) and e is DishItem:
				w.despawn(e)
		w.customers.clear_all()
		for i in 20:
			await get_tree().process_frame
		print("PERF CHURN %d nodes=%d orphans=%d objects=%d resources=%d mem=%.2fMB" % [round, Performance.get_monitor(Performance.OBJECT_NODE_COUNT), Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT), Performance.get_monitor(Performance.OBJECT_COUNT), Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT), Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0])
	_quit(0)


# -----------------------------------------------------------------------------
# Long sessions: whole days with the soak bots
# -----------------------------------------------------------------------------

func _run_days() -> void:
	Engine.time_scale = 6.0
	var samples := []
	for d in days:
		await _play_day()
		# Let freed things go before counting.
		for i in 10:
			await get_tree().process_frame
		var s := {
			"day": w.day.day,
			"nodes": Performance.get_monitor(Performance.OBJECT_NODE_COUNT),
			"orphans": Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT),
			"objects": Performance.get_monitor(Performance.OBJECT_COUNT),
			"resources": Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT),
			"memory_mb": Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0,
			"entities": w.entities.size(),
			"money": w.economy.money,
			"save_kb": var_to_bytes(w.make_save()).size() / 1024.0,
		}
		var parts := {}
		for n in w.get_node("Systems").get_children():
			if n.has_method("save_data"):
				parts[String(n.name)] = var_to_bytes(n.save_data()).size() / 1024.0
		s["systems_kb"] = parts
		samples.push_back(s)
		print("PERF DAY %d nodes=%d orphans=%d objects=%d resources=%d mem=%.1fMB entities=%d save=%.0fKB %s" % [s["day"], s["nodes"], s["orphans"], s["objects"], s["resources"], s["memory_mb"], s["entities"], s["save_kb"], JSON.stringify(parts)])
	if json_path != "":
		var f := FileAccess.open(json_path, FileAccess.WRITE)
		if f:
			f.store_string(JSON.stringify({"scenario": "days", "samples": samples}, "  "))
	Engine.time_scale = 1.0
	_quit(0)


func _play_day() -> void:
	await TU.sim(get_tree(), 3.0)
	if w.day.phase == GameConst.Phase.MORNING:
		w.day.open_restaurant()
	if "--no-guests" in OS.get_cmdline_user_args():
		w.customers.schedule.clear()
		w.customers.clear_all()
		w.day.elapsed = w.format.service_seconds
	var p: PlayerCharacter = w.players()[0]
	p.input_override = true
	var guard := 0
	while (w.day.phase == GameConst.Phase.SERVICE or w.day.phase == GameConst.Phase.CLOSING) and guard < 4000:
		guard += 1
		await TU.sim(get_tree(), 1.0)
		_bot_step(p)
		if w.day.phase == GameConst.Phase.CLOSING and w.day.can_finish_day():
			w.day.finish_day()
	if w.day.phase == GameConst.Phase.RESULTS:
		w.day.continue_from_results()
	await TU.sim(get_tree(), 1.0)
	if w.day.phase == GameConst.Phase.EVENING:
		w.day.start_next_day()


## The soak test's helper bot (tests/soak_test.gd): takes orders, serves
## most dishes (spawning finished plates), clears tables into the sink.
func _bot_step(p: PlayerCharacter) -> void:
	for g in w.customers.groups.duplicate():
		if g.state == CustomerGroup.State.READY and randf() < 0.8:
			g.take_order(p)
		if g.state in [CustomerGroup.State.WAITING_FOOD, CustomerGroup.State.EATING]:
			for m in g.members:
				for o in m.orders:
					if o.get("served", false) or o.get("bot_skip", false):
						continue
					if randf() < 0.25:
						o["bot_skip"] = true
						continue
					var r := Content.recipe(o["recipe"])
					var contents := []
					for id in r.required + o.get("extras", []):
						var d := Content.item(id)
						var ck := 0.0
						if d.cook_profile:
							ck = (d.cook_profile.stage_ends[d.cook_profile.perfect_stage - 1] + d.cook_profile.stage_ends[d.cook_profile.perfect_stage]) * 0.5
						contents.push_back({"id": String(id), "ck": ck})
					var dish: DishItem = w.spawn_item(&"dishware", {"p": 0 if r.container == "mug" else 1, "m": 1 if r.container == "mug" else 0, "c": contents})
					if p.held():
						w.despawn(p.take_held())
					p.hold(dish)
					if not g.serve(p, dish, m.seat_table) and p.held():
						w.despawn(p.take_held())
	for f in w.grid.all_fixtures():
		var st := f.get_component("SeatingTable") as SeatingTable
		if st and st.has_dirty_dishes() and randf() < 0.5:
			if p.held():
				w.despawn(p.take_held())
			p.global_position = f.global_position + Vector3(0, 0, 0.8)
			if st.query(p, GameConst.Verb.GRAB).size() > 0:
				st.perform(p, GameConst.Verb.GRAB, 0.0)
			var sinks := w.grid.fixtures_of(&"sink")
			if p.held() and not sinks.is_empty():
				var s := (sinks[0] as Fixture).get_component("Sink") as Sink
				if not s.auto_insert(p.held()):
					w.despawn(p.take_held())
		if st and st.messy and st.group() == null:
			st.messy = false
			f.mark_dirty()


# -----------------------------------------------------------------------------
# Attribution: every node's _process / _physics_process timed by script
# -----------------------------------------------------------------------------

var _cands_proc: Array = []
var _cands_phys: Array = []
var _scan_t := 0
var _reenable_proc: Array = []
var _reenable_phys: Array = []


func _script_key(n: Node) -> StringName:
	var s: Script = n.get_script()
	if s == null:
		return &""
	var gn := ""
	if s.has_method(&"get_global_name"):
		gn = String(s.call(&"get_global_name"))
	if gn == "":
		gn = s.resource_path.get_file().get_basename()
	return StringName(gn)


func _rescan() -> void:
	_cands_proc.clear()
	_cands_phys.clear()
	var stack: Array = [get_tree().root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		for c in n.get_children():
			stack.push_back(c)
		if n == self or n == _start or n == _end or n.get_script() == null:
			continue
		var k := _script_key(n)
		if n.has_method(&"_process"):
			_cands_proc.push_back([n, k])
		if n.has_method(&"_physics_process") and not (n is GameWorld):
			_cands_phys.push_back([n, k])


func attribute_process(delta: float) -> void:
	_scan_t -= 1
	if _scan_t <= 0:
		_scan_t = 30
		_rescan()
	for e in _cands_proc:
		var n = e[0]
		if not is_instance_valid(n) or not n.is_inside_tree() or not n.is_processing() or not n.can_process():
			continue
		var t0 := Time.get_ticks_usec()
		n.call(&"_process", delta)
		var dt := Time.get_ticks_usec() - t0
		if is_instance_valid(n) and n.is_processing():
			n.set_process(false)
			_reenable_proc.push_back(n)
		_attr[e[1]] = int(_attr.get(e[1], 0)) + dt
		_attr_n[e[1]] = int(_attr_n.get(e[1], 0)) + 1


func attribute_physics(delta: float) -> void:
	for e in _cands_phys:
		var n = e[0]
		if not is_instance_valid(n) or not n.is_inside_tree() or not n.is_physics_processing() or not n.can_process():
			continue
		var t0 := Time.get_ticks_usec()
		n.call(&"_physics_process", delta)
		var dt := Time.get_ticks_usec() - t0
		if is_instance_valid(n) and n.is_physics_processing():
			n.set_physics_process(false)
			_reenable_phys.push_back(n)
		var k := StringName("phys:" + String(e[1]))
		_attr[k] = int(_attr.get(k, 0)) + dt
		_attr_n[k] = int(_attr_n.get(k, 0)) + 1


func reenable_process() -> void:
	for n in _reenable_proc:
		if is_instance_valid(n):
			n.set_process(true)
	_reenable_proc.clear()


func reenable_physics() -> void:
	for n in _reenable_phys:
		if is_instance_valid(n):
			n.set_physics_process(true)
	_reenable_phys.clear()


func attributing() -> bool:
	return attribute and _measuring


## First in every frame and every physics step: marks the frame's start.
class _FrameStart extends Node:
	var runner
	var frame_start := 0
	var proc_start := 0
	var step_start := 0
	var phys_scripts := 0
	var steps := 0
	var _last_frame := -1

	func _init() -> void:
		process_priority = -1000000
		process_physics_priority = -1000000

	func _new_frame() -> void:
		var f := Engine.get_process_frames()
		if f != _last_frame:
			_last_frame = f
			frame_start = Time.get_ticks_usec()
			steps = 0
			phys_scripts = 0

	func _physics_process(delta: float) -> void:
		_new_frame()
		step_start = Time.get_ticks_usec()
		steps += 1
		if runner.attributing():
			runner.attribute_physics(delta)

	func _process(delta: float) -> void:
		_new_frame()
		proc_start = Time.get_ticks_usec()
		if runner.attributing():
			runner.attribute_process(delta)


## Last in every frame: the frame's busy time.
class _FrameEnd extends Node:
	var runner
	var phase0 := -1

	func _init() -> void:
		process_priority = 1000000
		process_physics_priority = 1000000

	func _physics_process(_delta: float) -> void:
		runner.reenable_physics()
		var st = runner._start
		st.phys_scripts += Time.get_ticks_usec() - st.step_start

	func _process(_delta: float) -> void:
		runner.reenable_process()
		var st = runner._start
		var now := Time.get_ticks_usec()
		runner.on_frame(now - st.frame_start, now - st.proc_start, st.proc_start - st.frame_start, st.phys_scripts, st.steps)
