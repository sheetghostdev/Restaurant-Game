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
