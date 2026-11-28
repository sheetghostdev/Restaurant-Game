extends Node
## Two-process test of "actions feel immediate" over a slow connection.
##   tools/dev/gd.sh net net_lag_test --net-lag=150 --net-jitter=30 --net-loss=2
## (Those are also the defaults when no lag is given.)
##
## 1. The client's grab acts on what the client had highlighted, even when
##    the host's own idea of the target differs (the client turned to the
##    other item; the host hasn't seen the turn yet). The client shows the
##    pickup within a frame or two, long before the host answers.
## 2. A predicted drop settles where the host put the item, once.
## 3. A predicted pickup the host refuses (the item was taken first) goes
##    back where the host says it is: never in two hands, never doubled.
## The client drives; the host answers test commands (`_cmd`).

var main: Node
var is_host := false
var w: GameWorld
var fails := 0
var checks := 0
var _replies := {}
# Host
var _acted: Array = []         ## [target id, host's own target id] per remote GRAB
var _client := 0
var _done := false
# Client
var _feedback: Array = []      ## [frame, verb, shown]
var _answers: Array = []       ## [seq, verb, target_id, label]
var _frame := 0


func _ready() -> void:
	is_host = "--net-host" in OS.get_cmdline_user_args()
	Saves.active_slot = "net_lag_host" if is_host else "net_lag_client"
	Saves.delete()
	if Net.sim_lag <= 0.0:
		Net.sim_lag = 150.0
		Net.sim_jitter = 30.0
		Net.sim_loss = 2.0
	main = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await get_tree().process_frame
	if is_host:
		await _host()
	else:
		await _client_run()


func _physics_process(_d: float) -> void:
	_frame += 1


func wait(sec: float) -> void:
	await get_tree().create_timer(sec).timeout


func _until(cond: Callable, limit: float) -> bool:
	var t := 0.0
	while not cond.call() and t < limit:
		await wait(0.05)
		t += 0.05
	return cond.call()


func check(ok: bool, msg: String) -> void:
	checks += 1
	if ok:
		print("CLIENT: ok   ", msg)
	else:
		fails += 1
		print("CLIENT FAIL: ", msg)


# -----------------------------------------------------------------------------
# Host
# -----------------------------------------------------------------------------

func _host() -> void:
	main.start_host()
	w = GameWorld.current
	print("HOST: lag %.0f ms, jitter %.0f ms, loss %.0f%%" % [Net.sim_lag, Net.sim_jitter, Net.sim_loss])
	w.interaction.acted.connect(func(p, target, verb, _label):
		if p is PlayerCharacter and not p.is_local() and verb == GameConst.Verb.GRAB:
			var own: Node = w.interaction.target_of(p)
			_acted.push_back([int(target.net_id) if target and target.get("net_id") != null else 0, int(own.net_id) if own and own.get("net_id") != null else 0]))
	var t := 0.0
	while not _done and t < 200.0:
		await wait(0.25)
		t += 0.25
	print("HOST: done (%d remote grabs seen)" % _acted.size())
	await wait(1.0)
	Saves.delete()
	get_tree().quit()


func _remote() -> PlayerCharacter:
	for p in w.players():
		if p.peer_id == _client:
			return p
	return null


@rpc("any_peer", "reliable")
func _cmd(name: String, arg: Variant) -> void:
	if not is_host:
		return
	_client = multiplayer.get_remote_sender_id()
	w = GameWorld.current
	var p := _remote()
	var data: Variant = null
	match name:
		"where":
			data = p.global_position if p else Vector3.INF
		"target":
			var t := w.interaction.target_of(p) if p else null
			data = int(t.net_id) if t and t.get("net_id") != null else 0
		"setup":
			# Two items on the floor in front of the client's player: one
			# ahead-left, one ahead-right.
			var at: Vector3 = arg
			var a := w.spawn_item(&"lettuce", {}, {"floor": [at.x - 0.45, 0.0, at.z + 0.6, 0.0]})
			var b := w.spawn_item(&"potato", {}, {"floor": [at.x + 0.45, 0.0, at.z + 0.6, 0.0]})
			data = [a.net_id, b.net_id]
		"acted":
			data = _acted.duplicate()
		"holding":
			data = int(p.held().net_id) if p and p.held() else 0
		"remove":
			var e := w.get_entity(int(arg))
			if e:
				w.despawn(e)
			data = true
		"steal":
			# The host's own player takes the item first.
			var it := w.get_entity(int(arg)) as Item
			var hp: PlayerCharacter = null
			for q in w.players():
				if q.is_local():
					hp = q
			if it and hp and hp.held() == null:
				it.detach()
				hp.hold(it)
				it.mark_dirty()
			data = int(hp.held().net_id) if hp and hp.held() else 0
		"where_item":
			var it2 := w.get_entity(int(arg)) as Item
			data = it2.get_location() if it2 else {}
		"done":
			_done = true
			data = true
	_reply.rpc_id(_client, name, data)


@rpc("authority", "reliable")
func _reply(name: String, data: Variant) -> void:
	_replies[name] = data


func ask(name: String, arg: Variant = null) -> Variant:
	_replies.erase(name)
	_cmd.rpc_id(1, name, arg)
	var ok := await _until(func(): return _replies.has(name), 10.0)
	if not ok:
		check(false, "the host never answered '%s'" % name)
		return null
	return _replies[name]


# -----------------------------------------------------------------------------
# Client
# -----------------------------------------------------------------------------

func _client_run() -> void:
	Net.press_feedback.connect(func(_p, verb, shown): _feedback.push_back([_frame, verb, shown]))
	Net.press_answered.connect(func(_id, seq, verb, tid, label): _answers.push_back([seq, verb, tid, label]))
	await wait(2.0)
	main.start_join("127.0.0.1")
	if not await _until(func(): return GameWorld.current != null, 60.0):
		check(false, "never received the world")
		_finish()
		return
	w = GameWorld.current
	await _until(func(): return _mine() != null, 30.0)
	var me := _mine()
	if me == null:
		for p in w.players():
			print("CLIENT: player %s peer %d device %d (we are %d)" % [p.player_name, p.peer_id, p.device, Net.my_id()])
		check(false, "no local player")
		_finish()
		return
	me.input_override = true
	me.set_input(Vector2.ZERO, false, false, false, false)
	# Wait until the host has us where we are (and we have a round trip).
	await _until(func(): return Net.rtt_ms() > 0.0, 20.0)
	var home := me.global_position
	var seen = await ask("where")
	var t := 0.0
	while seen is Vector3 and (seen as Vector3).distance_to(home) > 0.05 and t < 10.0:
		await wait(0.3)
		t += 0.3
		seen = await ask("where")
	print("CLIENT: round trip %.0f ms" % Net.rtt_ms())
	check(Net.rtt_ms() >= 250.0, "the simulated lag is there (round trip %.0f ms)" % Net.rtt_ms())
	var ids = await ask("setup", home)
	if not (ids is Array):
		_finish()
		return
	var a_id := int(ids[0])
	var b_id := int(ids[1])
	await _until(func(): return w.get_entity(a_id) != null and w.get_entity(b_id) != null, 10.0)
	var a := w.get_entity(a_id) as Item
	var b := w.get_entity(b_id) as Item
	if a == null or b == null:
		check(false, "the two items never arrived")
		_finish()
		return
	await _grab_highlighted(me, a, b)
	await _drop(me, b)
	await ask("remove", b_id)
	await _refused(me, a)
	await ask("done")
	_finish()


func _mine() -> PlayerCharacter:
	for p in w.players():
		if p.is_local():
			return p
	return null


func _face(me: PlayerCharacter, at: Vector3) -> void:
	var d := at - me.global_position
	d.y = 0.0
	me.facing = d.normalized()
	me.rotation.y = atan2(me.facing.x, me.facing.z)


func _grab_highlighted(me: PlayerCharacter, a: Item, b: Item) -> void:
	# Face A until the host agrees; then turn to B without telling the host
	# where we face, so the host's own choice is still A.
	_face(me, a.global_position)
	var host_t = null
	var t := 0.0
	while host_t != a.net_id and t < 15.0:
		await wait(0.25)
		t += 0.25
		_face(me, a.global_position)
		host_t = await ask("target")
	check(host_t == a.net_id, "the host targets A for us while we face A")
	Net.hold_motion = true
	_face(me, b.global_position)
	await _until(func(): return w.interaction.target_of(me) == b, 3.0)
	check(w.interaction.target_of(me) == b, "we have B highlighted after turning")
	await get_tree().physics_frame
	_face(me, b.global_position)
	_feedback.clear()
	_answers.clear()
	var f0 := _frame
	var t0 := Time.get_ticks_msec()
	me.set_input(Vector2.ZERO, true, false, false, false)
	for i in 30:
		if me.held() == b:
			break
		await get_tree().physics_frame
	var shown_frames := _frame - f0
	var shown_ms := Time.get_ticks_msec() - t0
	await get_tree().physics_frame
	me.set_input(Vector2.ZERO, false, false, false, false)
	check(not _feedback.is_empty() and int(_feedback[0][0]) - f0 <= 2, "feedback within two frames of the press (%s)" % [_feedback])
	check(me.held() == b and shown_frames <= 2, "B is in our hands at once (%d frames, %d ms)" % [shown_frames, shown_ms])
	await _until(func(): return not _answers.is_empty(), 5.0)
	var answer_ms := Time.get_ticks_msec() - t0
	print("CLIENT: the host answered after %d ms: %s" % [answer_ms, _answers])
	check(not _answers.is_empty() and int(_answers[0][2]) == b.net_id, "the host acted on B, the highlighted one")
	check(answer_ms > shown_ms + 100, "the screen didn't wait for the host (%d ms vs %d ms)" % [shown_ms, answer_ms])
	var acted = await ask("acted")
	if acted is Array and not (acted as Array).is_empty():
		var last: Array = acted[acted.size() - 1]
		print("CLIENT: host acted on %d; its own choice was %d" % [last[0], last[1]])
		check(int(last[0]) == b.net_id, "the host's grab used our target B")
		check(int(last[1]) == a.net_id, "while the host's own choice was A (the case that used to go wrong)")
	else:
		check(false, "the host saw no grab from us")
	await wait(0.6)
	check(me.held() == b, "B is still in our hands after the host's answer")
	check(a.is_loose(), "A is still on the floor")
	var host_holding = await ask("holding")
	check(host_holding == b.net_id, "the host also has B in our hands")
	Net.hold_motion = false


func _drop(me: PlayerCharacter, b: Item) -> void:
	# Turn away from everything and drop B on the floor.
	_face(me, me.global_position - Vector3(0, 0, 1))
	await wait(0.5)
	await _until(func(): return w.interaction.target_of(me) == null, 3.0)
	_answers.clear()
	_feedback.clear()
	me.set_input(Vector2.ZERO, true, false, false, false)
	await get_tree().physics_frame
	await get_tree().physics_frame
	me.set_input(Vector2.ZERO, false, false, false, false)
	check(me.held() == null and b.is_loose(), "a drop shows at once (%s)" % [_feedback])
	await _until(func(): return not _answers.is_empty(), 5.0)
	await wait(0.6)
	var loc = await ask("where_item", b.net_id)
	check(me.held() == null and b.is_loose(), "after the host's answer B is on the floor, not in our hands")
	if loc is Dictionary and loc.has("floor"):
		var hf: Array = loc["floor"]
		var d := Vector2(hf[0] - b.position.x, hf[2] - b.position.z).length()
		check(d < 0.05, "B lies where the host put it (%.2f m off)" % d)
	else:
		check(false, "the host doesn't have B on the floor (%s)" % [loc])


func _refused(me: PlayerCharacter, a: Item) -> void:
	_face(me, a.global_position)
	await _until(func(): return w.interaction.target_of(me) == a, 3.0)
	check(w.interaction.target_of(me) == a, "A is highlighted")
	_answers.clear()
	# The host's player takes A; our press, sent right after, arrives too late.
	_cmd.rpc_id(1, "steal", a.net_id)
	me.set_input(Vector2.ZERO, true, false, false, false)
	await get_tree().physics_frame
	await get_tree().physics_frame
	me.set_input(Vector2.ZERO, false, false, false, false)
	check(me.held() == a, "the pickup shows at once")
	# No answer comes (the host did nothing); the prediction times out.
	await _until(func(): return me.held() == null and not Net.predict.is_predicted(a), 5.0)
	var holder := a.holder()
	print("CLIENT: after the refusal A is held by %s" % [holder.player_name if holder is PlayerCharacter else str(holder)])
	check(me.held() == null, "A left our hands again")
	check(holder is PlayerCharacter and not (holder as PlayerCharacter).is_local(), "A is in the host player's hands, as on the host")
	var n := 0
	for it in w.items_in_world():
		if it == a:
			n += 1
	check(w.get_entity(a.net_id) == a and n <= 1, "A exists once")
	check(_answers.is_empty(), "the host didn't act on the stolen item")


func _finish() -> void:
	Net.hold_motion = false
	print("CLIENT RESULT: %s (%d checks, %d failures)" % ["PASS" if fails == 0 else "FAIL", checks, fails])
	print("==== %d checks, %d failures ====" % [checks, fails])
	Saves.delete()
	get_tree().quit(1 if fails > 0 else 0)
