class_name WasherOutput
extends Machine
## Gives the dishwasher a status lamp and lets it hand its clean dishes on:
## once a cycle is done it puts them, plates and cups in separate stacks,
## onto a line part in front of it (a belt, splitter, sorter, buffer shelf).
## With a plain counter or nothing in front the dishes stay inside for
## someone (or an arm) to take. Package A3.

@export var interval := 0.8


var t := 0.0


func _ready() -> void:
	super._ready()
	takes_input = false   # the dishwasher's own rules decide what goes in


func _dw() -> Dishwasher:
	return fixture.get_component("Dishwasher") as Dishwasher


func machine_tick(delta: float) -> void:
	if not check_working():
		return
	var dw := _dw()
	if dw == null:
		return
	match dw.state:
		Dishwasher.State.RUNNING:
			set_status(Lamp.GO, "Washing")
			return
		Dishwasher.State.LOADING:
			if dw.total() == 0:
				set_status(Lamp.IDLE, "Waiting for dirty dishes")
			elif dw.fed_t >= 0.0:
				set_status(Lamp.GO, "Loading · starts by itself")
			else:
				set_status(Lamp.WAIT, "Loaded by hand: press USE to start", true)
			return
	t += delta
	if t < interval:
		return
	t = 0.0
	var front := neighbour(fixture.front_dir())
	var m := Automation.machine_of(front)
	if m == null or not m.carries():
		set_status(Lamp.WAIT, "Clean: take them out, or put a belt in front of me")
		return
	if not m.has_room(fixture.cell):
		set_status(Lamp.WAIT, "Clean · " + Automation.refusal(front, null, "in front", fixture.cell))
		return
	var pile := dw.auto_extract() as DishItem
	if pile == null:
		return
	if hand_to(fixture.front_dir(), pile):
		set_status(Lamp.GO, "Handing out clean dishes")
		Audio.play_at(&"dish_clink", fixture.global_position, -6.0)
		return
	if is_instance_valid(pile) and not pile.is_queued_for_deletion():
		dw.take_back(pile)


## A line part in front takes the clean dishes away (staff needn't).
func has_line() -> bool:
	var m := Automation.machine_of(neighbour(fixture.front_dir()))
	return m != null and m.carries()


func output_cells() -> Array[Vector2i]:
	return [fixture.front_cell()]


## The dishwasher's own line ("Washing… 40%") comes first; this covers the rest.
func status_text() -> String:
	return why
