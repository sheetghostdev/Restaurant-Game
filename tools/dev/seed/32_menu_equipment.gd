extends RefCounted
## Seed module: the appliances the cookbook's dishes are made on (package C1,
## docs/dev/MENUS.md). Each is a 1 x 1 counter-height station: buy it from
## the Equipment tab and place it in the kitchen, or swap it into a station
## slot. Run in name order by tools/dev/content_seed.gd.


static func run(s) -> void:
	var A := "res://scenes/appliances/"
	s._fixture("soup_pot", "Soup Pot", A + "soup_pot.tscn", "appliance", 120.0,
		"Tomatoes and milk make four bowls of soup. It heats by itself: hold USE to stir when it bubbles, or it boils over.",
		{"can_break": true, "powered": true, "collision_height": 1.1})
	s._fixture("milk_pan", "Milk Pan", A + "milk_pan.tscn", "appliance", 80.0,
		"Milk and cocoa make two mugs of hot chocolate. Stir it before it boils over.",
		{"powered": true, "collision_height": 0.95})
	s._fixture("blender", "Blender", A + "blender.tscn", "appliance", 110.0,
		"Load it, then hold USE to blend: you're holding the lid on. Pours two shakes or smoothies.",
		{"can_break": true, "powered": true, "collision_height": 1.3})
	s._fixture("ice_cream_freezer", "Ice Cream Freezer", A + "ice_cream_freezer.tscn", "appliance", 150.0,
		"Keeps a tub of ice cream frozen. Hold USE to scoop. Scoops melt fast once they're out.",
		{"can_break": true, "powered": true})
	s._fixture("dessert_stand", "Dessert Stand", A + "dessert_stand.tscn", "appliance", 60.0,
		"Set a whole baked pie or cake on it and hold USE to cut it into six slices.",
		{"collision_height": 1.0})
	s._fixture("toaster", "Toaster", A + "toaster.tscn", "appliance", 60.0,
		"Two slots. Drop bread or bagels in and press the lever: it pops up golden.",
		{"can_break": true, "powered": true, "collision_height": 1.05})
	s._fixture("waffle_iron", "Waffle Iron", A + "waffle_iron.tscn", "appliance", 130.0,
		"Pour in batter; when it beeps, press USE to flip it or the bottom burns.",
		{"can_break": true, "powered": true, "collision_height": 1.05})
