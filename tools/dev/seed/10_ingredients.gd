extends RefCounted
## Seed module: ingredients and the crates, sacks and cartons they come in.
## Run in name order by tools/dev/content_seed.gd; `s` is the seed tool,
## which offers the helpers (_item, _fixture, _recipe, ...).


static func run(s) -> void:
	# Cooking is quick with a generous "perfect" window: the challenge is
	# juggling, not waiting on one patty.
	var grill: CookProfile = s._cook(&"grill", 1.0 / 9.0,
		["Raw", "Rare", "Medium", "Well Done", "Overcooked", "Burnt"],
		[0.3, 0.55, 0.95, 1.2, 1.5, 99.0],
		[0.0, 0.7, 1.0, 0.85, 0.4, 0.0],
		[Color("e37b7e"), Color("c46a5a"), Color("8a5236"), Color("6e4128"), Color("4a2d1e"), Color("2b211d")],
		2, 1.2, 2.0)
	var fryer: CookProfile = s._cook(&"fryer", 1.0 / 8.0,
		["Raw", "Soggy", "Crispy", "Overdone", "Burnt"],
		[0.35, 0.6, 1.05, 1.35, 99.0],
		[0.0, 0.55, 1.0, 0.45, 0.0],
		[Color("f6efd8"), Color("f0d9a0"), Color("f2c14e"), Color("c98a35"), Color("5a3a20")],
		2, 1.05, 1.9)
	var brew: CookProfile = s._cook(&"brew", 1.0 / 4.0,
		["Weak", "Just Right", "Strong", "Overflowing"],
		[0.5, 1.1, 1.5, 99.0],
		[0.5, 1.0, 0.85, 0.0],
		[Color("b07a4a"), Color("5a3622"), Color("3a2016"), Color("1c120c")],
		1, 99.0, 1.9)
	s._item("patty", "Beef Patty", "food", "patty", Pal.PATTY_RAW, ["grillable", "plateable", "meat"],
		{"cook_profile": grill, "unit_cost": 1.5, "perishable": true, "spoil_seconds": 260.0, "plate_layer": 1,
		"plating": {"burger": {"yaw": 0.3, "height": 0.05, "order": 1}},
		"description": "Grill until medium. Keep the crate in the fridge."})
	s._item("bun", "Burger Bun", "food", "bun", Pal.BUN, ["plateable", "bread"],
		{"unit_cost": 0.5, "description": "The foundation of every burger.", "plate_style": &"burger", "plate_rank": 30,
		"plating": {"burger": {"model": "bun_bottom", "height": 0.045, "cap": "bun_top", "order": 0}}})
	s._item("lettuce", "Lettuce", "food", "lettuce_head", Pal.LETTUCE, ["choppable", "veg"],
		{"chop_into": &"lettuce_chopped", "chop_work": 1.3, "unit_cost": 0.75, "perishable": true, "spoil_seconds": 420.0, "grow_seconds": 26.0,
		"description": "Chop it on a cutting board. Wilts if left out of the fridge."})
	s._item("lettuce_chopped", "Chopped Lettuce", "food", "lettuce_chopped", Pal.LETTUCE, ["plateable", "prepared", "veg"],
		{"unit_cost": 0.75, "perishable": true, "spoil_seconds": 360.0, "plate_layer": 2, "plate_style": &"salad", "plate_rank": 10,
		"plating": {"burger": {"pos": Vector3(0, -0.01, 0), "scale": Vector3(1.25, 0.5, 1.25), "height": 0.025, "order": 3},
			"salad": {"scale": 1.35, "height": 0.04, "order": 0},
			"sandwich": {"pos": Vector3(0, -0.006, 0), "scale": Vector3(0.95, 0.45, 0.95), "height": 0.02, "order": 0}}})
	s._item("tomato", "Tomato", "food", "tomato", Pal.TOMATO, ["choppable", "veg"],
		{"chop_into": &"tomato_sliced", "chop_work": 1.1, "unit_cost": 0.75, "perishable": true, "spoil_seconds": 900.0, "grow_seconds": 24.0,
		"description": "Slice it for burgers and salads."})
	s._item("tomato_sliced", "Tomato Slices", "food", "tomato_sliced", Pal.TOMATO, ["plateable", "prepared", "veg"],
		{"unit_cost": 0.75, "perishable": true, "spoil_seconds": 600.0, "plate_layer": 3, "plate_style": &"salad", "plate_rank": 10,
		"plating": {"burger": {"yaw": 0.5, "scale": 1.1, "height": 0.03, "order": 4},
			"salad": {"pos": Vector3(0.02, 0, 0), "yaw": 0.8, "order": 1},
			"sandwich": {"yaw": 0.4, "scale": 0.8, "height": 0.024, "order": 0}}})
	s._item("potato", "Potato", "food", "potato", Pal.POTATO, ["choppable", "veg"],
		{"chop_into": &"fries", "chop_work": 1.3, "unit_cost": 0.5, "grow_seconds": 22.0, "description": "Cut into fries, then fry until crispy."})
	s._item("fries", "Fries", "food", "potato_cut", Pal.FRIES, ["fryable", "plateable", "prepared"],
		{"cook_profile": fryer, "unit_cost": 0.5, "plate_style": &"fries", "plate_rank": 20,
		"plating": {"fries": {"model": "potato_cut", "base": "fry_boat", "pos": Vector3(0, 0.015, 0), "yaw": 0.2, "scale": 1.1}}})
	s._item("coffee_beans", "Coffee Beans", "food", "coffee_beans", Pal.BEANS, ["beans"],
		{"unit_cost": 0.8, "grow_seconds": 70.0, "description": "Pour into the coffee machine's hopper (10 cups per bag)."})
	s._item("coffee", "Coffee", "food", "coffee_fill", Pal.COFFEE, ["drink"],
		{"cook_profile": brew, "unit_cost": 0.8, "made_from": &"coffee_beans", "mug_fill": &"coffee_fill", "mug_rank": 20, "mug_tint": true})
	# Coffee shop
	var pastry: CookProfile = s._cook(&"oven", 1.0 / 8.0,
		["Raw", "Golden", "Dark", "Burnt"],
		[0.5, 1.0, 1.3, 99.0],
		[0.1, 1.0, 0.55, 0.0],
		[Color("ffffff"), Color("e4a048"), Color("b06a30"), Color("4a3428")],
		1, 1.2, 2.0)
	s._item("milk", "Milk", "food", "milk", Color("f7f5ef"), ["plateable", "dairy"],
		{"unit_cost": 0.4, "perishable": true, "spoil_seconds": 420.0, "mug_fill": &"milk_fill", "mug_rank": 10,
		"description": "Pour into a clean mug, then add coffee for a latte. Keep it in the fridge."})
	s._item("croissant", "Croissant", "food", "croissant", Color("e0a050"), ["ovenable", "plateable", "bread"],
		{"cook_profile": pastry, "unit_cost": 0.6, "description": "Bake in the oven until golden."})
	# Muffins are baked by the trayful: flour + egg in the mixing bowl, whisk,
	# bake the tray, then take them out one at a time.
	var muffin_bake: CookProfile = s._cook(&"oven", 1.0 / 9.0,
		["Batter", "Golden", "Dark", "Burnt"],
		[0.5, 1.05, 1.35, 99.0],
		[0.0, 1.0, 0.55, 0.0],
		[Color("ffffff"), Color("d99a55"), Color("a0602c"), Color("4a3020")],
		1, 1.2, 2.0)
	s._item("flour", "Flour", "food", "flour_bag", Color("f4efe3"), ["baking"],
		{"unit_cost": 0.3, "description": "Goes in the mixing bowl with an egg to make muffin batter."})
	s._item("egg", "Egg", "food", "egg", Color("efdcc0"), ["baking", "dairy"],
		{"unit_cost": 0.25, "perishable": true, "spoil_seconds": 600.0,
		"description": "Goes in the mixing bowl with flour. Keep them in the fridge."})
	s._item("muffin_tray", "Muffin Tray", "food", "muffin_top", Color("d99a55"), ["ovenable", "batch"],
		{"cook_profile": muffin_bake, "unit_cost": 0.55, "mixed_from": [&"flour", &"egg"], "mix_work": 2.5,
		"portions": 4, "portion_item": &"muffin", "base_model": &"muffin_tin",
		"description": "Four muffins' worth of batter. Bake it until golden, then USE it to take muffins out."})
	s._item("muffin", "Muffin", "food", "muffin", Color("b07440"), ["plateable", "bread"],
		{"cook_profile": muffin_bake, "unit_cost": 0.15, "description": "Take one from a baked muffin tray."})
	s._item("jam", "Jam", "food", "jam", Color("b3263a"), ["plateable"],
		{"unit_cost": 0.2, "plate_layer": 2, "description": "A little pot of jam for croissants."})
	# Pizza parlor
	var bake: CookProfile = s._cook(&"oven", 1.0 / 11.0,
		["Raw", "Golden", "Well Done", "Burnt"],
		[0.5, 1.0, 1.3, 99.0],
		[0.1, 1.0, 0.6, 0.0],
		[Color("ffffff"), Color("f2c47a"), Color("c08048"), Color("4a3020")],
		1, 1.25, 1.9)
	s._item("dough", "Pizza Dough", "food", "dough", Color("f6efd8"), ["plateable", "bread"],
		{"cook_profile": bake, "unit_cost": 0.6, "plate_style": &"pizza", "plate_rank": 50,
		"plating": {"pizza": {"model": "pizza_base", "height": 0.022, "order": 0}},
		"description": "Put it on a plate, add sauce and cheese, then bake the whole plate in the oven."})
	s._item("sauce", "Tomato Sauce", "food", "sauce", Color("c8302a"), ["plateable"],
		{"unit_cost": 0.4, "plate_layer": 1, "description": "Spread on pizza dough.",
		"plating": {"pizza": {"model": "pizza_sauce", "tint": "dough", "height": 0.006, "order": 1},
			"pasta": {"model": "pasta_sauce", "height": 0.012, "order": 1}}})   # hook: C2 (spaghetti)
	s._item("cheese", "Cheese", "food", "cheese", Color("f2c94c"), ["plateable", "dairy"],
		{"unit_cost": 0.6, "plate_layer": 2, "perishable": true, "spoil_seconds": 540.0,
		"plating": {"burger": {"height": 0.016, "order": 2}, "pizza": {"model": "pizza_cheese", "tint": "dough", "height": 0.006, "order": 2},
			"sandwich": {"scale": 0.75, "height": 0.012, "order": 0},
			"pasta": {"model": "cheese_sprinkle", "height": 0.01, "order": 2}},   # hook: C2 (spaghetti)
		"description": "Goes on every pizza. Keep it in the fridge."})
	s._item("pepperoni", "Pepperoni", "food", "pepperoni", Color("c0453a"), ["plateable", "meat"],
		{"unit_cost": 0.5, "plate_layer": 3, "description": "A pizza topping.",
		"plating": {"pizza": {"model": "pizza_pepperoni", "tint": "dough", "order": 3}}})
	s._item("mushroom", "Mushroom", "food", "mushroom", Color("d8c8a8"), ["choppable", "veg"],
		{"chop_into": &"mushroom_sliced", "chop_work": 1.0, "unit_cost": 0.4, "grow_seconds": 20.0, "description": "Slice it for pizza."})
	s._item("mushroom_sliced", "Sliced Mushrooms", "food", "mushroom_sliced", Color("d8c8a8"), ["plateable", "prepared", "veg"],
		{"unit_cost": 0.4, "plate_layer": 3, "plating": {"pizza": {"model": "pizza_mushrooms", "tint": "dough", "yaw": 0.4, "order": 4}}})
	# Drinks poured by machines
	var pour: CookProfile = s._cook(&"pour", 1.0 / 3.0,
		["Pouring", "Full", "Foamy", "Overflowing"],
		[0.45, 1.2, 1.55, 99.0],
		[0.5, 1.0, 0.8, 0.0],
		[Color("ffffff"), Color("ffffff"), Color("ffffff"), Color("ffffff")],
		1, 99.0, 1.6)
	s._item("soda", "Soda", "food", "soda_fill", Color("7a3a2a"), ["drink"],
		{"cook_profile": pour, "unit_cost": 0.4, "made_from": &"soda_syrup", "vessel": &"soda_glass", "vessel_levels": true, "mug_rank": 40, "mug_fill": &"soda_fill"})
	s._item("beer", "Beer", "food", "beer_fill", Color("e8b04a"), ["drink"],
		{"cook_profile": pour, "unit_cost": 1.2, "made_from": &"keg", "vessel": &"beer_pint", "vessel_levels": true, "mug_rank": 40, "mug_fill": &"beer_fill"})
	s._item("soda_syrup", "Soda Syrup", "food", "soda_syrup", Color("8a3a2a"), ["refill"],
		{"unit_cost": 5.0, "description": "Load into the soda fountain (12 drinks per box)."})
	s._item("keg", "Beer Keg", "food", "keg", Color("b8bcc4"), ["refill"],
		{"unit_cost": 13.0, "description": "Load into the beer tap (16 pints per keg)."})
	# Bar food
	var wing: CookProfile = s._cook(&"fryer", 1.0 / 9.0,
		["Raw", "Cooking", "Crispy", "Overdone", "Burnt"],
		[0.35, 0.6, 1.05, 1.35, 99.0],
		[0.0, 0.5, 1.0, 0.45, 0.0],
		[Color("f2c8b8"), Color("e0a070"), Color("d06a32"), Color("8a4020"), Color("3a2418")],
		2, 1.0, 1.8)
	s._item("wings", "Chicken Wings", "food", "wings", Color("d06a32"), ["fryable", "plateable", "meat"],
		{"cook_profile": wing, "unit_cost": 1.4, "perishable": true, "spoil_seconds": 300.0, "plate_style": &"wings", "plate_rank": 40,
		"plating": {"wings": {"pos": Vector3(-0.03, 0, 0)}},
		"description": "Fry until crispy. Keep the crate in the fridge."})
	s._item("dip", "Dip", "food", "dip", Color("f0ece4"), ["plateable"],
		{"unit_cost": 0.3, "plate_layer": 2, "description": "A pot of dip on the side of the wings.",
		"plating": {"wings": {"pos": Vector3(0.12, 0, 0.06)}, "corndog": {"pos": Vector3(0.13, 0, 0.07)}}})   # hook: C2 (corn dog dip)
	s._item("dishware", "Plate", "dish", "plate", Pal.PLATE, ["dish"], {})
	s._item("crate", "Crate", "crate", "crate", Pal.CRATE, ["crate"],
		{"heavy": true, "blocks_when_dropped": true})
	s._item("package", "Boxed Equipment", "package", "flatpack", Pal.CARDBOARD, ["package"],
		{"heavy": true, "blocks_when_dropped": true})
	s._item("extinguisher", "Fire Extinguisher", "tool", "extinguisher", Pal.FIRE_RED, ["extinguisher", "tool"],
		{"description": "Hold USE to spray at a fire."})
	s._item("mop", "Mop", "tool", "mop", Color("e8e2d0"), ["mop", "tool"],
		{"description": "Hold USE to clean spills and crumbs."})
	s._item("trash_bag", "Trash Bag", "trash", "trash_bag", Color("39403f"), ["trash"],
		{"heavy": true, "blocks_when_dropped": true})

	s._supply("supply_beef", "Beef Patties", "patty", 12, 18.0, "crate_cold", true, 1, "A chilled tub of 12 patties.")
	s._supply("supply_buns", "Burger Buns", "bun", 12, 6.0, "carton", false, 1, "A carton of 12 soft buns.")
	s._supply("supply_potatoes", "Potatoes", "potato", 10, 5.0, "sack", false, 1, "A sack of 10 potatoes.")
	s._supply("supply_lettuce", "Lettuce", "lettuce", 8, 6.0, "crate_cold", true, 1, "8 heads of crisp lettuce. Keep cold.")
	s._supply("supply_tomatoes", "Tomatoes", "tomato", 8, 6.0, "crate", false, 1, "8 ripe tomatoes.")
	s._supply("supply_coffee", "Coffee Beans", "coffee_beans", 4, 8.0, "carton", false, 1, "4 bags of beans (10 cups each).")
	s._supply("supply_milk", "Milk", "milk", 6, 6.0, "crate_cold", true, 0, "6 cartons of milk. Keep cold.")
	s._supply("supply_croissants", "Raw Croissants", "croissant", 10, 7.0, "carton", false, 0, "10 raw croissants: bake them in the oven until golden.")
	s._supply("supply_flour", "Flour", "flour", 6, 5.0, "carton", false, 0, "6 bags of flour (one tray of muffins each).")
	s._supply("supply_eggs", "Eggs", "egg", 12, 5.0, "crate_cold", true, 0, "A dozen eggs. Keep cold.")
	s._supply("supply_jam", "Jam", "jam", 12, 4.0, "carton", false, 0, "12 little pots of jam.")
	s._supply("supply_dough", "Pizza Dough", "dough", 10, 6.0, "crate", false, 0, "10 balls of pizza dough.")
	s._supply("supply_sauce", "Tomato Sauce", "sauce", 10, 5.0, "carton", false, 0, "10 jars of tomato sauce.")
	s._supply("supply_cheese", "Cheese", "cheese", 10, 8.0, "crate_cold", true, 0, "10 portions of cheese. Keep cold.")
	s._supply("supply_pepperoni", "Pepperoni", "pepperoni", 10, 7.0, "carton", false, 0, "10 portions of pepperoni.")
	s._supply("supply_mushrooms", "Mushrooms", "mushroom", 8, 5.0, "crate", false, 0, "8 mushrooms.")
	s._supply("supply_syrup", "Soda Syrup", "soda_syrup", 2, 10.0, "carton", false, 0, "2 syrup boxes (12 sodas each).")
	s._supply("supply_kegs", "Beer Kegs", "keg", 2, 26.0, "crate", false, 0, "2 kegs (16 pints each).")
	s._supply("supply_wings", "Chicken Wings", "wings", 10, 14.0, "crate_cold", true, 0, "10 portions of wings. Keep cold.")
	s._supply("supply_dip", "Dip", "dip", 12, 4.0, "carton", false, 0, "12 pots of dip.")
	_cookbook_items(s)
	_menu2_items(s)


## Ingredients for the dishes restaurants learn from their cookbook (see
## docs/dev/MENUS.md and 20_recipes.gd).
static func _cookbook_items(s) -> void:
	var white := Color("ffffff")
	# A pot heats by itself: simmering is just right, then it boils over.
	var simmer: CookProfile = s._cook(&"simmer", 1.0 / 9.0,
		["Cold", "Warming", "Simmering", "Boiling", "Boiled Over"],
		[0.2, 0.5, 1.3, 1.6, 99.0],
		[0.0, 0.3, 1.0, 0.6, 0.0],
		[white, white, white, Color("f2e2d6"), Color("8a6a58")],
		2, 99.0, 1.6)
	var pan: CookProfile = s._cook(&"simmer", 1.0 / 7.0,
		["Cold", "Warming", "Steaming", "Boiling", "Boiled Over"],
		[0.2, 0.5, 1.25, 1.55, 99.0],
		[0.0, 0.3, 1.0, 0.6, 0.0],
		[white, white, white, Color("f2e2d6"), Color("8a6a58")],
		2, 99.0, 1.55)
	var toast: CookProfile = s._cook(&"toast", 1.0 / 6.0,
		["Bread", "Pale", "Golden", "Dark", "Burnt"],
		[0.3, 0.6, 1.05, 1.4, 99.0],
		[0.0, 0.5, 1.0, 0.5, 0.0],
		[white, Color("f8ead0"), Color("e0a858"), Color("9a5a2a"), Color("3a2618")],
		2, 1.2, 99.0)
	var waffle: CookProfile = s._cook(&"waffle", 1.0 / 7.0,
		["Batter", "Flip it!", "Cooking", "Golden", "Dark", "Burnt"],
		[0.4, 0.55, 0.9, 1.25, 1.55, 99.0],
		[0.0, 0.3, 0.4, 1.0, 0.5, 0.0],
		[Color("fff6e0"), Color("f8e6b8"), Color("f0cc88"), Color("dca048"), Color("9a5a2a"), Color("3a2618")],
		3, 1.3, 99.0)
	var pie_bake: CookProfile = s._cook(&"oven", 1.0 / 12.0,
		["Raw", "Golden", "Dark", "Burnt"],
		[0.5, 1.0, 1.3, 99.0],
		[0.1, 1.0, 0.55, 0.0],
		[white, Color("eab468"), Color("b06a30"), Color("4a3428")],
		1, 1.2, 2.0)
	var cake_bake: CookProfile = s._cook(&"oven", 1.0 / 12.0,
		["Raw", "Set", "Browned", "Burnt"],
		[0.5, 1.0, 1.3, 99.0],
		[0.1, 1.0, 0.5, 0.0],
		[white, Color("fff4dc"), Color("d8a870"), Color("5a3a28")],
		1, 1.2, 2.0)
	# --- Diner: tomato soup, club sandwich, waffles, sundae, apple pie, milkshake
	s._item("soup_pot", "Pot of Tomato Soup", "food", "soup_surface", Color("d24a30"), ["soup", "batch"],
		{"cook_profile": simmer, "portions": 4, "portion_item": &"tomato_soup", "portion_style": "level",
		"made_of": [&"tomato", &"tomato", &"milk"], "made_at": &"pot", "unit_cost": 2.0,
		"description": "Four bowls of soup. Stir it while it simmers so it doesn't boil over."})
	s._item("tomato_soup", "Tomato Soup", "food", "soup_in_bowl", Color("d24a30"), ["plateable", "prepared"],
		{"cook_profile": simmer, "unit_cost": 0.5, "plate_style": &"bowl", "plate_rank": 20,
		"plating": {"bowl": {"base": "soup_bowl"}}})
	s._item("bread", "Bread Slice", "food", "bread_slice", Color("f0d8a8"), ["toastable", "plateable", "bread"],
		{"cook_profile": toast, "unit_cost": 0.2, "plate_style": &"sandwich", "plate_rank": 30,
		"plating": {"sandwich": {"height": 0.028, "order": 0}},
		"description": "Toast it, then build a club sandwich on a plate: toast, cheese, tomato, lettuce, toast."})
	s._item("waffle_batter", "Waffle Batter", "food", "waffle_batter", Color("f3dca0"), ["batter"],
		{"becomes": &"waffle", "unit_cost": 0.4, "perishable": true, "spoil_seconds": 480.0,
		"description": "Pour it into the waffle iron. Keep it cold."})
	s._item("waffle", "Waffle", "food", "waffle", Color("e0a24a"), ["plateable"],
		{"cook_profile": waffle, "made_from": &"waffle_batter", "unit_cost": 0.4, "plate_style": &"waffle", "plate_rank": 25,
		"plating": {"waffle": {"height": 0.03, "order": 0}}})
	s._item("maple_syrup", "Maple Syrup", "food", "maple_syrup", Color("b8742a"), ["plateable"],
		{"unit_cost": 0.2, "plating": {"waffle": {"model": "syrup_pour", "order": 1}},
		"description": "Poured over a waffle, if the guest wants it."})
	s._item("ice_cream_tub", "Ice Cream Tub", "food", "ice_cream_tub_fill", Color("f6e7c8"), ["tub", "batch"],
		{"base_model": &"ice_cream_tub", "portions": 8, "portion_item": &"ice_cream", "portion_style": "level", "portion_work": 0.7,
		"perishable": true, "spoil_seconds": 90.0, "unit_cost": 4.0,
		"description": "Eight scoops. Load it into the ice cream freezer: out of the cold it goes soft."})
	s._item("ice_cream", "Ice Cream", "food", "ice_cream", Color("f6e7c8"), ["plateable", "frozen"],
		{"made_from": &"ice_cream_tub", "melt_seconds": 45.0, "perishable": true, "spoil_seconds": 45.0, "unit_cost": 0.5,
		"plate_style": &"sundae", "plate_rank": 12, "mug_fill": &"ice_cream_mug", "mug_rank": 5,
		"plating": {"sundae": {"base": "sundae_bowl", "pos": Vector3(0, 0.045, 0), "height": 0.14, "order": 0},
			"pie": {"pos": Vector3(0.1, 0, 0.06), "scale": 0.75, "order": 1},
			"waffle": {"pos": Vector3(0.02, 0, 0.0), "scale": 0.7, "order": 2}},
		"description": "Melts in under a minute out of the freezer: serve it fast."})
	s._item("fudge", "Fudge Sauce", "food", "fudge", Color("5a3020"), ["plateable"],
		{"unit_cost": 0.25, "plating": {"sundae": {"model": "fudge_drizzle", "order": 1}},
		"description": "Poured over a scoop of ice cream for a sundae."})
	s._item("apple", "Apple", "food", "apple", Color("d8433a"), ["choppable", "fruit"],
		{"chop_into": &"apple_sliced", "chop_work": 1.1, "unit_cost": 0.35, "grow_seconds": 30.0,
		"description": "Slice it on a cutting board for pie filling."})
	s._item("apple_sliced", "Sliced Apple", "food", "apple_sliced", Color("f2e2b0"), ["prepared", "fruit"],
		{"unit_cost": 0.35, "description": "Pie filling: two of these fill a pie shell."})
	s._item("pie_shell", "Pie Shell", "food", "pie_shell", Color("f3dfb0"), ["pastry"],
		{"fill_with": [&"apple_sliced", &"apple_sliced"], "fill_into": &"apple_pie", "unit_cost": 1.0,
		"description": "A pastry case in its tin. Fill it with two portions of sliced apple, then bake it whole."})
	s._item("apple_pie", "Apple Pie", "food", "apple_pie", Color("d99a55"), ["ovenable", "batch", "cuttable"],
		{"cook_profile": pie_bake, "base_model": &"pie_tin", "portions": 6, "portion_item": &"pie_slice", "portion_style": "cake",
		"cut_work": 1.6, "cut_model": &"apple_pie_cut", "made_of": [&"pie_shell", &"apple_sliced", &"apple_sliced"], "unit_cost": 1.7,
		"description": "Bake it whole until golden, then cut it into six slices on a slicing stand."})
	s._item("pie_slice", "Slice of Apple Pie", "food", "pie_slice", Color("d99a55"), ["plateable", "prepared"],
		{"cook_profile": pie_bake, "unit_cost": 0.3, "plate_style": &"pie", "plate_rank": 25,
		"plating": {"pie": {"pos": Vector3(-0.03, 0, -0.01), "order": 0}}})
	s._item("shake_jug", "Jug of Milkshake", "food", "shake_fill", Color("f4c6d0"), ["batch"],
		{"portions": 2, "portion_item": &"milkshake", "portion_style": "level", "made_of": [&"ice_cream", &"milk"],
		"made_at": &"blender", "made_work": 2.4, "unit_cost": 0.9})
	s._item("milkshake", "Milkshake", "food", "milkshake", Color("f4c6d0"), ["plateable"],
		{"vessel": &"shake_glass", "mug_rank": 30, "unit_cost": 0.45})
	# --- Coffee shop: hot chocolate, smoothie, bagel, parfait, cheesecake, affogato
	s._item("cocoa", "Cocoa Powder", "food", "cocoa_tin", Color("6a3a24"), ["baking"],
		{"unit_cost": 0.25, "description": "Goes in the milk pan with milk for hot chocolate."})
	s._item("cocoa_pan", "Pan of Hot Chocolate", "food", "cocoa_surface", Color("6a3a24"), ["soup", "batch"],
		{"cook_profile": pan, "portions": 2, "portion_item": &"hot_chocolate", "portion_style": "level",
		"made_of": [&"milk", &"cocoa"], "made_at": &"pan", "unit_cost": 0.65,
		"description": "Two mugs' worth. Stir it when it starts to bubble."})
	s._item("hot_chocolate", "Hot Chocolate", "food", "cocoa_surface", Color("6a3a24"), ["plateable"],
		{"cook_profile": pan, "mug_fill": &"cocoa_fill", "mug_rank": 25, "unit_cost": 0.35})
	s._item("banana", "Banana", "food", "banana", Color("f2d04a"), ["fruit"],
		{"unit_cost": 0.25, "grow_seconds": 40.0, "description": "Goes in the blender for smoothies."})
	s._item("berries", "Berries", "food", "berries", Color("7a3a8a"), ["plateable", "fruit"],
		{"unit_cost": 0.45, "perishable": true, "spoil_seconds": 480.0,
		"plating": {"glass": {"model": "berry_layer", "height": 0.028}, "cake": {"model": "berry_topping", "pos": Vector3(-0.03, 0, -0.01), "order": 1}},
		"description": "For smoothies, parfaits and on top of cheesecake. Keep cold."})
	s._item("yogurt", "Yogurt", "food", "yogurt_pot", Color("f7f3ea"), ["plateable", "dairy"],
		{"unit_cost": 0.35, "perishable": true, "spoil_seconds": 480.0, "vessel": &"parfait_glass", "mug_rank": 20,
		"plating": {"glass": {"model": "yogurt_layer", "height": 0.034}},
		"description": "The bottom layer of a parfait, and the creamy part of a smoothie. Keep cold."})
	s._item("granola", "Granola", "food", "granola_bag", Color("c8964a"), ["plateable"],
		{"unit_cost": 0.25, "plating": {"glass": {"model": "granola_layer", "height": 0.022}},
		"description": "The crunchy top of a parfait."})
	s._item("smoothie_jug", "Jug of Smoothie", "food", "smoothie_fill", Color("c8507a"), ["batch"],
		{"portions": 2, "portion_item": &"smoothie", "portion_style": "level", "made_of": [&"banana", &"berries", &"yogurt"],
		"made_at": &"blender", "made_work": 2.6, "unit_cost": 1.05})
	s._item("smoothie", "Berry Smoothie", "food", "smoothie", Color("c8507a"), ["plateable"],
		{"vessel": &"smoothie_glass", "mug_rank": 30, "unit_cost": 0.5})
	s._item("bagel", "Bagel", "food", "bagel", Color("e0b070"), ["toastable", "plateable", "bread"],
		{"cook_profile": toast, "unit_cost": 0.3, "plate_style": &"bagel", "plate_rank": 20,
		"plating": {"bagel": {"order": 0, "height": 0.052}},
		"description": "Toast it, then add cream cheese on a plate."})
	s._item("cream_cheese", "Cream Cheese", "food", "cream_cheese", Color("f6f1e4"), ["plateable", "dairy"],
		{"unit_cost": 0.3, "perishable": true, "spoil_seconds": 540.0, "plating": {"bagel": {"model": "cream_cheese_smear", "order": 1}},
		"description": "On bagels, and whisked into cheesecake. Keep cold."})
	s._item("biscuits", "Biscuits", "food", "biscuits", Color("d8a060"), ["baking"],
		{"unit_cost": 0.3, "description": "Crushed for a cheesecake base: biscuits + cream cheese + egg in the mixing bowl."})
	s._item("cheesecake", "Cheesecake", "food", "cheesecake", Color("fff0d0"), ["ovenable", "batch", "cuttable"],
		{"cook_profile": cake_bake, "base_model": &"cake_tin", "mixed_from": [&"biscuits", &"cream_cheese", &"egg"], "mix_work": 2.5,
		"portions": 6, "portion_item": &"cheesecake_slice", "portion_style": "cake", "cut_work": 1.6, "cut_model": &"cheesecake_cut",
		"unit_cost": 0.85, "description": "Whisk it, bake it until set, then cut it into six slices on a slicing stand."})
	s._item("cheesecake_slice", "Slice of Cheesecake", "food", "cheesecake_slice", Color("fff0d0"), ["plateable", "prepared"],
		{"cook_profile": cake_bake, "unit_cost": 0.15, "plate_style": &"cake", "plate_rank": 25,
		"plating": {"cake": {"pos": Vector3(-0.03, 0, -0.01), "height": 0.055, "order": 0}}})
	s._supply("supply_apples", "Apples", "apple", 8, 4.0, "crate", false, 0, "8 crisp apples.")
	s._supply("supply_pie_shells", "Pie Shells", "pie_shell", 4, 5.0, "carton", false, 0, "4 pastry shells in their tins (six slices each).")
	s._supply("supply_ice_cream", "Ice Cream", "ice_cream_tub", 2, 9.0, "crate_cold", true, 0, "2 tubs of ice cream (8 scoops each). Keep frozen.")
	s._supply("supply_fudge", "Fudge Sauce", "fudge", 12, 4.0, "carton", false, 0, "12 little jugs of fudge sauce.")
	s._supply("supply_bread", "Sliced Bread", "bread", 16, 3.5, "carton", false, 0, "16 slices of bread.")
	s._supply("supply_waffle_batter", "Waffle Batter", "waffle_batter", 8, 4.5, "crate_cold", true, 0, "8 cups of waffle batter. Keep cold.")
	s._supply("supply_maple", "Maple Syrup", "maple_syrup", 12, 4.0, "carton", false, 0, "12 little jugs of maple syrup.")
	s._supply("supply_cocoa", "Cocoa Powder", "cocoa", 10, 3.5, "carton", false, 0, "10 scoops of cocoa.")
	s._supply("supply_bananas", "Bananas", "banana", 8, 3.0, "crate", false, 0, "8 ripe bananas.")
	s._supply("supply_berries", "Berries", "berries", 10, 6.0, "crate_cold", true, 0, "10 punnets of berries. Keep cold.")
	s._supply("supply_yogurt", "Yogurt", "yogurt", 10, 5.0, "crate_cold", true, 0, "10 pots of yogurt. Keep cold.")
	s._supply("supply_granola", "Granola", "granola", 10, 3.5, "carton", false, 0, "10 scoops of granola.")
	s._supply("supply_bagels", "Bagels", "bagel", 10, 4.0, "carton", false, 0, "10 bagels.")
	s._supply("supply_cream_cheese", "Cream Cheese", "cream_cheese", 10, 5.0, "crate_cold", true, 0, "10 tubs of cream cheese. Keep cold.")
	s._supply("supply_biscuits", "Biscuits", "biscuits", 6, 3.0, "carton", false, 0, "6 packs of biscuits (one cheesecake each).")


## Ingredients for the Pizza Parlor and Bar & Grill cookbooks (package C2,
## docs/dev/MENUS.md, "Pizza Parlor and Bar"): pasta, calzones, tiramisu,
## cocktails, nachos, batter-fried food and brownies.
static func _menu2_items(s) -> void:
	var white := Color("ffffff")
	# --- Cook profiles ---------------------------------------------------------
	var toast: CookProfile = s._cook(&"toast", 1.0 / 6.0,
		["Bread", "Pale", "Golden", "Dark", "Burnt"],
		[0.3, 0.6, 1.05, 1.4, 99.0],
		[0.0, 0.5, 1.0, 0.5, 0.0],
		[white, Color("f8ead0"), Color("e0a858"), Color("9a5a2a"), Color("3a2618")],
		2, 1.2, 99.0)
	# Pasta boils in its pot: pull the basket at "Al Dente" or it goes soft.
	var boil: CookProfile = s._cook(&"boil", 1.0 / 11.0,
		["Raw", "Firm", "Al Dente", "Soft", "Mushy"],
		[0.3, 0.7, 1.15, 1.45, 99.0],
		[0.0, 0.4, 1.0, 0.5, 0.0],
		[white, Color("fff4d0"), Color("ffe9a8"), Color("f4e2b8"), Color("cfc29a")],
		2, 99.0, 0.0)
	var bake: CookProfile = s._cook(&"oven", 1.0 / 11.0,
		["Raw", "Golden", "Well Done", "Burnt"],
		[0.5, 1.0, 1.3, 99.0],
		[0.1, 1.0, 0.6, 0.0],
		[white, Color("f2c47a"), Color("c08048"), Color("4a3020")],
		1, 1.25, 1.9)
	var pie_bake: CookProfile = s._cook(&"oven", 1.0 / 12.0,
		["Raw", "Golden", "Dark", "Burnt"],
		[0.5, 1.0, 1.3, 99.0],
		[0.1, 1.0, 0.55, 0.0],
		[white, Color("f2c47a"), Color("c08048"), Color("4a3428")],
		1, 1.2, 2.0)
	# Tiramisu sets in the chill cabinet; leave it and it goes icy.
	var chill: CookProfile = s._cook(&"chill", 1.0 / 20.0,
		["Soft", "Setting", "Set", "Icy"],
		[0.5, 0.85, 1.6, 99.0],
		[0.35, 0.7, 1.0, 0.4],
		[Color("fff3d6"), Color("fff8e6"), white, Color("e2f0f8")],
		2, 99.0, 0.0)
	# Shaken drinks are strained while the ice is still cold.
	var shake: CookProfile = s._cook(&"shake", 1.0 / 13.0,
		["Ice-cold", "Watery", "Flat"],
		[1.0, 1.45, 99.0],
		[1.0, 0.5, 0.0],
		[white, white, Color("d8d2c4")],
		0, 99.0, 0.0)
	var pour: CookProfile = s._cook(&"pour", 1.0 / 3.0,
		["Pouring", "Full", "Foamy", "Overflowing"],
		[0.45, 1.2, 1.55, 99.0],
		[0.5, 1.0, 0.8, 0.0],
		[white, white, white, white],
		1, 99.0, 1.6)
	# Nacho cheese melts under the broiler in seconds, then scorches.
	var broil: CookProfile = s._cook(&"broil", 1.0 / 9.0,
		["Cold", "Soft", "Melted", "Browned", "Burnt"],
		[0.4, 0.75, 1.15, 1.5, 99.0],
		[0.1, 0.5, 1.0, 0.6, 0.0],
		[white, Color("fff0c0"), Color("ffc848"), Color("d9822a"), Color("3a2418")],
		2, 1.3, 2.0)
	var battered: CookProfile = s._cook(&"fryer", 1.0 / 8.0,
		["Raw batter", "Pale", "Golden", "Dark", "Burnt"],
		[0.35, 0.7, 1.1, 1.4, 99.0],
		[0.0, 0.5, 1.0, 0.5, 0.0],
		[white, Color("f6e8c4"), Color("e8b858"), Color("a8662c"), Color("3a2418")],
		2, 1.1, 1.9)
	# Fried ice cream: a few seconds in the fryer, the crust crisp and the
	# middle still cold.
	var flash: CookProfile = s._cook(&"fryer", 1.0 / 5.0,
		["Frozen", "Crisp", "Dark", "Melted"],
		[0.4, 1.0, 1.3, 99.0],
		[0.0, 1.0, 0.4, 0.0],
		[white, Color("f0c068"), Color("a8662c"), Color("6a4a30")],
		1, 99.0, 0.0)
	var brownie_bake: CookProfile = s._cook(&"oven", 1.0 / 12.0,
		["Batter", "Fudgy", "Dry", "Burnt"],
		[0.5, 1.0, 1.3, 99.0],
		[0.1, 1.0, 0.55, 0.0],
		[white, Color("c8a080"), Color("8a5a40"), Color("2e2018")],
		1, 1.2, 2.0)

	# --- Pizza Parlor: garlic bread and bruschetta -----------------------------
	s._item("ciabatta", "Ciabatta", "food", "ciabatta_slice", Color("e8cfa0"), ["toastable", "plateable", "bread"],
		{"cook_profile": toast, "unit_cost": 0.3, "plate_style": &"ciabatta", "plate_rank": 30,
		"plating": {"ciabatta": {"model": "ciabatta_pair", "height": 0.034, "order": 0}},
		"description": "Drop it in the toaster and press the lever. Two big slices on a plate."})
	s._item("garlic_butter", "Garlic Butter", "food", "garlic_butter", Color("f3e08a"), ["plateable", "dairy"],
		{"unit_cost": 0.3, "perishable": true, "spoil_seconds": 540.0,
		"plating": {"ciabatta": {"model": "garlic_spread", "height": 0.004, "order": 1}},
		"description": "Spread on hot ciabatta. Keep it in the fridge."})
	s._item("roma", "Roma Tomato", "food", "roma_tomato", Color("d9382c"), ["choppable", "veg"],
		{"chop_into": &"tomato_diced", "chop_work": 1.2, "unit_cost": 0.5, "grow_seconds": 26.0,
		"description": "Dice it on a cutting board for bruschetta."})
	s._item("tomato_diced", "Diced Tomato", "food", "tomato_diced", Color("d9382c"), ["plateable", "prepared", "veg"],
		{"unit_cost": 0.5, "perishable": true, "spoil_seconds": 600.0,
		"plating": {"ciabatta": {"model": "tomato_pile", "height": 0.022, "order": 1}}})
	s._item("basil", "Basil", "food", "basil_bunch", Color("3f8f3a"), ["plateable", "herb"],
		{"unit_cost": 0.3, "grow_seconds": 24.0, "perishable": true, "spoil_seconds": 420.0,
		"plating": {"ciabatta": {"model": "basil_leaves", "height": 0.01, "order": 2}},
		"description": "A fresh leaf on top. Wilts out of the fridge."})
	# --- Spaghetti -------------------------------------------------------------
	s._item("spaghetti", "Spaghetti", "food", "spaghetti_nest", Color("f0dc9a"), ["boilable", "plateable", "pasta"],
		{"cook_profile": boil, "unit_cost": 0.5, "plate_style": &"pasta", "plate_rank": 60,
		"plating": {"pasta": {"height": 0.05, "order": 0}},
		"description": "Boil it in the pasta pot, then hold USE to lift the basket at Al Dente."})
	# --- Calzone: fill the dough, fold it on the board, bake it ---------------
	s._item("calzone_base", "Calzone Dough", "food", "calzone_base", Color("f6efd8"), ["pastry"],
		{"fill_with": [&"cheese", &"pepperoni"], "fill_into": &"calzone_open", "unit_cost": 0.8,
		"description": "A round of dough. Put cheese and pepperoni on it, then fold it on the dough board."})
	s._item("calzone_open", "Filled Dough", "food", "calzone_open", Color("f6efd8"), ["board_fold", "prepared"],
		{"becomes": &"calzone", "made_work": 1.6, "unit_cost": 1.5,
		"description": "Put it on the dough board and hold USE to fold and seal it."})
	s._item("calzone", "Calzone", "food", "calzone", Color("e8c070"), ["ovenable", "plateable"],
		{"cook_profile": bake, "made_from": &"calzone_base", "unit_cost": 1.5, "plate_style": &"calzone", "plate_rank": 55,
		"plating": {"calzone": {"height": 0.04, "yaw": 0.3}},
		"description": "Bake it until golden, then plate it."})
	# --- Pizza by the slice: a whole pie is baked, cut and served in slices ----
	s._item("pizza_tray", "Pizza Tray", "food", "pizza_tray", Color("f6efd8"), ["pastry"],
		{"fill_with": [&"sauce", &"cheese", &"pepperoni"], "fill_into": &"pizza_pie", "unit_cost": 1.2,
		"description": "A ready-rolled base. Put sauce, cheese and pepperoni on it, bake it whole, then cut it into six."})
	s._item("pizza_pie", "Whole Pizza", "food", "pizza_pie", Color("e8b060"), ["ovenable", "batch", "cuttable"],
		{"cook_profile": pie_bake, "base_model": &"pizza_pan", "portions": 6, "portion_item": &"pizza_slice", "portion_style": "cake",
		"cut_work": 1.6, "cut_model": &"pizza_cut", "made_of": [&"pizza_tray", &"sauce", &"cheese", &"pepperoni"], "unit_cost": 2.8,
		"description": "Bake it whole until golden, then cut it into six on a slicing stand."})
	s._item("pizza_slice", "Slice of Pizza", "food", "pizza_slice", Color("e8b060"), ["plateable", "prepared"],
		{"cook_profile": pie_bake, "unit_cost": 0.5, "plate_style": &"pizza_slice", "plate_rank": 25,
		"plating": {"pizza_slice": {"pos": Vector3(-0.03, 0, -0.01), "order": 0}}})
	# --- Gelato -----------------------------------------------------------------
	s._item("gelato_tub", "Gelato Tub", "food", "gelato_tub_fill", Color("b8d8a0"), ["tub", "batch"],
		{"base_model": &"ice_cream_tub", "portions": 8, "portion_item": &"gelato", "portion_style": "level", "portion_work": 0.9,
		"perishable": true, "spoil_seconds": 90.0, "unit_cost": 3.5,
		"description": "Eight scoops of pistachio gelato. Load it into the ice cream freezer: out of the cold it goes soft."})
	s._item("gelato", "Gelato", "food", "gelato_scoop", Color("b8d8a0"), ["plateable", "frozen"],
		{"made_from": &"gelato_tub", "melt_seconds": 50.0, "perishable": true, "spoil_seconds": 50.0, "unit_cost": 0.45,
		"plate_style": &"gelato", "plate_rank": 12,
		"plating": {"gelato": {"base": "gelato_cup", "pos": Vector3(0, 0.05, 0), "scale": 1.1, "height": 0.12, "order": 0}},
		"description": "Melts in under a minute out of the freezer: serve it fast."})
	# --- Tiramisu: three layers, then chill ------------------------------------
	s._item("ladyfingers", "Sponge Fingers", "food", "ladyfingers", Color("e8c880"), ["plateable", "baking"],
		{"unit_cost": 0.5, "plate_style": &"tiramisu", "plate_rank": 20,
		"plating": {"tiramisu": {"model": "tira_sponge", "height": 0.04, "order": 0}},
		"description": "The base of a tiramisu."})
	s._item("mascarpone", "Mascarpone", "food", "mascarpone_tub", Color("fff6e0"), ["plateable", "dairy"],
		{"cook_profile": chill, "unit_cost": 0.8, "perishable": true, "spoil_seconds": 480.0,
		"plating": {"tiramisu": {"model": "tira_cream", "height": 0.05, "order": 1}},
		"description": "The creamy middle. Build the tiramisu, then set it in the chill cabinet. Keep the tub cold."})
	s._item("cocoa_dust", "Cocoa Dust", "food", "cocoa_shaker", Color("6a3a24"), ["plateable", "baking"],
		{"unit_cost": 0.2, "plating": {"tiramisu": {"model": "tira_cocoa", "order": 2}},
		"description": "Dusted over the top, last."})
	# --- Lemonade (shaken) ------------------------------------------------------
	s._item("lemon", "Lemon", "food", "lemon", Color("f2d83a"), ["fruit"],
		{"unit_cost": 0.3, "grow_seconds": 28.0, "description": "Two lemons and sugar go in the cocktail shaker for lemonade."})
	s._item("sugar", "Sugar", "food", "sugar_bag", Color("f4efe3"), ["baking"],
		{"unit_cost": 0.15, "description": "Goes in the cocktail shaker with lemons."})
	s._item("lemonade_jug", "Shaker of Lemonade", "food", "lemonade_fill", Color("f4e070"), ["batch"],
		{"cook_profile": shake, "portions": 2, "portion_item": &"lemonade", "portion_style": "level", "made_of": [&"lemon", &"lemon", &"sugar"],
		"made_at": &"shaker", "made_work": 2.0, "unit_cost": 0.75,
		"description": "Two glasses' worth. Strain it while the ice is cold."})
	s._item("lemonade", "Lemonade", "food", "lemonade_glass", Color("f4e070"), ["plateable"],
		{"cook_profile": shake, "vessel": &"lemonade_glass", "mug_rank": 30, "unit_cost": 0.4})

	# --- Bar: the ale tap and the cocktails --------------------------------------
	s._item("ale_keg", "Ale Keg", "food", "ale_keg", Color("8a5a3a"), ["refill"],
		{"unit_cost": 15.0, "description": "Load into the ale tap (16 steins per keg)."})
	s._item("ale", "Dark Ale", "food", "ale_fill", Color("5a2e1a"), ["drink"],
		{"cook_profile": pour, "unit_cost": 1.4, "made_from": &"ale_keg", "vessel": &"ale_stein", "vessel_levels": true, "mug_rank": 40, "mug_fill": &"ale_fill"})
	s._item("rum", "Rum", "food", "rum_bottle", Color("d8b86a"), ["spirit"],
		{"unit_cost": 1.4, "description": "A measure of rum for the cocktail shaker."})
	s._item("lime", "Lime", "food", "lime", Color("5aa83a"), ["fruit"],
		{"unit_cost": 0.4, "grow_seconds": 30.0, "description": "For a mint fizz."})
	s._item("mint", "Mint", "food", "mint_sprig", Color("3f9a4a"), ["herb"],
		{"unit_cost": 0.4, "grow_seconds": 22.0, "perishable": true, "spoil_seconds": 420.0, "description": "For a mint fizz. Keep it cold."})
	s._item("orange", "Orange", "food", "orange", Color("f28a1c"), ["fruit"],
		{"unit_cost": 0.4, "grow_seconds": 32.0, "description": "For a sunset."})
	s._item("cherries", "Cherries", "food", "cherries", Color("b3162a"), ["fruit"],
		{"unit_cost": 0.3, "description": "For a sunset."})
	s._item("fizz_shaker", "Shaker of Mint Fizz", "food", "fizz_fill", Color("9ad89a"), ["batch"],
		{"cook_profile": shake, "portions": 2, "portion_item": &"mint_fizz", "portion_style": "level", "made_of": [&"rum", &"lime", &"mint"],
		"made_at": &"shaker", "made_work": 2.2, "unit_cost": 1.5,
		"description": "Two glasses' worth. Strain it while the ice is cold."})
	s._item("mint_fizz", "Mint Fizz", "food", "fizz_glass", Color("9ad89a"), ["plateable"],
		{"cook_profile": shake, "vessel": &"fizz_glass", "mug_rank": 30, "unit_cost": 0.75})
	s._item("sunset_shaker", "Shaker of Sunset", "food", "sunset_fill", Color("f08a3a"), ["batch"],
		{"cook_profile": shake, "portions": 2, "portion_item": &"sunset", "portion_style": "level", "made_of": [&"rum", &"orange", &"cherries"],
		"made_at": &"shaker", "made_work": 2.2, "unit_cost": 1.5,
		"description": "Two glasses' worth. Strain it while the ice is cold."})
	s._item("sunset", "Sunset", "food", "sunset_glass", Color("f08a3a"), ["plateable"],
		{"cook_profile": shake, "vessel": &"sunset_glass", "mug_rank": 30, "unit_cost": 0.75})
	# --- Bar food ---------------------------------------------------------------
	s._item("tortilla_chips", "Tortilla Chips", "food", "chips_pile", Color("e8c060"), ["plateable"],
		{"unit_cost": 0.5, "plate_style": &"nachos", "plate_rank": 20,
		"plating": {"nachos": {"model": "nacho_chips", "height": 0.05, "order": 0}},
		"description": "The base of the nachos: pile them on a plate, then the cheese."})
	s._item("nacho_cheese", "Nacho Cheese", "food", "cheese_shreds", Color("f2c94c"), ["plateable", "dairy"],
		{"cook_profile": broil, "unit_cost": 0.7, "perishable": true, "spoil_seconds": 540.0,
		"plating": {"nachos": {"model": "nacho_cheese_layer", "height": 0.012, "order": 1}},
		"description": "Goes on the chips, then under the broiler until melted. Keep it cold."})
	s._item("jalapeno", "Jalapeno", "food", "jalapeno", Color("3f9a3a"), ["choppable", "veg"],
		{"chop_into": &"jalapeno_sliced", "chop_work": 1.0, "unit_cost": 0.3, "grow_seconds": 26.0, "description": "Slice it for the top of the nachos."})
	s._item("jalapeno_sliced", "Sliced Jalapeno", "food", "jalapeno_sliced", Color("3f9a3a"), ["plateable", "prepared", "veg"],
		{"unit_cost": 0.3, "plating": {"nachos": {"model": "jalapeno_rings", "order": 2}}})
	s._item("onion", "Onion", "food", "onion", Color("e8c8a0"), ["choppable", "veg"],
		{"chop_into": &"onion_sliced", "chop_work": 1.2, "unit_cost": 0.3, "grow_seconds": 28.0, "description": "Slice it, then coat the rings on the batter station."})
	s._item("onion_sliced", "Onion Rings (raw)", "food", "onion_sliced", Color("f0ddb8"), ["board_coat", "prepared", "veg"],
		{"becomes": &"onion_rings", "made_work": 1.4, "unit_cost": 0.3,
		"description": "Put them on the batter station and hold USE to coat them."})
	s._item("onion_rings", "Onion Rings", "food", "onion_rings", Color("e8b858"), ["fryable", "plateable", "prepared"],
		{"cook_profile": battered, "made_from": &"onion", "unit_cost": 0.4, "plate_style": &"fries", "plate_rank": 22,
		"plating": {"fries": {"model": "onion_rings", "base": "fry_boat", "pos": Vector3(0, 0.02, 0), "yaw": 0.2, "scale": 1.15}},
		"description": "Fry until golden."})
	s._item("sausage", "Sausage", "food", "sausage", Color("d8705a"), ["board_coat", "meat"],
		{"becomes": &"corn_dog", "made_work": 1.4, "unit_cost": 0.9, "perishable": true, "spoil_seconds": 400.0,
		"description": "Put it on the batter station and hold USE to coat it. Keep it cold."})
	s._item("corn_dog", "Corn Dog", "food", "corn_dog", Color("e8b858"), ["fryable", "plateable", "prepared"],
		{"cook_profile": battered, "made_from": &"sausage", "unit_cost": 1.0, "plate_style": &"corndog", "plate_rank": 35,
		"plating": {"corndog": {"height": 0.03, "yaw": 0.5}},
		"description": "Fry until golden."})
	# --- Fried ice cream and brownies -------------------------------------------
	s._item("vanilla_tub", "Vanilla Tub", "food", "vanilla_tub_fill", Color("f3dca0"), ["tub", "batch"],
		{"base_model": &"ice_cream_tub", "portions": 8, "portion_item": &"vanilla_scoop", "portion_style": "level", "portion_work": 0.7,
		"perishable": true, "spoil_seconds": 90.0, "unit_cost": 4.0,
		"description": "Eight scoops of vanilla. Load it into the ice cream freezer: out of the cold it goes soft."})
	s._item("vanilla_scoop", "Vanilla Scoop", "food", "vanilla_scoop", Color("f3dca0"), ["board_coat", "plateable", "frozen"],
		{"made_from": &"vanilla_tub", "becomes": &"fried_scoop", "made_work": 1.0, "melt_seconds": 45.0, "perishable": true, "spoil_seconds": 45.0, "unit_cost": 0.5,
		"plate_style": &"cake", "plate_rank": 12,
		"plating": {"cake": {"pos": Vector3(0.1, 0, 0.06), "scale": 0.75, "order": 1}},
		"description": "Coat it on the batter station for fried ice cream, or serve it with a brownie. It melts fast."})
	s._item("fried_scoop", "Fried Ice Cream", "food", "fried_scoop", Color("e0b060"), ["fryable", "plateable", "prepared"],
		{"cook_profile": flash, "made_from": &"vanilla_tub", "unit_cost": 0.6, "plate_style": &"sundae", "plate_rank": 14,
		"plating": {"sundae": {"base": "sundae_bowl", "pos": Vector3(0, 0.045, 0), "height": 0.14, "order": 0}},
		"description": "A few seconds in the fryer: crisp outside, cold inside."})
	s._item("brownie_tray", "Brownie Tray", "food", "brownie_tray", Color("c8a080"), ["ovenable", "batch", "cuttable"],
		{"cook_profile": brownie_bake, "base_model": &"brownie_tin", "mixed_from": [&"flour", &"egg", &"cocoa"], "mix_work": 2.5,
		"portions": 6, "portion_item": &"brownie", "portion_style": "cake", "cut_work": 1.6, "cut_model": &"brownie_cut", "unit_cost": 0.9,
		"description": "Whisk it, bake it until fudgy, then cut it into six on a slicing stand."})
	s._item("brownie", "Brownie", "food", "brownie_slice", Color("c8a080"), ["plateable", "prepared"],
		{"cook_profile": brownie_bake, "unit_cost": 0.2, "plate_style": &"cake", "plate_rank": 25,
		"plating": {"cake": {"pos": Vector3(-0.03, 0, -0.01), "scale": 1.2, "height": 0.05, "order": 0}}})

	# --- Supplies ----------------------------------------------------------------
	s._supply("supply_ciabatta", "Ciabatta", "ciabatta", 12, 4.0, "carton", false, 0, "12 big slices of ciabatta.")
	s._supply("supply_garlic_butter", "Garlic Butter", "garlic_butter", 10, 4.0, "crate_cold", true, 0, "10 tubs of garlic butter. Keep cold.")
	s._supply("supply_roma", "Roma Tomatoes", "roma", 8, 5.0, "crate", false, 0, "8 plum tomatoes for bruschetta.")
	s._supply("supply_basil", "Basil", "basil", 8, 5.0, "crate_cold", true, 0, "8 bunches of basil. Keep cold.")
	s._supply("supply_spaghetti", "Spaghetti", "spaghetti", 10, 6.0, "carton", false, 0, "10 nests of dry spaghetti.")
	s._supply("supply_calzone_dough", "Calzone Dough", "calzone_base", 8, 8.0, "carton", false, 0, "8 rounds of calzone dough.")
	s._supply("supply_pizza_trays", "Pizza Trays", "pizza_tray", 4, 8.0, "carton", false, 0, "4 rolled-out pizza bases in their trays (six slices each).")
	s._supply("supply_gelato", "Gelato", "gelato_tub", 2, 9.0, "crate_cold", true, 0, "2 tubs of gelato (8 scoops each). Keep frozen.")
	s._supply("supply_ladyfingers", "Sponge Fingers", "ladyfingers", 8, 4.0, "carton", false, 0, "8 packs of sponge fingers.")
	s._supply("supply_mascarpone", "Mascarpone", "mascarpone", 6, 6.0, "crate_cold", true, 0, "6 tubs of mascarpone. Keep cold.")
	s._supply("supply_cocoa_dust", "Cocoa Dust", "cocoa_dust", 10, 3.0, "carton", false, 0, "10 shakers of cocoa dust.")
	s._supply("supply_lemons", "Lemons", "lemon", 8, 4.0, "crate", false, 0, "8 lemons.")
	s._supply("supply_sugar", "Sugar", "sugar", 8, 3.0, "carton", false, 0, "8 bags of sugar.")
	s._supply("supply_ale", "Ale Kegs", "ale_keg", 2, 30.0, "crate", false, 0, "2 kegs of dark ale (16 steins each).")
	s._supply("supply_rum", "Rum", "rum", 10, 14.0, "carton", false, 0, "10 measures of rum.")
	s._supply("supply_limes", "Limes", "lime", 8, 4.0, "crate", false, 0, "8 limes.")
	s._supply("supply_mint", "Mint", "mint", 8, 4.0, "crate_cold", true, 0, "8 sprigs of mint. Keep cold.")
	s._supply("supply_oranges", "Oranges", "orange", 8, 4.0, "crate", false, 0, "8 oranges.")
	s._supply("supply_cherries", "Cherries", "cherries", 12, 4.0, "carton", false, 0, "12 cocktail cherries.")
	s._supply("supply_chips", "Tortilla Chips", "tortilla_chips", 10, 5.0, "carton", false, 0, "10 big handfuls of tortilla chips.")
	s._supply("supply_nacho_cheese", "Nacho Cheese", "nacho_cheese", 10, 7.0, "crate_cold", true, 0, "10 scoops of grated cheese. Keep cold.")
	s._supply("supply_jalapenos", "Jalapenos", "jalapeno", 8, 4.0, "crate", false, 0, "8 jalapenos.")
	s._supply("supply_onions", "Onions", "onion", 10, 5.0, "sack", false, 0, "A sack of 10 onions.")
	s._supply("supply_sausages", "Sausages", "sausage", 10, 9.0, "crate_cold", true, 0, "10 sausages. Keep cold.")
	s._supply("supply_vanilla", "Vanilla Ice Cream", "vanilla_tub", 2, 9.0, "crate_cold", true, 0, "2 tubs of vanilla (8 scoops each). Keep frozen.")
