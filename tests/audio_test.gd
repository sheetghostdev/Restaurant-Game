extends Node
## Headless test of the audio manager: every sound id the code asks for
## resolves to a stream, variant groups pick at random, unknown ids warn
## once, the music set follows the place and the stem mix follows the
## phase, volume settings reach the buses, the same-sound limiter holds and
## alerts duck the music. Nothing here can judge how anything sounds.
## Run: tools/dev/gd.sh test audio_test

const TEST_SETTINGS := "user://audio_test_settings.cfg"
## Sounds added for 1.0 that other packages are asked to call (docs/dev/AUDIO.md).
const NEW_IDS := [&"dash", &"toss", &"catch", &"ui_move", &"ui_tab", &"rebind_listen", &"rebind_done",
	&"arm_move", &"hopper_drop", &"splitter_flip", &"sorter_route", &"hatch_open", &"hatch_close",
	&"jam", &"unjam", &"milestone", &"rent_paid", &"loan_taken", &"loan_repaid", &"paper_open",
	&"paper_page", &"shutter_close", &"oven_loop", &"rain_loop", &"train_rumble_loop", &"station_hum_loop"]

var failures := 0
var checks := 0
var _log: Array[String] = []


func _ready() -> void:
	seed(1234)
	Audio.rng.seed = 1234
	await t_code_ids()
	await t_variants()
	await t_unknown_ids()
	await t_loops()
	await t_music_files()
	await t_music_place_and_phase()
	await t_volume_settings()
	await t_limiter()
	await t_ducking()
	Audio.clock_override = -1.0
	Audio.set_music_state(&"")
	print("")
	print("==== %d checks, %d failures ====" % [checks, failures])
	for l in _log:
		print(l)
	get_tree().quit(1 if failures > 0 else 0)


func check(cond: bool, msg: String) -> void:
	checks += 1
	if cond:
		print("  ok   ", msg)
	else:
		failures += 1
		print("  FAIL ", msg)
		_log.push_back("FAIL: " + msg)


func frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


# -----------------------------------------------------------------------------

func _scan(dir: String, exts: Array, out: Array) -> void:
	var d := DirAccess.open(dir)
	if d == null:
		return
	d.list_dir_begin()
	var f := d.get_next()
	while f != "":
		if d.current_is_dir():
			if not f.begins_with("."):
				_scan(dir.path_join(f), exts, out)
		elif exts.has(f.get_extension()):
			out.push_back(dir.path_join(f))
		f = d.get_next()


## Every literal id passed to Audio.play_ui / play_at / loop (both arms of
## an inline if/else, and "chop_%d"-style variant calls), plus every
## loop_sound / pour_sound set in scenes and resources.
func _code_ids() -> Dictionary:
	var files := []
	_scan("res://scripts", ["gd"], files)
	_scan("res://scenes", ["tscn"], files)
	_scan("res://resources", ["tres"], files)
	var call := RegEx.new()
	call.compile("Audio\\.(play_ui|play_at|loop|play_sting)\\(")
	var lit := RegEx.new()
	lit.compile("&\"([a-z0-9_%]+)\"")
	var prop := RegEx.new()
	prop.compile("(loop_sound|pour_sound)\\s*[:=][^&\\n]*&\"([a-z0-9_]+)\"")
	var ids := {}
	for path in files:
		if String(path).ends_with("audio_manager.gd"):
			continue
		var txt := FileAccess.get_file_as_string(path)
		for line in txt.split("\n"):
			var m := call.search(line)
			if m and m.get_string(1) != "play_sting":
				for l in lit.search_all(line.substr(m.get_start())):
					ids[StringName(l.get_string(1).replace("_%d", ""))] = path
			for p in prop.search_all(line):
				ids[StringName(p.get_string(2))] = path
	return ids


func t_code_ids() -> void:
	print("-- every sound id used in code resolves to a stream")
	var ids := _code_ids()
	check(ids.size() >= 40, "found the game's sound ids in code (%d)" % ids.size())
	var missing := []
	for id in ids:
		if not Audio.has_sound(id):
			missing.push_back("%s (%s)" % [id, ids[id]])
	check(missing.is_empty(), "all ids resolve" + ("" if missing.is_empty() else ": missing " + ", ".join(missing)))
	var absent := []
	for id in NEW_IDS:
		if not Audio.has_sound(id):
			absent.push_back(String(id))
	check(absent.is_empty(), "the 1.0 sounds exist (%d)" % NEW_IDS.size() + ("" if absent.is_empty() else ": " + ", ".join(absent)))
	for id in ids:
		var s := Audio.resolve(id)
		if s == null or s.get_length() <= 0.0:
			check(false, "%s loads with a length" % id)
			return
	check(true, "every used id loads a stream with a length")


func t_variants() -> void:
	print("-- variants")
	for g in [&"footstep", &"chop", &"putdown", &"pickup", &"coin"]:
		check(Audio.variants_of(g).size() >= 3, "%s has %d variants" % [g, Audio.variants_of(g).size()])
	check(Audio.group_of(&"chop_2") == &"chop", "chop_2 plays from the chop group")
	check(Audio.group_of(&"footstep_3") == &"footstep", "footstep_3 plays from the footstep group")
	var seen := {}
	var prev: AudioStream = null
	var repeats := 0
	for i in 40:
		var s := Audio.resolve(&"chop")
		seen[s] = true
		if s == prev:
			repeats += 1
		prev = s
	check(seen.size() >= 3, "40 chops used %d different variants" % seen.size())
	check(repeats == 0, "never the same variant twice in a row")
	var one := Audio.resolve(&"chop_1")
	check(Audio.variants_of(&"chop").has(one), "an explicit variant id resolves inside its group")
	check(Audio.variants_of(&"ding").size() == 1, "a plain sound is a group of one")


func t_unknown_ids() -> void:
	print("-- unknown ids warn once and never crash")
	var before := Audio.unknown_ids.size()
	check(Audio.resolve(&"no_such_sound_xyz") == null, "an unknown id resolves to nothing")
	Audio.play_at(&"no_such_sound_xyz", Vector3.ZERO)
	Audio.play_ui(&"no_such_sound_xyz")
	Audio.resolve(&"no_such_sound_xyz")
	check(Audio.unknown_ids.size() == before + 1, "it is recorded (and warned about) exactly once")
	Audio.play_sting(&"no_such_sting")
	Audio.play_sting(&"no_such_sting")
	check(Audio.unknown_ids.size() == before + 2, "an unknown sting is also warned about once")


func t_loops() -> void:
	print("-- loops")
	var n := Node3D.new()
	add_child(n)
	Audio.loop(n, &"sizzle_loop", true)
	var p: AudioStreamPlayer3D = null
	for c in n.get_children():
		if c is AudioStreamPlayer3D:
			p = c
	check(p != null and p.stream != null, "a loop starts a player on its owner")
	if p and p.stream is AudioStreamWAV:
		check((p.stream as AudioStreamWAV).loop_mode == AudioStreamWAV.LOOP_FORWARD, "the loop stream loops forward")
	Audio.loop(n, &"sizzle_loop", false)
	await frames(2)
	check(n.get_child_count() == 0, "turning it off frees the player")
	Audio.clock_override = 50.0
	Audio.play_at(&"mop_loop", Vector3.ZERO, -6.0, 1.0, true)
	var once := false
	for q in Audio._pool:
		if q.playing and q.get_meta(&"sid", &"") == &"mop_loop":
			once = q.stream is AudioStreamWAV and (q.stream as AudioStreamWAV).loop_mode == AudioStreamWAV.LOOP_DISABLED
	check(once, "a loop file played with play_at plays once, not forever")
	Audio.clock_override = -1.0
	n.queue_free()


func t_music_files() -> void:
	print("-- music files")
	for place in Audio.PLACES:
		var lens := []
		for stem in Audio.STEMS:
			var mp: AudioStreamPlayer = Audio._music["%s_%s" % [place, stem]]
			check(mp.stream != null, "%s_%s loaded" % [place, stem])
			if mp.stream:
				lens.push_back(mp.stream.get_length())
				if mp.stream is AudioStreamOggVorbis:
					check((mp.stream as AudioStreamOggVorbis).loop, "%s_%s loops" % [place, stem])
		if lens.size() == 3:
			check(absf(lens[0] - lens[1]) < 0.002 and absf(lens[0] - lens[2]) < 0.002,
				"%s stems have one length (%.3f s)" % [place, lens[0]])
	for t in Audio.THEMES:
		check(Audio._music[t].stream != null, "theme %s loaded" % t)
	for s in Audio.STINGS:
		check(ResourceLoader.exists("res://audio/music/sting_%s.ogg" % s), "sting %s exists" % s)


func _on(targets: Dictionary) -> Array:
	var on := []
	for k in targets:
		if targets[k] > 0.0:
			on.push_back(k)
	on.sort()
	return on


func t_music_place_and_phase() -> void:
	print("-- music set per place, stem mix per phase")
	Audio.set_music_state(&"")
	Audio.set_music_place("street")
	Audio.set_music_state(&"prep")
	check(_on(Audio.music_targets()) == ["street_base"], "street prep: base only")
	Audio.set_music_state(&"service")
	check(_on(Audio.music_targets()) == ["street_base", "street_groove"], "street service: base + groove")
	Audio.set_music_state(&"rush")
	check(_on(Audio.music_targets()) == ["street_base", "street_groove", "street_rush"], "street rush: all three")
	check(Audio._music["street_base"].playing and Audio._music["street_rush"].playing, "the stems run together")
	Audio.set_music_place("train")
	check(_on(Audio.music_targets()) == ["train_base", "train_groove", "train_rush"], "moving to the train swaps to its set")
	check(Audio._music["street_base"].playing, "the old set keeps playing while it fades out (crossfade)")
	Audio.set_music_state(&"service")
	check(_on(Audio.music_targets()) == ["train_base", "train_groove"], "train service: base + groove")
	Audio.set_music_place("space")
	Audio.set_music_state(&"prep")
	check(_on(Audio.music_targets()) == ["space_base"], "space prep: base only")
	Audio.set_music_place("nowhere")
	check(Audio.music_place == "street", "an unknown place falls back to Main Street")
	Audio.set_music_state(&"menu")
	check(_on(Audio.music_targets()) == ["title"], "menu: title theme")
	Events.phase_changed.emit(GameConst.Phase.CLOSING)
	Audio.set_music_state(&"closing")
	check(Audio.music_state == &"closing" and Audio._sting.playing, "closing plays the closing sting")
	Events.phase_changed.emit(GameConst.Phase.RESULTS)
	Audio.set_music_state(&"closing")
	check(Audio.music_state == &"results" and _on(Audio.music_targets()) == ["results"], "results phase: results theme")
	Events.phase_changed.emit(GameConst.Phase.EVENING)
	Audio.set_music_state(&"closing")
	check(Audio.music_state == &"evening" and _on(Audio.music_targets()) == ["evening"], "evening phase: planning theme")
	Audio.set_music_place("train")
	Audio.set_music_state(&"service")
	check(Audio._bed_target > -79.0, "the train has its rumble bed during service")
	Audio.set_music_state(&"menu")
	check(Audio._bed_target <= -79.0, "no place bed in the menu")
	Audio.set_music_place("street")


func t_volume_settings() -> void:
	print("-- volume settings reach the buses")
	var orig_path: String = Settings.path
	Settings.path = TEST_SETTINGS
	Settings.reload()
	var keep := {}
	for k in ["master_volume", "music_volume", "sfx_volume"]:
		keep[k] = Settings.get_value(k)
	Settings.set_value("music_volume", 0.5)
	Settings.set_value("sfx_volume", 0.25)
	Settings.set_value("master_volume", 0.8)
	await frames(1)
	var music := AudioServer.get_bus_volume_db(AudioServer.get_bus_index("Music"))
	var sfx := AudioServer.get_bus_volume_db(AudioServer.get_bus_index("SFX"))
	var ui := AudioServer.get_bus_volume_db(AudioServer.get_bus_index("UI"))
	var master := AudioServer.get_bus_volume_db(AudioServer.get_bus_index("Master"))
	check(absf(music - linear_to_db(0.5)) < 0.05, "music_volume 0.5 -> Music bus %.1f dB" % music)
	check(absf(sfx - linear_to_db(0.25)) < 0.05 and absf(ui - sfx) < 0.05, "sfx_volume drives the SFX and UI buses")
	check(absf(master - linear_to_db(0.8)) < 0.05, "master_volume drives the Master bus")
	Settings.set_value("music_volume", 0.0)
	check(AudioServer.is_bus_mute(AudioServer.get_bus_index("Music")), "volume 0 mutes the bus")
	for k in keep:
		Settings.set_value(k, keep[k])
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_SETTINGS))
	Settings.path = orig_path
	Settings.reload()


func t_limiter() -> void:
	print("-- the same-sound limiter")
	for q in Audio._pool:
		q.stop()
	var t := 200.0
	Audio.clock_override = t
	Audio.play_at(&"ding", Vector3.ZERO, 0.0, 1.0, true)
	Audio.play_at(&"ding", Vector3.ZERO, 0.0, 1.0, true)
	check(Audio.active_count(&"ding") == 1, "the same sound twice in the same instant plays once (no flam)")
	for i in 10:
		t += 0.05
		Audio.clock_override = t
		Audio.play_at(&"ding", Vector3(i, 0, 0), 0.0, 1.0, true)
	check(Audio.active_count(&"ding") <= Audio.MAX_SAME, "ten quick dings: at most %d sound at once (%d)" % [Audio.MAX_SAME, Audio.active_count(&"ding")])
	check(Audio.active_count(&"ding") >= 2, "but more than one does play")
	for i in 10:
		t += 0.05
		Audio.clock_override = t
		Audio.play_at(&"footstep_%d" % (i % 4 + 1), Vector3.ZERO, -14.0, 1.0, true)
	check(Audio.active_count(&"footstep") <= int(Audio.MAX_SAME_FOR[&"footstep"]), "footsteps are limited as one group")
	for i in 6:
		t += 0.05
		Audio.clock_override = t
		Audio.play_at(&"coin_1", Vector3.ZERO, 0.0, 1.0, true)
	check(Audio.active_count(&"coin") <= int(Audio.MAX_SAME_FOR[&"coin"]) and Audio.active_count(&"coin") >= 2,
		"coins have their own, larger limit (%d)" % Audio.active_count(&"coin"))
	t += 0.05
	Audio.clock_override = t
	Audio.play_ui(&"ui_click")
	check(Audio.active_count(&"ui_click") == 1, "UI sounds use the limiter too")
	for q in Audio._pool:
		q.stop()
	Audio.clock_override = -1.0


func t_ducking() -> void:
	print("-- music ducks under important alerts")
	Audio.clock_override = -1.0
	Audio._sting.stop()
	Audio._duck_until = 0.0
	Audio._duck_db = 0.0
	Audio.set_music_state(&"service")
	await frames(2)
	check(Audio.duck_db() > -0.5, "no ducking at rest")
	Audio.play_ui(&"breakdown")
	await frames(10)
	check(Audio.duck_db() < -2.0, "a breakdown ducks the music (%.1f dB)" % Audio.duck_db())
	var n := Node3D.new()
	add_child(n)
	Audio.loop(n, &"alarm_loop", true, -8.0)
	check(Audio._alarm_loops == 1, "the fire alarm is counted")
	Audio.loop(n, &"alarm_loop", false)
	check(Audio._alarm_loops == 0, "and released")
	Audio.play_sting(&"milestone")
	check(Audio._sting.playing and Audio._duck_target <= -10.0, "a sting plays and holds the music down")
	n.queue_free()
	Audio._sting.stop()
	Audio.duck(0.0, 0.0)
