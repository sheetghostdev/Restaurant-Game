extends Node
## Headless, single-process test of the net core's rules: request argument
## validation, the request registry (host-only, phases, unknown actions),
## the handshake's checks, name cleaning, shared channels, the money guards
## and movement clamping. No sockets are opened.
## Run: tools/dev/gd.sh test netcore_test

var failures := 0
var checks := 0
var main: Node
var w: GameWorld
var _log: Array[String] = []
var _toasts: Array = []
var _ran: Array = []


func _ready() -> void:
	Saves.active_slot = "netcore_test"
	Saves.delete()
	main = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await get_tree().process_frame
	main.start_offline(false, {})
	await get_tree().create_timer(0.5).timeout
	w = GameWorld.current
	Events.toast.connect(func(t, k, _c): _toasts.push_back([t, k]))
	t_args()
	t_names()
	t_hello()
	t_registry()
	t_money()
	t_channels()
	t_toasts()
	t_motion()
	await t_misc()
	print("")
	print("==== %d checks, %d failures ====" % [checks, failures])
	for l in _log:
		print(l)
	Saves.delete()
	get_tree().quit(1 if failures > 0 else 0)


func check(cond: bool, msg: String) -> void:
	checks += 1
	if cond:
		print("  ok   ", msg)
	else:
		failures += 1
		print("  FAIL ", msg)
		_log.push_back("FAIL: " + msg)


func t_args() -> void:
	print("[arguments]")
	var S := TYPE_STRING
	var I := TYPE_INT
	check(Net.check_args(["a", 2], [S, I]) == ["a", 2], "right arity and types pass")
	check(Net.check_args(["a"], [S, I]) == null, "too few arguments are refused")
	check(Net.check_args(["a", 2, 3], [S, I]) == null, "too many arguments are refused")
	check(Net.check_args([2, "a"], [S, I]) == null, "wrong types are refused")
	check(Net.check_args(["a", 2.0], [S, I]) == null, "a float is not an int")
	check(Net.check_args([3], [TYPE_FLOAT]) == [3.0], "an int is fine where a float is wanted")
	check(Net.check_args([NAN], [TYPE_FLOAT]) == null and Net.check_args([INF], [TYPE_FLOAT]) == null, "NaN and infinity are refused")
	var sn = Net.check_args([&"beef"], [S])
	check(sn != null and typeof(sn[0]) == TYPE_STRING, "a StringName arrives as a String")
	check(Net.check_args(["x".repeat(500)], [S]) == null, "an over-long string is refused")
	check(Net.check_args(["give_money", 500], [S], 2) == ["give_money", 500], "extra plain values are allowed when declared")
	check(Net.check_args(["give_money", [1, 2]], [S], 2) == null, "an extra container value is refused")
	check(Net.check_args(["a", {}], [S, TYPE_BOOL]) == null, "a dictionary for a bool is refused")
	check(Net.check_args("not an array", [S]) == null, "arguments that aren't a list are refused")


func t_names() -> void:
	print("[names]")
	check(Net.sanitize_name("Chef") == "Chef", "a plain name is kept")
	check(Net.sanitize_name("A very long name that goes on").length() == Net.NAME_MAX, "names are capped at %d" % Net.NAME_MAX)
	check(Net.sanitize_name("Bad\nna\tme\u0007") == "Badname", "control characters are removed")
	check(Net.sanitize_name("  two   spaces ") == "two spaces", "spaces are tidied")
	check(Net.sanitize_name(42) == "", "a name that isn't text is empty")


func t_hello() -> void:
	print("[handshake]")
	var mine := Net.hello_info()
	check(String(mine["v"]) == String(ProjectSettings.get_setting("application/config/version")), "the hello carries the build version")
	check(String(mine["content"]).length() == 32 and Net.content_hash() == mine["content"], "and a content fingerprint")
	check(Net.hello_problem(mine, mine, 1) == "", "the same build is welcome")
	var other := mine.duplicate()
	other["v"] = "0.0.1"
	var why := Net.hello_problem(other, mine, 1)
	check(why.begins_with("The host is on version %s, you are on 0.0.1" % mine["v"]), "a different version is refused, in plain words (%s)" % why)
	other = mine.duplicate()
	other["proto"] = 999
	check(Net.hello_problem(other, mine, 1) != "", "a different protocol is refused")
	other = mine.duplicate()
	other["content"] = "x"
	check(Net.hello_problem(other, mine, 1).contains("content"), "different content is refused")
	other = mine.duplicate()
	other["name"] = "n".repeat(200)
	check(Net.hello_problem(other, mine, 1) != "", "an absurd name is refused")
	check(Net.hello_problem(mine, mine, GameConst.MAX_PLAYERS).contains("full"), "a full game is refused")
	check(Net.hello_problem({}, mine, 1) != "", "an empty hello is refused")


func t_registry() -> void:
	print("[registry]")
	Net.register_request("t_echo", func(a, f): _ran.push_back([a, f]), {"args": [TYPE_INT]})
	Net.register_request("t_host", func(a, f): _ran.push_back(["host", f]), {"host_only": true})
	Net.register_request("t_evening", func(a, f): _ran.push_back(["eve", f]), {"phases": [GameConst.Phase.EVENING]})
	_ran.clear()
	check(Net._dispatch("t_echo", [5], 1) and _ran == [[[5], 1]], "a valid request runs with its arguments and sender")
	_ran.clear()
	check(not Net._dispatch("t_echo", ["5"], 3) and _ran.is_empty(), "bad arguments never reach the handler")
	check(not Net._dispatch("t_host", [], 3) and _ran.is_empty(), "a host-only request from a client is refused")
	check(Net._dispatch("t_host", [], 1), "and allowed for the host")
	check(not Net._dispatch("t_evening", [], 1), "a request outside its phases is refused (now %s)" % w.day.phase_name())
	check(not Net._dispatch("no_such_thing", [1, 2], 3), "an unknown request is dropped, no crash")
	for a in ["buy_fixture", "call_rep", "buy_upgrade", "buy_expansion", "hire", "dismiss", "rush_order", "standing", "auto_order", "strike", "continue_results", "headline", "tour_next", "tour_end", "save"]:
		if not Net.has_request(a):
			check(false, "built-in request %s is registered" % a)
	check(Net.has_request("debug") == Net.dev_tools_enabled(), "the debug request exists only with dev tools")
	check(Net.dev_tools_enabled(), "dev tools are on in this (debug) build")
	check(not Net._dispatch("tour_end", [], 3), "a client can't end the tour")
	check(not Net._dispatch("save", [], 3), "a client can't save the host's game")
	var money := w.economy.money
	Net._dispatch("debug", ["give_money", 500], 3)
	check(w.economy.money == money, "a client can't use debug commands")
	Net._dispatch("debug", ["give_money", 500], 1)
	check(absf(w.economy.money - money - 500.0) < 0.01, "the host can")
	Net._dispatch("debug", ["give_money", 1e12], 1)
	check(w.economy.money < money + 500.0 + NetRequests.DEBUG_NUMBER + 1.0, "debug numbers are clamped")
	w.economy.setup_new(money, w.economy.reputation)


func t_money() -> void:
	print("[money]")
	var money := w.economy.money
	Net._dispatch("rush_order", ["supply_beef", -5], 3)
	check(w.economy.money == money, "a negative rush order changes nothing (%.0f)" % w.economy.money)
	check(not w.deliveries.rush_order(&"supply_beef", -3), "the delivery side refuses it too")
	check(not w.economy.spend(-100.0, "test") and w.economy.money == money, "spending a negative amount is refused")
	check(not w.economy.spend(NAN, "test") and w.economy.money == money, "spending NaN is refused")
	var n := w.deliveries.pending.size()
	w.economy.setup_new(1000000.0, w.economy.reputation)
	Net._dispatch("rush_order", ["supply_beef", 1000], 3)
	var crates := 0
	if w.deliveries.pending.size() > n:
		crates = (w.deliveries.pending[-1]["items"] as Array).size()
	check(crates == NetRequests.RUSH_MAX, "a huge rush order is capped at %d crates (%d)" % [NetRequests.RUSH_MAX, crates])
	Net._dispatch("standing", ["no_such_supply", 3], 3)
	check(not w.deliveries.order.has(&"no_such_supply"), "unknown supply ids are ignored")
	Net._dispatch("strike", ["no_such_item", true], 3)
	check(not w.orders.struck.has(&"no_such_item"), "unknown ingredients can't be struck off")
	w.economy.setup_new(money, w.economy.reputation)


func t_channels() -> void:
	print("[channels]")
	for k in [&"day", &"economy", &"layout", &"results", &"upgrades", &"alerts", &"tour"]:
		if not Replicator.has_channel(k):
			check(false, "built-in channel %s is registered" % k)
	var got := []
	Replicator.register_channel(&"t_chan", func(d): got.push_back(d))
	w.replicator.apply_shared(&"t_chan", {"a": 1})
	check(got == [{"a": 1}], "a registered channel receives its data")
	w.replicator.apply_shared(&"t_unknown", {"a": 1})
	check(true, "an unknown channel is ignored, no crash")
	check(not Replicator._channels[&"results"]["snapshot"], "results are not replayed to late joiners")
	w.build.upgrades.clear()
	w.replicator.apply_shared(&"upgrades", {"upgrades": {"more_plates": 2}, "blueprints": ["belts"]})
	check(w.build.upgrades.get(&"more_plates", 0) == 2 and w.build.blueprints.size() == 1, "the upgrades channel fills the catalog's view (levels and plans)")
	w.build.upgrades.clear()
	w.build.blueprints.clear()
	var alerts := []
	var cb := func(id, text, active): alerts.push_back([id, active])
	Events.alert.connect(cb)
	w.replicator.apply_shared(&"alerts", {"low_x": "Low on x"})
	w.replicator.apply_shared(&"alerts", {})
	Events.alert.disconnect(cb)
	check(alerts == [[&"low_x", true], [&"low_x", false]], "the alerts channel raises and clears alerts (%s)" % [alerts])


func t_toasts() -> void:
	print("[toasts]")
	Net.register_request("t_fail", func(_a, _f): Events.notify("That failed", &"error"))
	Net.register_request("t_info", func(_a, _f): Events.notify("Something happened", &"info"))
	_toasts.clear()
	Net._dispatch("t_fail", [], 1)
	check(_toasts == [["That failed", &"error"]], "the host's own failed action shows on the host")
	_toasts.clear()
	Net._dispatch("t_fail", [], 7)
	check(_toasts.is_empty(), "a client's failed action doesn't show on the host")
	Net._dispatch("t_info", [], 7)
	check(_toasts.size() == 1, "news everyone should hear still shows")
	check(Net.request_sender() == 0, "the sender is forgotten after the request")


func t_motion() -> void:
	print("[movement]")
	var p: PlayerCharacter = w.players()[0]
	var start := p.global_position
	Net._moves.erase(p.net_id)
	var got := Net.vet_motion(p, start + Vector3(40, 0, 0))
	check(got.distance_to(start) <= Net.move_burst + 0.01, "a teleport is clamped to the burst allowance (%.1f m)" % got.distance_to(start))
	var again := Net.vet_motion(p, start + Vector3(40, 0, 0))
	check(again.distance_to(got) < 0.5, "and the allowance is spent (%.2f m more)" % again.distance_to(got))
	Net._moves.erase(p.net_id)
	var walk := Net.vet_motion(p, start + Vector3(0.2, 0, 0))
	check(walk.distance_to(start + Vector3(0.2, 0, 0)) < 0.001, "a normal step is untouched")
	Net._moves.erase(p.net_id)
	Net._moves[p.net_id] = {"pos": Vector3(-200, 0, -200), "t": Time.get_ticks_msec(), "budget": 1000.0, "hold": 0}
	var out := Net.vet_motion(p, Vector3(-200, 0, -200))
	var lot := Rect2(Vector2(w.grid.lot.position), Vector2(w.grid.lot.size)).grow(Net.bounds_margin + 0.01)
	check(lot.has_point(Vector2(out.x, out.z)), "a position off the lot is put back on it (%s)" % out)
	Net._moves.erase(p.net_id)


func t_misc() -> void:
	print("[misc]")
	var env := OS.get_environment("MISE_PORT")
	if env != "":
		check(Net.default_port() == int(env), "MISE_PORT picks the port (%s)" % env)
	else:
		check(Net.default_port() == Net.DEFAULT_PORT, "the default port without MISE_PORT")
	check(Net.request_extra_player(0) == 0, "asking for an extra player offline does nothing")
	check(not Net.kick(5), "kicking while offline does nothing")
	# Nobody hosts on port 1: joining gives up with a plain reason.
	var reasons := []
	Net.join_failed.connect(func(r): reasons.push_back(r))
	var t0 := Time.get_ticks_msec()
	check(Net.join("127.0.0.1:1") == OK, "joining starts")
	while reasons.is_empty() and Time.get_ticks_msec() - t0 < int(Net.CONNECT_TIMEOUT * 1000.0) + 4000:
		await get_tree().create_timer(0.25).timeout
	var why := String(reasons[0]) if not reasons.is_empty() else "(nothing)"
	check(why.begins_with("Could not reach a game at 127.0.0.1"), "an unreachable host is reported in words after %.1f s (%s)" % [(Time.get_ticks_msec() - t0) / 1000.0, why])
	check(not Net.is_online() and Net.is_authority(), "and we are offline again")
