class_name DessertStand
extends MenuStation
## A cake stand with a long knife. Set a whole baked pie or cake on it, hold
## USE to cut it into slices, then serve a slice onto each plate. A whole
## bake a machine delivers is cut by the stand's slicing guide, slowly.


func cake() -> FoodItem:
	return batch()


func _baked(c: FoodItem) -> bool:
	return c.def.cook_profile == null or c.stage() >= c.def.cook_profile.perfect_stage


func query(actor: Node, verb: int) -> Dictionary:
	var held: Item = actor.held()
	var c := cake()
	if verb == GameConst.Verb.GRAB:
		if held is FoodItem and held.def.cut_work > 0.0 and c == null:
			if not _baked(held as FoodItem):
				return {"label": "Bake it first", "blocked": true}
			return {"label": "Put it on the stand"}
		if held is DishItem and can_fill(held):
			return {"label": label_for_fill()}
		if held == null and c and c.needs_cutting() and out_slot().item == null:
			return {"label": "Pick up %s" % c.display_name()}
		return {}
	if verb == GameConst.Verb.USE and c:
		if held is DishItem and can_fill(held):
			return {"label": label_for_fill()}
		if held == null and c.needs_cutting():
			return {"label": "Cut into %d slices" % c.def.portions, "hold": true, "progress": c.chop / c.def.cut_work, "anim": CharacterRig.Anim.CHOP}
		if held == null and c.portions_left() > 0:
			return {"label": "Hold a plate to serve a slice", "blocked": true}
	return {}


func perform(actor: Node, verb: int, delta: float) -> bool:
	var held: Item = actor.held()
	var c := cake()
	if verb == GameConst.Verb.GRAB:
		if held is FoodItem and held.def.cut_work > 0.0 and c == null and _baked(held as FoodItem):
			wslot().put(actor.take_held())
			held.bump()
			held.mark_dirty()
			machine_fed = false
			Audio.play_at(&"putdown", fixture.global_position)
			fixture.mark_dirty()
			return true
		if held is DishItem and can_fill(held):
			return ready_batch().give_portion(held)
		if held == null and c and c.needs_cutting():
			actor.hold(wslot().take())
			Audio.play_at(&"pickup", fixture.global_position)
			fixture.mark_dirty()
			return true
		return false
	if held is DishItem and can_fill(held):
		return ready_batch().give_portion(held)
	if held == null and c and c.needs_cutting():
		var speed: float = actor.get("work_speed") if actor.get("work_speed") != null else 1.0
		_cut(c, delta * speed * stat_mul(&"chop_speed"))
		return true
	return false


func _cut(c: FoodItem, amount: float) -> void:
	c.chop += amount
	if int(c.chop * 4.0) != int((c.chop - amount) * 4.0):
		Audio.play_at(&"chop_%d" % randi_range(1, 3), fixture.global_position, -3.0)
	if c.chop >= c.def.cut_work:
		c.chop = 0.0
		c.cut = true
		c.left = c.def.portions
		c.rebuild_visual()
		Audio.play_at(&"ding", fixture.global_position, -4.0)
	c.mark_dirty()


func auto_insert(it: Item) -> bool:
	if it is FoodItem and it.def.cut_work > 0.0 and cake() == null and _baked(it as FoodItem) and fixture.is_working():
		wslot().put(it)
		it.mark_dirty()
		machine_fed = true
		fixture.mark_dirty()
		return true
	return super.auto_insert(it)


func server_tick(delta: float) -> void:
	var c := cake()
	if c and c.needs_cutting() and machine_fed and fixture.is_working():
		_cut(c, delta * auto_speed)
	var d := parked()
	var b := ready_batch()
	if d and d.contents.is_empty() and b and RecipeManager.can_add_food(d, b.def.portion_item):
		b.give_portion(d)
		fixture.mark_dirty()
	release_finished()


## A machine may park a plate before the cake is cut: it gets a slice later.
func accepts_dish(dish: DishItem) -> bool:
	var c := cake()
	return dish.is_empty_clean() and c != null and c.def.portions > 0 and RecipeManager.can_start("plate", c.def.portion_item)


func status_text() -> String:
	var c := cake()
	if c == null:
		return "Put a whole baked pie or cake on it"
	if c.needs_cutting():
		return "Hold USE to cut %s" % c.def.display_name.to_lower()
	return "%d slices left" % c.portions_left()
