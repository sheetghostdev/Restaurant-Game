extends Node
## Two-process measurement: bytes per second between the host and one joiner
## in a busy restaurant (service open, several groups of guests, staff, both
## players walking about). Not a pass/fail test of the numbers; it fails only
## if the session doesn't work. Prints the numbers for the hand-back.
##   tools/dev/gd.sh net net_bandwidth_test
## Both processes count with NetSimPeer (no lag added).

const WINDOW := 20.0

var main: Node
var is_host := false


func _ready() -> void:
	is_host = "--net-host" in OS.get_cmdline_user_args()
	Saves.active_slot = "net_bw_host" if is_host else "net_bw_client"
	Saves.delete()
	Net.sim_measure = true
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


## A player that wanders between two points, so it is always moving.
func _wander(p: PlayerCharacter, t: float) -> void:
	p.input_override = true
	var s := sin(t * 1.3)
	p.set_input(Vector2(s, cos(t * 0.7)).normalized() * 0.8, false, false, false, false)


func _host() -> void:
	main.start_host()
	var w := GameWorld.current
	w.economy.setup_new(5000.0, 3.0)
	w.day.auto_open = false
	w.day.open_restaurant()
	for a in [&"work_crew", &"family", &"regular_folks", &"business", &"tourists"]:
		var arch := Content.archetype(a)
		if arch:
			w.customers.spawn_group(arch, true)
	for s in [&"waiter", &"busser", &"dish_hand"]:
		w.staff.hire(s)
	if not await _until(func(): return Net.ready_peers().size() >= 1, 60.0):
		print("HOST FAIL: nobody joined")
		get_tree().quit(1)
		return
	var peer: int = Net.ready_peers()[0]
	var hp: PlayerCharacter = w.players()[0]
	var t := 0.0
	# Settle: the late-join snapshot isn't what we want to measure.
	while t < 5.0:
		_wander(hp, t)
		await get_tree().physics_frame
		t += get_physics_process_delta_time()
	var sim := Net.sim()
	sim.reset_counters()
	Net.traffic.clear()
	var t0 := Time.get_ticks_msec()
	var groups_max := 0
	while float(Time.get_ticks_msec() - t0) / 1000.0 < WINDOW:
		_wander(hp, t)
		await get_tree().physics_frame
		t += get_physics_process_delta_time()
		groups_max = maxi(groups_max, w.all_of_kind(&"customer").size())
	var secs := float(Time.get_ticks_msec() - t0) / 1000.0
	var out_b := int(sim.bytes_out.get(peer, 0))
	var out_p := int(sim.packets_out.get(peer, 0))
	var in_b := int(sim.bytes_in.get(peer, 0))
	var in_p := int(sim.packets_in.get(peer, 0))
	print("HOST BANDWIDTH: to the joiner %.0f B/s in %.0f packets/s; from the joiner %.0f B/s in %.0f packets/s (%.1f s, up to %d guests, %d staff, %d players)" % [out_b / secs, out_p / secs, in_b / secs, in_p / secs, secs, groups_max, w.all_of_kind(&"staff").size(), w.players().size()])
	var kinds := Net.traffic.keys()
	kinds.sort_custom(func(a, b): return int(Net.traffic[a]) > int(Net.traffic[b]))
	for k in kinds:
		print("HOST BANDWIDTH:   %-28s %6.0f B/s" % [k, int(Net.traffic[k]) / secs])
	_done.rpc_id(peer)
	await wait(3.0)
	Saves.delete()
	get_tree().quit()


var _finished := false


@rpc("authority", "reliable")
func _done() -> void:
	_finished = true


func _client() -> void:
	await wait(2.0)
	main.start_join("127.0.0.1")
	if not await _until(func(): return GameWorld.current != null, 60.0):
		print("CLIENT FAIL: never received the world")
		get_tree().quit(1)
		return
	var w := GameWorld.current
	await _until(func(): return not w.players().filter(func(p): return p.is_local()).is_empty(), 30.0)
	var me: PlayerCharacter = null
	for p in w.players():
		if p.is_local():
			me = p
	var t := 0.0
	var t0 := Time.get_ticks_msec()
	while not _finished and float(Time.get_ticks_msec() - t0) / 1000.0 < 120.0:
		if me and is_instance_valid(me):
			_wander(me, t + 1.7)
		await get_tree().physics_frame
		t += get_physics_process_delta_time()
	print("CLIENT: guests %d, staff %d, players %d" % [w.all_of_kind(&"customer").size(), w.all_of_kind(&"staff").size(), w.players().size()])
	var ok := _finished and w.players().size() == 2
	print("CLIENT RESULT: %s" % ("PASS" if ok else "FAIL"))
	Saves.delete()
	get_tree().quit(0 if ok else 1)
