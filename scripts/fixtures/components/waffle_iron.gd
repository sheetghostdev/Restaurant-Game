class_name WaffleIron
extends MenuStation
## A flip-over waffle iron. Pour batter in (GRAB) and it closes and cooks.
## When it beeps ("Flip it!") press USE to turn the iron over so both sides
## cook; then take the waffle out when golden. Don't flip in time and the
## bottom burns. Loaded by a machine, it turns itself over (a little late).

## How long it waits on "Flip it!" before the underside burns.
const BURN_AFTER := 5.0
## A machine-loaded iron flips itself after this long.
const AUTO_FLIP := 2.5

@export var lid_path: NodePath

var flipped := false
var _wait := 0.0
var _lid: Node3D
var _spin := 0.0          ## flip animation, 1 -> 0
var _fx_t := 0.0


func _ready() -> void:
	if not lid_path.is_empty():
		_lid = get_node_or_null(lid_path)


func waffle() -> FoodItem:
	var b := batch()
	return b if b and b.def.cook_profile and b.def.cook_profile.heat == &"waffle" else null


## The cook value it waits at until flipped: just inside "Flip it!".
func _flip_hold(p: CookProfile) -> float:
	return p.stage_ends[1] - 0.01


func _in_flip_stage(w: FoodItem) -> bool:
	return not flipped and w.stage() == 1


func _is_batter(it: Item) -> bool:
	if not (it is FoodItem) or it.def.becomes == &"":
		return false
	var d := Content.item(it.def.becomes)
	return d != null and d.cook_profile != null and d.cook_profile.heat == &"waffle"


func query(actor: Node, verb: int) -> Dictionary:
	var held: Item = actor.held()
	var w := waffle()
	if verb == GameConst.Verb.GRAB:
		if _is_batter(held):
			if w:
				return {"label": "There's a waffle in it", "blocked": true}
			if (held as FoodItem).spoiled:
				return {"label": "That batter has gone off", "blocked": true}
			return {"label": "Pour in the batter"}
		if w and (flipped or w.quality() <= 0.0):
			if held == null:
				return {"label": "Take %s" % w.display_name()}
			if held is DishItem and held.can_receive(w):
				return {"label": "Add %s" % w.display_name()}
		elif w and held == null:
			return {"label": "Flip it first" if w.stage() >= 1 else "Still cooking", "blocked": true}
		return {}
	if verb == GameConst.Verb.USE and held == null and w and not flipped:
		if _in_flip_stage(w):
			return {"label": "Flip!", "anim": CharacterRig.Anim.CHOP}
		return {"label": "Wait for the beep", "blocked": true}
	return {}


func perform(actor: Node, verb: int, _delta: float) -> bool:
	var held: Item = actor.held()
	var w := waffle()
	if verb == GameConst.Verb.GRAB:
		if _is_batter(held) and w == null:
			_load(actor.take_held(), false)
			return true
		if w and (flipped or w.quality() <= 0.0):
			if held == null:
				actor.hold(wslot().take())
			elif held is DishItem and held.can_receive(w):
				held.receive(w)
			else:
				return false
			flipped = false
			Audio.play_at(&"pickup", fixture.global_position)
			fixture.mark_dirty()
			return true
		return false
	if w and _in_flip_stage(w):
		_flip()
		return true
	return false


func _load(batter: Item, by_machine: bool) -> void:
	var into := batter.def.becomes
	world().despawn(batter)
	world().spawn_item(into, {}, {"slot": [fixture.net_id, work_slot]})
	flipped = false
	_wait = 0.0
	machine_fed = by_machine
	Audio.play_at(&"sizzle_loop", fixture.global_position, -6.0)
	fixture.mark_dirty()


func _flip() -> void:
	flipped = true
	_wait = 0.0
	_spin = 1.0
	Audio.play_at(&"whoosh", fixture.global_position)
	fixture.mark_dirty()


func auto_insert(it: Item) -> bool:
	if _is_batter(it) and waffle() == null and fixture.is_working():
		_load(it, true)
		return true
	return false


## What auto_extract would hand an arm: a flipped, golden waffle. # hook: A2
func auto_peek() -> String:
	var w := waffle()
	if w and flipped and w.stage() >= w.def.cook_profile.perfect_stage:
		return Automation.kind_key(w)
	return ""


func auto_extract() -> Item:
	var w := waffle()
	if w and flipped and w.stage() >= w.def.cook_profile.perfect_stage:
		flipped = false
		fixture.mark_dirty()
		return wslot().take()
	return null


func server_tick(delta: float) -> void:
	var w := waffle()
	if w == null or not fixture.is_working():
		return
	var p := w.def.cook_profile
	var was := w.stage()
	if not flipped and w.cook >= _flip_hold(p):
		# Waiting to be turned over: the underside keeps going.
		_wait += delta
		if machine_fed and _wait >= AUTO_FLIP:
			_flip()
		elif _wait >= BURN_AFTER:
			w.cook = p.stage_ends[p.stage_ends.size() - 2] + 0.01
			flipped = true
			Audio.play_at(&"burn_warning", fixture.global_position)
			Events.notify("A waffle burnt: flip it when it beeps", &"warning")
	else:
		var r := p.rate * stat_mul(&"cook_speed")
		if flipped and w.stage() >= p.perfect_stage:
			r *= Difficulty.factor("overcook")
		w.cook += r * delta
		if not flipped:
			w.cook = minf(w.cook, _flip_hold(p))
	if w.stage() != was:
		if w.stage() == 1:
			Audio.play_at(&"timer_ring", fixture.global_position)
		elif w.stage() == p.perfect_stage:
			Audio.play_at(&"ding", fixture.global_position)
		w.refresh_visual()
		w.mark_dirty()
		fixture.mark_dirty()


func _process(delta: float) -> void:
	if fixture == null:
		return
	if _lid:
		# Turning the iron over: the body spins half a turn on its stand.
		_spin = maxf(_spin - delta * 2.5, 0.0)
		_lid.rotation.z = _spin * PI
	var w2 := waffle()
	if w2 and fixture.world and fixture.is_working():
		_fx_t -= delta
		if _fx_t <= 0.0:
			_fx_t = 0.4
			var pos := fixture.global_position + Vector3(0, 1.0, 0)
			if not flipped and _wait > 2.0:
				fixture.world.fx.smoke(pos, 0.6, true)
			else:
				fixture.world.fx.steam(pos, 0.6, Color(1, 1, 1, 0.5), true)


func status_text() -> String:
	var w := waffle()
	if w == null:
		return "Pour in waffle batter"
	var s := w.def.cook_profile.stage_name(w.cook)
	if _in_flip_stage(w):
		return "Flip it! (USE)"
	return s


func get_state() -> Dictionary:
	var d := super.get_state()
	if flipped:
		d["f"] = true
	if _wait > 0.0:
		d["wt"] = snappedf(_wait, 0.1)
	return d


func set_state(d: Dictionary) -> void:
	super.set_state(d)
	var was := flipped
	flipped = bool(d.get("f", false))
	_wait = float(d.get("wt", 0.0))
	if flipped and not was:
		_spin = 1.0
