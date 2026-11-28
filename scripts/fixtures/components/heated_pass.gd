class_name HeatedPass
extends Machine
## The pass: a shelf under heat lamps where finished dishes wait to go out.
## Belts and arms put dishes on it from behind or the sides; the waiter, a
## player or an arm takes them off. It holds four, and nothing waiting here
## melts for the first HOLD seconds (its chilled tray keeps desserts cold
## under the lamps). It only takes finished dishes and never pushes them
## anywhere by itself.
##
## A player or waiter taking a dish (GRAB with empty hands) gets the one for
## the guest who has waited longest; an arm gets the oldest dish.

## Seconds a dish waits here without melting.
const HOLD := 45.0

var _held := {}        ## slot index -> seconds the dish in it has waited
var _items := {}       ## slot index -> the item those seconds belong to
var _tick_t := 0.0


func _ready() -> void:
	super._ready()
	takes_input = true
	_light_lamps.call_deferred()


## The heat lamps glow warm while the pass works.
func _light_lamps() -> void:
	if fixture == null:
		return
	for n in ["Glow0", "Glow1"]:
		var g := fixture.get_node_or_null(n) as MeshInstance3D
		if g:
			g.material_override = Models.mat_emissive(Color("ffb45a"), 2.6)
			g.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func held_count() -> int:
	var n := 0
	for s in fixture.slots:
		if s.item:
			n += 1
	return n


func capacity() -> int:
	return fixture.slots.size()


func hold_time() -> float:
	return HOLD * stat_mul(&"pass_hold")   # hook: U1 (Brighter Heat Lamps)


func machine_tick(delta: float) -> void:
	var working := check_working()
	var oldest := -1.0
	var oldest_i := -1
	for i in fixture.slots.size():
		var s := fixture.slots[i]
		if s.item == null:
			_held.erase(i)
			_items.erase(i)
			s.cold = false
			continue
		if _items.get(i) != s.item:
			_items[i] = s.item
			_held[i] = 0.0
		_held[i] = float(_held[i]) + delta
		# Kept from melting while it works, for a while.
		s.cold = working and float(_held[i]) < hold_time()
		if float(_held[i]) > oldest:
			oldest = float(_held[i])
			oldest_i = i
	if not working:
		return
	_tick_t -= delta
	if _tick_t > 0.0:
		return
	_tick_t = 0.5
	var n := held_count()
	if n == 0:
		set_status(Lamp.IDLE, "Waiting for finished dishes")
		return
	var it := fixture.slots[oldest_i].item as DishItem
	var name := Automation.kind_name(Automation.kind_key(it)).to_lower()
	var e := Serving.best_wanter(world(), it)
	var what := "%s for the %s" % [name, (e["g"] as CustomerGroup).label().to_lower()] if not e.is_empty() else "%s (nobody's waiting for it)" % name
	if RecipeManager.dish_quality(it) <= 0.0:
		what = "%s: nobody will eat it" % name
	var words := "%d of %d · next: %s" % [n, capacity(), what]
	set_status(Lamp.STOP if n >= capacity() else Lamp.GO, ("Full · " if n >= capacity() else "") + words)


# -----------------------------------------------------------------------------
# Taking and giving
# -----------------------------------------------------------------------------

func _from_front(from: Vector2i) -> bool:
	return from != Automation.NO_CELL and side_of(from) == fixture.front_dir()


func machine_insert(it: Item, from: Vector2i) -> bool:
	if _from_front(from) or not Serving.is_finished(it):
		return false
	for s in fixture.slots:
		if s.item == null and s.can_hold(it):
			s.put(it)
			it.mark_dirty()
			it.set_meta(&"ride", 0.0)
			Audio.play_at(&"dish_clink", fixture.global_position, -4.0)
			fixture.mark_dirty()
			return true
	return false


func refuse_reason(it: Item, from: Vector2i) -> String:
	if _from_front(from):
		return "faces me: it takes dishes from behind or the side"
	if it and not Serving.is_finished(it):
		return "only holds finished dishes"
	return "is full"


func has_room(from: Vector2i) -> bool:
	return not _from_front(from) and held_count() < capacity()


## The oldest dish (arms move dishes on in the order they came).
func _oldest_slot() -> ItemSlot:
	var best: ItemSlot = null
	var best_t := -1.0
	for i in fixture.slots.size():
		var s := fixture.slots[i]
		if s.item and float(_held.get(i, 0.0)) > best_t:
			best_t = float(_held.get(i, 0.0))
			best = s
	return best


## The dish for the guest who has waited longest (else the oldest dish).
func slot_for_pickup() -> ItemSlot:
	var best: ItemSlot = null
	var best_at := INF
	for s in fixture.slots:
		if s.item == null:
			continue
		var e := Serving.best_wanter(world(), s.item as DishItem)
		if not e.is_empty() and float(e["at"]) < best_at:
			best_at = float(e["at"])
			best = s
	return best if best else _oldest_slot()


func machine_extract(_to: Vector2i) -> Item:
	var s := _oldest_slot()
	if s == null:
		return null
	var it := s.take()
	fixture.mark_dirty()
	return it


func machine_peek() -> String:
	var s := _oldest_slot()
	return Automation.kind_key(s.item) if s else ""


## The pass doesn't push dishes anywhere.
func output_cells() -> Array[Vector2i]:
	return []


func query(actor: Node, verb: int) -> Dictionary:
	if verb != GameConst.Verb.GRAB:
		return super.query(actor, verb)
	var held: Item = actor.held()
	if held == null:
		var s := slot_for_pickup() if Net.is_authority() else _client_pick()
		return {"label": "Pick up %s" % s.item.display_name()} if s else {}
	if Serving.is_finished(held) and held_count() < capacity():
		return {"label": "Put it on the pass"}
	return {}


func _client_pick() -> ItemSlot:
	for s in fixture.slots:
		if s.item:
			return s
	return null


func perform(actor: Node, verb: int, delta: float) -> bool:
	if verb != GameConst.Verb.GRAB:
		return super.perform(actor, verb, delta)
	var held: Item = actor.held()
	if held == null:
		var s := slot_for_pickup()
		if s == null:
			return false
		var it := s.take()
		actor.hold(it)
		it.mark_dirty()
		Audio.play_at(&"pickup", fixture.global_position)
		fixture.mark_dirty()
		return true
	if not Serving.is_finished(held) or held_count() >= capacity():
		return false
	var put: Item = actor.take_held()
	if machine_insert(put, Automation.NO_CELL):
		return true
	actor.hold(put)
	return false
