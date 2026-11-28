class_name Grabber
extends Machine
## A robotic arm: takes one item from the fixture behind it and puts it on
## the fixture in front. Pulls single units out of crates, so an arm in
## front of a shelf becomes an ingredient dispenser. The long arm reaches two
## cells each way (over a counter or a belt); the smart arm only picks up
## what its filter allows. Arms never take what nothing in front could hold.

@export var interval := 1.4:
	get: return interval / stat_mul(&"arm_speed")   # hook: F4
@export var arm_path: NodePath
## How many cells away it picks up and puts down (1, or 2 for the long arm).
@export var reach := 1
## Height the gripper carries things at (the long arm carries them high, over
## whatever stands in between).
@export var hold_height := 0.5

var t := 0.0
var _arm: Node3D
var _swing := 0.0


func _ready() -> void:
	super._ready()
	takes_input = true
	if not arm_path.is_empty():
		_arm = get_node_or_null(arm_path)


func machine_tick(delta: float) -> void:
	if not check_working():
		return
	var s := fixture.primary_slot()
	t += delta
	var front_d := fixture.front_dir()
	if s.item:
		if t < interval:
			set_status(Lamp.GO, "Moving %s" % Automation.kind_name(Automation.kind_key(s.item)).to_lower())
			return
		if pass_slot(s, front_d, reach):
			t = 0.0
			_swing = 1.0
			Audio.play_at(&"grabber", fixture.global_position, -6.0)
			Audio.play_at(&"arm_move", fixture.global_position, -12.0)  # hook: W1
			set_status(Lamp.GO, "Working")
			fixture.mark_dirty()
		return
	var back := neighbour(-front_d, reach)
	var front := neighbour(front_d, reach)
	if back == null:
		set_status(Lamp.STOP, missing_text(-front_d, reach, "behind"))
		return
	if front == null:
		set_status(Lamp.STOP, missing_text(front_d, reach))
		return
	if t < interval:
		return
	var key := Automation.peek_key(back)
	if key == "":
		set_status(Lamp.IDLE, "Waiting for %s" % (Automation.with_article(filter) if filter != "" else "something behind me"))
		return
	if not passes(key):
		set_status(Lamp.IDLE, "Waiting for %s" % Automation.with_article(filter))
		return
	var drop_from := fixture.cell + front_d * (reach - 1)
	if not Automation.has_room(front, drop_from):
		set_status(Lamp.WAIT, Automation.refusal(front, null, "in front", drop_from))
		return
	var got := Automation.try_extract(back, fixture.cell - front_d * (reach - 1), filter)
	if got == null:
		set_status(Lamp.IDLE, "Waiting for %s" % (Automation.with_article(filter) if filter != "" else "something behind me"))
		return
	s.put(got)
	got.mark_dirty()
	t = interval * 0.5
	_swing = -1.0
	Audio.play_at(&"grabber", fixture.global_position, -8.0, 1.2)
	Audio.play_at(&"arm_move", fixture.global_position, -14.0)  # hook: W1
	set_status(Lamp.GO, "Moving %s" % Automation.kind_name(Automation.kind_key(got)).to_lower())
	fixture.mark_dirty()


## Arms pick things up themselves: nothing is handed to them, and they keep
## hold of what they carry.
func machine_insert(_it: Item, _from: Vector2i) -> bool:
	return false


func refuse_reason(_it: Item, _from: Vector2i) -> String:
	return "picks things up by itself"


func carries() -> bool:
	return false


func output_cells() -> Array[Vector2i]:
	return [fixture.cell + fixture.front_dir() * reach]


func _process(delta: float) -> void:
	if _arm == null or fixture == null:
		return
	var s := fixture.primary_slot()
	# The arm reaches toward -Z (the back) at yaw 0 and swings to the front
	# (yaw PI) while carrying something.
	var target := PI if s.item else 0.0
	_arm.rotation.y = lerp_angle(_arm.rotation.y, target, clampf(delta * 7.0, 0, 1))
	s.position = Vector3(0, hold_height, 0) + Vector3(0, 0, -0.6 * reach).rotated(Vector3.UP, _arm.rotation.y)
