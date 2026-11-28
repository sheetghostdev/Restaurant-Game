extends RefCounted
## Seed module: dishes and drinks.
## Run in name order by tools/dev/content_seed.gd; `s` is the seed tool,
## which offers the helpers (_item, _fixture, _recipe, ...).


static func run(s) -> void:
	s._recipe("burger", "Classic Burger", "plate", ["bun", "patty"], ["lettuce_chopped", "tomato_sliced"], 11.0, 1.3, 12.0, "burger", Pal.BUN,
		["Grill a patty until medium", "Put a bun on a plate", "Add the patty", "(Optional) add lettuce or tomato"], 1, "Burger")
	s._recipe("fries", "Crispy Fries", "plate", ["fries"], [], 5.0, 1.0, 8.0, "fries", Pal.FRIES,
		["Cut a potato on the cutting board", "Fry until crispy", "Plate it"], 1, "Fries")
	s._recipe("salad", "Garden Salad", "plate", ["lettuce_chopped", "tomato_sliced"], [], 8.0, 0.6, 9.0, "salad", Pal.LETTUCE,
		["Chop lettuce", "Slice a tomato", "Plate both"], 1, "Salad")
	s._recipe("coffee", "Coffee", "mug", ["coffee"], [], 4.0, 1.0, 6.0, "drink", Pal.COFFEE,
		["Put a clean mug under the coffee machine", "Take it when it's just right"])
	s._recipe("latte", "Latte", "mug", ["coffee", "milk"], [], 5.0, 0.9, 7.0, "drink", Color("e0c39a"),
		["Pour milk into a clean mug", "Put it under the coffee machine", "Take it when it's just right"])
	s._recipe("croissant", "Croissant", "plate", ["croissant"], ["jam"], 4.0, 1.0, 6.0, "generic", Color("e0a050"),
		["Bake a croissant in the oven until golden", "Plate it", "(Optional) add jam"])
	s._recipe("muffin", "Muffin", "plate", ["muffin"], [], 4.0, 0.8, 5.0, "generic", Color("b07440"),
		["Put flour and an egg in the mixing bowl", "Hold USE to whisk a tray of batter", "Bake the tray in the oven until golden", "USE the tray to take a muffin onto a plate"])
	s._recipe("pizza", "Pizza", "plate", ["dough", "sauce", "cheese"], ["pepperoni", "mushroom_sliced"], 13.0, 1.4, 13.0, "generic", Color("e2604a"),
		["Put dough on a plate", "Add sauce and cheese", "(Optional) pepperoni or sliced mushrooms", "Bake the plate in the oven until golden"])
	s._recipe("soda", "Soda", "mug", ["soda"], [], 3.0, 1.0, 5.0, "drink", Color("7a3a2a"),
		["Put a clean glass under the soda fountain", "Take it when it's full"])
	s._recipe("beer", "Beer", "mug", ["beer"], [], 6.0, 1.2, 8.0, "drink", Color("e8b04a"),
		["Put a clean glass under the beer tap", "Take it when it's full (not foaming over)"])
	s._recipe("wings", "Chicken Wings", "plate", ["wings"], ["dip"], 10.0, 1.3, 11.0, "generic", Color("d06a32"),
		["Fry wings until crispy", "Plate them", "(Optional) add dip"], 1, "Wings")
