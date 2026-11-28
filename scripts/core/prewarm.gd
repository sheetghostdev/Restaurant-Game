class_name Prewarm
extends RefCounted
## Builds, before play, what the game would otherwise build the first time it
## is needed in the middle of a service (package Q1): every model (a new dish
## or machine took 5-25 ms the first time it appeared), the body parts of
## every kind of guest, staff member and player, and, on screen behind the
## loading card, one draw of every material, effect and shader so the
## graphics card has compiled them. Everything is cached for the rest of the
## session, so the second restaurant (the next tour leg) warms in a moment.
##
## Work is split into small steps and run a few milliseconds per frame
## (`run_slice`), so the window keeps drawing and the progress is honest.
## LoadingScreen drives it; the harness times it (tools/dev/perf).

## Time per frame spent warming (the rest of the frame draws the card).
const SLICE_MS := 14.0

var _steps: Array[Callable] = []
var _labels: Array[String] = []
var _done := 0


func size() -> int:
	return _steps.size()


func done() -> int:
	return _done


func is_finished() -> bool:
	return _done >= _steps.size()


## 0..1
func progress() -> float:
	return 1.0 if _steps.is_empty() else float(_done) / float(_steps.size())


## What the step running now is doing ("Cooking up the dishes").
func label() -> String:
	return _labels[mini(_done, _labels.size() - 1)] if not _labels.is_empty() else ""


func add(what: String, step: Callable) -> void:
	_steps.push_back(step)
	_labels.push_back(what)


## Runs steps for about `ms` milliseconds. Returns true when all are done.
func run_slice(ms := SLICE_MS) -> bool:
	var t0 := Time.get_ticks_usec()
	while _done < _steps.size():
		_steps[_done].call()
		_done += 1
		if float(Time.get_ticks_usec() - t0) / 1000.0 >= ms:
			break
	return is_finished()


## Runs everything now (tests, the harness).
func run_all() -> void:
	while not run_slice(1e9):
		pass


# -----------------------------------------------------------------------------
# What to warm
# -----------------------------------------------------------------------------

## Models named by the content (items, fixtures) and by the code, built once.
static func model_keys() -> Array[StringName]:
	var keys := {}
	for d in Content.items.values():
		for k in [d.model, d.base_model]:
			if k != &"":
				keys[k] = true
	for d in Content.fixtures.values():
		if d.model != &"":
			keys[d.model] = true
	for k in CODE_MODELS:
		keys[k] = true
	var out: Array[StringName] = []
	for k in keys:
		out.push_back(k)
	return out


## Model keys the code asks for by name (world props, effects, signs).
const CODE_MODELS: Array[StringName] = [&"crumbs", &"ring", &"plate", &"plate_dirty", &"melt_puddle", &"mess_shards", &"mess_trash",
	&"ping_marker", &"order_pad", &"order_pad_screen", &"table_cloth", &"chair", &"crate_label", &"item_hatch", &"item_hatch_low",
	&"wall_hatch", &"machine_lamp", &"machine_lamp_bulb", &"truck", &"truck_wheel", &"van", &"for_sale_sign", &"cone", &"tree",
	&"warning_beacon", &"sprout", &"assembler_sign", &"assembler_wait", &"filter_any", &"filter_sign"]


## The steps that need no restaurant: models (one step each).
static func content_steps(p: Prewarm) -> void:
	for k in model_keys():
		var key := k
		p.add("Cooking up the dishes", func(): Models.mesh(key))
	for r in Content.recipes.values():
		var rd: RecipeDef = r
		p.add("Plating the menu", func():
			var n := DishPlating.make_recipe_model(rd)
			if n:
				n.free())


## The steps for a restaurant that has just been built: the people who will
## walk in (their body parts, full and far-away versions), then one draw of
## everything in front of the camera, behind the loading card.
static func world_steps(p: Prewarm, w: GameWorld) -> void:
	if w == null:
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = 1701
	for a in Content.archetypes.values():
		var arch: CustomerArchetype = a
		for i in 4:
			var idx := i
			p.add("Seating the guests", func():
				if not is_instance_valid(w) or w.customers == null:
					return
				var app := CharacterLooks.dress_guest(arch.id, w.customers._appearance_for(arch, idx))
				CharacterLooks.resolve(app)
				CharacterLooks.resolve(app, true))
	for i in GameConst.MAX_PLAYERS:
		var pi := i
		p.add("Calling the crew", func():
			CharacterLooks.resolve(CharacterLooks.player(pi))
			CharacterLooks.resolve(CharacterLooks.player(pi), true))
	if DisplayServer.get_name() == "headless":
		return
	var show := {"root": null}
	p.add("Warming up the ovens", func(): show["root"] = _showcase(w))
	# Two frames on screen: the first compiles, the second confirms.
	p.add("Warming up the ovens", func(): pass)
	p.add("Warming up the ovens", func(): pass)
	p.add("Warming up the ovens", func():
		var n = show["root"]
		if n != null and is_instance_valid(n):
			(n as Node).queue_free())


## One of every model, material, shader and effect, in a block just in front
## of the camera (covered by the loading card), so their first draw is now.
static func _showcase(w: GameWorld) -> Node3D:
	if not is_instance_valid(w) or w.camera == null:
		return null
	var cam := w.get_viewport().get_camera_3d()
	if cam == null:
		return null
	var root := Node3D.new()
	root.name = "PrewarmShowcase"
	w.effects_root.add_child(root)
	var fwd := -cam.global_transform.basis.z
	var origin := cam.global_position + fwd * 6.0
	root.global_position = origin
	root.global_basis = cam.global_basis
	var keys := model_keys()
	var cols := int(ceil(sqrt(float(keys.size()))))
	var i := 0
	for k in keys:
		var mi := MeshInstance3D.new()
		mi.mesh = Models.mesh(k)
		mi.position = Vector3((i % cols - cols * 0.5) * 0.12, (i / cols - cols * 0.5) * 0.12, 0.0)
		mi.scale = Vector3.ONE * 0.1
		root.add_child(mi)
		i += 1
	# Materials made on request (outlines, ghosts, glass, the people's).
	var mats: Array[Material] = [Models.mat_main(), Models.mat_food(), Models.mat_glass(), Models.mat_highlight(Pal.UI_GOOD),
		Models.mat_ghost(true), Models.mat_ghost(false), Models.mat_unshaded(Color.WHITE), Models.mat_unshaded(Color.WHITE, true),
		Models.mat_emissive(Color.WHITE), CharacterParts.material()]
	var dir := DirAccess.open("res://shaders")
	if dir:
		for f in dir.get_files():
			if f.ends_with(".gdshader"):
				var sm := ShaderMaterial.new()
				sm.shader = load("res://shaders/" + f)
				mats.push_back(sm)
	var q := BoxMesh.new()
	q.size = Vector3.ONE * 0.1
	for m in mats:
		var mi := MeshInstance3D.new()
		mi.mesh = q
		mi.material_override = m
		mi.position = Vector3((i % cols - cols * 0.5) * 0.12, (i / cols - cols * 0.5) * 0.12, 0.0)
		root.add_child(mi)
		i += 1
	# A person, a fire and one of each effect.
	var rig := CharacterRig.new()
	root.add_child(rig)
	rig.build(CharacterLooks.player(0))
	rig.position = Vector3(0, -0.6, -0.5)
	rig.scale = Vector3.ONE * 0.3
	var fire := FireFX.new()
	fire.intensity = 1.0
	fire.position = Vector3(0.6, -0.6, -0.5)
	root.add_child(fire)
	if w.fx:
		var at := origin + fwd * 0.5
		w.fx.steam(at, 1.0, Color(1, 1, 1, 0.55), true)
		w.fx.smoke(at, 1.0, true)
		w.fx.sparkle(at, Color(1, 0.9, 0.5), true)
		w.fx.chop_bits(at, Color.WHITE, true)
		w.fx.bubbles(at, true)
		w.fx.sparks(at, true)
		w.fx.dust(at, true)
		w.fx.splash(at, Color(0.72, 0.86, 0.95, 0.9), true)
		w.fx.confetti(at, true)
	return root
