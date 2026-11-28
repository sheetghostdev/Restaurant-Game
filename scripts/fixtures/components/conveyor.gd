class_name Conveyor
extends Machine
## A belt: carries whatever sits on it to the fixture it faces, which takes it
## by the normal rules. Takes items from behind and from either side (feeding
## into a belt's side merges two lines), never from its front. The model bends
## into a corner when its only feed comes from one side.

@export var travel_time := 1.1:
	get: return travel_time / (stat_mul(&"belt_speed") * _extra_speed())   # hook: F4, U1
@export var cleats_path: NodePath
@export var model_path: NodePath = ^"../Model"

var t := 0.0
## Local side the item on the belt came in from: (0,-1) behind, (±1,0) a side.
var entry := Vector2i(0, -1)
var _jammed := false
var _vis_t := 0.0
var _cleats: Node3D
var _model: ProceduralModel
var _shape_epoch := -1
var _shape := &""
var _inserting := false

const MODELS := {&"straight": &"belt", &"left": &"belt_curve_l", &"right": &"belt_curve_r"}


func _ready() -> void:
	super._ready()
	takes_input = true
	if not cleats_path.is_empty():
		_cleats = get_node_or_null(cleats_path)
	_model = get_node_or_null(model_path) as ProceduralModel
	_hook_slot.call_deferred()


## A kind of belt with its own upgrade overrides this (the dining belt). # hook: U1
func _extra_speed() -> float:
	return 1.0


## Something put on the belt by hand starts from the middle.
func _hook_slot() -> void:
	var s := fixture.primary_slot() if fixture else null
	if s and not s.item_changed.is_connected(_on_item_changed):
		s.item_changed.connect(_on_item_changed)


func _on_item_changed(s: ItemSlot) -> void:
	if s.item and not _inserting and Net.is_authority():
		entry = Vector2i.ZERO
		_vis_t = 0.0


func ready_to_pass() -> bool:
	return t >= travel_time


func machine_tick(delta: float) -> void:
	var s := fixture.primary_slot()
	if not check_working():
		return
	if _jammed:
		set_status(Lamp.STOP, "Jammed: hold USE to clear it")
		return
	if s.item == null:
		t = 0.0
		set_status(Lamp.IDLE, "Waiting for something to carry")
		return
	t = minf(t + delta, travel_time)
	if t < travel_time:
		set_status(Lamp.GO, "Carrying %s" % Automation.kind_name(Automation.kind_key(s.item)).to_lower())
		return
	if pass_slot(s, fixture.front_dir()):
		t = 0.0
		set_status(Lamp.GO, "Carrying")
		fixture.mark_dirty()


# -----------------------------------------------------------------------------
# Taking items
# -----------------------------------------------------------------------------

func _local_side(from: Vector2i) -> Vector2i:
	var d := side_of(from)
	if d == Vector2i.ZERO:
		return Vector2i(0, 0)
	var f := fixture.front_dir()
	var left := Vector2i(f.y, -f.x)
	return Vector2i(d.x * left.x + d.y * left.y, d.x * f.x + d.y * f.y)


func machine_insert(it: Item, from: Vector2i) -> bool:
	var s := fixture.primary_slot()
	if _jammed or s.item != null or not s.can_hold(it):
		return false
	var side := _local_side(from)
	if side == Vector2i(0, 1):
		return false   # never from the front: two belts head to head would ping-pong
	_inserting = true
	s.put(it)
	_inserting = false
	it.mark_dirty()
	entry = side
	t = 0.0
	_vis_t = 0.0
	fixture.mark_dirty()
	return true


func refuse_reason(it: Item, from: Vector2i) -> String:
	if _jammed:
		return "is jammed"
	if _local_side(from) == Vector2i(0, 1):
		return "faces me: belts only take things from behind or the side"
	if fixture.primary_slot().item != null:
		return "is full"
	if it and not fixture.primary_slot().can_hold(it):
		return "can't carry that"
	return "is full"


func has_room(from: Vector2i) -> bool:
	return not _jammed and fixture.primary_slot().item == null and _local_side(from) != Vector2i(0, 1)


## Arms take an item off the belt once it reaches the end.
func machine_extract(_to: Vector2i) -> Item:
	var s := fixture.primary_slot()
	if s.item == null or not ready_to_pass():
		return null
	t = 0.0
	return s.take()


func machine_peek() -> String:
	var s := fixture.primary_slot()
	if s.item == null or not ready_to_pass():
		return ""
	return Automation.kind_key(s.item)


# -----------------------------------------------------------------------------
# Look
# -----------------------------------------------------------------------------

## Which neighbours feed this belt: {"back": bool, "left": bool, "right": bool}.
func feeds() -> Dictionary:
	var out := {"back": false, "left": false, "right": false}
	var names := {Vector2i(0, -1): "back", Vector2i(1, 0): "left", Vector2i(-1, 0): "right"}
	for local in names:
		var d := world_dir(local)
		var n := neighbour(d)
		if n == null:
			continue
		for c in n.components:
			if c is Machine and fixture.cell in (c as Machine).output_cells():
				out[names[local]] = true
	return out


## Straight, or bent into a corner when fed from exactly one side.
func shape() -> StringName:
	var f := feeds()
	if f["back"] or f["left"] == f["right"]:
		return &"straight"
	return &"left" if f["left"] else &"right"


func _process(delta: float) -> void:
	if fixture == null:
		return
	var r := registry()
	if r and r.epoch != _shape_epoch and not fixture.lifted:
		_shape_epoch = r.epoch
		var sh := shape()
		if sh != _shape:
			_shape = sh
			if _model:
				_model.model_key = MODELS[sh]
			if _cleats:
				_cleats.visible = sh == &"straight"
	var s := fixture.primary_slot()
	var moving := s.item != null and fixture.is_working() and not _jammed
	if moving:
		_vis_t = minf(_vis_t + delta, travel_time)
	else:
		_vis_t = 0.0 if s.item == null else _vis_t
	var k := _vis_t / travel_time
	var start := Vector3(entry.x, 0, entry.y) * 0.38
	if entry == Vector2i(0, -1):
		s.position = Vector3(0, s.position.y, lerpf(-0.38, 0.38, k))
	elif entry == Vector2i.ZERO:
		s.position = Vector3(0, s.position.y, lerpf(0.0, 0.38, k))
	else:
		# Fed from a side: slide in to the middle, then turn toward the front.
		var p := start.lerp(Vector3.ZERO, minf(k * 2.0, 1.0)) if k < 0.5 else Vector3(0, 0, lerpf(0.0, 0.38, (k - 0.5) * 2.0))
		s.position = Vector3(p.x, s.position.y, p.z)
	if _cleats and moving and _cleats.visible:
		for c in _cleats.get_children():
			var n := c as Node3D
			n.position.z = fposmod(n.position.z + delta * 0.7 / maxf(travel_time / 1.1, 0.2) + 0.5, 1.0) - 0.5
	Audio.loop(fixture, &"conveyor_loop", moving, -12.0)


# -----------------------------------------------------------------------------
# Jams
# -----------------------------------------------------------------------------

func blocks_function() -> bool:
	return _jammed


func query(actor: Node, verb: int) -> Dictionary:
	if _jammed and verb == GameConst.Verb.USE:
		return {"label": "Clear jam", "hold": true, "anim": CharacterRig.Anim.REPAIR}
	return super.query(actor, verb)


func perform(actor: Node, verb: int, delta: float) -> bool:
	if _jammed and verb == GameConst.Verb.USE:
		_jammed = false
		Audio.play_at(&"unjam", fixture.global_position)  # hook: W1
		fixture.mark_dirty()
		return true
	return super.perform(actor, verb, delta)


func jam() -> void:
	_jammed = true
	set_status(Lamp.STOP, "Jammed: hold USE to clear it")
	Audio.play_at(&"jam", fixture.global_position, -4.0)  # hook: W1
	if fixture.world and fixture.world.fx: fixture.world.fx.alert(fixture.global_position + Vector3(0, 0.8, 0), &"jam", 10.0)   # hook: V2 (an arrow at the screen edge if it's off screen)
	fixture.mark_dirty()


func is_jammed() -> bool:
	return _jammed


func check_working() -> bool:
	if _jammed:
		set_status(Lamp.STOP, "Jammed: hold USE to clear it")
		return false
	return super.check_working()


func get_state() -> Dictionary:
	var d := super.get_state()
	if _jammed:
		d["j"] = true
	if entry != Vector2i(0, -1):
		d["e"] = [entry.x, entry.y]
	return d


func set_state(d: Dictionary) -> void:
	super.set_state(d)
	_jammed = d.get("j", false)
	var e = d.get("e", [0, -1])
	entry = Vector2i(int(e[0]), int(e[1])) if e is Array and e.size() >= 2 else Vector2i(0, -1)
