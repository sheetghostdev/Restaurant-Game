class_name FoodItem
extends Item
## An ingredient or prepared component. Tracks cooking and chopping progress.
##
## Batches (ItemDef.portions > 0: a tray of muffins, a pot of soup, a whole
## pie, a tub of ice cream) hand out one portion at a time. Shells
## (ItemDef.fill_with: a pie shell) are filled by putting food on them.

var cook := 0.0
var chop := 0.0         ## Chopping, cutting a whole pie, or scooping: work done so far.
var left := -1          ## Batches (a tray of muffins): portions still in it.
var cut := false        ## Whole pies and cakes: cut into slices yet?
var filled: Array[StringName] = []   ## Shells: what has gone in so far.
var _model: Node3D

## Where the portions of a batch sit on its tray (a 2 × 2 muffin tin).
const PORTION_SPOTS := [Vector3(-0.075, 0.035, -0.075), Vector3(0.075, 0.035, -0.075), Vector3(-0.075, 0.035, 0.075), Vector3(0.075, 0.035, 0.075)]
## How far a "level" batch's surface sinks when it is nearly empty.
const LEVEL_DROP := 0.07


func portions_left() -> int:
	return left if left >= 0 else def.portions


## Whole pies and cakes must be cut before slices come off.
func needs_cutting() -> bool:
	return def.cut_work > 0.0 and not cut


func _build_model() -> void:
	_model = make_visual(def, portions_left(), cut, filled)
	if def.base_model != &"":
		visual.add_child(Models.instance(def.base_model))
	visual.add_child(_model)


## The tinted part of `d`'s model (the tin is added separately): portions in
## their spots, a whole or cut cake, a sinking surface, or a filled shell.
static func make_visual(d: ItemDef, n_left: int, is_cut: bool, fill: Array = []) -> Node3D:
	if d.portions > 0:
		match d.portion_style:
			"cake":
				var key := d.model
				if is_cut and d.cut_model != &"":
					key = StringName("%s_%d" % [d.cut_model, clampi(n_left, 1, d.portions)])
				return Models.instance(key)
			"level":
				var m := Models.instance(d.model)
				m.position.y = -LEVEL_DROP * (1.0 - float(n_left) / float(maxi(d.portions, 1)))
				var holder := Node3D.new()
				holder.add_child(m)
				return holder
			_:
				var tray := Node3D.new()
				for k in mini(n_left, PORTION_SPOTS.size()):
					var p := Models.instance(d.model)
					p.position = PORTION_SPOTS[k]
					tray.add_child(p)
				return tray
	var root := Models.instance(d.model)
	if not d.fill_with.is_empty() and not fill.is_empty():
		# A shell shows its filling rising as it goes in.
		var f := Models.instance(StringName(String(d.model) + "_fill"))
		f.scale = Vector3(1, float(fill.size()) / float(d.fill_with.size()), 1)
		var holder2 := Node3D.new()
		holder2.add_child(root)
		holder2.add_child(f)
		return holder2
	return root


## A stand-alone model of `d` cooked to `ck` (icons, recipe book): the tin
## and every portion for batches.
static func make_model(d: ItemDef, ck := 0.0, is_cut := false) -> Node3D:
	var root := Node3D.new()
	if d.base_model != &"":
		root.add_child(Models.instance(d.base_model))
	var tinted := make_visual(d, d.portions, is_cut)
	if d.cook_profile:
		tinted.set_meta(&"content", {"id": d.id, "ck": ck})
	root.add_child(tinted)
	return root


func refresh_visual() -> void:
	if _model == null:
		return
	var c := Color.WHITE
	if def.cook_profile:
		c = def.cook_profile.color_at(cook)
	set_mult(c, _model)
	set_tint(Pal.SPOILED, 0.6 if spoiled else 0.0, _model)


func display_name() -> String:
	var n := super.display_name()
	if def.cook_profile and not spoiled:
		n += " (%s)" % def.cook_profile.stage_name(cook)
	if def.portions > 0 and not needs_cutting():
		n += " ×%d" % portions_left()
	return n


## Pots of soup and blender jugs stay in their station; everything else can
## be carried.
func can_pick_up(_actor: Node) -> bool:
	return def.made_at == &""


# --- Batches: USE takes one portion (onto a plate you're holding, or into
# your hands), cooked just like the batch. The empty tin is cleared away.

func use_query(actor: Node) -> Dictionary:
	if def.portions <= 0 or portions_left() <= 0 or spoiled:
		return {}
	var pd := Content.item(def.portion_item)
	var name := pd.display_name if pd else "one"
	if def.cook_profile and stage() < def.cook_profile.perfect_stage:
		return {"label": "Cook it first" if def.made_at != &"" else "Bake it first", "blocked": true}
	if needs_cutting():
		return {"label": "Cut it on a slicing stand first", "blocked": true}   # hook: V3 (the stand's new name)
	var held: Item = actor.held()
	if held == null:
		if def.made_at != &"":
			return {"label": "Hold a %s to serve it" % ("glass or mug" if pd and _mug_only(pd) else "plate"), "blocked": true}
		if def.portion_work > 0.0:
			return {"label": "%s a %s" % [portion_verb(def), name.to_lower()], "hold": true, "progress": chop / def.portion_work}
		return {"label": "Take a %s" % name.to_lower()}
	if held is DishItem and RecipeManager.can_add_food(held as DishItem, def.portion_item):
		var verb := portion_verb(def)
		if def.portion_work > 0.0:
			return {"label": "%s a %s" % [verb, name.to_lower()], "hold": true, "progress": chop / def.portion_work}
		return {"label": "%s a %s" % [verb, name.to_lower()]}
	return {}


## "Ladle", "Pour", "Scoop" or "Add": what taking a portion looks like.
static func portion_verb(d: ItemDef) -> String:
	match d.made_at:
		&"pot":
			return "Ladle"
		&"pan", &"blender":
			return "Pour"
		&"shaker":   # hook: C2 (cocktails are strained)
			return "Strain"
	if d.portion_work > 0.0:
		return "Scoop"
	return "Add"


## True if the portion only goes in a cup (every recipe using it is a drink).
static func _mug_only(pd: ItemDef) -> bool:
	var any := false
	for r in Content.recipes.values():
		var rd := r as RecipeDef
		if rd.required.has(pd.id) or rd.optional.has(pd.id):
			any = true
			if rd.container != "mug":
				return false
	return any


func use_perform(actor: Node, delta: float) -> bool:
	var q := use_query(actor)
	if q.is_empty() or q.get("blocked", false):
		return false
	if def.portion_work > 0.0:
		chop += delta
		if chop < def.portion_work:
			mark_dirty()
			return true
		chop = 0.0
	return give_portion(actor.held(), actor)


## Takes one portion onto `dish` (or into `actor`'s hands when dish is null).
## Used by players and by station components feeding machines.
func give_portion(dish: Item, actor: Node = null) -> bool:
	if def.portions <= 0 or portions_left() <= 0 or needs_cutting():
		return false
	var one: FoodItem = world.spawn_item(def.portion_item, {"ck": cook}, {"none": true})
	if one == null:
		return false
	if dish is DishItem:
		(dish as DishItem).receive(one)
	elif actor:
		actor.hold(one)
	else:
		world.despawn(one)
		return false
	Audio.play_at(&"crate_take", global_position)
	left = portions_left() - 1
	if left <= 0:
		world.despawn(self)
	else:
		rebuild_visual()
		bump()
		mark_dirty()
	return true


func quality() -> float:
	if spoiled:
		return 0.0
	if def.cook_profile:
		return def.cook_profile.quality(cook)
	return 1.0


func stage() -> int:
	return def.cook_profile.stage_index(cook) if def.cook_profile else 0


func is_untouched() -> bool:
	return cook <= 0.0 and chop <= 0.0 and not spoiled


func can_cook_on(heat: StringName) -> bool:
	return def.cook_profile != null and def.cook_profile.heat == heat


# --- Shells: put the filling on (by hand or off a belt) and it becomes the
# filled item (pie shell + 2 × sliced apple = an unbaked apple pie).

## Could `id` still go into this shell?
func fill_fits(id: StringName) -> bool:
	if def.fill_with.is_empty() or spoiled:
		return false
	return filled.count(id) < def.fill_with.count(id)


func can_receive(other: Item) -> bool:
	# Holding a clean plate over food: the food goes onto the plate instead.
	if other is FoodItem and not (other as FoodItem).spoiled:
		return fill_fits(other.def_id)
	return false


func receive(other: Item) -> void:
	if not (other is FoodItem) or not fill_fits(other.def_id):
		return
	filled.push_back(other.def_id)
	world.despawn(other)
	rebuild_visual()
	bump()
	mark_dirty()
	if filled.size() >= def.fill_with.size() and def.fill_into != &"":
		# Complete: at the end of the frame (whoever filled it is still
		# looking at this item) it turns into what it was being filled for.
		_finish_fill.call_deferred()


func _finish_fill() -> void:
	if not is_instance_valid(self) or is_queued_for_deletion() or world == null:
		return
	var loc := get_location()
	var sp := spoil_time
	world.despawn(self)
	var made := world.spawn_item(def.fill_into, {"sp": sp}, loc)
	if made:
		made.bump()
		Audio.play_at(&"ding", made.global_position, -6.0)


func get_state() -> Dictionary:
	var d := super.get_state()
	if cook > 0.0:
		d["ck"] = snappedf(cook, 0.001)
	if chop > 0.0:
		d["ch"] = snappedf(chop, 0.01)
	if left >= 0:
		d["pl"] = left
	if cut:
		d["cu"] = true
	if not filled.is_empty():
		d["fl"] = filled.map(func(x): return String(x))
	return d


func set_state(d: Dictionary) -> void:
	super.set_state(d)
	cook = d.get("ck", 0.0)
	chop = d.get("ch", 0.0)
	var pl := int(d.get("pl", -1))
	var cu := bool(d.get("cu", false))
	var fl: Array[StringName] = []
	for x in d.get("fl", []):
		fl.push_back(StringName(x))
	if pl != left or cu != cut or fl != filled:
		left = pl
		cut = cu
		filled = fl
		rebuild_visual()
	refresh_visual()
