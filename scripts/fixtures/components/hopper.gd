class_name Hopper
extends Machine
## Holds one crate and lets one unit at a time down its chute onto whatever
## stands in front (a belt, a chopper, a counter). A fresh crate can come from
## a player, an arm or a belt; the empty one is stacked on the side for
## someone to take to the loading dock. The cold hopper keeps its crate
## chilled like a fridge (its slots are marked cold, and it needs power).

@export var interval := 1.4:
	get: return interval / stat_mul(&"arm_speed")
@export var crate_slot := 0
@export var mouth_slot := 1
@export var empties_slot := 2
@export var gauge_path: NodePath
## Empty crates the side stack holds before it has to be cleared.
@export var max_empties := 4:
	get: return max_empties + int(stat_add(&"hopper_empties"))   # hook: U1

var t := 0.0
var _gauge: Node3D
var _gauge_key := ""


func _ready() -> void:
	super._ready()
	takes_input = true
	if not gauge_path.is_empty():
		_gauge = get_node_or_null(gauge_path)


func crate() -> CrateItem:
	var s := fixture.slot(crate_slot)
	return s.item as CrateItem if s else null


func units_left() -> int:
	var c := crate()
	return c.count if c else 0


func machine_tick(delta: float) -> void:
	if not check_working():
		return
	var mouth := fixture.slot(mouth_slot)
	var c := crate()
	if mouth.item == null:
		if c == null:
			t = 0.0
			set_status(Lamp.WAIT, "Waiting for a crate")
			return
		if c.count <= 0:
			t = 0.0
			set_status(Lamp.WAIT, "Empty: swap in a fresh crate")
			return
		t += delta
		if t < interval:
			set_status(Lamp.GO, _left_text())
			return
		t = 0.0
		var one := c.take_one()
		if one == null:
			return
		mouth.put(one)
		one.mark_dirty()
		fixture.mark_dirty()
	if pass_slot(mouth, fixture.front_dir()):
		Audio.play_at(&"hopper_drop", fixture.global_position, -10.0)  # hook: W1
		set_status(Lamp.GO, _left_text())
		fixture.mark_dirty()


func _left_text() -> String:
	var c := crate()
	if c == null:
		return "Waiting for a crate"
	var cd := c.content_def()
	return "%d %s left" % [c.count, Automation.plural(cd.display_name.to_lower() if cd else "unit", c.count)]


# -----------------------------------------------------------------------------
# Taking crates
# -----------------------------------------------------------------------------

## A fresh crate in, the empty one onto the side stack. False if there is
## nowhere for the empty to go.
func _swap_in(it: CrateItem) -> bool:
	var s := fixture.slot(crate_slot)
	var old := crate()
	if old and old.count > 0:
		return false
	if old:
		var es := fixture.slot(empties_slot)
		var held := es.item as CrateItem
		if held == null:
			es.put(old)
			old.mark_dirty()
		elif held.empties + old.empties + 2 <= max_empties and held.can_receive(old):
			held.receive(old)   # stacks: the stack's count goes up, nothing is lost
		else:
			return false
	s.put(it)
	it.mark_dirty()
	fixture.mark_dirty()
	return true


## Puts an empty crate on the stack under the hopper; false if there's no room.
func _stack_empty(cr: CrateItem) -> bool:
	var es := fixture.slot(empties_slot)
	var held := es.item as CrateItem
	if held == null:
		cr.detach()
		es.put(cr)
		cr.mark_dirty()
		return true
	if held.empties + cr.empties + 2 <= max_empties and held.can_receive(cr):
		cr.detach()
		held.receive(cr)
		return true
	return false


func machine_insert(it: Item, _from: Vector2i) -> bool:
	var c := crate()
	if it is CrateItem:
		var cr := it as CrateItem
		if cr.count <= 0:
			return false
		if c and c.count > 0:
			if not c.can_receive(cr):
				return false
			c.receive(cr)   # pour it in; any units that don't fit stay in the crate
			fixture.mark_dirty()
			# Poured out to the last unit: the empty crate is stacked under
			# the hopper too, or it would block the shelf or belt it came off
			# with an empty crate nothing takes (hook: X1).
			if cr.count <= 0 and _stack_empty(cr):
				return true
			return Automation._absorbed(cr)
		return _swap_in(cr)
	# A single unit of the same thing goes back in the crate.
	if c and c.can_receive(it):
		c.receive(it)
		fixture.mark_dirty()
		return true
	return false


func refuse_reason(it: Item, _from: Vector2i) -> String:
	var c := crate()
	if it is CrateItem:
		if (it as CrateItem).count <= 0:
			return "doesn't take empty crates"
		if c and c.count > 0:
			return "already holds %s" % c.display_name().to_lower()
		return "has no room for another empty crate"
	if it:
		return "only takes crates"
	return "is full"


func has_room(_from: Vector2i) -> bool:
	var c := crate()
	return c == null or c.count <= 0 or c.count < c.capacity


## Arms take the unit waiting in the chute, or one straight from the crate.
func machine_extract(_to: Vector2i) -> Item:
	var mouth := fixture.slot(mouth_slot)
	if mouth.item:
		fixture.mark_dirty()
		return mouth.take()
	var c := crate()
	if c and c.count > 0:
		fixture.mark_dirty()
		return c.take_one()
	return null


func machine_peek() -> String:
	var mouth := fixture.slot(mouth_slot)
	if mouth.item:
		return Automation.kind_key(mouth.item)
	var c := crate()
	if c and c.count > 0:
		return String(c.content_id) + ("~spoiled" if c.spoiled else "")
	return ""


# -----------------------------------------------------------------------------
# Players
# -----------------------------------------------------------------------------

func query(actor: Node, verb: int) -> Dictionary:
	if verb != GameConst.Verb.GRAB:
		return super.query(actor, verb)
	var held: Item = actor.held()
	var c := crate()
	if held is CrateItem and (held as CrateItem).count > 0 and c and c.count <= 0:
		return {"label": "Swap in the fresh crate"}
	if held == null:
		var es := fixture.slot(empties_slot)
		if es.item:
			return {"label": "Take the empty crates"}
		var mouth := fixture.slot(mouth_slot)
		if mouth.item and c == null:
			return {"label": "Pick up %s" % mouth.item.display_name()}
	return {}


func perform(actor: Node, verb: int, delta: float) -> bool:
	if verb != GameConst.Verb.GRAB:
		return super.perform(actor, verb, delta)
	var held: Item = actor.held()
	var c := crate()
	if held is CrateItem and (held as CrateItem).count > 0 and c and c.count <= 0:
		# Swap by hand: the empty one goes into the player's hands.
		var fresh: CrateItem = actor.take_held()
		var old := fixture.slot(crate_slot).take()
		fixture.slot(crate_slot).put(fresh)
		actor.hold(old)
		fresh.mark_dirty()
		old.mark_dirty()
		Audio.play_at(&"drop_heavy", fixture.global_position)
		fixture.mark_dirty()
		return true
	if held == null:
		var es := fixture.slot(empties_slot)
		var mouth := fixture.slot(mouth_slot)
		var it := es.item if es.item else (mouth.item if c == null else null)
		if it:
			actor.hold(it)
			it.mark_dirty()
			Audio.play_at(&"pickup", fixture.global_position)
			return true
	return false


func output_cells() -> Array[Vector2i]:
	return [fixture.front_cell()]


func _process(_delta: float) -> void:
	if _gauge == null or fixture == null:
		return
	var c := crate()
	var frac := clampf(float(c.count) / maxf(c.capacity, 1), 0.0, 1.0) if c else 0.0
	var key := "%.2f" % frac
	if key == _gauge_key:
		return
	_gauge_key = key
	_gauge.visible = frac > 0.0
	_gauge.scale = Vector3(1, maxf(frac, 0.02), 1)
	var col := c.content_def().color if c and c.content_def() else Pal.MUSTARD
	for mi in Item._mesh_instances(_gauge):
		mi.set_instance_shader_parameter(&"mult", Vector3(col.r, col.g, col.b))
