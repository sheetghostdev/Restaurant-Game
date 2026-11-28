class_name MenuStation
extends FixtureComponent
## Shared rules for the menu appliances (soup pot, milk pan, blender, ice
## cream freezer, dessert stand, toaster, waffle iron; docs/dev/MENUS.md).
##
## Slot 0 of every station is its "out" spot: only the station puts things
## there (a dish a machine fed it, now filled), so the generic machine rules
## (Automation.try_insert / try_extract) can never pull half-made food. The
## station's working slots come after it. Machines talk to stations through
## auto_insert (an ingredient, or an empty dish to fill) and auto_extract
## (finished product only).
##
## A station loaded by a machine also does its own hand work (blending,
## cutting, scooping, pressing the lever), slowly: `auto_speed`.

## Which station kind this is (ItemDef.made_at of what it makes), if it makes
## batches from ingredients.
@export var kind: StringName = &""
@export var work_slot := 1
@export var auto_speed := 0.35

## Ingredients in so far, on the way to a batch.
var added: Array[StringName] = []
## True when a machine loaded it last: it then works by itself.
var machine_fed := false


func out_slot() -> ItemSlot:
	return fixture.slot(0)


func wslot() -> ItemSlot:
	return fixture.slot(work_slot)


## What sits in the working slot, if it is food.
func batch() -> FoodItem:
	var s := wslot()
	return s.item as FoodItem if s and s.item is FoodItem else null


# -----------------------------------------------------------------------------
# Batches made from ingredients (ItemDef.made_of / made_at)
# -----------------------------------------------------------------------------

## Every item made at stations of `k`.
static func products(k: StringName) -> Array[ItemDef]:
	var out: Array[ItemDef] = []
	if k == &"":
		return out
	for d in Content.sorted_values(Content.items):
		if (d as ItemDef).made_at == k and not (d as ItemDef).made_of.is_empty():
			out.push_back(d)
	return out


## What `ids` make here, if they are exactly some product's ingredients.
static func result_for(k: StringName, ids: Array) -> ItemDef:
	for d in products(k):
		if Mixer._same(d.made_of, ids):
			return d
	return null


## Could `id` go in alongside `ids` on the way to something made here?
static func fits(k: StringName, id: StringName, ids: Array) -> bool:
	var want := ids.duplicate()
	want.push_back(id)
	for d in products(k):
		if Mixer._within(want, d.made_of):
			return true
	return false


## What's still missing for the product `added` is heading for.
func missing() -> Array:
	for d in products(kind):
		if Mixer._within(added, d.made_of):
			var left := d.made_of.duplicate()
			for x in added:
				left.erase(x)
			return left
	return []


func can_add(it: Item) -> bool:
	return it is FoodItem and not (it as FoodItem).spoiled and batch() == null and fits(kind, it.def_id, added)


## Puts an ingredient in. Returns the finished product's def once complete
## (the subclass decides when it is made).
func add_ingredient(it: Item, by_machine: bool) -> void:
	added.push_back(it.def_id)
	machine_fed = by_machine
	world().despawn(it)
	Audio.play_at(&"crate_take", fixture.global_position, -2.0, 0.8)
	on_added()
	fixture.mark_dirty()


## Subclasses: an ingredient just went in.
func on_added() -> void:
	pass


## Spawns `d` into the working slot (cook 0).
func make_batch(d: ItemDef) -> FoodItem:
	added.clear()
	var it := world().spawn_item(d.id, {}, {"slot": [fixture.net_id, work_slot]}) as FoodItem
	Audio.play_at(&"ding", fixture.global_position)
	world().fx.sparkle(fixture.global_position + Vector3(0, 1.0, 0), d.color)
	fixture.mark_dirty()
	return it


## A batch that can be served from now: cooked enough, not ruined, cut.
func ready_batch() -> FoodItem:
	var b := batch()
	if b == null or b.def.portions <= 0 or b.portions_left() <= 0 or b.spoiled or b.needs_cutting():
		return null
	if b.def.cook_profile and (b.stage() < b.def.cook_profile.perfect_stage or b.quality() <= 0.0):
		return null
	return b


## Could a portion of the ready batch go onto `dish`?
func can_fill(dish: Item) -> bool:
	var b := ready_batch()
	return b != null and dish is DishItem and RecipeManager.can_add_food(dish as DishItem, b.def.portion_item)


func label_for_fill() -> String:
	var b := ready_batch()
	if b == null:
		return ""
	var pd := Content.item(b.def.portion_item)
	return "%s %s" % [FoodItem.portion_verb(b.def), (pd.display_name if pd else "it").to_lower()]


# -----------------------------------------------------------------------------
# Machines
# -----------------------------------------------------------------------------

## A machine offers `it`: an ingredient goes in; an empty dish is filled and
## waits in the out spot.
func auto_insert(it: Item) -> bool:
	if it == null or not fixture.is_working():
		return false
	if can_add(it):
		add_ingredient(it, true)
		return true
	if it is DishItem and out_slot() and out_slot().item == null and accepts_dish(it as DishItem):
		var park := park_slot()
		if park and park.item != null:
			return false
		(park if park else out_slot()).put(it)
		it.mark_dirty()
		machine_fed = true
		on_dish_parked(it as DishItem)
		release_finished()
		return true
	return false


## Stations that fill a parked dish over time keep it in a third slot until
## it's done (the out spot only ever holds finished food).
func park_slot() -> ItemSlot:
	return fixture.slot(2) if fixture.slots.size() > 2 else null


func parked() -> DishItem:
	var s := park_slot()
	return s.item as DishItem if s and s.item is DishItem else null


## Moves a finished parked dish to the out spot.
func release_finished() -> void:
	var d := parked()
	if d and is_finished(d) and out_slot().item == null:
		out_slot().put(park_slot().take())
		d.mark_dirty()
		fixture.mark_dirty()


## Subclasses: can this dish be parked in the out spot to be filled?
func accepts_dish(dish: DishItem) -> bool:
	return can_fill(dish)


## Subclasses: a machine parked a dish in the out spot. Default: fill it now.
func on_dish_parked(dish: DishItem) -> void:
	var b := ready_batch()
	if b:
		b.give_portion(dish)


## Finished product only: a dish the station filled.
func auto_extract() -> Item:
	var s := out_slot()
	if s and s.item is DishItem and is_finished(s.item as DishItem):
		return s.take()
	return null


## Subclasses may say more; by default a dish with food in it is done.
func is_finished(dish: DishItem) -> bool:
	return not dish.contents.is_empty()


func get_state() -> Dictionary:
	var d := {}
	if not added.is_empty():
		d["a"] = added.map(func(x): return String(x))
	if machine_fed:
		d["m"] = true
	return d


func set_state(d: Dictionary) -> void:
	added.clear()
	for x in d.get("a", []):
		added.push_back(StringName(x))
	machine_fed = bool(d.get("m", false))


func names_of(ids: Array) -> String:
	var out := []
	for id in ids:
		out.push_back(Content.display_name(id).to_lower())
	return " + ".join(out)
