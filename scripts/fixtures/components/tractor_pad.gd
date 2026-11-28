class_name TractorPad
extends Machine
## The Orbital Galley's tractor pad: a magnetic plate that pulls loose things
## lying or floating near it (within RANGE, in the same room) onto itself and
## hands them on out of its front, onto a belt or into a hopper. When gravity
## hiccups and the galley floor drifts with dropped food, a pad by the line
## gathers it back up. It never pulls through a wall, never takes rubbish or
## boxed equipment, and needs power.

const RANGE := 2.6
const LOOK_EVERY := 0.4

@export var pull_time := 0.7
@export var rings_path: NodePath

var t := 0.0
var _look := 0.0
var _pulling: Item
var _from := Vector3.ZERO
var _rings: Node3D


func _ready() -> void:
	super._ready()
	takes_input = true
	if not rings_path.is_empty():
		_rings = get_node_or_null(rings_path)


func machine_tick(delta: float) -> void:
	if not check_working():
		return
	var s := fixture.primary_slot()
	var fd := fixture.front_dir()
	if s.item:
		t += delta
		if t < pull_time:
			set_status(Lamp.GO, "Pulling in %s" % s.item.display_name().to_lower())
			return
		if neighbour(fd) == null:
			set_status(Lamp.STOP, missing_text(fd))
			return
		if pass_slot(s, fd):
			t = 0.0
			set_status(Lamp.GO, "Gathered something up")
			fixture.mark_dirty()
		return
	_look -= delta
	if _look > 0.0:
		return
	_look = LOOK_EVERY
	var it := nearest_loose()
	if it == null:
		set_status(Lamp.IDLE, "Waiting for something loose nearby")
		return
	_from = it.global_position
	s.put(it)
	it.mark_dirty()
	t = 0.0
	_pulling = it
	Audio.play_at(&"whoosh", fixture.global_position, -10.0, 0.7)
	fixture.mark_dirty()
	set_status(Lamp.GO, "Pulling in %s" % it.display_name().to_lower())


## The nearest loose item it may pull: in reach, in the same room, not
## rubbish or a box of equipment.
func nearest_loose() -> Item:
	var w := world()
	if w == null:
		return null
	var room := w.grid.room_index(fixture.cell)
	var best: Item = null
	var best_d := RANGE * RANGE
	var here := fixture.global_position
	for it in w.loose_items():
		var i := it as Item
		if i == null or i.is_queued_for_deletion() or i is PackageItem or i is TrashItem:
			continue
		var d := Vector2(i.global_position.x - here.x, i.global_position.z - here.z).length_squared()
		if d > best_d:
			continue
		if w.grid.room_index(GameConst.world_to_cell(i.global_position)) != room:
			continue
		best = i
		best_d = d
	return best


func machine_insert(_it: Item, _from: Vector2i) -> bool:
	return false


func refuse_reason(_it: Item, _from: Vector2i) -> String:
	return "only pulls in loose things by itself"


func machine_extract(_to: Vector2i) -> Item:
	var s := fixture.primary_slot()
	if s.item == null or t < pull_time:
		return null
	t = 0.0
	fixture.mark_dirty()
	return s.take()


func machine_peek() -> String:
	var s := fixture.primary_slot()
	return Automation.kind_key(s.item) if s.item and t >= pull_time else ""


func carries() -> bool:
	return false


func _process(delta: float) -> void:
	if fixture == null:
		return
	if _rings:
		_rings.rotation.y += delta * (3.0 if fixture.primary_slot().item else 0.6)
	var s := fixture.primary_slot()
	if s.item and s.item == _pulling and t < pull_time:
		# Glides in from where it lay.
		var k := clampf(t / pull_time, 0.0, 1.0)
		var local := fixture.to_local(_from)
		s.item.position = (Vector3(local.x, 0.0, local.z) - s.position) * (1.0 - k)
	elif s.item and s.item.position != Vector3.ZERO and t >= pull_time:
		s.item.position = Vector3.ZERO
