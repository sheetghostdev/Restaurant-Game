class_name IceCreamFreezer
extends MenuStation
## A chest freezer with a tub of ice cream in it. Hold USE with a dish (or
## empty hands) to scoop. Out of the freezer, ice cream melts: a scoop on a
## plate slumps and is ruined in under a minute, and a tub left out goes
## soft. GRAB a fresh tub to load it. Machines can load tubs and bring
## dishes; the freezer scoops for them, slowly.

var _scoop := 0.0     ## machine scooping progress


func tub() -> FoodItem:
	return batch()


func query(actor: Node, verb: int) -> Dictionary:
	var held: Item = actor.held()
	var t := tub()
	if verb == GameConst.Verb.GRAB:
		if held is FoodItem and held.matches("tub"):
			if t == null:
				return {"label": "Load the tub"}
			return {"label": "There's a tub in already", "blocked": true}
		if held == null and t and t.spoiled and out_slot().item == null:
			return {"label": "Throw out the melted tub"}
		return {}
	if verb == GameConst.Verb.USE and t:
		if t.spoiled:
			return {"label": "It's melted", "blocked": true}
		return t.use_query(actor)
	return {}


func perform(actor: Node, verb: int, delta: float) -> bool:
	var held: Item = actor.held()
	var t := tub()
	if verb == GameConst.Verb.GRAB:
		if held is FoodItem and held.matches("tub") and t == null:
			wslot().put(actor.take_held())
			held.bump()
			held.mark_dirty()
			Audio.play_at(&"fridge_close", fixture.global_position)
			fixture.mark_dirty()
			return true
		if held == null and t and t.spoiled:
			world().despawn(t)
			Audio.play_at(&"trash", fixture.global_position)
			fixture.mark_dirty()
			return true
		return false
	if t and not t.spoiled:
		return t.use_perform(actor, delta)
	return false


func auto_insert(it: Item) -> bool:
	if it is FoodItem and it.matches("tub") and tub() == null and fixture.is_working():
		wslot().put(it)
		it.mark_dirty()
		fixture.mark_dirty()
		return true
	return super.auto_insert(it)


func on_dish_parked(_dish: DishItem) -> void:
	_scoop = 0.0


func server_tick(delta: float) -> void:
	var dish := parked()
	var t := ready_batch()
	if dish == null or t == null or not fixture.is_working():
		return
	if not RecipeManager.can_add_food(dish, t.def.portion_item):
		release_finished()
		return
	_scoop += delta * auto_speed
	if _scoop >= maxf(t.def.portion_work, 0.1):
		_scoop = 0.0
		t.give_portion(dish)
		release_finished()
		fixture.mark_dirty()


## A dish a machine brought is done once it holds a scoop.
func is_finished(dish: DishItem) -> bool:
	for id in dish.content_ids():
		var d := Content.item(id)
		if d and d.melt_seconds > 0.0:
			return true
	return tub() == null and not dish.contents.is_empty()


func status_text() -> String:
	var t := tub()
	if t == null:
		return "Load a tub of ice cream"
	if t.spoiled:
		return "Melted: GRAB to throw it out"
	return "%d scoops left" % t.portions_left()
