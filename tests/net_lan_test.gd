extends Node
## Two-process test of LAN play: the joiner finds the host on the network,
## with its restaurant, place, players and version, and joins it without
## typing an address. The join screen lists it. When the host stops, the
## game leaves the list.
##   tools/dev/gd.sh net net_lan_test

var main: Node
var is_host := false
var fails := 0
var checks := 0
var _close := false


func _ready() -> void:
	is_host = "--net-host" in OS.get_cmdline_user_args()
	Saves.active_slot = "net_lan_host" if is_host else "net_lan_client"
	Saves.delete()
	main = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await get_tree().process_frame
	if is_host:
		await _host()
	else:
		await _client()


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


func _host() -> void:
	Net.player_name = "Hosty"
	main.start_host({"name": "Lan Test Diner"})
	var w := GameWorld.current
	print("HOST: hosting %s at %s; %s" % [w.restaurant_name, w.location.display_name, Net.reach_text()])
	var t := 0.0
	while not _close and t < 200.0:
		await wait(0.25)
		t += 0.25
	print("HOST: closing the game")
	main.return_to_menu()
	await wait(15.0)
	Saves.delete()
	get_tree().quit()


@rpc("any_peer", "reliable")
func _cmd_close() -> void:
	_close = true


func _lan_games() -> Array:
	return Net.found_games().filter(func(g): return String(g.get("kind", "")) == "lan")


func _client() -> void:
	await wait(1.0)
	var choices := Net.transport_choices()
	print("CLIENT: ways to play: %s" % [choices.map(func(c): return "%s=%s" % [c["kind"], c["available"]])])
	# The join screen, as a player would open it.
	main.menu._open_lobby("join")
	var lobby: LobbyPanel = main.menu._lobby
	var found := await _until(func(): return not _lan_games().is_empty(), 60.0)
	check(found, "the host was found on the network")
	if not found:
		_finish()
		return
	var g: Dictionary = _lan_games()[0]
	print("CLIENT: found %s" % [g])
	check(String(g.get("name", "")) == "Lan Test Diner", "with its restaurant's name (%s)" % g.get("name", ""))
	check(String(g.get("place", "")) == "Main Street", "and its place (%s)" % g.get("place", ""))
	check(String(g.get("host", "")) == "Hosty", "and who hosts (%s)" % g.get("host", ""))
	check(int(g.get("players", 0)) == 1 and int(g.get("max", 0)) == GameConst.MAX_PLAYERS, "and its players (%s of %s)" % [g.get("players"), g.get("max")])
	check(String(g.get("version", "")) == Net.build_version() and bool(g.get("joinable", false)), "and a matching version, so it can be joined")
	await _until(func(): return _list_has(lobby, "Lan Test Diner"), 5.0)
	check(_list_has(lobby, "Lan Test Diner"), "the join screen lists it")
	# Join by picking it: no address typed.
	lobby.join_chosen.emit(g)
	var got := await _until(func(): return GameWorld.current != null, 60.0)
	check(got, "joined without typing an address")
	if not got:
		_finish()
		return
	var w := GameWorld.current
	await _until(func(): return w.players().size() == 2, 20.0)
	check(w.players().size() == 2, "both players are in the restaurant (%d)" % w.players().size())
	check(w.restaurant_name == "Lan Test Diner", "the host's restaurant (%s)" % w.restaurant_name)
	check(Net.can_rejoin() and String(Net.last_target.get("kind", "")) == "lan", "the game is remembered for rejoining")
	var ended := []
	Net.disconnected.connect(func(r): ended.push_back(r))
	_cmd_close.rpc_id(1)
	await _until(func(): return not ended.is_empty(), 20.0)
	check(not ended.is_empty() and String(ended[0]) == "The host closed the game.", "the host closing is reported (%s)" % [ended])
	check(not Net.offer_rejoin(), "no rejoin is offered when the host closed the game")
	await _until(func(): return main.menu != null, 10.0)
	Net.start_discovery()
	var gone := await _until(func(): return _lan_games().is_empty(), 20.0)
	check(gone, "a closed game leaves the list")
	Net.stop_discovery()
	_finish()


func _list_has(lobby: LobbyPanel, text: String) -> bool:
	if not is_instance_valid(lobby) or lobby._list == null:
		return false
	for c in lobby._list.get_children():
		if c is Button and text in (c as Button).text and not (c as Button).disabled:
			return true
	return false


func _finish() -> void:
	print("CLIENT RESULT: %s (%d checks, %d failures)" % ["PASS" if fails == 0 else "FAIL", checks, fails])
	print("==== %d checks, %d failures ====" % [checks, fails])
	Saves.delete()
	get_tree().quit(1 if fails > 0 else 0)
