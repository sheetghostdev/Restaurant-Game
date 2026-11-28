extends Node
## Autoload "Audio": pooled positional sound effects, state-driven loops,
## layered adaptive music per place, stings and ducking.
##
## Sounds load from res://audio/sfx/<id>.wav|ogg. An id with files
## <id>_1, <id>_2 ... is a variant group: each play picks one at random
## (never the same twice in a row) with a slight pitch change. Asking for
## one variant directly ("chop_2") also plays from its whole group. Real
## recordings can replace any file under the same name.
##
## Music: each place (street / train / space) has three bar-aligned stems
## (base / groove / rush) that start together and fade with the day's
## phase. Title, evening and results themes are separate loops; stings are
## one-shots that duck the music. See docs/dev/AUDIO.md.

const SFX_DIR := "res://audio/sfx/"
const MUSIC_DIR := "res://audio/music/"
const POOL_SIZE := 32
const UI_POOL := 8
## At most this many copies of one sound play at once (busy kitchens stay clear).
const MAX_SAME := 3
const MAX_SAME_FOR := {&"footstep": 4, &"coin": 4, &"ui_hover": 2, &"ui_move": 2, &"chop": 3,
	&"putdown": 3, &"pickup": 3, &"alarm_loop": 1, &"error": 2, &"ping": 2}
## The same sound started again within this many seconds is dropped (no flam).
const SAME_MIN_GAP := 0.025
## Pitch spread for variant groups (others use a smaller one).
const VARIANT_PITCH := 0.045
const PLAIN_PITCH := 0.02
## Important alerts pull the music down (dB, seconds).
const DUCK_FOR := {&"breakdown": [-7.0, 1.6], &"burn_warning": [-6.0, 1.4], &"jam": [-6.0, 1.4],
	&"timer_ring": [-5.0, 1.2], &"level_up": [-5.0, 1.4], &"milestone": [-6.0, 2.0],
	&"open_sign": [-4.0, 1.4], &"day_end": [-5.0, 1.8], &"glass_break": [-3.0, 0.8],
	&"shutter_close": [-8.0, 2.0], &"truck_horn": [-3.0, 0.9]}
const ALARM_DUCK_DB := -8.0

const PLACES := ["street", "train", "space"]
const STEMS := ["base", "groove", "rush"]
const THEMES := ["title", "evening", "results"]
const STINGS := ["closing", "milestone", "failure", "legendary"]
## Quiet place bed (looping SFX on the SFX bus) and its level.
const BEDS := {"train": [&"train_rumble_loop", -17.0], "space": [&"station_hum_loop", -15.0]}
const WORLD_STATES := [&"prep", &"service", &"rush", &"closing", &"results", &"evening"]

var _streams := {}          ## "dir/name" -> AudioStream or null
var _groups := {}           ## requested id -> Array of AudioStream
var _group_key := {}        ## requested id -> group id (for limiting and ducking)
var _last_pick := {}        ## group id -> index played last
var _oneshot := {}          ## loop stream -> non-looping copy (play_at of a *_loop)
var _pool: Array[AudioStreamPlayer3D] = []
var _pool_i := 0
var _ui_players: Array[AudioStreamPlayer] = []
var _voices := {}           ## group id -> Array of players currently sounding it
var _last_start := {}       ## group id -> time it last started
var _loops := {}
var _alarm_loops := 0
var _listener: AudioListener3D
## Ids that were asked for but have no file: warned about once each.
var unknown_ids := {}
## Tests set this to drive the limiter's clock; < 0 means real time.
var clock_override := -1.0
## Own random source: picking variants must not shift the game's global RNG.
var rng := RandomNumberGenerator.new()

# --- music
var _music := {}            ## track name -> AudioStreamPlayer
var _target := {}           ## track name -> wanted linear volume 0..1
var _sting: AudioStreamPlayer
var _bed: AudioStreamPlayer
var _bed_target := -80.0
var music_state: StringName = &""
var music_place := "street"
var _phase := -1
var _evening_at := -1.0     ## time the evening theme comes in after the closing sting
var _duck_db := 0.0
var _duck_target := 0.0
var _duck_until := 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_setup_buses()
	for i in POOL_SIZE:
		var p := AudioStreamPlayer3D.new()
		p.bus = &"SFX"
		p.unit_size = 9.0
		p.max_db = 3.0
		p.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
		p.panning_strength = 0.6
		add_child(p)
		_pool.push_back(p)
	for i in UI_POOL:
		var u := AudioStreamPlayer.new()
		u.bus = &"UI"
		add_child(u)
		_ui_players.push_back(u)
	_listener = AudioListener3D.new()
	add_child(_listener)
	for place in PLACES:
		for stem in STEMS:
			_add_track("%s_%s" % [place, stem], true)
	for theme in THEMES:
		_add_track(theme, true)
	_sting = AudioStreamPlayer.new()
	_sting.bus = &"Music"
	add_child(_sting)
	_bed = AudioStreamPlayer.new()
	_bed.bus = &"SFX"
	_bed.volume_db = -80.0
	add_child(_bed)
	if Events.has_signal("phase_changed"):
		Events.phase_changed.connect(_on_phase_changed)


func _add_track(track: String, looping: bool) -> void:
	var mp := AudioStreamPlayer.new()
	mp.bus = &"Music"
	mp.volume_db = -80.0
	add_child(mp)
	_music[track] = mp
	_target[track] = 0.0
	var s := _stream(StringName(track), MUSIC_DIR)
	if s:
		if looping:
			_make_loop(s)
		mp.stream = s


func _setup_buses() -> void:
	for bus in ["Music", "SFX", "UI"]:
		if AudioServer.get_bus_index(bus) == -1:
			AudioServer.add_bus()
			var idx := AudioServer.bus_count - 1
			AudioServer.set_bus_name(idx, bus)
			AudioServer.set_bus_send(idx, &"Master")


func set_bus_volume(bus: String, linear: float) -> void:
	var idx := AudioServer.get_bus_index(bus)
	if idx >= 0:
		AudioServer.set_bus_volume_db(idx, linear_to_db(maxf(linear, 0.0001)))
		AudioServer.set_bus_mute(idx, linear <= 0.001)


func _now() -> float:
	return clock_override if clock_override >= 0.0 else Time.get_ticks_msec() / 1000.0


# -----------------------------------------------------------------------------
# Streams, variants, unknown ids
# -----------------------------------------------------------------------------

func _stream(name: StringName, dir := SFX_DIR) -> AudioStream:
	var key := dir + String(name)
	if _streams.has(key):
		return _streams[key]
	var s: AudioStream = null
	for ext in [".ogg", ".wav"]:
		var path: String = dir + String(name) + ext
		if ResourceLoader.exists(path):
			s = load(path)
			break
	if s and String(name).ends_with("_loop"):
		_make_loop(s)
	_streams[key] = s
	return s


func _make_loop(s: AudioStream) -> void:
	if s is AudioStreamOggVorbis:
		(s as AudioStreamOggVorbis).loop = true
	elif s is AudioStreamWAV:
		var w := s as AudioStreamWAV
		if w.loop_mode == AudioStreamWAV.LOOP_DISABLED:
			w.loop_mode = AudioStreamWAV.LOOP_FORWARD
			w.loop_begin = 0
			w.loop_end = int(w.get_length() * w.mix_rate)


## "chop_2" -> "chop" when "chop" is a variant group, else the id itself.
func _base_of(name: String) -> String:
	var cut := name.rfind("_")
	if cut > 0 and name.substr(cut + 1).is_valid_int():
		var base := name.substr(0, cut)
		if _has_file(base + "_1"):
			return base
	return name


func _has_file(name: String) -> bool:
	return ResourceLoader.exists(SFX_DIR + name + ".wav") or ResourceLoader.exists(SFX_DIR + name + ".ogg")


## Every stream an id can play (one, or a whole variant group). Empty if unknown.
func variants_of(name: StringName) -> Array:
	if _groups.has(name):
		return _groups[name]
	var base := _base_of(String(name))
	var out := []
	if _has_file(base + "_1"):
		for i in range(1, 17):
			var s := _stream(StringName("%s_%d" % [base, i]))
			if s == null:
				break
			out.push_back(s)
	else:
		var s2 := _stream(StringName(base))
		if s2:
			out.push_back(s2)
	_groups[name] = out
	_group_key[name] = StringName(base)
	return out


func has_sound(name: StringName) -> bool:
	return not variants_of(name).is_empty()


## The group id a request counts against (variants share one).
func group_of(name: StringName) -> StringName:
	variants_of(name)
	return _group_key.get(name, name)


## Picks a stream for an id: random variant, never the same one twice running.
func resolve(name: StringName) -> AudioStream:
	var vs := variants_of(name)
	if vs.is_empty():
		if not unknown_ids.has(name):
			unknown_ids[name] = true
			push_warning("Audio: no sound file for id '%s' (looked in %s)" % [name, SFX_DIR])
		return null
	if vs.size() == 1:
		return vs[0]
	var g := group_of(name)
	var last: int = _last_pick.get(g, -1)
	var i := rng.randi() % vs.size()
	if i == last:
		i = (i + 1 + rng.randi() % (vs.size() - 1)) % vs.size()
	_last_pick[g] = i
	return vs[i]


func _pitch_for(name: StringName) -> float:
	var spread := VARIANT_PITCH if variants_of(name).size() > 1 else PLAIN_PITCH
	return rng.randf_range(1.0 - spread, 1.0 + spread)


## A loop file played as a one-shot (play_at of "mop_loop") plays once.
func _as_oneshot(s: AudioStream) -> AudioStream:
	if _oneshot.has(s):
		return _oneshot[s]
	var c: AudioStream = s
	if s is AudioStreamWAV and (s as AudioStreamWAV).loop_mode != AudioStreamWAV.LOOP_DISABLED:
		c = s.duplicate()
		(c as AudioStreamWAV).loop_mode = AudioStreamWAV.LOOP_DISABLED
	elif s is AudioStreamOggVorbis and (s as AudioStreamOggVorbis).loop:
		c = s.duplicate()
		(c as AudioStreamOggVorbis).loop = false
	_oneshot[s] = c
	return c


# -----------------------------------------------------------------------------
# Same-sound limiter
# -----------------------------------------------------------------------------

func _sounding(g: StringName) -> Array:
	var keep := []
	for p in _voices.get(g, []):
		if is_instance_valid(p) and p.playing and p.get_meta(&"sid", &"") == g:
			keep.push_back(p)
	_voices[g] = keep
	return keep


## How many copies of a sound are playing now.
func active_count(name: StringName) -> int:
	return _sounding(group_of(name)).size()


## Decides whether a new copy may start; returns a player to steal (the
## oldest copy) when the sound is at its limit, null otherwise. Sets
## `ok` in the returned dictionary.
func _admit(g: StringName) -> Dictionary:
	var t := _now()
	if t - float(_last_start.get(g, -10.0)) < SAME_MIN_GAP:
		return {"ok": false}
	var live := _sounding(g)
	var limit: int = MAX_SAME_FOR.get(g, MAX_SAME)
	var steal: Node = null
	if live.size() >= limit:
		steal = live[0]
		for p in live:
			if float(p.get_meta(&"t", 0.0)) < float(steal.get_meta(&"t", 0.0)):
				steal = p
	return {"ok": true, "steal": steal}


func _started(p: Node, g: StringName) -> void:
	var t := _now()
	p.set_meta(&"sid", g)
	p.set_meta(&"t", t)
	_last_start[g] = t
	var live: Array = _voices.get(g, [])
	if not live.has(p):
		live.push_back(p)
	_voices[g] = live
	if DUCK_FOR.has(g):
		var d: Array = DUCK_FOR[g]
		duck(d[0], d[1])


# -----------------------------------------------------------------------------
# One-shots
# -----------------------------------------------------------------------------

## Plays a positional sound. On the authority it is mirrored to clients unless
## `local` is set.
func play_at(name: StringName, pos: Vector3, volume_db := 0.0, pitch := 1.0, local := false) -> void:
	if not local and Net.is_authority() and Net.is_online():
		Net.relay_sfx(name, pos, volume_db, pitch)
	var s := resolve(name)
	if s == null:
		return
	# One draw from the global RNG per play, exactly as before 1.0: seeded
	# game tests replay the same dice only if this stays put.
	var jitter := randf_range(0.99, 1.01)
	var g := group_of(name)
	var adm := _admit(g)
	if not adm["ok"]:
		return
	var p: AudioStreamPlayer3D = null
	if adm["steal"] is AudioStreamPlayer3D:
		p = adm["steal"]
	else:
		if adm["steal"] != null:
			adm["steal"].stop()  # the oldest copy was a UI one: free its slot
		p = _free_3d()
	p.stop()
	p.stream = _as_oneshot(s)
	p.global_position = pos
	p.volume_db = volume_db
	p.pitch_scale = pitch * _pitch_for(name) * jitter
	p.play()
	_started(p, g)


func _free_3d() -> AudioStreamPlayer3D:
	for i in _pool.size():
		var p := _pool[(_pool_i + i) % _pool.size()]
		if not p.playing:
			_pool_i = (_pool_i + i + 1) % _pool.size()
			return p
	var q := _pool[_pool_i]  # all busy: take the next in turn (the oldest, roughly)
	_pool_i = (_pool_i + 1) % _pool.size()
	return q


func play_ui(name: StringName, volume_db := 0.0) -> void:
	var s := resolve(name)
	if s == null:
		return
	var g := group_of(name)
	var adm := _admit(g)
	if not adm["ok"]:
		return
	var u: AudioStreamPlayer = null
	if adm["steal"] is AudioStreamPlayer:
		u = adm["steal"]
	elif adm["steal"] != null:
		adm["steal"].stop()
	if u == null:
		u = _ui_players[0]
		var oldest := INF
		for c in _ui_players:
			if not c.playing:
				u = c
				break
			if float(c.get_meta(&"t", 0.0)) < oldest:
				oldest = float(c.get_meta(&"t", 0.0))
				u = c
	u.stop()
	u.stream = _as_oneshot(s)
	u.volume_db = volume_db
	u.pitch_scale = _pitch_for(name) if variants_of(name).size() > 1 else 1.0
	u.play()
	_started(u, g)


# -----------------------------------------------------------------------------
# State-driven loops (run on every peer)
# -----------------------------------------------------------------------------

func loop(owner_node: Node3D, name: StringName, on: bool, volume_db := -4.0) -> void:
	if owner_node == null:
		return
	var key := "%d:%s" % [owner_node.get_instance_id(), name]
	var p: AudioStreamPlayer3D = _loops.get(key)
	if on:
		if p == null or not is_instance_valid(p):
			var s := resolve(name)
			if s == null:
				return
			_make_loop(s)
			p = AudioStreamPlayer3D.new()
			p.bus = &"SFX"
			p.stream = s
			p.unit_size = 7.0
			p.volume_db = volume_db
			p.panning_strength = 0.6
			owner_node.add_child(p)
			p.play()
			_loops[key] = p
			if name == &"alarm_loop":
				_alarm_loops += 1
		elif not p.playing:
			p.play()
	elif p != null:
		if is_instance_valid(p):
			p.queue_free()
		_loops.erase(key)
		if name == &"alarm_loop":
			_alarm_loops = maxi(0, _alarm_loops - 1)


func stop_all_loops() -> void:
	for k in _loops:
		var p = _loops[k]
		if is_instance_valid(p):
			p.queue_free()
	_loops.clear()
	_alarm_loops = 0


# -----------------------------------------------------------------------------
# Music
# -----------------------------------------------------------------------------

## Picks the music set for a place theme ("street", "train", "space").
## Called where the world starts; crossfades if stems are already playing.
func set_music_place(theme: String) -> void:
	if not PLACES.has(theme):
		theme = "street"
	if theme == music_place:
		return
	music_place = theme
	var st := music_state
	music_state = &""
	set_music_state(st)


func set_music_state(state: StringName) -> void:
	if state == &"closing":
		state = _closing_family()
	if state == music_state:
		return
	music_state = state
	for k in _target:
		_target[k] = 0.0
	var levels := {&"prep": 1, &"service": 2, &"rush": 3}
	if levels.has(state):
		for i in int(levels[state]):
			_target["%s_%s" % [music_place, STEMS[i]]] = 1.0
		_start_stems(music_place)
	match state:
		&"menu":
			_target["title"] = 1.0
		&"closing":
			play_sting(&"closing")
			_evening_at = _now() + 4.0
		&"results":
			_target["results"] = 1.0
		&"evening":
			_target["evening"] = 1.0
	if state != &"closing":
		_evening_at = -1.0
	for t in THEMES:
		var mp: AudioStreamPlayer = _music[t]
		if _target[t] > 0.0 and not mp.playing and mp.stream:
			mp.play()
	_update_bed()


## After service the day manager only says "closing"; the phase tells
## which of closing / results / evening it really is.
func _closing_family() -> StringName:
	match _phase:
		GameConst.Phase.RESULTS:
			return &"results"
		GameConst.Phase.EVENING:
			return &"evening"
	return &"closing"


func _on_phase_changed(phase: int) -> void:
	_phase = phase
	if music_state in [&"closing", &"results", &"evening"] and phase in [GameConst.Phase.CLOSING, GameConst.Phase.RESULTS, GameConst.Phase.EVENING]:
		set_music_state(&"closing")


## Stems of a set share one timeline: start all three together.
func _start_stems(place: String) -> void:
	var base: AudioStreamPlayer = _music["%s_base" % place]
	if base.playing:
		return
	for stem in STEMS:
		var mp: AudioStreamPlayer = _music["%s_%s" % [place, stem]]
		if mp.stream:
			mp.volume_db = -80.0
			mp.set_meta(&"lin", 0.0)
			mp.play(0.0)


## Plays a one-shot music sting ("closing", "milestone", "failure",
## "legendary") and holds the music down under it.
func play_sting(name: StringName, volume_db := 0.0) -> void:
	var id := String(name)
	if not id.begins_with("sting_"):
		id = "sting_" + id
	var s := _stream(StringName(id), MUSIC_DIR)
	if s == null:
		if not unknown_ids.has(StringName(id)):
			unknown_ids[StringName(id)] = true
			push_warning("Audio: no music sting '%s'" % id)
		return
	_sting.stop()
	_sting.stream = s
	_sting.volume_db = volume_db
	_sting.play()
	duck(-10.0, maxf(1.0, s.get_length() - 1.5))


## Pulls the music down by `db` for `seconds` (the deepest request wins).
func duck(db: float, seconds: float) -> void:
	var until := _now() + seconds
	if db < _duck_target or _now() >= _duck_until:
		_duck_target = db
	_duck_until = maxf(_duck_until, until)


## Current music ducking in dB (0 = none).
func duck_db() -> float:
	return _duck_db


## Wanted volume (0..1) of every music track: for tests and debugging.
func music_targets() -> Dictionary:
	return _target.duplicate()


func _update_bed() -> void:
	var want: Array = BEDS.get(music_place, [])
	var in_world := music_state in WORLD_STATES
	if want.is_empty() or not in_world:
		_bed_target = -80.0
		return
	var s := resolve(want[0])
	if s and _bed.stream != s:
		_make_loop(s)
		_bed.stream = s
		_bed.volume_db = -80.0
		_bed.play()
	elif s and not _bed.playing:
		_bed.play()
	_bed_target = want[1]


func _process(delta: float) -> void:
	var now := _now()
	if _evening_at >= 0.0 and now >= _evening_at and music_state == &"closing":
		_evening_at = -1.0
		_target["evening"] = 1.0
		var ev: AudioStreamPlayer = _music["evening"]
		if ev.stream and not ev.playing:
			ev.play()
	# ducking: alarms hold it down; one-off alerts for a moment
	var want_duck := 0.0
	if now < _duck_until:
		want_duck = _duck_target
	else:
		_duck_target = 0.0
	if _alarm_loops > 0:
		want_duck = minf(want_duck, ALARM_DUCK_DB)
	_duck_db = move_toward(_duck_db, want_duck, delta * (40.0 if want_duck < _duck_db else 8.0))
	for k in _music:
		var mp: AudioStreamPlayer = _music[k]
		var cur: float = mp.get_meta(&"lin", 0.0)
		var target: float = _target[k]
		var speed := 0.6 if target > cur else 0.45
		cur = move_toward(cur, target, delta * speed)
		mp.set_meta(&"lin", cur)
		mp.volume_db = linear_to_db(maxf(cur, 0.0001)) + _duck_db
		if cur <= 0.0005 and mp.playing and not String(k).ends_with("_groove") and not String(k).ends_with("_rush") \
				and not String(k).ends_with("_base"):
			mp.stop()
	# a set's stems stop together once all three are silent
	for place in PLACES:
		var all_quiet := true
		for stem in STEMS:
			var mp2: AudioStreamPlayer = _music["%s_%s" % [place, stem]]
			if _target["%s_%s" % [place, stem]] > 0.0 or float(mp2.get_meta(&"lin", 0.0)) > 0.0005:
				all_quiet = false
		if all_quiet:
			for stem in STEMS:
				var mp3: AudioStreamPlayer = _music["%s_%s" % [place, stem]]
				if mp3.playing:
					mp3.stop()
	_bed.volume_db = move_toward(_bed.volume_db, _bed_target, delta * 20.0)
	if _bed_target <= -79.0 and _bed.volume_db <= -79.0 and _bed.playing:
		_bed.stop()
	# Keep the listener on the camera's focus so panning follows the diorama.
	var cam := get_viewport().get_camera_3d()
	if cam:
		var focus: Vector3 = cam.focus_point() if cam.has_method("focus_point") else cam.global_position
		_listener.global_position = focus + Vector3(0, 7.0, 4.0)
		_listener.global_basis = cam.global_basis
		if not _listener.is_current():
			_listener.make_current()
