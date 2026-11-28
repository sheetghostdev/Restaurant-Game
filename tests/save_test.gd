extends Node
## Headless test of saving (package F1): safe points (morning, results,
## evening) and their round trips, the mid-service quit that must not keep
## the day's takings, atomic writes interrupted halfway, damaged files and
## backups, migration of a genuine v1 save, unknown ids, saves the game
## can't open, the three places, and the slot list.
## Run: tools/dev/gd.sh test save_test

var failures := 0
var checks := 0
var main: Node
var w: GameWorld
var _log: Array[String] = []

const SLOT := "save_test"
const TEST_SLOTS: Array[String] = ["save_test_a", "save_test_b", "save_test_c"]


func _ready() -> void:
	Saves.active_slot = SLOT
	Saves.slots = TEST_SLOTS.duplicate()
	_wipe()
	Engine.time_scale = 4.0
	main = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await get_tree().process_frame
	await t_morning_round_trip()
	await t_results_and_evening()
	await t_midday_quit()
	await t_interrupted_writes()
	await t_damaged()
	await t_v1_fixture()
	await t_unknown_ids()
	await t_refused()
	await t_places()
	await t_slots()
	await t_menu()
	print("")
	print("==== %d checks, %d failures ====" % [checks, failures])
	for l in _log:
		print(l)
	_wipe()
	Engine.time_scale = 1.0
	get_tree().quit(1 if failures > 0 else 0)


func check(cond: bool, msg: String) -> void:
	checks += 1
	if cond:
		print("  ok   ", msg)
	else:
		failures += 1
		print("  FAIL ", msg)
		_log.push_back("FAIL: " + msg)


func wait(sec: float) -> void:
	await get_tree().create_timer(sec).timeout


## Removes every file the test may have written, damaged copies included.
func _wipe() -> void:
	var d := DirAccess.open(Saves.DIR)
	if d == null:
		return
	for f in d.get_files():
		if f.begins_with(SLOT):
			DirAccess.remove_absolute("%s/%s" % [Saves.DIR, f])


## Removes one slot's files (damaged copies included).
func _wipe_slot(slot: String) -> void:
	var d := DirAccess.open(Saves.DIR)
	if d == null:
		return
	for f in d.get_files():
		if f.begins_with(slot + "."):
			DirAccess.remove_absolute("%s/%s" % [Saves.DIR, f])


func _damaged_copies(slot: String) -> int:
	var d := DirAccess.open(Saves.DIR)
	if d == null:
		return 0
	var n := 0
	for f in d.get_files():
		if f.begins_with(slot + ".damaged-"):
			n += 1
	return n


func _text(path: String) -> String:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return ""
	var t := f.get_as_text()
	f.close()
	return t


func _write(path: String, text: String) -> void:
	DirAccess.make_dir_recursive_absolute(Saves.DIR)
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(text)
	f.close()


func new_game(setup := {}) -> void:
	_wipe_slot(Saves.active_slot)
	main.start_offline(false, setup)
	await wait(0.6)
	w = GameWorld.current
	w.day.auto_open = false


func reload() -> bool:
	main._hide_menu()
	var ok: bool = main._launch(true)
	await wait(0.6)
	w = GameWorld.current
	if w:
		w.day.auto_open = false
	return ok


## Plays the current day to its results (as the tour test does).
func to_results() -> void:
	w.debug_command("start_service", [])
	await wait(0.3)
	w.debug_command("end_service", [])
	await wait(0.4)
	w.debug_command("end_service", [])
	await wait(0.4)


func t_morning_round_trip() -> void:
	print("[morning round trip]")
	await new_game()
	check(Saves.has_save() and String(Saves.meta().get("phase", "")) == "morning", "a new restaurant is saved at the start of its first morning")
	check(int(Saves.meta().get("difficulty", -9)) == Difficulty.level(), "the difficulty it was started on is in the save")
	var ing := Content.menu_ingredients(w.format)
	w.orders.set_struck(ing[0], true)
	w.economy.earn(37.0, "test")
	w.day.prep_left = 40.0
	var money := w.economy.money
	var fixtures := w.grid.all_fixtures().size()
	check(Saves.save_game(w), "saving during the morning is allowed")
	var data := Saves.load_data()
	check(int(data.get("version", 0)) == GameConst.SAVE_VERSION and GameConst.SAVE_VERSION >= 2, "the save carries the current version (%d)" % GameConst.SAVE_VERSION)
	check(data.get("systems", {}).has("Economy") and data["systems"].has("Day") and data["systems"].has("Deliveries"), "systems are saved under their node names")
	check(await reload(), "the morning save loads")
	check(w.day.phase == GameConst.Phase.MORNING and w.day.day == 1, "back in the morning of day 1")
	check(absf(w.economy.money - money) < 0.01, "money restored")
	check(w.grid.all_fixtures().size() == fixtures, "fixtures restored (%d)" % fixtures)
	check(w.orders.struck.has(ing[0]), "the struck dish stays struck")
	check(absf(w.day.prep_left - 40.0) < 1.0, "the prep clock carries on where it was (%.0f s left)" % w.day.prep_left)
	# Any node under Systems with save_data/load_data gets its own section.
	var extra := _ExtraSystem.new()
	extra.name = "ExtraThing"
	w.get_node("Systems").add_child(extra)
	data = w.make_save()
	check(data["systems"].get("ExtraThing", {}).get("n", 0) == 7, "a new system's data is saved under its node name")
	extra.queue_free()
	await wait(0.1)


func t_results_and_evening() -> void:
	print("[results and evening]")
	await to_results()
	check(w.day.phase == GameConst.Phase.RESULTS, "the day is over")
	var m := Saves.meta()
	check(String(m.get("phase", "")) == "results", "the settled day was saved at the results")
	var results_money := w.economy.money
	check(absf(float(m.get("money", -1.0)) - results_money) < 0.01, "with the day's takings")
	check(await reload(), "the results save loads")
	check(w.day.phase == GameConst.Phase.RESULTS and w.day.day == 1, "loading it shows the day's results again")
	await wait(0.2)
	check(w.hud.results.visible, "the results screen is up")
	check(absf(w.economy.money - results_money) < 0.01, "nothing paid twice (%.2f)" % w.economy.money)
	w.debug_command("end_service", [])   # results -> evening
	await wait(0.2)
	check(w.day.phase == GameConst.Phase.EVENING and String(Saves.meta().get("phase", "")) == "evening", "the start of the evening is saved")
	var sup: Array = Content.supplies_for(w.format)
	w.deliveries.adjust_order(sup[0].id, 3)
	var order := w.deliveries.order.duplicate()
	w.economy.earn(11.0, "test")
	var money := w.economy.money
	check(Saves.save_game(w), "saving in the evening is allowed")
	check(await reload(), "the evening save loads")
	check(w.day.phase == GameConst.Phase.EVENING and w.day.day == 1, "loading an evening save resumes that evening")
	check(absf(w.economy.money - money) < 0.01, "evening money restored")
	check(w.deliveries.order == order, "tomorrow's order is intact (%s)" % str(w.deliveries.order))
	w.debug_command("start_service", [])   # evening -> next morning
	await wait(0.4)
	check(w.day.day == 2 and w.day.phase == GameConst.Phase.MORNING, "the next morning comes as usual")
	check(String(Saves.meta().get("phase", "")) == "morning" and int(Saves.meta().get("day", 0)) == 2, "and is saved")


func t_midday_quit() -> void:
	print("[mid-service quit]")
	var morning_money := w.economy.money
	var day := w.day.day
	var before := _text(Saves.path_for())
	w.debug_command("start_service", [])
	await wait(0.3)
	check(w.day.phase == GameConst.Phase.SERVICE, "service started")
	w.economy.earn(500.0, "takings")
	check(not Saves.save_game(w), "no save is written during service")
	check(not Saves.save_now(w), "the pause menu's Save game refuses during service")
	main._notification(NOTIFICATION_WM_CLOSE_REQUEST)
	check(_text(Saves.path_for()) == before, "closing the window mid-service writes nothing")
	main.return_to_menu()
	await wait(0.3)
	check(_text(Saves.path_for()) == before, "quitting mid-service writes nothing")
	check(main.menu != null and "restart from this morning" in main.menu._status.text, "the title screen says today restarts from this morning")
	check(await reload(), "the morning save loads")
	check(w.day.day == day and w.day.phase == GameConst.Phase.MORNING, "the same morning again")
	check(absf(w.economy.money - morning_money) < 0.01, "the takings were not kept (%.2f)" % w.economy.money)
	# Closing the window at a safe point does save.
	w.economy.earn(5.0, "test")
	main._notification(NOTIFICATION_WM_CLOSE_REQUEST)
	check(absf(float(Saves.meta().get("money", 0.0)) - w.economy.money) < 0.01, "closing the window in the morning saves")


func t_interrupted_writes() -> void:
	print("[interrupted writes]")
	check(Saves.save_game(w), "save")
	check(Saves.save_game(w), "save again")
	check(FileAccess.file_exists(Saves._bak_path(SLOT, 1)) and FileAccess.file_exists(Saves._bak_path(SLOT, 2)), "two generations of backups are kept")
	var good := _text(Saves.path_for())
	# 1. Crash while writing the temp file: a half-written .tmp, main intact.
	_write(Saves._tmp_path(SLOT), good.substr(0, good.length() / 2))
	var r := Saves.load_slot()
	check(r["status"] == Saves.ST_OK, "a half-written temp file is ignored (%s)" % r["status"])
	check(Saves.save_game(w), "and the next save goes through")
	check(not FileAccess.file_exists(Saves._tmp_path(SLOT)), "leaving no temp file behind")
	# 2. Crash after the backup step, before the rename: no main, full .tmp.
	good = _text(Saves.path_for())
	DirAccess.rename_absolute(Saves.path_for(), Saves._tmp_path(SLOT))
	r = Saves.load_slot()
	check(r["status"] == Saves.ST_OK and not r["data"].is_empty(), "a save cut off before its final rename still loads (%s)" % r["status"])
	check(_text(Saves.path_for()) == good, "and is put back in place")
	# 3. A main file cut off halfway (written in place by an old build).
	_write(Saves.path_for(), good.substr(0, good.length() / 3))
	r = Saves.load_slot()
	check(r["status"] == Saves.ST_BACKUP and not r["data"].is_empty(), "a cut-off save falls back to the backup (%s)" % r["status"])
	check(_damaged_copies(SLOT) >= 1, "the damaged file is kept aside")
	check(await reload(), "and the game loads from the backup")


func t_damaged() -> void:
	print("[damaged]")
	var before := _damaged_copies(SLOT)
	_write(Saves.path_for(), "{\"version\": 2, \"meta\": {\"day\"")
	var r := Saves.load_slot()
	check(r["status"] == Saves.ST_BACKUP and "damaged" in String(r["message"]), "a corrupt save loads its backup and says so: \"%s\"" % r["message"])
	check(_damaged_copies(SLOT) == before + 1, "the corrupt file is kept")
	r = Saves.load_slot()
	check(r["status"] == Saves.ST_OK, "after that the slot is healthy again")
	# Back at the title, every copy gets corrupted.
	main.return_to_menu()
	await wait(0.2)
	for p in Saves._candidates(SLOT):
		_write(p, "not a save")
	r = Saves.load_slot()
	check(r["status"] == Saves.ST_DAMAGED and String(r["message"]) != "", "nothing usable: reported as damaged (\"%s\")" % r["message"])
	check(Saves.has_save(), "the damaged files are still there")
	main._hide_menu()
	var ok: bool = main._launch(true)
	await wait(0.3)
	check(not ok and (GameWorld.current == null or GameWorld.current.is_queued_for_deletion()), "a damaged save never turns into a new game")
	check(main.menu != null and "damaged" in main.menu._status.text, "the title screen says the save is damaged")
	check(Saves.save_game(null) == false, "nothing to save without a restaurant")
	# Starting over in a damaged slot keeps the damaged file aside.
	before = _damaged_copies(SLOT)
	Saves.delete()
	check(not Saves.has_save() and _damaged_copies(SLOT) == before + 1, "deleting a damaged slot keeps a copy of the damaged file")


func _load_fixture(name: String) -> void:
	_wipe_slot(SLOT)
	_write(Saves.path_for(), _text("res://tests/fixtures/%s" % name))


func t_v1_fixture() -> void:
	print("[v1 save]")
	_load_fixture("v1_main_street_day3.json")
	var raw: Dictionary = JSON.parse_string(_text("res://tests/fixtures/v1_main_street_day3.json"))
	check(int(raw["version"]) == 1, "the fixture is a genuine version 1 save")
	var r := Saves.load_slot()
	check(r["status"] == Saves.ST_OK, "it loads (%s)" % r["status"])
	var d: Dictionary = r["data"]
	check(int(d["version"]) == GameConst.SAVE_VERSION and d["systems"].has("Economy") and not d.has("economy"), "migrated to version %d" % GameConst.SAVE_VERSION)
	check(String(d["systems"]["Day"]["phase"]) == "morning", "a v1 save is a morning save")
	check(await reload(), "the old restaurant opens")
	check(w.day.day == 3 and w.day.phase == GameConst.Phase.MORNING, "day 3, morning")
	check(absf(w.economy.money - float(raw["economy"]["money"])) < 0.01, "money as saved (%.2f)" % w.economy.money)
	check(w.location.id == &"main_street" and w.format.id == &"diner", "Main Street diner")
	check(w.orders.struck.has(&"bun"), "its struck ingredient is still struck")
	check(w.grid.all_fixtures().size() >= 20, "its fixtures are back (%d)" % w.grid.all_fixtures().size())
	check(Saves.save_game(w) and int(JSON.parse_string(_text(Saves.path_for())).get("version", 0)) == GameConst.SAVE_VERSION, "saving it again writes the new format")
	_load_fixture("v1_express_day2.json")
	check(await reload() and w.location.id == &"express" and w.day.day == 2, "the v1 Dining Car Express save opens too")


func t_unknown_ids() -> void:
	print("[unknown ids]")
	await new_game()
	var d := w.make_save()
	var n := (d["entities"] as Array).size()
	d["entities"].push_back({"k": "fixture", "id": 9001, "def": "time_machine", "st": {}, "loc": {"cell": [3, 3], "rot": 0}})
	d["entities"].push_back({"k": "item", "id": 9002, "def": "unobtainium", "st": {}, "loc": {"floor": [1.0, 0.0, 1.0, 0.0]}})
	d["entities"].push_back({"k": "item", "id": 9003, "def": "crate", "st": {"su": "supply_dragonfruit", "n": 3}, "loc": {"floor": [1.0, 0.0, 1.0, 0.0]}})
	d["entities"].push_back({"k": "plot", "id": 9004, "def": "moon_annex", "st": {}, "loc": {}})
	d["entities"].push_back("garbage")
	d["systems"]["Build"]["upgrades"] = {"warp_drive": 1}
	d["systems"]["Deliveries"]["order"] = {"supply_dragonfruit": 2}
	d["menu"]["struck"] = ["unobtainium"]
	d["layout"]["built_expansions"].push_back("moon_annex")
	check(Saves.write_data(d), "a save with unknown things written")
	var r := Saves.load_slot()
	check(r["status"] == Saves.ST_OK and (r["warnings"] as Array).size() >= 9, "loads, with a warning per unknown thing (%d)" % (r["warnings"] as Array).size())
	check((r["data"]["entities"] as Array).size() == n, "unknown entities were skipped")
	check(await reload(), "and the restaurant opens")
	check(w.build.upgrades.is_empty() and w.deliveries.order.is_empty() and not w.orders.struck.has(&"unobtainium"), "unknown upgrades, supplies and ingredients are dropped")


func t_refused() -> void:
	print("[saves this version can't open]")
	var d := w.make_save()
	main.return_to_menu()
	await wait(0.2)
	d["meta"]["location"] = "atlantis"
	Saves.write_data(d)
	var r := Saves.load_slot()
	check(r["status"] == Saves.ST_UNPLAYABLE and "atlantis" in String(r["message"]), "a place that no longer exists is refused: \"%s\"" % r["message"])
	main._hide_menu()
	var ok: bool = main._launch(true)
	await wait(0.3)
	check(not ok and main.menu != null and "can't be opened" in main.menu._status.text, "the title screen says why, no crash")
	d["meta"]["location"] = "main_street"
	d["meta"]["format"] = "submarine_sushi"
	Saves.write_data(d)
	check(Saves.load_slot()["status"] == Saves.ST_UNPLAYABLE, "a restaurant type that no longer exists is refused")
	d["meta"]["format"] = "diner"
	d["version"] = GameConst.SAVE_VERSION + 5
	Saves.write_data(d)
	r = Saves.load_slot()
	check(r["status"] == Saves.ST_TOO_NEW and "newer version" in String(r["message"]), "a save from a newer build is refused: \"%s\"" % r["message"])
	check(Saves.has_save(), "and left alone")


## Contract 3.1: a node with save_data/load_data under Systems.
class _ExtraSystem extends Node:
	func save_data() -> Dictionary:
		return {"n": 7}

	func load_data(_d: Dictionary) -> void:
		pass


func t_places() -> void:
	print("[three places]")
	for loc in [&"main_street", &"express", &"orbital"]:
		await new_game({"location": String(loc), "format": "diner"})
		var fixtures := w.grid.all_fixtures().size()
		var rooms := w.grid.rooms.size()
		w.economy.earn(13.0, "test")
		var money := w.economy.money
		check(Saves.save_game(w), "%s: saved" % loc)
		check(await reload(), "%s: loaded" % loc)
		check(w.location.id == loc and w.grid.all_fixtures().size() == fixtures and w.grid.rooms.size() == rooms and absf(w.economy.money - money) < 0.01,
			"%s: same place, %d fixtures, %d rooms, same money" % [loc, w.grid.all_fixtures().size(), w.grid.rooms.size()])
		await to_results()
		w.debug_command("end_service", [])
		await wait(0.2)
		check(await reload() and w.location.id == loc and w.day.phase == GameConst.Phase.EVENING, "%s: an evening round trip" % loc)


func t_slots() -> void:
	print("[slots]")
	main.return_to_menu()
	await wait(0.2)
	for s in TEST_SLOTS:
		Saves.delete(s)
	Saves.active_slot = TEST_SLOTS[0]
	await new_game({"location": "express", "format": "coffee_shop", "name": "Slot Test Cafe"})
	Saves.active_slot = TEST_SLOTS[1]
	await new_game({"location": "orbital", "format": "diner", "mode": "tour"})
	var list := Saves.list_slots()
	check(list.size() == 3, "three slots listed")
	var a: Dictionary = list[0]
	check(a["name"] == "Slot Test Cafe" and a["location"] == "express" and a["format"] == "coffee_shop" and a["place"] != "" and a["type"] != "", "slot 1: name, place and type (%s, %s)" % [a["place"], a["type"]])
	check(a["mode"] == "career" and a["day"] == 1 and a["phase"] == "morning" and a["saved_at"] != "" and a["money"] > 0.0 and a["stars"] > 0.0, "slot 1: mode, day, phase, money, stars, saved-at")
	check(a["difficulty"] == Difficulty.level(), "slot 1: the difficulty it was started on")
	check(list[1]["mode"] == "tour" and list[1]["location"] == "main_street", "slot 2: a tour (which starts on Main Street)")
	check(list[2]["empty"] and Saves.first_empty_slot() == TEST_SLOTS[2], "slot 3 is empty")
	check(Saves.copy_slot(TEST_SLOTS[0], TEST_SLOTS[2]), "copy slot 1 to slot 3")
	check(Saves.slot_info(TEST_SLOTS[2])["name"] == "Slot Test Cafe", "the copy is the same restaurant")
	check(not Saves.copy_slot(TEST_SLOTS[1], TEST_SLOTS[0]), "copying onto a used slot is refused")
	Saves.delete(TEST_SLOTS[1])
	check(Saves.list_slots()[1]["empty"] and not Saves.list_slots()[0]["empty"], "delete empties just that slot")
	Saves.active_slot = TEST_SLOTS[2]
	check(await reload() and w.restaurant_name == "Slot Test Cafe", "the copy plays")
	# The old single save file becomes a slot.
	main.return_to_menu()
	await wait(0.2)
	Saves.delete(TEST_SLOTS[1])
	_write(Saves.path_for(Saves.LEGACY_SLOT), _text("res://tests/fixtures/v1_main_street_day3.json"))
	Saves._adopt_legacy_save()
	check(not FileAccess.file_exists(Saves.path_for(Saves.LEGACY_SLOT)) and Saves.slot_info(TEST_SLOTS[1])["day"] == 3, "the pre-slots save file moves into a free slot")


func t_menu() -> void:
	print("[title screen]")
	_write(Saves.path_for(TEST_SLOTS[0]), "garbage")
	for n in range(1, Saves.BACKUPS + 1):
		DirAccess.remove_absolute(Saves._bak_path(TEST_SLOTS[0], n))
	Saves.active_slot = TEST_SLOTS[1]
	main.show_menu()
	await wait(0.3)
	var rows: Array = main.menu._buttons.get_children().slice(0, 3)
	check(rows.size() == 3 and rows.all(func(r): return r is HBoxContainer), "a row per slot")
	var b0 := (rows[0] as HBoxContainer).get_child(0) as Button
	var b1 := (rows[1] as HBoxContainer).get_child(0) as Button
	check("damaged" in b0.text, "a damaged slot says so: \"%s\"" % b0.text)
	check("Day 3" in b1.text, "a saved slot shows its day: \"%s\"" % b1.text.replace("\n", " / "))
	check(b1.has_focus(), "the active slot has keyboard/gamepad focus")
	b0.pressed.emit()
	await wait(0.3)
	check(GameWorld.current == null or GameWorld.current.is_queued_for_deletion(), "pressing a damaged slot starts nothing")
	check(main.menu != null and "damaged" in main.menu._status.text, "it explains instead")
	b1.pressed.emit()
	await wait(0.6)
	w = GameWorld.current
	check(w != null and w.day.day == 3, "pressing a saved slot continues it")
	main.return_to_menu()
	await wait(0.2)
