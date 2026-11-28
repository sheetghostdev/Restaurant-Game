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
		"description": "Grill until medium. Keep the crate in the fridge."})
	s._item("bun", "Burger Bun", "food", "bun", Pal.BUN, ["plateable", "bread"],
		{"unit_cost": 0.5, "description": "The foundation of every burger."})
	s._item("lettuce", "Lettuce", "food", "lettuce_head", Pal.LETTUCE, ["choppable", "veg"],
		{"chop_into": &"lettuce_chopped", "chop_work": 1.3, "unit_cost": 0.75, "perishable": true, "spoil_seconds": 420.0, "grow_seconds": 26.0,
		"description": "Chop it on a cutting board. Wilts if left out of the fridge."})
	s._item("lettuce_chopped", "Chopped Lettuce", "food", "lettuce_chopped", Pal.LETTUCE, ["plateable", "prepared", "veg"],
		{"unit_cost": 0.75, "perishable": true, "spoil_seconds": 360.0, "plate_layer": 2})
	s._item("tomato", "Tomato", "food", "tomato", Pal.TOMATO, ["choppable", "veg"],
		{"chop_into": &"tomato_sliced", "chop_work": 1.1, "unit_cost": 0.75, "perishable": true, "spoil_seconds": 900.0, "grow_seconds": 24.0,
		"description": "Slice it for burgers and salads."})
	s._item("tomato_sliced", "Tomato Slices", "food", "tomato_sliced", Pal.TOMATO, ["plateable", "prepared", "veg"],
		{"unit_cost": 0.75, "perishable": true, "spoil_seconds": 600.0, "plate_layer": 3})
	s._item("potato", "Potato", "food", "potato", Pal.POTATO, ["choppable", "veg"],
		{"chop_into": &"fries", "chop_work": 1.3, "unit_cost": 0.5, "grow_seconds": 22.0, "description": "Cut into fries, then fry until crispy."})
	s._item("fries", "Fries", "food", "potato_cut", Pal.FRIES, ["fryable", "plateable", "prepared"],
		{"cook_profile": fryer, "unit_cost": 0.5})
	s._item("coffee_beans", "Coffee Beans", "food", "coffee_beans", Pal.BEANS, ["beans"],
		{"unit_cost": 0.8, "grow_seconds": 70.0, "description": "Pour into the coffee machine's hopper (10 cups per bag)."})
	s._item("coffee", "Coffee", "food", "coffee_fill", Pal.COFFEE, ["drink"],
		{"cook_profile": brew, "unit_cost": 0.8, "made_from": &"coffee_beans"})
	# Coffee shop
	var pastry: CookProfile = s._cook(&"oven", 1.0 / 8.0,
		["Raw", "Golden", "Dark", "Burnt"],
		[0.5, 1.0, 1.3, 99.0],
		[0.1, 1.0, 0.55, 0.0],
		[Color("ffffff"), Color("e4a048"), Color("b06a30"), Color("4a3428")],
		1, 1.2, 2.0)
	s._item("milk", "Milk", "food", "milk", Color("f7f5ef"), ["plateable", "dairy"],
		{"unit_cost": 0.4, "perishable": true, "spoil_seconds": 420.0,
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
		{"cook_profile": bake, "unit_cost": 0.6,
		"description": "Put it on a plate, add sauce and cheese, then bake the whole plate in the oven."})
	s._item("sauce", "Tomato Sauce", "food", "sauce", Color("c8302a"), ["plateable"],
		{"unit_cost": 0.4, "plate_layer": 1, "description": "Spread on pizza dough."})
	s._item("cheese", "Cheese", "food", "cheese", Color("f2c94c"), ["plateable", "dairy"],
		{"unit_cost": 0.6, "plate_layer": 2, "perishable": true, "spoil_seconds": 540.0,
		"description": "Goes on every pizza. Keep it in the fridge."})
	s._item("pepperoni", "Pepperoni", "food", "pepperoni", Color("c0453a"), ["plateable", "meat"],
		{"unit_cost": 0.5, "plate_layer": 3, "description": "A pizza topping."})
	s._item("mushroom", "Mushroom", "food", "mushroom", Color("d8c8a8"), ["choppable", "veg"],
		{"chop_into": &"mushroom_sliced", "chop_work": 1.0, "unit_cost": 0.4, "grow_seconds": 20.0, "description": "Slice it for pizza."})
	s._item("mushroom_sliced", "Sliced Mushrooms", "food", "mushroom_sliced", Color("d8c8a8"), ["plateable", "prepared", "veg"],
		{"unit_cost": 0.4, "plate_layer": 3})
	# Drinks poured by machines
	var pour: CookProfile = s._cook(&"pour", 1.0 / 3.0,
		["Pouring", "Full", "Foamy", "Overflowing"],
		[0.45, 1.2, 1.55, 99.0],
		[0.5, 1.0, 0.8, 0.0],
		[Color("ffffff"), Color("ffffff"), Color("ffffff"), Color("ffffff")],
		1, 99.0, 1.6)
	s._item("soda", "Soda", "food", "soda_fill", Color("7a3a2a"), ["drink"],
		{"cook_profile": pour, "unit_cost": 0.4, "made_from": &"soda_syrup"})
	s._item("beer", "Beer", "food", "beer_fill", Color("e8b04a"), ["drink"],
		{"cook_profile": pour, "unit_cost": 1.2, "made_from": &"keg"})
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
		{"cook_profile": wing, "unit_cost": 1.4, "perishable": true, "spoil_seconds": 300.0,
		"description": "Fry until crispy. Keep the crate in the fridge."})
	s._item("dip", "Dip", "food", "dip", Color("f0ece4"), ["plateable"],
		{"unit_cost": 0.3, "plate_layer": 2, "description": "A pot of dip on the side of the wings."})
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
