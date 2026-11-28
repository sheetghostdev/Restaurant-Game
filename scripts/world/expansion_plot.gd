class_name ExpansionPlot
extends Entity
## An empty lot next to the restaurant, taped off with a FOR SALE sign. Hold USE
## at the sign during a calm phase to build the expansion.

var _hold := 0.0
const HOLD := 1.2
var _label: Label3D


func get_kind() -> StringName:
	return &"plot"


func expansion() -> ExpansionDef:
	return Content.expansions.get(def_id)


func _ready() -> void:
	add_to_group(&"interactables")
	var e := expansion()
	if e == null:
		return
	var theme: String = world.location.theme if world and world.location else "street"
	# A train car is bought from the platform beside where it will couple on;
	# a station module from a holographic outline floating at its port.
	if theme == "train":
		position = Vector3(Rect2(e.rect).get_center().x, 0.0, float(e.rect.end.y) + 1.4)
	var b := MeshBuilder.new()
	var r := e.rect
	var origin := global_position
	var rc := Rect2(r).get_center()   # float centre (Rect2i rounds down)
	match theme:
		"space":
			_hologram(r, origin)
		"train":
			pass
		_:
			var y := -0.015
			b.block(Vector3(rc.x, y - 0.01, rc.y) - origin, Vector3(r.size.x - 0.1, 0.02, r.size.y - 0.1), Pal.DIRT, 0.0)
			var stripes := 0
			for x in range(r.position.x, r.end.x):
				for side in [r.position.y, r.end.y]:
					var col := Pal.HAZARD if (stripes % 2) == 0 else Pal.CHARCOAL
					b.box(Vector3(x + 0.5, 0.012, side) - origin, Vector3(0.98, 0.02, 0.07), col)
					stripes += 1
			for z in range(r.position.y, r.end.y):
				for side in [r.position.x, r.end.x]:
					var col2 := Pal.HAZARD if (stripes % 2) == 0 else Pal.CHARCOAL
					b.box(Vector3(side, 0.012, z + 0.5) - origin, Vector3(0.07, 0.02, 0.98), col2)
					stripes += 1
			var mi := MeshInstance3D.new()
			mi.mesh = b.commit(Models.mat_main())
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(mi)
	var sign_node := Models.instance(&"for_sale_sign")
	add_child(sign_node)
	if theme != "space":
		for k in 2:
			var cone := Models.instance(&"cone")
			if theme == "train":
				cone.position = Vector3(-1.4 + k * 2.8, 0, 0)
			else:
				cone.position = Vector3(r.position.x + 0.6 + k * (r.size.x - 1.2), 0, rc.y) - Vector3(origin.x, 0, origin.z)
			add_child(cone)
	_label = Label3D.new()
	_label.font = load("res://art/fonts/Rubik-Bold.ttf")
	_label.font_size = 40
	_label.pixel_size = 0.0038
	_label.modulate = Pal.UI_INK
	_label.outline_size = 0
	_label.position = Vector3(0, 0.95, 0.07)
	_label.text = "%s\n%s" % [e.display_name, GameConst.money(world.build.expansion_price(e) if world and world.build else e.price)]   # hook: U1
	_label.width = 300
	add_child(_label)


## A glowing outline of the module to come, at deck height.
func _hologram(r: Rect2i, origin: Vector3) -> void:
	var b := MeshBuilder.new()
	var c := Color("6fd3e0")
	var y := -0.1
	var x0 := float(r.position.x) + 0.1
	var x1 := float(r.end.x) - 0.1
	var z0 := float(r.position.y) + 0.1
	var z1 := float(r.end.y) - 0.1
	var x := x0
	while x < x1:
		for z in [z0, z1]:
			b.box(Vector3(minf(x + 0.3, x1), y, z) - origin, Vector3(minf(0.6, x1 - x), 0.04, 0.06), c)
		x += 1.0
	var z2 := z0
	while z2 < z1:
		for xx in [x0, x1]:
			b.box(Vector3(xx, y, minf(z2 + 0.3, z1)) - origin, Vector3(0.06, 0.04, minf(0.6, z1 - z2)), c)
		z2 += 1.0
	for xx in [x0, x1]:
		for zz in [z0, z1]:
			b.box(Vector3(xx, y + 0.4, zz) - origin, Vector3(0.08, 0.8, 0.08), c)
	var mi := MeshInstance3D.new()
	mi.mesh = b.commit(Models.mat_emissive(c, 1.8))
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


func target_point() -> Vector3:
	return global_position


func display_name() -> String:
	var e := expansion()
	return e.display_name if e else "Lot"


func status_text() -> String:
	var e := expansion()
	return e.description if e else ""


func interact_query(actor: Node, verb: int) -> Dictionary:
	if verb != GameConst.Verb.USE or world == null:
		return {}
	var e := expansion()
	if e == null:
		return {}
	if not world.is_calm():
		return {"label": "Build after closing", "blocked": true}
	return {"label": "Build %s (%s)" % [e.display_name, GameConst.money(world.build.expansion_price(e))], "hold": true, "progress": _hold / HOLD, "anim": CharacterRig.Anim.REPAIR}


func interact_perform(_actor: Node, verb: int, delta: float) -> bool:
	if verb != GameConst.Verb.USE or not world.is_calm():
		return false
	_hold += delta
	if _hold >= HOLD:
		_hold = 0.0
		world.build.buy_expansion(def_id)
	return true


## The hold winds back on the same clock it builds up on (physics), so a
## slow machine's frames never change how long the hold takes (Q1).
func _physics_process(delta: float) -> void:
	_hold = maxf(_hold - delta * 0.4, 0.0)
