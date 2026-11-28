class_name SimmerPot
extends MenuStation
## A pot on a burner (soup pot, milk pan). Put the ingredients in and it
## heats by itself: warming, then simmering (just right), then boiling, then
## it boils over, spilling on the floor and ruining the pot. Hold USE to stir:
## that calms it back down to a simmer. Ladle (or pour) it out with a bowl or
## a mug while it simmers. Machines can feed it ingredients and empty dishes;
## an auto-stirrer (AutoStirrer) facing it holds it at a simmer.

## How fast stirring brings a boiling pot back (cook units per second).
const STIR_RATE := 0.45
## Stirring never takes it below this far into the "just right" stage.
const STIR_FLOOR := 0.15

@export var fill_path: NodePath          ## Raw ingredients floating before it heats.
@export var loop_sound: StringName = &"fryer_loop"

var _fill: Node3D
var _stir := 0.0          ## > 0 while someone is stirring
var _boiled := false
var _last_stage := -1
var _fx_t := 0.0
var _sync_t := 0.0


func _ready() -> void:
	if not fill_path.is_empty():
		_fill = get_node_or_null(fill_path)


func on_added() -> void:
	var r := result_for(kind, added)
	if r:
		make_batch(r)
		_boiled = false


func query(actor: Node, verb: int) -> Dictionary:
	var held: Item = actor.held()
	var b := batch()
	if verb == GameConst.Verb.GRAB:
		if held is FoodItem:
			if b == null and fits(kind, held.def_id, added):
				if (held as FoodItem).spoiled:
					return {"label": "That %s has gone off" % held.def.display_name.to_lower(), "blocked": true}
				return {"label": "Add %s" % held.def.display_name.to_lower()}
			return {}
		if held is DishItem:
			if can_fill(held):
				return {"label": label_for_fill()}
			if b and b.quality() > 0.0 and b.stage() < b.def.cook_profile.perfect_stage:
				return {"label": "Not ready yet", "blocked": true}
			return {}
		if held == null and b and b.quality() <= 0.0 and out_slot().item == null:
			return {"label": "Tip it out"}
		return {}
	if verb == GameConst.Verb.USE:
		if held is DishItem and can_fill(held):
			return {"label": label_for_fill()}
		if held == null and b and b.def.cook_profile and b.quality() > 0.0 and b.stage() >= 1:
			return {"label": "Stir", "hold": true, "anim": CharacterRig.Anim.CHOP}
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
	if held == null and b:
		_stir = 0.2
		return true
	return false


func server_tick(delta: float) -> void:
	_stir = maxf(_stir - delta, 0.0)
	var b := batch()
	if b == null or b.def.cook_profile == null or not fixture.is_working():
		_last_stage = -1
		return
	var p := b.def.cook_profile
	var r := p.rate * stat_mul(&"cook_speed")
	if p.stage_index(b.cook) >= p.perfect_stage:
		r *= Difficulty.factor("overcook")
	b.cook += r * delta
	var lo: float = p.stage_ends[p.perfect_stage - 1] + STIR_FLOOR
	if _stir > 0.0 and b.cook > lo and not _boiled:
		b.cook = maxf(b.cook - STIR_RATE * delta, lo)
	var st := p.stage_index(b.cook)
	if st != _last_stage:
		if _last_stage >= 0:
			if st == p.perfect_stage:
				Audio.play_at(&"ding", fixture.global_position)
				world().fx.sparkle(b.global_position + Vector3(0, 0.15, 0), Color("ffe08a"))
			elif st > p.perfect_stage and p.stage_quality[st] > 0.0:
				Audio.play_at(&"burn_warning", fixture.global_position)
		_last_stage = st
		b.refresh_visual()
		b.mark_dirty()
	if p.fire_at > 0.0 and b.cook >= p.fire_at and not _boiled:
		_boiled = true
		Audio.play_at(&"splash", fixture.global_position)
		world().disasters.spawn_mess(&"spill", fixture.global_position + fixture.front_vec() * 0.8)
		Events.notify("The %s boiled over!" % b.def.display_name.to_lower(), &"warning")
	_sync_t += delta
	if _sync_t > 0.3:
		_sync_t = 0.0
		b.refresh_visual()
		b.mark_dirty()


func _process(delta: float) -> void:
	if fixture == null:
		return
	if _fill:
		_fill.visible = not added.is_empty()
		_fill.scale = Vector3(1, 0.4 + 0.6 * minf(added.size() / 3.0, 1.0), 1)
	var b := batch()
	var active := b != null and b.def.cook_profile != null and fixture.is_working() and b.quality() > 0.0
	Audio.loop(fixture, loop_sound, active)
	if not active or fixture.world == null:
		return
	_fx_t -= delta
	if _fx_t <= 0.0:
		var p := b.def.cook_profile
		var st := p.stage_index(b.cook)
		_fx_t = 0.2 if st > p.perfect_stage else 0.45
		var pos := b.global_position + Vector3(0, 0.1, 0)
		if st > p.perfect_stage:
			# Rolling boil: big puffs, it's about to go over.
			fixture.world.fx.steam(pos, 1.4, Color(1, 1, 1, 0.75), true)
		else:
			fixture.world.fx.steam(pos, 0.5 + 0.4 * st, Color(1, 1, 1, 0.5), true)


func status_text() -> String:
	var b := batch()
	if b:
		var s := b.def.cook_profile.stage_name(b.cook) if b.def.cook_profile else b.def.display_name
		if b.quality() <= 0.0:
			return "%s: GRAB to tip it out" % s
		return "%s · %d left" % [s, b.portions_left()]
	if added.is_empty():
		var lines := []
		for d in products(kind):
			lines.push_back("%s → %s" % [names_of(d.made_of), Content.display_name(d.portion_item).to_lower()])
		return " · ".join(lines)
	return "Has %s · add %s" % [names_of(added), names_of(missing())]


## Automation (# hook: A2): an auto-stirrer facing the pot calls this every
## tick. It holds the pot near the top of "just right", never lower, and
## can't save a pot that has already boiled over. Returns what it did:
## "none" (nothing in it), "heating", "simmering", "stirring" or "over".
const AUTO_STIR_RATE := 0.3
const AUTO_STIR_BELOW := 0.25

func machine_stir(delta: float) -> String:
	var b := batch()
	if b == null or b.def.cook_profile == null:
		return "none"
	var p := b.def.cook_profile
	if _boiled or b.quality() <= 0.0:
		return "over"
	if b.stage() < p.perfect_stage:
		return "heating"
	var hold: float = p.stage_ends[p.perfect_stage] - AUTO_STIR_BELOW
	if b.cook <= hold:
		return "simmering"
	b.cook = maxf(b.cook - AUTO_STIR_RATE * delta, hold)
	return "stirring"


func get_state() -> Dictionary:
	var d := super.get_state()
	if _boiled:
		d["bo"] = true
	return d


func set_state(d: Dictionary) -> void:
	super.set_state(d)
	_boiled = bool(d.get("bo", false))
