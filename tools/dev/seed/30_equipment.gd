extends RefCounted
## Seed module: appliances, furniture, storage, decor and automation.
## Run in name order by tools/dev/content_seed.gd; `s` is the seed tool,
## which offers the helpers (_item, _fixture, _recipe, ...).


static func run(s) -> void:
	var A := "res://scenes/appliances/"
	var F := "res://scenes/furniture/"
	var M := "res://scenes/automation/"
	s._fixture("counter", "Counter", F + "counter.tscn", "furniture", 30.0, "A sturdy prep surface. Put anything on it.")
	s._fixture("pass_counter", "Pass Counter", F + "pass_counter.tscn", "furniture", 55.0, "A steel counter with a heat lamp gantry — the classic 'order up' spot.")
	s._fixture("cutting_board", "Cutting Board", A + "cutting_board.tscn", "appliance", 40.0, "Hold USE to chop lettuce, tomatoes and potatoes.")
	s._fixture("mixing_bowl", "Mixing Bowl", A + "mixing_bowl.tscn", "appliance", 90.0, "Put the ingredients in and hold USE to whisk: flour + egg makes a tray of muffin batter.", {"collision_height": 1.0})
	s._fixture("grill", "Flat-top Grill", A + "grill.tscn", "appliance", 140.0, "Cooks patties. Watch the colour — and the smoke.", {"flammable": true, "can_break": true, "powered": true})
	s._fixture("fryer", "Deep Fryer", A + "fryer.tscn", "appliance", 160.0, "Turns cut potatoes into crispy fries. Grease fires happen.", {"flammable": true, "can_break": true, "powered": true})
	s._fixture("coffee_machine", "Coffee Machine", A + "coffee_machine.tscn", "appliance", 120.0, "Brews into clean mugs automatically. Refill the bean hopper.", {"can_break": true, "powered": true})
	s._fixture("oven", "Pizza Oven", A + "oven.tscn", "appliance", 180.0, "Bakes croissants, or a whole pizza on its plate. Watch the crust colour.", {"flammable": true, "can_break": true, "powered": true, "collision_height": 1.3})
	s._fixture("soda_fountain", "Soda Fountain", A + "soda_fountain.tscn", "appliance", 110.0, "Pours iced cola into clean glasses. Load syrup boxes into it.", {"can_break": true, "powered": true})
	s._fixture("beer_tap", "Beer Tap", A + "beer_tap.tscn", "appliance", 140.0, "Pours golden pints into clean glasses. Swap in a fresh keg when it runs dry.", {"can_break": true})
	s._fixture("safety_grill", "Safety Grill", A + "safety_grill.tscn", "appliance", 220.0, "Holds patties at Medium instead of burning them, and never catches fire. A little slower.", {"can_break": true, "powered": true, "unlock_day": 2})
	s._fixture("turbo_grill", "Turbo Grill", A + "turbo_grill.tscn", "appliance", 260.0, "Cooks 60% faster. Burns (and catches fire) just as fast if you look away.", {"flammable": true, "can_break": true, "powered": true, "unlock_day": 3})
	s._fixture("safety_fryer", "Safety Fryer", A + "safety_fryer.tscn", "appliance", 240.0, "Holds food at Crispy instead of burning it, and never catches fire.", {"can_break": true, "powered": true, "unlock_day": 2})
	s._fixture("safety_oven", "Safety Oven", A + "safety_oven.tscn", "appliance", 260.0, "Holds bakes at Golden instead of burning them, and never catches fire.", {"can_break": true, "powered": true, "collision_height": 1.3, "unlock_day": 2})
	s._fixture("rapid_sink", "Rapid Sink", A + "rapid_sink.tscn", "appliance", 160.0, "A pre-rinse sprayer: washes dishes twice as fast as the basic sink.")
	s._fixture("large_bin", "Large Bin", A + "large_bin.tscn", "service", 70.0, "Holds twice as much before somebody has to take the bag out.", {"collision_height": 0.75})
	s._fixture("fridge", "Glass Fridge", A + "fridge.tscn", "storage", 150.0, "Keeps one crate cold. Beef and lettuce spoil without it.", {"can_break": true, "collision_height": 1.9, "powered": true})
	s._fixture("sink", "Sink", A + "sink.tscn", "appliance", 70.0, "Drop dirty dishes in and hold USE to scrub.")
	s._fixture("dishwasher", "Hood Dishwasher", A + "dishwasher.tscn", "appliance", 220.0, "Load up to 10 dishes and press USE. Sometimes breaks down.", {"can_break": true, "collision_height": 1.4, "powered": true})
	s._fixture("trash_bin", "Trash Bin", A + "trash_bin.tscn", "service", 25.0, "Throw away food or scrape plates. Empty it when full.", {"collision_height": 0.75})
	s._fixture("dumpster", "Dumpster", A + "dumpster.tscn", "service", 60.0, "Outdoor bin for trash bags, empty crates and spoiled stock.", {"allowed_outdoors": true, "collision_height": 1.1})
	s._fixture("plate_rack", "Plate Rack", F + "plate_rack.tscn", "service", 45.0, "Holds clean plates. Comes with 4 plates.")
	s._fixture("mug_rack", "Cup Rack", F + "mug_rack.tscn", "service", 35.0, "Holds clean mugs or glasses. Comes with 4.")
	s._fixture("shelf", "Storage Shelf", F + "shelf.tscn", "storage", 35.0, "Holds one crate where everyone can see it.", {"collision_height": 0.78})
	s._fixture("cold_shelf", "Steel Shelf", F + "cold_shelf.tscn", "storage", 45.0, "Wire shelving for walk-in coolers. Anything in a cold room stays fresh.", {"collision_height": 0.78})
	s._fixture("table", "Dining Table", F + "table.tscn", "furniture", 50.0, "Chairs come with it: every free side seats a guest. Push tables together to seat bigger groups.", {"collision_height": 0.72, "allowed_outdoors": true})
	# Old saves had separate chairs; tables bring their own now.
	s._fixture("chair", "Diner Chair", F + "chair.tscn", "furniture", 20.0, "Tables come with chairs now.", {"blocks_movement": false, "allowed_outdoors": true, "purchasable": false})
	s._fixture("terminal", "Manager's Desk", F + "terminal.tscn", "service", 0.0, "Order supplies, equipment and staff.", {"purchasable": false})
	s._fixture("menu_board", "Menu Board", F + "menu_board.tscn", "service", 40.0, "Cross ingredients off the menu when they run out.", {"collision_height": 1.7})
	s._fixture("hydro_planter", "Hydroponic Planter", A + "hydro_planter.tscn", "appliance", 120.0, "Grows vegetables for free, slowly. USE to choose the crop, GRAB to harvest.", {"only_theme": "space", "powered": true, "collision_height": 1.0})
	s._fixture("food_printer", "Food Printer", A + "food_printer.tscn", "appliance", 300.0, "Prints any ingredient, one portion at a time, for credits. USE to choose what it prints.", {"only_theme": "space", "powered": true, "can_break": true, "collision_height": 1.5})
	s._fixture("market_stall", "Market Stall", F + "market_stall.tscn", "service", 0.0, "Sells crates on a station platform.", {"purchasable": false, "movable": false, "allowed_outdoors": true, "collision_height": 1.0})
	s._fixture("open_sign", "Open Sign", F + "open_sign.tscn", "service", 0.0, "Hold USE to open the restaurant.", {"purchasable": false, "collision_height": 1.6})
	s._fixture("register", "Cash Register", F + "register.tscn", "service", 80.0, "Ka-ching. Purely for the vibes (and a spare counter).")
	# Decor: each piece in a dining area has an effect.
	s._fixture("plant_pot", "Potted Plant", F + "plant_pot.tscn", "decor", 25.0, "Calming: guests wait 5% longer for each plant (up to 30%).", {"decor": "patience", "decor_amount": 0.05, "collision_height": 1.0, "allowed_outdoors": true})
	s._fixture("jukebox", "Jukebox", F + "jukebox.tscn", "decor", 180.0, "Lively: guests eat 15% faster, so tables free up sooner (up to 45%).", {"decor": "eat_speed", "decor_amount": 0.15, "collision_height": 1.2, "unlock_day": 2})
	s._fixture("painting", "Wall Art", F + "painting.tscn", "decor", 70.0, "Charming: tips +8% for each piece (up to 40%). Hangs on the wall behind its spot.", {"decor": "tips", "decor_amount": 0.08, "blocks_movement": false, "collision_height": 0.1})
	s._fixture("rug", "Rug", F + "rug.tscn", "decor", 45.0, "Tidy: guests leave 25% fewer crumbs and spills for each rug (up to 75%).", {"decor": "tidy", "decor_amount": 0.25, "blocks_movement": false, "collision_height": 0.05})
	s._fixture("waiting_bench", "Waiting Bench", F + "waiting_bench.tscn", "service", 60.0, "A waiting area: two people in line sit here and lose patience at less than half the speed.", {"collision_height": 0.9, "allowed_outdoors": true})
	s._fixture("sprinkler", "Fire Sprinkler", F + "sprinkler.tscn", "service", 150.0, "Puts out any fire within 3 m by itself (it leaves a puddle).", {"blocks_movement": false, "collision_height": 0.1, "unlock_day": 2})
	s._fixture("extinguisher_station", "Extinguisher Stand", F + "extinguisher_station.tscn", "service", 60.0, "Holds a fire extinguisher, which slowly refills here.", {"collision_height": 1.8})
	s._fixture("mop_station", "Mop Bucket", F + "mop_station.tscn", "service", 30.0, "Home of the mop.", {"collision_height": 0.6})
	s._fixture("conveyor", "Conveyor Belt", M + "conveyor.tscn", "automation", 70.0, "Moves items toward the fixture it faces. Chain them!", {"collision_height": 0.72, "unlock_day": 2, "powered": true})
	s._fixture("grabber", "Grabber Arm", M + "grabber.tscn", "automation", 120.0, "Takes one item from behind and puts it in front. Pulls single ingredients out of crates.", {"collision_height": 0.66, "unlock_day": 2, "can_break": true, "powered": true})
	s._fixture("auto_chopper", "Auto-Chopper", A + "auto_chopper.tscn", "automation", 260.0, "Slowly chops whatever is placed on it, no hands needed.", {"unlock_day": 3, "can_break": true, "powered": true})
