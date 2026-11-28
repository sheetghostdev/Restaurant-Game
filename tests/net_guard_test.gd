extends Node
## Two-process test of the net core's guards.
##   tools/dev/gd.sh net net_guard_test
## The client first joins as another version (refused, with the reason in
## words), then joins properly and tries to cheat: a second hello, requests
## with the wrong arity or types, a negative rush order, host-only actions,
## a non-finite and a too-fast move. It also checks targeted error toasts,
## shared upgrades and alerts, an extra player on its machine, and finally
## being kicked. The client drives; the host answers test commands (`_cmd`).

var main: Node
var is_host := false
var w: GameWorld
var fails := 0
var _replies := {}
# Host side
var _client := 0
var _host_errors := 0
var _counting := false
# Client side
var _toasts: Array = []
var _alerts := {}
var _corrected := 0


func _ready() -> void:
	is_host = "--net-host" in OS.get_cmdline_user_args()
	Saves.active_slot = "net_guard_host" if is_host else "net_guard_client"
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


func fail(msg: String) -> void:
	fails += 1
	print("CLIENT FAIL: ", msg)


# -----------------------------------------------------------------------------
# Host
# -----------------------------------------------------------------------------

func _host() -> void:
	main.start_host()
	w = GameWorld.current
	w.economy.setup_new(1000.0, 1.0)
	Events.toast.connect(func(_t, k, _c):
		if _counting and k == &"error":
			_host_errors += 1)
	var t := 0.0
	while t < 150.0:
		await wait(0.5)
		t += 0.5
		if _client != 0 and not (_client in Net.multiplayer.get_peers()) and _replies.has("kicked"):
			break
	print("HOST: done (client errors seen on the host: %d)" % _host_errors)
	await wait(1.0)
	get_tree().quit()


func _upgrade_id() -> StringName:
	var ids := Content.upgrades.keys().map(func(k): return String(k))
	ids.sort()
	# One that needs nothing first (no plans, stars, days or other upgrade).
	for id in ids:
		var u: UpgradeDef = Content.upgrades[StringName(id)]
		if u.requires == &"" and u.requires_blueprint == &"" and u.unlock_stars <= 1.0 and u.unlock_day <= 1 and u.price_for(0) <= 500.0:
			return StringName(id)
	return StringName(ids[0])


@rpc("any_peer", "reliable")
func _cmd(name: String) -> void:
	if not is_host:
		return
	var from := multiplayer.get_remote_sender_id()
	_client = from
	w = GameWorld.current
	var data: Variant = true
	match name:
		"broke":
			w.economy.setup_new(0.0, w.economy.reputation)
			_counting = true
		"rich":
			_counting = false
			w.economy.setup_new(1000.0, w.economy.reputation)
			data = _host_errors
		"upgrade":
			Net.request("buy_upgrade", [String(_upgrade_id())])
		"alert_on":
			Events.alert.emit(&"low_nettest", "Low on test", true)
		"alert_off":
			Events.alert.emit(&"low_nettest", "", false)
		"where":
			data = Vector3.ZERO
			for p in w.players():
				if p.peer_id == from:
					data = p.global_position
					break
		"players":
			data = w.players().size()
		"kick":
			_replies["kicked"] = true
			Net.kick.call_deferred(from)
	print("HOST: %s -> %s" % [name, data])
	_reply.rpc_id(from, name, data)


@rpc("authority", "reliable")
func _reply(name: String, data: Variant) -> void:
	_replies[name] = data


## Client: asks the host test node to do something and waits for the answer.
func ask(name: String) -> Variant:
	_replies.erase(name)
	_cmd.rpc_id(1, name)
	var t := 0.0
	while not _replies.has(name) and t < 5.0:
		await wait(0.1)
		t += 0.1
	if not _replies.has(name):
		fail("the host never answered '%s'" % name)
		return null
	return _replies[name]


# -----------------------------------------------------------------------------
# Client
# -----------------------------------------------------------------------------

func _client_run() -> void:
	Events.toast.connect(func(t, k, _c): _toasts.push_back([t, k]))
	Events.alert.connect(func(id, text, active):
		if active:
			_alerts[id] = text
		else:
			_alerts.erase(id))
	Net.position_corrected.connect(func(_id): _corrected += 1)
	await wait(3.0)
	await _wrong_version()
	main.start_join("127.0.0.1")
	var t := 0.0
	while GameWorld.current == null and t < 20.0:
		await wait(0.25)
		t += 0.25
	w = GameWorld.current
	if w == null:
		fail("never received the world")
		_finish()
		return
	await wait(2.0)
	if w.players().size() != 2: fail("expected 2 players, got %d" % w.players().size())
	await _second_hello()
	await _bad_requests()
	await _targeted_error()
	await _shared_state()
	await _movement()
	await _extra_player()
	await _kicked()
	_finish()


func _finish() -> void:
	print("CLIENT RESULT: %s (%d failures)" % ["PASS" if fails == 0 else "FAIL", fails])
	get_tree().quit(1 if fails > 0 else 0)


func _wrong_version() -> void:
	var reasons := []
	var cb := func(r): reasons.push_back(r)
	Net.join_failed.connect(cb)
	Net.version_override = "0.0.1-test"
	main.start_join("127.0.0.1")
	var t := 0.0
	while reasons.is_empty() and t < 10.0:
		await wait(0.25)
		t += 0.25
	Net.join_failed.disconnect(cb)
	Net.version_override = ""
	var want := "The host is on version %s, you are on 0.0.1-test" % ProjectSettings.get_setting("application/config/version")
	var why := String(reasons[0]) if not reasons.is_empty() else "(nothing)"
	print("CLIENT: wrong version refused: %s" % why)
	if not why.begins_with(want): fail("a different version wasn't refused with the right reason")
	if GameWorld.current != null: fail("a refused client still got a world")
	if Net.is_online(): fail("a refused client is still connected")
	await wait(1.0)


func _second_hello() -> void:
	Net._c_hello.rpc_id(1, Net.hello_info())
	await wait(1.0)
	if not Net.is_online() or GameWorld.current != w: fail("a second hello threw us out")
	if w.players().size() != 2: fail("a second hello added a player (%d)" % w.players().size())
	print("CLIENT: second hello ignored")


func _bad_requests() -> void:
	var money := w.economy.money
	_toasts.clear()
	Net.request("rush_order", ["supply_beef"])            # wrong arity
	Net.request("rush_order", [5, "x"])                   # wrong types
	Net.request("hire", [{}])                             # a dictionary for an id
	Net.request("buy_fixture", [])                        # no arguments at all
	Net.request("no_such_action", [1, 2, 3])              # unknown
	Net.request("rush_order", ["supply_beef", -50])       # negative amount
	Net.request("debug", ["give_money", 5000])            # host only
	Net.request("save")                                   # host only
	Net.request("tour_end")                               # host only
	Net._c_request.rpc_id(1, "rush_order", ["supply_beef", NAN])
	await wait(1.5)
	if not Net.is_online(): fail("bad requests broke the connection")
	if absf(w.economy.money - money) > 0.01: fail("bad requests changed the money (%.0f → %.0f)" % [money, w.economy.money])
	var told := false
	for tt in _toasts:
		if String(tt[0]) == "Only the host can do that.":
			told = true
	if not told: fail("we weren't told host-only actions are for the host (%s)" % [_toasts])
	# The host is still answering.
	var n = await ask("players")
	if n != 2: fail("the host doesn't answer properly after bad requests (%s)" % n)
	print("CLIENT: bad requests rejected, money %.0f" % w.economy.money)


func _targeted_error() -> void:
	await ask("broke")
	await wait(0.5)
	_toasts.clear()
	var staff := Content.staff.keys().map(func(k): return String(k))
	staff.sort()
	Net.request("hire", [String(staff[0])])
	await wait(1.0)
	var mine := 0
	for tt in _toasts:
		if tt[1] == &"error":
			mine += 1
	var host_saw = await ask("rich")
	print("CLIENT: errors here %d, on the host %s" % [mine, host_saw])
	if mine != 1: fail("our failed hire should tell us once (%d)" % mine)
	if host_saw != 0: fail("the host saw our error toast (%s)" % host_saw)


func _shared_state() -> void:
	var uid := _upgrade_id()
	await ask("upgrade")
	await wait(1.0)
	if not w.build.has_upgrade(uid): fail("the host's upgrade %s isn't visible here" % uid)
	await ask("alert_on")
	await wait(0.6)
	if String(_alerts.get(&"low_nettest", "")) != "Low on test": fail("the host's alert didn't show here (%s)" % [_alerts])
	await ask("alert_off")
	await wait(0.6)
	if _alerts.has(&"low_nettest"): fail("the host's alert didn't clear here")
	print("CLIENT: upgrade %s and alerts shared" % uid)


func _movement() -> void:
	var me: PlayerCharacter = null
	for p in w.players():
		if p.is_local():
			me = p
	if me == null:
		fail("no local player")
		return
	me.input_override = true
	me.set_input(Vector2.ZERO, false, false, false, false)
	await wait(0.5)
	var home := me.global_position
	# Malformed (too short, too long): ignored.
	Net._c_motion.rpc_id(1, me.net_id, PackedByteArray([1, 2, 3]))
	var junk := PackedByteArray()
	junk.resize(200)
	junk.fill(255)
	Net._c_motion.rpc_id(1, me.net_id, junk)
	await wait(0.3)
	var seen = await ask("where")
	if not (seen is Vector3) or not (seen as Vector3).is_finite() or (seen as Vector3).distance_to(home) > 0.5: fail("a malformed position got through (%s)" % [seen])
	# Twelve metres in one frame: clamped, and we get snapped back.
	_corrected = 0
	me.global_position = home + Vector3(12, 0, 0)
	await wait(1.0)
	seen = await ask("where")
	var host_d := (seen as Vector3).distance_to(home) if seen is Vector3 else 99.0
	print("CLIENT: teleported 12 m; host has us %.1f m away, we are %.1f m away, corrected %d" % [host_d, me.global_position.distance_to(home), _corrected])
	if host_d > Net.move_burst + 0.5: fail("the host accepted a too-fast move (%.1f m)" % host_d)
	if _corrected < 1: fail("the host didn't snap us back")
	if me.global_position.distance_to(home) > Net.move_burst + 0.5: fail("we weren't put back (%.1f m)" % me.global_position.distance_to(home))
	me.input_override = false


func _extra_player() -> void:
	var got := []
	var cb := func(tag, p): got.push_back([tag, p])
	Net.extra_player_ready.connect(cb)
	var tag := Net.request_extra_player(Inputs.KB_B)
	var t := 0.0
	while got.is_empty() and t < 5.0:
		await wait(0.1)
		t += 0.1
	Net.extra_player_ready.disconnect(cb)
	var p: PlayerCharacter = got[0][1] if not got.is_empty() else null
	var locals := 0
	for q in w.players():
		if q.is_local():
			locals += 1
	print("CLIENT: extra player %s (tag %d), players %d, local %d" % [p.player_name if p else "-", tag, w.players().size(), locals])
	if p == null or int(got[0][0]) != tag: fail("the host didn't give us an extra player")
	elif p.device != Inputs.KB_B: fail("the extra player isn't on the device we asked for")
	if w.players().size() != 3 or locals != 2: fail("expected 3 players, 2 of them here")
	if p:
		p.input_override = true
		Net.release_player(p.net_id)
		await wait(1.0)
		if w.players().size() != 2: fail("releasing the extra player didn't remove it (%d)" % w.players().size())
		var n = await ask("players")
		if n != 2: fail("the host still has %s players" % n)


func _kicked() -> void:
	var reasons := []
	var cb := func(r): reasons.push_back(r)
	Net.disconnected.connect(cb)
	_cmd.rpc_id(1, "kick")
	var t := 0.0
	while reasons.is_empty() and t < 5.0:
		await wait(0.1)
		t += 0.1
	await wait(0.5)
	var why := String(reasons[0]) if not reasons.is_empty() else "(nothing)"
	print("CLIENT: kicked: %s" % why)
	if why != "The host removed you from the game.": fail("being kicked didn't say so")
	if Net.is_online() or (GameWorld.current != null and is_instance_valid(GameWorld.current) and not GameWorld.current.is_queued_for_deletion()): fail("still in the game after being kicked")
