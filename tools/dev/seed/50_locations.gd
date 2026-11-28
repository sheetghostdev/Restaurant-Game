extends RefCounted
## Seed module: room types, expansions and the places to run a restaurant.
## Run in name order by tools/dev/content_seed.gd; `s` is the seed tool,
## which offers the helpers (_item, _fixture, _recipe, ...).


static func run(s) -> void:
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

	s._expansion("dining_annex", "Dining Annex", "dining", Rect2i(0, -5, 9, 5), 450.0,
		[Vector4i(3, -1, 3, 0), Vector4i(6, -1, 6, 0)],
		[{"def": "table", "cell": Vector2i(2, -3), "rot": 0}, {"def": "table", "cell": Vector2i(6, -3), "rot": 0}],
		"More tables behind the dining room. More guests, longer walks.")
	s._expansion("dish_room", "Dish Room", "kitchen", Rect2i(9, -4, 7, 4), 380.0,
		[Vector4i(12, -1, 12, 0)],
		[{"def": "sink", "cell": Vector2i(10, -4), "rot": 0}],
		"A back room just for washing up — keeps the line clear.")
	# Bigger kitchens: the kitchen room itself grows (no wall), room for
	# conveyors, grabbers and more stations.
	s._expansion("kitchen_extension", "Kitchen Extension", "kitchen", Rect2i(9, -3, 7, 3), 400.0, [], [],
		"Push the kitchen's back wall out three metres: one bigger kitchen with room for more stations and automation.",
		{"grows_room": &"kitchen"})
	s._expansion("kitchen_extension_2", "Big Kitchen", "kitchen", Rect2i(9, -6, 7, 3), 600.0, [], [],
		"Push it back again for a really big kitchen: a whole production line fits.",
		{"grows_room": &"kitchen", "requires": &"kitchen_extension", "unlock_day": 3})
	s._expansion("galley_through", "Galley Through-Car", "galley", Rect2i(17, 0, 4, 6), 450.0, [], [],
		"Knock the galley through into the baggage car: one long kitchen car. The shelves stay where they are.",
		{"grows_room": &"kitchen"})
	s._expansion("galley_module", "Galley Module", "space_galley", Rect2i(9, -4, 7, 4), 450.0, [], [],
		"Bolt a module onto the galley: one bigger kitchen with room for automation.",
		{"grows_room": &"kitchen"})
	s._expansion("walk_in_cooler", "Walk-in Cooler", "cooler", Rect2i(16, -4, 4, 4), 520.0,
		[Vector4i(17, -1, 17, 0)],
		[{"def": "cold_shelf", "cell": Vector2i(16, -4), "rot": 0}, {"def": "cold_shelf", "cell": Vector2i(17, -4), "rot": 0}, {"def": "cold_shelf", "cell": Vector2i(18, -4), "rot": 0}],
		"Everything stored inside stays fresh. No more fridge Tetris.")
	s._expansion("hydro_bay", "Hydroponics Bay II", "hydroponics", Rect2i(16, -4, 5, 4), 500.0,
		[Vector4i(18, -1, 18, 0)],
		[{"def": "hydro_planter", "cell": Vector2i(16, -4), "rot": 0}, {"def": "hydro_planter", "cell": Vector2i(17, -4), "rot": 0}, {"def": "hydro_planter", "cell": Vector2i(19, -4), "rot": 0}, {"def": "hydro_planter", "cell": Vector2i(20, -4), "rot": 0}],
		"A second grow bay with four more planters.")
	s._expansion("patio", "Sidewalk Patio", "patio", Rect2i(-5, 2, 5, 7), 300.0,
		[Vector4i(-1, 4, 0, 4)],
		[{"def": "table", "cell": Vector2i(-3, 4), "rot": 0}],
		"Outdoor seating off the dining room. Customers love the sun.")

	s._location("main_street", "Main Street", {"layout_path": "res://data/layouts/main_street.json",
		"expansions": ["dining_annex", "kitchen_extension", "kitchen_extension_2", "walk_in_cooler", "patio"], "theme": "street", "supply_mode": "truck",
		"accent": Color("4f8f8a"), "tagline": "A small-town storefront with room to grow.",
		"description": "The classic. Order tomorrow's ingredients from the manager's desk; a truck delivers them every morning."})
	s._location("express", "Dining Car Express", {"layout_path": "res://data/layouts/train.json",
		"expansions": ["galley_through"], "theme": "train", "supply_mode": "market",
		"stops": ["Central Depot", "Millbrook", "Cedar Falls", "Port Quinn", "Ashdown", "Harlow Junction", "Briar Hill", "Stonebridge", "Lark Valley"],
		"accent": Color("2f5d50"), "tagline": "A restaurant on rails. Shop at every stop.",
		"description": "No delivery truck: buy ingredients from market stalls on the platform at each stop, and get back aboard before the whistle. Every stop has different deals."})
	s._location("orbital", "Orbital Galley", {"layout_path": "res://data/layouts/space.json",
		"expansions": ["galley_module", "hydro_bay"], "theme": "space", "supply_mode": "grow",
		"accent": Color("3d4f7a"), "tagline": "Feeding hungry travellers in orbit.",
		"description": "Nothing gets delivered up here: grow vegetables in hydroponic planters and print everything else on the food printer (it costs credits). Alien guests welcome."})
