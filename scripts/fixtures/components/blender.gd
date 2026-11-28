class_name Blender
extends MenuStation
## A countertop blender. Put the ingredients in the jug, then hold USE to
## blend: you are holding the lid on. Let go before it's done and the lid
## flies off, spraying the lot across the floor. A finished jug pours a
## couple of drinks into clean glasses or mugs. Loaded by a machine, it runs
## on low with the lid clamped (slower, but it never pops).

## How long the lid stays on once nobody holds it.
const LID_GRACE := 0.3

@export var fill_path: NodePath
@export var lid_path: NodePath

var work := 0.0
var _hold := 0.0          ## > 0 while a person holds the lid
var _fill: Node3D
var _lid: Node3D
var _lid_rest := Vector3.ZERO
var _t := 0.0
var _whirr := 0.0


func _ready() -> void:
	if not fill_path.is_empty():
		_fill = get_node_or_null(fill_path)
	if not lid_path.is_empty():
		_lid = get_node_or_null(lid_path)
		if _lid:
			_lid_rest = _lid.position


func _target() -> ItemDef:
	return result_for(kind, added) if batch() == null else null


func running() -> bool:
	return work > 0.0 and _target() != null


func query(actor: Node, verb: int) -> Dictionary:
	var held: Item = actor.held()
	if verb == GameConst.Verb.GRAB:
		if held is FoodItem and batch() == null and fits(kind, held.def_id, added):
			if (held as FoodItem).spoiled:
				return {"label": "That %s has gone off" % held.def.display_name.to_lower(), "blocked": true}
			return {"label": "Add %s" % held.def.display_name.to_lower()}
		if held is DishItem and can_fill(held):
			return {"label": label_for_fill()}
		return {}
	if verb == GameConst.Verb.USE:
		if held is DishItem and can_fill(held):
			return {"label": label_for_fill()}
		var r := _target()
		if held == null and r:
			return {"label": "Blend: hold the lid!", "hold": true, "progress": work / maxf(r.made_work, 0.1), "anim": CharacterRig.Anim.CHOP}
		if held == null and not added.is_empty() and batch() == null:
			return {"label": "Needs %s" % names_of(missing()), "blocked": true}
	return {}


func perform(actor: Node, verb: int, delta: float) -> bool:
	var held: Item = actor.held()
	if verb == GameConst.Verb.GRAB:
		if held is FoodItem and can_add(held):
			add_ingredient(actor.take_held(), false)
			return true
		if held is DishItem and can_fill(held):
			return ready_batch().give_portion(held)
		return false
	if held is DishItem and can_fill(held):
		return ready_batch().give_portion(held)
	var r := _target()
	if held != null or r == null:
		return false
	machine_fed = false
	_hold = LID_GRACE
	_blend(delta * (actor.get("work_speed") if actor.get("work_speed") != null else 1.0), r)
	return true


func _blend(amount: float, r: ItemDef) -> void:
	work += amount * stat_mul(&"mix_speed")   # hook: U1 (Stand Mixer)
	if work >= r.made_work:
		work = 0.0
		make_batch(r)
	fixture.mark_dirty()


func server_tick(delta: float) -> void:
	var r := _target()
	if r == null:
		_hold = 0.0
		return
	if not fixture.is_working():
		return
	if machine_fed:
		_blend(delta * auto_speed, r)
		return
	if work > 0.0:
		_hold -= delta
		if _hold <= 0.0:
			_pop_lid()


## Somebody let go mid-blend: the lid flies off and the jug empties itself
## over the floor.
func _pop_lid() -> void:
	work = 0.0
	added.clear()
	Audio.play_at(&"splash", fixture.global_position)
	Audio.play_at(&"glass_break", fixture.global_position, -8.0, 1.4)
	world().disasters.spawn_mess(&"spill", fixture.global_position + fixture.front_vec() * 0.8)
	world().fx.popup_text(fixture.global_position + Vector3(0, 1.6, 0), "The lid flew off!", Pal.UI_BAD)
	Events.notify("The blender lid flew off: hold USE until it's done", &"warning")
	fixture.mark_dirty()


func _process(delta: float) -> void:
	if fixture == null:
		return
	var on := running() or (machine_fed and _target() != null)
	if _fill:
		_fill.visible = not added.is_empty()
		_fill.scale = Vector3(1, 0.35 + 0.65 * minf(added.size() / 3.0, 1.0), 1)
	if _lid:
		_t += delta
		# The lid rattles while it runs.
		_lid.position = _lid_rest + (Vector3(0, absf(sin(_t * 41.0)) * 0.012, 0) if on else Vector3.ZERO)
		_lid.rotation.y = sin(_t * 33.0) * 0.08 if on else 0.0
	Audio.loop(fixture, &"conveyor_loop", on)
	if on and fixture.world:
		_whirr -= delta
		if _whirr <= 0.0:
			_whirr = 0.25
			fixture.world.fx.chop_bits(fixture.global_position + Vector3(0, 1.15, -0.05), Color(1, 1, 1))


func status_text() -> String:
	var b := batch()
	if b:
		return "%s · %d left" % [b.def.display_name, b.portions_left()]
	var r := _target()
	if r and work > 0.0:
		return "Blending %d%%" % roundi(100.0 * work / maxf(r.made_work, 0.1))
	if r:
		return "%s: hold USE to blend" % names_of(added)
	if added.is_empty():
		var lines := []
		for d in products(kind):
			lines.push_back("%s → %s" % [names_of(d.made_of), Content.display_name(d.portion_item).to_lower()])
		return " · ".join(lines)
	return "Has %s · add %s" % [names_of(added), names_of(missing())]


func get_state() -> Dictionary:
	var d := super.get_state()
	if work > 0.0:
		d["w"] = snappedf(work, 0.05)
	return d


func set_state(d: Dictionary) -> void:
	super.set_state(d)
	work = float(d.get("w", 0.0))
