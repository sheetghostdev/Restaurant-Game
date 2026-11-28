extends Node
## Loading probe (package Q1), rendered: opens a restaurant from the title
## the way a player does and measures the loading card (how long, the
## longest frame while it is up: a frozen window shows as one huge frame),
## then the first-appearance hitches in play: a grease fire, a plated dish
## the camera has not seen, a group of new guests. Run it with and without
## the card (--no-loading) to see what the warm-up buys.
##   tools/dev/perf/perf.sh loading [--no-loading] [--quality=low] [--shot=/path/card.png]

const TU := preload("res://tests/test_util.gd")

var main: Node
var _last := 0
var _longest := 0.0
var _frames := 0
var _track := false
var _worst := 0.0


func _ready() -> void:
	var shot := ""
	for a in OS.get_cmdline_user_args():
		if a == "--no-loading":
			LoadingScreen.enabled = false
		elif a.begins_with("--shot="):
			shot = a.substr(7)
		elif a.begins_with("--quality="):
			Settings.autosave = false
			Settings.set_value("quality_preset", a.substr(10))
	Settings.autosave = false
	Settings.set_value("vsync", 0)
	Settings.set_value("max_fps", 0)
	Saves.active_slot = "loading_probe"
	Saves.delete()
	process_priority = 1000000
	main = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	for i in 5:
		await get_tree().process_frame
	var t0 := Time.get_ticks_msec()
	_last = Time.get_ticks_usec()
	_track = true
	main.start_offline(false, {"location": "main_street", "format": "diner"})
	var shot_done := shot == ""
	while GameWorld.current == null or main.get_node_or_null("LoadingScreen") != null:
		await get_tree().process_frame
		if not shot_done and _frames > 8:
			shot_done = true
			get_viewport().get_texture().get_image().save_png(shot)
			print("saved ", shot)
		if Time.get_ticks_msec() - t0 > 120000:
			break
	_track = false
	print("LOAD card=%s total=%.2f s frames=%d longest_frame=%.0f ms" % [LoadingScreen.wanted(), (Time.get_ticks_msec() - t0) / 1000.0, _frames, _longest])
	_log.sort_custom(func(a, b): return a[0] > b[0])
	print("LOAD longest frames: %s" % [_log.slice(0, 5)])
	var w := GameWorld.current
	w.day.auto_open = false
	w.debug_command("start_service", [])
	await _settle(3.0)
	print("LOAD hitch a grease fire: +%.0f ms" % await _measure(func(): w.disasters.trigger(&"grease_fire")))
	await _settle(1.0)
	var p: PlayerCharacter = w.players()[0]
	print("LOAD hitch a new plated dish: +%.0f ms" % await _measure(func():
		var d := w.spawn_item(&"dishware", {"p": 1, "c": [{"id": "bun", "ck": 0.0}, {"id": "patty", "ck": 0.5}, {"id": "lettuce_chopped", "ck": 0.0}]}, {"none": true})
		d.place_on_floor(p.global_position + Vector3(0.8, 0, 0))))
	await _settle(1.0)
	print("LOAD hitch new guests: +%.0f ms" % await _measure(func(): w.customers.spawn_group(Content.archetype(&"tourists"), true)))
	Saves.delete()
	get_tree().quit()


func _settle(sec: float) -> void:
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < sec * 1000.0:
		await get_tree().process_frame


## How much longer than a usual frame the worst of the 8 frames after
## `what` is (a usual frame: the median of the 8 before).
func _measure(what: Callable) -> float:
	var before := []
	_last = Time.get_ticks_usec()
	for i in 8:
		await RenderingServer.frame_post_draw
		var now := Time.get_ticks_usec()
		before.push_back((now - _last) / 1000.0)
		_last = now
	before.sort()
	_worst = 0.0
	what.call()
	for i in 8:
		await RenderingServer.frame_post_draw
		var now := Time.get_ticks_usec()
		_worst = maxf(_worst, (now - _last) / 1000.0)
		_last = now
	print("LOAD   (usual frame %.0f ms, worst after %.0f ms)" % [before[4], _worst])
	return _worst - float(before[4])


var _log: Array = []


func _process(_delta: float) -> void:
	if _track:
		var now := Time.get_ticks_usec()
		var ms := (now - _last) / 1000.0
		_longest = maxf(_longest, ms)
		_last = now
		_frames += 1
		var ls = main.get_node_or_null("LoadingScreen")
		_log.push_back([ms, (ls._step.text if ls and ls._step else "-")])
