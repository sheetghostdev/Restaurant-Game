extends Node
## Two-process test of couch players on a joining machine.
##   tools/dev/gd.sh net net_couch_test
## The joiner's first player uses a gamepad (the device used on the title
## screen). A second person on the same machine presses to join (right-hand
## keys) and gets a player owned by that machine. When the game is full a
## further join is refused and doesn't stay queued. The second player holds
## to leave: what they held is put down, not lost. With room again, a new
## couch player gets in on the device that asked.

var main: Node
var is_host := false
var w: GameWorld
var fails := 0
var checks := 0
var _replies := {}
var _toasts: Array = []
var _client := 0
var _done := false


func _ready() -> void:
	is_host = "--net-host" in OS.get_cmdline_user_args()
	Saves.active_slot = "net_couch_host" if is_host else "net_couch_client"
	Saves.delete()
	main = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await get_tree().process_frame
	if is_host:
		await _host()
	else:
		await _client_run()


func wait(sec: float) -> void:
	await get_tree().create_timer(sec).timeout


func _until(cond: Callable, limit: float) -> bool:
	var t := 0.0
	while not cond.call() and t < limit:
		await wait(0.1)
		t += 0.1
	return cond.call()


func check(ok: bool, msg: String) -> void:
	checks += 1
	print("CLIENT: %s %s" % ["ok  " if ok else "FAIL:", msg])
	if not ok:
		fails += 1


# Host ------------------------------------------------------------------------

func _host() -> void:
	main.start_host()
	w = GameWorld.current
	var t := 0.0
	while not _done and t < 200.0:
		await wait(0.25)
		t += 0.25
	print("HOST: done, players %d" % w.players().size())
	await wait(1.0)
	Saves.delete()
	get_tree().quit()


@rpc("any_peer", "reliable")
func _cmd(name: String, arg: Variant) -> void:
	if not is_host:
		return
	_client = multiplayer.get_remote_sender_id()
	w = GameWorld.current
	var data: Variant = null
	match name:
		"players":
			data = [w.players().size(), w.players().filter(func(p): return p.peer_id == _client).size()]
		"give":
			var p := w.get_entity(int(arg)) as PlayerCharacter
			if p and p.held() == null:
				var it := w.spawn_item(&"lettuce")
				p.hold(it)
				it.mark_dirty()
			data = int(p.held().net_id) if p and p.held() else 0
		"fill":
			var dev := 200
			while w.players().size() < GameConst.MAX_PLAYERS:
				var q := w.add_local_player(dev)
				dev += 1
				if q:
					q.input_override = true
			data = w.players().size()
		"where_item":
			var it2 := w.get_entity(int(arg)) as Item
			data = it2.get_location() if it2 else {"gone": true}
		"done":
			_done = true
	_reply.rpc_id(_client, name, data)


@rpc("authority", "reliable")
func _reply(name: String, data: Variant) -> void:
	_replies[name] = data


func ask(name: String, arg: Variant = null) -> Variant:
	_replies.erase(name)
	_cmd.rpc_id(1, name, arg)
	if not await _until(func(): return _replies.has(name), 10.0):
		check(false, "the host never answered '%s'" % name)
		return null
	return _replies[name]


# Client ----------------------------------------------------------------------

func _locals() -> Array:
	return w.players().filter(func(p): return p.is_local())


func _client_run() -> void:
	Events.toast.connect(func(t, k, _c): _toasts.push_back([t, k]))
	await wait(2.0)
	# Somebody pressed a button on a gamepad on the title screen.
	Inputs._menu_device = Inputs.PAD_BASE
	main.start_join("127.0.0.1")
	if not await _until(func(): return GameWorld.current != null, 60.0):
		check(false, "never received the world")
		_finish()
		return
	w = GameWorld.current
	await _until(func(): return _locals().size() == 1, 20.0)
	var p1: PlayerCharacter = _locals()[0] if not _locals().is_empty() else null
	check(p1 != null and p1.device == Inputs.PAD_BASE, "the first player plays with the gamepad (device %s)" % (p1.device if p1 else -1))
	# A second person on this machine presses GRAB on the right-hand keys.
	Inputs.device_join_requested.emit(Inputs.KB_B)
	await _until(func(): return _locals().size() == 2, 15.0)
	var p2: PlayerCharacter = null
	for p in _locals():
		if p != p1:
			p2 = p
	check(p2 != null and p2.device == Inputs.KB_B, "a couch player joined on the right-hand keys (device %s)" % (p2.device if p2 else -1))
	check(p2 != null and p2.peer_id == Net.my_id(), "owned by this machine")
	var n = await ask("players")
	check(n is Array and n[0] == 3 and n[1] == 2, "the host has 3 players, 2 of them ours (%s)" % [n])
	if p2 == null:
		_finish()
		return
	p2.input_override = true
	var item_id = await ask("give", p2.net_id)
	await _until(func(): return p2.held() != null, 10.0)
	check(p2.held() != null and p2.held().net_id == item_id, "the couch player holds something")
	# The game fills up; one more join is refused and forgotten.
	await ask("fill")
	await _until(func(): return w.players().size() == GameConst.MAX_PLAYERS, 15.0)
	_toasts.clear()
	Inputs.device_join_requested.emit(Inputs.KB_A)
	await _until(func(): return Inputs.pending_online_joins().is_empty(), 10.0)
	await wait(1.0)
	check(Inputs.pending_online_joins().is_empty(), "the refused join isn't left waiting (%s)" % [Inputs.pending_online_joins()])
	check(_locals().size() == 2 and w.players().size() == GameConst.MAX_PLAYERS, "no seventh player (%d)" % w.players().size())
	var told := _toasts.any(func(t): return "full" in String(t[0]))
	check(told, "and we are told the game is full")
	check(not Inputs.is_claimed(Inputs.KB_A), "the left-hand keys are still free")
	# The couch player holds "back" to leave (here: the same call).
	p2.leave_game()
	await _until(func(): return _locals().size() == 1, 10.0)
	check(_locals().size() == 1 and _locals()[0] == p1, "the couch player left; the first one stays")
	check(not Inputs.is_claimed(Inputs.KB_B), "their keys are free again")
	await wait(0.5)
	var loc = await ask("where_item", item_id)
	check(loc is Dictionary and (loc.has("floor") or (loc.has("slot") and int(loc["slot"][0]) != p2.net_id)), "what they held was put down, not lost (%s)" % [loc])
	n = await ask("players")
	check(n is Array and n[0] == GameConst.MAX_PLAYERS - 1 and n[1] == 1, "the host agrees (%s)" % [n])
	# With room again, a new couch player gets in on the device that asked.
	Inputs.device_join_requested.emit(Inputs.KB_A)
	await _until(func(): return _locals().size() == 2, 15.0)
	var p3: PlayerCharacter = null
	for p in _locals():
		if p != p1:
			p3 = p
	check(p3 != null and p3.device == Inputs.KB_A, "a new couch player gets the left-hand keys (device %s)" % (p3.device if p3 else -1))
	check(p1.device == Inputs.PAD_BASE, "and the first player still has the gamepad")
	await ask("done")
	_finish()


func _finish() -> void:
	print("CLIENT RESULT: %s (%d checks, %d failures)" % ["PASS" if fails == 0 else "FAIL", checks, fails])
	print("==== %d checks, %d failures ====" % [checks, fails])
	Saves.delete()
	get_tree().quit(1 if fails > 0 else 0)
