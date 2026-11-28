class_name BufferShelf
extends Machine
## A little holding rack for a line: takes items from behind or the sides,
## keeps up to four, and lets them out of the front first in, first out. It
## soaks up bursts so one slow station doesn't stall everything upstream.
## Slot 0 is the oldest (next out); new items go on the first free slot.

@export var travel_time := 0.8:
	get: return travel_time / stat_mul(&"belt_speed")

var t := 0.0


func _ready() -> void:
	super._ready()
	takes_input = true


func held_count() -> int:
	var n := 0
	for s in fixture.slots:
		if s.item:
			n += 1
	return n


func capacity() -> int:
	return fixture.slots.size()


func machine_tick(delta: float) -> void:
	if not check_working():
		return
	var s := fixture.slot(0)
	if s.item == null:
		_settle()
	if s.item == null:
		t = 0.0
		set_status(Lamp.IDLE, "Empty: waiting for things to hold")
		return
	t = minf(t + delta, travel_time)
	if t < travel_time:
		set_status(Lamp.GO, "Holding %d of %d" % [held_count(), capacity()])
		return
	if pass_slot(s, fixture.front_dir()):
		t = 0.0
		_settle()
		set_status(Lamp.GO, "Holding %d of %d" % [held_count(), capacity()])
		fixture.mark_dirty()
	elif held_count() >= capacity():
		set_status(Lamp.STOP, "Full · " + why)
	else:
		set_status(Lamp.IDLE, "Holding %d of %d · %s" % [held_count(), capacity(), why])


## Moves everything down so the oldest item is always in slot 0.
func _settle() -> void:
	var items: Array[Item] = []
	for s in fixture.slots:
		if s.item:
			items.push_back(s.item)
	for i in fixture.slots.size():
		var s := fixture.slots[i]
		var want: Item = items[i] if i < items.size() else null
		if s.item != want and want != null:
			s.put(want)
			want.mark_dirty()


func _from_front(from: Vector2i) -> bool:
	return from != Automation.NO_CELL and side_of(from) == fixture.front_dir()


func machine_insert(it: Item, from: Vector2i) -> bool:
	if _from_front(from):
		return false
	for s in fixture.slots:
		if s.item == null:
			if not s.can_hold(it):
				return false
			s.put(it)
			it.mark_dirty()
			fixture.mark_dirty()
			return true
	return false


func refuse_reason(it: Item, from: Vector2i) -> String:
	if _from_front(from):
		return "faces me: it takes things from behind or the side"
	if held_count() >= capacity():
		return "is full"
	if it and not fixture.slot(0).accepts_item(it):
		return "can't hold that"
	return "is full"


func has_room(from: Vector2i) -> bool:
	return not _from_front(from) and held_count() < capacity()


func machine_extract(_to: Vector2i) -> Item:
	var s := fixture.slot(0)
	if s.item == null:
		return null
	var it := s.take()
	_settle()
	fixture.mark_dirty()
	return it


func machine_peek() -> String:
	var s := fixture.slot(0)
	return Automation.kind_key(s.item) if s.item else ""


func output_cells() -> Array[Vector2i]:
	return [fixture.front_cell()]


## Players take the oldest item and put things on the next free spot.
func query(actor: Node, verb: int) -> Dictionary:
	if verb != GameConst.Verb.GRAB:
		return super.query(actor, verb)
	var held: Item = actor.held()
	if held == null:
		var s := fixture.slot(0)
		return {"label": "Pick up %s" % s.item.display_name()} if s.item else {}
	if held_count() < capacity() and fixture.slot(0).accepts_item(held):
		return {"label": "Put on the shelf"}
	return {}


func perform(actor: Node, verb: int, delta: float) -> bool:
	if verb != GameConst.Verb.GRAB:
		return super.perform(actor, verb, delta)
	var held: Item = actor.held()
	if held == null:
		var it := machine_extract(Automation.NO_CELL)
		if it == null:
			return false
		actor.hold(it)
		it.mark_dirty()
		Audio.play_at(&"pickup", fixture.global_position)
		return true
	var put: Item = actor.take_held()
	if machine_insert(put, Automation.NO_CELL):
		Audio.play_at(&"putdown", fixture.global_position)
		return true
	actor.hold(put)
	return false
