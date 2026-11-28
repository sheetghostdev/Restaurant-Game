extends Node
## One-off capture tool, kept for provenance: run on the build *before* the
## save format changed (SAVE_VERSION 1) to record genuine v1 save files that
## tests/save_test.gd migrates. It plays a Main Street diner through two
## days (a purchase, a struck dish, a standing order), saves on the morning
## of day 3, and copies the file here. Re-running it on a newer build would
## write a newer format, so the committed files must not be regenerated.
## Run: tools/dev/gd.sh test ../tests/fixtures/capture_v1  (or godot res://tests/fixtures/capture_v1.tscn)

var main: Node
var w: GameWorld


func _ready() -> void:
	if GameConst.SAVE_VERSION != 1:
		print("capture_v1: this build writes save version %d; the v1 fixtures must not be regenerated" % GameConst.SAVE_VERSION)
		get_tree().quit(1)
		return
	Saves.active_slot = "capture_v1"
	Saves.delete()
	Engine.time_scale = 4.0
	main = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await get_tree().process_frame
	await _capture("main_street", "diner", "v1_main_street_day3.json")
	await _capture("express", "coffee_shop", "v1_express_day2.json", 1)
	Saves.delete()
	Engine.time_scale = 1.0
	get_tree().quit(0)


func _capture(loc: String, fmt: String, out_name: String, days := 2) -> void:
	main.start_offline(false, {"location": loc, "format": fmt})
	await _wait(0.6)
	w = GameWorld.current
	w.day.auto_open = false
	var ing := Content.menu_ingredients(w.format)
	if not ing.is_empty():
		w.orders.set_struck(ing[0], true)
	for k in days:
		w.debug_command("start_service", [])
		await _wait(0.4)
		w.debug_command("end_service", [])
		await _wait(0.4)
		w.debug_command("end_service", [])
		await _wait(0.4)
		w.debug_command("end_service", [])   # results -> evening
		await _wait(0.3)
		var sup: Array = Content.supplies_for(w.format)
		if not sup.is_empty():
			w.deliveries.adjust_order(sup[0].id, 2)
		w.debug_command("start_service", [])   # evening -> next morning
		await _wait(0.6)
		w.day.auto_open = false
	Saves.save_game(w)
	var src := FileAccess.open(Saves.path_for(), FileAccess.READ)
	var text := src.get_as_text()
	src.close()
	var dst := FileAccess.open("res://tests/fixtures/%s" % out_name, FileAccess.WRITE)
	dst.store_string(text)
	dst.close()
	print("captured %s (day %d, version %d)" % [out_name, w.day.day, int(JSON.parse_string(text).get("version", 0))])


func _wait(sec: float) -> void:
	await get_tree().create_timer(sec).timeout
