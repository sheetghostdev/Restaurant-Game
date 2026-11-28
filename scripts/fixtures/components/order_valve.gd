class_name OrderValve
extends Machine
## A gate in a line. It holds what comes down the line and lets it through
## only while the open tickets need it and the line in front isn't already
## holding enough of it, so the kitchen works to order instead of flat out
## and food doesn't pile up and spoil. Takes from behind and the sides like
## a belt, hands on out of its front.
##
## "Needed": the open tickets no finished dish covers yet (MakingRules.
## uncovered), one unit of a raw thing for each part of a dish it goes into
## (a tomato for each portion of tomato slices). "Holding enough": the units
## of it, or of what it becomes, already on the line in front: every belt,
## arm, station and assembler the line reaches (up to REACH parts).

## Seconds an item takes to cross it.
@export var travel_time := 0.8:
	get: return travel_time / stat_mul(&"belt_speed")
@export var gate_path: NodePath

const READ_EVERY := 0.5
const REACH := 24
const SIDES: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]

var t := 0.0
var open := false
var want := 0
var have := 0
var _read_t := 0.0
var _gate: Node3D
var _lift := 0.0
var _end_asm: Assembler


func _ready() -> void:
	super._ready()
	takes_input = true
	if not gate_path.is_empty():
		_gate = get_node_or_null(gate_path)


func machine_tick(delta: float) -> void:
	if not check_working():
		return
	var s := fixture.primary_slot()
	if s.item == null:
		t = 0.0
		_set_open(false)
		set_status(Lamp.WAIT, "Waiting for something to let through")
		return
	t = minf(t + delta, travel_time)
	_read_t -= delta
	if _read_t <= 0.0:
		_read_t = READ_EVERY
		decide(s.item)
	var what := Automation.kind_name(Automation.kind_key(s.item)).to_lower()
	if not open:
		if want <= 0:
			set_status(Lamp.WAIT, "Holding %s: no ticket needs it" % what)
		else:
			set_status(Lamp.WAIT, "Holding %s: %d wanted, %d already on the way" % [what, want, have])
		return
	if t < travel_time:
		set_status(Lamp.GO, "Letting %s through (%d wanted)" % [what, want])
		return
	# The station in front is still busy with the last one (a patty on the
	# grill): waiting, not stuck (hook: X1: it showed red all service).
	var front := neighbour(fixture.front_dir())
	if front and Automation.machine_of(front) == null and front.is_working() and not Automation.has_room(front, fixture.cell):
		set_status(Lamp.WAIT, "Waiting: %s" % Automation.refusal(front, s.item, "in front", fixture.cell).to_lower())
		return
	if pass_slot(s, fixture.front_dir()):
		t = 0.0
		_read_t = 0.0
		have += 1
		_set_open(want > have)
		set_status(Lamp.GO, "Let %s through" % what)
		fixture.mark_dirty()


func _set_open(on: bool) -> void:
	if on != open:
		open = on
		fixture.mark_dirty()


## Works out whether `it` may go through now.
func decide(it: Item) -> void:
	var w := world()
	want = 0
	have = 0
	if w == null:
		_set_open(false)
		return
	var orders := MakingRules.uncovered(w, null, false)
	if it is DishItem:
		var cont := RecipeManager.container_of(it as DishItem)
		for o in orders:
			var r := MakingRules.recipe_of(o["code"])
			if r and r.container == cont:
				want += 1
	elif it is FoodItem:
		for o in orders:
			for comp in MakingRules.needs(o["code"]):
				if MakingRules.relates(it.def_id, comp):
					want += 1
	# Valve Look-ahead lets a few through ahead of the tickets (hook: U1), but
	# never more than the assembler at the end will take (hook: X1).
	var allow := want + slack() if want > 0 else 0
	if want > 0:
		have = downstream(it)
		# An assembler at the end of the line takes only so much at a time
		# (its dish and the next few on its tray): let through no more than
		# it will take, or the rest waits at its door and blocks the belt for
		# everything else (hook: X1).
		if _end_asm and it is FoodItem:
			var cap := 0
			for code in _end_asm.intake_codes():
				for comp in MakingRules.needs(code):
					if MakingRules.station_kind(comp) == "" and MakingRules.relates(it.def_id, comp):
						cap += 1
			want = mini(want, cap)
			allow = mini(allow, cap)
	_set_open(allow > have)


## Units it lets through ahead of the tickets (Valve Look-ahead), so the
## line in front is stocked before the next order lands. # hook: U1
func slack() -> int:
	return int(stat_add(&"valve_slack"))


## How many of `it` (or what it becomes) the line in front already holds.
## Also notes the first assembler the line reaches (`_end_asm`).
func downstream(it: Item) -> int:
	var w := world()
	_end_asm = null
	var seen := {fixture.cell: true}
	var queue: Array[Vector2i] = [fixture.front_cell()]
	var n := 0
	var visits := 0
	while not queue.is_empty() and visits < REACH:
		var c: Vector2i = queue.pop_front()
		if seen.has(c):
			continue
		seen[c] = true
		var f := w.grid.fixture_at(c)
		if f == null or f.lifted or f.get_component("SeatingTable"):
			continue
		visits += 1
		for s in f.slots:
			n += _count(s.item, it)
		var is_machine := false
		for comp in f.components:
			if comp is Assembler and _end_asm == null:
				_end_asm = comp
			if comp is Machine:
				is_machine = true
				for oc in (comp as Machine).output_cells():
					queue.push_back(oc)
		if not is_machine:
			# A station: follow the arms that take from it.
			for d in SIDES:
				for steps in [1, 2]:
					var g := w.grid.fixture_at(c + d * steps)
					var arm := g.get_component("Grabber") as Grabber if g else null
					if arm and arm.reach == steps and g.cell - g.front_dir() * steps == c:
						queue.push_back(g.cell)
	return n


func _count(x: Item, like: Item) -> int:
	if x == null or x == like:
		return 0
	# A finished dish already covers its ticket (MakingRules.uncovered leaves
	# that ticket out), so it isn't counted again as on the way: only empty
	# dishes, ones a drink machine is still pouring, and the dish an assembler
	# is building (hook: X1: counted twice, the line only ran one or two
	# dishes ahead of the guests).
	if like is DishItem:
		return 1 if x is DishItem and not (x as DishItem).dirty and (x as DishItem).is_single() \
			and RecipeManager.container_of(x as DishItem) == RecipeManager.container_of(like as DishItem) \
			and (x.contents.is_empty() or _being_made(x)) else 0
	if x is FoodItem:
		return 1 if MakingRules.relates(like.def_id, x.def_id) else 0
	if x is DishItem and _being_made(x):
		var k := 0
		for id in (x as DishItem).content_ids():
			if MakingRules.relates(like.def_id, id):
				k += 1
		return k
	return 0


## Is this dish still being put together: on an assembler's work spot, or
## in a drink machine?
static func _being_made(x: Item) -> bool:
	var h := x.holder() as Fixture
	if h == null:
		return false
	if h.get_component("CoffeeBrewer"):
		return true
	for c in h.components:
		if c is Assembler:
			return (c as Assembler).work_slot().item == x
	return false


func machine_insert(it: Item, from: Vector2i) -> bool:
	var s := fixture.primary_slot()
	if s.item != null or not s.can_hold(it) or _from_front(from):
		return false
	s.put(it)
	it.mark_dirty()
	t = 0.0
	_read_t = 0.0
	fixture.mark_dirty()
	return true


func _from_front(from: Vector2i) -> bool:
	return from != Automation.NO_CELL and side_of(from) == fixture.front_dir()


func refuse_reason(it: Item, from: Vector2i) -> String:
	if _from_front(from):
		return "faces me: it only takes things from behind or the side"
	if fixture.primary_slot().item != null:
		return "is full"
	if it and not fixture.primary_slot().can_hold(it):
		return "can't carry that"
	return "is full"


func has_room(from: Vector2i) -> bool:
	return fixture.primary_slot().item == null and not _from_front(from)


## Arms take an item only once the gate lets it through.
func machine_extract(_to: Vector2i) -> Item:
	var s := fixture.primary_slot()
	if s.item == null or not open or t < travel_time:
		return null
	t = 0.0
	have += 1
	return s.take()


func machine_peek() -> String:
	var s := fixture.primary_slot()
	return Automation.kind_key(s.item) if s.item and open and t >= travel_time else ""


func _process(delta: float) -> void:
	if _gate == null or fixture == null:
		return
	var up := open and fixture.primary_slot().item != null
	_lift = move_toward(_lift, 1.0 if up else 0.0, delta * 4.0)
	_gate.rotation.z = -_lift * PI * 0.45
	var s := fixture.primary_slot()
	if s.item:
		var k := clampf(t / maxf(travel_time, 0.01), 0.0, 1.0)
		s.position = Vector3(0, s.position.y, lerpf(-0.3, 0.05, k) if up else -0.12)


func get_state() -> Dictionary:
	var d := super.get_state()
	if open:
		d["o"] = true
	return d


func set_state(d: Dictionary) -> void:
	super.set_state(d)
	open = bool(d.get("o", false))
