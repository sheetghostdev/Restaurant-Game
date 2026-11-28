class_name Toaster
extends MenuStation
## A two-slot toaster. Drop bread (or a bagel) in and press the lever (USE):
## it toasts and pops up by itself when golden, with a ding. Press it again
## to pop it early, or push golden toast back down if you like it dark (and
## burnt, if you forget). Machines drop bread in and the lever goes down by
## itself; only popped toast comes out.

## Pops up this far before the end of the "just right" stage.
const POP_MARGIN := 0.1
const SLOTS := [1, 2]

@export var lever_path: NodePath

var down := false
var _lever: Node3D
var _lever_rest := Vector3.ZERO
var _sync_t := 0.0
var _slot_rest: Array[float] = []


func _ready() -> void:
	if not lever_path.is_empty():
		_lever = get_node_or_null(lever_path)
		if _lever:
			_lever_rest = _lever.position


func _toast_slots() -> Array[ItemSlot]:
	var out: Array[ItemSlot] = []
	for i in SLOTS:
		var s := fixture.slot(i)
		if s:
			out.push_back(s)
	return out


func _free_slot(it: Item) -> ItemSlot:
	for s in _toast_slots():
		if s.can_hold(it):
			return s
	return null


func _loaded() -> Array[FoodItem]:
	var out: Array[FoodItem] = []
	for s in _toast_slots():
		if s.item is FoodItem and (s.item as FoodItem).can_cook_on(&"toast"):
			out.push_back(s.item)
	return out


func _first_item() -> FoodItem:
	var l := _loaded()
	return l[0] if not l.is_empty() else null


func query(actor: Node, verb: int) -> Dictionary:
	var held: Item = actor.held()
	if verb == GameConst.Verb.GRAB:
		if held is FoodItem and (held as FoodItem).can_cook_on(&"toast"):
			if down:
				return {"label": "It's toasting", "blocked": true}
			if _free_slot(held):
				return {"label": "Put in the toaster"}
			return {"label": "Both slots are full", "blocked": true}
		var t := _first_item()
		if t and not down:
			if held == null:
				return {"label": "Take %s" % t.display_name()}
			if held is DishItem and held.can_receive(t):
				return {"label": "Add %s" % t.display_name()}
		return {}
	if verb == GameConst.Verb.USE and held == null and not _loaded().is_empty() and fixture.is_working():
		return {"label": "Pop it up" if down else "Press the lever"}
	return {}


func perform(actor: Node, verb: int, _delta: float) -> bool:
	var held: Item = actor.held()
	if verb == GameConst.Verb.GRAB:
		if held is FoodItem and not down:
			var s := _free_slot(held)
			if s == null:
				return false
			s.put(actor.take_held())
			held.mark_dirty()
			machine_fed = false
			Audio.play_at(&"putdown", fixture.global_position)
			fixture.mark_dirty()
			return true
		var t := _first_item()
		if t == null or down:
			return false
		if held == null:
			actor.hold(t.slot.take())
			Audio.play_at(&"pickup", fixture.global_position)
		elif held is DishItem and held.can_receive(t):
			held.receive(t)
		else:
			return false
		fixture.mark_dirty()
		return true
	if _loaded().is_empty():
		return false
	if down:
		_pop()
	else:
		_press()
	return true


func _press() -> void:
	down = true
	Audio.play_at(&"build_place", fixture.global_position, -6.0, 1.6)
	fixture.mark_dirty()


func _pop() -> void:
	down = false
	Audio.play_at(&"ding", fixture.global_position)
	for t in _loaded():
		t.bump()
		t.mark_dirty()
	fixture.mark_dirty()


func auto_insert(it: Item) -> bool:
	# Toast that has popped up waits to be taken first: a machine dropping in
	# more bread would push it back down to burn. # hook: A2
	for t in _loaded():
		if t.stage() >= t.def.cook_profile.perfect_stage:
			return false
	if it is FoodItem and (it as FoodItem).can_cook_on(&"toast") and not down and fixture.is_working():
		var s := _free_slot(it)
		if s == null:
			return false
		s.put(it)
		it.mark_dirty()
		machine_fed = true
		_press()
		return true
	return false


## What auto_extract would hand an arm: popped golden toast. (The toast
## sits in its own slots, not the out spot, so arms must be told.) # hook: A2
func auto_peek() -> String:
	if down:
		return ""
	for t in _loaded():
		if t.stage() >= t.def.cook_profile.perfect_stage:
			return Automation.kind_key(t)
	return ""


## Only toast that has popped up golden (or beyond) comes out.
func auto_extract() -> Item:
	if down:
		return null
	for t in _loaded():
		if t.stage() >= t.def.cook_profile.perfect_stage:
			return t.slot.take()
	return null


func server_tick(delta: float) -> void:
	if not down or not fixture.is_working():
		return
	var pop := false
	for t in _loaded():
		var p := t.def.cook_profile
		var was := t.stage()
		var before := t.cook
		t.cook += p.rate * stat_mul(&"cook_speed") * delta
		if t.stage() != was:
			t.refresh_visual()
			t.mark_dirty()
		# Its dial pops it as it reaches the end of golden (toast pushed
		# back down past that keeps going until someone pops it).
		var pop_at: float = p.stage_ends[p.perfect_stage] - POP_MARGIN
		if before < pop_at and t.cook >= pop_at:
			pop = true
	_sync_t += delta
	if _sync_t > 0.3:
		_sync_t = 0.0
		for t in _loaded():
			t.refresh_visual()
			t.mark_dirty()
	if pop:
		_pop()


func _process(_delta: float) -> void:
	if fixture == null:
		return
	if _lever:
		_lever.position = _lever_rest + (Vector3(0, -0.07, 0) if down else Vector3.ZERO)
	# The bread sinks into the slots while the lever is down.
	if _slot_rest.is_empty():
		for s in _toast_slots():
			_slot_rest.push_back(s.position.y)
	var ts := _toast_slots()
	for i in mini(ts.size(), _slot_rest.size()):
		ts[i].position.y = _slot_rest[i] - (0.06 if down else 0.0)
	Audio.loop(fixture, &"sizzle_loop", down and fixture.is_working())


func status_text() -> String:
	var t := _first_item()
	if t == null:
		return "Drop bread in, then press the lever"
	if down:
		return "Toasting: %s" % t.def.cook_profile.stage_name(t.cook)
	return t.def.cook_profile.stage_name(t.cook)


func get_state() -> Dictionary:
	var d := super.get_state()
	if down:
		d["dn"] = true
	return d


func set_state(d: Dictionary) -> void:
	super.set_state(d)
	down = bool(d.get("dn", false))
