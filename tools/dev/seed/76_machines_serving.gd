extends RefCounted
## Seed module (package A3, Machines III): the parts for serving guests and
## bringing the dishes back, and their plans in the Workshop. They come
## after the kitchen machines: the table board is cheap and early, the rest
## is a mid-to-late goal (star gates compare the best rating reached).
## The tree: table board (day 2) -> order pads; belt -> dish drop, heated
## pass -> dining belt. Rules and prices: docs/dev/MACHINES.md, "Serving and
## returning".


static func run(s) -> void:
	var M := "res://scenes/automation/"
	s._fixture("status_board", "Table Board", M + "status_board.tscn", "automation", 45.0,
		"One tile per table, in the tables' colours: who is ready to order, who is waiting for how many dishes, who needs clearing. It rings when a table is ready.",
		{"collision_height": 1.6, "unlock_day": 2, "model": &"part_status_board"})
	s._fixture("dish_drop", "Dish Drop", M + "dish_drop.tscn", "automation", 110.0,
		"Drop dirty dishes here (staff do too). It sends them on a few at a time onto a belt, into the dishwasher or a sink.",
		{"collision_height": 0.7, "powered": true, "model": &"part_dish_drop"})
	s._fixture("heated_pass", "Heated Pass", M + "heated_pass.tscn", "automation", 140.0,
		"Finished dishes wait here under heat lamps for the waiter (or you) to take out. Holds four; nothing melts here for 45 seconds.",
		{"collision_height": 0.82, "powered": true, "model": &"part_heated_pass"})
	s._fixture("dining_belt", "Dining Belt", M + "dining_belt.tscn", "automation", 95.0,
		"A belt for the dining room. A guest waiting for exactly the dish going past takes it off themselves. Keep a way to every table.",
		{"collision_height": 0.72, "powered": true, "model": &"part_dining_belt"})
	# Not sold as a box: fitted straight onto a table (USE on an empty table
	# before opening). Defined so the plans have a picture and a name.
	s._fixture("order_pad", "Order Pad", M + "order_pad.tscn", "automation", SeatingTable.PAD_PRICE,
		"Fitted to a table: guests order on it by themselves. Slower than taking it by hand, and they tip a little less.",
		{"purchasable": false, "blocks_movement": false, "model": &"part_order_pad"})

	# --- Plans
	s._blueprint("bp_status_board", "Table Board", 30.0, ["status_board"],
		"A board for the kitchen wall with a tile per table, so you can see who needs what without leaving the stove.",
		{"unlock_day": 2, "branch": "serving"})
	s._blueprint("bp_dish_drop", "Dish Drop", 130.0, ["dish_drop"],
		"A drop-off tub for dirty dishes that feeds a belt to the dishwasher. The Busser and the Waiter use it too.",
		{"requires": ["bp_conveyor"], "unlock_day": 3, "unlock_stars": 1.5, "branch": "serving"})
	s._blueprint("bp_heated_pass", "Heated Pass", 180.0, ["heated_pass"],
		"A pass with heat lamps where finished dishes wait. The Waiter carries them from it to the tables that ordered them.",
		{"requires": ["bp_conveyor"], "unlock_day": 4, "unlock_stars": 2.0, "branch": "serving"})
	s._blueprint("bp_order_pad", "Order Pads", 220.0, ["order_pad"],
		"Fit a pad to a table (%s each, before opening) and its guests order by themselves. Slower, and tips are a little smaller." % GameConst.money(SeatingTable.PAD_PRICE),
		{"requires": ["bp_status_board"], "unlock_day": 5, "unlock_stars": 2.5, "branch": "serving"})
	s._blueprint("bp_dining_belt", "Dining Belt", 500.0, ["dining_belt"],
		"Run a belt past the tables: guests take the dish they ordered off it themselves, the longest-waiting first.",
		{"requires": ["bp_heated_pass", "bp_splitter"], "unlock_day": 10, "unlock_stars": 3.5, "branch": "serving"})
