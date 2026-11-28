class_name AutoOutput
extends Machine
## Gives a working station (the auto-chopper) a status lamp, and has it drop
## finished food onto a line part in front of it: a belt, bridge, splitter,
## sorter, buffer shelf or hopper. It never pushes onto a plain counter, so a
## chopper used by hand keeps its food until someone takes it.

@export var slot_index := 0


func _ready() -> void:
	super._ready()
	takes_input = false   # what goes in is decided by the station's own slot


func _proc() -> Processor:
	return fixture.get_component("Processor") as Processor


func machine_tick(_delta: float) -> void:
	if not check_working():
		return
	var s := fixture.slot(slot_index)
	if s == null or s.item == null:
		set_status(Lamp.IDLE, "Waiting for something to chop")
		return
	var p := _proc()
	if p and p.work_item() == s.item:
		set_status(Lamp.GO, "Chopping %s" % s.item.display_name().to_lower())
		return
	var front := neighbour(fixture.front_dir())
	var m := Automation.machine_of(front)
	if m == null or not m.carries():
		set_status(Lamp.WAIT, "Done: take it, or put a belt in front of me")
		return
	if pass_slot(s, fixture.front_dir()):
		set_status(Lamp.GO, "Done")
		fixture.mark_dirty()


func output_cells() -> Array[Vector2i]:
	return [fixture.front_cell()]


## Processor's "Auto-chop 40%" is shown while it works; this covers the rest.
func status_text() -> String:
	return why
