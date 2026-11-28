class_name MenuPages
## Recipe-book pages for the Pizza Parlor and Bar & Grill dishes whose steps
## the generic page (RecipeBook.recipe_rows) can't tell from the item data: a
## calzone is filled, folded on the board, then baked; onion rings are sliced,
## coated, then fried; a tiramisu is layered, then chilled. Everything else
## (toast, pasta, gelato, brownies, drinks from a tap) is built by the book
## from the data as usual. Package C2, docs/dev/MENUS.md.
##
## A row is {"steps": [{icon, text, plus?}, ...], "extra"?: bool}; icons are
## "item:", "cooked:", "station:", "model:" and "recipe:" keys for IconRenderer.


static func _it(id: StringName, text := "", plus := false) -> Dictionary:
	return {"icon": "item:%s" % id, "text": text if text != "" else Content.display_name(id), "plus": plus}


static func _cooked(id: StringName, text := "", plus := false) -> Dictionary:
	return {"icon": "cooked:%s" % id, "text": text if text != "" else Content.display_name(id), "plus": plus}


static func _st(fixture: StringName, text: String) -> Dictionary:
	return {"icon": "station:%s" % fixture, "text": text}


static func _plate() -> Dictionary:
	return {"icon": "model:plate", "text": "Build it on a plate"}


static func _result(r: RecipeDef) -> Dictionary:
	return {"icon": "recipe:%s" % r.id, "text": r.display_name}


static func _chop(raw: StringName, cut: StringName) -> Array:
	return [_it(raw), _st(&"cutting_board", "Chop"), _it(cut)]


## The page for `r`, or [] when the generic one does the job.
static func rows_for(r: RecipeDef) -> Array:
	match r.id:
		&"calzone":
			return [
				{"steps": [_it(&"calzone_base"), _it(&"cheese", "", true), _it(&"pepperoni", "", true), _it(&"calzone_open", "Filled dough")]},
				{"steps": [_it(&"calzone_open", "Filled dough"), _st(&"dough_board", "Hold USE: fold"), _it(&"calzone", "Calzone"),
					_st(&"oven", "Bake: Golden"), _result(r)]}]
		&"tiramisu":
			return [
				{"steps": [{"icon": "model:plate", "text": "Stack in order"}, _cooked(&"ladyfingers", "1. Sponge fingers"),
					_cooked(&"mascarpone", "2. Mascarpone", true), _cooked(&"cocoa_dust", "3. Cocoa dust", true)]},
				{"steps": [_result(r), _st(&"chiller", "Chill until Set"), _result(r)]}]
		&"onion_rings":
			var rows := [{"steps": _chop(&"onion", &"onion_sliced") + [_st(&"batter_station", "Hold USE: coat"), _it(&"onion_rings", "Battered")]}]
			rows.push_back({"steps": [_it(&"onion_rings", "Battered"), _st(&"fryer", "Fry: Golden"), _cooked(&"onion_rings", "Onion rings")]})
			return rows
		&"corn_dog":
			return [
				{"steps": [_it(&"sausage"), _st(&"batter_station", "Hold USE: coat"), _it(&"corn_dog", "Battered")]},
				{"steps": [_it(&"corn_dog", "Battered"), _st(&"fryer", "Fry: Golden"), _cooked(&"corn_dog", "Corn dog")]},
				{"steps": [_it(&"dip"), {"text": "No cooking: just plate it"}], "extra": true}]
		&"fried_ice_cream":
			return [
				{"steps": [_it(&"vanilla_tub"), {"icon": "station:ice_cream_freezer", "text": "Hold USE: scoop"}, _it(&"vanilla_scoop", "Melts fast!")]},
				{"steps": [_it(&"vanilla_scoop", "Scoop"), _st(&"batter_station", "Hold USE: coat"), _it(&"fried_scoop", "Battered")]},
				{"steps": [_it(&"fried_scoop", "Battered"), _st(&"fryer", "Flash-fry: Crisp"), _cooked(&"fried_scoop", "Fried ice cream")]},
				{"steps": [_it(&"fudge"), {"text": "No cooking: just plate it"}], "extra": true}]
		&"nachos":
			return [
				{"steps": [_plate(), _it(&"tortilla_chips"), _it(&"nacho_cheese", "", true)]},
				{"steps": [_it(&"jalapeno"), _st(&"cutting_board", "Chop"), _it(&"jalapeno_sliced", "Sliced jalapeno")], "extra": true},
				{"steps": [_st(&"broiler", "Broil: Melted"), _result(r)]}]
	return []


## The two rows of a shaken drink's batch: put the ingredients in and hold
## USE to shake; then strain it out into clean glasses while the ice is cold.
static func shaker_rows(batch: ItemDef, id: StringName) -> Array:
	var add := []
	var seen := {}
	for ing in batch.made_of:
		if seen.has(ing):
			continue
		seen[ing] = true
		var n := batch.made_of.count(ing)
		add.push_back({"icon": "item:%s" % ing, "text": ("%d × %s" % [n, Content.display_name(ing)]) if n > 1 else Content.display_name(ing), "plus": not add.is_empty()})
	add.push_back(_st(&"cocktail_shaker", "Hold USE: shake"))
	var serve := [
		{"icon": "cooked:%s" % batch.id, "text": "Makes %d" % batch.portions},
		{"icon": "model:glass", "text": "Strain it out while it's Ice-cold"},
		{"icon": "cooked:%s" % id, "text": Content.display_name(id)}]
	return [{"steps": add}, {"steps": serve}]
