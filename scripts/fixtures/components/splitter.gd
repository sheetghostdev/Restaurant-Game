class_name Splitter
extends Machine
## Takes items from behind and shares them between its outputs (left, front,
## right) in turn, skipping any that is missing or full, so one line can feed
## two or three stations evenly.

@export var travel_time := 0.8:
	get: return travel_time / stat_mul(&"belt_speed")
@export var pointer_path: NodePath

var t := 0.0
## Index into outputs() of the next output to try.
var next := 0
var _pointer: Node3D
var _aim := 0.0

## Output order, in local directions: left, front, right.
const OUTS := [Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0)]


func _ready() -> void:
	super._ready()
	takes_input = true
	if not pointer_path.is_empty():
		_pointer = get_node_or_null(pointer_path)


func machine_tick(delta: float) -> void:
	if not check_working():
		return
	var s := fixture.primary_slot()
	if s.item == null:
		t = 0.0
		set_status(Lamp.WAIT, idle_text())
		return
	t = minf(t + delta, travel_time)
	if t < travel_time:
		set_status(Lamp.GO, "Sharing out")
		return
	_send(s)


## Tries each output in turn, starting from `next`.
func _send(s: ItemSlot) -> void:
	var any := false
	var last_reason := ""
	for k in OUTS.size():
		var i := (next + k) % OUTS.size()
		var d := world_dir(OUTS[i])
		var target := neighbour(d)
		if target == null:
			continue
		any = true
		var it := s.item
		it.detach()
		if Automation.try_insert(target, it, fixture.cell):
			next = (i + 1) % OUTS.size()
			t = 0.0
			Audio.play_at(&"putdown", fixture.global_position, -12.0)
			Audio.play_at(&"splitter_flip", fixture.global_position, -12.0)  # hook: W1
			set_status(Lamp.GO, "Sharing out")
			fixture.mark_dirty()
			return
		if is_instance_valid(it) and it.slot == null:
			s.put(it)
		last_reason = Automation.refusal(target, it, "beside" if OUTS[i].x != 0 else "in front")
	if not any:
		set_status(Lamp.STOP, "Nothing to hand to: put a belt beside or in front of me")
	else:
		set_status(Lamp.STOP, "All my outputs are full" if last_reason == "" else "Every way out is blocked (%s)" % last_reason.to_lower())


func idle_text() -> String:
	return "Waiting for something to share out"


func machine_insert(it: Item, from: Vector2i) -> bool:
	var s := fixture.primary_slot()
	if s.item != null or not s.can_hold(it):
		return false
	if from != Automation.NO_CELL and side_of(from) != -fixture.front_dir():
		return false
	s.put(it)
	it.mark_dirty()
	t = 0.0
	fixture.mark_dirty()
	return true


func refuse_reason(it: Item, from: Vector2i) -> String:
	if from != Automation.NO_CELL and side_of(from) != -fixture.front_dir():
		return "only takes things from behind"
	if fixture.primary_slot().item != null:
		return "is full"
	if it and not fixture.primary_slot().can_hold(it):
		return "can't carry that"
	return "is full"


func has_room(from: Vector2i) -> bool:
	return fixture.primary_slot().item == null and (from == Automation.NO_CELL or side_of(from) == -fixture.front_dir())


func machine_extract(_to: Vector2i) -> Item:
	var s := fixture.primary_slot()
	if s.item == null or t < travel_time:
		return null
	t = 0.0
	return s.take()


func machine_peek() -> String:
	var s := fixture.primary_slot()
	return Automation.kind_key(s.item) if s.item and t >= travel_time else ""


func output_cells() -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for o in OUTS:
		out.push_back(fixture.cell + world_dir(o))
	return out


## Local direction the pointer shows (the output the next item goes to).
func _aim_dir() -> Vector2i:
	return OUTS[next % OUTS.size()]


func _process(delta: float) -> void:
	if _pointer == null or fixture == null:
		return
	var d := _aim_dir()
	var want := atan2(float(d.x), float(d.y))
	_aim = lerp_angle(_aim, want, clampf(delta * 8.0, 0.0, 1.0))
	_pointer.rotation.y = _aim
	var s := fixture.primary_slot()
	if s.item:
		var k := clampf(t / maxf(travel_time, 0.01), 0.0, 1.0)
		s.position = Vector3(0, s.position.y, lerpf(-0.3, 0.0, k))


func get_state() -> Dictionary:
	var d := super.get_state()
	if next != 0:
		d["n"] = next
	return d


func set_state(d: Dictionary) -> void:
	super.set_state(d)
	next = int(d.get("n", 0))
