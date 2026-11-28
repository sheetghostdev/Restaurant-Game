extends RefCounted
## Seed module (package A2, Machines II): the machines that make dishes, the
## attachments that do a hands-only step for a machine line, the parts only
## one place has, and their plans in the Workshop. They hang off A1's tree
## (72_machines.gd): belt -> hopper/arm -> dispenser, stirrer, scoop arm ->
## assembler (mid-game) -> order valve -> ticket assembler (late game).
## Rules, prices and the dish -> line table: docs/dev/MACHINES.md "Making".


static func run(s) -> void:
	var M := "res://scenes/automation/"
	# --- Feeding dishes
	s._fixture("plate_dispenser", "Plate Dispenser", M + "plate_dispenser.tscn", "automation", 140.0,
		"Holds a stack of clean plates and hands one to the line in front only when the machine at the end wants one. Load it like a rack.",
		{"collision_height": 0.95, "powered": true, "model": &"part_plate_dispenser"})
	s._fixture("cup_dispenser", "Cup Dispenser", M + "cup_dispenser.tscn", "automation", 140.0,
		"Holds clean cups and glasses and hands one to the line in front only when the machine at the end wants one.",
		{"collision_height": 0.95, "powered": true, "model": &"part_cup_dispenser"})
	# --- Attachments that do a hands-only step
	s._fixture("auto_stirrer", "Auto-Stirrer", M + "auto_stirrer.tscn", "automation", 150.0,
		"Stands facing a soup pot or milk pan and stirs it, holding it at a simmer so it never boils over.",
		{"collision_height": 0.5, "powered": true, "model": &"part_auto_stirrer"})
	s._fixture("scoop_arm", "Scoop Arm", M + "scoop_arm.tscn", "automation", 200.0,
		"Stands in front of an ice cream freezer and scoops for whatever is in front of it: an assembler, a blender, a plate.",
		{"collision_height": 0.66, "powered": true, "can_break": true, "model": &"part_scoop_arm"})
	# --- Making
	s._fixture("assembler", "Assembler", M + "assembler.tscn", "automation", 380.0,
		"Builds one dish, again and again. USE while holding a finished dish to set it; feed it a plate and the right food from belts and arms.",
		{"collision_height": 1.0, "powered": true, "can_break": true, "model": &"part_assembler"})
	s._fixture("ticket_assembler", "Ticket Assembler", M + "ticket_assembler.tscn", "automation", 650.0,
		"Reads the open order tickets and builds exactly what each guest is waiting for, oldest first, from whatever its belts bring.",
		{"collision_height": 1.0, "powered": true, "can_break": true, "model": &"part_ticket_assembler"})
	s._fixture("order_valve", "Order Valve", M + "order_valve.tscn", "automation", 220.0,
		"A gate in a line: lets food through only while the open tickets need it and the line ahead isn't holding enough.",
		{"collision_height": 0.72, "powered": true, "model": &"part_order_valve"})
	# --- Only on Main Street
	s._fixture("clockwork_arm", "Clockwork Arm", M + "clockwork_arm.tscn", "automation", 150.0,
		"A wind-up arm that needs no power, so it keeps working through Main Street's power dips. A little slower than a grabber.",
		{"collision_height": 0.66, "only_theme": "street", "model": &"part_clockwork_arm"})
	s._fixture("cellar_chute", "Cellar Chute", M + "cellar_chute.tscn", "automation", 160.0,
		"Crates dropped in one chute roll through the cellar and come up out of the chute with the same colour band, wherever it is. USE to change the band.",
		{"collision_height": 0.45, "only_theme": "street", "model": &"part_cellar_chute"})
	# --- Only on the Dining Car Express
	s._fixture("overhead_rail", "Overhead Rail", M + "overhead_rail.tscn", "automation", 110.0,
		"A belt hung from the carriage roof: it carries things like a belt, and people walk underneath it.",
		{"blocks_movement": false, "powered": true, "only_theme": "train", "model": &"part_overhead_rail"})
	s._fixture("larder_hopper", "Ice-Box Larder", M + "larder_hopper.tscn", "automation", 240.0,
		"A chilled hopper that holds three crates of the same food and feeds a line one at a time: stock up at the stops.",
		{"collision_height": 1.9, "powered": true, "can_break": true, "only_theme": "train", "model": &"part_larder_hopper"})
	# --- Only on the Orbital Galley
	s._fixture("pneumatic_tube", "Pneumatic Tube", M + "pneumatic_tube.tscn", "automation", 180.0,
		"Shoots one thing at a time to the other tube with the same colour band, anywhere on the station, through any wall. USE to change the band.",
		{"collision_height": 2.4, "powered": true, "only_theme": "space", "model": &"part_pneumatic_tube"})
	s._fixture("tractor_pad", "Tractor Pad", M + "tractor_pad.tscn", "automation", 170.0,
		"A magnetic floor plate that pulls loose things nearby onto itself and hands them on: it gathers up what drifts in a gravity hiccup.",
		{"blocks_movement": false, "powered": true, "only_theme": "space", "model": &"part_tractor_pad"})

	# --- Plans, after A1's tree. Star gates read the best rating reached.
	s._blueprint("bp_dish_dispenser", "Plate & Cup Dispensers", 140.0, ["plate_dispenser", "cup_dispenser"],
		"Dispensers hold clean dishes and hand one to a line only when it is wanted, so belts never fill up with plates.",
		{"requires": ["bp_hopper"], "unlock_day": 5, "unlock_stars": 2.0, "branch": "feeding"})
	s._blueprint("bp_auto_stirrer", "Auto-Stirrer", 120.0, ["auto_stirrer"],
		"A paddle that stirs a soup pot or a milk pan for you, so a machine line can ladle from it without it boiling over.",
		{"requires": ["bp_grabber"], "unlock_day": 4, "unlock_stars": 2.0, "branch": "making"})
	s._blueprint("bp_scoop_arm", "Scoop Arm", 160.0, ["scoop_arm"],
		"An arm with an ice cream scoop. Put it in front of the freezer and it scoops for the machine in front.",
		{"requires": ["bp_grabber"], "unlock_day": 4, "unlock_stars": 2.0, "branch": "making"})
	s._blueprint("bp_assembler", "Assembler", 420.0, ["assembler"],
		"The machine that puts a dish together. Show it a finished dish and it builds that dish from what your belts and arms bring.",
		{"requires": ["bp_grabber", "bp_dish_dispenser"], "unlock_day": 8, "unlock_stars": 2.5, "branch": "making"})
	s._blueprint("bp_order_valve", "Order Valve", 480.0, ["order_valve"],
		"A gate that only lets food down a line while guests have ordered it: the kitchen works to the tickets, and nothing piles up to spoil.",
		{"requires": ["bp_assembler", "bp_sorter"], "unlock_day": 12, "unlock_stars": 3.5, "branch": "deciding"})
	s._blueprint("bp_ticket_assembler", "Ticket Assembler", 1200.0, ["ticket_assembler"],
		"An assembler that reads the order tickets and builds exactly what each guest asked for, extras and all.",
		{"requires": ["bp_assembler", "bp_order_valve"], "unlock_day": 14, "unlock_stars": 4.0, "branch": "making"})
	s._blueprint("bp_clockwork_arm", "Clockwork Arm", 200.0, ["clockwork_arm"],
		"A wind-up arm for Main Street: no power needed, so it doesn't stop when the street's power dips.",
		{"requires": ["bp_grabber"], "unlock_day": 6, "unlock_stars": 2.5, "branch": "place", "only_theme": "street"})
	s._blueprint("bp_cellar_chute", "Cellar Chute", 320.0, ["cellar_chute"],
		"Chutes through Main Street's cellar: drop crates in at the loading dock and they come up in the kitchen.",
		{"requires": ["bp_hopper"], "unlock_day": 9, "unlock_stars": 3.0, "branch": "place", "only_theme": "street"})
	s._blueprint("bp_overhead_rail", "Overhead Rail", 220.0, ["overhead_rail"],
		"A belt hung from the carriage roof, so a line can cross the galley's only aisle and people still walk through.",
		{"requires": ["bp_conveyor"], "unlock_day": 6, "unlock_stars": 2.5, "branch": "place", "only_theme": "train"})
	s._blueprint("bp_larder_hopper", "Ice-Box Larder", 320.0, ["larder_hopper"],
		"A chilled hopper for three crates: buy at the stop, load it, and the line is fed until the next station.",
		{"requires": ["bp_hopper"], "unlock_day": 9, "unlock_stars": 3.0, "branch": "place", "only_theme": "train"})
	s._blueprint("bp_pneumatic_tube", "Pneumatic Tubes", 260.0, ["pneumatic_tube"],
		"Tubes that shoot one thing at a time across the station, through any wall, to the tube with the same band.",
		{"requires": ["bp_conveyor"], "unlock_day": 6, "unlock_stars": 2.5, "branch": "place", "only_theme": "space"})
	s._blueprint("bp_tractor_pad", "Tractor Pad", 280.0, ["tractor_pad"],
		"A magnetic plate that gathers up loose things nearby and puts them back on the line: made for gravity hiccups.",
		{"requires": ["bp_grabber"], "unlock_day": 9, "unlock_stars": 3.0, "branch": "place", "only_theme": "space"})
