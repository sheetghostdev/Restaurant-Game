class_name Shaker
extends MenuStation
## A cocktail shaker (docs/dev/MENUS.md, "Pizza Parlor and Bar"). Put the
## ingredients in, then hold USE to shake: the tin rattles on the glass. When
## it is done the tin comes off and the drink is cold, but the ice is already
## melting: strain it into clean glasses (two per shaker) while it is still
## "Ice-cold". Left too long it goes watery (worse) and then flat (ruined: tip
## it out). Let go while shaking and the work is kept. Loaded by a machine, it
## shakes by itself, slowly; strained glasses only come out of the out spot.

## The tin and the glass's raw contents, shown while it works.
@export var tin_path: NodePath
@export var fill_path: NodePath

var work := 0.0
var _active := 0.0       ## > 0 while somebody (or a machine) shakes
var _tin: Node3D
var _fill: Node3D
var _tin_rest := Vector3.ZERO
var _t := 0.0
var _last_stage := -1


func _ready() -> void:
	if not tin_path.is_empty():
		_tin = get_node_or_null(tin_path)
		if _tin:
			_tin_rest = _tin.position
	if not fill_path.is_empty():
		_fill = get_node_or_null(fill_path)


func _target() -> ItemDef:
	return result_for(kind, added) if batch() == null else null


func query(actor: Node, verb: int) -> Dictionary:
	var held: Item = actor.held()
	var b := batch()
	if verb == GameConst.Verb.GRAB:
		if held is FoodItem and b == null and fits(kind, held.def_id, added):
			if (held as FoodItem).spoiled:
				return {"label": "That %s has gone off" % held.def.display_name.to_lower(), "blocked": true}
			return {"label": "Add %s" % held.def.display_name.to_lower()}
		if held is DishItem and can_fill(held):
			return {"label": label_for_fill()}
		if held == null and b and b.quality() <= 0.0:
			return {"label": "Tip it out"}
		return {}
	if verb == GameConst.Verb.USE:
		if held is DishItem and can_fill(held):
			return {"label": label_for_fill()}
		var r := _target()
		if held == null and r:
			return {"label": "Shake it!", "hold": true, "progress": work / maxf(r.made_work, 0.1), "anim": CharacterRig.Anim.CHOP}
		if held == null and not added.is_empty() and b == null:
			return {"label": "Needs %s" % names_of(missing()), "blocked": true}
	return {}


func perform(actor: Node, verb: int, delta: float) -> bool:
	var held: Item = actor.held()
	var b := batch()
	if verb == GameConst.Verb.GRAB:
		if held is FoodItem and can_add(held):
			add_ingredient(actor.take_held(), false)
			return true
		if held is DishItem and can_fill(held):
			return ready_batch().give_portion(held)
		if held == null and b and b.quality() <= 0.0:
			world().despawn(b)
			Audio.play_at(&"trash", fixture.global_position)
			fixture.mark_dirty()
			return true
		return false
	if held is DishItem and can_fill(held):
		return ready_batch().give_portion(held)
	var r := _target()
	if held != null or r == null:
		return false
	machine_fed = false
	_shake(delta * (actor.get("work_speed") if actor.get("work_speed") != null else 1.0), r)
	return true


# --- Machines: ingredients in, strained glasses out ---------------------------

func auto_refuse(it: Item) -> String:
	if it is FoodItem:
		if batch() != null:
			return "still has a drink in it"
		if (it as FoodItem).spoiled:
			return "won't take spoiled food"
		return "" if fits(kind, it.def_id, added) else "doesn't take that"
	if it is DishItem:
		if out_slot().item != null or not accepts_dish(it as DishItem):
			return "has no drink ready to strain"
		return ""
	return "only takes cocktail ingredients and clean glasses"


## A strained glass is the only thing that leaves.
func auto_peek() -> String:
	var s := out_slot()
	if s and s.item is DishItem and is_finished(s.item as DishItem):
		return Automation.kind_key(s.item)
	return ""


func auto_keeps(_it: Item) -> bool:
	return false


func _shake(amount: float, r: ItemDef) -> void:
	_active = 0.25
	work += amount
	if work >= r.made_work:
		work = 0.0
		_last_stage = -1
		make_batch(r)
	fixture.mark_dirty()


func server_tick(delta: float) -> void:
	_active = maxf(_active - delta, 0.0)
	var r := _target()
	if r and machine_fed and fixture.is_working():
		_shake(delta * auto_speed, r)
		return
	var b := batch()
	if b == null or b.def.cook_profile == null or not fixture.is_working():
		_last_stage = -1
		return
	# The ice melts: ice-cold, then watery, then flat.
	var p := b.def.cook_profile
	b.cook += p.rate * stat_mul(&"cook_speed") * delta
	var st := p.stage_index(b.cook)
	if st != _last_stage:
		if _last_stage >= 0 and st == 1:
			Audio.play_at(&"burn_warning", fixture.global_position, -6.0, 1.5)
			world().fx.popup_text(b.global_position + Vector3(0, 0.5, 0), "Strain it!", Pal.UI_WARN)
		_last_stage = st
		b.refresh_visual()
		b.mark_dirty()


func _process(delta: float) -> void:
	if fixture == null:
		return
	_t += delta
	var b := batch()
	if _fill:
		_fill.visible = not added.is_empty() and b == null
		_fill.scale = Vector3(1, 0.4 + 0.6 * minf(added.size() / 3.0, 1.0), 1)
	if _tin:
		var target := _tin_rest
		if b != null:
			target = _tin_rest + Vector3(-0.17, 0.22, 0.14)   # set down beside the glass
		elif _active > 0.0:
			target = _tin_rest + Vector3(sin(_t * 47.0) * 0.012, absf(sin(_t * 31.0)) * 0.04, cos(_t * 39.0) * 0.012)
		_tin.position = _tin.position.lerp(target, clampf(delta * 18.0, 0.0, 1.0))
		_tin.rotation.z = sin(_t * 41.0) * 0.1 if (_active > 0.0 and b == null) else (0.6 if b != null else 0.0)
	Audio.loop(fixture, &"conveyor_loop", _active > 0.0 and b == null)
	if _active > 0.0 and fixture.world:
		if int(_t * 5.0) != int((_t - delta) * 5.0):
			fixture.world.fx.chop_bits(fixture.global_position + Vector3(0.08, 1.05, -0.1), Color(0.85, 0.95, 1.0))


func status_text() -> String:
	var b := batch()
	if b:
		var s := b.def.cook_profile.stage_name(b.cook) if b.def.cook_profile else b.def.display_name
		if b.quality() <= 0.0:
			return "%s: GRAB to tip it out" % s
		return "%s · %d left" % [s, b.portions_left()]
	var r := _target()
	if r and work > 0.0:
		return "Shaking %d%%" % roundi(100.0 * work / maxf(r.made_work, 0.1))
	if r:
		return "%s: hold USE to shake" % names_of(added)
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
