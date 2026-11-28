extends RefCounted
## Seed module: dishes and drinks (docs/dev/MENUS.md).
## Run in name order by tools/dev/content_seed.gd; `s` is the seed tool,
## which offers the helpers (_item, _fixture, _recipe, ...).
##
## Every dish names its course. A restaurant's starter menu and cookbook
## (what it can learn, for how much) are in 55_formats.gd.


static func run(s) -> void:
	# --- Starter menus -------------------------------------------------------
	_dish(s, "burger", "Classic Burger", "plate", ["bun", "patty"], ["lettuce_chopped", "tomato_sliced"], 11.0, 1.3, 12.0, Pal.BUN,
		["Grill a patty until medium", "Put a bun on a plate", "Add the patty", "(Optional) add lettuce or tomato"], {"short_name": "Burger"})
	_dish(s, "fries", "Crispy Fries", "plate", ["fries"], [], 5.0, 1.0, 8.0, Pal.FRIES,
		["Cut a potato on the cutting board", "Fry until crispy", "Plate it"], {"short_name": "Fries", "course": "starter"})
	_dish(s, "salad", "Garden Salad", "plate", ["lettuce_chopped", "tomato_sliced"], [], 8.0, 0.6, 9.0, Pal.LETTUCE,
		["Chop lettuce", "Slice a tomato", "Plate both"], {"short_name": "Salad", "course": "starter"})
	# The coffee shop used to earn about half as much per dish as the others
	# for the same work: its prices are up (coffee 4 -> 5, latte 5 -> 7,
	# croissant 4 -> 7, muffin 4 -> 6).
	_dish(s, "coffee", "Coffee", "mug", ["coffee"], [], 5.0, 1.0, 6.0, Pal.COFFEE,
		["Put a clean mug under the coffee machine", "Take it when it's just right"], {"course": "drink"})
	_dish(s, "latte", "Latte", "mug", ["coffee", "milk"], [], 7.0, 0.9, 7.0, Color("e0c39a"),
		["Pour milk into a clean mug", "Put it under the coffee machine", "Take it when it's just right"], {"course": "drink", "fill_model": &"latte_fill"})
	_dish(s, "croissant", "Croissant", "plate", ["croissant"], ["jam"], 7.0, 1.0, 6.0, Color("e0a050"),
		["Bake a croissant in the oven until golden", "Plate it", "(Optional) add jam"])
	_dish(s, "muffin", "Muffin", "plate", ["muffin"], [], 6.0, 0.8, 5.0, Color("b07440"),
		["Put flour and an egg in the mixing bowl", "Hold USE to whisk a tray of batter", "Bake the tray in the oven until golden", "USE the tray to take a muffin onto a plate"])
	_dish(s, "pizza", "Pizza", "plate", ["dough", "sauce", "cheese"], ["pepperoni", "mushroom_sliced"], 13.0, 1.4, 13.0, Color("e2604a"),
		["Put dough on a plate", "Add sauce and cheese", "(Optional) pepperoni or sliced mushrooms", "Bake the plate in the oven until golden"])
	_dish(s, "soda", "Soda", "mug", ["soda"], [], 3.0, 1.0, 5.0, Color("7a3a2a"),
		["Put a clean glass under the soda fountain", "Take it when it's full"], {"course": "drink"})
	_dish(s, "beer", "Beer", "mug", ["beer"], [], 6.0, 1.2, 8.0, Color("e8b04a"),
		["Put a clean glass under the beer tap", "Take it when it's full (not foaming over)"], {"course": "drink"})
	_dish(s, "wings", "Chicken Wings", "plate", ["wings"], ["dip"], 10.0, 1.3, 11.0, Color("d06a32"),
		["Fry wings until crispy", "Plate them", "(Optional) add dip"], {"short_name": "Wings"})

	# --- Diner cookbook ------------------------------------------------------
	_dish(s, "tomato_soup", "Tomato Soup", "plate", ["tomato_soup"], [], 8.0, 1.0, 9.0, Color("d24a30"),
		["Put two tomatoes and a milk in the soup pot", "It heats by itself: hold USE to stir when it bubbles", "Ladle it into a bowl while it simmers"],
		{"short_name": "Soup", "course": "starter", "learn_price": 60.0, "needs": [&"soup_pot"],
		"description": "A pot makes four bowls. Leave it boiling and it goes over the side."})
	_dish(s, "club_sandwich", "Club Sandwich", "plate", ["bread", "cheese", "tomato_sliced", "lettuce_chopped", "bread"], [], 14.0, 1.1, 12.0, Color("e8c078"),
		["Toast two slices of bread", "Stack in order on a plate: toast, cheese, tomato, lettuce, toast"],
		{"short_name": "Club", "layered": true, "learn_price": 100.0, "unlock_day": 2, "needs": [&"toaster"],
		"description": "Built in layers, in the right order."})
	_dish(s, "waffles", "Waffles", "plate", ["waffle"], ["maple_syrup"], 10.0, 1.0, 10.0, Color("e0a24a"),
		["Pour batter into the waffle iron", "When it beeps, press USE to flip it", "Take it out golden", "(Optional) maple syrup"],
		{"learn_price": 90.0, "learn_stars": 1.5, "needs": [&"waffle_iron"], "extra_price": 1.5,
		"description": "Flip the iron when it beeps or the bottom burns."})
	_dish(s, "sundae", "Ice Cream Sundae", "plate", ["ice_cream", "fudge"], [], 8.0, 1.0, 8.0, Color("f6e7c8"),
		["Hold USE at the ice cream freezer to scoop onto a plate", "Add fudge sauce", "Serve it before it melts"],
		{"short_name": "Sundae", "course": "dessert", "learn_price": 80.0, "needs": [&"ice_cream_freezer"],
		"description": "Ice cream melts in under a minute out of the freezer."})
	_dish(s, "apple_pie", "Apple Pie", "plate", ["pie_slice"], ["ice_cream"], 7.0, 1.1, 9.0, Color("d99a55"),
		["Slice apples on a cutting board", "Fill a pie shell with two portions of apple", "Bake the whole pie until golden", "Cut it into six on a dessert stand", "Serve a slice (optional scoop of ice cream)"],
		{"short_name": "Pie", "course": "dessert", "learn_price": 140.0, "unlock_day": 3, "needs": [&"oven", &"dessert_stand"], "extra_price": 2.0,
		"description": "One pie makes six slices. Add a scoop of ice cream if they ask."})
	_dish(s, "milkshake", "Milkshake", "mug", ["milkshake"], [], 7.0, 1.0, 8.0, Color("f4c6d0"),
		["Scoop ice cream into the blender and add milk", "Hold USE to blend: let go and the lid flies off", "Pour it into a clean glass"],
		{"short_name": "Shake", "course": "drink", "learn_price": 80.0, "unlock_day": 2, "needs": [&"blender", &"ice_cream_freezer"],
		"description": "A blender jug pours two."})

	# --- Coffee shop cookbook ------------------------------------------------
	_dish(s, "hot_chocolate", "Hot Chocolate", "mug", ["hot_chocolate"], [], 7.0, 1.0, 7.0, Color("6a3a24"),
		["Put milk and cocoa in the milk pan", "Stir it when it starts to bubble", "Pour it into a clean mug"],
		{"short_name": "Cocoa", "course": "drink", "learn_price": 50.0, "needs": [&"milk_pan"],
		"description": "A pan pours two mugs, and boils over if you leave it."})
	_dish(s, "smoothie", "Berry Smoothie", "mug", ["smoothie"], [], 8.0, 1.0, 7.0, Color("c8507a"),
		["Put a banana, berries and yogurt in the blender", "Hold USE to blend: let go and the lid flies off", "Pour it into a clean glass"],
		{"course": "drink", "learn_price": 80.0, "needs": [&"blender"],
		"description": "A blender jug pours two."})
	_dish(s, "bagel", "Toasted Bagel", "plate", ["bagel", "cream_cheese"], [], 7.0, 1.0, 7.0, Color("e0b070"),
		["Toast a bagel: drop it in and press the lever", "It pops up golden", "Plate it with cream cheese"],
		{"short_name": "Bagel", "course": "starter", "learn_price": 60.0, "needs": [&"toaster"]})
	_dish(s, "parfait", "Yogurt Parfait", "mug", ["yogurt", "berries", "granola"], [], 8.0, 0.9, 7.0, Color("f3e8ef"),
		["Layer it in a clean glass, in order: yogurt, berries, granola"],
		{"short_name": "Parfait", "course": "starter", "layered": true, "learn_price": 70.0, "unlock_day": 2,
		"description": "Built in layers, in the right order."})
	_dish(s, "cheesecake", "Cheesecake", "plate", ["cheesecake_slice"], ["berries"], 8.0, 1.0, 8.0, Color("fff0d0"),
		["Whisk biscuits, cream cheese and an egg in the mixing bowl", "Bake it until set", "Cut it into six on a dessert stand", "Serve a slice (optional berries)"],
		{"short_name": "Cheesecake", "course": "dessert", "learn_price": 140.0, "learn_stars": 1.5, "needs": [&"dessert_stand"], "extra_price": 1.5,
		"description": "One cake makes six slices."})
	_dish(s, "affogato", "Affogato", "mug", ["ice_cream", "coffee"], [], 8.0, 1.0, 6.0, Color("8a5a3c"),
		["Scoop ice cream into a clean mug", "Put it under the coffee machine", "Serve it before it melts"],
		{"course": "dessert", "learn_price": 90.0, "unlock_day": 3, "needs": [&"ice_cream_freezer"], "fill_model": &"affogato_fill",
		"description": "Hot coffee over cold ice cream: be quick."})
	_menu2_dishes(s)


## The Pizza Parlor and Bar & Grill cookbooks (package C2; docs/dev/MENUS.md,
## "Pizza Parlor and Bar").
static func _menu2_dishes(s) -> void:
	# --- Pizza Parlor cookbook ---------------------------------------------------
	_dish(s, "garlic_bread", "Garlic Bread", "plate", ["ciabatta", "garlic_butter"], [], 7.0, 1.0, 7.0, Color("e8cfa0"),
		["Toast a slice of ciabatta: drop it in and press the lever", "It pops up golden", "Plate it and add garlic butter"],
		{"short_name": "Garlic Bread", "course": "starter", "learn_price": 40.0, "needs": [&"toaster"],
		"description": "Hot, golden and buttery. A quick starter."})
	_dish(s, "lemonade", "Lemonade", "mug", ["lemonade"], [], 6.0, 1.0, 6.0, Color("f4e070"),
		["Put two lemons and sugar in the cocktail shaker", "Hold USE to shake it", "Strain it into a clean glass while the ice is cold"],
		{"course": "drink", "learn_price": 50.0, "unlock_day": 2, "needs": [&"cocktail_shaker"],
		"description": "A shaker pours two. Strain it before the ice melts."})
	_dish(s, "bruschetta", "Bruschetta", "plate", ["ciabatta", "tomato_diced", "basil"], [], 9.0, 0.9, 8.0, Color("d9382c"),
		["Toast ciabatta in the toaster", "Dice a roma tomato on a cutting board", "Plate the toast, then tomato, then basil"],
		{"short_name": "Bruschetta", "course": "starter", "learn_price": 70.0, "unlock_day": 3, "needs": [&"toaster"],
		"description": "Toast, fresh tomato and basil."})
	_dish(s, "gelato", "Gelato", "plate", ["gelato"], [], 8.0, 1.0, 7.0, Color("b8d8a0"),
		["Hold USE at the ice cream freezer to scoop onto a plate", "Serve it before it melts"],
		{"course": "dessert", "learn_price": 90.0, "unlock_day": 4, "needs": [&"ice_cream_freezer"],
		"description": "A scoop of pistachio gelato. It melts in under a minute."})
	_dish(s, "pizza_slice", "Pizza by the Slice", "plate", ["pizza_slice"], [], 6.0, 1.2, 7.0, Color("e8b060"),
		["Put sauce, cheese and pepperoni on a pizza tray", "Bake the whole pizza until golden", "Cut it into six on a dessert stand", "Serve a slice"],
		{"short_name": "Slice", "learn_price": 110.0, "unlock_day": 5, "needs": [&"oven", &"dessert_stand"],
		"description": "One pizza makes six slices: quick to serve, once it is baked and cut."})
	_dish(s, "spaghetti", "Spaghetti", "plate", ["spaghetti", "sauce"], ["cheese"], 14.0, 1.1, 11.0, Color("e0603a"),
		["Drop a spaghetti nest in the pasta pot", "Hold USE to lift the basket when it's Al Dente", "Plate it, add sauce (and cheese if they ask)"],
		{"learn_price": 120.0, "learn_stars": 1.5, "unlock_day": 6, "needs": [&"pasta_pot"], "extra_price": 1.0,
		"description": "Drain it at Al Dente. A minute too long and it's mush."})
	_dish(s, "tiramisu", "Tiramisu", "plate", ["ladyfingers", "mascarpone", "cocoa_dust"], [], 10.0, 0.9, 9.0, Color("c8a070"),
		["Layer on a plate, in order: sponge fingers, mascarpone, cocoa", "Set the plate in the chill cabinet until it is Set", "Serve it before it freezes over"],
		{"short_name": "Tiramisu", "course": "dessert", "layered": true, "learn_price": 140.0, "learn_stars": 2.0, "unlock_day": 8, "needs": [&"chiller"],
		"description": "Built in layers, then chilled until set."})
	_dish(s, "calzone", "Calzone", "plate", ["calzone"], [], 16.0, 1.0, 12.0, Color("e8c070"),
		["Put cheese and pepperoni on a round of calzone dough", "Hold USE on the dough board to fold and seal it", "Bake it until golden", "Plate it"],
		{"learn_price": 160.0, "learn_stars": 2.5, "unlock_day": 10, "needs": [&"dough_board", &"oven"],
		"description": "A folded pizza. Fold it, bake it, and don't let it burn."})

	# --- Bar & Grill cookbook ----------------------------------------------------
	_dish(s, "ale", "Dark Ale", "mug", ["ale"], [], 8.0, 1.1, 8.0, Color("5a2e1a"),
		["Put a clean glass under the ale tap", "Take it when it's full (not foaming over)"],
		{"course": "drink", "learn_price": 60.0, "needs": [&"ale_tap"],
		"description": "Poured from its own tap in a proper stein."})
	_dish(s, "onion_rings", "Onion Rings", "plate", ["onion_rings"], [], 8.0, 1.0, 8.0, Color("e8b858"),
		["Slice an onion on the cutting board", "Hold USE on the batter station to coat the rings", "Fry until golden", "Plate them"],
		{"short_name": "Rings", "course": "starter", "learn_price": 60.0, "unlock_day": 2, "needs": [&"batter_station"],
		"description": "Sliced, coated, fried."})
	_dish(s, "nachos", "Nachos", "plate", ["tortilla_chips", "nacho_cheese"], ["jalapeno_sliced"], 10.0, 1.1, 10.0, Color("f2c94c"),
		["Pile chips on a plate and add the cheese", "(Optional) sliced jalapeno", "Put the plate under the broiler until the cheese melts"],
		{"course": "starter", "learn_price": 80.0, "unlock_day": 3, "needs": [&"broiler"], "extra_price": 1.0,
		"description": "Layered, then melted under the broiler. Don't let it scorch."})
	_dish(s, "mint_fizz", "Mint Fizz", "mug", ["mint_fizz"], [], 9.0, 1.0, 7.0, Color("9ad89a"),
		["Put rum, a lime and mint in the cocktail shaker", "Hold USE to shake it", "Strain it into a clean glass while the ice is cold"],
		{"short_name": "Fizz", "course": "drink", "learn_price": 90.0, "unlock_day": 3, "needs": [&"cocktail_shaker"],
		"description": "A shaker pours two. Strain it before the ice melts."})
	_dish(s, "corn_dog", "Corn Dog", "plate", ["corn_dog"], ["dip"], 11.0, 1.1, 9.0, Color("e8b858"),
		["Hold USE on the batter station to coat a sausage", "Fry until golden", "Plate it (optional dip)"],
		{"learn_price": 90.0, "unlock_day": 4, "needs": [&"batter_station"], "extra_price": 1.0,
		"description": "A sausage in batter, fried on a stick."})
	_dish(s, "fried_ice_cream", "Fried Ice Cream", "plate", ["fried_scoop"], ["fudge"], 9.0, 1.0, 8.0, Color("e0b060"),
		["Scoop vanilla at the ice cream freezer", "Coat the scoop on the batter station", "Flash-fry it: a few seconds only", "Plate it before it melts"],
		{"short_name": "Fried Ice Cream", "course": "dessert", "learn_price": 120.0, "learn_stars": 1.5, "unlock_day": 6,
		"needs": [&"batter_station", &"ice_cream_freezer"], "extra_price": 1.5,
		"description": "Crisp outside, cold inside. The fryer window is only a few seconds."})
	_dish(s, "sunset", "Sunset", "mug", ["sunset"], [], 10.0, 1.0, 7.0, Color("f08a3a"),
		["Put rum, an orange and cherries in the cocktail shaker", "Hold USE to shake it", "Strain it into a clean glass while the ice is cold"],
		{"course": "drink", "learn_price": 110.0, "learn_stars": 1.5, "unlock_day": 6, "needs": [&"cocktail_shaker"],
		"description": "Orange and red in a tall glass."})
	_dish(s, "brownie", "Brownie", "plate", ["brownie"], ["vanilla_scoop"], 8.0, 1.0, 8.0, Color("8a5a40"),
		["Whisk flour, an egg and cocoa in the mixing bowl", "Bake the tray until fudgy", "Cut it into six on a dessert stand", "Serve a brownie (optional scoop of vanilla)"],
		{"course": "dessert", "learn_price": 140.0, "learn_stars": 2.0, "unlock_day": 9, "needs": [&"oven", &"mixing_bowl", &"dessert_stand"], "extra_price": 2.0,
		"description": "One tray makes six. A scoop of ice cream on the side is extra."})


## A RecipeDef. opts: short_name, course, learn_price, learn_stars,
## unlock_day, needs (fixture ids), layered, fill_model, plating,
## extra_price, description.
static func _dish(s, id: String, name: String, cont: String, req: Array, opt: Array, price: float, weight: float, eat: float, color: Color, steps: Array, opts := {}) -> void:
	var r := RecipeDef.new()
	r.id = StringName(id)
	r.display_name = name
	r.container = cont
	var rq: Array[StringName] = []
	for x in req:
		rq.push_back(StringName(x))
	var op: Array[StringName] = []
	for x in opt:
		op.push_back(StringName(x))
	r.required = rq
	r.optional = op
	r.price = price
	r.menu_weight = weight
	r.eat_time = eat
	r.icon_color = color
	r.prep_steps = PackedStringArray(steps)
	for k in opts:
		var v = opts[k]
		if k == "needs":
			var nd: Array[StringName] = []
			for x in v:
				nd.push_back(StringName(x))
			v = nd
		r.set(k, v)
	s._save(r, "res://resources/recipes/%s.tres" % id)
