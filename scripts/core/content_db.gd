extends Node
## Autoload "Content": indexes every data resource under res://resources.
##
## Drop a new .tres (ItemDef, RecipeDef, FixtureDef, ...) anywhere under
## res://resources and it becomes available by id — no code changes needed.

const ROOT := "res://resources"

var items := {}
var supplies := {}
var recipes := {}
var fixtures := {}
var archetypes := {}
var expansions := {}
var room_types := {}
var staff := {}
var upgrades := {}
var blueprints := {}
var events := {}
var formats := {}
var locations := {}

var _loaded := false


func _ready() -> void:
	load_all()


func load_all() -> void:
	if _loaded:
		return
	_loaded = true
	_scan(ROOT)
	_link_blueprints()


func _scan(dir_path: String) -> void:
	var d := DirAccess.open(dir_path)
	if d == null:
		push_warning("Content: cannot open %s" % dir_path)
		return
	d.list_dir_begin()
	var n := d.get_next()
	while n != "":
		var path := dir_path.path_join(n)
		if d.current_is_dir():
			if not n.begins_with("."):
				_scan(path)
		else:
			# Exported builds list remapped/converted resources with suffixes.
			if n.ends_with(".remap"):
				path = path.trim_suffix(".remap")
			if path.ends_with(".tres") or path.ends_with(".res"):
				_register(load(path))
		n = d.get_next()


func _register(r: Resource) -> void:
	if r == null:
		return
	if r is ItemDef:
		items[r.id] = r
	elif r is SupplyDef:
		supplies[r.id] = r
	elif r is RecipeDef:
		recipes[r.id] = r
	elif r is FixtureDef:
		fixtures[r.id] = r
	elif r is CustomerArchetype:
		archetypes[r.id] = r
	elif r is ExpansionDef:
		expansions[r.id] = r
	elif r is RoomTypeDef:
		room_types[r.id] = r
	elif r is StaffDef:
		staff[r.id] = r
	elif r is UpgradeDef:
		upgrades[r.id] = r
	elif r is BlueprintDef:
		blueprints[r.id] = r
	elif r is EventDef:
		events[r.id] = r
	elif r is RestaurantFormatDef:
		formats[r.id] = r
	elif r is LocationDef:
		locations[r.id] = r


## Plans and the parts they unlock point at each other: a fixture is gated
## by its own `blueprint`, or by any plans that list it in `unlocks`.
func _link_blueprints() -> void:
	for b in sorted_values(blueprints):
		var bp := b as BlueprintDef
		for fid in bp.unlocks:
			var fd := fixture(fid)
			if fd == null:
				push_warning("Content: blueprint %s unlocks unknown fixture %s" % [bp.id, fid])
			elif fd.blueprint == &"":
				fd.blueprint = bp.id
	for f in sorted_values(fixtures):
		var fd2 := f as FixtureDef
		if fd2.blueprint == &"":
			continue
		var owner: BlueprintDef = blueprints.get(fd2.blueprint)
		if owner == null:
			push_warning("Content: %s needs unknown blueprint %s" % [fd2.id, fd2.blueprint])
		elif not owner.unlocks.has(fd2.id):
			owner.unlocks.push_back(fd2.id)


func blueprint(id: StringName) -> BlueprintDef:
	return blueprints.get(id)


func upgrade(id: StringName) -> UpgradeDef:
	return upgrades.get(id)


func item(id: StringName) -> ItemDef:
	return items.get(id)


func recipe(id: StringName) -> RecipeDef:
	return recipes.get(id)


func fixture(id: StringName) -> FixtureDef:
	return fixtures.get(id)


func supply(id: StringName) -> SupplyDef:
	return supplies.get(id)


func supply_for_item(item_id: StringName) -> SupplyDef:
	for s in supplies.values():
		if s.item_id == item_id:
			return s
	return null


func room_type(id: StringName) -> RoomTypeDef:
	return room_types.get(id)


func archetype(id: StringName) -> CustomerArchetype:
	return archetypes.get(id)


func display_name(id: StringName) -> String:
	for table in [items, recipes, fixtures, supplies]:
		if table.has(id):
			return table[id].display_name
	return String(id).capitalize()


## The raw ingredient a component comes from (sliced tomato -> tomato,
## fries -> potato, coffee -> beans). What the menu board strikes off.
func base_ingredient(id: StringName) -> StringName:
	var d := item(id)
	if d and d.made_from != &"":
		return d.made_from
	for other in items.values():
		if (other as ItemDef).chop_into == id:
			return other.id
	return id


## Everything raw that `id` is made from: one ingredient usually, but
## several for food baked in batches (a muffin: flour and an egg).
func base_ingredients(id: StringName) -> Array[StringName]:
	for other in items.values():
		var b := other as ItemDef
		if b.portion_item == id and b.portions > 0 and not b.ingredients().is_empty():   # hook: C1
			var out: Array[StringName] = []
			for m in b.ingredients():   # hook: C1 (station batches)
				for raw in base_ingredients(m):
					if not out.has(raw):
						out.push_back(raw)
			return out
	return [base_ingredient(id)]


## Raw ingredients used by a format's menu, in menu order (menu board rows).
func menu_ingredients(format: RestaurantFormatDef) -> Array[StringName]:
	var out: Array[StringName] = []
	for rid in RecipeManager.menu_ids(format):   # hook: C1 (the chosen menu)
		var r := recipe(rid)
		if r == null:
			continue
		for c in r.required + r.optional:
			for b in base_ingredients(c):
				if not out.has(b):
					out.push_back(b)
	return out


## Recipes on the menu of a format, sorted by price.
func menu_for(format: RestaurantFormatDef, day: int) -> Array[RecipeDef]:
	var out: Array[RecipeDef] = []
	for id in RecipeManager.menu_ids(format):   # hook: C1 (the chosen menu)
		var r: RecipeDef = recipes.get(id)
		if r and r.unlock_day <= day:
			out.push_back(r)
	out.sort_custom(func(a, b): return a.price < b.price)
	return out


## What the supplier sells a restaurant of this format, sorted by id.
func supplies_for(format: RestaurantFormatDef) -> Array:
	if format == null or format.supplies.is_empty():
		return sorted_values(supplies)
	var out := []
	# The running restaurant only buys what today's menu uses. # hook: C1
	var need := menu_ingredients(format) if format.id == RecipeManager.menu_format else ([] as Array[StringName])   # hook: C1
	for id in format.supplies:
		var s: SupplyDef = supplies.get(id)
		if s and (need.is_empty() or need.has(s.item_id)):   # hook: C1
			out.push_back(s)
	out.sort_custom(func(a, b): return String(a.id) < String(b.id))
	return out


func sorted_values(table: Dictionary) -> Array:
	var arr := table.values()
	arr.sort_custom(func(a, b): return String(a.id) < String(b.id))
	return arr
