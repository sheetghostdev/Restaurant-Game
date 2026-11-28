extends Node
## Three-process test: one host and two joiners.
##   tools/dev/gd.sh net net_three_test
## gd.sh starts the host and client A; the host starts client B itself (same
## engine, same port, same user folder). The host drives the steps with
## `_step` messages. Both joiners must see three players, each other's
## requests and movement, and the host closing the game. B writes its result
## to a file that A reads, so A's exit code covers both.

const B_RESULT := "user://net_three_b.txt"

var main: Node
var role := "host"
var w: GameWorld
var fails := 0
var _msgs: Array[String] = []
var _step_name := ""
var _b_pid := -1


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	if "--net-host" in args:
		role = "host"
	elif "--net-client-b" in args:
		role = "b"
	else:
		role = "a"
	Saves.active_slot = "net_three_" + role
	Saves.delete()
	main = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await get_tree().process_frame
	if role == "host":
		await _host()
	else:
		await _client()


func wait(sec: float) -> void:
	await get_tree().create_timer(sec).timeout


func tag() -> String:
	return "CLIENT" if role == "a" else "CLIENT-B"


func fail(msg: String) -> void:
	fails += 1
	_msgs.push_back(msg)
	print("%s FAIL: %s" % [tag(), msg])


# -----------------------------------------------------------------------------
# Host
# -----------------------------------------------------------------------------

func _host() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(B_RESULT))
	main.start_host()
	w = GameWorld.current
	_b_pid = OS.create_process(OS.get_executable_path(), ["--headless", "--path", ProjectSettings.globalize_path("res://"), "res://tests/net_three_test.tscn", "--", "--net-client-b"])
	print("HOST: started client B (pid %d)" % _b_pid)
	var t := 0.0
	while Net.ready_peers().size() < 2 and t < 60.0:
		await wait(0.25)
		t += 0.25
	print("HOST: ready peers %d after %.1f s, players %d" % [Net.ready_peers().size(), t, w.players().size()])
	await wait(2.0)
	_step.rpc("act")
	# Wait for what the joiners did (not a fixed time: this machine may be
	# busy): B's walk seen here and both requests applied.
	t = 0.0
	while t < 90.0 and not (_b_walked and int(w.deliveries.order.get(&"supply_beef", 0)) == 2 and w.deliveries.is_auto(&"supply_beef") and _b_moved()):
		await wait(0.25)
		t += 0.25
	print("HOST: joiners done after %.1f s (B walked %s, seen moved %s)" % [t, _b_walked, _b_moved()])
	_step.rpc("check")
	t = 0.0
	while _checked < 2 and t < 60.0:
		await wait(0.25)
		t += 0.25
	await wait(0.5)
	print("HOST: orders %s, auto %s; closing the game" % [w.deliveries.order, w.deliveries.auto_order])
	main.return_to_menu()
	await wait(4.0)
	if _b_pid > 0 and OS.is_process_running(_b_pid):
		OS.kill(_b_pid)
	Saves.delete()
	get_tree().quit()


@rpc("authority", "reliable")
func _step(name: String) -> void:
	_step_name = name


var _b_walked := false
var _checked := 0


## A joiner -> host: done checking (the host may close the game now).
@rpc("any_peer", "reliable")
func _done_checking() -> void:
	_checked += 1


## Client B -> host: done walking.
@rpc("any_peer", "reliable")
func _walked() -> void:
	_b_walked = true


func _b_moved() -> bool:
	for p in w.players():
		if p.player_name == "Bee" and p.global_position.distance_to(w._player_spawn(p.player_index)) >= 1.5:
			return true
	return false


func _wait_step(name: String, limit: float) -> bool:
	var t := 0.0
	while _step_name != name and t < limit:
		await wait(0.1)
		t += 0.1
	return _step_name == name


# -----------------------------------------------------------------------------
# Clients
# -----------------------------------------------------------------------------

func _client() -> void:
	await wait(2.0 if role == "a" else 1.0)
	Net.player_name = "Ay" if role == "a" else "Bee"
	var ended := []
	Net.disconnected.connect(func(r): ended.push_back(r))
	main.start_join("127.0.0.1")
	var t := 0.0
	while GameWorld.current == null and t < 30.0:
		await wait(0.25)
		t += 0.25
	w = GameWorld.current
	if w == null:
		fail("never received the world")
		_finish()
		return
	if not await _wait_step("act", 60.0):
		fail("the host never said go")
		_finish()
		return
	var me: PlayerCharacter = null
	for p in w.players():
		if p.is_local():
			me = p
	var start := me.global_position if me else Vector3.ZERO
	var dir := _free_dir(me) if me else Vector3.ZERO
	if role == "a":
		Net.request("standing", ["supply_beef", 2])
	else:
		Net.request("auto_order", ["supply_beef", true])
		# Walk two metres where nothing is in the way, a little each frame.
		if me:
			me.input_override = true
			me.set_input(Vector2.ZERO, false, false, false, false)
			for i in 40:
				me.global_position += dir * 0.05
				await get_tree().physics_frame
		_walked.rpc_id(1)
	await _wait_step("check", 120.0)
	var players := w.players()
	var locals := 0
	var other: PlayerCharacter = null
	for p in players:
		if p.is_local():
			locals += 1
		elif p.player_name == ("Bee" if role == "a" else "Ay"):
			other = p
	print("%s: players %d (local %d), beef order %s auto %s" % [tag(), players.size(), locals, w.deliveries.order.get(&"supply_beef", 0), w.deliveries.is_auto(&"supply_beef")])
	if players.size() != 3: fail("expected 3 players, got %d" % players.size())
	if locals != 1: fail("expected 1 local player, got %d" % locals)
	if other == null: fail("the other joiner's player isn't here")
	if int(w.deliveries.order.get(&"supply_beef", 0)) != 2: fail("client A's order didn't reach everyone")
	if not w.deliveries.is_auto(&"supply_beef"): fail("client B's auto order didn't reach everyone")
	if role == "a" and other:
		# The host has seen it; give our copy a moment to play it back.
		t = 0.0
		while other.global_position.distance_to(_spawn(other)) < 1.5 and t < 15.0:
			await wait(0.2)
			t += 0.2
	if role == "a" and other and other.global_position.distance_to(_spawn(other)) < 1.5:
		fail("client B's walk wasn't seen here (%.2f m from its spawn)" % other.global_position.distance_to(_spawn(other)))
	if role == "b" and me and me.global_position.distance_to(start + dir * 2.0) > 0.3:
		fail("our walk was corrected (%.2f m off, going %s)" % [me.global_position.distance_to(start + dir * 2.0), dir])
	_done_checking.rpc_id(1)
	t = 0.0
	while ended.is_empty() and t < 60.0:
		await wait(0.2)
		t += 0.2
	var why := String(ended[0]) if not ended.is_empty() else "(nothing)"
	print("%s: session ended: %s" % [tag(), why])
	if why != "The host closed the game.": fail("the host closing the game wasn't reported as such")
	if role == "a":
		await _read_b()
	_finish()


## Where the host spawned a player.
func _spawn(p: PlayerCharacter) -> Vector3:
	return w._player_spawn(p.player_index)


## A direction to walk three metres in without meeting a wall, a fixture or
## another player (who joins first, and so stands where, varies).
func _free_dir(me: PlayerCharacter) -> Vector3:
	var from := me.global_position
	for d in [Vector3(0, 0, 1), Vector3(0, 0, -1), Vector3(1, 0, 0), Vector3(-1, 0, 0)]:
		var ok := true
		var prev := GameConst.world_to_cell(from)
		for i in range(1, 4):
			var c := GameConst.world_to_cell(from + d * float(i))
			if not w.grid.walkable(c) or (c != prev and w.grid.wall_between(prev, c)):
				ok = false
				break
			prev = c
		for p in w.players():
			if p != me and Geometry3D.get_closest_point_to_segment(p.global_position, from, from + d * 3.0).distance_to(p.global_position) < 1.0:
				ok = false
		if ok:
			return d
	return Vector3(0, 0, 1)


func _read_b() -> void:
	var t := 0.0
	while not FileAccess.file_exists(B_RESULT) and t < 20.0:
		await wait(0.25)
		t += 0.25
	var f := FileAccess.open(B_RESULT, FileAccess.READ)
	if f == null:
		fail("client B never reported")
		return
	var text := f.get_as_text().strip_edges()
	print("CLIENT: client B says: %s" % text)
	if not text.begins_with("PASS"):
		fail("client B failed")


func _finish() -> void:
	var res := "%s (%d failures)%s" % ["PASS" if fails == 0 else "FAIL", fails, (": " + "; ".join(_msgs)) if fails > 0 else ""]
	if role == "b":
		var f := FileAccess.open(B_RESULT, FileAccess.WRITE)
		if f:
			f.store_string(res)
			f.close()
	print("%s RESULT: %s" % [tag(), res])
	Saves.delete()
	get_tree().quit(1 if fails > 0 else 0)
