extends RefCounted
## Seed module: disasters and inspections.
## Run in name order by tools/dev/content_seed.gd; `s` is the seed tool,
## which offers the helpers (_item, _fixture, _recipe, ...).


static func run(s) -> void:
	s._event("grease_fire", "Grease Fire", "disaster", 0.3, 2, {}, "", "A grill or fryer bursts into flames.")
	s._event("dishwasher_breakdown", "Dishwasher Breakdown", "disaster", 0.35, 2, {}, "", "Wash by hand until it's repaired.")
	s._event("fridge_failure", "Fridge Failure", "disaster", 0.2, 3, {}, "", "A fridge stops cooling; stock starts to warm.")
	s._event("machine_breakdown", "Equipment Breakdown", "disaster", 0.18, 4, {}, "", "A cooking appliance breaks mid-service.")
	s._event("pipe_leak", "Pipe Leak", "disaster", 0.2, 3, {}, "", "Water on the kitchen floor.")
	s._event("equipment_jam", "Conveyor Jam", "disaster", 0.3, 2, {}, "", "Automation stops until someone clears it.")
	s._event("health_inspection", "Health Inspection", "inspection", 0.15, 3, {}, "A health inspector is visiting the neighbourhood.")
	s._event("power_outage", "Power Cut", "disaster", 0.15, 4, {}, "", "Powered machines stop for a while and the lights flicker.")
	# Each place's own problems (PlaceHazards): always announced ahead, never
	# taking a character away from its player, and softened by an upgrade.
	s._event("traffic_jam", "Traffic Jam", "disaster", 0.4, 2, {"place": "street", "morning": true}, "", "Main Street jams up and the morning truck is late.")
	s._event("power_dip", "Power Dip", "disaster", 0.4, 2, {"place": "street"}, "", "The street's power dips: machines stop for a few seconds.")
	s._event("tunnel", "Tunnel", "disaster", 0.6, 1, {"place": "train"}, "", "Lights out for a few seconds: hand work is slower in the dark.")
	s._event("rough_track", "Rough Track", "disaster", 0.5, 2, {"place": "train"}, "", "The cars rattle: tall stacks of dishes topple.")
	s._event("gravity_hiccup", "Gravity Hiccup", "disaster", 0.45, 2, {"place": "space"}, "", "Gravity blinks out: loose things on the floor drift away.")
	s._event("solar_flare", "Solar Flare", "disaster", 0.4, 2, {"place": "space"}, "", "The planters and the food printer shut down until it passes.")
