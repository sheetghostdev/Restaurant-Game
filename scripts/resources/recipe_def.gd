class_name RecipeDef
extends Resource
## A menu item. Plates are matched against recipes by their contents:
## required ⊆ contents ⊆ required ∪ optional (an id listed twice is needed
## twice). See docs/dev/MENUS.md for adding a dish.

@export var id: StringName
@export var display_name := ""
@export var short_name := ""                      ## Shown on order tickets; display_name if empty.
@export_enum("plate", "mug") var container := "plate"
@export var required: Array[StringName] = []
@export var optional: Array[StringName] = []
@export var price := 10.0
@export var extra_price := 1.0                    ## Added per optional extra a guest asks for.
@export var menu_weight := 1.0                    ## Base popularity.
@export var eat_time := 10.0                      ## Seconds a customer spends eating it.
@export var unlock_day := 1                       ## Can't be learned before this day.
@export var icon_color := Color.WHITE
## Plate layout override (a plate_style name, see ItemDef.plating). Empty:
## the ingredients decide (the bun makes a burger stack).
@export var plating := ""
@export var prep_steps: PackedStringArray = []
@export_multiline var description := ""
@export_group("Menu")
## Which part of the meal it is. Guests order mains (and starters) first,
## sometimes add a starter, and some tables come back for dessert.
@export_enum("main", "starter", "dessert", "drink") var course := "main"
@export var learn_price := 0.0                    ## Cookbook price; starters of a restaurant cost nothing.
@export var learn_stars := 0.0                    ## Reputation needed before it can be learned.
@export var needs: Array[StringName] = []         ## Appliances (fixture ids) the dish is made with.
## The required items must go on in exactly this order (a layered sandwich).
@export var layered := false
@export var fill_model: StringName                ## Drink surface in a mug once it is this dish (latte foam).


func ticket_name() -> String:
	return short_name if short_name != "" else display_name


func is_dessert() -> bool:
	return course == "dessert"


## How many of `x` the dish may hold at most.
func _cap(x: StringName) -> int:
	return required.count(x) + optional.count(x)


## True if a dish with `contents` (item ids) satisfies this recipe.
func is_satisfied_by(contents: Array) -> bool:
	if layered:
		if contents.size() != required.size():
			return false
		for i in contents.size():
			if StringName(contents[i]) != required[i]:
				return false
		return true
	for r in required:
		if contents.count(r) < required.count(r):
			return false
	for c in contents:
		if contents.count(c) > _cap(c):
			return false
	return true


## True if `contents` could still become this recipe by adding more items.
func is_partial(contents: Array) -> bool:
	if layered:
		if contents.size() > required.size():
			return false
		for i in contents.size():
			if StringName(contents[i]) != required[i]:
				return false
		return true
	for c in contents:
		if contents.count(c) > _cap(c):
			return false
	return true


## The next item a layered dish needs on top of `contents` (empty when done
## or not layered).
func next_layer(contents: Array) -> StringName:
	if not layered or contents.size() >= required.size():
		return &""
	return required[contents.size()]
