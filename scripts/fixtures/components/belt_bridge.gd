class_name BeltBridge
extends Machine
## Two lines crossing without mixing. The low lane carries items from behind
## out of the front, like a belt. The high lane carries items that arrive
## from a side straight across, out of the other side.

@export var travel_time := 1.1:
	get: return travel_time / stat_mul(&"belt_speed")
@export var low_slot := 0
@export var high_slot := 1

var t_low := 0.0
var t_high := 0.0
## World direction the item on the high lane is heading.
var high_dir := Vector2i.ZERO


func _ready() -> void:
	super._ready()
	takes_input = true


func machine_tick(delta: float) -> void:
	if not check_working():
		return
	var lo := fixture.slot(low_slot)
	var hi := fixture.slot(high_slot)
	var busy := false
	var stuck := ""
	if lo.item:
		busy = true
		t_low = minf(t_low + delta, travel_time)
		if t_low >= travel_time:
			if pass_slot(lo, fixture.front_dir()):
				t_low = 0.0
				fixture.mark_dirty()
			else:
				stuck = "Low lane: " + why
	else:
		t_low = 0.0
	if hi.item:
		busy = true
		if high_dir == Vector2i.ZERO:
			high_dir = world_dir(Vector2i(-1, 0))
		t_high = minf(t_high + delta, travel_time)
		if t_high >= travel_time:
			if pass_slot(hi, high_dir, 1, "beside"):
				t_high = 0.0
				fixture.mark_dirty()
			else:
				stuck = "High lane: " + why
	else:
		t_high = 0.0
	if stuck != "":
		set_status(Lamp.STOP, stuck)
	elif busy:
		set_status(Lamp.GO, "Carrying")
	else:
		set_status(Lamp.WAIT, "Waiting for something to carry")


## Which lane `from` feeds: "low", "high" or "" (the front: refused).
func _lane(from: Vector2i) -> String:
	var d := side_of(from)
	if d == Vector2i.ZERO or d == -fixture.front_dir():
		return "low"
	if d == fixture.front_dir():
		return ""
	return "high"


func machine_insert(it: Item, from: Vector2i) -> bool:
	var lane := _lane(from)
	if lane == "":
		return false
	var s := fixture.slot(low_slot if lane == "low" else high_slot)
	if s.item != null or not s.can_hold(it):
		return false
	s.put(it)
	it.mark_dirty()
	if lane == "high":
		high_dir = -side_of(from)
		t_high = 0.0
	else:
		t_low = 0.0
	fixture.mark_dirty()
	return true


func refuse_reason(it: Item, from: Vector2i) -> String:
	var lane := _lane(from)
	if lane == "":
		return "faces me: bridges take things from behind or the side"
	var s := fixture.slot(low_slot if lane == "low" else high_slot)
	if it and s.item == null and not s.can_hold(it):
		return "can't carry that"
	return "is full"


func has_room(from: Vector2i) -> bool:
	var lane := _lane(from)
	if lane == "":
		return false
	return fixture.slot(low_slot if lane == "low" else high_slot).item == null


## Arms can lift things off the low lane once they reach the end.
func machine_extract(_to: Vector2i) -> Item:
	var lo := fixture.slot(low_slot)
	if lo.item and t_low >= travel_time:
		t_low = 0.0
		return lo.take()
	return null


func machine_peek() -> String:
	var lo := fixture.slot(low_slot)
	return Automation.kind_key(lo.item) if lo.item and t_low >= travel_time else ""


func output_cells() -> Array[Vector2i]:
	return [fixture.front_cell()]


func _process(_delta: float) -> void:
	if fixture == null:
		return
	var lo := fixture.slot(low_slot)
	var hi := fixture.slot(high_slot)
	if lo and lo.item:
		lo.position.z = lerpf(-0.4, 0.4, clampf(t_low / maxf(travel_time, 0.01), 0.0, 1.0))
	if hi and hi.item and high_dir != Vector2i.ZERO:
		# The high lane runs along local X; head toward high_dir.
		var f := fixture.front_dir()
		var left := Vector2i(f.y, -f.x)
		var sgn := 1.0 if high_dir == left else -1.0
		hi.position.x = lerpf(-0.4, 0.4, clampf(t_high / maxf(travel_time, 0.01), 0.0, 1.0)) * sgn


func get_state() -> Dictionary:
	var d := super.get_state()
	if high_dir != Vector2i.ZERO:
		d["h"] = [high_dir.x, high_dir.y]
	return d


func set_state(d: Dictionary) -> void:
	super.set_state(d)
	var h = d.get("h", [])
	high_dir = Vector2i(int(h[0]), int(h[1])) if h is Array and h.size() >= 2 else Vector2i.ZERO
