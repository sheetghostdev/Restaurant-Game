extends Node3D
## Dev tool: plated dishes, cooked items and models side by side under game
## lighting, at the size they are drawn in the kitchen, to check that each
## one reads (docs/dev/MENUS.md).
## Run: tools/dev/gd.sh run-rendered ... or
##   godot --path . res://tools/dev/dish_gallery.tscn -- --shot=out.png
##     [--recipes=burger,pizza] [--orders=wings+dip] [--items=patty,apple_pie:cooked:cut] [--keys=model_a,model_b]
##     [--cols=4] [--format=diner (every dish of its starter menu and cookbook)]
## Items take ":cooked" (just right) or ":raw", ":cut" (pies and cakes) and
## ":burnt" (last stage).

func _ready() -> void:
	var shot := "user://dish_gallery.png"
	var cols := 4
	var entries := []   ## [label, node]
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shot="):
			shot = a.substr(7)
		elif a.begins_with("--cols="):
			cols = int(a.substr(7))
		elif a.begins_with("--format="):
			var f: RestaurantFormatDef = Content.formats.get(StringName(a.substr(9)))
			if f:
				for id in f.menu + f.cookbook:
					entries.push_back(_recipe(String(id)))
		elif a.begins_with("--recipes="):
			for id in a.substr(10).split(",", false):
				entries.push_back(_recipe(id))
		elif a.begins_with("--orders="):   # hook: C2 (dishes with their extras: nachos+jalapeno_sliced)
			for code in a.substr(9).split(",", false):
				var o := RecipeManager.parse_code(code)
				var rd := Content.recipe(o["recipe"])
				entries.push_back([code, DishPlating.make_order_model(rd, o["extras"]) if rd else null])
		elif a.begins_with("--items="):
			for spec in a.substr(8).split(",", false):
				entries.push_back(_item(spec))
		elif a.begins_with("--keys="):
			for k in a.substr(7).split(",", false):
				entries.push_back([k, Models.instance(StringName(k))])
	var light := LightingRig.new()
	add_child(light)
	light.set_hour(13.0, true)
	var sp := 0.62
	var rows := int(ceil(float(entries.size()) / cols))
	var floor_b := MeshBuilder.new()
	floor_b.block(Vector3((cols - 1) * sp * 0.5, -0.05, (rows - 1) * sp * 0.5), Vector3(cols * sp + 0.6, 0.05, rows * sp + 0.6), Color("d9cbb2"))
	var fm := MeshInstance3D.new()
	fm.mesh = floor_b.commit(Models.mat_main())
	add_child(fm)
	for i in entries.size():
		var e: Array = entries[i]
		var n: Node3D = e[1]
		if n == null:
			continue
		n.position = Vector3((i % cols) * sp, 0, (i / cols) * sp)
		n.scale = Vector3.ONE * 1.4
		add_child(n)
		DishPlating.apply_colors(n)
		var l := Label3D.new()
		l.text = e[0]
		l.font_size = 40
		l.pixel_size = 0.0016
		l.position = n.position + Vector3(0, 0.01, 0.26)
		l.rotation_degrees = Vector3(-90, 0, 0)
		l.modulate = Color.BLACK
		add_child(l)
	var cam := Camera3D.new()
	cam.fov = 30
	add_child(cam)
	var center := Vector3((cols - 1) * sp * 0.5, 0, (rows - 1) * sp * 0.5)
	var dist := maxf(cols, rows * 1.7) * sp * 0.95 + 0.3
	cam.position = center + Vector3(0, sin(deg_to_rad(55)), cos(deg_to_rad(55))) * dist
	cam.look_at(center, Vector3.UP)
	cam.current = true
	await get_tree().create_timer(1.0).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(shot)
	print("saved ", shot)
	get_tree().quit()


func _recipe(id: String) -> Array:
	var r := Content.recipe(StringName(id))
	return [id, DishPlating.make_recipe_model(r) if r else null]


func _item(spec: String) -> Array:
	var parts := spec.split(":")
	var d := Content.item(StringName(parts[0]))
	if d == null:
		return [spec, null]
	var ck := 0.0
	if d.cook_profile:
		var p := d.cook_profile
		if parts.has("cooked"):
			var i := p.perfect_stage
			ck = ((0.0 if i == 0 else p.stage_ends[i - 1]) + p.stage_ends[i]) * 0.5
		elif parts.has("burnt"):
			ck = p.stage_ends[p.stage_ends.size() - 2] + 0.1
	return [spec, FoodItem.make_model(d, ck, parts.has("cut"))]
