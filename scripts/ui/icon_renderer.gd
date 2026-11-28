class_name IconRenderer
extends Node
## Renders 3D models (recipes, ingredients, fixtures) into small textures for
## the HUD and catalog, so every icon is literally the in-game model. Rendered
## lazily, one per frame, through a private SubViewport.

static var instance: IconRenderer

const SIZE := 128

## Close-up framing of appliances in recipe-book steps ("station:<id>"):
## [height the camera looks at, frame size]. The default is 0.8 m and 1.0 m
## (0.95 for the tall drink machines); small or tall appliances need their own
## so the toaster isn't a speck at the top of a big cabinet. # hook: C2
const STATION_FRAME := {
	&"toaster": [0.99, 0.42], &"waffle_iron": [0.98, 0.48],   # V3: tight on the appliance, not the counter
	&"dough_board": [0.9, 0.85], &"batter_station": [0.92, 0.85], &"cocktail_shaker": [1.0, 0.85],
	&"pasta_pot": [1.0, 0.9], &"chiller": [1.0, 1.0], &"broiler": [1.15, 1.2], &"ale_tap": [1.1, 1.1],
}

var _cache := {}
var _queue: Array = []
var _viewport: SubViewport
var _stage: Node3D
var _cam: Camera3D
var _busy := false


func _enter_tree() -> void:
	instance = self


func _exit_tree() -> void:
	if instance == self:
		instance = null


func _ready() -> void:
	_viewport = SubViewport.new()
	_viewport.size = Vector2i(SIZE, SIZE)
	_viewport.transparent_bg = true
	_viewport.own_world_3d = true
	_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_viewport.msaa_3d = Viewport.MSAA_4X
	add_child(_viewport)
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_CLEAR_COLOR
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color("fff3e3")
	e.ambient_light_energy = 0.8
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.environment = e
	_viewport.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, -30, 0)
	sun.light_energy = 1.2
	_viewport.add_child(sun)
	_cam = Camera3D.new()
	_cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	_viewport.add_child(_cam)
	_stage = Node3D.new()
	_viewport.add_child(_stage)


## Returns the icon texture for a key ("recipe:burger", "item:tomato",
## "fixture:grill", "station:grill"), or a placeholder until it has been rendered.
func icon(key: String) -> Texture2D:
	if _cache.has(key):
		return _cache[key]
	var tex := ImageTexture.create_from_image(Image.create(SIZE, SIZE, false, Image.FORMAT_RGBA8))
	_cache[key] = tex
	_queue.push_back(key)
	if not _busy:
		_busy = true
		_render_next.call_deferred()
	return tex


static func get_icon(key: String) -> Texture2D:
	if instance == null or DisplayServer.get_name() == "headless":
		return null
	return instance.icon(key)


func _build(key: String) -> Dictionary:
	var parts := key.split(":")
	var kind := parts[0]
	var id := StringName(parts[1]) if parts.size() > 1 else &""
	var n: Node3D
	var frame_size := 0.55
	match kind:
		"recipe":
			var r := Content.recipe(id)
			if r:
				n = DishPlating.make_recipe_model(r)
				frame_size = 0.44 if r.container == "plate" else 0.3
		"dish":
			# "dish:burger+tomato_sliced": the exact dish an order asks for.
			var o := RecipeManager.parse_code(key.substr(5))
			var r2 := Content.recipe(o["recipe"])
			if r2:
				n = DishPlating.make_order_model(r2, o["extras"])
				frame_size = 0.44 if r2.container == "plate" else 0.3
		"item", "cooked":
			# "cooked:patty" shows it done just right (tickets); "item:" raw.
			var d := Content.item(id)
			if d:
				var ck := 0.0
				if d.cook_profile and kind == "cooked":
					var p := d.cook_profile
					var i := p.perfect_stage
					ck = ((0.0 if i == 0 else p.stage_ends[i - 1]) + p.stage_ends[i]) * 0.5
				if d.base_model != &"" or d.portions > 0:
					# A batch (muffin tin): the tin plus its tinted portions.
					n = FoodItem.make_model(d, ck)
					frame_size = 0.42
				else:
					n = Models.instance(d.model)
					if d.cook_profile:
						n.set_meta(&"content", {"id": d.id, "ck": ck})
					# Food is small: frame it tightly so it reads even as a chip.
					frame_size = 0.26 if d.item_class == "food" else 0.36
		"fixture":
			# Framed to the model's own size, so a mop bucket fills its tile as
			# well as a fridge does.
			var f := Content.fixture(id)
			if f:
				n = Models.instance(f.model if f.model != &"" else f.id)
				return {"node": n, "size": 1.5, "fit": true}
		"station":
			# Close-up of a station's working top (recipe book): "station:grill".
			var sf := Content.fixture(id)
			if sf:
				n = Models.instance(sf.model if sf.model != &"" else sf.id)
				var fr: Array = STATION_FRAME.get(id, [0.95 if id in [&"coffee_machine", &"soda_fountain", &"beer_tap"] else 0.8, 1.0])   # hook: C2
				return {"node": n, "size": fr[1], "target": Vector3(0, fr[0], 0)}
		"model":
			n = Models.instance(id)
			frame_size = 0.44 if id == &"plate" else (0.28 if id in [&"mug", &"glass"] else 1.0)
		"staff":
			# The same uniform the hired worker wears (a fixed face per job).
			var sd: StaffDef = Content.staff.get(id)
			var rig := CharacterRig.new()
			rig.build(CharacterLooks.staff(sd.role if sd else id, sd.uniform if sd else Color.GRAY, 7 + String(id).hash() % 1000))
			n = rig
			return {"node": n, "size": 1.25, "target": Vector3(0, 0.78, 0)}
	return {"node": n, "size": frame_size}


func _render_next() -> void:
	if _queue.is_empty():
		_busy = false
		return
	_busy = true
	var key: String = _queue.pop_front()
	var spec := _build(key)
	var n: Node3D = spec["node"]
	if n == null:
		_render_next.call_deferred()
		return
	for c in _stage.get_children():
		_stage.remove_child(c)
		c.queue_free()
	_stage.add_child(n)
	DishPlating.apply_colors(n)
	var s: float = spec["size"]
	_cam.size = s * 1.25
	var target: Vector3 = spec.get("target", Vector3(0, s * 0.22, 0))
	if spec.get("fit", false):
		var box := bounds(n)
		if box.size.length() > 0.01:
			target = box.get_center()
			# The camera looks down at about 50 degrees: across, it sees the
			# box's width; up and down, its height and depth mixed.
			var across := maxf(box.size.x, box.size.z)
			var up := box.size.y * 0.65 + box.size.z * 0.76
			_cam.size = maxf(across, up) * 1.12
	_cam.position = target + Vector3(0, 1.0, 0.85).normalized() * 10.0
	_cam.look_at(target)
	# Give the viewport a frame to settle (the very first render especially).
	await get_tree().process_frame
	_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	await RenderingServer.frame_post_draw
	var img := _viewport.get_texture().get_image()
	if img:
		(_cache[key] as ImageTexture).set_image(img)
	_render_next.call_deferred()


## The model's bounds in stage space (every mesh under the node).
static func bounds(n: Node3D) -> AABB:
	var out := AABB()
	var first := true
	var meshes: Array = n.find_children("*", "MeshInstance3D", true, false)
	if n is MeshInstance3D:
		meshes.push_back(n)
	for c in meshes:
		var mi := c as MeshInstance3D
		if mi.mesh == null or not mi.visible:
			continue
		var b := mi.global_transform * mi.get_aabb()
		if first:
			out = b
			first = false
		else:
			out = out.merge(b)
	return out
