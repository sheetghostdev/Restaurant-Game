class_name DiningBelt
extends Conveyor
## A belt for the dining room: it carries dishes past the tables like any
## belt, and a seated guest who is waiting for exactly the dish going past
## takes it off themselves (CustomerGroup.take_from_belt). The rules
## (docs/dev/MACHINES.md, "Serving and returning"):
##   * only the exact order (same extras), only if it is still eatable;
##   * of everyone who can reach it, the guest who has waited longest gets it:
##     a dish passes a newer order by if an older one sits further along the
##     line (unless it has been stuck for a few seconds);
##   * a dish nobody along the line wants rides on (round and round on a
##     loop) for PARK_AFTER seconds, then turns off onto the first part beside
##     the line that takes it (a buffer shelf, a dish drop, an ordinary belt
##     back to the kitchen). Dirty and empty dishes turn off straight away.
##     With nowhere to park it waits at the end of the line for a waiter or a
##     player to take it off.
## A guest reaches a belt cell from their chair or across their table.

## Seconds a dish nobody on the line wants rides before it is parked.
const PARK_AFTER := 40.0
## Seconds a dish stuck on one cell waits for a longer-waiting guest further on.
const GIVE_AFTER := 3.0
const OFFER_EVERY := 0.25
const LINE_MAX := 48
const DINING_MODELS := {&"belt": &"dining_belt", &"belt_curve_l": &"dining_belt_curve_l", &"belt_curve_r": &"dining_belt_curve_r"}

var _offer_t := 0.0
var _stuck_t := 0.0
var _for := ""          ## "for the red table" while someone on the line wants it
var _line: Array[Fixture] = []
var _line_epoch := -1


func _extra_speed() -> float:   # hook: U1 (Dining Belt Gearbox)
	return stat_mul(&"dining_belt_speed")


func machine_tick(delta: float) -> void:
	var s := fixture.primary_slot()
	if not check_working():
		return
	if s.item == null:
		t = 0.0
		_stuck_t = 0.0
		_for = ""
		set_status(Lamp.IDLE, "Waiting for dishes to carry")
		return
	var it := s.item
	it.set_meta(&"ride", float(it.get_meta(&"ride", 0.0)) + delta)
	t = minf(t + delta, travel_time)
	_stuck_t = _stuck_t + delta if t >= travel_time else 0.0
	_offer_t -= delta
	if _offer_t <= 0.0:
		_offer_t = OFFER_EVERY
		if _offer(it):
			return
		if _park(it):
			return
	if t < travel_time:
		set_status(Lamp.GO, _carry_text(it))
		return
	var front := neighbour(fixture.front_dir())
	if _line_ends_at(front):
		# The end of the line: dishes wait here for a guest (or someone to
		# take them off). Waiting, not broken.
		set_status(Lamp.WAIT, _end_text(it))
		return
	if front.get_component("DiningBelt") != null and front.slot(0).item != null:
		# Dishes queue along a dining belt while guests take theirs: amber.
		set_status(Lamp.IDLE, "Queued behind another dish")
		return
	if pass_slot(s, fixture.front_dir()):
		t = 0.0
		_stuck_t = 0.0
		_for = ""
		set_status(Lamp.GO, "Carrying")
		fixture.mark_dirty()


## Nothing in front that could ever take a dish (empty floor, a wall, a
## plant, a guest's table): this belt is the end of its line.
func _line_ends_at(front: Fixture) -> bool:
	if front == null or front.get_component("SeatingTable") != null:
		return true
	if Automation.machine_of(front) != null or front.primary_slot() != null:
		return false
	for c in front.components:
		if c.has_method("auto_insert"):
			return false
	return true


func _carry_text(it: Item) -> String:
	var n := Automation.kind_name(Automation.kind_key(it)).to_lower()
	return "Carrying %s %s" % [n, _for] if _for != "" else "Carrying %s" % n


func _end_text(it: Item) -> String:
	var n := Automation.kind_name(Automation.kind_key(it)).to_lower()
	if _for != "":
		return "End of the line: %s waits %s" % [n, _for]
	if not Serving.is_finished(it):
		return "End of the line: take the %s off" % n
	return "Nobody here ordered %s: take it off" % n


## Offers a finished dish to the guests who can reach this cell. True if one
## took it.
func _offer(it: Item) -> bool:
	_for = ""
	if not Serving.is_finished(it):
		return false
	var w := world()
	var dish := it as DishItem
	var cands := []
	for e in Serving.wanters(w, dish, true):
		if (e["g"] as CustomerGroup).can_take_from_belt(e["m"], dish):
			cands.push_back(e)
	if cands.is_empty():
		return false
	var line := line_ahead()
	var here: Dictionary = {}
	var on_line: Dictionary = {}
	for e in cands:
		if Serving.can_reach(w, e["m"], fixture.cell):
			if here.is_empty():
				here = e
			on_line = on_line if not on_line.is_empty() else e
			continue
		if on_line.is_empty():
			for f in line:
				if Serving.can_reach(w, e["m"], f.cell):
					on_line = e
					break
	if not on_line.is_empty():
		_for = "for the %s" % (on_line["g"] as CustomerGroup).label().to_lower()
	if here.is_empty():
		return false
	# The longest-waiting guest who can reach it further along gets it first
	# (cands are sorted longest-waiting first), unless the dish is stuck.
	if on_line != here and _stuck_t < GIVE_AFTER:
		return false
	var g := here["g"] as CustomerGroup
	if not g.take_from_belt(here["m"], dish, fixture):
		return false
	t = 0.0
	_stuck_t = 0.0
	_for = ""
	set_status(Lamp.GO, "A guest took %s" % Automation.kind_name(Automation.kind_key(dish)).to_lower())
	fixture.mark_dirty()
	return true


## Turns an unwanted dish off the line onto a part beside it that takes it.
func _park(it: Item) -> bool:
	var finished := Serving.is_finished(it)
	if finished and (_for != "" or float(it.get_meta(&"ride", 0.0)) < PARK_AFTER):
		return false
	for local in [Vector2i(-1, 0), Vector2i(1, 0)]:
		var d := world_dir(local)
		var n := neighbour(d)
		if n == null or n.get_component("DiningBelt") != null:
			continue
		var m := Automation.machine_of(n)
		if m == null or not m.carries() or not m.has_room(fixture.cell):
			continue
		var s := fixture.primary_slot()
		if pass_slot(s, d, 1, "beside"):
			t = 0.0
			_stuck_t = 0.0
			set_status(Lamp.GO, "Parked %s beside me" % Automation.kind_name(Automation.kind_key(it)).to_lower())
			fixture.mark_dirty()
			return true
	return false


## A dish here that should come off by hand: nobody along the line wants
## it and it has nowhere to park (dirty or empty dishes at once, finished
## ones after PARK_AFTER). The Waiter takes these back.
func is_stale() -> bool:
	var it := fixture.primary_slot().item
	if it == null or t < travel_time:
		return false
	if not Serving.is_finished(it):
		return true
	return _for == "" and float(it.get_meta(&"ride", 0.0)) >= PARK_AFTER


## The dining belts after this one, in the order a dish meets them (stops at
## the end of the line or where a loop comes back round).
func line_ahead() -> Array[Fixture]:
	var r := registry()
	var ep := r.epoch if r else -2
	if ep == _line_epoch:
		var ok := true
		for f in _line:
			if not is_instance_valid(f) or f.lifted:
				ok = false
				break
		if ok:
			return _line
	_line_epoch = ep
	_line.clear()
	var seen := {fixture: true}
	var cur: DiningBelt = self
	for i in LINE_MAX:
		var nxt := cur.neighbour(cur.fixture.front_dir())
		if nxt == null or seen.has(nxt):
			break
		var db := nxt.get_component("DiningBelt") as DiningBelt
		if db == null:
			break
		seen[nxt] = true
		_line.push_back(nxt)
		cur = db
	return _line


## A dish arriving from anything but another dining belt starts its ride.
func machine_insert(it: Item, from: Vector2i) -> bool:
	var src := world().grid.fixture_at(from) if from != Automation.NO_CELL and world() else null
	var from_line := src != null and src.get_component("DiningBelt") != null
	if not super.machine_insert(it, from):
		return false
	if not from_line:
		it.set_meta(&"ride", 0.0)
	_offer_t = 0.0
	return true


func _process(delta: float) -> void:
	super._process(delta)
	if _model and DINING_MODELS.has(_model.model_key):
		_model.model_key = DINING_MODELS[_model.model_key]
