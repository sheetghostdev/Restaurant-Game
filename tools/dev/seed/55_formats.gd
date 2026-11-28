extends RefCounted
## Seed module: kinds of restaurant.
## Run in name order by tools/dev/content_seed.gd; `s` is the seed tool,
## which offers the helpers (_item, _fixture, _recipe, ...).


static func run(s) -> void:
	s._format("diner", "Diner", {
		"menu": ["burger", "fries", "salad", "coffee"], "open_hour": 11, "close_hour": 21, "base_groups": 8.0,
		"hourly_demand": {11: 0.6, 12: 2.0, 13: 1.7, 14: 0.8, 15: 0.6, 16: 0.7, 17: 1.2, 18: 2.0, 19: 1.8, 20: 0.8},
		"archetypes": ["regular_folks", "family", "work_crew", "business", "date", "tourists", "traveler", "regular", "critic"],
		"stations": ["grill", "grill", "counter", "fryer", "cutting_board", "cutting_board", "coffee_machine", "counter"],
		"pantry": [{"supply": "supply_potatoes", "units": 6}, {"supply": "supply_buns", "units": 8}, {"supply": "supply_tomatoes", "units": 4}],
		"supplies": ["supply_beef", "supply_buns", "supply_potatoes", "supply_lettuce", "supply_tomatoes", "supply_coffee",
			"supply_milk", "supply_cheese", "supply_bread", "supply_waffle_batter", "supply_maple", "supply_ice_cream", "supply_fudge",
			"supply_apples", "supply_pie_shells"],
		"cookbook": _ids(["tomato_soup", "club_sandwich", "waffles", "sundae", "apple_pie", "milkshake"]), "menu_cap": 8,
		"dessert_chance": {"family": 0.6, "date": 0.75, "tourists": 0.5, "critic": 0.6, "business": 0.35, "regular_folks": 0.35,
			"regular": 0.25, "work_crew": 0.15, "traveler": 0.1, "*": 0.3},
		"opening": {"supply_beef": 1, "supply_buns": 1, "supply_potatoes": 1, "supply_lettuce": 1, "supply_tomatoes": 1, "supply_coffee": 1},
		"accent": Color("d9483b"), "sign_text": "DINER", "default_name": "The Corner Diner", "tagline": "Burgers off the grill, crispy fries and bottomless coffee.",
		"description": "Classic table service. Grill patties to medium, fry potatoes, chop salad. Busy at lunch and dinner."})
	s._format("coffee_shop", "Coffee Shop", {
		"menu": ["coffee", "latte", "croissant", "muffin"], "open_hour": 7, "close_hour": 15, "base_groups": 11.0,
		"hourly_demand": {7: 1.4, 8: 2.3, 9: 1.6, 10: 0.8, 11: 0.7, 12: 1.3, 13: 1.0, 14: 0.7},
		"archetypes": ["regular_folks", "commuter", "student", "business", "date", "tourists", "critic"],
		"stations": ["oven", "oven", "mixing_bowl", "coffee_machine", "counter", "counter", "coffee_machine", "counter"],
		"pantry": [{"supply": "supply_croissants", "units": 6}, {"supply": "supply_flour", "units": 4}, {"supply": "supply_jam", "units": 6}],
		"supplies": ["supply_coffee", "supply_milk", "supply_croissants", "supply_flour", "supply_eggs", "supply_jam",
			"supply_cocoa", "supply_bananas", "supply_berries", "supply_yogurt", "supply_granola", "supply_bagels",
			"supply_cream_cheese", "supply_biscuits", "supply_ice_cream"],
		"cookbook": _ids(["hot_chocolate", "smoothie", "bagel", "parfait", "cheesecake", "affogato"]), "menu_cap": 8,
		"dessert_chance": {"date": 0.6, "student": 0.5, "tourists": 0.5, "critic": 0.5, "regular_folks": 0.35, "business": 0.3,
			"commuter": 0.08, "*": 0.3},
		"opening": {"supply_coffee": 2, "supply_milk": 1, "supply_croissants": 1, "supply_flour": 1, "supply_eggs": 1},
		"extra_mugs": 4, "food_chance": 0.5, "drink_bonus": 0.45,
		"accent": Color("8a5a3c"), "sign_text": "CAFE", "default_name": "Bean There", "tagline": "Early mornings, lattes and warm croissants.",
		"description": "Lots of small, quick orders. Keep the coffee machines loaded, bake croissants golden, whisk and bake trays of muffins, and watch the morning rush."})
	s._format("pizza_parlor", "Pizza Parlor", {
		"menu": ["pizza", "salad", "soda"], "open_hour": 12, "close_hour": 22, "base_groups": 8.0,
		"hourly_demand": {12: 1.4, 13: 1.2, 14: 0.6, 15: 0.5, 16: 0.7, 17: 1.3, 18: 2.0, 19: 2.1, 20: 1.4, 21: 0.7},
		"archetypes": ["regular_folks", "family", "student", "work_crew", "date", "tourists", "sports_fans", "critic"],
		"stations": ["oven", "oven", "counter", "counter", "cutting_board", "cutting_board", "soda_fountain", "counter"],
		"pantry": [{"supply": "supply_dough", "units": 6}, {"supply": "supply_sauce", "units": 6}, {"supply": "supply_pepperoni", "units": 6}],
		"supplies": ["supply_dough", "supply_sauce", "supply_cheese", "supply_pepperoni", "supply_mushrooms", "supply_lettuce", "supply_tomatoes", "supply_syrup",
			"supply_ciabatta", "supply_garlic_butter", "supply_roma", "supply_basil", "supply_spaghetti", "supply_calzone_dough", "supply_pizza_trays",
			"supply_gelato", "supply_ladyfingers", "supply_mascarpone", "supply_cocoa_dust", "supply_lemons", "supply_sugar"],
		"cookbook": _ids(["garlic_bread", "lemonade", "bruschetta", "gelato", "pizza_slice", "spaghetti", "tiramisu", "calzone"]), "menu_cap": 8,
		"dessert_chance": {"family": 0.6, "date": 0.7, "tourists": 0.5, "critic": 0.55, "student": 0.4, "regular_folks": 0.35,
			"sports_fans": 0.2, "work_crew": 0.15, "*": 0.3},
		"opening": {"supply_dough": 1, "supply_sauce": 1, "supply_cheese": 1, "supply_pepperoni": 1, "supply_mushrooms": 1, "supply_lettuce": 1, "supply_tomatoes": 1, "supply_syrup": 1},
		"drink_bonus": 0.1,
		"accent": Color("e2604a"), "sign_text": "PIZZA", "default_name": "Slice of Life", "tagline": "Build it, bake it, serve it hot.",
		"description": "Assemble pizzas on the plate (dough, sauce, cheese, toppings) and bake the whole plate. Big family tables in the evening."})
	s._format("bar", "Bar & Grill", {
		"menu": ["beer", "soda", "wings", "fries"], "open_hour": 16, "close_hour": 24, "base_groups": 9.0,
		"hourly_demand": {16: 0.6, 17: 1.0, 18: 1.4, 19: 2.0, 20: 2.0, 21: 1.6, 22: 1.4, 23: 0.9},
		"archetypes": ["regular_folks", "sports_fans", "night_owls", "work_crew", "date", "business", "critic"],
		"stations": ["fryer", "fryer", "counter", "counter", "cutting_board", "counter", "beer_tap", "soda_fountain"],
		"pantry": [{"supply": "supply_potatoes", "units": 6}, {"supply": "supply_dip", "units": 6}],
		"supplies": ["supply_kegs", "supply_syrup", "supply_wings", "supply_dip", "supply_potatoes",
			"supply_ale", "supply_rum", "supply_limes", "supply_mint", "supply_oranges", "supply_cherries", "supply_chips", "supply_nacho_cheese",
			"supply_jalapenos", "supply_onions", "supply_sausages", "supply_vanilla", "supply_fudge", "supply_flour", "supply_eggs", "supply_cocoa"],
		"cookbook": _ids(["ale", "onion_rings", "nachos", "mint_fizz", "corn_dog", "fried_ice_cream", "sunset", "brownie"]), "menu_cap": 8,
		"dessert_chance": {"date": 0.5, "critic": 0.5, "night_owls": 0.3, "regular_folks": 0.3, "sports_fans": 0.25, "business": 0.25,
			"work_crew": 0.2, "*": 0.25},
		"opening": {"supply_kegs": 1, "supply_syrup": 1, "supply_wings": 1, "supply_dip": 1, "supply_potatoes": 1},
		"extra_mugs": 4, "food_chance": 0.6, "drink_bonus": 0.5,
		"accent": Color("3f6d4e"), "sign_text": "BAR", "default_name": "The Tipsy Tap", "tagline": "Pints, wings and the big game.",
		"description": "Open late. Pour pints before they foam over, fry wings and fries, and keep the kegs coming."})


## A typed id list (format fields the seed helper doesn't convert itself).
static func _ids(a: Array) -> Array[StringName]:
	var out: Array[StringName] = []
	for x in a:
		out.push_back(StringName(x))
	return out
