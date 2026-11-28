extends RefCounted
## Seed module: upgrades (package F4's first set). Each one changes stats
## listed in docs/dev/STATS.md; the catalog words each level from its effects.
## Run in name order by tools/dev/content_seed.gd; `s` is the seed tool,
## which offers the helpers (_item, _fixture, _recipe, ...).
##
## Prices: a diner makes about $175 on day one and $800 by day fourteen, so
## every family has a cheap first step and a dear last one.


static func run(s) -> void:
	# Kitchen
	s._upgrade("hot_burners", "Hotter Burners", "kitchen", [120, 260, 480], {"cook_speed": {"mul": 0.12}},
		"Bigger flames under every grill, fryer and oven. Food is ready sooner, and burns sooner too.",
		{"icon": "fixture:grill"})
	s._upgrade("sharp_knives", "Sharp Knives", "kitchen", [60, 140, 280], {"chop_speed": {"mul": 0.2}},
		"A proper set of knives for the cutting boards.",
		{"icon": "fixture:cutting_board"})
	s._upgrade("pro_scrubbers", "Pro Scrubbers", "kitchen", [70, 160, 320], {"wash_speed": {"mul": 0.2}},
		"Stiff brushes for the sink and a hotter rinse for the dishwasher.",
		{"icon": "fixture:sink"})
	# Service
	s._upgrade("more_plates", "Six More Plates", "service", [40], {},
		"Added to your plate rack. More plates, more buffer before washing up.",
		{"max_level": 0, "grants": {"extra_plates": 6}, "icon": "fixture:plate_rack"})
	s._upgrade("more_mugs", "Four More Cups", "service", [25], {},
		"Four more mugs or glasses for your cup rack.",
		{"max_level": 0, "grants": {"extra_mugs": 4}, "icon": "fixture:mug_rack"})
	s._upgrade("warm_welcome", "Warm Welcome", "service", [90, 200, 400], {"patience": {"mul": 0.1}},
		"A smile and a glass of water at the door. Guests wait longer before they give up.",
		{"icon": "fixture:waiting_bench"})
	s._upgrade("smart_uniforms", "Smart Uniforms", "service", [100, 240, 500], {"tips": {"mul": 0.1}},
		"Crisp aprons for the whole crew. Guests tip better when you look the part.",
		{"unlock_stars": 1.5, "icon": "fixture:register"})
	s._upgrade("quick_bills", "Quick Bills", "service", [150, 350], {"eat_speed": {"mul": 0.08}},
		"The bill arrives with dessert. Tables free up sooner.",
		{"unlock_day": 3, "requires": "warm_welcome", "icon": "fixture:table"})
	# Supply
	s._upgrade("loyalty_card", "Supplier Loyalty Card", "supply", [150, 350, 700], {"supply_price": {"mul": -0.05}},
		"Your supplier knows you now. Every crate costs a little less.",
		{"unlock_day": 2, "icon": "model:crate"})
	s._upgrade("courier_contract", "Courier Contract", "supply", [80, 200], {"rush_markup": {"mul": [0.7, 0.4]}},
		"A deal with a local courier: rush orders cost less on top of the usual price.",
		{"icon": "model:flatpack"})
	s._upgrade("ice_packs", "Ice Packs", "supply", [60, 150, 300], {"spoil_rate": {"mul": -0.15}},
		"Frozen packs in every crate. Food out of the fridge keeps a little longer.",
		{"icon": "fixture:fridge"})
	# Building
	s._upgrade("fire_safe_hoods", "Fire-safe Hoods", "building", [80, 200], {"fire_spread": {"mul": -0.25}},
		"Metal hoods over the stations. A fire takes longer to jump to the next one.",
		{"unlock_day": 2, "icon": "fixture:sprinkler"})
	s._upgrade("pro_toolkit", "Pro Toolkit", "building", [70, 180], {"repair_speed": {"mul": 0.3}},
		"The right spanner for every machine. Repairs go quicker.",
		{"unlock_day": 2, "icon": "fixture:extinguisher_station"})
	s._upgrade("big_bin_bags", "Bigger Bin Bags", "building", [40, 90, 180], {"bin_capacity": {"add": 4}},
		"Tougher, bigger bags. Somebody has to take the trash out less often.",
		{"icon": "fixture:trash_bin"})
	s._upgrade("wipe_clean_tables", "Wipe-clean Tables", "building", [90, 220], {"mess": {"mul": -0.15}},
		"Shiny tabletops and floor mats. Guests leave fewer crumbs and spills.",
		{"icon": "fixture:rug"})
	# Staff
	s._upgrade("staff_training", "Staff Training", "staff", [120, 280, 560], {"staff_speed": {"mul": 0.1}},
		"An afternoon course for your hired help. They work and walk faster.",
		{"unlock_day": 2, "icon": "staff:waiter"})
	s._upgrade("staff_canteen", "Staff Canteen", "staff", [150, 350], {"staff_wage": {"mul": -0.1}},
		"Free lunch for the team. Happy staff ask for less at the end of the day.",
		{"requires": "staff_training", "unlock_stars": 2.0, "icon": "staff:dish_hand"})
	# Machines (need the plans for the part)
	s._upgrade("belt_gearbox", "Belt Gearbox", "machines", [80, 180, 360], {"belt_speed": {"mul": 0.25}},
		"A faster gear for every conveyor belt.",
		{"requires_blueprint": "bp_conveyor", "icon": "fixture:conveyor"})
	s._upgrade("servo_motors", "Servo Motors", "machines", [100, 220, 440], {"arm_speed": {"mul": 0.2}},
		"Quicker motors for the grabber arms.",
		{"requires_blueprint": "bp_grabber", "icon": "fixture:grabber"})
	s._upgrade("hardened_blades", "Hardened Blades", "machines", [150, 320], {"auto_chop_speed": {"mul": 0.3}},
		"Steel that stays sharp. Auto-choppers get through a crate much faster.",
		{"requires_blueprint": "bp_auto_chopper", "unlock_stars": 2.5, "icon": "fixture:auto_chopper"})
