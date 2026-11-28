extends Node
## Headless test of the controls (F3): the eight fairness rules, movement
## feel, dash, co-op verbs (toss, ping), devices (player one, join, leave,
## pausing), bindings, prompts, the controls screen and the hint panel.
##
## Everything is driven through the real input path (input_override +
## set_input, or Input.parse_input_event for devices) and counted in physics
## frames: 240 ticks a second at time scale 4, so every step is exactly
## 1/60 s of game time, as in play, only four times faster. Randomness is
## seeded.
## Run: godot --headless --path . res://tests/controls_test.tscn

const DT := 1.0 / 60.0
const TU := preload("res://tests/test_util.gd")

var failures := 0
var checks := 0
var main: Node
var w: GameWorld
var p: PlayerCharacter
var p2: PlayerCharacter
var _log: Array[String] = []
var _acts := []
var _pings := 0
var _spawned: Array = []

## Facts about the live floor plan (see _layout_facts), so the tests follow a
## new layout instead of hard-coding where the storeroom door is.
var arena: Rect2i                  ## a 5 x 5 block of bare floor
var arena_room: StringName = &""
var kitchen_rect: Rect2i
var storage_rect: Rect2i
var kitchen_door: Array = []       ## [kitchen cell, storage cell] of the doorway between them
var dining_door: Array = []        ## [dining cell, kitchen cell] of a swing door
var south_run: Array = []          ## [first x, last x] of the counters along the kitchen's south row
var south_z := 0                   ## that row's z


func _ready() -> void:
	Saves.active_slot = "controls_test"
	Saves.delete()
	_reset_settings()
	seed(20261128)
	Engine.physics_ticks_per_second = 240
	Engine.time_scale = 4.0
	main = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await get_tree().process_frame
	main.start_offline(false)
	await frames(60)
	w = GameWorld.current
	w.day.auto_open = false
	_layout_facts()
	p = w.players()[0]
	p.input_override = true
	p2 = w.add_local_player(Inputs.PAD_BASE + 20)
	p2.input_override = true
	park(p2)
	w.interaction.acted.connect(func(pl, t, verb, label): _acts.push_back([pl, t, verb, label]))
	Events.ping.connect(func(_pos, _col): _pings += 1)
	await frames(4)
	check(absf(get_physics_process_delta_time() - DT) < 0.0001, "each physics step is 1/60 s of game time (%.4f)" % get_physics_process_delta_time())
	await t_movement()
	await t_speed_stat()
	await t_dash()
	await t_sliding()
	await t_doorways()
	await t_rule1_highlight_is_target()
	await t_rule2_buffer()
	await t_rule3_stable_targeting()
	await t_rule4_walls()
	await t_rule5_put_down()
	await t_rule6_bin()
	await t_rule7_hold_work()
	await t_coop_verbs()
	await t_devices()
	await t_bindings()
	await t_controls_panel()
	await t_hints()
	await t_rumble()
	print("")
	print("==== %d checks, %d failures ====" % [checks, failures])
	for l in _log:
		print(l)
	_reset_settings()
	Saves.delete()
	Engine.time_scale = 1.0
	Engine.physics_ticks_per_second = 60
	get_tree().quit(1 if failures > 0 else 0)


## Looks the floor plan up once: where the bare floor, the doorways and the
## counter row are. Nothing else in this file hard-codes a cell of the map.
func _layout_facts() -> void:
	var g := w.grid
	kitchen_rect = TU.room_rect(g, &"kitchen")
	storage_rect = TU.room_rect(g, &"storage")
	for id in [&"storage", &"kitchen", &"dining"]:
		arena = TU.free_block(g, id, Vector2i(5, 5))
		if arena.size != Vector2i.ZERO:
			arena_room = id
			break
	var kd := TU.doorways(g, &"kitchen", &"storage")
	kitchen_door = kd[0] if not kd.is_empty() else []
	var dd := TU.doorways(g, &"dining", &"kitchen")
	dining_door = dd[0] if not dd.is_empty() else []
	south_z = kitchen_rect.end.y - 1
	south_run = TU.counter_run(g, &"kitchen", south_z)
	check(arena.size != Vector2i.ZERO and not kitchen_door.is_empty() and not dining_door.is_empty() and not south_run.is_empty(),
		"the floor plan has what these tests need: 5 x 5 bare floor (%s in %s), the storeroom door, a swing door, a counter row" % [str(arena), arena_room])


## A world position `dx`, `dz` metres from the top-left corner of the bare
## floor block (the tests' own small coordinate system).
func at(dx: float, dz: float) -> Vector3:
	return Vector3(arena.position.x + dx, 0.0, arena.position.y + dz)


## The cell `dx`, `dz` cells from that corner.
func acell(dx: int, dz: int) -> Vector2i:
	return Vector2i(arena.position.x + dx, arena.position.y + dz)


## Where, and which way, a doorway runs: "mid" the world point of the opening,
## "dir" the unit step from its first cell to its second, "side" a unit step
## across it.
func door_geo(pair: Array) -> Dictionary:
	var a: Vector2i = pair[0]
	var b: Vector2i = pair[1]
	var d := Vector3(b.x - a.x, 0, b.y - a.y)
	return {"mid": TU.edge_mid(a, b), "dir": d, "side": Vector3(-d.z, 0, d.x)}


## The layout id of the room a world position is in.
func room_here(v: Vector3) -> String:
	return TU.room_id_at(w.grid, v)


func _reset_settings() -> void:
	for k in ["input_bindings", "input_deadzone", "input_vibration", "input_toggle_hold"]:
		Settings.set_value(k, null)
	Inputs.load_bindings()
	Inputs.save_bindings()
	Settings.set_value("input_bindings", null)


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
		_log.push_back("FAIL: " + msg)


func frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame


func pframes(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func inp(pl: PlayerCharacter, mv := Vector2.ZERO, grab := false, use := false, alt := false, dash := false) -> void:
	pl.set_input(mv, grab, use, alt, dash)


func stand(pl: PlayerCharacter, pos: Vector3, face: Vector3) -> void:
	pl.global_position = Vector3(pos.x, 0.0, pos.z)
	pl.velocity = Vector3.ZERO
	var f := Vector3(face.x, 0, face.z).normalized()
	pl.facing = f
	pl.rotation.y = atan2(f.x, f.z)
	pl._prev_mag = 0.0
	pl._dash_t = 0.0
	pl._dash_cd = 0.0
	pl._dash_buf = 0.0
	pl.set_input(Vector2.ZERO, false, false, false, false)
	pl.grab_pressed = false
	pl.use_pressed = false
	pl.alt_pressed = false
	pl.dash_pressed = false


func park(pl: PlayerCharacter) -> void:
	stand(pl, Vector3(0.5, 0, 4.5), Vector3(0, 0, 1))


## Press a button for `hold` frames, then let go.
func press(pl: PlayerCharacter, button: String, hold := 2, mv := Vector2.ZERO) -> void:
	inp(pl, mv, button == "grab", button == "use", button == "alt", button == "dash")
	await frames(hold)
	inp(pl, mv)
	await frames(2)


func clear_hands(pl: PlayerCharacter) -> void:
	if pl.carried_fixture:
		w.build.drop_carried(pl)
	if pl.held():
		w.despawn(pl.held())


func give(pl: PlayerCharacter, def_id: StringName) -> Item:
	clear_hands(pl)
	var it := w.spawn_item(def_id)
	pl.hold(it)
	return it


func spawn_fx(def_id: StringName, cell: Vector2i, rot: int) -> Fixture:
	var old := w.grid.fixture_at(cell)
	if old:
		w.despawn(old)
	var f := w.spawn_fixture(def_id, cell, rot)
	_spawned.push_back(f)
	return f


func cleanup() -> void:
	for f in _spawned:
		if is_instance_valid(f):
			if f.lifted:
				for pl in w.players():
					if pl.carried_fixture == f:
						w.build.drop_carried(pl)
			w.despawn(f)
	_spawned.clear()
	for it in w.loose_items():
		if it is Item and (it as Item).global_position.x > kitchen_rect.position.x - 0.1 and (it as Item).global_position.x < storage_rect.end.x:
			w.despawn(it)
	for x in range(kitchen_rect.position.x, kitchen_rect.end.x):
		var f := w.grid.fixture_at(Vector2i(x, south_z))
		if f and f.def_id == &"counter" and f.primary_slot() and f.primary_slot().item:
			w.despawn(f.primary_slot().item)
	clear_hands(p)
	clear_hands(p2)
	park(p2)
	await frames(2)


func flat(v: Vector3) -> Vector2:
	return Vector2(v.x, v.z)


func pos_speed(a: Vector3, b: Vector3) -> float:
	return flat(b - a).length() / DT


## Physics steps from standing at `start` (driving `mv`) until `cond` holds.
func steps_until(pl: PlayerCharacter, start: Vector3, face: Vector3, mv: Vector2, cond: Callable, limit := 90) -> int:
	stand(pl, start, face)
	await frames(2)
	for i in limit:
		if cond.call():
			inp(pl)
			return i
		inp(pl, mv)
		await frames(1)
	inp(pl)
	return -1


func storage_cell(v: Vector3) -> bool:
	return room_here(v) == "storage"


# -----------------------------------------------------------------------------
# Movement feel
# -----------------------------------------------------------------------------

func t_movement() -> void:
	print("[movement]")
	var c := at(2.5, 2.5)   # the middle of the bare floor: two metres clear all round
	stand(p, c, Vector3(1, 0, 0))
	await frames(2)
	var last := p.global_position
	var t90 := -1
	inp(p, Vector2(1, 0))
	for f in 15:
		await frames(1)
		if t90 < 0 and pos_speed(last, p.global_position) >= 0.9 * PlayerCharacter.WALK_SPEED:
			t90 = f + 1
		last = p.global_position
	check(t90 > 0 and t90 <= 6, "full speed in a tenth of a second (%d frames)" % t90)
	# Stop
	inp(p)
	var stop_from := p.global_position
	var stop_frames := -1
	for f in 30:
		await frames(1)
		if pos_speed(last, p.global_position) < 0.05:
			stop_frames = f
			break
		last = p.global_position
	var stop_dist := flat(p.global_position - stop_from).length()
	check(stop_frames >= 0 and stop_frames <= 7 and stop_dist <= 0.3, "lets go: stops in %d frames over %.2f m (no sliding past the counter)" % [stop_frames, stop_dist])
	# Reverse
	stand(p, at(1.0, 2.5), Vector3(1, 0, 0))
	await frames(2)
	inp(p, Vector2(1, 0))
	await frames(12)
	last = p.global_position
	inp(p, Vector2(-1, 0))
	var rev := -1
	for f in 20:
		await frames(1)
		if (last.x - p.global_position.x) / DT >= 0.9 * PlayerCharacter.WALK_SPEED:
			rev = f + 1
			break
		last = p.global_position
	check(rev > 0 and rev <= 12, "a full reversal is back at speed in %d frames" % rev)
	inp(p)
	# Equal speed in every direction: keyboard (8) and stick (16).
	var speeds := []
	var dirs := []
	for d in [Vector2(1, 0), Vector2(-1, 0), Vector2(0, 1), Vector2(0, -1), Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1)]:
		dirs.push_back(Vector2(clampf(d.x, -1, 1), clampf(d.y, -1, 1)).limit_length(1.0))
	for i in 16:
		var a := TAU * i / 16.0
		dirs.push_back(Inputs.shape_stick(Vector2(cos(a), sin(a)), 0.2))
	for d in dirs:
		stand(p, c, Vector3(d.x, 0, d.y))
		await frames(2)
		inp(p, d)
		await frames(10)
		var a0 := p.global_position
		await frames(6)
		speeds.push_back(flat(p.global_position - a0).length() / (6 * DT))
	inp(p)
	var lo: float = speeds.min()
	var hi: float = speeds.max()
	check(hi - lo < 0.02 * PlayerCharacter.WALK_SPEED and absf(hi - PlayerCharacter.WALK_SPEED) < 0.1, "the same speed in all 24 directions (%.2f–%.2f m/s)" % [lo, hi])
	# Radial deadzone and curve.
	var dz_ok := true
	var full_ok := true
	for i in 32:
		var a := TAU * i / 32.0
		var d := Vector2(cos(a), sin(a))
		if Inputs.shape_stick(d * 0.19, 0.2) != Vector2.ZERO:
			dz_ok = false
		if absf(Inputs.shape_stick(d, 0.2).length() - 1.0) > 0.001:
			full_ok = false
	check(dz_ok, "radial deadzone: nothing inside it, whatever the direction")
	check(full_ok and absf(Inputs.shape_stick(Vector2(0.9, 0.9), 0.2).length() - 1.0) < 0.001, "full tilt is full speed in every direction (a square gate's corner is no faster)")
	var mono := true
	var prev := 0.0
	for k in range(21, 101, 4):
		var m := Inputs.shape_stick(Vector2(k / 100.0, 0), 0.2).length()
		if m < prev:
			mono = false
		prev = m
	var half := Inputs.shape_stick(Vector2(0.6, 0), 0.2).length()
	check(mono and half > 0.2 and half < 0.6, "response curve: smooth, and half tilt walks slowly (%.2f)" % half)
	await _pad_axes(13, 0.15, 0.1)
	check(Inputs.read(Inputs.PAD_BASE + 13)["move"] == Vector2.ZERO, "a resting stick that drifts a little doesn't move you")
	await _pad_axes(13, 0.7, 0.0)
	var mv: Vector2 = Inputs.read(Inputs.PAD_BASE + 13)["move"]
	check(absf(mv.x - Inputs.shape_stick(Vector2(0.7, 0), 0.2).x) < 0.01 and mv.y == 0.0, "a real pad's stick goes through the same curve (%.2f)" % mv.x)
	Settings.set_value("input_deadzone", 0.4)
	await _pad_axes(13, 0.35, 0.0)
	check(Inputs.read(Inputs.PAD_BASE + 13)["move"] == Vector2.ZERO, "the deadzone option is honoured")
	Settings.set_value("input_deadzone", null)
	await _pad_axes(13, 0.0, 0.0)
	# Letting go of a stick never turns you round.
	stand(p, c, Vector3(0, 0, -1))
	await frames(2)
	for i in 6:
		inp(p, Inputs.shape_stick(Vector2(1, 0), 0.2))
		await frames(1)
	for raw in [Vector2(0.7, 0), Vector2(0.35, 0), Vector2(0.05, 0), Vector2(-0.45, 0), Vector2(-0.15, 0), Vector2.ZERO]:
		inp(p, Inputs.shape_stick(raw, 0.2))
		await frames(1)
	check(p.facing.x > 0.99, "releasing the stick (springing back past the centre) keeps your facing")
	inp(p, Vector2(0, 1))
	await frames(1)
	inp(p)
	var tap_from := p.global_position
	await frames(8)
	check(p.facing.z > 0.99 and flat(p.global_position - tap_from).length() < 0.15, "a quick tap turns you on the spot")


func t_speed_stat() -> void:
	print("[player_speed stat]")
	var dist := []
	var from := at(0.6, 2.5)
	for mul in [1.0, 1.2]:
		w.stats.set_source(&"controls_test", {&"player_speed": {"mul": mul}})
		stand(p, from, Vector3(1, 0, 0))
		await frames(2)
		inp(p, Vector2(1, 0))
		await frames(24)
		dist.push_back(p.global_position.x - from.x)
		inp(p)
		await frames(10)
	w.stats.clear_source(&"controls_test")
	check(dist[0] > 1.0 and absf(dist[1] / dist[0] - 1.2) < 0.05, "a x1.2 player_speed source makes a walk cover about 20%% more ground (%.2f m -> %.2f m)" % [dist[0], dist[1]])


func _pad_axes(pad: int, x: float, y: float) -> void:
	for pair in [[JOY_AXIS_LEFT_X, x], [JOY_AXIS_LEFT_Y, y]]:
		var e := InputEventJoypadMotion.new()
		e.device = pad
		e.axis = pair[0]
		e.axis_value = pair[1]
		Input.parse_input_event(e)
	await pframes(2)


## A spot against the wall between the storeroom and the kitchen: {"mid": the
## wall's middle, "dir": a unit step towards it from a free storeroom cell}.
func _storage_wall_spot() -> Dictionary:
	for pr in TU.wall_pairs(w.grid, &"storage", &"kitchen"):
		if TU.is_free(w.grid, pr[0]):
			var d := Vector3(pr[1].x - pr[0].x, 0, pr[1].y - pr[0].y)
			return {"mid": TU.edge_mid(pr[0], pr[1]), "dir": d, "cell": pr[0], "other": pr[1]}
	return {}


func t_dash() -> void:
	print("[dash]")
	var start := at(0.8, 2.5)
	stand(p, start, Vector3(1, 0, 0))
	await frames(2)
	inp(p, Vector2.ZERO, false, false, false, true)
	await frames(1)
	inp(p)
	await frames(40)
	var dist := p.global_position.x - start.x
	check(dist > 1.3 and dist < 2.2, "a dash from standing covers %.2f m (about 1.7)" % dist)
	# Cooldown: a press in the middle of it does nothing.
	stand(p, start, Vector3(1, 0, 0))
	await frames(2)
	inp(p, Vector2.ZERO, false, false, false, true)
	await frames(1)
	inp(p)
	await frames(15)
	inp(p, Vector2.ZERO, false, false, false, true)
	await frames(1)
	inp(p)
	var fastest := 0.0
	var last := p.global_position
	for i in 12:
		await frames(1)
		fastest = maxf(fastest, pos_speed(last, p.global_position))
		last = p.global_position
	check(fastest < PlayerCharacter.WALK_SPEED, "a dash pressed during the cooldown does nothing")
	# ...but one pressed just before it ends happens when it does.
	while p.dash_cooldown() > 0.06:
		await frames(1)
	inp(p, Vector2.ZERO, false, false, false, true)
	await frames(1)
	inp(p)
	fastest = 0.0
	for i in 8:
		await frames(1)
		fastest = maxf(fastest, pos_speed(last, p.global_position))
		last = p.global_position
	check(fastest > PlayerCharacter.WALK_SPEED * 1.5, "a dash pressed just before the cooldown ends still comes out (buffered)")
	await frames(30)
	# Never through a wall or a counter. The wall: where the storeroom meets the
	# kitchen, a free storeroom cell beside it, three quarters of a metre off.
	var wall := _storage_wall_spot()
	var wmid: Vector3 = wall["mid"]
	var wdir: Vector3 = wall["dir"]   # towards the wall
	var wstart: Vector3 = wmid - wdir * 0.75
	stand(p, wstart, wdir)
	await frames(2)
	await press(p, "dash", 1)
	await frames(30)
	check((p.global_position - wmid).dot(wdir) < -0.25 and room_here(p.global_position) == "storage", "dashing at a wall stops at the wall (%.2f m short of it)" % -(p.global_position - wmid).dot(wdir))
	# The counter: the middle one of the kitchen's counter row, 1.4 m off.
	var run_x := (int(south_run[0]) + int(south_run[1])) / 2
	var cstart := Vector3(run_x + 0.5, 0, south_z - 0.4)
	stand(p, cstart, Vector3(0, 0, 1))
	await frames(2)
	await press(p, "dash", 1)
	await frames(30)
	check(p.global_position.z < south_z - 0.2, "dashing at a counter stops at the counter (z %.2f, counters start at %d)" % [p.global_position.z, south_z])
	stand(p, wstart, wdir)
	await frames(2)
	inp(p, Vector2(wdir.x, wdir.z), false, false, false, true)
	await frames(30)
	inp(p)
	check((p.global_position - wmid).dot(wdir) < -0.25 and room_here(p.global_position) == "storage", "dashing while pushing into the wall: still on this side")
	# A closed sliding door (as on the train between stops) in the storage
	# doorway: a dash at it stops; once it opens, you go through.
	var kd := door_geo(kitchen_door)
	var kmid: Vector3 = kd["mid"]
	var kdir: Vector3 = kd["dir"]
	var door := SlidingDoor.new()
	door.grid = w.grid
	door.door_type = "f3_test_door"
	w.grid.set_locked("f3_test_door", true)
	door.position = kmid
	door.rotation.y = PI * 0.5 if absf(kdir.x) > 0.5 else 0.0
	w.effects_root.add_child(door)
	await frames(2)
	stand(p, kmid - kdir * 0.7, kdir)
	await frames(2)
	inp(p, Vector2(kdir.x, kdir.z), false, false, false, true)
	await frames(30)
	inp(p)
	check((p.global_position - kmid).dot(kdir) < -0.1, "dashing at a closed door stops at the door (%.2f m short of it)" % -(p.global_position - kmid).dot(kdir))
	w.grid.set_locked("f3_test_door", false)
	await pframes(60)
	stand(p, kmid - kdir * 0.7, kdir)
	await frames(2)
	inp(p, Vector2(kdir.x, kdir.z), false, false, false, true)
	await frames(30)
	inp(p)
	check((p.global_position - kmid).dot(kdir) > 0.5, "  and through it once it's open")
	door.queue_free()
	# No dash while carrying furniture.
	var f := spawn_fx(&"counter", acell(2, 4), 0)
	stand(p, at(2.5, 3.3), Vector3(0, 0, 1))
	await frames(2)
	check(w.build.try_lift(p, f), "lifted a counter")
	stand(p, at(1.0, 1.0), Vector3(1, 0, 0))
	await frames(2)
	inp(p, Vector2.ZERO, false, false, false, true)
	await frames(1)
	inp(p)
	fastest = 0.0
	last = p.global_position
	for i in 10:
		await frames(1)
		fastest = maxf(fastest, pos_speed(last, p.global_position))
		last = p.global_position
	check(fastest < 1.0, "no dashing while carrying furniture")
	await cleanup()


# -----------------------------------------------------------------------------
# Rule 8: never stuck on counters, corners, doors or each other
# -----------------------------------------------------------------------------

## Walks and returns [reached, min progress in any 0.25 s window, average speed].
func _walk(pl: PlayerCharacter, start: Vector3, mv: Vector2, axis: Vector3, goal: float, limit := 120) -> Array:
	stand(pl, start, Vector3(mv.x, 0, mv.y))
	await frames(2)
	var xs := [start.dot(axis)]
	var reached := false
	for i in limit:
		inp(pl, mv)
		await frames(1)
		var x := pl.global_position.dot(axis)
		xs.push_back(x)
		if x >= goal:
			reached = true
			break
	inp(pl)
	var worst := INF
	for i in range(0, xs.size() - 15):
		worst = minf(worst, float(xs[i + 15]) - float(xs[i]))
	var avg := (float(xs[xs.size() - 1]) - float(xs[0])) / ((xs.size() - 1) * DT)
	return [reached, worst if worst != INF else 0.0, avg]


func t_sliding() -> void:
	print("[sliding along counters]")
	for deg in [15.0, 45.0]:
		var a := deg_to_rad(deg)
		var r: Array = await _walk(p, Vector3(south_run[0] + 0.4, 0, south_z - 0.5), Vector2(cos(a), sin(a)), Vector3(1, 0, 0), south_run[1] + 0.3)
		check(r[0] and r[2] >= 0.85 * PlayerCharacter.WALK_SPEED, "pushing %d° into the counter row: glides along it at %.2f m/s" % [int(deg), r[2]])
		check(float(r[1]) >= 0.6 * PlayerCharacter.WALK_SPEED * 0.25, "  and never snags on a seam (worst quarter second: %.2f m)" % r[1])


func t_doorways() -> void:
	print("[doorways and corners]")
	# The storeroom door: 1.7 m before it, 1 m past it, crossing at 0.12, 0.88
	# and 0.08 of the way across its opening.
	var kd := door_geo(kitchen_door)
	var kmid: Vector3 = kd["mid"]
	var kdir: Vector3 = kd["dir"]
	var kside: Vector3 = kd["side"]
	for case in [[0.12, 10.0], [0.88, -10.0], [0.08, 20.0]]:
		var a := deg_to_rad(case[1])
		var from: Vector3 = kmid - kdir * 1.7 + kside * (case[0] - 0.5)
		var mv := Vector2(kdir.x, kdir.z) * cos(a) + Vector2(kside.x, kside.z) * sin(a)
		var r: Array = await _walk(p, from, mv, kdir, kmid.dot(kdir) + 1.0)
		check(r[0] and float(r[1]) >= 0.35 * PlayerCharacter.WALK_SPEED * 0.25 * cos(a), "through the storage door %.2f of the way across at %d°: steady (worst quarter second %.2f m)" % [case[0], int(case[1]), r[1]])
	var dd := door_geo(dining_door)
	var dmid: Vector3 = dd["mid"]
	var ddir: Vector3 = dd["dir"]
	var dside: Vector3 = dd["side"]
	var a2 := deg_to_rad(10.0)
	var mv2 := Vector2(ddir.x, ddir.z) * cos(a2) + Vector2(dside.x, dside.z) * sin(a2)
	var r2: Array = await _walk(p, dmid - ddir * 1.7 + dside * (0.1 - 0.5), mv2, ddir, dmid.dot(ddir) + 0.7)
	check(r2[0] and float(r2[1]) >= 0.35 * PlayerCharacter.WALK_SPEED * 0.25, "through the kitchen's swing door at a shallow angle (worst %.2f m)" % r2[1])
	# Two players crossing in the doorway get past each other.
	stand(p, kmid - kdir * 1.8, kdir)
	stand(p2, kmid + kdir * 1.8, -kdir)
	await frames(2)
	var both := false
	for i in 120:
		inp(p, Vector2(kdir.x, kdir.z))
		inp(p2, -Vector2(kdir.x, kdir.z))
		await frames(1)
		if (p.global_position - kmid).dot(kdir) > 1.0 and (p2.global_position - kmid).dot(kdir) < -1.0:
			both = true
			break
	inp(p)
	inp(p2)
	check(both, "two players crossing in a doorway both get through")
	# Someone working is never shoved off their counter.
	var board := spawn_fx(&"cutting_board", acell(1, 4), 2)
	var veg := w.spawn_item(&"lettuce", {}, {"slot": [board.net_id, 0]})
	stand(p, at(1.5, 3.62), Vector3(0, 0, 1))
	await frames(3)
	var home := p.global_position
	var drift := 0.0
	var stayed := true
	inp(p, Vector2.ZERO, false, true)
	stand(p2, at(0.3, 3.6), Vector3(1, 0, 0))
	for i in 50:
		inp(p2, Vector2(1, 0) if (i / 25) % 2 == 0 else Vector2(-1, 0))
		await frames(1)
		drift = maxf(drift, flat(p.global_position - home).length())
		if is_instance_valid(veg) and w.interaction.target_of(p) != board:
			stayed = false
	inp(p)
	inp(p2)
	check(drift < 0.12, "a teammate barging past moves the chopper only %.3f m" % drift)
	check(stayed, "and the chopper's target stays the board throughout")
	await cleanup()


# -----------------------------------------------------------------------------
# Rule 1: what is highlighted is what a press acts on
# -----------------------------------------------------------------------------

func t_rule1_highlight_is_target() -> void:
	print("[rule 1: the highlighted target is the one acted on]")
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	for x in range(south_run[0], south_run[1] + 1):
		var f := w.grid.fixture_at(Vector2i(x, south_z))
		if f and f.primary_slot() and f.primary_slot().item:
			w.despawn(f.primary_slot().item)
	var acted := 0
	var mismatches := 0
	for trial in 60:
		give(p, &"tomato" if trial % 3 != 0 else &"dishware")
		var ang := deg_to_rad(rng.randf_range(-75.0, 75.0))
		stand(p, Vector3(rng.randf_range(south_run[0] + 0.4, south_run[1] + 0.5), 0, rng.randf_range(south_z - 1.1, south_z - 0.4)), Vector3(sin(ang), 0, cos(ang)))
		await frames(2)
		_acts.clear()
		var pressed_at := rng.randi_range(0, 4)
		for f in 14:
			var a := rng.randf_range(0, TAU)
			var mv := Vector2(cos(a), sin(a)) * rng.randf_range(0.5, 1.0)
			var shown := w.interaction.target_of(p)
			inp(p, mv, f >= pressed_at and f < pressed_at + 2, false, false, f == pressed_at and trial % 4 == 0)
			var before := _acts.size()
			await frames(1)
			for i in range(before, _acts.size()):
				var e: Array = _acts[i]
				if e[0] == p and e[2] == GameConst.Verb.GRAB and e[1] != null:
					acted += 1
					if e[1] != shown:
						mismatches += 1
		inp(p)
		await frames(1)
	check(acted >= 12, "presses made while running and turning along the counters (%d actions)" % acted)
	check(mismatches == 0, "every one acted on the target highlighted when it was pressed (%d mismatches)" % mismatches)
	clear_hands(p)
	# Network seam: the target a client saw is used when it still makes sense.
	var a1 := spawn_fx(&"counter", acell(1, 0), 0)
	var b1 := spawn_fx(&"counter", acell(2, 0), 0)
	var far: Fixture = null   # a counter well out of reach from where p2 stands
	for f in w.grid.fixtures_of(&"counter"):
		if f != a1 and f != b1 and (far == null or (f as Fixture).global_position.distance_to(at(1.45, 1.35)) > far.global_position.distance_to(at(1.45, 1.35))):
			far = f
	var dev := p2.device
	p2.device = -1   # seen from the host, a remote player
	stand(p2, at(1.45, 1.35), Vector3(0, 0, -1))
	var tom := give(p2, &"tomato")
	await frames(3)
	check(w.interaction.target_of(p2) == a1, "the host highlights the counter in front of the remote player")
	p2.press_target_id = b1.net_id
	await press(p2, "grab")
	check(tom.slot != null and tom.slot.owner_entity == b1, "a press tagged with the client's highlighted counter (next one along) lands there")
	tom = give(p2, &"tomato")
	p2.press_target_id = far.net_id if far else 0
	await press(p2, "grab")
	check(tom.slot != null and tom.slot.owner_entity == a1, "a tag the host can't reach from there is ignored (the host's own highlight wins)")
	p2.press_target_id = 0
	p2.device = dev
	await cleanup()


# -----------------------------------------------------------------------------
# Rule 2: a press up to 150 ms early still happens
# -----------------------------------------------------------------------------

func t_rule2_buffer() -> void:
	print("[rule 2: 150 ms input buffer]")
	var counter := spawn_fx(&"counter", acell(2, 0), 0)
	var start := at(2.5, 4.6)
	var mv := Vector2(0, -1)
	var first: int = await steps_until(p, start, Vector3(0, 0, -1), mv, func(): return w.interaction.target_of(p) == counter)
	check(first > 8, "walking up to a counter: it is highlighted after %d frames" % first)
	for early in [6, 15]:
		var tom := give(p, &"tomato")
		stand(p, start, Vector3(0, 0, -1))
		await frames(2)
		var shown_at_press: Node = null
		for i in first + 10:
			var g: bool = i >= first - early and i < first - early + 2
			if i == first - early:
				shown_at_press = w.interaction.target_of(p)
			inp(p, mv, g)
			await frames(1)
		inp(p)
		await frames(2)
		if early == 6:
			check(shown_at_press != counter and tom.slot != null and tom.slot.owner_entity == counter, "GRAB pressed 100 ms before the counter was in reach still puts the tomato on it")
		else:
			check(tom.slot == null or tom.slot.owner_entity != counter, "pressed 250 ms early: too early, it doesn't wait forever")
			check(is_instance_valid(tom) and (tom.is_loose() or tom.slot != null), "  (and the tomato is still somewhere, not lost)")
		if counter.primary_slot().item:
			w.despawn(counter.primary_slot().item)
		if is_instance_valid(tom) and tom.is_loose():
			w.despawn(tom)
	# USE: take one from a crate, pressed early.
	clear_hands(p)
	var crate := w.spawn_crate(&"supply_tomatoes", 5, {"slot": [counter.net_id, 0]})
	stand(p, start, Vector3(0, 0, -1))
	await frames(2)
	for i in first + 10:
		inp(p, mv, false, i >= first - 6 and i < first - 4)
		await frames(1)
	inp(p)
	await frames(2)
	check(p.held() is FoodItem and crate.count == 4, "USE pressed 100 ms early takes one from the crate")
	# Standing still, nothing to wait for: a drop happens at once.
	var tom2 := give(p, &"tomato")
	stand(p, at(1.5, 3.0), Vector3(0, 0, 1))
	await frames(3)
	inp(p, Vector2.ZERO, true)
	await frames(1)
	var after_one := tom2.is_loose()
	await frames(1)
	check(not after_one and tom2.is_loose(), "standing still, a drop needs no buffer wait: it lands on the next frame")
	inp(p)
	await cleanup()


# -----------------------------------------------------------------------------
# Rule 3: stable targeting
# -----------------------------------------------------------------------------

func t_rule3_stable_targeting() -> void:
	print("[rule 3: stable targeting]")
	clear_hands(p)
	var a := spawn_fx(&"counter", acell(1, 0), 0)
	var b := spawn_fx(&"counter", acell(2, 0), 0)
	w.spawn_item(&"dishware", {"p": 1}, {"slot": [a.net_id, 0]})
	w.spawn_item(&"dishware", {"p": 1}, {"slot": [b.net_id, 0]})
	# Facing wins over nearness.
	var near_a := at(1.62, 1.3)
	stand(p, near_a, at(2.5, 0.5) - near_a)
	await frames(3)
	check(near_a.distance_to(a.global_position) < near_a.distance_to(b.global_position) and w.interaction.target_of(p) == b, "the counter you face wins, even when the other is nearer")
	# Ties go to the one targeted last.
	var seam := at(2.0, 1.35)
	for pair in [[a, -12.0], [b, 12.0]]:
		var d := deg_to_rad(pair[1])
		stand(p, seam, Vector3(sin(d), 0, -cos(d)))
		await frames(3)
		var first := w.interaction.target_of(p)
		p.facing = Vector3(0, 0, -1)
		await frames(3)
		check(first == pair[0] and w.interaction.target_of(p) == pair[0], "between two counters, facing the seam keeps the last one (%s)" % ("left" if pair[0] == a else "right"))
	# No flicker with a wobbly stick and a jostled player.
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	stand(p, seam, Vector3(0, 0, -1))
	await frames(3)
	var changes := 0
	var last := w.interaction.target_of(p)
	for i in 120:
		var j := deg_to_rad(rng.randf_range(-5.0, 5.0))
		p.facing = Vector3(sin(j), 0, -cos(j))
		p.global_position = seam + Vector3(rng.randf_range(-0.03, 0.03), 0, rng.randf_range(-0.03, 0.03))
		await frames(1)
		var t := w.interaction.target_of(p)
		if t != last:
			changes += 1
			last = t
	check(changes == 0, "standing between two counters with jitter: no flicker (%d changes in 2 s)" % changes)
	# A deliberate turn does switch.
	var d2 := deg_to_rad(25.0)
	p.facing = Vector3(sin(d2), 0, -cos(d2)) if last == a else Vector3(-sin(d2), 0, -cos(d2))
	await frames(2)
	check(w.interaction.target_of(p) != last and w.interaction.target_of(p) != null, "but turning towards the other one switches to it")
	await cleanup()


# -----------------------------------------------------------------------------
# Rule 4: nothing through walls
# -----------------------------------------------------------------------------

func t_rule4_walls() -> void:
	print("[rule 4: nothing through walls]")
	var tom := give(p, &"tomato")
	# The wall between the storeroom and the kitchen: one player against it on
	# the storeroom side, a teammate just behind it in the kitchen.
	var wl := _storage_wall_spot()
	var wl_mid: Vector3 = wl["mid"]
	var wl_dir: Vector3 = wl["dir"]
	stand(p2, wl_mid + wl_dir * 0.6, -wl_dir)
	stand(p, wl_mid - wl_dir * 0.45, wl_dir)
	await frames(3)
	var t := w.interaction.target_of(p)
	check(t == null or not (t is Fixture) or storage_cell((t as Fixture).global_position), "standing against the kitchen wall, nothing in the kitchen is highlighted")
	check(not String(w.interaction.hint_for(p).get("alt", "")).begins_with("Toss to"), "a teammate behind the wall is not offered as a toss target")
	await press(p, "alt")
	check(p2.held() == null and is_instance_valid(tom) and tom.is_loose() and storage_cell(tom.global_position), "the toss lands on this side of the wall")
	await cleanup()


# -----------------------------------------------------------------------------
# Rule 5: putting down never destroys
# -----------------------------------------------------------------------------

func t_rule5_put_down() -> void:
	print("[rule 5: put-down never destroys]")
	var c := at(2.0, 2.4)
	stand(p, c, Vector3(1, 0, 0))
	var clutter := [w.spawn_item(&"dishware", {"p": 1}, {"floor": [c.x, 0.0, c.z, 0.0]})]
	for ring in [[0.45, 8], [0.8, 12], [1.1, 14]]:
		for i in ring[1]:
			var a: float = TAU * i / float(ring[1])
			var plate := w.spawn_item(&"dishware", {"p": 1}, {"floor": [c.x + cos(a) * ring[0], 0.0, c.z + sin(a) * ring[0], 0.0]})
			clutter.push_back(plate)
	var tom := give(p, &"tomato")
	var n0 := w.entities.size()
	await frames(3)
	await press(p, "grab")
	var clear := true
	for o in clutter:
		if (o as Item).global_position.distance_to(tom.global_position) < 0.28:
			clear = false
	check(tom.is_loose() and clear and w.entities.size() == n0 and flat(tom.global_position - c).length() > 0.3, "on a floor crowded with plates the tomato goes to the nearest free spot (%.2f m away)" % flat(tom.global_position - c).length())
	check(w.grid.walkable(GameConst.world_to_cell(tom.global_position)) and not w.grid.line_crosses_wall(c, tom.global_position), "  on open floor, on this side of any wall")
	var crate := w.spawn_crate(&"supply_lettuce", 3, {"none": true})
	clear_hands(p)
	p.hold(crate)
	await press(p, "grab")
	check(crate.is_loose() and flat(crate.global_position - p.global_position).length() >= 0.6, "a heavy crate too, and never on anyone's feet")
	for o in clutter:
		w.despawn(o)
	await cleanup()


# -----------------------------------------------------------------------------
# Rule 6: the bin is deliberate and says what it will do
# -----------------------------------------------------------------------------

func t_rule6_bin() -> void:
	print("[rule 6: destructive actions are deliberate and announced]")
	# The kitchen's bin, with a counter on its left (the side that is still
	# part of the counter row), and the spot a step in front of it.
	var bin: Fixture = w.grid.fixtures_of(&"trash_bin")[0]
	var tb := bin.get_component("TrashBin") as TrashBin
	var left := w.grid.fixture_at(bin.cell + Vector2i(-1, 0))
	check(left != null and left.def_id == &"counter" and left.primary_slot() != null, "the bin has a counter beside it (%s)" % str(left.def_id if left else null))
	if left.primary_slot().item:
		w.despawn(left.primary_slot().item)
	var front := -bin.front_vec()   # looking at the bin
	var at_bin := bin.global_position + bin.front_vec() * 1.15
	at_bin.y = 0.0
	var tom := give(p, &"tomato")
	stand(p, at_bin, front)
	await frames(3)
	var h := w.interaction.hint_for(p)
	check(w.interaction.target_of(p) == bin, "facing the bin, it is highlighted")
	check(h.get("grab_danger", false) and h.get("grab_hold", false) and "Tomato" in String(h.get("grab", "")), "the hint says what will be thrown away and that it needs a hold: \"%s\"" % h.get("grab", ""))
	var parts := PlayerChip.parts_for(h, false)
	check(not parts.is_empty() and "danger" in parts[0][2] and "hold" in parts[0][2], "the player panel shows it as a held, red prompt")
	var fill := tb.fill
	await press(p, "grab", 2)
	check(p.held() == tom and tb.fill == fill, "a tap does not throw anything away")
	check(w.interaction.hint_for(p).get("reminder", false), "  it reminds you to hold instead")
	inp(p, Vector2.ZERO, true)
	await frames(12)
	check(p.held() == tom, "  still in hand after 0.2 s of holding")
	await frames(14)
	inp(p)
	await frames(2)
	check(p.held() == null and tb.fill == fill + 1, "holding GRAB for about a third of a second throws it away")
	# A buffered press never goes in the bin (a bin on its own: nothing else
	# to put the tomato on, so the press really waits).
	var lone := spawn_fx(&"trash_bin", acell(2, 0), 0)
	var ltb := lone.get_component("TrashBin") as TrashBin
	var tom2 := give(p, &"tomato")
	var start := at(2.5, 3.6)
	var first: int = await steps_until(p, start, Vector3(0, 0, -1), Vector2(0, -1), func(): return w.interaction.target_of(p) == lone)
	stand(p, start, Vector3(0, 0, -1))
	await frames(2)
	var early_shown: Node = null
	for i in maxi(first, 0) + 14:
		if i == first - 4:
			early_shown = w.interaction.target_of(p)
		inp(p, Vector2(0, -1) if i < first + 2 else Vector2.ZERO, i >= first - 4 and i < first - 2)
		await frames(1)
	inp(p)
	await frames(2)
	check(first > 4 and early_shown != lone and p.held() == tom2 and ltb.fill == 0, "GRAB pressed while walking up to a bin doesn't throw the tomato away")
	# Between the bin and a counter, the counter wins.
	stand(p, Vector3(bin.cell.x + 0.02, 0, at_bin.z), front)
	await frames(3)
	check(w.interaction.target_of(p) == left, "standing between the bin and a counter, the counter is highlighted")
	await press(p, "grab")
	check(tom2.slot != null and tom2.slot.owner_entity == left, "  and the tomato goes on the counter")
	# Not destructive: spoiled food goes straight in.
	var bad := give(p, &"tomato")
	bad.spoil()
	stand(p, at_bin, front)
	await frames(3)
	await press(p, "grab")
	check(p.held() == null and tb.fill == fill + 2, "spoiled food needs no hold: one press bins it")
	# Toggle mode: a second press confirms instead of a hold.
	Settings.set_value("input_toggle_hold", true)
	var tom3 := give(p, &"tomato")
	await frames(3)
	var tp := PlayerChip.parts_for(w.interaction.hint_for(p), true)
	check(not tp.is_empty() and "twice" in tp[0][2] and not ("hold" in tp[0][2]), "toggle mode: the bin's prompt says press twice (no hold)")
	await press(p, "grab")
	check(p.held() == tom3, "toggle mode: one press doesn't throw away")
	await frames(20)
	await press(p, "grab")
	check(p.held() == null and tb.fill == fill + 3, "  a second press does")
	Settings.set_value("input_toggle_hold", null)
	if left.primary_slot().item:
		w.despawn(left.primary_slot().item)
	await cleanup()


# -----------------------------------------------------------------------------
# Rule 7: hold-to-work progress is kept
# -----------------------------------------------------------------------------

func t_rule7_hold_work() -> void:
	print("[rule 7: hold-to-work keeps its progress]")
	clear_hands(p)
	var board := spawn_fx(&"cutting_board", acell(1, 4), 2)
	var veg: FoodItem = w.spawn_item(&"lettuce", {}, {"slot": [board.net_id, 0]})
	var work := veg.def.chop_work
	stand(p, at(1.5, 3.62), Vector3(0, 0, 1))
	await frames(3)
	check(w.interaction.target_of(p) == board, "facing the cutting board")
	var half := int(round(work * 0.5 * 60.0))
	inp(p, Vector2.ZERO, false, true)
	await frames(half)
	inp(p)
	await frames(2)
	var kept := veg.chop
	check(absf(kept - work * 0.5) < 0.08, "held USE for half the job: %.0f%% chopped" % (kept / work * 100.0))
	await frames(40)
	check(absf(veg.chop - kept) < 0.001, "let go for a while: the progress is still there")
	# Bumped aside (still in reach), then carry on.
	p.global_position += Vector3(0.22, 0, -0.05)
	await frames(3)
	var t0 := 0
	inp(p, Vector2.ZERO, false, true)
	stand(p2, at(0.4, 3.55), Vector3(1, 0, 0))
	var on_board := true
	var done := false
	for i in 120:
		inp(p2, Vector2(1, 0) if i < 20 else Vector2.ZERO)
		await frames(1)
		if not is_instance_valid(veg) or veg.def.id != &"lettuce":
			done = true
			t0 = i + 1
			break
		if w.interaction.target_of(p) != board:
			on_board = false
	inp(p)
	inp(p2)
	var expect := int(round((work - kept) * 60.0))
	check(done and absf(t0 - expect) <= 4, "pushed by a teammate mid-job: it finishes from where it was (%d frames, %d expected)" % [t0, expect])
	check(on_board, "  and the work never jumps to anything else")
	# Toggle mode: one tap works to the end; another tap stops it.
	Settings.set_value("input_toggle_hold", true)
	stand(p, at(1.5, 3.62), Vector3(0, 0, 1))
	if board.primary_slot().item:
		w.despawn(board.primary_slot().item)
	veg = w.spawn_item(&"lettuce", {}, {"slot": [board.net_id, 0]})
	await frames(3)
	await press(p, "use")
	await frames(int(work * 60.0) + 10)
	check(not is_instance_valid(veg) or veg.def.id != &"lettuce", "toggle mode: one tap chops to the end")
	if board.primary_slot().item:
		w.despawn(board.primary_slot().item)
	veg = w.spawn_item(&"lettuce", {}, {"slot": [board.net_id, 0]})
	await frames(3)
	await press(p, "use")
	await frames(12)
	await press(p, "use")
	var stopped := veg.chop
	await frames(30)
	check(stopped > 0.0 and absf(veg.chop - stopped) < 0.001, "  and a second tap stops it, keeping the progress")
	Settings.set_value("input_toggle_hold", null)
	await cleanup()


# -----------------------------------------------------------------------------
# Co-op verbs: toss and ping
# -----------------------------------------------------------------------------

func t_coop_verbs() -> void:
	print("[co-op verbs]")
	# Into a teammate's empty hands.
	var tom := give(p, &"tomato")
	stand(p, at(0.8, 2.5), Vector3(1, 0, 0))
	stand(p2, at(3.0, 2.75), Vector3(-1, 0, 0))
	await frames(3)
	check(String(w.interaction.hint_for(p).get("alt", "")) == "Toss to %s" % p2.player_name, "with a teammate ahead the hint says \"Toss to %s\"" % p2.player_name)
	await press(p, "alt")
	check(p2.held() == tom, "ALT tosses the tomato into their hands")
	check(tom.get_state().has("tz"), "  and the flight is sent to everyone's screen")
	clear_hands(p2)
	park(p2)
	# Onto a free counter.
	var ctr := spawn_fx(&"counter", acell(3, 0), 0)
	tom = give(p, &"tomato")
	stand(p, at(0.8, 0.5), Vector3(1, 0, 0))
	await frames(3)
	await press(p, "alt")
	check(tom.slot != null and tom.slot.owner_entity == ctr, "with a free counter ahead it lands on the counter")
	# A hot grill only when clearly aimed at.
	var grill := spawn_fx(&"grill", acell(3, 0), 3)
	var patty := give(p, &"patty")
	var off := deg_to_rad(16.0)
	stand(p, at(0.8, 0.5), Vector3(cos(off), 0, sin(off)))
	await frames(3)
	await press(p, "alt")
	check(patty.is_loose(), "a raw patty tossed near (not at) the grill lands on the floor")
	patty = give(p, &"patty")
	stand(p, at(0.8, 0.5), Vector3(1, 0, 0))
	await frames(3)
	await press(p, "alt")
	check(patty.slot != null and patty.slot.owner_entity == grill, "aimed straight at it, onto the grill")
	# Never into the bin.
	var tb := spawn_fx(&"trash_bin", acell(3, 0), 3)
	tom = give(p, &"tomato")
	stand(p, at(0.8, 0.5), Vector3(1, 0, 0))
	await frames(3)
	await press(p, "alt")
	check(is_instance_valid(tom) and tom.is_loose() and (tb.get_component("TrashBin") as TrashBin).fill == 0, "tossed straight at a bin, it lands on the floor in front of it")
	# Nothing ahead: the floor at range.
	tom = give(p, &"tomato")
	stand(p, at(0.8, 3.5), Vector3(1, 0, 0))
	await frames(3)
	await press(p, "alt")
	var d := flat(tom.global_position - at(0.8, 3.5)).length()
	check(tom.is_loose() and d > 1.5 and d < 2.6, "with nothing ahead it lands on the floor %.1f m away" % d)
	var crate := w.spawn_crate(&"supply_tomatoes", 3, {"none": true})
	clear_hands(p)
	p.hold(crate)
	stand(p, at(0.8, 3.5), Vector3(1, 0, 0))
	await frames(3)
	await press(p, "alt")
	check(crate.is_loose() and flat(crate.global_position - at(0.8, 3.5)).length() <= 2.3, "a heavy crate doesn't go as far")
	# Ping with empty hands: seen by everyone, not spammable.
	clear_hands(p)
	await frames(30)
	var n := _pings
	await press(p, "alt")
	check(_pings == n + 1 and String(w.interaction.hint_for(p).get("alt", "")) == "Ping", "empty hands: ALT pings (the hint says so)")
	await press(p, "alt")
	check(_pings == n + 1, "  a second ping straight away is ignored")
	await frames(30)
	await press(p, "alt")
	check(_pings == n + 2, "  a moment later it works again")
	# Build mode: ALT rotates what you carry.
	var f := spawn_fx(&"counter", acell(2, 4), 0)
	stand(p, at(2.5, 3.3), Vector3(0, 0, 1))
	await frames(3)
	w.build.try_lift(p, f)
	var r0 := f.rot
	await press(p, "alt")
	check(p.carried_fixture == f and f.rot == (r0 + 1) % 4 and _pings == n + 2, "carrying furniture, ALT rotates it (no ping)")
	await cleanup()


# -----------------------------------------------------------------------------
# Devices
# -----------------------------------------------------------------------------

func _pad_button(pad: int, button: int, down: bool) -> void:
	var e := InputEventJoypadButton.new()
	e.device = pad
	e.button_index = button
	e.pressed = down
	Input.parse_input_event(e)
	await pframes(2)


func _key(code: int, down: bool) -> void:
	var e := InputEventKey.new()
	e.physical_keycode = code
	e.keycode = code
	e.pressed = down
	Input.parse_input_event(e)
	await pframes(2)


func t_devices() -> void:
	print("[devices]")
	var shared := []
	for a in Inputs.DEFAULTS["kb_a"]:
		for code in Inputs.DEFAULTS["kb_a"][a]:
			for b in Inputs.DEFAULTS["kb_b"]:
				if code in Inputs.DEFAULTS["kb_b"][b]:
					shared.push_back("%s/%s" % [a, b])
	check(shared.is_empty(), "the two keyboard players share no key (the old Shift clash is gone) %s" % str(shared))
	# Title screen: the device that started the game is player one.
	Inputs._menu_device = Inputs.PAD_BASE + 4
	var d := Inputs.take_primary_device()
	check(d == Inputs.PAD_BASE + 4 and Inputs.p1_confirmed, "the controller used on the title screen becomes player one")
	Inputs.p1_confirmed = false
	# In game, unconfirmed: the first device to press a button owns player one.
	clear_hands(p)
	stand(p, at(2.0, 2.5), Vector3(1, 0, 0))
	p.input_override = false
	var n := w.players().size()
	await _pad_button(6, JOY_BUTTON_A, true)
	await _pad_button(6, JOY_BUTTON_A, false)
	check(p.device == Inputs.PAD_BASE + 6 and w.players().size() == n and Inputs.p1_device == p.device, "player one started on the keyboard by default; a controller's first press takes it over (no extra player)")
	Inputs.release(p.device)
	p.device = Inputs.KB_A
	Inputs.claim(Inputs.KB_A, 0)
	p.input_override = true
	Inputs.p1_confirmed = true
	# Press to join (with a tomato right where they appear: the join press
	# must not also pick it up).
	var sp := w._player_spawn(w._free_index())
	var bait := w.spawn_item(&"tomato", {}, {"floor": [sp.x, 0.0, sp.z + 0.7, 0.0]})
	await frames(2)
	await _pad_button(8, JOY_BUTTON_A, true)
	await frames(6)
	await _pad_button(8, JOY_BUTTON_A, false)
	await frames(2)
	var p3: PlayerCharacter = null
	for pl in w.players():
		if pl.device == Inputs.PAD_BASE + 8:
			p3 = pl
	check(p3 != null and w.players().size() == n + 1, "another controller presses A: a new player joins")
	if p3 == null:
		return
	check(p3.held() == null and bait.is_loose(), "  the press that joined doesn't also grab what's in front of them")
	w.despawn(bait)
	stand(p3, at(1.5, 1.0), Vector3(1, 0, 0))
	# A tap of Back toggles the overview; holding it leaves.
	var ov := w.camera.overview
	await _pad_button(8, JOY_BUTTON_BACK, true)
	await frames(6)
	await _pad_button(8, JOY_BUTTON_BACK, false)
	await pframes(3)
	check(w.camera.overview != ov, "a tap of Back toggles the overview camera")
	w.camera.overview = ov
	var crate := w.spawn_crate(&"supply_tomatoes", 4, {"none": true})
	p3.hold(crate)
	await _pad_button(8, JOY_BUTTON_BACK, true)
	await frames(45)
	var mid := Inputs.leave_progress(Inputs.PAD_BASE + 8)
	await frames(30)
	await _pad_button(8, JOY_BUTTON_BACK, false)
	await frames(3)
	check(mid > 0.3 and mid < 1.0, "holding Back shows leave progress (%.0f%%)" % (mid * 100.0))
	check(not is_instance_valid(p3) or not p3.is_inside_tree() or p3.is_queued_for_deletion(), "holding Back for a second leaves the game")
	check(is_instance_valid(crate) and (crate.is_loose() or crate.slot != null) and crate.count == 4, "  the crate they held is put down safely")
	check(not Inputs.is_claimed(Inputs.PAD_BASE + 8) and w.camera.overview == ov, "  their controller is free again, and the overview didn't flick")
	if is_instance_valid(crate):
		w.despawn(crate)
	# Player one can't leave by holding Back.
	p.input_override = false
	await _key(KEY_TAB, true)
	await frames(75)
	await _key(KEY_TAB, false)
	p.input_override = true
	check(is_instance_valid(p) and p.is_inside_tree() and not p.is_queued_for_deletion(), "player one holding Back stays (they host the kitchen)")
	w.camera.overview = ov
	# Window focus lost: pause with a message.
	Inputs._had_focus = true
	Inputs._notification(NOTIFICATION_APPLICATION_FOCUS_OUT)
	await pframes(2)
	check(get_tree().paused and w.hud.pause_menu.visible and Inputs.notice_text() != "", "losing window focus pauses with a message: \"%s\"" % Inputs.notice_text())
	w.hud.pause_menu.close()
	await pframes(3)
	check(not get_tree().paused and Inputs.notice_text() == "", "  resuming clears it")
	# Player one's controller unplugged.
	Inputs.release(Inputs.KB_A)
	p.device = Inputs.PAD_BASE + 9
	Inputs.claim(p.device, 0)
	Inputs._on_joy_connection_changed(9, false)
	await pframes(2)
	check(get_tree().paused and "disconnected" in Inputs.notice_text() and not Inputs.p1_confirmed, "player one's controller disconnecting pauses and lets any device take over")
	w.hud.pause_menu.close()
	await pframes(3)
	Inputs.release(p.device)
	p.device = Inputs.KB_A
	Inputs.claim(Inputs.KB_A, 0)
	Inputs.p1_confirmed = true
	# Pad families and their labels.
	var fam := [["Xbox Series X Controller", &"xbox", "A"], ["PS5 Controller", &"playstation", "Cross"],
		["DualSense Wireless Controller", &"playstation", "Cross"], ["Nintendo Switch Pro Controller", &"nintendo", "B"],
		["Steam Deck", &"xbox", "A"], ["", &"xbox", "A"]]
	var fam_ok := true
	for f in fam:
		var st := Inputs.style_from_name(f[0])
		if st != f[1] or Inputs.code_label("pad", JOY_BUTTON_A, st) != f[2]:
			fam_ok = false
	check(fam_ok, "controllers are recognised by name: Xbox A, PlayStation Cross, Switch B (same bottom button)")
	Inputs._pad_styles[15] = &"playstation"
	check(Inputs.glyph(Inputs.PAD_BASE + 15, "alt") == "Triangle" and Inputs.glyph(Inputs.PAD_BASE + 15, "dash") == "Circle", "a PlayStation pad's prompts use its own names")
	Inputs._pad_styles[15] = &"nintendo"
	check(Inputs.glyph(Inputs.PAD_BASE + 15, "use") == "Y", "a Switch pad's prompts use its letters")
	Inputs._pad_styles.erase(15)


# -----------------------------------------------------------------------------
# Bindings
# -----------------------------------------------------------------------------

func t_bindings() -> void:
	print("[bindings]")
	check(Settings.get_value("input_bindings") == null and Inputs.glyph(Inputs.KB_A, "grab") == "Space", "no saved bindings (null): the defaults")
	Inputs.set_binding("kb_a", "grab", KEY_G)
	var saved = Settings.get_value("input_bindings")
	check(saved is Dictionary and saved["kb_a"]["grab"] == [KEY_G] and Inputs.glyph(Inputs.KB_A, "grab") == "G", "rebinding grab to G is saved in settings and shown as G")
	await _key(KEY_G, true)
	var on: bool = Inputs.read(Inputs.KB_A)["grab"]
	await _key(KEY_G, false)
	check(on and not Inputs.read(Inputs.KB_A)["grab"], "pressing G now grabs")
	Inputs.load_bindings()
	check(Inputs.glyph(Inputs.KB_A, "grab") == "G", "bindings load back from settings")
	var res := Inputs.set_binding("kb_a", "use", KEY_Q)
	check(res["swapped"] == "alt" and Inputs.scheme_codes("kb_a", "alt") == [KEY_E], "binding use to Q (alt's key) swaps: alt gets E")
	res = Inputs.set_binding("kb_a", "dash", KEY_ENTER)
	check(String(res["warning"]) != "", "binding a key the other keyboard player uses warns: \"%s\"" % res["warning"])
	Inputs.set_binding("kb_a", "recipe_book", KEY_B)
	var has_b := false
	for e in InputMap.action_get_events("recipe_book"):
		if e is InputEventKey and (e as InputEventKey).physical_keycode == KEY_B:
			has_b = true
	check(has_b and Inputs.hud_hint_line(1, true).begins_with("B: recipe book"), "menu actions follow too: the HUD now says \"B: recipe book\"")
	Inputs.set_binding("pad", "dash", Inputs.PAD_LT)
	var e2 := InputEventJoypadMotion.new()
	e2.device = 10
	e2.axis = JOY_AXIS_TRIGGER_LEFT
	e2.axis_value = 0.9
	Input.parse_input_event(e2)
	await pframes(2)
	check(Inputs.read(Inputs.PAD_BASE + 10)["dash"] and Inputs.glyph(Inputs.PAD_BASE + 10, "dash") == "LT", "a trigger can be bound (dash on LT)")
	e2.axis_value = 0.0
	Input.parse_input_event(e2)
	await pframes(2)
	Inputs.reset_bindings()
	check(Inputs.glyph(Inputs.KB_A, "grab") == "Space" and Inputs.glyph(Inputs.KB_A, "alt") == "Q" and Inputs.glyph(Inputs.PAD_BASE + 10, "dash") == "B", "reset brings every default back")
	check(Inputs.glyph(Inputs.KB_B, "grab") == "Enter" and Inputs.glyph(Inputs.KB_B, "use") == "/" and Inputs.glyph(Inputs.KB_A, "dash") == "Shift", "right-hand keyboard: Enter grabs, / uses; left-hand Shift dashes")
	check(Inputs.vibration_on() and not Inputs.toggle_hold() and absf(Inputs.deadzone() - 0.2) < 0.001, "options default to: vibration on, hold (not toggle), 20% deadzone")
	Settings.set_value("input_bindings", null)
	Inputs.load_bindings()


# -----------------------------------------------------------------------------
# The controls screen
# -----------------------------------------------------------------------------

func t_controls_panel() -> void:
	print("[controls screen]")
	var cp := ControlsPanel.make() as ControlsPanel
	check(cp != null, "ControlsPanel.make() builds the screen")
	w.hud.add_child(cp)
	await pframes(2)
	var focusable := true
	var buttons := 0
	for n in cp.find_children("*", "BaseButton", true, false):
		buttons += 1
		if (n as Control).focus_mode != Control.FOCUS_ALL:
			focusable = false
	for n in cp.find_children("*", "Slider", true, false):
		if (n as Control).focus_mode != Control.FOCUS_ALL:
			focusable = false
	check(buttons >= 14 and focusable, "every control on it can be reached with a controller (%d buttons)" % buttons)
	cp._pick_scheme("kb_a")
	cp._start_capture("grab")
	check(Inputs.capturing, "choosing a row waits for a key (joining is paused meanwhile)")
	await get_tree().create_timer(0.25, true, false, true).timeout
	await _key(KEY_H, true)
	await _key(KEY_H, false)
	check(Inputs.glyph(Inputs.KB_A, "grab") == "H" and not Inputs.capturing, "pressing H binds grab to H")
	cp.assign("use", KEY_H)
	check("grab" in cp.status_text().to_lower() or "grab" in String(Inputs.ACTION_NAMES["grab"]).to_lower() and cp.status_text() != "", "binding H again to use explains the swap: \"%s\"" % cp.status_text())
	cp._pick_scheme("pad")
	cp._start_capture("dash")
	await get_tree().create_timer(0.25, true, false, true).timeout
	await _pad_button(12, JOY_BUTTON_LEFT_SHOULDER, true)
	await _pad_button(12, JOY_BUTTON_LEFT_SHOULDER, false)
	check(Inputs.scheme_codes("pad", "dash") == [JOY_BUTTON_LEFT_SHOULDER], "on the controller tab, a pad button press binds it (dash on LB)")
	cp._start_capture("alt")
	await get_tree().create_timer(0.25, true, false, true).timeout
	await _key(KEY_ESCAPE, true)
	await _key(KEY_ESCAPE, false)
	check(not cp.is_capturing() and Inputs.scheme_codes("pad", "alt") == [JOY_BUTTON_Y], "Esc cancels without changing anything")
	Inputs.reset_bindings()
	check(Inputs.glyph(Inputs.KB_A, "grab") == "Space" and Inputs.scheme_codes("pad", "dash") == Inputs.DEFAULTS["pad"]["dash"], "reset all restores the defaults")
	cp.queue_free()
	Settings.set_value("input_bindings", null)
	Inputs.load_bindings()
	await pframes(2)


# -----------------------------------------------------------------------------
# Hints
# -----------------------------------------------------------------------------

func t_hints() -> void:
	print("[hints]")
	clear_hands(p)
	stand(p, at(2.0, 2.5), Vector3(1, 0, 0))
	await frames(3)
	var h := w.interaction.hint_for(p)
	var parts := PlayerChip.parts_for(h, false)
	var names := []
	for pt in parts:
		names.push_back(pt[0])
	check(h.get("idle", false) and "dash" in names and "alt" in names, "nothing in reach: the panel still shows dash and ping %s" % str(names))
	var board := spawn_fx(&"cutting_board", acell(1, 4), 2)
	w.spawn_item(&"lettuce", {}, {"slot": [board.net_id, 0]})
	stand(p, at(1.5, 3.62), Vector3(0, 0, 1))
	await frames(3)
	h = w.interaction.hint_for(p)
	parts = PlayerChip.parts_for(h, false)
	var use_part: Array = []
	for pt in parts:
		if pt[0] == "use":
			use_part = pt
	check(not use_part.is_empty() and "hold" in use_part[2] and use_part[1] == "Chop", "at the board: \"Hold [USE] Chop\"")
	check(not ("hold" in (PlayerChip.parts_for(h, true)[1][2] if PlayerChip.parts_for(h, true).size() > 1 else [])), "in toggle mode it says tap, not hold")
	await pframes(3)
	var chip: PlayerChip = w.hud._chip_rows.get(p)
	var glyphs := chip.find_children("*", "InputGlyph", true, false) if chip else []
	var labels := []
	for g in glyphs:
		labels.push_back((g as InputGlyph).label_text())
	check(chip != null and "Space" in labels and "E" in labels, "the chip draws the real keys for this player: %s" % str(labels))
	var words := []
	var visible_words := true
	for l in (chip.find_children("*", "Label", true, false) if chip else []):
		if (l as Label).text != "" and (l as Label).get_parent() is HBoxContainer and (l as Label).get_parent() != chip._hints:
			words.push_back((l as Label).text)
			if (l as Label).get_combined_minimum_size().x < 10.0:
				visible_words = false
	check(visible_words and "Chop" in words, "  next to readable words %s" % str(words))
	var chip2: PlayerChip = w.hud._chip_rows.get(p2)
	var g2 := chip2.find_children("*", "InputGlyph", true, false) if chip2 else []
	var l2 := []
	for g in g2:
		l2.push_back((g as InputGlyph).label_text())
	check(chip2 != null and not g2.is_empty() and not ("Space" in l2), "a controller player's chip shows pad buttons: %s" % str(l2))
	check(not ("R:" in w.hud._join_hint.text) or Inputs.glyph(Inputs.KB_A, "recipe_book") == "R", "the HUD's hint line comes from the bindings: \"%s\"" % w.hud._join_hint.text)
	await cleanup()


# -----------------------------------------------------------------------------
# Vibration
# -----------------------------------------------------------------------------

func t_rumble() -> void:
	print("[vibration]")
	var got := []
	var rec := func(dev, _weak, _strong): got.push_back(dev)
	Inputs.rumbled.connect(rec)
	stand(p2, at(1.0, 1.0), Vector3(1, 0, 0))
	await frames(2)
	await press(p2, "dash", 1)
	check(got.has(p2.device), "a controller player's dash gives a short buzz")
	got.clear()
	await press(p, "dash", 1)
	check(got.is_empty(), "  a keyboard player's dash doesn't try to vibrate anything")
	Events.customer_left.emit(false, Vector3.ZERO)
	check(got.has(p2.device), "a walkout buzzes every controller")
	got.clear()
	Events.order_served.emit(&"burger", 1.0, p2.global_position)
	check(got.has(p2.device), "serving a dish buzzes the server's controller")
	got.clear()
	var grill: Fixture = w.grid.fixtures_of(&"grill")[0]
	var patty: FoodItem = w.spawn_item(&"patty", {}, {"slot": [grill.net_id, 0]})
	var prof: CookProfile = patty.def.cook_profile
	var bad := -1
	for i in range(prof.perfect_stage + 1, prof.stage_ends.size()):
		if prof.stage_quality[i] < 0.5:
			bad = i
			break
	patty.cook = prof.stage_ends[bad - 1] - prof.rate * Difficulty.factor("overcook") * 0.6
	stand(p2, grill.global_position + grill.front_vec() * 1.2, -grill.front_vec())
	var burned := false
	for i in 240:
		await frames(1)
		if got.has(p2.device):
			burned = true
			break
	w.despawn(patty)
	check(bad > 0 and burned, "food starting to burn buzzes controllers nearby")
	got.clear()
	Settings.set_value("input_vibration", false)
	Events.customer_left.emit(false, Vector3.ZERO)
	await frames(40)
	await press(p2, "dash", 1)
	check(got.is_empty(), "with vibration off, nothing vibrates")
	Settings.set_value("input_vibration", null)
	Inputs.rumbled.disconnect(rec)
	await cleanup()
