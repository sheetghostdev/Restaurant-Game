extends RefCounted
## Seed module: room types, expansions and the places to run a restaurant,
## and the upgrades that soften each place's own problems (see PlaceHazards).
## Run in name order by tools/dev/content_seed.gd; `s` is the seed tool,
## which offers the helpers (_item, _fixture, _recipe, ...).
##
## Prices and gates: a diner makes about $175 on day one and $800 a day by
## day fourteen, so the first step of each kind is a few days' takings and
## the last one a fortnight's goal.


static func run(s) -> void:
	_rooms(s)
	_main_street(s)
	_train(s)
	_station(s)
	_places(s)
	_counters(s)


static func _rooms(s) -> void:
	s._room("dining", "Dining Room", "planks", Color("d2a779"), Color("b98a5e"), Pal.PLASTER, {"customer_area": true, "light_color": Color("ffd9a8")})
	s._room("kitchen", "Kitchen", "tile_checker", Pal.TILE_CREAM, Pal.TILE_SAGE, Color("eef0e8"), {"light_color": Color("fff1dc"), "staff_only": true})
	s._room("storage", "Storage", "concrete", Pal.CONCRETE, Pal.CONCRETE_DARK, Pal.PLASTER_SHADE, {"light_color": Color("ffe9c9"), "has_windows": false, "staff_only": true})
	s._room("loading", "Loading Dock", "loading", Color("b8b4aa"), Color("a8a49a"), Pal.FACADE, {"outdoor": true})
	s._room("cooler", "Walk-in Cooler", "cold_tile", Pal.COLD_TILE, Color("b7d3de"), Color("dfeef3"), {"cold": true, "light_color": Color("d9f0ff"), "has_windows": false, "staff_only": true})
	s._room("patio", "Patio", "patio", Color("cdb79a"), Color("b9a283"), Pal.FACADE, {"outdoor": true, "customer_area": true})
	# The train
	s._room("coach", "Passenger Coach", "carpet", Color("7a2e34"), Color("8e3c42"), Color("efe2c6"), {"light_color": Color("ffd9a8")})
	s._room("dining_car", "Dining Car", "planks", Color("b07a4c"), Color("8e5e38"), Color("f1e4c8"), {"customer_area": true, "light_color": Color("ffd59a")})
	s._room("galley", "Galley", "tile_checker", Color("e6e2d6"), Color("b9c2c4"), Color("eef0e8"), {"light_color": Color("fff1dc"), "staff_only": true})
	s._room("baggage", "Baggage Car", "planks", Color("a88a62"), Color("8f7350"), Color("d8c4a0"), {"light_color": Color("ffe9c9"), "has_windows": false, "staff_only": true})
	s._room("platform", "Station Platform", "none", Color("bdb7ab"), Color("a9a397"), Pal.FACADE, {"outdoor": true, "fenced": true})
	s._room("gangway", "Gangway", "planks", Color("6b5a4a"), Color("5a4a3c"), Color("3a3a3c"), {"light_color": Color("ffd9a8"), "has_windows": false})
	# The space station
	s._room("airlock", "Docking Airlock", "grate", Color("5d6675"), Color("3c434f"), Color("c9d0da"), {"light_color": Color("d9ecff"), "has_windows": false})
	s._room("lounge", "Star Lounge", "carpet", Color("2e3a5c"), Color("3b4a72"), Color("dfe4ee"), {"customer_area": true, "light_color": Color("e8e4ff")})
	s._room("space_galley", "Galley", "deck", Color("d7dce3"), Color("a9b2bf"), Color("eef1f5"), {"light_color": Color("f2f6ff"), "staff_only": true})
	s._room("hydroponics", "Hydroponics Bay", "grate", Color("557a55"), Color("3f5a43"), Color("e3efe0"), {"light_color": Color("e9ffd9"), "has_windows": false, "staff_only": true})
	s._room("cargo", "Cargo Hold", "deck", Color("9aa3ae"), Color("6f7883"), Color("c9cfd6"), {"light_color": Color("e6eeff"), "has_windows": false, "staff_only": true})
	s._room("space_tube", "Docking Tube", "grate", Color("7d8796"), Color("4b5361"), Color("c9d0da"), {"light_color": Color("cfe6ff"), "has_windows": false, "staff_only": true})


## Main Street: the roomy storefront. The kitchen grows back twice and then
## round the corner; the dining room spills onto a patio and a back room.
static func _main_street(s) -> void:
	s._expansion("patio", "Sidewalk Patio", "patio", Rect2i(-5, 2, 5, 7), 300.0,
		[Vector4i(-1, 4, 0, 4)],
		[{"def": "table", "cell": Vector2i(-3, 4), "rot": 0}],
		"Outdoor seating off the dining room. Customers love the sun.",
		{"unlock_day": 2})
	s._expansion("dining_annex", "Dining Annex", "dining", Rect2i(0, -5, 9, 5), 650.0,
		[Vector4i(3, -1, 3, 0), Vector4i(6, -1, 6, 0)],
		[{"def": "table", "cell": Vector2i(2, -3), "rot": 0}, {"def": "table", "cell": Vector2i(6, -3), "rot": 0}],
		"More tables behind the dining room. More guests, longer walks.",
		{"unlock_day": 4, "unlock_stars": 1.5})
	s._expansion("kitchen_extension", "Kitchen Extension", "kitchen", Rect2i(9, -3, 8, 3), 500.0, [], [],
		"Push the kitchen's back wall out three metres: one bigger kitchen with room for more stations and automation.",
		{"grows_room": &"kitchen", "unlock_day": 3, "unlock_stars": 1.0})
	s._expansion("kitchen_extension_2", "Big Kitchen", "kitchen", Rect2i(9, -7, 8, 4), 900.0, [], [],
		"Push it back again for a really big kitchen: a whole production line fits.",
		{"grows_room": &"kitchen", "requires": &"kitchen_extension", "unlock_day": 6, "unlock_stars": 2.0})
	s._expansion("corner_kitchen", "Corner Kitchen", "kitchen", Rect2i(17, 3, 6, 6), 1400.0, [], [],
		"Build out onto the corner lot: the kitchen wraps round the storeroom, wide open, with a window on the street.",
		{"requires": &"kitchen_extension", "unlock_day": 9, "unlock_stars": 2.5})
	s._expansion("walk_in_cooler", "Walk-in Cooler", "cooler", Rect2i(17, -8, 5, 4), 520.0,
		[Vector4i(19, -5, 19, -4)],
		[{"def": "cold_shelf", "cell": Vector2i(17, -8), "rot": 0}, {"def": "cold_shelf", "cell": Vector2i(18, -8), "rot": 0}, {"def": "cold_shelf", "cell": Vector2i(20, -8), "rot": 0}],
		"Everything stored inside stays fresh. No more fridge Tetris.",
		{"unlock_day": 3})
	# Older saves may still hold this one; it is no longer offered.
	s._expansion("dish_room", "Dish Room", "kitchen", Rect2i(9, -4, 7, 4), 380.0,
		[Vector4i(12, -1, 12, 0)],
		[{"def": "sink", "cell": Vector2i(10, -4), "rot": 0}],
		"A back room just for washing up — keeps the line clear.")


## The Dining Car Express: everything is a line. The galley knocks through
## into the baggage car and then grows by coupling galley cars behind the
## engine; the dining side couples dining cars at the back of the train.
static func _train(s) -> void:
	s._expansion("galley_through", "Galley Through-Car", "galley", Rect2i(19, 0, 5, 6), 550.0, [], [],
		"Knock the galley through into the baggage car: one long kitchen car. The shelves and the drop spot stay where they are.",
		{"grows_room": &"kitchen", "unlock_day": 3, "unlock_stars": 1.0})
	s._expansion("galley_car", "Second Galley Car", "galley", Rect2i(24, 0, 6, 6), 900.0, [], [],
		"Couple another galley car behind the engine, open all the way through: six more metres of line.",
		{"requires": &"galley_through", "unlock_day": 6, "unlock_stars": 2.0,
		"layout_patch": {"grow": [["platform", [24, 6, 6, 3]]], "openings": [[26, 5, 26, 6, "train_door"], [27, 5, 27, 6, "train_door"]]}})
	s._expansion("galley_car_2", "Third Galley Car", "galley", Rect2i(30, 0, 6, 6), 1500.0, [], [],
		"A third galley car: a whole production line on rails.",
		{"requires": &"galley_car", "unlock_day": 10, "unlock_stars": 3.0,
		"layout_patch": {"grow": [["platform", [30, 6, 6, 3]]], "openings": [[32, 5, 32, 6, "train_door"], [33, 5, 33, 6, "train_door"]]}})
	s._expansion("dining_car_2", "Second Dining Car", "dining_car", Rect2i(-15, 0, 8, 6), 600.0,
		[Vector4i(-8, 2, -7, 2), Vector4i(-8, 3, -7, 3)],
		[{"def": "table", "cell": Vector2i(-13, 0), "rot": 0}, {"def": "table", "cell": Vector2i(-13, 5), "rot": 0},
		{"def": "table", "cell": Vector2i(-10, 0), "rot": 0}, {"def": "table", "cell": Vector2i(-10, 5), "rot": 0}],
		"Couple a dining car at the back of the train. Passengers from the other cars walk through it to reach you.",
		{"unlock_day": 2, "unlock_stars": 1.0,
		"layout_patch": {"grow": [["platform", [-15, 6, 9, 3]]], "openings": [[-12, 5, -12, 6, "train_door"], [-11, 5, -11, 6, "train_door"]],
			"street": {"spawn_a": [-15, 2], "spawn_b": [-15, 3]}}})
	s._expansion("dining_car_3", "Third Dining Car", "dining_car", Rect2i(-23, 0, 8, 6), 1100.0,
		[Vector4i(-16, 2, -15, 2), Vector4i(-16, 3, -15, 3)],
		[{"def": "table", "cell": Vector2i(-21, 0), "rot": 0}, {"def": "table", "cell": Vector2i(-21, 5), "rot": 0},
		{"def": "table", "cell": Vector2i(-18, 0), "rot": 0}, {"def": "table", "cell": Vector2i(-18, 5), "rot": 0}],
		"One more dining car. The longest walk on the line, and the most seats.",
		{"requires": &"dining_car_2", "unlock_day": 8, "unlock_stars": 2.5,
		"layout_patch": {"grow": [["platform", [-23, 6, 8, 3]]], "openings": [[-20, 5, -20, 6, "train_door"], [-19, 5, -19, 6, "train_door"]],
			"street": {"spawn_a": [-23, 2], "spawn_b": [-23, 3]}}})


## The Orbital Galley: the galley is the hub; modules dock on its free ports.
static func _station(s) -> void:
	s._expansion("galley_module", "North Galley Module", "space_galley", Rect2i(8, -5, 8, 5), 600.0, [], [],
		"Dock a galley module on the hub's north port, open all the way through: room for more stations and automation.",
		{"unlock_day": 3, "unlock_stars": 1.0})
	s._expansion("galley_module_s", "South Galley Module", "space_galley", Rect2i(8, 8, 8, 4), 950.0, [], [],
		"Dock another module on the south port. The hub becomes the middle of one big kitchen.",
		{"requires": &"galley_module", "unlock_day": 6, "unlock_stars": 2.0})
	s._expansion("galley_module_e", "Galley Wing", "space_galley", Rect2i(16, 8, 6, 4), 1500.0, [], [],
		"A wing docked onto the south module, reaching under the cargo bay.",
		{"requires": &"galley_module_s", "unlock_day": 10, "unlock_stars": 3.0})
	s._expansion("observation_deck", "Observation Deck", "lounge", Rect2i(-2, 8, 8, 4), 550.0,
		[Vector4i(0, 7, 0, 8), Vector4i(3, 7, 3, 8)],
		[{"def": "table", "cell": Vector2i(1, 10), "rot": 0}, {"def": "table", "cell": Vector2i(4, 10), "rot": 0}],
		"A lounge module with a view of the planet. More seats, further from the galley.",
		{"unlock_day": 2})
	s._expansion("sky_lounge", "Sky Lounge", "lounge", Rect2i(-2, -4, 8, 4), 900.0,
		[Vector4i(0, -1, 0, 0), Vector4i(4, -1, 4, 0)],
		[{"def": "table", "cell": Vector2i(0, -3), "rot": 0}, {"def": "table", "cell": Vector2i(3, -3), "rot": 0}],
		"A second lounge module on the north side, under the stars.",
		{"unlock_day": 6, "unlock_stars": 2.0})
	s._expansion("hydro_bay", "Hydroponics Bay II", "hydroponics", Rect2i(18, -9, 6, 4), 500.0,
		[Vector4i(20, -6, 20, -5)],
		[{"def": "hydro_planter", "cell": Vector2i(18, -9), "rot": 0}, {"def": "hydro_planter", "cell": Vector2i(19, -9), "rot": 0}, {"def": "hydro_planter", "cell": Vector2i(22, -9), "rot": 0}, {"def": "hydro_planter", "cell": Vector2i(23, -9), "rot": 0}],
		"A second grow bay with four more planters.",
		{"unlock_day": 4})


static func _places(s) -> void:
	s._location("main_street", "Main Street", {"layout_path": "res://data/layouts/main_street.json",
		"expansions": ["patio", "kitchen_extension", "walk_in_cooler", "dining_annex", "kitchen_extension_2", "corner_kitchen"], "theme": "street", "supply_mode": "truck",
		"accent": Color("4f8f8a"), "tagline": "A corner storefront with room to grow.",
		"description": "The classic. Order tomorrow's ingredients from the manager's desk; a truck delivers them every morning. Watch out for traffic and the odd power dip."})
	s._location("express", "Dining Car Express", {"layout_path": "res://data/layouts/train.json",
		"expansions": ["galley_through", "dining_car_2", "galley_car", "dining_car_3", "galley_car_2"], "theme": "train", "supply_mode": "market",
		"stops": ["Central Depot", "Millbrook", "Cedar Falls", "Port Quinn", "Ashdown", "Harlow Junction", "Briar Hill", "Stonebridge", "Lark Valley"],
		"accent": Color("2f5d50"), "tagline": "A restaurant on rails. Shop at every stop.",
		"description": "No delivery truck: buy ingredients from market stalls on the platform at each stop, and get back aboard before the whistle. Long, narrow cars: every metre of aisle counts. Mind the tunnels and the rough track."})
	s._location("orbital", "Orbital Galley", {"layout_path": "res://data/layouts/space.json",
		"expansions": ["galley_module", "observation_deck", "hydro_bay", "galley_module_s", "sky_lounge", "galley_module_e"], "theme": "space", "supply_mode": "grow",
		"accent": Color("3d4f7a"), "tagline": "Feeding hungry travellers in orbit.",
		"description": "Nothing gets delivered up here: grow vegetables in hydroponic planters and print everything else on the food printer (it costs credits). The galley is the hub; modules dock on every side. Gravity hiccups and solar flares included."})


## Each place's own problems can be softened or prevented (PlaceHazards
## reads these stats; 1.0 = the full problem, 0 = none of it), and each place
## has a money-saver of its own (package U1): the train's market pass, the
## station's ink cartridges and grow lights. Prices follow 60_upgrades.gd.
static func _counters(s) -> void:
	s._upgrade("back_alley_route", "Back-alley Route", "supply", [120], {"truck_delay": {"mul": -0.75}},
		"Your driver learns the back streets. Traffic jams hold up deliveries a quarter as long.",
		{"only_theme": "street", "unlock_day": 2, "icon": "model:truck"})
	s._upgrade("backup_generator", "Backup Generator", "building", [180, 380], {"power_dip": {"mul": [0.4, 0.0]}},
		"A generator in the yard. Power dips stop the machines for less time, and not at all once it's upgraded.",
		{"only_theme": "street", "unlock_day": 3, "icon": "fixture:grill"})
	s._upgrade("battery_lamps", "Battery Lamps", "building", [140], {"tunnel_dark": {"mul": -0.7}},
		"Lamps that stay on in tunnels. Hand work hardly slows in the dark.",
		{"only_theme": "train", "unlock_day": 2, "icon": "model:lamp_post"})
	s._upgrade("sprung_bogies", "Sprung Bogies", "building", [160, 340], {"track_rough": {"mul": [0.4, 0.0]}},
		"Softer springs under every car. Rough track rattles tall stacks less, then not at all.",
		{"only_theme": "train", "unlock_day": 3, "icon": "fixture:plate_rack"})
	s._upgrade("mag_floor", "Magnetic Floor Plates", "building", [150, 320], {"gravity_drift": {"mul": [0.35, 0.0]}},
		"Magnets under the deck. Loose things drift less in a gravity hiccup, then stay put.",
		{"only_theme": "space", "unlock_day": 2, "icon": "model:crate"})
	s._upgrade("flare_shield", "Flare Shielding", "building", [170, 360], {"flare_pause": {"mul": [0.4, 0.0]}},
		"Shutters for the planters and the printer. A solar flare stops them for less time, then not at all.",
		{"only_theme": "space", "unlock_day": 3, "icon": "fixture:food_printer"})
	s._upgrade("market_pass", "Market Pass", "supply", [120, 280, 560], {"market_price": {"mul": -0.08}},
		"A stamp card from every stall on the line. Everything you buy on the platform costs a little less.",
		{"only_theme": "train", "unlock_day": 2, "icon": "fixture:market_stall"})
	s._upgrade("ink_cartridges", "Bulk Ink Cartridges", "supply", [110, 260, 520], {"printer_price": {"mul": -0.1}},
		"Big refill cartridges for the food printer. Every portion it prints costs less.",
		{"only_theme": "space", "unlock_day": 2, "icon": "fixture:food_printer"})
	s._upgrade("grow_lights", "Grow Lights", "supply", [100, 240, 480], {"grow_speed": {"mul": 0.25}},
		"Warm lamps over every planter. Crops are ready sooner.",
		{"only_theme": "space", "unlock_day": 2, "icon": "fixture:hydro_planter"})
