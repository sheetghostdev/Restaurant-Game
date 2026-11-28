extends RefCounted
## Seed module: kinds of guest.
## Run in name order by tools/dev/content_seed.gd; `s` is the seed tool,
## which offers the helpers (_item, _fixture, _recipe, ...).


static func run(s) -> void:
	s._arch("regular_folks", "Townsfolk", {"group_min": 1, "group_max": 2, "patience": 1.0, "drink_chance": 0.35,
		"mess": 0.12, "spawn_weight": 1.0, "recipe_weights": {"tomato_soup": 1.2, "apple_pie": 1.3, "hot_chocolate": 1.3, "bruschetta": 1.1, "pizza_slice": 1.3, "spaghetti": 1.2, "onion_rings": 1.1, "nachos": 1.2, "corn_dog": 1.2, "fried_ice_cream": 1.2, "brownie": 1.2, "ale": 1.2},
		"description": "Ordinary locals. Easygoing."})
	s._arch("family", "Family", {"group_min": 3, "group_max": 4, "child_chance": 0.55, "patience": 0.85, "drink_chance": 0.3,
		"recipe_weights": {"fries": 1.8, "burger": 1.3, "salad": 0.6, "waffles": 1.6, "sundae": 1.8, "apple_pie": 1.2, "milkshake": 1.8, "garlic_bread": 1.6, "lemonade": 1.6, "gelato": 1.6, "spaghetti": 1.6, "calzone": 1.2, "pizza_slice": 1.3}, "mess": 0.75, "tip": 0.9, "spawn_weight": 0.55,
		"hour_weights": {12: 1.2, 13: 1.0, 17: 1.4, 18: 1.6, 19: 1.2, -1: 0.45}, "description": "Big tables, lots of fries, lots of crumbs."})
	s._arch("work_crew", "Work Crew", {"group_min": 2, "group_max": 4, "patience": 0.75, "dishes_min": 1, "dishes_max": 2, "drink_chance": 0.5,
		"recipe_weights": {"burger": 2.0, "fries": 1.6, "salad": 0.25, "tomato_soup": 1.2, "club_sandwich": 1.8, "milkshake": 1.2, "garlic_bread": 1.2, "pizza_slice": 1.8, "calzone": 1.4, "ale": 1.5, "onion_rings": 1.4, "nachos": 1.4, "corn_dog": 1.5}, "tip": 0.8, "mess": 0.3, "spawn_weight": 0.8,
		"hour_weights": {11: 1.0, 12: 2.3, 13: 1.7, -1: 0.25}, "accessory": &"hard_hat",
		"outfit_colors": PackedColorArray([Color("f28c28"), Color("4f6d8f"), Color("7a8f5a")]), "description": "Hungry and in a hurry. Lunchtime regulars."})
	s._arch("business", "Business Lunch", {"group_min": 2, "group_max": 3, "patience": 0.95, "drink_chance": 0.9, "spend": 1.3, "tip": 1.4,
		"eat_speed": 0.8, "recipe_weights": {"salad": 1.6, "fries": 0.5, "tomato_soup": 1.4, "club_sandwich": 1.6, "bagel": 1.6, "smoothie": 1.3, "parfait": 1.4, "mint_fizz": 1.5, "sunset": 1.3, "brownie": 1.2}, "min_day": 2, "spawn_weight": 0.5,
		"hour_weights": {12: 1.6, 13: 1.6, 14: 1.0, -1: 0.35}, "accessory": &"tie", "description": "Coffee, salads and generous tips. They linger."})
	s._arch("date", "Date Night", {"group_min": 2, "group_max": 2, "patience": 1.1, "drink_chance": 0.6, "eat_speed": 0.75, "tip": 1.3,
		"min_day": 3, "spawn_weight": 0.5, "hour_weights": {18: 2.0, 19: 2.2, 20: 2.0, -1: 0.25}, "accessory": &"bow", "mess": 0.05,
		"recipe_weights": {"waffles": 1.2, "sundae": 1.4, "milkshake": 1.4, "hot_chocolate": 1.2, "parfait": 1.3, "cheesecake": 1.5, "affogato": 1.6, "bruschetta": 1.6, "gelato": 1.5, "spaghetti": 1.5, "tiramisu": 1.8, "mint_fizz": 1.8, "sunset": 1.8, "fried_ice_cream": 1.6, "brownie": 1.5},
		"description": "Two people, no rush, big tips if it goes well."})
	s._arch("tourists", "Tourists", {"group_min": 2, "group_max": 4, "patience": 1.2, "dishes_min": 1, "dishes_max": 2, "drink_chance": 0.5,
		"min_day": 2, "spawn_weight": 0.45, "hour_weights": {14: 1.6, 15: 1.8, 16: 1.6, -1: 0.6}, "accessory": &"camera",
		"recipe_weights": {"waffles": 1.5, "sundae": 1.3, "apple_pie": 1.4, "milkshake": 1.3, "hot_chocolate": 1.3, "smoothie": 1.4, "parfait": 1.2, "cheesecake": 1.3, "affogato": 1.3, "lemonade": 1.3, "bruschetta": 1.3, "gelato": 1.4, "spaghetti": 1.3, "tiramisu": 1.3},
		"description": "Slow to order, curious about everything."})
	s._arch("traveler", "Tired Traveler", {"group_min": 1, "group_max": 1, "patience": 0.6, "drink_chance": 0.85, "eat_speed": 1.4,
		"recipe_weights": {"fries": 1.5, "burger": 1.2, "salad": 0.4, "tomato_soup": 1.3, "club_sandwich": 1.3}, "spawn_weight": 0.45, "accessory": &"backpack",
		"description": "Wants something simple, fast."})
	s._arch("regular", "The Regular", {"group_min": 1, "group_max": 1, "patience": 1.3, "drink_chance": 1.0, "tip": 1.6,
		"recipe_weights": {"burger": 6.0, "fries": 0.3, "salad": 0.2}, "reputation_weight": 2.0,
		"min_day": 2, "spawn_weight": 0.35, "max_per_day": 1, "fixed_look_seed": 4242, "hour_weights": {11: 3.0, 12: 1.5, -1: 0.3},
		"accessory": &"bowtie", "description": "Comes in every day, always orders the burger and a coffee. Loyal — don't let them down."})
	s._arch("commuter", "Commuter", {"group_min": 1, "group_max": 1, "patience": 0.65, "drink_chance": 0.95, "eat_speed": 1.5,
		"recipe_weights": {"coffee": 2.0, "croissant": 1.5, "latte": 1.2, "bagel": 1.6, "smoothie": 0.9}, "spawn_weight": 0.9, "accessory": &"scarf",
		"hour_weights": {7: 2.5, 8: 2.6, 9: 1.5, 17: 1.5, -1: 0.4}, "mess": 0.05, "description": "On the way to work. Coffee, now."})
	s._arch("student", "Students", {"group_min": 1, "group_max": 3, "patience": 1.15, "drink_chance": 0.6, "spend": 0.85, "tip": 0.6,
		"recipe_weights": {"latte": 1.6, "muffin": 1.6, "pizza": 1.6, "soda": 1.4, "fries": 1.3, "hot_chocolate": 1.5, "smoothie": 1.5, "bagel": 1.2, "parfait": 1.1, "cheesecake": 1.2, "garlic_bread": 1.5, "lemonade": 1.4, "gelato": 1.2, "pizza_slice": 2.0, "calzone": 1.3}, "mess": 0.35, "spawn_weight": 0.8,
		"accessory": &"glasses", "hour_weights": {10: 1.4, 14: 1.6, 15: 1.6, 16: 1.4, 20: 1.4, 21: 1.4, -1: 0.6},
		"description": "Small budgets, big tables, in no hurry."})
	s._arch("sports_fans", "Sports Fans", {"group_min": 2, "group_max": 4, "patience": 0.9, "drink_chance": 0.95,
		"recipe_weights": {"beer": 2.5, "wings": 2.2, "pizza": 1.6, "fries": 1.3, "garlic_bread": 1.4, "pizza_slice": 1.5, "calzone": 1.4, "ale": 1.8, "onion_rings": 1.6, "nachos": 2.0, "corn_dog": 1.6, "fried_ice_cream": 1.0}, "mess": 0.6, "spawn_weight": 0.8, "accessory": &"jersey",
		"outfit_colors": PackedColorArray([Color("d9483b"), Color("3d7fd1")]), "hour_weights": {18: 1.6, 19: 2.4, 20: 2.4, 21: 1.6, -1: 0.4},
		"description": "Here for the big game. Wings, pints and noise."})
	s._arch("night_owls", "Night Owls", {"group_min": 1, "group_max": 2, "patience": 1.2, "drink_chance": 1.0, "tip": 1.2,
		"recipe_weights": {"beer": 1.6, "fries": 1.4, "soda": 0.8, "ale": 1.8, "onion_rings": 1.3, "nachos": 1.4, "mint_fizz": 1.4, "corn_dog": 1.4, "fried_ice_cream": 1.2, "sunset": 1.6, "brownie": 1.3}, "spawn_weight": 0.6, "accessory": &"bandana",
		"hour_weights": {21: 1.5, 22: 2.4, 23: 2.6, -1: 0.3}, "description": "Late-night regulars. Easygoing, good tippers."})
	s._arch("critic", "Food Critic", {"group_min": 1, "group_max": 1, "patience": 0.9, "drink_chance": 0.7, "strictness": 0.35,
		"reputation_weight": 4.0, "tip": 2.0, "min_reputation": 2.5, "min_day": 3, "spawn_weight": 0.12, "accessory": &"beret",
		"recipe_weights": {"tomato_soup": 1.2, "club_sandwich": 1.2, "apple_pie": 1.3, "cheesecake": 1.4, "affogato": 1.3, "bruschetta": 1.4, "tiramisu": 1.5, "mint_fizz": 1.3, "sunset": 1.3, "fried_ice_cream": 1.3},
		"description": "Rare. Notices everything. One review can change your week."})
