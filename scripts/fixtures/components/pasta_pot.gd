class_name PastaPot
extends MenuStation
## A big pot of boiling water with two wire baskets (docs/dev/MENUS.md, "Pizza
## Parlor and Bar"). Drop a nest of spaghetti in a basket (GRAB): it boils by
## itself, Firm, then Al Dente (a ding), then Soft, then Mushy. Hold USE to
## lift the basket and drain it: that stops the cooking, and then the pasta
## can be taken. Drain it too early and it's firm, too late and it's mush.
## A machine drops nests in; the pot lifts a basket by itself the moment it is
## Al Dente, and only drained, cooked pasta comes out.

const SLOTS := [1, 2]
## How long it takes to lift a basket out of the water.
const LIFT_TIME := 0.8
## How high a lifted basket rides above the water.
const LIFT_HEIGHT := 0.16

@export var basket_a_path: NodePath
@export var basket_b_path: NodePath
@export var loop_sound: StringName = &"fryer_loop"

## Slots whose basket is lifted out of the water (the pasta has stopped cooking).
var drained: Array[int] = []
var _lift := {}               ## slot index -> seconds of lifting so far (not saved)
var _last_stage := {}
var _baskets: Array[Node3D] = []
var _rest := {}               ## slot index -> [slot y, basket y]
var _fx_t := 0.0
var _sync_t := 0.0


func _ready() -> void:
	for p in [basket_a_path, basket_b_path]:
		_baskets.push_back(get_node_or_null(p) if not p.is_empty() else null)


func _slots() -> Array[ItemSlot]:
	var out: Array[ItemSlot] = []
	for i in SLOTS:
		var s := fixture.slot(i)
		if s:
			out.push_back(s)
	return out


func _nest(i: int) -> FoodItem:
	var s := fixture.slot(i)
	return s.item as FoodItem if s and s.item is FoodItem and (s.item as FoodItem).can_cook_on(&"boil") else null


func _free_slot(it: Item) -> int:
	for i in SLOTS:
		var s := fixture.slot(i)
		if s and s.can_hold(it):
			return i
	return -1


## The slot of the pasta that is still in the water and furthest along.
func _next_to_lift() -> int:
	var best := -1
	var best_ck := -1.0
	for i in SLOTS:
		var n := _nest(i)
		if n and not drained.has(i) and n.cook > best_ck:
			best = i
			best_ck = n.cook
	return best


## A drained nest ready to leave (any), or -1.
func _first_drained() -> int:
	for i in SLOTS:
		if _nest(i) and drained.has(i):
			return i
	return -1


func query(actor: Node, verb: int) -> Dictionary:
	var held: Item = actor.held()
	if verb == GameConst.Verb.GRAB:
		if held is FoodItem and (held as FoodItem).can_cook_on(&"boil"):
			if _free_slot(held) < 0:
				return {"label": "Both baskets are full", "blocked": true}
			if (held as FoodItem).spoiled:
				return {"label": "That spaghetti has gone off", "blocked": true}
			return {"label": "Drop it in the pot"}
		var d := _first_drained()
		if d >= 0:
			var n := _nest(d)
			if held == null:
				return {"label": "Take %s" % n.display_name()}
			if held is DishItem and held.can_receive(n):
				return {"label": "Add %s" % n.display_name()}
			return {}
		if held == null and _next_to_lift() >= 0:
			return {"label": "Lift the basket first (hold USE)", "blocked": true}
		return {}
	if verb == GameConst.Verb.USE and held == null:
		var i := _next_to_lift()
		if i >= 0 and fixture.is_working():
			var n2 := _nest(i)
			return {"label": "Lift the basket: %s" % n2.def.cook_profile.stage_name(n2.cook), "hold": true,
				"progress": float(_lift.get(i, 0.0)) / LIFT_TIME, "anim": CharacterRig.Anim.CHOP}
	return {}


func perform(actor: Node, verb: int, delta: float) -> bool:
	var held: Item = actor.held()
	if verb == GameConst.Verb.GRAB:
		if held is FoodItem and (held as FoodItem).can_cook_on(&"boil") and not (held as FoodItem).spoiled:
			var i := _free_slot(held)
			if i < 0:
				return false
			_put(i, actor.take_held(), false)
			return true
		var d := _first_drained()
		if d >= 0:
			var n := _nest(d)
			if held == null:
				actor.hold(fixture.slot(d).take())
			elif held is DishItem and held.can_receive(n):
				held.receive(n)
			else:
				return false
			drained.erase(d)
			Audio.play_at(&"pickup", fixture.global_position)
			fixture.mark_dirty()
			return true
		return false
	var i2 := _next_to_lift()
	if held != null or i2 < 0 or not fixture.is_working():
		return false
	var speed: float = actor.get("work_speed") if actor.get("work_speed") != null else 1.0
	_lift[i2] = float(_lift.get(i2, 0.0)) + delta * speed
	if float(_lift[i2]) >= LIFT_TIME:
		_drain(i2)
	return true


func _put(i: int, it: Item, by_machine: bool) -> void:
	fixture.slot(i).put(it)
	it.bump()
	it.mark_dirty()
	drained.erase(i)
	_lift.erase(i)
	_last_stage.erase(i)
	machine_fed = by_machine
	Audio.play_at(&"splash", fixture.global_position, -8.0, 1.3)
	fixture.mark_dirty()


func _drain(i: int) -> void:
	_lift.erase(i)
	if not drained.has(i):
		drained.push_back(i)
	Audio.play_at(&"splash", fixture.global_position, -6.0, 0.8)
	if world():
		world().fx.steam(fixture.global_position + Vector3(0, 1.2, -0.1), 1.3, Color(1, 1, 1, 0.7), true)
	fixture.mark_dirty()


# --- Machines -------------------------------------------------------------------

func auto_refuse(it: Item) -> String:
	if not (it is FoodItem) or not (it as FoodItem).can_cook_on(&"boil"):
		return "only takes spaghetti"
	if _free_slot(it) < 0:
		return "is full"
	return ""


func auto_insert(it: Item) -> bool:
	if auto_refuse(it) != "" or not fixture.is_working() or (it as FoodItem).spoiled:
		return false
	_put(_free_slot(it), it, true)
	return true


## The first drained nest that has reached Al Dente (never raw or firm pasta).
func _deliverable() -> int:
	for i in SLOTS:
		var n := _nest(i)
		if n and drained.has(i) and n.stage() >= n.def.cook_profile.perfect_stage:
			return i
	return -1


func auto_extract() -> Item:
	var i := _deliverable()
	if i < 0:
		return null
	drained.erase(i)
	fixture.mark_dirty()
	return fixture.slot(i).take()


func auto_peek() -> String:
	var i := _deliverable()
	return Automation.kind_key(_nest(i)) if i >= 0 else ""


func auto_keeps(it: Item) -> bool:
	return false


func server_tick(delta: float) -> void:
	if not fixture.is_working():
		return
	for i in SLOTS:
		var n := _nest(i)
		if n == null or drained.has(i):
			continue
		var p := n.def.cook_profile
		var r := p.rate * stat_mul(&"cook_speed")
		if p.stage_index(n.cook) >= p.perfect_stage:
			r *= Difficulty.factor("overcook")
		n.cook += r * delta
		var st := p.stage_index(n.cook)
		if st != int(_last_stage.get(i, -1)):
			if int(_last_stage.get(i, -1)) >= 0:
				if st == p.perfect_stage:
					Audio.play_at(&"ding", fixture.global_position)
					world().fx.sparkle(n.global_position + Vector3(0, 0.15, 0), Color("ffe08a"))
				elif st > p.perfect_stage and p.stage_quality[st] < 0.5:
					Audio.play_at(&"burn_warning", fixture.global_position, -4.0)
			_last_stage[i] = st
			n.refresh_visual()
			n.mark_dirty()
		# A pot a machine fills lifts its own basket at Al Dente.
		if machine_fed and st >= p.perfect_stage:
			_drain(i)
	_sync_t += delta
	if _sync_t > 0.3:
		_sync_t = 0.0
		for i in SLOTS:
			var n2 := _nest(i)
			if n2:
				n2.refresh_visual()
				n2.mark_dirty()


func _process(delta: float) -> void:
	if fixture == null:
		return
	var any := false
	for k in SLOTS.size():
		var i: int = SLOTS[k]
		var s := fixture.slot(i)
		if s == null:
			continue
		if not _rest.has(i):
			_rest[i] = [s.position.y, _baskets[k].position.y if _baskets[k] else 0.0]
		var frac := 1.0 if drained.has(i) else clampf(float(_lift.get(i, 0.0)) / LIFT_TIME, 0.0, 1.0)
		var up := LIFT_HEIGHT * frac
		s.position.y = float(_rest[i][0]) + up
		if _baskets[k]:
			_baskets[k].position.y = float(_rest[i][1]) + up
		var n := _nest(i)
		if n and not drained.has(i):
			any = true
	Audio.loop(fixture, loop_sound, any and fixture.is_working())
	if not any or fixture.world == null or not fixture.is_working():
		return
	_fx_t -= delta
	if _fx_t <= 0.0:
		_fx_t = 0.35
		fixture.world.fx.steam(fixture.global_position + Vector3(0.0, 1.15, -0.1), 0.9, Color(1, 1, 1, 0.55), true)


func status_text() -> String:
	var parts := []
	for i in SLOTS:
		var n := _nest(i)
		if n:
			parts.push_back("%s%s" % [n.def.cook_profile.stage_name(n.cook), " (drained)" if drained.has(i) else ""])
	if parts.is_empty():
		return "Drop spaghetti in, then hold USE to lift the basket at Al Dente"
	return " · ".join(parts)


func get_state() -> Dictionary:
	var d := super.get_state()
	if not drained.is_empty():
		d["dr"] = drained.duplicate()
	return d


func set_state(d: Dictionary) -> void:
	super.set_state(d)
	drained.clear()
	for x in d.get("dr", []):
		drained.push_back(int(x))
