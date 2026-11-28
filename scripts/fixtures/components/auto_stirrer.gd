class_name AutoStirrer
extends Machine
## A paddle on a stand that faces a soup pot or a milk pan and stirs it for
## the kitchen. It holds a simmering pot back from the boil, so a machine
## line can keep ladling from it; it never makes the pot go faster, waits
## while it heats, and can't save a pot that has already boiled over. Doing
## it by hand is free; this costs a cell beside the pot and power.

@export var paddle_path: NodePath

var _paddle: Node3D
var _stirring := false


func _ready() -> void:
	super._ready()
	if not paddle_path.is_empty():
		_paddle = get_node_or_null(paddle_path)


func pot() -> SimmerPot:
	var f := neighbour(fixture.front_dir())
	return f.get_component("SimmerPot") as SimmerPot if f else null


func machine_tick(delta: float) -> void:
	if not check_working():
		_set_stirring(false)
		return
	var fd := fixture.front_dir()
	var f := neighbour(fd)
	if f == null:
		_set_stirring(false)
		set_status(Lamp.STOP, missing_text(fd))
		return
	var p := f.get_component("SimmerPot") as SimmerPot
	if p == null:
		_set_stirring(false)
		set_status(Lamp.STOP, "Face me to a soup pot or a milk pan")
		return
	var what := p.machine_stir(delta)
	_set_stirring(what == "stirring")
	match what:
		"stirring":
			set_status(Lamp.GO, "Stirring: holding it at a simmer")
		"simmering":
			set_status(Lamp.GO, "Watching the pot: it's simmering")
		"heating":
			set_status(Lamp.IDLE, "Waiting for the pot to heat up")
		"over":
			set_status(Lamp.STOP, "It boiled over: tip the pot out (GRAB it)")
		_:
			set_status(Lamp.IDLE, "Waiting for something in the pot")


func _set_stirring(on: bool) -> void:
	if on != _stirring:
		_stirring = on
		fixture.mark_dirty()


func output_cells() -> Array[Vector2i]:
	return []


func _process(delta: float) -> void:
	if _paddle == null or fixture == null:
		return
	_paddle.rotation.y += delta * (7.0 if _stirring else (1.2 if lamp == Lamp.GO else 0.0))


func get_state() -> Dictionary:
	var d := super.get_state()
	if _stirring:
		d["s"] = true
	return d


func set_state(d: Dictionary) -> void:
	super.set_state(d)
	_stirring = bool(d.get("s", false))
