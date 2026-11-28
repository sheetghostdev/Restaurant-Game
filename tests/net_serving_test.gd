extends Node
## Two-process test of serving machines online (package A3): a joining
## client sees a table with an order pad order by itself (a ticket appears
## that nobody took), a guest take their dish off a dining belt, and the
## plate come back through the dish drop and the dishwasher to a rack.
##   tools/dev/gd.sh net net_serving_test

const SL := preload("res://tests/serving_layout.gd")

var main: Node
var is_host := false


func _ready() -> void:
	is_host = "--net-host" in OS.get_cmdline_user_args()
	Saves.active_slot = "net_serving_host" if is_host else "net_serving_client"
	Saves.delete()
	seed(515)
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
	w.economy.money = 50000.0
	w.stats.set_source(&"test:patient", {&"patience": {"mul": 20.0}})
	w.day.open_restaurant()
	w.customers.schedule.clear()
	w.customers.clear_all()
	var lane := SL.find_lane(w)
	var ret := SL.build_return(w)
	if lane.is_empty() or ret.is_empty():
		print("HOST FAIL: no room for the serving lane or the way back")
		get_tree().quit(1)
		return
	var built := SL.build_lane(w, lane)
	var table: Fixture = lane["table"]
	(table.get_component("SeatingTable") as SeatingTable).set_pad(true)
	w.staff.hire(&"busser")
	var bus: Worker = w.staff.workers()[0]
	bus.global_position = (ret["drop"] as Fixture).global_position + Vector3(0.5, 0, 0.5)
	# Keep the host's own player out of the way: nobody touches anything.
	w.players()[0].global_position = GameConst.cell_center(w.grid.delivery_zone[0])
	var t := 0.0
	while Net.multiplayer.get_peers().is_empty() and t < 30.0:
		await _wait(0.25)
		t += 0.25
	print("HOST: client joined, seating a guest at a table with an order pad")
	await _wait(4.0)
	RecipeManager.menu = [&"fries"] as Array[StringName]
	var g := SL.seat_guest(w, table, lane["side"])
	var rack := (ret["rack"] as Fixture).get_component("DishRack") as DishRack
	var made := {}
	t = 0.0
	while t < 150.0 and (not g.members.is_empty() or rack.count < 1):
		SL.cook_tickets(w, built["src"], made)
		await _wait(0.25)
		t += 0.25
	print("HOST: group %s, plate back in the rack: %d (%.0fs)" % ["gone" if g.members.is_empty() else g.status_text(), rack.count, t])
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
	var pad_seen := false
	var ticket_t := -1.0
	var on_belt := {}        ## net_id -> true: finished dishes seen riding a dining belt
	var taken := false
	var low := {}            ## rack -> lowest count seen
	var back := false
	t = 0.0
	while t < 170.0 and not (ticket_t >= 0.0 and taken and back):
		await _wait(0.1)
		t += 0.1
		for f in w.grid.all_fixtures():
			var st := f.get_component("SeatingTable") as SeatingTable
			if st and st.pad:
				pad_seen = true
				for s in f.slots:
					if s.item is DishItem and on_belt.has(s.item.net_id):
						taken = true
			if f.get_component("DiningBelt") and f.slot(0).item is DishItem:
				var d := f.slot(0).item as DishItem
				if not d.dirty and not d.contents.is_empty():
					on_belt[d.net_id] = true
			var r := f.get_component("DishRack") as DishRack
			if r:
				if not low.has(r) or r.count < int(low[r]):
					low[r] = r.count
				elif r.count > int(low[r]) and taken:
					back = true
		if ticket_t < 0.0 and not w.orders.tickets.is_empty():
			ticket_t = t
			print("CLIENT: a ticket appeared (%s) while nobody stood at the table" % w.orders.tickets[0]["recipe"])
	if not pad_seen:
		fails += 1
		print("CLIENT FAIL: no table showed an order pad")
	if ticket_t < 0.0:
		fails += 1
		print("CLIENT FAIL: the pad order never showed up as a ticket")
	if on_belt.is_empty() or not taken:
		fails += 1
		print("CLIENT FAIL: didn't see a guest take a dish off the belt (seen on the belt: %d)" % on_belt.size())
	else:
		print("CLIENT: a dish rode the dining belt and the guest took it")
	if not back:
		fails += 1
		print("CLIENT FAIL: the plate never came back to a rack")
	else:
		print("CLIENT: the plate came back to the rack")
	print("CLIENT RESULT: %s (%d failures)" % ["PASS" if fails == 0 else "FAIL", fails])
	get_tree().quit(1 if fails > 0 else 0)
