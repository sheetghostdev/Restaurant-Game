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
	await wait(4.0)
	_step.rpc("check")
	await wait(3.0)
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
	if role == "a":
		Net.request("standing", ["supply_beef", 2])
	else:
		Net.request("auto_order", ["supply_beef", true])
		# Walk two metres, a little each frame.
		if me:
			me.input_override = true
			me.set_input(Vector2.ZERO, false, false, false, false)
			for i in 40:
				me.global_position += Vector3(0.05, 0, 0)
				await get_tree().physics_frame
	await _wait_step("check", 20.0)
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
	if role == "a" and other and absf(other.global_position.x - (_spawn_x(other))) < 1.5:
		fail("client B's walk wasn't seen here (x %.2f)" % other.global_position.x)
	if role == "b" and me and me.global_position.distance_to(start + Vector3(2, 0, 0)) > 0.3:
		fail("our walk was corrected (%.2f m off)" % me.global_position.distance_to(start + Vector3(2, 0, 0)))
	t = 0.0
	while ended.is_empty() and t < 15.0:
		await wait(0.2)
		t += 0.2
	var why := String(ended[0]) if not ended.is_empty() else "(nothing)"
	print("%s: session ended: %s" % [tag(), why])
	if why != "The host closed the game.": fail("the host closing the game wasn't reported as such")
	if role == "a":
		await _read_b()
	_finish()


## Where the host spawned a player (GameWorld._player_spawn).
func _spawn_x(p: PlayerCharacter) -> float:
	var c := w.grid.street_point("player_spawn", Vector2i(12, 4))
	return GameConst.cell_center(c).x + (p.player_index % 3 - 1) * 0.8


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
