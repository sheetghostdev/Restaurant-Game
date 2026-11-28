extends Node
## Two-process test of menus online (package C1): the cookbook and the menu
## reach a client, a client's request to learn a dish runs on the host, and
## a table in its dessert round reads right on the client's screen.
##   tools/dev/gd.sh net net_menu_test

var main: Node
var is_host := false


func _ready() -> void:
	is_host = "--net-host" in OS.get_cmdline_user_args()
	Saves.active_slot = "net_menu_host" if is_host else "net_menu_client"
	Saves.delete()
	seed(77)
	main = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await get_tree().process_frame
	if is_host:
		await _host()
	else:
		await _client()


func _wait(s: float) -> void:
	await get_tree().create_timer(s).timeout


func _host() -> void:
	main.start_host({"format": "diner"})
	var w := GameWorld.current
	w.day.auto_open = false
	w.economy.earn(500.0, "net test")
	w.orders.learn(&"sundae")
	w.format.dessert_chance = {"*": 1.0}
	w.stats.set_source(&"test:patient", {&"patience": {"mul": 10.0}})
	w.day.open_restaurant()
	w.customers.schedule.clear()
	w.customers.clear_all()
	var g := w.customers.spawn_group(Content.archetype(&"regular_folks"), true, Vector2i(-99999, 0), 1)
	var t := 0.0
	while g.state != CustomerGroup.State.READY and t < 40.0:
		await _wait(0.25)
		t += 0.25
	var keep := RecipeManager.menu.duplicate()
	RecipeManager.menu = [&"burger"] as Array[StringName]
	g.take_order(w.players()[0])
	RecipeManager.menu = keep
	for o in g.members[0].orders:
		var hp: PlayerCharacter = w.players()[0]
		hp.hold(w.spawn_item(&"dishware", {"p": 1, "m": 0, "c": [{"id": "bun"}, {"id": "patty", "ck": 0.75}]}))
		g.serve(hp, hp.held() as DishItem, g.members[0].seat_table)
	print("HOST: first round served, waiting for the client")
	t = 0.0
	while Net.multiplayer.get_peers().is_empty() and t < 30.0:
		await _wait(0.25)
		t += 0.25
	t = 0.0
	while g.meal_round != 2 and t < 30.0:
		await _wait(0.25)
		t += 0.25
	print("HOST: round %d, %s" % [g.meal_round, g.status_text()])
	await _wait(30.0)
	print("HOST: learned=%s active=%s" % [w.orders.learned, w.orders.active])
	await _wait(6.0)
	get_tree().quit()


func _client() -> void:
	await _wait(5.0)
	main.start_join("127.0.0.1")
	var t := 0.0
	while GameWorld.current == null and t < 20.0:
		await _wait(0.25)
		t += 0.25
	var w := GameWorld.current
	if w == null:
		print("CLIENT FAIL: never received the world")
		get_tree().quit(1)
		return
	await _wait(4.0)
	var fails := 0
	if not w.orders.learned.has(&"sundae") or not w.orders.is_active(&"sundae"):
		fails += 1
		print("CLIENT FAIL: the cookbook didn't arrive (%s / %s)" % [w.orders.learned, w.orders.active])
	if not RecipeManager.menu.has(&"sundae"):
		fails += 1
		print("CLIENT FAIL: the client's menu lacks the sundae %s" % [RecipeManager.menu])
	# Learning from the client: the host decides. During service a new dish
	# is learned but rests until the menu can change.
	Net.request("learn_dish", ["tomato_soup"])
	await _wait(2.0)
	if not w.orders.learned.has(&"tomato_soup") or w.orders.is_active(&"tomato_soup"):
		fails += 1
		print("CLIENT FAIL: learning through the host (%s / %s)" % [w.orders.learned, w.orders.active])
	else:
		print("CLIENT: learned tomato soup through the host; it rests until the menu can change")
	# The table in its dessert round.
	var seen := ""
	t = 0.0
	while t < 40.0:
		for f in w.grid.all_fixtures():
			var st := f.get_component("SeatingTable") as SeatingTable
			if st and String(st.status_text()).contains("dessert"):
				seen = st.status_text()
		if seen != "":
			break
		await _wait(0.5)
		t += 0.5
	if seen == "":
		fails += 1
		print("CLIENT FAIL: no table showed a dessert round")
	else:
		print("CLIENT: a table says '%s'" % seen)
	print("CLIENT RESULT: %s (%d failures)" % ["PASS" if fails == 0 else "FAIL", fails])
	get_tree().quit(1 if fails > 0 else 0)
