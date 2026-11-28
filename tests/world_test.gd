extends Node
## Headless test of package V2 (the world's look): effect pools stay
## bounded, the Morning Paper's weather comes and goes with the story, every
## place's hazard visuals start and stop with the hazard, "reduce flashing"
## calms everything that flickers, the camera keeps every player in view (1
## to 6 players, every place, at the start and fully grown), the edge
## markers only point at things off screen, item hatches are drawn with
## their walls, and the surroundings stay off the lot.
## Run: godot --headless --path . res://tests/world_test.tscn

const SLOT := "world_test"
const PLACES: Array[StringName] = [&"main_street", &"express", &"orbital"]

var failures := 0
var checks := 0
var main: Node
var w: GameWorld
var _log: Array[String] = []


func _ready() -> void:
	Saves.active_slot = SLOT
	Saves.delete()
	Settings.autosave = false
	Settings.set_value("quality_preset", "high")
	Settings.set_value("reduce_flashing", false)
	Engine.time_scale = 4.0
	# Frame the shots the way a 1600x900 window would (headless runs square).
	get_tree().root.size = Vector2i(1600, 900)
	main = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await get_tree().process_frame
	var only := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--only="):
			only = a.substr(7)
	for t in [&"pools", &"weather", &"flashing", &"edge_markers", &"hatches", &"hazards", &"camera"]:
		if only == "" or only == String(t):
			await call(StringName("t_" + String(t)))
	print("")
	print("==== %d checks, %d failures ====" % [checks, failures])
	for l in _log:
		print(l)
	Saves.delete()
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


func start(loc: StringName, fmt := &"diner") -> void:
	Saves.delete()
	main.start_offline(false, {"location": String(loc), "format": String(fmt)})
	await wait(0.6)
	w = GameWorld.current
	w.day.auto_open = false


# -----------------------------------------------------------------------------
# Effects
# -----------------------------------------------------------------------------

func t_pools() -> void:
	print("[effect pools]")
	await start(&"main_street")
	var fx := w.fx
	for i in 60:
		var p := Vector3(i % 10, 1.0, i / 10)
		fx.steam(p, 1.0, Color(1, 1, 1, 0.5), true)
		fx.smoke(p, 1.0, true)
		fx.dust(p, true)
		fx.sparks(p, true)
		fx.splash(p, Color(0.7, 0.8, 0.9, 0.8), true)
		fx.confetti(p, true)
		fx.popup_text(p, "+$1", Color.WHITE, true)
	var sizes := fx.pool_sizes()
	var ok := true
	for k in sizes:
		if int(sizes[k]) > fx.pool_cap(k):
			ok = false
	check(ok and not sizes.is_empty(), "every emitter pool stays within its cap: %s" % str(sizes))
	var made := fx.made
	var nodes := w.effects_root.get_child_count()
	for i in 200:
		fx.steam(Vector3(i % 7, 1, 0), 1.0, Color(1, 1, 1, 0.5), true)
		fx.smoke(Vector3(0, 1, i % 5), 1.0, true)
		fx.dust(Vector3(i % 3, 0, 0), true)
		fx.popup_text(Vector3.ZERO, "Hi", Color.WHITE, true)
	check(fx.made == made, "a busy kitchen makes no new emitters or labels once warm (%d made)" % fx.made)
	check(w.effects_root.get_child_count() <= nodes, "and the effects node doesn't grow (%d)" % w.effects_root.get_child_count())
	var high := fx.pool_cap(&"smoke")
	Settings.set_value("quality_preset", "low")
	check(fx.pool_cap(&"smoke") < high and WorldLook.detail_level() == 1, "Low gets smaller pools (%d < %d) and broad surface detail only" % [fx.pool_cap(&"smoke"), high])
	check(int(Models.mat_main().get_shader_parameter(&"detail_level")) == 1, "the shared material follows the preset")
	Settings.set_value("quality_preset", "high")
	check(int(Models.mat_main().get_shader_parameter(&"detail_level")) == 2, "and back to full detail on High")


# -----------------------------------------------------------------------------
# Weather
# -----------------------------------------------------------------------------

func _story(id: String) -> void:
	w.day.paper = {"offers": [{"id": id, "kind": "Weather", "title": id, "text": "", "fx": {}}], "pick": 0} if id != "" else {}


func _weather() -> Weather:
	for n in w.effects_root.get_children():
		if n is Ambience:
			return (n as Ambience).weather
	return null


func t_weather() -> void:
	print("[weather]")
	await start(&"main_street")
	var wx := _weather()
	check(wx != null and wx.kind == "" and not wx.is_raining(), "an ordinary day: no weather")
	_story("rain")
	await wait(1.0)
	check(wx.kind == "rain" and wx.is_raining() and w.lighting.weather == "rain", "the paper's rain story brings rain")
	check(wx._roofs != null and wx._roofs.get_child_count() >= 3, "with a dry roof over each room (%d)" % (wx._roofs.get_child_count() if wx._roofs else 0))
	await wait(3.0)
	check(wx.wet > 0.2 and float(Models.mat_main().get_shader_parameter(&"wetness")) > 0.2, "the ground is getting wet (%.2f)" % wx.wet)
	check(w.lighting.rain_k > 0.3 and w.lighting.sun.light_energy < 1.3, "and the light goes grey (sun %.2f)" % w.lighting.sun.light_energy)
	_story("")
	await wait(1.0)
	check(wx.kind == "" and not wx.is_raining(), "no story, no rain")
	_story("heat")
	await wait(1.0)
	check(wx.kind == "heat" and wx.has_shimmer() and not wx.is_raining(), "a heatwave shimmers over the street")
	await wait(3.0)
	check(w.lighting.heat_k > 0.3, "with harsher light (%.2f)" % w.lighting.heat_k)
	w.day.phase = GameConst.Phase.EVENING
	await wait(1.0)
	check(wx.kind == "" and not wx.has_shimmer(), "the weather ends with the day")
	w.day.phase = GameConst.Phase.MORNING
	_story("")
	await start(&"orbital")
	wx = _weather()
	_story("rain")
	await wait(1.0)
	check(wx.kind == "" and not wx.is_raining(), "no rain in orbit")
	_story("")


# -----------------------------------------------------------------------------
# Reduce flashing
# -----------------------------------------------------------------------------

func _fire_energy_spread(fire: FireFX) -> float:
	var lo := INF
	var hi := -INF
	for i in 24:
		await get_tree().process_frame
		lo = minf(lo, fire._light.light_energy)
		hi = maxf(hi, fire._light.light_energy)
	return (hi - lo) / maxf(hi, 0.001)


func t_flashing() -> void:
	print("[reduce flashing]")
	await start(&"main_street")
	Engine.time_scale = 1.0
	Settings.set_value("reduce_flashing", false)
	var fire := FireFX.new()
	fire.intensity = 1.0
	w.effects_root.add_child(fire)
	fire.position = Vector3(12, 0.85, 2)
	var lively := await _fire_energy_spread(fire)
	check(lively > 0.12, "a fire's light flickers (%.0f%%)" % (lively * 100.0))
	fire.queue_free()
	Settings.set_value("reduce_flashing", true)
	var calm := FireFX.new()
	calm.intensity = 1.0
	w.effects_root.add_child(calm)
	calm.position = Vector3(12, 0.85, 2)
	var gentle := await _fire_energy_spread(calm)
	check(gentle < 0.06 and float(calm._flame_mats[0].get_shader_parameter(&"flicker_speed")) < 0.5, "with reduced flashing it only swells gently (%.0f%%)" % (gentle * 100.0))
	calm.queue_free()
	# A tunnel's lamps hold steady.
	w.builder.set_dark(0.85)
	var es: Array[float] = []
	for i in 6:
		w.builder.set_light_level(1.0, 0.0, 0.0)
		es.push_back(w.builder.room_lights[0].light_energy)
		await wait(0.03)
	check(es.max() - es.min() < 0.001 and es[0] > 0.5, "lamps in a tunnel hold steady (%.2f)" % es[0])
	w.builder.set_dark(0.0)
	# The opening flash is skipped.
	w.lighting.env.adjustment_brightness = 1.0
	w.lighting.flash_open()
	check(is_equal_approx(w.lighting.env.adjustment_brightness, 1.0), "no flash when the restaurant opens")
	Settings.set_value("reduce_flashing", false)
	Engine.time_scale = 4.0


# -----------------------------------------------------------------------------
# Off-screen markers
# -----------------------------------------------------------------------------

func t_edge_markers() -> void:
	print("[edge markers]")
	await start(&"express")
	var cam := w.camera
	cam.overview = false
	cam.frame_now()
	await get_tree().process_frame
	var p0: PlayerCharacter = w.players()[0]
	var near := p0.global_position + Vector3(0.5, 0.9, 0.0)
	var far := Vector3(w.grid.lot.end.x - 2.0, 0.9, 3.0)
	check(cam.sees(near) and not cam.sees(far), "the far end of the train is off screen (the camera follows the player)")
	var fire := FireFX.new()
	fire.intensity = 1.0
	w.effects_root.add_child(fire)
	fire.global_position = far
	var kinds := w.fx.edge_markers().map(func(m): return m["kind"])
	check(&"fire" in kinds, "a fire off screen gets an arrow at the edge")
	var m0: Dictionary = w.fx.edge_markers()[0] if not w.fx.edge_markers().is_empty() else {}
	var vp := cam.get_viewport().get_visible_rect().size
	check(not m0.is_empty() and (m0["at"] as Vector2).x > vp.x * 0.75, "on the side it is on (x %.0f of %.0f)" % [(m0.get("at", Vector2.ZERO) as Vector2).x, vp.x])
	fire.global_position = near
	check(w.fx.edge_markers().is_empty(), "a fire in view gets none")
	fire.queue_free()
	await get_tree().process_frame
	w.fx.alert(far, &"walkout", 5.0, true)
	w.fx.alert(near, &"jam", 5.0, true)
	kinds = w.fx.edge_markers().map(func(m): return m["kind"])
	check(&"walkout" in kinds and not &"jam" in kinds, "a walkout off screen is marked, a jam in view is not (%s)" % str(kinds))
	w.fx.alerts.clear()
	check(w.fx.edge_markers().is_empty(), "markers go when the alerts do")


# -----------------------------------------------------------------------------
# Item hatches
# -----------------------------------------------------------------------------

func t_hatches() -> void:
	print("[item hatches]")
	await start(&"main_street")
	var g := w.grid
	# The wall between the dining room and the kitchen.
	var pair := []
	for z in range(1, 8):
		var a := Vector2i(8, z)
		var b := Vector2i(9, z)
		if g.wall_between(a, b) and g.opening_type(a, b) == "":
			pair = [a, b]
			break
	check(not pair.is_empty(), "found a wall for a hatch")
	if pair.is_empty():
		return
	g.set_hatch(pair[0], pair[1], true)
	var root := w.builder.hatch_root()
	check(root != null and root.get_child_count() == 1 and w.machines.hatch_root() == root, "the builder draws the hatch with its wall (the machines see it too)")
	var m := root.get_child(0) as Node3D if root and root.get_child_count() > 0 else null
	check(m != null and absf(m.rotation.y - PI * 0.5) < 0.01, "turned to sit in a wall that runs north-south")
	g.set_opening(pair[0], pair[1], "door")
	check(w.builder.hatch_root().get_child_count() == 0, "knocking the wall through takes the hatch away")
	g.set_opening(pair[0], pair[1], "")
	g.set_hatch(pair[0], pair[1], false)


# -----------------------------------------------------------------------------
# Hazards
# -----------------------------------------------------------------------------

func hz() -> PlaceHazards:
	return w.disasters.hazards


func _until(phase: int, limit := 60.0) -> void:
	var t := 0.0
	while hz().phase != phase and t < limit:
		await wait(0.25)
		t += 0.25


func t_hazards() -> void:
	print("[hazard visuals]")
	await start(&"main_street")
	var sl := w.theme_node as StreetLife
	check(hz().start(&"traffic_jam"), "traffic jam")
	check(sl._jam.size() >= 4, "cars queue as it's announced")
	await _until(PlaceHazards.Phase.ACTIVE)
	hz().left = 0.1
	await _until(PlaceHazards.Phase.NONE)
	await wait(14.0)
	check(sl._jam.is_empty(), "and drive off after")
	check(hz().start(&"power_dip"), "power dip")
	check(sl._flicker, "the street lights flicker first")
	await _until(PlaceHazards.Phase.ACTIVE)
	check(w.builder.power_dim > 0.0, "the lights dim")
	await _until(PlaceHazards.Phase.NONE)
	check(w.builder.power_dim == 0.0 and not sl._flicker, "and come back")
	await start(&"express")
	var tl := w.theme_node as TrainLine
	w.debug_command("start_service", [])
	await wait(TrainLine.SLIDE_TIME + 1.0)
	check(hz().start(&"tunnel"), "tunnel")
	await _until(PlaceHazards.Phase.ACTIVE)
	await wait(1.0)
	check(w.builder.dark > 0.5 and w.lighting.dark_k > 0.3 and w.lighting.sun.light_energy < 0.6, "in the tunnel the daylight goes out (sun %.2f)" % w.lighting.sun.light_energy)
	check(w.builder.room_lights[0].light_energy > 0.6, "and the lamps carry the cars (%.2f)" % w.builder.room_lights[0].light_energy)
	await _until(PlaceHazards.Phase.NONE)
	await wait(2.0)
	check(w.builder.dark == 0.0 and w.lighting.dark_k < 0.05, "daylight again after")
	check(hz().start(&"rough_track"), "rough track")
	await wait(0.3)
	check(tl._board != null, "a warning board comes up the line")
	await _until(PlaceHazards.Phase.NONE)
	await wait(3.0)
	check(tl._board == null, "and is gone after")
	await start(&"orbital")
	var so := w.theme_node as SpaceOrbit
	check(hz().start(&"gravity_hiccup"), "gravity hiccup")
	check(not so._beacons.is_empty(), "beacons flash")
	await _until(PlaceHazards.Phase.NONE)
	check(so._beacons.is_empty(), "and go out after")
	check(hz().start(&"solar_flare"), "solar flare")
	await _until(PlaceHazards.Phase.ACTIVE)
	check(so._flare != null, "the flare glows")
	await _until(PlaceHazards.Phase.NONE)
	await wait(6.0)
	check(so._flare == null, "and fades away")


# -----------------------------------------------------------------------------
# Camera framing
# -----------------------------------------------------------------------------

## Spreads the players over the building: the first ones at opposite
## corners (the hardest case), the rest scattered.
func _spread_players(n: int, rng: RandomNumberGenerator) -> void:
	while w.players().size() < n:
		w.add_local_player(Inputs.PAD_BASE + w.players().size())
	var cells: Array[Vector2i] = []
	for r in w.grid.rooms:
		var rr: Rect2i = r["rect"]
		for x in range(rr.position.x, rr.end.x):
			for z in range(rr.position.y, rr.end.y):
				cells.push_back(Vector2i(x, z))
	cells.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return a.x + a.y < b.x + b.y)
	var ps := w.players()
	for i in ps.size():
		var c: Vector2i
		if i == 0:
			c = cells[0]
		elif i == 1:
			c = cells[cells.size() - 1]
		else:
			c = cells[rng.randi_range(0, cells.size() - 1)]
		(ps[i] as PlayerCharacter).global_position = GameConst.cell_center(c)


func _all_seen(n: int) -> int:
	var off := 0
	for p in w.players().slice(0, n):
		var at := (p as Node3D).global_position
		if not w.camera.sees(at + Vector3(0, 0.1, 0)) or not w.camera.sees(at + Vector3(0, 1.6, 0)):
			off += 1
	return off


func t_camera() -> void:
	print("[camera framing]")
	for loc in PLACES:
		await start(loc)
		for grown in [false, true]:
			if grown:
				w.day.day = 30
				w.economy.reputation = 5.0
				w.economy.money = 99999.0
				for id in w.location.expansions:
					w.build.buy_expansion(id)
				await wait(0.3)
			var rng := RandomNumberGenerator.new()
			rng.seed = 7
			var worst := 0
			# One player alone: close enough that people read (a person at
			# least 8% of the screen tall), however big the place.
			var p0 := w.players()[0] as PlayerCharacter
			p0.global_position = GameConst.cell_center(w.grid.kitchen_cells()[0])
			w.camera.targets.assign([p0])
			w.camera.frame_now()
			var vh := w.camera.get_viewport().get_visible_rect().size.y
			var tall := (w.camera.unproject_position(p0.global_position) - w.camera.unproject_position(p0.global_position + Vector3(0, 1.6, 0))).length() / vh
			check(tall >= 0.08, "%s%s: one player is followed closely (%.0f%% of the screen tall, %.1f m away)" % [loc, " grown" if grown else "", tall * 100.0, w.camera.distance()])
			for n in range(1, 7):
				_spread_players(n, rng)
				for p in w.players():
					(p as PlayerCharacter).input_override = true
				w.camera.targets.assign(w.players().slice(0, n))
				w.camera.frame_now()
				var off := _all_seen(n)
				worst = maxi(worst, off)
			check(worst == 0, "%s%s: 1 to 6 players, everyone stays in view (%d off)" % [loc, " grown" if grown else "", worst])
			# The overview still frames the whole place.
			w.camera.overview = true
			w.camera.frame_now()
			var b := Rect2(w.grid.building_bounds())
			var corners := 0
			for c in [b.position, Vector2(b.end.x, b.position.y), Vector2(b.position.x, b.end.y), b.end]:
				if w.camera.sees(Vector3(c.x, 0, c.y), -2.0):
					corners += 1
			check(corners == 4, "%s%s: the overview frames the whole place (%d corners)" % [loc, " grown" if grown else "", corners])
			w.camera.overview = false
			# The surroundings stay off the lot (where the building may grow).
			var bad := 0
			for n2 in w.effects_root.get_children():
				if n2 is Ambience:
					for c2 in n2.get_children():
						if c2 is Surroundings:
							for r in (c2 as Surroundings).footprints:
								if r.intersects(Rect2(w.grid.lot).grow(-0.05)):
									bad += 1
			check(bad == 0, "%s%s: no house, tree or lamp of the surroundings on the lot (%d)" % [loc, " grown" if grown else "", bad])
	# The camera eases: a step inside the dead zone doesn't move it.
	var cam := w.camera
	var p0 := w.players()[0] as Node3D
	for p in w.players():
		if p != p0:
			(p as Node3D).global_position = p0.global_position
	cam.frame_now()
	var before := cam.focus_point()
	p0.global_position += Vector3(0.4, 0, 0)
	for i in 10:
		await get_tree().process_frame
	check(cam.focus_point().distance_to(before) < 0.01, "a small step stays inside the dead zone")
	p0.global_position += Vector3(5.0, 0, 0)
	await get_tree().process_frame
	var step := cam.focus_point().distance_to(before)
	check(step < 0.6, "a big move starts gently (%.2f m in one frame)" % step)
