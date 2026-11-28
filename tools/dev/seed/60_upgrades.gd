extends RefCounted
## Seed module: the upgrade tree (F4's first set, grown by package U1).
## Each upgrade changes stats listed in docs/dev/STATS.md; the catalog words
## each level from its effects. Run in name order by tools/dev/content_seed.gd;
## `s` is the seed tool, which offers the helpers (_item, _fixture, _recipe...).
##
## The pacing (days, stars, prices) is laid out in docs/dev/UNLOCKS.md and
## checked by tests/unlocks_test.gd. In short:
##   * cheap first steps (about $25 to $120) are there from day one, one or
##     two per family, so every evening has something to buy;
##   * the middle levels ($150 to $500) open with days and with the best
##     rating the restaurant has reached (never the current one);
##   * the last level of the big families ($1,000 and up) is the late-game
##     money sink: it only pays off for a restaurant that already runs well.
## The six place-only upgrades live in 50_locations.gd (same rules).


static func run(s) -> void:
	_kitchen(s)
	_service(s)
	_supply(s)
	_building(s)
	_staff(s)
	_machines(s)


## Faster hands and bigger racks.
static func _kitchen(s) -> void:
	s._upgrade("sharp_knives", "Sharp Knives", "kitchen", [60, 150, 330], {"chop_speed": {"mul": 0.2}},
		"A proper set of knives for the cutting boards.",
		{"icon": "fixture:cutting_board"})
	s._upgrade("pro_scrubbers", "Pro Scrubbers", "kitchen", [70, 170, 360], {"wash_speed": {"mul": 0.2}},
		"Stiff brushes for the sink and a hotter rinse for the dishwasher.",
		{"icon": "fixture:sink"})
	s._upgrade("hot_burners", "Hotter Burners", "kitchen", [120, 340, 1100], {"cook_speed": {"mul": 0.12}},
		"Bigger flames under every grill, fryer and oven. Food is ready sooner, and burns sooner too.",
		{"icon": "fixture:grill"})
	s._upgrade("comfy_shoes", "Comfy Shoes", "kitchen", [80, 200, 450], {"player_speed": {"mul": 0.06}},
		"Proper kitchen shoes for you and your crew. You walk and dash a little quicker.",
		{"unlock_day": 2, "icon": "staff:waiter"})
	s._upgrade("deep_racks", "Deeper Racks", "kitchen", [90, 210, 420], {"rack_capacity": {"add": 4}},
		"Taller plate and cup racks: four more places each, so the washing up can wait a little longer.",
		{"unlock_day": 2, "icon": "fixture:plate_rack"})
	s._upgrade("stand_mixer", "Stand Mixer", "kitchen", [140, 340], {"mix_speed": {"mul": 0.25}},
		"A heavy motor for the mixing bowl and the blender. Batters and shakes are ready sooner.",
		{"unlock_day": 3, "icon": "fixture:mixing_bowl"})


## Happier guests, fuller rooms, dearer dishes.
static func _service(s) -> void:
	s._upgrade("more_plates", "Six More Plates", "service", [40], {},
		"Added to your plate rack. More plates, more buffer before washing up.",
		{"max_level": 0, "grants": {"extra_plates": 6}, "icon": "fixture:plate_rack"})
	s._upgrade("more_mugs", "Four More Cups", "service", [25], {},
		"Four more mugs or glasses for your cup rack.",
		{"max_level": 0, "grants": {"extra_mugs": 4}, "icon": "fixture:mug_rack"})
	s._upgrade("warm_welcome", "Warm Welcome", "service", [90, 220, 450], {"patience": {"mul": 0.1}},
		"A smile and a glass of water at the door. Guests wait longer before they give up.",
		{"icon": "fixture:waiting_bench"})
	s._upgrade("door_snacks", "Door Snacks", "service", [60, 150, 320], {"queue_patience": {"mul": 0.2}},
		"Breadsticks for the queue. Guests who are waiting for a table wait longer before they leave.",
		{"unlock_day": 2, "icon": "fixture:open_sign"})
	s._upgrade("smart_uniforms", "Smart Uniforms", "service", [100, 260, 560], {"tips": {"mul": 0.1}},
		"Crisp aprons for the whole crew. Guests tip better when you look the part.",
		{"unlock_stars": 1.5, "icon": "fixture:register"})
	s._upgrade("quick_bills", "Quick Bills", "service", [150, 350], {"eat_speed": {"mul": 0.08}},
		"The bill arrives with dessert. Tables free up sooner.",
		{"unlock_day": 3, "requires": "warm_welcome", "icon": "fixture:table"})
	s._upgrade("pad_software", "Pad Software", "service", [160, 340, 640],
		{"pad_penalty": {"mul": [0.67, 0.34, 0.0]}, "pad_delay": {"mul": -0.15}},
		"Friendlier order pads: tables order sooner, and a pad order tips almost like a hand-taken one.",
		{"requires_blueprint": "bp_order_pad", "icon": "fixture:order_pad"})
	s._upgrade("dessert_trolley", "Dessert Trolley", "service", [180, 400, 800], {"dessert_chance": {"mul": 0.25}},
		"A little trolley that rolls past every table. More guests stay for dessert.",
		{"unlock_stars": 2.0, "icon": "recipe:sundae"})
	s._upgrade("neighbourhood_ads", "Neighbourhood Ads", "service", [220, 560, 1200], {"guests": {"mul": 0.06}},
		"Flyers and a sign on the corner. More guests come through the door each day, if you have the room.",
		{"unlock_day": 6, "unlock_stars": 2.5, "icon": "fixture:menu_board"})
	s._upgrade("fine_china", "Fine China", "service", [280, 680, 1400], {"menu_spend": {"mul": 0.05}},
		"Nicer plates and a proper menu card. Guests spend a little more on every dish.",
		{"unlock_day": 8, "unlock_stars": 3.0, "requires": "smart_uniforms", "icon": "fixture:plate_dispenser"})


## What comes in, what it costs, and how long it keeps.
static func _supply(s) -> void:
	s._upgrade("ice_packs", "Ice Packs", "supply", [60, 150, 300], {"spoil_rate": {"mul": -0.15}},
		"Frozen packs in every crate. Food out of the fridge keeps a little longer.",
		{"icon": "fixture:fridge"})
	s._upgrade("loyalty_card", "Supplier Loyalty Card", "supply", [150, 400, 1100], {"supply_price": {"mul": -0.05}},
		"Your supplier knows you now. Every crate costs a little less.",
		{"unlock_day": 2, "icon": "model:crate"})
	s._upgrade("courier_contract", "Courier Contract", "supply", [80, 200], {"rush_markup": {"mul": [0.7, 0.4]}},
		"A deal with a local courier: rush orders cost less on top of the usual price.",
		{"unlock_day": 2, "icon": "model:flatpack"})
	s._upgrade("fast_vans", "Express Vans", "supply", [120, 280], {"rush_delay": {"mul": -0.2}},
		"Quicker vans with a driver who knows the shortcuts. Rush orders arrive sooner.",
		{"unlock_day": 3, "requires": "courier_contract", "icon": "model:truck"})
	s._upgrade("bigger_orders", "Bigger Orders", "supply", [100, 260], {"order_limit": {"add": 3}},
		"A bigger truck on a standing contract. You can order three more crates of each food every day.",
		{"unlock_day": 4, "icon": "model:crate"})
	s._upgrade("supplier_hotline", "Supplier Hotline", "supply", [160, 420], {"deal_slots": {"add": 1}},
		"A direct line to Dot's. One more piece of equipment is on special every morning.",
		{"unlock_stars": 2.0, "icon": "model:flatpack"})


## The building itself: bills, repairs, mess, rent and fittings.
static func _building(s) -> void:
	s._upgrade("big_bin_bags", "Bigger Bin Bags", "building", [40, 90, 180], {"bin_capacity": {"add": 4}},
		"Tougher, bigger bags. Somebody has to take the trash out less often.",
		{"icon": "fixture:trash_bin"})
	s._upgrade("wipe_clean_tables", "Wipe-clean Tables", "building", [90, 220], {"mess": {"mul": -0.15}},
		"Shiny tabletops and floor mats. Guests leave fewer crumbs and spills.",
		{"icon": "fixture:rug"})
	s._upgrade("fire_safe_hoods", "Fire-safe Hoods", "building", [80, 200], {"fire_spread": {"mul": -0.25}},
		"Metal hoods over the stations. A fire takes longer to jump to the next one.",
		{"unlock_day": 2, "icon": "fixture:sprinkler"})
	s._upgrade("pro_toolkit", "Pro Toolkit", "building", [70, 180], {"repair_speed": {"mul": 0.3}},
		"The right spanner for every machine. Repairs go quicker.",
		{"unlock_day": 2, "icon": "fixture:extinguisher_station"})
	s._upgrade("interior_designer", "Interior Designer", "building", [220, 520, 1100], {"decor": {"mul": 0.2}},
		"Someone with an eye for it moves the plants and pictures around. Everything in the dining room helps more.",
		{"unlock_day": 5, "unlock_stars": 2.5, "icon": "fixture:plant_pot"})
	s._upgrade("friendly_landlord", "Friendly Landlord", "building", [200, 520, 1100], {"rent": {"mul": -0.15}},
		"Tea and a chat every month. The rent comes down a little each time.",
		{"unlock_day": 6, "unlock_stars": 2.0, "icon": "model:for_sale_sign"})
	s._upgrade("builders_discount", "Builder's Discount", "building", [300, 720, 1500], {"build_cost": {"mul": -0.08}},
		"A builder who owes you a favour. Expansions, doorways and hatches cost less.",
		{"unlock_day": 5, "unlock_stars": 2.0, "icon": "model:cone"})
	s._upgrade("trade_account", "Trade Account", "building", [260, 620, 1250], {"equip_price": {"mul": -0.05}},
		"An account at the supplier's. Every piece of equipment you buy costs a little less.",
		{"unlock_day": 6, "unlock_stars": 2.5, "icon": "model:flatpack"})


## Your hired help.
static func _staff(s) -> void:
	s._upgrade("staff_training", "Staff Training", "staff", [120, 300, 1000], {"staff_speed": {"mul": 0.1}},
		"An afternoon course for your hired help. They work and walk faster.",
		{"unlock_day": 2, "icon": "staff:waiter"})
	s._upgrade("dish_gloves", "Rubber Gloves", "staff", [70, 170], {"skill_dishwasher": {"mul": 0.15}},
		"Thick gloves and hot water. Your dish hands scrub faster.",
		{"icon": "staff:dish_hand"})
	s._upgrade("busser_cart", "Busser's Cart", "staff", [80, 200], {"skill_busser": {"mul": 0.15}},
		"A little cart on wheels. Your bussers clear tables faster.",
		{"unlock_day": 2, "icon": "staff:busser"})
	s._upgrade("stocker_trolley", "Stocker's Trolley", "staff", [80, 200], {"skill_stocker": {"mul": 0.15}},
		"A proper trolley for the crates. Your stockers shelve deliveries faster.",
		{"unlock_day": 2, "icon": "staff:stocker"})
	s._upgrade("waiters_notebook", "Waiter's Notebook", "staff", [90, 220, 460], {"skill_server": {"mul": 0.15}},
		"A neat notebook and a quick pencil. Your waiters take orders and serve tables faster.",
		{"unlock_day": 3, "icon": "staff:waiter"})
	s._upgrade("comfy_clogs", "Comfy Clogs", "staff", [100, 240], {"staff_walk": {"mul": 0.1}},
		"Soft soles for the long shifts. Your staff walk faster.",
		{"unlock_day": 3, "requires": "staff_training", "icon": "staff:stocker"})
	s._upgrade("staff_canteen", "Staff Canteen", "staff", [150, 350], {"staff_wage": {"mul": -0.1}},
		"Free lunch for the team. Happy staff ask for less at the end of the day.",
		{"requires": "staff_training", "unlock_stars": 2.0, "icon": "staff:dish_hand"})


## Parts that need their plans first (the Workshop).
static func _machines(s) -> void:
	s._upgrade("belt_gearbox", "Belt Gearbox", "machines", [90, 220, 480], {"belt_speed": {"mul": 0.25}},
		"A faster gear for every conveyor belt.",
		{"requires_blueprint": "bp_conveyor", "icon": "fixture:conveyor"})
	s._upgrade("servo_motors", "Servo Motors", "machines", [110, 260, 560], {"arm_speed": {"mul": 0.2}},
		"Quicker motors for every arm, hopper, dispenser and assembler.",
		{"requires_blueprint": "bp_grabber", "icon": "fixture:grabber"})
	s._upgrade("wide_chutes", "Wide Chutes", "machines", [70, 160], {"hopper_empties": {"add": 2}},
		"Hoppers stack two more empty crates on the side before anyone has to clear them.",
		{"requires_blueprint": "bp_hopper", "icon": "fixture:hopper"})
	s._upgrade("hardened_blades", "Hardened Blades", "machines", [170, 380], {"auto_chop_speed": {"mul": 0.3}},
		"Steel that stays sharp. Auto-choppers get through a crate much faster.",
		{"requires_blueprint": "bp_auto_chopper", "icon": "fixture:auto_chopper"})
	s._upgrade("dispenser_wells", "Deep Dispenser Wells", "machines", [120, 260, 520], {"dispenser_capacity": {"add": 6}},
		"Plate and cup dispensers hold six more dishes, so a long line runs without a refill.",
		{"requires_blueprint": "bp_dish_dispenser", "icon": "fixture:plate_dispenser"})
	s._upgrade("heat_lamps", "Brighter Heat Lamps", "machines", [140, 320, 640], {"pass_hold": {"mul": 0.3}},
		"Stronger lamps over the heated pass. Dishes wait there much longer before they start to melt.",
		{"requires_blueprint": "bp_heated_pass", "icon": "fixture:heated_pass"})
	s._upgrade("assembler_gears", "Assembler Gears", "machines", [300, 700, 1500], {"assembler_speed": {"mul": 0.25}},
		"A quicker arm inside every assembler. Each layer goes on sooner.",
		{"requires_blueprint": "bp_assembler", "icon": "fixture:assembler"})
	s._upgrade("valve_lookahead", "Valve Look-ahead", "machines", [260, 600, 1200], {"valve_slack": {"add": 1}},
		"Order valves send one more portion down the line ahead of the tickets, so the next order never waits for the food.",
		{"requires_blueprint": "bp_order_valve", "icon": "fixture:order_valve"})
	s._upgrade("dining_gears", "Dining Belt Gearbox", "machines", [200, 480, 1000], {"dining_belt_speed": {"mul": 0.2}},
		"A faster drive for belts in the dining room. Dishes reach the right guest sooner.",
		{"requires_blueprint": "bp_dining_belt", "icon": "fixture:dining_belt"})
	s._upgrade("ticket_board", "Wider Ticket Board", "machines", [400, 900, 1800], {"ticket_lookahead": {"add": 1}},
		"Ticket assemblers read one more ticket ahead and gather its food early.",
		{"requires_blueprint": "bp_ticket_assembler", "icon": "fixture:ticket_assembler"})
