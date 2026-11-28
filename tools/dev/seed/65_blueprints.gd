extends RefCounted
## Seed module: blueprints, the plans for machine parts bought in the
## Workshop (package F4's starter tree: belt, then arm, then chopper). Later
## packages add their own parts in their own module.
## Run in name order by tools/dev/content_seed.gd; `s` is the seed tool,
## which offers the helpers (_item, _fixture, _recipe, _blueprint, ...).


static func run(s) -> void:
	s._blueprint("bp_conveyor", "Conveyor Belt", 40.0, ["conveyor"],
		"Belts carry whatever sits on them to the thing they face. Chain them into lines: the first step to a kitchen that runs itself.",
		{"unlock_day": 2})
	s._blueprint("bp_grabber", "Grabber Arm", 90.0, ["grabber"],
		"An arm that lifts one thing from behind it and puts it down in front. Put one in front of a crate and it hands out single ingredients.",
		{"requires": ["bp_conveyor"], "unlock_day": 2, "unlock_stars": 1.5})
	s._blueprint("bp_auto_chopper", "Auto-Chopper", 160.0, ["auto_chopper"],
		"Chops whatever lands on it, no hands needed. Feed it with an arm and empty it onto a belt.",
		{"requires": ["bp_grabber"], "unlock_day": 3, "unlock_stars": 2.0})
