class_name WorkBoard
extends MenuStation
## A prep board where hands do one job to one thing (docs/dev/MENUS.md,
## "Pizza Parlor and Bar"): the dough board folds a filled calzone, the batter
## station coats food in batter. Put the thing on the board (GRAB), hold USE
## until it is done and it turns into what it becomes (ItemDef.becomes). Let
## go early and the work is kept. Loaded by a machine, the board does the job
## by itself, slowly; only the finished product comes out.

## The item tag this board works on ("board_fold", "board_coat").
@export var tag: StringName = &"board_fold"
## "Fold", "Coat": the label of the hold.
@export var verb := "Fold"
## Shown on the board while it works.
@export var piece_path: NodePath

var _piece: Node3D
var _piece_rest := Vector3.ZERO
var _t := 0.0
var _active := 0.0       ## > 0 while somebody (or a machine) is working


func _ready() -> void:
	if not piece_path.is_empty():
		_piece = get_node_or_null(piece_path)
		if _piece:
			_piece_rest = _piece.position


## What is on the board, if it is food.
func piece() -> FoodItem:
	return batch()


## True for something this board can still work on.
func is_raw(it: Item) -> bool:
	return it is FoodItem and it.def.becomes != &"" and it.matches(String(tag))


func _name_of(it: Item) -> String:
	return it.def.display_name.to_lower()


func query(actor: Node, verb_id: int) -> Dictionary:
	var held: Item = actor.held()
	var p := piece()
	if verb_id == GameConst.Verb.GRAB:
		if is_raw(held):
			if p:
				return {"label": "The board is busy", "blocked": true}
			if (held as FoodItem).spoiled:
				return {"label": "That %s has gone off" % _name_of(held), "blocked": true}
			return {"label": "Put %s on the board" % _name_of(held)}
		if p:
			if held == null:
				return {"label": "Take %s" % _name_of(p)}
			if held is DishItem and held.can_receive(p):
				return {"label": "Add %s" % _name_of(p)}
		return {}
	if verb_id == GameConst.Verb.USE and held == null and p and is_raw(p):
		var d := p.def
		return {"label": "%s it" % verb, "hold": true, "progress": p.chop / maxf(d.made_work, 0.1), "anim": CharacterRig.Anim.CHOP}
	return {}


func perform(actor: Node, verb_id: int, delta: float) -> bool:
	var held: Item = actor.held()
	var p := piece()
	if verb_id == GameConst.Verb.GRAB:
		if is_raw(held) and p == null and not (held as FoodItem).spoiled:
			wslot().put(actor.take_held())
			held.bump()
			held.mark_dirty()
			machine_fed = false
			Audio.play_at(&"putdown", fixture.global_position)
			fixture.mark_dirty()
			return true
		if p:
			if held == null:
				actor.hold(wslot().take())
				Audio.play_at(&"pickup", fixture.global_position)
			elif held is DishItem and held.can_receive(p):
				held.receive(p)
			else:
				return false
			fixture.mark_dirty()
			return true
		return false
	if p and is_raw(p) and held == null:
		machine_fed = false
		var speed: float = actor.get("work_speed") if actor.get("work_speed") != null else 1.0
		_work(p, delta * speed * stat_mul(&"chop_speed"))
		return true
	return false


## Adds `amount` seconds of work; at the end the piece becomes its product.
func _work(p: FoodItem, amount: float) -> void:
	_active = 0.25
	var before := int(p.chop * 4.0)
	p.chop += amount
	if int(p.chop * 4.0) != before:
		Audio.play_at(&"chop_%d" % randi_range(1, 3), fixture.global_position, -4.0)
	if p.chop >= p.def.made_work:
		var into := p.def.becomes
		world().despawn(p)
		var made := world().spawn_item(into, {}, {"slot": [fixture.net_id, work_slot]})
		if made:
			made.bump()
		Audio.play_at(&"ding", fixture.global_position, -4.0)
		world().fx.sparkle(fixture.global_position + Vector3(0, 1.0, 0), Content.item(into).color if Content.item(into) else Color.WHITE)
	else:
		p.mark_dirty()
	fixture.mark_dirty()


# --- Machines -----------------------------------------------------------------

func auto_insert(it: Item) -> bool:
	if is_raw(it) and piece() == null and not (it as FoodItem).spoiled and fixture.is_working():
		wslot().put(it)
		it.mark_dirty()
		machine_fed = true
		fixture.mark_dirty()
		return true
	return false


func auto_refuse(it: Item) -> String:
	if not is_raw(it):
		return "only takes things it can work on"
	if piece() != null:
		return "is busy"
	return ""


## Only the finished product comes out (never something half-worked).
func auto_extract() -> Item:
	var p := piece()
	if p and not is_raw(p):
		return wslot().take()
	return null


func auto_peek() -> String:
	var p := piece()
	return Automation.kind_key(p) if p and not is_raw(p) else ""


## Half-worked food stays on the board.
func auto_keeps(it: Item) -> bool:
	return it == piece() and is_raw(it)


func server_tick(delta: float) -> void:
	_active = maxf(_active - delta, 0.0)
	var p := piece()
	if p and is_raw(p) and machine_fed and fixture.is_working():
		_work(p, delta * auto_speed)


func _process(delta: float) -> void:
	if fixture == null or _piece == null:
		return
	_t += delta
	# The board bobs while it is worked.
	var on := _active > 0.0
	_piece.position = _piece_rest + (Vector3(0, 0, sin(_t * 18.0) * 0.05) if on else Vector3.ZERO)
	_piece.rotation.y = sin(_t * 9.0) * 0.12 if on else 0.0


func status_text() -> String:
	var p := piece()
	if p == null:
		return "Put %s on the board" % ("a filled calzone" if tag == &"board_fold" else "food to coat")
	if is_raw(p):
		return "%s: %d%%" % [verb, roundi(100.0 * p.chop / maxf(p.def.made_work, 0.1))]
	return "%s is ready" % p.def.display_name
