class_name DishDispenser
extends Machine
## A sprung well of clean plates (or cups) that hands one to a line only when
## the line wants one, so it never floods a belt with dishes. It looks along
## the line in front (belts, an arm's reach) to the machine at the end: an
## assembler that is ready for a new dish, an empty counter, a drink machine
## or station with its cup spot free. While a dish is already on its way it
## waits.
##
## It is filled like a rack: GRAB a pile of clean dishes onto it, or a belt or
## arm brings them (the dish-return line), or it pulls one at a time from a
## plate rack standing behind it when it runs low.

@export_enum("plate", "mug") var kind := "plate"
@export var capacity := 12:
	get: return capacity + int(stat_add(&"dispenser_capacity"))   # hook: U1
## Seconds between dishes.
@export var interval := 1.2:
	get: return interval / stat_mul(&"arm_speed")
@export var stack_path: NodePath

const LOOK := 12

var count := 0
var t := 0.0
var _vis: DishStackVisual


func _ready() -> void:
	super._ready()
	takes_input = true
	if not stack_path.is_empty():
		var at := get_node_or_null(stack_path) as Node3D
		if at:
			_vis = DishStackVisual.new()
			at.add_child.call_deferred(_vis)


func _word() -> String:
	return "plate" if kind == "plate" else DishPlating.cup_word().to_lower()


func _make() -> DishItem:
	return world().spawn_item(&"dishware", {"p": 1 if kind == "plate" else 0, "m": 1 if kind == "mug" else 0}, {"none": true}) as DishItem


func machine_tick(delta: float) -> void:
	if not check_working():
		return
	_top_up()
	if count <= 0:
		t = 0.0
		set_status(Lamp.WAIT, "Out of %ss: bring clean ones" % _word())
		return
	t += delta
	if t < interval:
		return
	var d := fixture.front_dir()
	var front := neighbour(d)
	if front == null:
		set_status(Lamp.STOP, missing_text(d))
		return
	var why_not := demand_at(front, d)
	if why_not != "":
		set_status(Lamp.IDLE, why_not)
		return
	t = 0.0
	var one := _make()
	if Automation.try_insert(front, one, fixture.cell):
		count -= 1
		Audio.play_at(&"dish_clink", fixture.global_position, -8.0)
		set_status(Lamp.GO, "%d %ss left" % [count, _word()])
		fixture.mark_dirty()
		return
	# Not taken: it goes back on the pile (it was never really off it).
	var reason := Automation.refusal(front, one, "in front", fixture.cell)
	world().despawn(one)
	set_status(Lamp.IDLE, "Waiting: %s" % reason.substr(0, 1).to_lower() + reason.substr(1))


## "" if the line starting at `f` (in world direction `d` from here) wants a
## dish now, else what it is waiting for.
func demand_at(f: Fixture, d: Vector2i) -> String:
	var steps := 0
	var cell := fixture.cell
	while f and steps < LOOK:
		steps += 1
		var arm := f.get_component("Grabber") as Grabber
		var belt := f.get_component("Conveyor") as Conveyor
		if arm:
			var it := f.primary_slot().item
			if it is DishItem:
				return "Waiting: a %s is on its way" % _word()
			var ad := f.front_dir()
			cell = f.cell + ad * (arm.reach - 1)
			f = (Automation.reach(world(), cell, ad, 1)["f"]) as Fixture
			continue
		if belt:
			var it2 := f.primary_slot().item
			if it2 is DishItem and not (it2 as DishItem).dirty:
				return "Waiting: a %s is on its way" % _word()
			cell = f.cell
			f = (Automation.reach(world(), cell, f.front_dir(), 1)["f"]) as Fixture
			continue
		return _end_wants(f)
	return "Waiting: no machine at the end of the line wants a %s" % _word()


## The machine at the end of the line: does it want a dish of our kind?
func _end_wants(f: Fixture) -> String:
	var a := f.get_component("Assembler") as Assembler
	if a == null:
		a = f.get_component("TicketAssembler") as Assembler
	if a:
		return "" if a.wants(kind) else "Waiting: the %s isn't ready for a %s" % [f.display_name().to_lower(), _word()]
	var ms: MenuStation = null
	for c in f.components:
		if c is MenuStation:
			ms = c
	if ms:
		var name := f.display_name().to_lower()
		if (ms.out_slot() and ms.out_slot().item != null) or ms.parked() != null:
			return "Waiting: the %s is still busy" % name
		var b: FoodItem = ms.batch()
		if ms is DessertStand:
			return "" if b != null and b.def.portions > 0 else "Waiting: the %s has nothing to serve" % name
		var ready := ms.ready_batch()
		if ready == null or not RecipeManager.can_start(kind, ready.def.portion_item):
			return "Waiting: the %s isn't ready to serve" % name
		return ""
	var s := f.primary_slot()
	if s and s.item is DishItem:
		return "Waiting: the %s has a %s already" % [f.display_name().to_lower(), _word()]
	if s and s.item and not (s.item is FoodItem):
		return "Waiting: the %s is full" % f.display_name().to_lower()
	return ""


## Pulls a dish from a rack (or anything handing out clean dishes) behind it
## when it is nearly empty.
func _top_up() -> void:
	if count >= 2:
		return
	var back := neighbour(-fixture.front_dir())
	if back == null or Automation.peek_key(back) != kind:
		return
	var got := Automation.try_extract(back, fixture.cell, kind)
	if got == null:
		return
	if not _absorb(got):
		# Can't happen with the checks above, but never lose a dish.
		Automation.try_insert(back, got, fixture.cell)


func _accepts(it: Item) -> bool:
	if not (it is DishItem):
		return false
	var d := it as DishItem
	if d.dirty or not d.contents.is_empty():
		return false
	var n := d.plates if kind == "plate" else d.mugs
	var other := d.mugs if kind == "plate" else d.plates
	return n > 0 and other == 0 and count < capacity


## Takes as many of the pile as fit; true once the whole pile is in.
func _absorb(it: Item) -> bool:
	if not _accepts(it):
		return false
	var d := it as DishItem
	var room := capacity - count
	if kind == "plate":
		var n := mini(d.plates, room)
		d.plates -= n
		count += n
	else:
		var n2 := mini(d.mugs, room)
		d.mugs -= n2
		count += n2
	fixture.mark_dirty()
	if d.count() <= 0:
		world().despawn(d)
		return true
	d.rebuild_visual()
	d.mark_dirty()
	return false


func machine_insert(it: Item, _from: Vector2i) -> bool:
	if not _accepts(it):
		return false
	_absorb(it)
	Audio.play_at(&"dish_stack", fixture.global_position, -6.0)
	return Automation._absorbed(it)


func refuse_reason(it: Item, _from: Vector2i) -> String:
	if count >= capacity:
		return "is full"
	return "only takes clean empty %ss" % _word()


func has_room(_from: Vector2i) -> bool:
	return count < capacity


## An arm takes one only when the place it reaches wants one.
func machine_extract(to: Vector2i) -> Item:
	if count <= 0:
		return null
	var arm := world().grid.fixture_at(to) if to != Automation.NO_CELL else null
	if arm and demand_at(arm, arm.front_dir()) != "":
		return null
	count -= 1
	fixture.mark_dirty()
	return _make()


func machine_peek() -> String:
	return kind if count > 0 else ""


func query(actor: Node, verb: int) -> Dictionary:
	if verb != GameConst.Verb.GRAB:
		return {}
	var held: Item = actor.held()
	if held == null:
		return {"label": "Take a %s" % _word()} if count > 0 else {}
	if _accepts(held):
		return {"label": "Load the %ss" % _word()}
	if held is DishItem:
		return {"label": "It only takes clean %ss" % _word(), "blocked": true}
	return {}


func perform(actor: Node, verb: int, _delta: float) -> bool:
	if verb != GameConst.Verb.GRAB:
		return false
	var held: Item = actor.held()
	if held == null and count > 0:
		count -= 1
		actor.hold(_make())
		Audio.play_at(&"dish_clink", fixture.global_position)
		fixture.mark_dirty()
		return true
	if _accepts(held):
		_absorb(held)
		Audio.play_at(&"dish_stack", fixture.global_position)
		return true
	return false


func _process(_delta: float) -> void:
	if _vis:
		var n := mini(count, 8)
		if kind == "plate":
			_vis.show_counts(n, 0, false)
		else:
			_vis.show_counts(0, mini(count, 6), false)


func status_text() -> String:
	var base := "%d clean %ss" % [count, _word()] if count > 0 else "Empty"
	return "%s · %s" % [base, why] if why != "" else base


func get_state() -> Dictionary:
	var d := super.get_state()
	d["n"] = count
	return d


func set_state(d: Dictionary) -> void:
	super.set_state(d)
	count = int(d.get("n", count))
