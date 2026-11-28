extends Node
## Dev tool: renders icons the way the game does (IconRenderer) and saves each
## as a PNG, plus one contact sheet. Much quicker than a full screenshot.
## Run: godot --path . res://tools/dev/icon_dump.tscn -- --out=dir
##        --keys=station:toaster,station:waffle_iron,recipe:pizza,item:basil
## (needs a rendering driver, like tools/dev/dish_gallery.tscn)


func _ready() -> void:
	var out := "user://icons"
	var keys: PackedStringArray = []
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.substr(6)
		elif a.begins_with("--keys="):
			keys = a.substr(7).split(",", false)
	DirAccess.make_dir_recursive_absolute(out)
	var rend := IconRenderer.new()
	add_child(rend)
	await get_tree().process_frame
	for k in keys:
		rend.icon(k)
	# One frame or two per icon; wait until the queue has drained.
	var guard := 0
	while (rend._busy or not rend._queue.is_empty()) and guard < 4000:
		await get_tree().process_frame
		guard += 1
	await get_tree().process_frame
	var sheet := Image.create(IconRenderer.SIZE * keys.size(), IconRenderer.SIZE, false, Image.FORMAT_RGBA8)
	sheet.fill(Color("f4ead8"))
	for i in keys.size():
		var img := (rend._cache[keys[i]] as ImageTexture).get_image()
		img.save_png(out.path_join("icon_%s.png" % keys[i].replace(":", "_")))
		sheet.blend_rect(img, Rect2i(0, 0, IconRenderer.SIZE, IconRenderer.SIZE), Vector2i(i * IconRenderer.SIZE, 0))
	sheet.save_png(out.path_join("sheet.png"))
	print("saved ", out)
	get_tree().quit()
