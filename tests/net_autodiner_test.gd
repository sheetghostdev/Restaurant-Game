extends Node
## Two-process test of a restaurant that runs itself, online (package X1).
## The host builds the Main Street self-running diner (tests/
## autodiner_layout.gd) and opens; guests walk in. A joining client sees the
## same thing with nobody touching anything: tickets appear and clear,
## dishes move along the belts, a guest takes a dish off the dining belt,
## plates come back to the dispenser, and what is inside a cellar chute is
## hidden on the client as on the host.
##   tools/dev/gd.sh net net_autodiner_test

const AD := preload("res://tests/autodiner_layout.gd")
const SL := preload("res://tests/serving_layout.gd")

var main: Node
var is_host := false


func _ready() -> void:
	is_host = "--net-host" in OS.get_cmdline_user_args()
	Saves.active_slot = "net_autodiner_host" if is_host else "net_autodiner_client"
	Saves.delete()
	seed(8181)
	main = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await get_tree().process_frame
	if is_host:
		await _host()
	else:
		await _client()


func _wait(s: float) -> void:
	await get_tree().create_timer(s).timeout


## Everyone out of the way on the delivery dock.
func _park(w: GameWorld) -> void:
	for pl in w.players():
		if (pl as Node).is_multiplayer_authority():
			(pl as Node3D).global_position = GameConst.cell_center(w.grid.delivery_zone[0])


func _host() -> void:
	main.start_host({"location": "main_street", "format": "diner"})
	await _wait(0.8)
	var w := GameWorld.current
	w.day.auto_open = false
	w.economy.money = 100000.0
	w.disasters.set_physics_process(false)
	if w.theme_node:
		w.theme_node.set_physics_process(false)
	for id in [&"burger"]:
		w.orders.learn(id)
		w.orders.set_on_menu(id, true)
	RecipeManager.menu = [&"burger"] as Array[StringName]
	var built := AD.build_diner(w)
	if built.is_empty():
		print("HOST FAIL: the self-running diner doesn't fit")
		get_tree().quit(1)
		return
	# A cellar chute from the storeroom into the kitchen, with a shelf to
	# catch what comes down it.
	var kr := SL.find_row(w, [&"kitchen"], 2)
	var sr := SL.find_row(w, [&"storage"], 1)
	var chute_in: Fixture = null
	if not kr.is_empty() and not sr.is_empty():
		var kc: Array = kr["cells"]
		AD.place(w, &"cellar_chute", kc[0], GameConst.rot_from_dir(kr["f"]))
		AD.place(w, &"buffer_shelf", kc[1], GameConst.rot_from_dir(kr["f"]))
		chute_in = AD.place(w, &"cellar_chute", sr["cells"][0], GameConst.rot_from_dir(sr["f"]))
	w.staff.hire(&"busser")
	_park(w)
	var t := 0.0
	while Net.multiplayer.get_peers().is_empty() and t < 30.0:
		await _wait(0.25)
		t += 0.25
	print("HOST: client joined; opening the self-running diner")
	await _wait(3.0)
	w.day.open_restaurant()
	w.customers.schedule.clear()
	w.customers.clear_all()
	w.stats.set_source(&"test:patient", {&"patience": {"mul": 4.0}})
	Engine.time_scale = 2.0
	var groups := []
	var next_t := 0.0
	var crates := 0
	var disp := built["parts"]["dispenser"].get_component("DishDispenser") as DishDispenser
	t = 0.0
	while t < 200.0:
		await _wait(0.25)
		t += 0.25
		_park(w)
		if groups.size() < 4 and t >= next_t:
			var g := w.customers.spawn_group(Content.archetype(&"regular_folks"), true, Vector2i(-99999, 0), 2)
			if g:
				groups.push_back(g)
			next_t = t + 20.0
		# Now and then a crate goes down the chute (a stock run).
		if chute_in and crates < 4 and fmod(t, 25.0) < 0.5:
			var cr := w.spawn_crate(&"supply_buns", 12, {"none": true})
			if Automation.try_insert(chute_in, cr):
				crates += 1
			else:
				w.despawn(cr)
		var gone := 0
		for g in groups:
			if (g as CustomerGroup).members.is_empty():
				gone += 1
		if groups.size() >= 4 and gone == groups.size() and disp.count == 12:
			break
	Engine.time_scale = 1.0
	var served := int(w.day.stats.get("people_served", 0))
	print("HOST: %d groups came, %d gone, plates in the dispenser %d, %d crates down the chute (%.0fs)" % [groups.size(), groups.filter(func(g): return g.members.is_empty()).size(), disp.count, crates, t])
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
	var fails := 0
	var tickets_seen := {}
	var tickets_cleared := 0
	var cells_of := {}       ## dish net_id -> {cell: true} on belts
	var on_belt := {}        ## finished dishes seen on a dining belt
	var taken := false
	var disp_low := 999
	var back := false
	var hidden_ok := 0
	var shown_bad := 0
	var holds_seen := 0   ## A4: hoppers showing what they hold, and how many are left
	var calm_seen := 0    ## A4: lamps standing by (blue) on the client too
	t = 0.0
	while t < 200.0 and not (tickets_cleared > 0 and taken and back and hidden_ok > 0 and _moved(cells_of) and holds_seen > 0 and calm_seen > 0):
		await _wait(0.1)
		t += 0.1
		# The world can be rebuilt as the host's day starts: follow it.
		w = GameWorld.current
		if w == null or not is_instance_valid(w):
			if t > 30.0:
				break   # the host has gone
			continue
		if fmod(t, 10.0) < 0.1:
			print("CLIENT: t=%.0f tickets %d/%d cleared, moved %d, taken %s, plates low %d back %s, chute hidden %d shown %d" % [t, tickets_seen.size(), tickets_cleared, _most(cells_of), taken, disp_low, back, hidden_ok, shown_bad])
		_park(w)
		var now := {}
		for tk in w.orders.tickets:
			now[int(tk["id"])] = true
			tickets_seen[int(tk["id"])] = true
		for id in tickets_seen.keys():
			if not now.has(id) and tickets_seen[id] == true:
				tickets_seen[id] = false
				tickets_cleared += 1
		for f in w.grid.all_fixtures():
			var s0: ItemSlot = f.slot(0)
			if (f.get_component("Conveyor") or f.get_component("DiningBelt")) and s0 and s0.item is DishItem and not (s0.item as DishItem).dirty and not (s0.item as DishItem).contents.is_empty():
				var d := s0.item as DishItem
				if not cells_of.has(d.net_id):
					cells_of[d.net_id] = {}
				cells_of[d.net_id][f.cell] = true
				if f.get_component("DiningBelt"):
					on_belt[d.net_id] = true
			var st := f.get_component("SeatingTable") as SeatingTable
			if st:
				for s in f.slots:
					if s.item is DishItem and on_belt.has(s.item.net_id):
						taken = true
			var dd := f.get_component("DishDispenser") as DishDispenser
			if dd and dd.kind == "plate":
				disp_low = mini(disp_low, dd.count)
				if dd.count > disp_low and taken:
					back = true
			for c in f.components:
				if c is Hopper and (c as Hopper).holds != &"" and (c as Hopper).stock_left() > 0:
					holds_seen += 1
				if c is Machine and (c as Machine).lamp == Machine.Lamp.IDLE:
					calm_seen += 1
			var lp := f.get_component("LinkedPort") as LinkedPort
			if lp and lp.in_slot().item:
				# Give it a moment to drop in, then it must be out of sight.
				if lp._seen_t > 0.5:
					if lp.in_slot().visible:
						shown_bad += 1
					else:
						hidden_ok += 1
	if tickets_seen.is_empty() or tickets_cleared == 0:
		fails += 1
		print("CLIENT FAIL: tickets seen %d, cleared %d" % [tickets_seen.size(), tickets_cleared])
	else:
		print("CLIENT: %d tickets appeared and %d cleared with nobody at the tables" % [tickets_seen.size(), tickets_cleared])
	if not _moved(cells_of):
		fails += 1
		print("CLIENT FAIL: never saw a dish move along the belts")
	else:
		print("CLIENT: dishes moved along the belts (one crossed %d cells)" % _most(cells_of))
	if not taken:
		fails += 1
		print("CLIENT FAIL: never saw a guest take a dish off the dining belt")
	else:
		print("CLIENT: a guest took their dish off the dining belt")
	if not back:
		fails += 1
		print("CLIENT FAIL: the plates never came back to the dispenser (lowest %d)" % disp_low)
	else:
		print("CLIENT: plates came back to the dispenser")
	if hidden_ok == 0 or shown_bad > 0:
		fails += 1
		print("CLIENT FAIL: inside the cellar chute: hidden %d times, shown %d times" % [hidden_ok, shown_bad])
	else:
		print("CLIENT: a crate inside the cellar chute was hidden, as on the host")
	if holds_seen == 0 or calm_seen == 0:
		fails += 1
		print("CLIENT FAIL: hoppers showing their food %d, lamps standing by %d" % [holds_seen, calm_seen])
	else:
		print("CLIENT: hoppers show what they hold and how many are left, and lamps stand by in blue, as on the host")
	print("CLIENT RESULT: %s (%d failures)" % ["PASS" if fails == 0 else "FAIL", fails])
	get_tree().quit(1 if fails > 0 else 0)


func _moved(cells_of: Dictionary) -> bool:
	return _most(cells_of) >= 3


func _most(cells_of: Dictionary) -> int:
	var n := 0
	for id in cells_of:
		n = maxi(n, (cells_of[id] as Dictionary).size())
	return n
