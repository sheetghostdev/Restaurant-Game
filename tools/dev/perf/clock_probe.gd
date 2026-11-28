extends Node
## Clock probe (package Q1): does every gameplay clock advance by the same
## game time as player movement, whatever the frame rate? Plays a Main
## Street service and, for each forced frame rate (a slow machine is made by
## sleeping in every frame), measures over a window of real time:
##   physics  game seconds given to _physics_process (players, the day,
##            guests, cookers: GameWorld's tick)
##   process  game seconds given to _process (animations, effects)
##   timer    a scene-tree timer's seconds (create_timer, process clock)
##   day      how far the day clock moved (DayManager.elapsed)
##   cook     a patty on the grill, converted to seconds of grilling
##   wait     a queued guest's patience used, in seconds
##   walk     metres a player walked at full stick / walking speed
## and then one long hitch (a frame that takes --stall ms) to see how much
## game time it costs. Prints CLOCK lines; docs/dev/PERFORMANCE.md has the
## table.
##   tools/dev/gd.sh run res://tools/dev/perf/clock_probe.tscn -- [--fps=60,30,15,8,4] [--window=6] [--stall=2000]

const TU := preload("res://tests/test_util.gd")

var fps_list: Array = [60, 30, 15, 8, 4]
var window := 6.0
var stall_ms := 2000
var main: Node
var w: GameWorld
var p: PlayerCharacter
var grill: Fixture
var patty: FoodItem
var group: CustomerGroup
var _target_ms := 0.0          ## frame time to pad up to (0: as fast as it goes)
var _frame_t0 := 0
var _phys := 0.0
var _proc := 0.0
var _walked := 0.0
var _last_pos := Vector3.ZERO
var _dir := 1.0
var _stall_next := false
var results: Array = []


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--fps="):
			fps_list = []
			for s in a.substr(6).split(","):
				fps_list.push_back(int(s))
		elif a.begins_with("--window="):
			window = float(a.substr(9))
		elif a.begins_with("--stall="):
			stall_ms = int(a.substr(8))
	Settings.autosave = false
	Settings.set_value("vsync", 0)
	Settings.set_value("max_fps", 0)
	Engine.max_fps = 0
	Saves.active_slot = "clock_probe"
	Saves.delete()
	seed(99)
	process_priority = -1000
	process_physics_priority = -1000
	main = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await get_tree().process_frame
	main.start_offline(false, {"location": "main_street", "format": "diner"})
	await TU.until(get_tree(), func(): return GameWorld.current != null and not GameWorld.current.players().is_empty(), 30.0, "the restaurant")
	w = GameWorld.current
	w.day.auto_open = false
	w.debug_command("start_service", [])
	w.customers.schedule.clear()
	w.customers.clear_all()
	p = w.players()[0]
	p.input_override = true
	var grills := w.grid.fixtures_of(&"grill")
	grill = grills[0] if not grills.is_empty() else null
	for fps in fps_list:
		results.push_back(await _measure(int(fps)))
	results.push_back(await _measure_stall())
	for r in results:
		print("CLOCK %s" % JSON.stringify(r))
	Saves.delete()
	get_tree().quit()


func _fresh_targets() -> void:
	# A raw patty on the grill and a guest group in the queue, every window.
	if grill:
		var s := grill.slot(0)
		if s.item:
			w.despawn(s.item)
		patty = w.spawn_item(&"patty", {}, {"slot": [grill.net_id, 0]}) as FoodItem
	w.customers.clear_all()
	group = w.customers.spawn_group(Content.archetype(&"regular_folks"), true)
	w.day.elapsed = 5.0


func _cook_seconds() -> float:
	if patty == null or not is_instance_valid(patty) or grill == null:
		return 0.0
	var ck := grill.get_component("Cooker") as Cooker
	var prof := patty.def.cook_profile
	var r := prof.rate * (ck.speed if ck else 1.0) * Stats.mul_of(w, &"cook_speed")
	return patty.cook / maxf(r, 0.0001)


func _wait_used() -> float:
	if group == null or not is_instance_valid(group) or not (group in w.customers.groups):
		return 0.0
	return group._wait_total - group._wait_left


func _measure(fps: int) -> Dictionary:
	_target_ms = 1000.0 / fps if fps > 0 else 0.0
	await TU.sim(get_tree(), 0.5)
	_fresh_targets()
	await get_tree().physics_frame
	var c0 := _cook_seconds()
	var g0 := _wait_used()
	var d0 := w.day.elapsed
	var timer_done := {"t": 0.0}
	_phys = 0.0
	_proc = 0.0
	_walked = 0.0
	_last_pos = p.global_position
	var t0 := Time.get_ticks_usec()
	var frames0 := Engine.get_process_frames()
	var steps0 := Engine.get_physics_frames()
	var st := get_tree().create_timer(1000.0)
	while float(Time.get_ticks_usec() - t0) / 1e6 < window:
		await get_tree().process_frame
	var real := float(Time.get_ticks_usec() - t0) / 1e6
	var timer_s := 1000.0 - st.time_left
	var r := {
		"fps_target": fps, "fps": (Engine.get_process_frames() - frames0) / real,
		"steps_per_frame": float(Engine.get_physics_frames() - steps0) / maxf(Engine.get_process_frames() - frames0, 1),
		"real": real, "physics": _phys, "process": _proc, "timer": timer_s,
		"day": w.day.elapsed - d0, "cook": _cook_seconds() - c0, "wait": _wait_used() - g0,
		"walk": _walked / (PlayerCharacter.WALK_SPEED * Stats.mul_of(w, &"player_speed")),
	}
	_target_ms = 0.0
	return r


## One frame that takes `stall_ms` (alt-tab, a disk stall), at 60 fps around it.
func _measure_stall() -> Dictionary:
	_target_ms = 1000.0 / 60.0
	await TU.sim(get_tree(), 0.5)
	_fresh_targets()
	await TU.sim(get_tree(), 0.5)
	var c0 := _cook_seconds()
	var g0 := _wait_used()
	var d0 := w.day.elapsed
	_phys = 0.0
	_proc = 0.0
	_walked = 0.0
	_last_pos = p.global_position
	var t0 := Time.get_ticks_usec()
	_stall_next = true
	for i in 60:
		await get_tree().process_frame
	var real := float(Time.get_ticks_usec() - t0) / 1e6
	_target_ms = 0.0
	return {"stall_ms": stall_ms, "real": real, "physics": _phys, "process": _proc, "day": w.day.elapsed - d0, "cook": _cook_seconds() - c0, "wait": _wait_used() - g0,
		"walk": _walked / (PlayerCharacter.WALK_SPEED * Stats.mul_of(w, &"player_speed"))}


func _physics_process(delta: float) -> void:
	_phys += delta
	if p and is_instance_valid(p):
		# Back and forth along the street in front of the restaurant at full stick.
		if p.global_position.x > 18.0:
			_dir = -1.0
		elif p.global_position.x < 4.0:
			_dir = 1.0
		p.set_input(Vector2(_dir, 0.0), false, false, false, false)
		var d := p.global_position - _last_pos
		d.y = 0.0
		_walked += d.length()
		_last_pos = p.global_position


func _process(delta: float) -> void:
	_proc += delta
	if _stall_next:
		_stall_next = false
		OS.delay_usec(stall_ms * 1000)
	# Pad the frame out to the target frame time (a slow machine).
	if _target_ms > 0.0:
		var spent := float(Time.get_ticks_usec() - _frame_t0) / 1000.0
		if spent < _target_ms:
			OS.delay_usec(int((_target_ms - spent) * 1000.0))
	_frame_t0 = Time.get_ticks_usec()
