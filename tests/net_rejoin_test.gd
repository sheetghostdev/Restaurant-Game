extends Node
## Two-process test of coming and going mid-day.
##   tools/dev/gd.sh net net_rejoin_test
## The joiner's connection drops without a goodbye while holding something.
## The host puts the item down and says who left; the joiner's title screen
## says what happened and offers Rejoin; pressing it gets back into the same
## game, mid-service, with the same name and colour. The pause menu lists
## who is here, and a joiner has no "Save game".

var main: Node
var is_host := false
var w: GameWorld
var fails := 0
var checks := 0
var _replies := {}
var _client := 0
var _done := false


func _ready() -> void:
	is_host = "--net-host" in OS.get_cmdline_user_args()
	Saves.active_slot = "net_rejoin_host" if is_host else "net_rejoin_client"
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

var _notes: Array = []


func _host() -> void:
	main.start_host()
	w = GameWorld.current
	w.day.auto_open = false
	w.day.open_restaurant()
	Events.toast.connect(func(t, _k, _c): _notes.push_back(String(t)))
	var t := 0.0
	while not _done and t < 200.0:
		await wait(0.25)
		t += 0.25
	print("HOST: done; notes: %s" % [_notes.filter(func(n): return "left" in n or "joined" in n)])
	await wait(1.0)
	Saves.delete()
	get_tree().quit()


@rpc("any_peer", "reliable")
func _cmd(name: String, arg: Variant) -> void:
	if not is_host:
		return
	var from := multiplayer.get_remote_sender_id()
	w = GameWorld.current
	var data: Variant = null
	match name:
		"players":
			data = w.players().size()
		"give":
			var p := w.get_entity(int(arg)) as PlayerCharacter
			if p and p.held() == null:
				var it := w.spawn_item(&"potato")
				p.hold(it)
				it.mark_dirty()
			data = int(p.held().net_id) if p and p.held() else 0
		"where_item":
			var it2 := w.get_entity(int(arg)) as Item
			data = it2.get_location() if it2 else {"gone": true}
		"left_note":
			data = _notes.any(func(n): return String(n).ends_with(" left"))
		"phase":
			data = w.day.phase
		"done":
			_done = true
	_reply.rpc_id(from, name, data)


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

func _mine() -> PlayerCharacter:
	var cw := GameWorld.current
	if cw == null:
		return null
	for p in cw.players():
		if p.is_local():
			return p
	return null


func _client_run() -> void:
	await wait(2.0)
	Net.player_name = "Comeback"
	main.start_join("127.0.0.1")
	if not await _until(func(): return GameWorld.current != null and _mine() != null, 60.0):
		check(false, "never got into the game")
		_finish()
		return
	w = GameWorld.current
	var me := _mine()
	me.input_override = true
	var index := me.player_index
	await _pause_menu_check()
	var item_id = await ask("give", me.net_id)
	await _until(func(): return me.held() != null, 10.0)
	check(me.held() != null, "we hold something")
	# The connection drops: no goodbye.
	var ended := []
	Net.disconnected.connect(func(r): ended.push_back(r))
	Net.drop_connection()
	await _until(func(): return not ended.is_empty() and main.menu != null, 10.0)
	check(not ended.is_empty() and "Lost the connection" in String(ended[0]), "the drop is reported (%s)" % [ended])
	check(main.menu != null and main.menu.has_rejoin(), "the title screen offers Rejoin")
	check(Net.offer_rejoin() and Net.rejoin_label() == "127.0.0.1", "for the same game (%s)" % Net.rejoin_label())
	# Meanwhile on the host. Ask through a fresh connection: rejoin first.
	main.rejoin()
	var back := await _until(func(): return GameWorld.current != null and _mine() != null, 60.0)
	check(back, "Rejoin got us back in")
	if not back:
		_finish()
		return
	w = GameWorld.current
	me = _mine()
	check(not main.menu or not is_instance_valid(main.menu), "the title screen is gone")
	check(w.day.phase == GameConst.Phase.SERVICE, "mid-service, as the host is (%s)" % w.day.phase_name())
	check(me.player_name == "Comeback" and me.player_index == index, "same name and colour (%s, %d -> %d)" % [me.player_name, index, me.player_index])
	var n = await ask("players")
	check(n == 2, "the host has two players again, not three (%s)" % [n])
	var loc = await ask("where_item", item_id)
	check(loc is Dictionary and (loc.has("floor") or loc.has("slot")) and not loc.has("gone"), "what we held when we dropped was put down (%s)" % [loc])
	var noted = await ask("left_note")
	check(noted == true, "the host was told we left")
	await ask("done")
	_finish()


## The pause menu on a joiner: who is here, and no saving.
func _pause_menu_check() -> void:
	var pm: PauseMenu = w.hud.pause_menu
	pm.open()
	await get_tree().process_frame
	await get_tree().process_frame
	var save_shown := false
	var names := ""
	for b in pm.find_children("*", "Button", true, false):
		if (b as Button).text == "Save game" and (b as Button).is_visible_in_tree():
			save_shown = true
	for l in pm.find_children("*", "Label", true, false):
		if (l as Label).is_visible_in_tree():
			names += (l as Label).text + " | "
	check(not save_shown, "a joiner's pause menu has no Save game")
	check("Comeback" in names and "(host)" in names, "and lists who is here (%s)" % names.left(200))
	pm.close()


func _finish() -> void:
	print("CLIENT RESULT: %s (%d checks, %d failures)" % ["PASS" if fails == 0 else "FAIL", checks, fails])
	print("==== %d checks, %d failures ====" % [checks, fails])
	Saves.delete()
	get_tree().quit(1 if fails > 0 else 0)
