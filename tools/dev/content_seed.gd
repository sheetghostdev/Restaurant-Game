extends Node
## Dev tool: writes the default content as .tres resources under res://resources.
## The .tres files are the source of truth for designers (edit them in the
## inspector); this seed exists to bootstrap / reset the default content set.
## Run: tools/dev/gd.sh seed
##
## The content itself lives in modules, one file per topic and package:
## every `tools/dev/seed/NN_topic.gd` with `static func run(s) -> void` is run
## in name order, with this node as `s` for the helpers below (`_item`,
## `_fixture`, `_recipe`, `_upgrade`, `_blueprint`, ...). Add content in your
## own module file rather than someone else's.

const R := "res://resources"
const MODULES := "res://tools/dev/seed"


func _ready() -> void:
	for path in module_paths():
		var m := load(path) as GDScript
		if m == null or not m.has_method("run"):
			printerr("Seed module without run(s): ", path)
			continue
		m.call("run", self)
	print("Content seed written.")
	get_tree().quit()


## Every seed module, in name order.
static func module_paths() -> Array[String]:
	var out: Array[String] = []
	var d := DirAccess.open(MODULES)
	if d == null:
		printerr("No seed modules in ", MODULES)
		return out
	for n in d.get_files():
		# Exported builds list compiled scripts with suffixes; the seed only
		# runs from the project, but be tolerant.
		var f := n.trim_suffix(".remap")
		if f.ends_with(".gd") and not out.has(MODULES.path_join(f)):
			out.push_back(MODULES.path_join(f))
	out.sort()
	return out


func _save(r: Resource, path: String) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var err := ResourceSaver.save(r, path)
	if err != OK:
		printerr("Failed to save ", path, " ", err)


# -----------------------------------------------------------------------------

func _cook(heat: StringName, rate: float, names: Array, ends: Array, quality: Array, colors: Array, perfect: int, smoke: float, fire: float) -> CookProfile:
	var c := CookProfile.new()
	c.heat = heat
	c.rate = rate
	c.stage_names = PackedStringArray(names)
	c.stage_ends = PackedFloat32Array(ends)
	c.stage_quality = PackedFloat32Array(quality)
	c.stage_colors = PackedColorArray(colors)
	c.perfect_stage = perfect
	c.smoke_from = smoke
	c.fire_at = fire
	return c


func _item(id: String, name: String, cls: String, model: String, color: Color, tags: Array, opts := {}) -> void:
	var d := ItemDef.new()
	d.id = StringName(id)
	d.display_name = name
	d.item_class = cls
	d.model = StringName(model)
	d.color = color
	d.tags = PackedStringArray(tags)
	for k in opts:
		var cur = d.get(k)
		if cur is Array and opts[k] is Array:
			(cur as Array).assign(opts[k])   # typed arrays (mixed_from)
		else:
			d.set(k, opts[k])
	_save(d, "%s/ingredients/%s.tres" % [R, id])


func _supply(id: String, name: String, item: String, qty: int, price: float, container: String, cold: bool, order: int, desc: String) -> void:
	var s := SupplyDef.new()
	s.id = StringName(id)
	s.display_name = name
	s.item_id = StringName(item)
	s.quantity = qty
	s.price = price
	s.container = container
	s.needs_cold = cold
	s.default_order = order
	s.description = desc
	_save(s, "%s/supplies/%s.tres" % [R, id])


func _recipe(id: String, name: String, cont: String, req: Array, opt: Array, price: float, weight: float, eat: float, plating: String, color: Color, steps: Array, day := 1, short := "") -> void:
	var r := RecipeDef.new()
	r.id = StringName(id)
	r.display_name = name
	r.short_name = short
	r.container = cont
	var rq: Array[StringName] = []
	for x in req:
		rq.push_back(StringName(x))
	var op: Array[StringName] = []
	for x in opt:
		op.push_back(StringName(x))
	r.required = rq
	r.optional = op
	r.price = price
	r.menu_weight = weight
	r.eat_time = eat
	r.plating = plating
	r.icon_color = color
	r.prep_steps = PackedStringArray(steps)
	r.unlock_day = day
	_save(r, "%s/recipes/%s.tres" % [R, id])


func _fixture(id: String, name: String, scene: String, cat: String, price: float, desc: String, opts := {}) -> void:
	var f := FixtureDef.new()
	f.id = StringName(id)
	f.display_name = name
	f.scene = load(scene)
	f.category = cat
	f.price = price
	f.description = desc
	f.model = StringName(id)
	for k in opts:
		f.set(k, opts[k])
	_save(f, "%s/equipment/%s.tres" % [R, id])


func _arch(id: String, name: String, opts: Dictionary) -> void:
	var a := CustomerArchetype.new()
	a.id = StringName(id)
	a.display_name = name
	for k in opts:
		a.set(k, opts[k])
	_save(a, "%s/customers/%s.tres" % [R, id])


func _room(id: String, name: String, style: String, a: Color, b: Color, wall: Color, opts := {}) -> void:
	var r := RoomTypeDef.new()
	r.id = StringName(id)
	r.display_name = name
	r.floor_style = style
	r.floor_a = a
	r.floor_b = b
	r.wall_color = wall
	for k in opts:
		r.set(k, opts[k])
	_save(r, "%s/rooms/%s.tres" % [R, id])


func _expansion(id: String, name: String, type: String, rect: Rect2i, price: float, doors: Array, fixtures: Array, desc: String, opts := {}) -> void:
	var e := ExpansionDef.new()
	for k in opts:
		e.set(k, opts[k])
	e.id = StringName(id)
	e.display_name = name
	e.room_type = StringName(type)
	e.rect = rect
	e.price = price
	var d: Array[Vector4i] = []
	for x in doors:
		d.push_back(x)
	e.doors = d
	var f: Array[Dictionary] = []
	for x in fixtures:
		f.push_back(x)
	e.starter_fixtures = f
	e.description = desc
	_save(e, "%s/upgrades/expansion_%s.tres" % [R, id])


func _staff_def(id: String, name: String, role: String, hire: float, wage: float, speed: float, uniform: Color, day: int, desc: String) -> void:
	var s := StaffDef.new()
	s.id = StringName(id)
	s.display_name = name
	s.role = StringName(role)
	s.hire_cost = hire
	s.daily_wage = wage
	s.work_speed = speed
	s.uniform = uniform
	s.unlock_day = day
	s.description = desc
	_save(s, "%s/staff/%s.tres" % [R, id])


## A levelled upgrade. `prices` has one entry per level (its length is the
## number of levels unless opts sets max_level; 0 = buy again and again).
## `effects`: stat -> {"mul": change per level} or {"add": ...} (see
## UpgradeDef). opts: grants, requires, requires_level, requires_blueprint,
## unlock_stars, unlock_day, only_theme, icon.
func _upgrade(id: String, name: String, cat: String, prices: Array, effects: Dictionary, desc: String, opts := {}) -> void:
	var u := UpgradeDef.new()
	u.id = StringName(id)
	u.display_name = name
	u.category = cat
	u.prices = PackedFloat32Array(prices)
	u.price = float(prices[0]) if not prices.is_empty() else 0.0
	u.max_level = prices.size()
	var fx := {}
	for k in effects:
		fx[StringName(k)] = effects[k]
	u.effects = fx
	u.description = desc
	for k in opts:
		var v = opts[k]
		if k in ["requires", "requires_blueprint"]:
			v = StringName(v)
		u.set(k, v)
	_save(u, "%s/upgrades/%s.tres" % [R, id])


## Plans for machine parts, bought in the Workshop. opts: requires (plan
## ids), unlock_stars, unlock_day, only_theme, icon.
func _blueprint(id: String, name: String, price: float, unlocks: Array, desc: String, opts := {}) -> void:
	var b := BlueprintDef.new()
	b.id = StringName(id)
	b.display_name = name
	b.price = price
	var un: Array[StringName] = []
	for x in unlocks:
		un.push_back(StringName(x))
	b.unlocks = un
	b.description = desc
	for k in opts:
		var v = opts[k]
		if k == "requires":
			var rq: Array[StringName] = []
			for x in v:
				rq.push_back(StringName(x))
			v = rq
		b.set(k, v)
	_save(b, "%s/blueprints/%s.tres" % [R, id])


func _event(id: String, name: String, kind: String, chance: float, min_day: int, params: Dictionary, warning := "", desc := "") -> void:
	var e := EventDef.new()
	e.id = StringName(id)
	e.display_name = name
	e.kind = kind
	e.chance_per_day = chance
	e.min_day = min_day
	e.params = params
	e.warning_text = warning
	e.description = desc
	_save(e, "%s/events/%s.tres" % [R, id])


func _format(id: String, name: String, opts: Dictionary) -> void:
	var f := RestaurantFormatDef.new()
	f.id = StringName(id)
	f.display_name = name
	for k in opts:
		var v = opts[k]
		if k in ["menu", "archetypes", "stations", "supplies"]:
			var arr: Array[StringName] = []
			for x in v:
				arr.push_back(StringName(x))
			v = arr
		elif k == "pantry":
			var shelf: Array[Dictionary] = []
			for x in v:
				shelf.push_back(x)
			v = shelf
		f.set(k, v)
	_save(f, "%s/formats/%s.tres" % [R, id])


func _location(id: String, name: String, opts: Dictionary) -> void:
	var l := LocationDef.new()
	l.id = StringName(id)
	l.display_name = name
	for k in opts:
		var v = opts[k]
		if k == "expansions":
			var arr: Array[StringName] = []
			for x in v:
				arr.push_back(StringName(x))
			v = arr
		elif k == "stops":
			v = PackedStringArray(v)
		l.set(k, v)
	_save(l, "%s/locations/%s.tres" % [R, id])
