extends RefCounted
## Seed module (package A1, Machines I): the machine parts for moving,
## feeding and deciding, and their plans in the Workshop. The belt, arm and
## auto-chopper moved here from 30_equipment / 65_blueprints (same ids, so
## saves and the upgrades that name them keep working).
## The tree: belt (day 2) -> arm, hopper, buffer -> chopper, long arm,
## splitter, cold hopper -> bridge, smart arm -> sorter. Rules and the list
## with prices: docs/dev/MACHINES.md.


static func run(s) -> void:
	var M := "res://scenes/automation/"
	var belt_opts := {"collision_height": 0.72, "powered": true}
	# --- Moving
	s._fixture("conveyor", "Conveyor Belt", M + "conveyor.tscn", "automation", 70.0,
		"Carries things to whatever it faces. Feed one belt into the side of another to merge two lines.",
		_with(belt_opts, {"unlock_day": 2, "model": &"part_conveyor"}))
	s._fixture("belt_bridge", "Belt Bridge", M + "belt_bridge.tscn", "automation", 120.0,
		"Two lines cross here without mixing: one runs underneath, the other goes over the top.",
		_with(belt_opts, {"collision_height": 1.1, "model": &"part_belt_bridge"}))
	s._fixture("grabber", "Grabber Arm", M + "grabber.tscn", "automation", 120.0,
		"Takes one thing from behind and puts it down in front. Pulls single ingredients out of crates.",
		{"collision_height": 0.66, "unlock_day": 2, "can_break": true, "powered": true, "model": &"part_grabber"})
	s._fixture("long_arm", "Long Arm", M + "long_arm.tscn", "automation", 170.0,
		"Reaches two cells each way, over a counter or a belt in between.",
		{"collision_height": 1.0, "can_break": true, "powered": true, "model": &"part_long_arm"})
	# --- Deciding
	s._fixture("smart_arm", "Smart Arm", M + "smart_arm.tscn", "automation", 190.0,
		"An arm with a filter: it only picks up what you show it. USE while holding something to set it; USE with empty hands to clear it.",
		{"collision_height": 0.66, "can_break": true, "powered": true, "model": &"part_smart_arm"})
	s._fixture("splitter", "Splitter", M + "splitter.tscn", "automation", 110.0,
		"Takes things from behind and shares them out left, ahead and right in turn, skipping any way that's full.",
		_with(belt_opts, {"model": &"part_splitter"}))
	s._fixture("sorter", "Sorter", M + "sorter.tscn", "automation", 150.0,
		"Things that match its filter go straight on; the rest turn off to the right. Set the filter with USE while holding something.",
		_with(belt_opts, {"collision_height": 1.1, "model": &"part_sorter"}))
	# --- Feeding and holding
	s._fixture("hopper", "Hopper", M + "hopper.tscn", "automation", 90.0,
		"Holds a crate and lets one at a time down its chute onto whatever is in front. It remembers its food (USE with a crate sets it) and warns before it runs dry.",
		{"collision_height": 0.95, "powered": true, "model": &"part_hopper"})
	s._fixture("cold_hopper", "Cold Hopper", M + "cold_hopper.tscn", "automation", 180.0,
		"A hopper that keeps its crate chilled like a fridge, so meat and greens can wait in it. USE with a crate sets what it holds.",
		{"collision_height": 0.95, "powered": true, "can_break": true, "model": &"part_cold_hopper"})
	s._fixture("buffer_shelf", "Buffer Shelf", M + "buffer_shelf.tscn", "automation", 60.0,
		"Holds up to four things and lets them out in the order they came, so a line can soak up a rush.",
		_with(belt_opts, {"model": &"part_buffer_shelf"}))
	# --- Making (the first making machine; more come with the next machines)
	s._fixture("auto_chopper", "Auto-Chopper", M + "auto_chopper.tscn", "automation", 260.0,
		"Chops whatever lands on it, no hands needed, and drops it onto a belt in front of it.",
		{"unlock_day": 3, "can_break": true, "powered": true})

	# --- Plans. Starting money is $250; a diner takes about $175 on day 1.
	s._blueprint("bp_conveyor", "Conveyor Belt", 40.0, ["conveyor"],
		"Belts carry whatever sits on them to the thing they face. Chain them into lines: the first step to a kitchen that runs itself.",
		{"unlock_day": 2, "branch": "moving"})
	s._blueprint("bp_hopper", "Hopper", 70.0, ["hopper"],
		"A hopper holds a whole crate and feeds a line one at a time. Put it at the start of a belt.",
		{"requires": ["bp_conveyor"], "unlock_day": 2, "branch": "feeding"})
	s._blueprint("bp_grabber", "Grabber Arm", 90.0, ["grabber"],
		"An arm that lifts one thing from behind it and puts it down in front. Put one in front of a crate and it hands out single ingredients.",
		{"requires": ["bp_conveyor"], "unlock_day": 2, "branch": "moving"})
	s._blueprint("bp_buffer_shelf", "Buffer Shelf", 100.0, ["buffer_shelf"],
		"A little shelf that holds four things in a line, first in, first out: room for a rush to pile up.",
		{"requires": ["bp_conveyor"], "unlock_day": 3, "unlock_stars": 1.5, "branch": "moving"})
	s._blueprint("bp_auto_chopper", "Auto-Chopper", 160.0, ["auto_chopper"],
		"Chops whatever lands on it, no hands needed. Feed it from a belt and it drops the cut food onto the belt in front.",
		{"requires": ["bp_grabber"], "unlock_day": 3, "unlock_stars": 1.5, "branch": "making"})
	s._blueprint("bp_splitter", "Splitter", 150.0, ["splitter"],
		"One line in, up to three out, shared in turn. Feed two grills from one supply.",
		{"requires": ["bp_conveyor"], "unlock_day": 4, "unlock_stars": 2.0, "branch": "moving"})
	s._blueprint("bp_long_arm", "Long Arm", 180.0, ["long_arm"],
		"An arm that reaches two cells each way, over a counter or a belt.",
		{"requires": ["bp_grabber"], "unlock_day": 5, "unlock_stars": 2.5, "branch": "moving"})
	s._blueprint("bp_cold_hopper", "Cold Hopper", 200.0, ["cold_hopper"],
		"A chilled hopper: beef and lettuce can sit at the start of a line without spoiling.",
		{"requires": ["bp_hopper"], "unlock_day": 4, "unlock_stars": 2.0, "branch": "feeding"})
	s._blueprint("bp_belt_bridge", "Belt Bridge", 260.0, ["belt_bridge"],
		"Lets two lines cross without mixing, so a bigger kitchen doesn't tie itself in knots.",
		{"requires": ["bp_splitter"], "unlock_day": 7, "unlock_stars": 3.0, "branch": "moving"})
	s._blueprint("bp_smart_arm", "Smart Arm", 240.0, ["smart_arm"],
		"An arm that only picks up what its filter allows: cooked fries, not raw ones; slices, not whole tomatoes.",
		{"requires": ["bp_grabber"], "unlock_day": 5, "unlock_stars": 2.5, "branch": "deciding"})
	s._blueprint("bp_sorter", "Sorter", 320.0, ["sorter"],
		"Sends things that match its filter straight on and everything else to the side. Untangle a mixed line.",
		{"requires": ["bp_splitter", "bp_smart_arm"], "unlock_day": 8, "unlock_stars": 3.0, "branch": "deciding"})


static func _with(a: Dictionary, b: Dictionary) -> Dictionary:
	var out := a.duplicate()
	out.merge(b, true)
	return out
