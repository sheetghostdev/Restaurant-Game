class_name DishDrop
extends Machine
## A bus tub on a stand where dirty dishes are dropped off: by the busser,
## the waiter, a player, or a belt or arm. It sends them out of its front a
## small stack at a time (never more than STACK, so nothing wobbles and every
## stack fits the dishwasher) onto whatever takes dirty dishes: a belt, the
## dishwasher or a sink. It never throws anything away.

@export var capacity := 20
## Dishes per stack it sends out.
const STACK := 4
@export var interval := 1.0:
	get: return interval / stat_mul(&"belt_speed")

var plates := 0
var mugs := 0
var t := 0.0
var _vis: DishStackVisual


func _ready() -> void:
	super._ready()
	takes_input = true
	_vis = DishStackVisual.new()
	_vis.position = Vector3(0, 0.66, -0.05)
	fixture.add_child.call_deferred(_vis)


func total() -> int:
	return plates + mugs


func machine_tick(delta: float) -> void:
	if not check_working():
		return
	if total() == 0:
		t = 0.0
		set_status(Lamp.IDLE, "Waiting for dirty dishes")
		return
	t = minf(t + delta, interval)
	if t < interval:
		return
	var d := fixture.front_dir()
	var front := neighbour(d)
	if front == null:
		set_status(Lamp.WAIT, "%d dirty dishes · %s" % [total(), missing_text(d).to_lower()])
		return
	var p := mini(plates, STACK)
	var m := mini(mugs, STACK - p)
	if not Serving.takes_dirty(front, p + m, fixture.cell):
		set_status(Lamp.IDLE, "%d dirty dishes · %s" % [total(), Automation.refusal(front, null, "in front", fixture.cell)])
		t = 0.0
		return
	var pile: DishItem = world().spawn_item(&"dishware", {"p": p, "m": m, "dt": true}, {"none": true})
	plates -= p
	mugs -= m
	if hand_to(d, pile):
		t = 0.0
		Audio.play_at(&"dish_stack", fixture.global_position, -8.0)
		set_status(Lamp.GO, "Sending dirty dishes on · %d left" % total())
		fixture.mark_dirty()
		return
	# Refused: the dishes go back in the tub (nothing is lost).
	if is_instance_valid(pile) and not pile.is_queued_for_deletion():
		plates += pile.plates
		mugs += pile.mugs
		world().despawn(pile)
	t = -2.0 * interval   # try again in a while, not every tick
	if total() >= capacity:
		set_status(Lamp.STOP, "Full · " + why)


func _from_front(from: Vector2i) -> bool:
	return from != Automation.NO_CELL and side_of(from) == fixture.front_dir()


func _takes(it: Item) -> bool:
	return it is DishItem and (it as DishItem).dirty and total() + it.count() <= capacity


func machine_insert(it: Item, from: Vector2i) -> bool:
	if _from_front(from) or not _takes(it):
		return false
	plates += (it as DishItem).plates
	mugs += (it as DishItem).mugs
	world().despawn(it)
	Audio.play_at(&"dish_stack", fixture.global_position, -6.0)
	fixture.mark_dirty()
	return true


func refuse_reason(it: Item, from: Vector2i) -> String:
	if _from_front(from):
		return "faces me: it takes dishes from behind or the side"
	if it and not (it is DishItem and (it as DishItem).dirty):
		return "only takes dirty dishes"
	return "is full"


func has_room(from: Vector2i) -> bool:
	return not _from_front(from) and total() < capacity


## Arms can lift a stack out too.
func machine_extract(_to: Vector2i) -> Item:
	if total() == 0:
		return null
	var p := mini(plates, STACK)
	var m := mini(mugs, STACK - p)
	plates -= p
	mugs -= m
	fixture.mark_dirty()
	return world().spawn_item(&"dishware", {"p": p, "m": m, "dt": true}, {"none": true})


func machine_peek() -> String:
	return "dirty" if total() > 0 else ""


func query(actor: Node, verb: int) -> Dictionary:
	if verb != GameConst.Verb.GRAB:
		return super.query(actor, verb)
	var held: Item = actor.held()
	if held is DishItem and (held as DishItem).dirty:
		if total() + held.count() <= capacity:
			return {"label": "Drop off dirty dishes"}
		return {"label": "The dish drop is full", "blocked": true}
	if held == null and total() > 0:
		return {"label": "Take dirty dishes (%d)" % mini(total(), 10)}
	return {}


func perform(actor: Node, verb: int, delta: float) -> bool:
	if verb != GameConst.Verb.GRAB:
		return super.perform(actor, verb, delta)
	var held: Item = actor.held()
	if held is DishItem and (held as DishItem).dirty:
		if not _takes(held):
			return false
		return machine_insert(actor.take_held(), Automation.NO_CELL)
	if held == null and total() > 0:
		var p := mini(plates, 10)
		var m := mini(mugs, 10 - p)
		plates -= p
		mugs -= m
		actor.hold(world().spawn_item(&"dishware", {"p": p, "m": m, "dt": true}, {"none": true}))
		Audio.play_at(&"dish_stack", fixture.global_position)
		fixture.mark_dirty()
		return true
	return false


func _process(_delta: float) -> void:
	if _vis:
		_vis.show_counts(mini(plates, 8), mini(mugs, 6), true)


func get_state() -> Dictionary:
	var d := super.get_state()
	d["p"] = plates
	d["m"] = mugs
	return d


func set_state(d: Dictionary) -> void:
	super.set_state(d)
	plates = int(d.get("p", 0))
	mugs = int(d.get("m", 0))
