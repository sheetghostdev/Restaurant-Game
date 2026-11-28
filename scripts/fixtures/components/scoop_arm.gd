class_name ScoopArm
extends Machine
## A little arm with an ice cream scoop that stands in front of an ice cream
## freezer (the freezer behind it) and scoops one loose scoop at a time for
## whatever is in front: an assembler building a sundae, a blender making a
## shake, a plate on a counter. It only scoops when the thing in front wants
## a scoop, and a scoop nobody takes goes back in the tub. Slower than a
## person with the scoop, and its scoops melt on the way just the same.
## It scoops whatever the tub holds (ice cream, gelato, vanilla), and a
## batter station in front gets a loose scoop to coat (fried ice cream, A4).

@export var interval := 2.6:
	get: return interval / stat_mul(&"arm_speed")
@export var arm_path: NodePath

## Seconds a scoop waits in the arm before it goes back in the tub.
const GIVE_BACK := 3.0
const SCOOP := &"ice_cream"

var t := 0.0
var _held := 0.0
var _arm: Node3D


func _ready() -> void:
	super._ready()
	takes_input = true
	if not arm_path.is_empty():
		_arm = get_node_or_null(arm_path)


func machine_tick(delta: float) -> void:
	if not check_working():
		return
	var s := fixture.primary_slot()
	var fd := fixture.front_dir()
	var back := neighbour(-fd)
	var freezer := back.get_component("IceCreamFreezer") as IceCreamFreezer if back else null
	if s.item:
		if pass_slot(s, fd):
			t = 0.0
			_held = 0.0
			set_status(Lamp.GO, "Scooped ice cream")
			fixture.mark_dirty()
			return
		_held += delta
		if _held >= GIVE_BACK and freezer and freezer.auto_unscoop(s.item):
			_held = 0.0
			set_status(Lamp.WAIT, "Put the scoop back: nothing in front took it")
			fixture.mark_dirty()
		return
	if back == null:
		set_status(Lamp.STOP, missing_text(-fd, 1, "behind"))
		return
	if freezer == null:
		set_status(Lamp.STOP, "Put an ice cream freezer behind me")
		return
	var front := neighbour(fd)
	if front == null:
		set_status(Lamp.STOP, missing_text(fd))
		return
	if not front_wants(front, scoop_kind(freezer)):
		t = 0.0
		set_status(Lamp.IDLE, "Waiting for something in front to want a scoop")
		return
	t += delta
	if t < interval:
		set_status(Lamp.GO, "Scooping")
		return
	t = 0.0
	var one := freezer.auto_scoop()
	if one == null:
		set_status(Lamp.WAIT, "Waiting: %s" % freezer.status_text().to_lower())
		return
	s.put(one)
	one.mark_dirty()
	_held = 0.0
	fixture.mark_dirty()
	if pass_slot(s, fd):
		set_status(Lamp.GO, "Scooped ice cream")


## What a scoop from this freezer is: the tub's portion (ice cream unless
## the tub says otherwise).
func scoop_kind(freezer: IceCreamFreezer) -> StringName:
	var t := freezer.tub() if freezer else null
	return t.def.portion_item if t and t.def.portion_item != &"" else SCOOP


## Does the thing in front want a scoop of `kind` right now?
func front_wants(f: Fixture, kind: StringName = SCOOP) -> bool:
	for c in f.components:
		if c is Assembler:
			return (c as Assembler).wants(String(kind))
		if c is WorkBoard:
			# A batter station coats a loose scoop (fried ice cream).
			var wb := c as WorkBoard
			var d := Content.item(kind)
			if wb.piece() != null or d == null or d.becomes == &"" or not d.has_tag(String(wb.tag)):
				return false
			# A coated scoop has a long way to go (a fryer, an assembler) and
			# melts on the way: only scoop for an open ticket that nothing on
			# the line ahead already covers.
			return _wanted(kind) > _ahead(f.cell, kind)
		if c is MenuStation:
			var ms := c as MenuStation
			return ms.kind != &"" and ms.batch() == null and MenuStation.fits(ms.kind, kind, ms.added)
	var s := f.primary_slot()
	if s and s.item is DishItem:
		return RecipeManager.can_add_food(s.item as DishItem, kind)
	return Automation.has_room(f, fixture.cell)


## Parts of open, uncovered tickets a scoop of `kind` goes into.
func _wanted(kind: StringName) -> int:
	var w := world()
	if w == null:
		return 0
	var n := 0
	for o in MakingRules.uncovered(w, null, false):
		for comp in MakingRules.needs(o["code"]):
			if MakingRules.relates(kind, comp):
				n += 1
	return n


## Scoops (or what they became) already on the line from `start` on: on
## each part, and on the stations arms take from (as an order valve counts).
func _ahead(start: Vector2i, kind: StringName) -> int:
	var w := world()
	var seen := {fixture.cell: true}
	var queue: Array[Vector2i] = [start]
	var n := 0
	var visits := 0
	while not queue.is_empty() and visits < 24:
		var c: Vector2i = queue.pop_front()
		if seen.has(c):
			continue
		seen[c] = true
		var f := w.grid.fixture_at(c)
		if f == null or f.lifted or f.get_component("SeatingTable"):
			continue
		visits += 1
		for s in f.slots:
			var x := s.item
			if x is FoodItem and MakingRules.relates(kind, x.def_id):
				n += 1
			elif x is DishItem and not (x as DishItem).dirty:
				for id in (x as DishItem).content_ids():
					if MakingRules.relates(kind, id):
						n += 1
		var is_machine := false
		for comp in f.components:
			if comp is Machine:
				is_machine = true
				for oc in (comp as Machine).output_cells():
					queue.push_back(oc)
		if not is_machine:
			for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				for steps in [1, 2]:
					var g := w.grid.fixture_at(c + d * steps)
					var arm := g.get_component("Grabber") as Grabber if g else null
					if arm and arm.reach == steps and g.cell - g.front_dir() * steps == c:
						queue.push_back(g.cell)
	return n


## It scoops for itself: nothing is handed to it.
func machine_insert(_it: Item, _from: Vector2i) -> bool:
	return false


func refuse_reason(_it: Item, _from: Vector2i) -> String:
	return "scoops for itself"


func carries() -> bool:
	return false


func _process(delta: float) -> void:
	if _arm == null or fixture == null:
		return
	var s := fixture.primary_slot()
	var target := PI if s.item else 0.0
	_arm.rotation.y = lerp_angle(_arm.rotation.y, target, clampf(delta * 6.0, 0, 1))
	s.position = Vector3(0, 0.55, 0) + Vector3(0, 0, -0.5).rotated(Vector3.UP, _arm.rotation.y)
