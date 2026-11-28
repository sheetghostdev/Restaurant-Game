class_name DishPlating
## Arranges food models on a plate so a finished dish reads at a glance. The
## layout is data (ItemDef.plate_style / plating, RecipeDef.plating): the
## leading item picks a style ("burger", "pizza", "fries" ...) and every item
## says how it is drawn in it. Things without a spec for the style sit on the
## side; with no style at all, the food is set out in a ring. See
## docs/dev/MENUS.md.

## Where food without a place in the style sits (fries beside a burger).
const SIDE_SPEC := {"pos": Vector3(0.12, 0.0, 0.08), "scale": 0.7, "side": true}
## The plate's top surface.
const PLATE_TOP := 0.03

## What an empty drink vessel looks like here: mugs where coffee is on the
## menu, clear glasses everywhere else. Filled drinks always show their own
## vessel (see vessel_key), so soda never looks like hot chocolate.
static var cup := &"mug"


static func set_format(f: RestaurantFormatDef) -> void:
	cup = &"mug" if f == null or f.menu.has(&"coffee") or f.menu.has(&"latte") else &"glass"


static func cup_word(plural := false) -> String:
	if cup == &"glass":
		return "Glasses" if plural else "Glass"
	return "Mugs" if plural else "Mug"


## The content that leads among `contents` by `rank_of` (an ItemDef ->
## int), or null.
static func _leader(contents: Array, field: String) -> ItemDef:
	var best: ItemDef = null
	for c in contents:
		var d := Content.item(c["id"])
		if d == null or int(d.get(field)) <= 0:
			continue
		if best == null or int(d.get(field)) > int(best.get(field)):
			best = d
	return best


## The model for a single drink vessel holding `contents`: a drink with its
## own glass (ItemDef.vessel: beer, soda, a milkshake) shows that, other
## drinks a mug, an empty one the restaurant's cup. `level` (0..1) is how
## much is left: glasses with levels come in quarter steps.
static func vessel_key(contents: Array, dirty := false, level := 1.0) -> StringName:
	if contents.is_empty():
		return StringName(String(cup) + ("_dirty" if dirty else ""))
	var lead: ItemDef = null
	for c in contents:
		var d := Content.item(c["id"])
		if d and d.vessel != &"" and (lead == null or d.mug_rank > lead.mug_rank):
			lead = d
	if lead == null:
		return &"mug"
	if not lead.vessel_levels:
		return lead.vessel
	var q := quarters(minf(level, drink_level(contents)))
	return StringName(String(lead.vessel) + ("" if q >= 4 else "_%d" % q))


## 1..4: how many quarters of a drink to show for `level`.
static func quarters(level: float) -> int:
	return clampi(ceili(level * 4.0 - 0.001), 1, 4)


## How full a cup is while the machine is still pouring: it fills up during
## the first cooking stage ("Pouring", "Weak").
static func drink_level(contents: Array) -> float:
	var lv := 1.0
	for c in contents:
		var d := Content.item(c["id"])
		if d and d.cook_profile and (d.cook_profile.heat == &"pour" or d.cook_profile.heat == &"brew"):
			var first: float = d.cook_profile.stage_ends[0]
			lv = minf(lv, clampf(float(c.get("ck", 0.0)) / maxf(first, 0.01), 0.25, 1.0))
	return lv


## The style a plate with these contents is laid out in.
static func style_of(contents: Array) -> StringName:
	var ids := []
	for c in contents:
		ids.push_back(c["id"])
	var r := _recipe_for(ids, "plate")
	if r and r.plating != "":
		return StringName(r.plating)
	var lead := _leader(contents, "plate_rank")
	return lead.plate_style if lead else &"ring"


## Any recipe (not just today's menu) these contents make exactly.
static func _recipe_for(ids: Array, cont: String) -> RecipeDef:
	var best: RecipeDef = null
	for r in Content.recipes.values():
		var rd := r as RecipeDef
		if rd.container == cont and rd.is_satisfied_by(ids) and (best == null or rd.required.size() > best.required.size()):
			best = rd
	return best


static func build(dish: DishItem, parent: Node3D, parts: Array[Node3D]) -> void:
	lay_out(dish.contents, parent, parts)


## Places a plate's food: the generic layout engine (see the class comment).
static func lay_out(contents: Array, parent: Node3D, parts: Array[Node3D]) -> void:
	var style := style_of(contents)
	if style == &"ring":
		_ring(contents, parent, parts)
		return
	var stack := []
	var side := []
	for i in contents.size():
		var c: Dictionary = contents[i]
		var d := Content.item(c["id"])
		if d == null:
			continue
		var spec := d.plate_spec(style)
		if spec.is_empty():
			side.push_back(c)
		else:
			stack.push_back([float(spec.get("order", d.plate_layer)), i, c, d, spec])
	stack.sort_custom(func(a, b): return a[0] < b[0] or (a[0] == b[0] and a[1] < b[1]))
	var y := PLATE_TOP
	var caps := []
	for e in stack:
		var c: Dictionary = e[2]
		var d: ItemDef = e[3]
		var spec: Dictionary = e[4]
		var tinted := c
		if spec.has("tint"):
			var other := _find(contents, StringName(spec["tint"]))
			if not other.is_empty():
				tinted = other
		var pos: Vector3 = spec.get("pos", Vector3.ZERO)
		if spec.has("base"):
			_add(parent, parts, StringName(spec["base"]), Vector3(pos.x, y, pos.z), {}, float(spec.get("base_yaw", 0.0)))
		var model := StringName(spec.get("model", d.model))
		_add_spec(parent, parts, model, Vector3(pos.x, y + pos.y, pos.z), tinted, spec)
		y += float(spec.get("height", 0.0))
		if spec.has("cap"):
			caps.push_back([StringName(spec["cap"]), tinted])
	for cap in caps:
		_add(parent, parts, cap[0], Vector3(0, y, 0), cap[1])
	for c in side:
		var d2 := Content.item(c["id"])
		_add_spec(parent, parts, d2.model, Vector3(0.12, PLATE_TOP, 0.08), c, SIDE_SPEC)


static func _add_spec(parent: Node3D, parts: Array[Node3D], key: StringName, pos: Vector3, content: Dictionary, spec: Dictionary) -> Node3D:
	var n := _add(parent, parts, key, pos, content, float(spec.get("yaw", 0.0)))
	var s = spec.get("scale", 1.0)
	n.scale = s if s is Vector3 else Vector3.ONE * float(s)
	_melt(n, content, parent)
	return n


static func _add(parent: Node3D, parts: Array[Node3D], key: StringName, pos: Vector3, content: Dictionary, yaw := 0.0, scl := 1.0) -> Node3D:
	var n := Models.instance(key)
	n.position = pos
	n.rotation.y = yaw
	n.scale = Vector3.ONE * scl
	parent.add_child(n)
	if not content.is_empty():
		n.set_meta(&"content", content)
		parts.push_back(n)
	return n


## Ice cream slumps and spreads into a puddle as it melts.
static func _melt(n: Node3D, content: Dictionary, parent: Node3D) -> void:
	var d := Content.item(content.get("id", &""))
	if d == null or d.melt_seconds <= 0.0:
		return
	var f := melt_frac(content)
	if f <= 0.0:
		return
	n.scale = Vector3(n.scale.x * (1.0 + f * 0.25), n.scale.y * (1.0 - f * 0.6), n.scale.z * (1.0 + f * 0.25))
	if f >= 0.25:
		var p := Models.instance(&"melt_puddle")
		p.position = Vector3(n.position.x, n.position.y + 0.002, n.position.z)
		p.scale = Vector3.ONE * (0.6 + f * 0.7)
		parent.add_child(p)


## 0..1: how far a melting content has gone, in quarter steps (so the dish
## only rebuilds a few times).
static func melt_frac(content: Dictionary) -> float:
	if content.get("sd", false):
		return 1.0
	var d := Content.item(content.get("id", &""))
	if d == null or d.melt_seconds <= 0.0:
		return 0.0
	return floorf(clampf(float(content.get("mt", 0.0)) / d.melt_seconds, 0.0, 1.0) * 4.0) / 4.0


static func _find(contents: Array, id: StringName) -> Dictionary:
	for c in contents:
		if c["id"] == id:
			return c
	return {}


## No leading item: everything in a ring round the middle of the plate.
static func _ring(contents: Array, parent: Node3D, parts: Array[Node3D]) -> void:
	var n := contents.size()
	for k in n:
		var c: Dictionary = contents[k]
		var d := Content.item(c["id"])
		if d == null:
			continue
		var a := TAU * k / maxf(n, 1)
		var off := Vector3(cos(a), 0, sin(a)) * (0.07 if n > 1 else 0.0)
		var spec := d.plate_spec(&"ring")
		var pos: Vector3 = off + spec.get("pos", Vector3.ZERO)
		var sp := {"scale": spec.get("scale", 0.85), "yaw": spec.get("yaw", 0.0)}
		_add_spec(parent, parts, StringName(spec.get("model", d.model)), Vector3(pos.x, PLATE_TOP + pos.y, pos.z), c, sp)


## A perfectly cooked example of a recipe (for bubbles, tickets and icons).
static func make_recipe_model(r: RecipeDef) -> Node3D:
	return make_order_model(r, [])


## The exact dish an order asks for (recipe plus chosen extras), cooked just
## right: what thought bubbles and ticket pictures show.
static func make_order_model(r: RecipeDef, extras: Array) -> Node3D:
	var root := Node3D.new()
	var contents := []
	for id in r.required + extras:
		var d := Content.item(id)
		var ck := 0.0
		if d and d.cook_profile:
			var p := d.cook_profile
			var i := p.perfect_stage
			var lo := 0.0 if i == 0 else p.stage_ends[i - 1]
			ck = (lo + p.stage_ends[i]) * 0.5
		contents.push_back({"id": id, "ck": ck})
	var parts: Array[Node3D] = []
	if r.container == "mug":
		var key := vessel_key(contents)
		root.add_child(Models.instance(key))
		fill_mug(contents, root, parts)
	else:
		root.add_child(Models.instance(&"plate"))
		lay_out(contents, root, parts)
	return root


## The drink in a vessel. In a mug: the surface of the leading drink (or the
## recipe's own, a latte's foam heart) just above the mug's cap. In a
## layered glass (a parfait): each content's "glass" spec, bottom to top.
static func fill_mug(contents: Array, parent: Node3D, parts: Array[Node3D], level := 1.0) -> void:
	var glass := false
	for c in contents:
		var d := Content.item(c["id"])
		if d and d.vessel != &"":
			glass = true
	if glass:
		_glass_layers(contents, parent, parts)
		return
	var ids := []
	for c in contents:
		ids.push_back(c["id"])
	var key := &""
	var tint := {}
	var r := _recipe_for(ids, "mug")
	if r and r.fill_model != &"":
		key = r.fill_model
	else:
		var lead := _leader(contents, "mug_rank")
		if lead:
			key = lead.mug_fill
			if lead.mug_tint:
				tint = _find(contents, lead.id)
	if key == &"":
		return
	var fill := Models.instance(key)
	# The mug is hollow: the drink's surface sits at its level inside.
	var lv := float(quarters(minf(level, drink_level(contents)))) / 4.0
	fill.position = Vector3(0, 0.02 + 0.086 * lv, 0)
	parent.add_child(fill)
	if not tint.is_empty():
		fill.set_meta(&"content", tint)
		parts.push_back(fill)


## Layers inside a glass that shows its contents (ItemDef.plating "glass").
static func _glass_layers(contents: Array, parent: Node3D, parts: Array[Node3D]) -> void:
	var y := 0.0
	for c in contents:
		var d := Content.item(c["id"])
		if d == null:
			continue
		var spec := d.plate_spec(&"glass")
		if spec.is_empty():
			continue
		var pos: Vector3 = spec.get("pos", Vector3.ZERO)
		_add_spec(parent, parts, StringName(spec.get("model", d.model)), Vector3(pos.x, y + pos.y, pos.z), c, spec)
		y += float(spec.get("height", 0.0))


## Applies cooking colours to every part tagged with a "content" meta. Call it
## after the model is in the scene tree (instance uniforms need a live instance).
static func apply_colors(root: Node) -> void:
	if root.has_meta(&"content"):
		var c: Dictionary = root.get_meta(&"content", {})
		var d := Content.item(c.get("id", &""))
		if d and d.cook_profile:
			var col := d.cook_profile.color_at(c.get("ck", 0.0))
			for mi in Item._mesh_instances(root):
				mi.set_instance_shader_parameter(&"mult", Vector3(col.r, col.g, col.b))
	for ch in root.get_children():
		apply_colors(ch)
