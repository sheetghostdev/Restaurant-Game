extends Node
## Dev tool: boots the game, optionally runs a scripted scenario, and saves
## screenshots. Used for visual checks in CI-like environments.
## Run: godot --path . res://tools/dev/shot_runner.tscn -- --shot=out.png [--delay=3] [--scenario=name]
##      [--closeup] [--players=N] [--at=x,z] [--menu] [--dump-icons]
##      [--quality=low|medium|high|ultra]   (default high; never saved)
##      [--set=key=value]   (repeatable) override one setting after the preset, e.g. --set=msaa=2 --set=fxaa=false
##      [--win=1280x800] [--ui=1.4]   window size and interface scale
##      [--settings=N] open settings tab N (0 Display .. 5 Comfort), in the title menu or the pause menu
##      [--scenario=prep|prep_folded|pause] [--results-end]   # hook: V3 (the Today panel open or folded,
##      the pause menu, the results with the story told; --win=WxH now sizes the window too)

const TestUtil := preload("res://tests/test_util.gd")   # hook: C2 (free floor for the menu2 scenario)

var shot_path := "user://shot.png"
var delay := 3.0
var scenario := ""
var quality := "high"
var main: Node


func _ready() -> void:
	LoadingScreen.enabled = false   # hook: Q1 (scenarios time themselves from start_offline)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shot="):
			shot_path = a.substr(7)
		elif a.begins_with("--delay="):
			delay = float(a.substr(8))
		elif a.begins_with("--scenario="):
			scenario = a.substr(11)
		elif a.begins_with("--quality="):
			quality = a.substr(10)
		elif a.begins_with("--win="):
			var wh := a.substr(6).split("x")
			Settings.autosave = false   # hook: V3 (the window setting would put the size back)
			Settings.set_value("window_mode", 0)   # hook: V3
			Settings.set_value("resolution", Vector2i(int(wh[0]), int(wh[1])))   # hook: V3
			get_window().size = Vector2i(int(wh[0]), int(wh[1]))
		elif a.begins_with("--ui="):
			Settings.autosave = false
			Settings.set_value("ui_scale", float(a.substr(5)))
	# Pictures always use a named quality preset (so they compare), and the
	# player's saved settings are left alone.
	Settings.autosave = false
	Settings.set_value("quality_preset", quality)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--set="):
			var kv := a.substr(6).split("=")
			if kv.size() == 2:
				Settings.set_value(kv[0], _parse_value(kv[1]))
	main = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	if not "--menu" in OS.get_cmdline_user_args():
		await get_tree().process_frame
		main.start_offline(false, main.setup_from_args())
	await get_tree().create_timer(0.5).timeout
	if "--newgame" in OS.get_cmdline_user_args() and main.menu:
		main.menu._new_game()
		var setup: Dictionary = main.setup_from_args()
		if setup.has("location"):
			main.menu._new_panel._pick_location(StringName(setup["location"]))
		if setup.has("format"):
			main.menu._new_panel._pick_format(StringName(setup["format"]))
	if "--profile" in OS.get_cmdline_user_args() and main.menu:   # hook: P1
		_seed_profile()   # hook: P1
		main.menu.show_profile(true)   # hook: P1
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--players=") and _world():
			var n := int(a.substr(10))
			for i in range(1, n):
				var pl := _world().add_local_player(Inputs.PAD_BASE + i)
				pl.global_position = Vector3(10.5 + i * 1.2, 0, 5.0)
	for a in OS.get_cmdline_user_args():
		# --expand=a,b builds expansions first (money provided).
		if a.begins_with("--expand=") and _world():
			_world().economy.earn(9000.0, "shot")  # hook: L1
			_world().day.day = 30  # hook: L1 (the last steps of growth unlock late)
			_world().economy.reputation = 5.0  # hook: L1
			for id in a.substr(9).split(","):
				_world().build.buy_expansion(StringName(id))
			await get_tree().create_timer(0.5).timeout
	await _run_scenario()
	for a in OS.get_cmdline_user_args():
		# --hazard=id[:seconds] starts one of the place's hazards, then waits. # hook: L1
		if a.begins_with("--hazard=") and _world():  # hook: L1
			var hz := a.substr(9).split(":")  # hook: L1
			_world().disasters.hazards.start(StringName(hz[0]))  # hook: L1
			if hz.size() > 1 and hz[1] == "active":   # V2: however slow the frames, catch it biting
				var t0 := Time.get_ticks_msec()
				while _world().disasters.hazards.phase != PlaceHazards.Phase.ACTIVE and Time.get_ticks_msec() - t0 < 120000:
					await get_tree().process_frame
				await get_tree().create_timer(2.5).timeout
				continue
			await get_tree().create_timer(float(hz[1]) if hz.size() > 1 else 8.0).timeout  # hook: L1
	for a in OS.get_cmdline_user_args():
		# --at=x,z moves the first player (and so the camera focus) there.
		if a.begins_with("--at=") and _world():
			var xz := a.substr(5).split(",")
			_world().players()[0].global_position = Vector3(float(xz[0]), 0, float(xz[1]))
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--settings="):
			var panel: SettingsPanel = null
			if _world():
				_world().hud.pause_menu.open()
				_world().hud.pause_menu._toggle_settings()
				panel = _world().hud.pause_menu._settings
			elif main.menu:
				main.menu._show_settings(true)
				panel = main.menu._settings
			if panel:
				panel._show_tab(int(a.substr(11)))
				panel.focus_first()
	if "--learn-all" in OS.get_cmdline_user_args() and _world():   # hook: C2 (every cookbook dish on the menu)
		var lw := _world()
		lw.format.menu_cap = 16
		lw.day.day = 30
		lw.economy.reputation = 5.0
		lw.economy.earn(9000.0, "shot")
		for id in lw.format.cookbook:
			lw.orders.learn(id)
			lw.orders.set_on_menu(id, true)
	if "--recipes" in OS.get_cmdline_user_args() and _world():
		_world().hud.recipe_book.open()
		for a in OS.get_cmdline_user_args():   # hook: C2 (--page=N shows that page)
			if a.begins_with("--page="):
				_world().hud.recipe_book.page = int(a.substr(7))
				_world().hud.recipe_book._rebuild()
	for a in OS.get_cmdline_user_args():
		# --story=rain|heat: today's paper ran that story (V2: weather).
		if a.begins_with("--story=") and _world():
			_world().day.paper = {"offers": [{"id": a.substr(8), "kind": "Weather", "title": a.substr(8), "text": "", "fx": {}}], "pick": 0}
			await get_tree().create_timer(6.0).timeout
	if "--overview" in OS.get_cmdline_user_args() and _world():
		_world().camera.overview = true
	if "--closeup" in OS.get_cmdline_user_args() and _world():
		_world().camera.zoom_bias = -0.35
		_world().camera.player_focus = 0.9
	await get_tree().create_timer(delay).timeout
	if "--results-end" in OS.get_cmdline_user_args() and _world():   # hook: V3 (the results with the story told)
		_world().hud.results._finish_anim()   # hook: V3
		await get_tree().create_timer(0.6).timeout   # hook: V3
	if "--perf" in OS.get_cmdline_user_args():
		# V2: what the frame costs to draw (the same busy scene per preset).
		var dc := 0.0
		var pr := 0.0
		for i in 3:
			await RenderingServer.frame_post_draw
		for i in 20:
			await RenderingServer.frame_post_draw
			dc += Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
			pr += Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)
		print("PERF quality=%s draw_calls=%.0f primitives=%.0f" % [quality, dc / 20.0, pr / 20.0])
	_report_bad_transforms(get_tree().root)
	if "--dump-icons" in OS.get_cmdline_user_args() and IconRenderer.instance:
		for k in IconRenderer.instance._cache:
			var tex: Texture2D = IconRenderer.instance._cache[k]
			tex.get_image().save_png(shot_path.get_base_dir().path_join("icon_%s.png" % String(k).replace(":", "_")))
	await _shot(shot_path)
	get_tree().quit()


## "true"/"false", whole numbers and decimals; anything else stays text.
func _parse_value(v: String) -> Variant:
	if v == "true" or v == "false":
		return v == "true"
	if v.is_valid_int():
		return int(v)
	if v.is_valid_float():
		return float(v)
	return v


func _shot(path: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(path)
	print("saved ", path)


func _world() -> GameWorld:
	return GameWorld.current


func _run_scenario() -> void:
	var w := _world()
	if w == null:
		return
	match scenario:
		"service":
			w.debug_command("start_service", [])
			for a in ["family", "work_crew", "regular_folks", "regular_folks"]:
				w.customers.spawn_group(Content.archetype(StringName(a)), true)
			await get_tree().create_timer(9.0).timeout
		"decor":
			# Decor and a waiting bench in the dining room, with guests on it.
			var spots := []
			for y in range(0, 20):
				for x in range(0, 20):
					var c := Vector2i(x, y)
					if w.grid.is_customer_area(c) and w.grid.fixture_at(c) == null:
						spots.push_back(c)
			var k := 0
			for id in [&"waiting_bench", &"rug", &"painting", &"jukebox", &"plant_pot", &"sprinkler"]:
				while k < spots.size() and not w.grid.can_place(spots[k], Content.fixture(id)):
					k += 1
				if k < spots.size():
					w.spawn_fixture(id, spots[k], 0)
					k += 2
			w.debug_command("start_service", [])
			for c in w.customers.clusters():
				for t in c["tables"]:
					w.customers._reserved[t] = null
			for a in ["family", "regular_folks"]:
				w.customers.spawn_group(Content.archetype(StringName(a)), true)
			await get_tree().create_timer(14.0).timeout
		"kitchen":
			_stage_kitchen(w)
		"menu2":
			# The Pizza Parlor's or the Bar's new appliances at work (package C2).
			_stage_menu2(w)
			await get_tree().create_timer(2.0).timeout
		"machines":
			# A small factory in the kitchen (package A1's parts).
			_stage_machines(w)
			Engine.time_scale = 3.0
			await get_tree().create_timer(9.0).timeout
			Engine.time_scale = 1.0
		"factory", "parts":   # hook: A2 (a burger line ending in an assembler; every new part)
			_stage_factory(w) if scenario == "factory" else _stage_parts(w)   # hook: A2
			Engine.time_scale = 3.0   # hook: A2
			await get_tree().create_timer(14.0).timeout   # hook: A2
			Engine.time_scale = 1.0   # hook: A2
		"serving":   # hook: A3
			await _stage_serving(w)   # hook: A3
		"autodiner":   # hook: X1 (the Main Street restaurant that runs itself)
			await _stage_autodiner(w)   # hook: X1
		"train_stop":
			# Service, fast-forwarded to the first station with the market open.
			Engine.time_scale = 4.0
			w.debug_command("start_service", [])
			await get_tree().create_timer(7.0).timeout
			w.day.elapsed = w.format.service_seconds * TrainLine.STOP_AT[0]
			await get_tree().create_timer(8.0).timeout
			Engine.time_scale = 1.0
		"target":
			_stage_kitchen(w)
			var pl: PlayerCharacter = w.players()[0]
			pl.input_override = true
			pl.global_position = Vector3(11.5, 0, 4.55)
			pl.rotation.y = PI
			pl.facing = Vector3(0, 0, -1)
		"dining":
			Engine.time_scale = 3.0
			w.debug_command("start_service", [])
			var groups := []
			for a in ["family", "work_crew", "business", "regular_folks"]:
				groups.push_back(w.customers.spawn_group(Content.archetype(StringName(a)), true))
			var t := 0.0
			while t < 40.0:
				await get_tree().create_timer(0.5).timeout
				t += 0.5
				var ready := 0
				for g in groups:
					if g and g.state == CustomerGroup.State.READY:
						g.take_order(w.players()[0])
					if g and g.state >= CustomerGroup.State.WAITING_FOOD:
						ready += 1
				if ready == groups.size():
					break
			# Serve half the orders so some guests eat while others wait.
			var k := 0
			for g in groups:
				if g == null:
					continue
				for m in g.members:
					k += 1
					if k % 2 == 0:
						continue
					for o in m.orders:
						var r := Content.recipe(o["recipe"])
						var contents := []
						for id in r.required + o.get("extras", []):
							var d := Content.item(id)
							var ck := 0.0
							if d.cook_profile:
								ck = (d.cook_profile.stage_ends[d.cook_profile.perfect_stage - 1] + d.cook_profile.stage_ends[d.cook_profile.perfect_stage]) * 0.5
							contents.push_back({"id": String(id), "ck": ck})
						var dish: DishItem = w.spawn_item(&"dishware", {"p": 0 if r.container == "mug" else 1, "m": 1 if r.container == "mug" else 0, "c": contents})
						var pl: PlayerCharacter = w.players()[0]
						pl.hold(dish)
						if not g.serve(pl, dish, m.seat_table):
							w.despawn(pl.take_held())
			Engine.time_scale = 1.0
			w.players()[0].global_position = Vector3(4.5, 0, 4.5)
			if "--holding" in OS.get_cmdline_user_args():
				# Hold exactly what someone is still waiting for (shows the highlight).
				for g in groups:
					for m in g.members if g else []:
						for o in m.orders:
							if o.get("served", false):
								continue
							var r2 := Content.recipe(o["recipe"])
							var cc := []
							for id in r2.required + o.get("extras", []):
								var d2 := Content.item(id)
								var ck2 := 0.0
								if d2.cook_profile:
									ck2 = (d2.cook_profile.stage_ends[d2.cook_profile.perfect_stage - 1] + d2.cook_profile.stage_ends[d2.cook_profile.perfect_stage]) * 0.5
								cc.push_back({"id": String(id), "ck": ck2})
							if not w.players()[0].held():
								w.players()[0].hold(w.spawn_item(&"dishware", {"p": 0 if r2.container == "mug" else 1, "m": 1 if r2.container == "mug" else 0, "c": cc}))
		"results", "evening":
			w.debug_command("start_service", [])
			w.debug_command("end_service", [])
			await get_tree().create_timer(0.3).timeout
			w.debug_command("end_service", [])
			await get_tree().create_timer(0.5).timeout
			if scenario == "evening":
				w.debug_command("end_service", [])
				await get_tree().create_timer(4.0).timeout
		"milestone", "results_career", "results_final":   # hook: P1
			await _career_scenario(w)
		"legendary":   # hook: P1
			Profile.use_path("user://shot_profile.json")
			var m := Career.milestone("legendary").duplicate()
			m["name"] = w.restaurant_name
			Career.show_milestone(m)
		"fire":
			w.debug_command("start_service", [])
			(w.grid.fixtures_of(&"grill")[0].get_component("Flammable") as Flammable).ignite()
			w.disasters.trigger(&"pipe_leak")
			w.disasters.trigger(&"dishwasher_breakdown")
			var p: PlayerCharacter = w.players()[0]
			var ext: Fixture = w.grid.fixtures_of(&"extinguisher_station")[0]
			p.hold(ext.primary_slot().take())
			p.global_position = Vector3(12.4, 0, 2.2)
			p.rotation.y = PI
			p.facing = Vector3(0, 0, -1)
		"blaze":
			# V2: a kitchen fire that has had time to take hold, the crew
			# rushing over, a spill and a broken dishwasher sparking.
			w.debug_command("start_service", [])
			var fl := w.grid.fixtures_of(&"grill")[0].get_component("Flammable") as Flammable
			fl.ignite()
			fl.intensity = 0.95
			w.disasters.trigger(&"dishwasher_breakdown")
			w.disasters.trigger(&"pipe_leak")
			var pl0: PlayerCharacter = w.players()[0]
			pl0.global_position = Vector3(12.0, 0, 3.6)
			for i in 2:
				var pl := w.add_local_player(Inputs.PAD_BASE + 1 + i)
				pl.global_position = Vector3(10.5 + i * 2.6, 0, 5.2)
			await get_tree().create_timer(5.0).timeout
		"expanded":
			w.economy.earn(5000.0, "shot")
			for e in [&"patio", &"dining_annex", &"dish_room", &"walk_in_cooler"]:
				w.build.buy_expansion(e)
			w.staff.hire(&"dish_hand")
			w.staff.hire(&"stocker")
			await get_tree().create_timer(1.0).timeout
		"characters", "crowd":   # hook: V1
			await _stage_characters(w)
		"paper", "paper_picked":
			# Day 2's morning paper (and, for paper_picked, the first story run).
			w.day.day = 2
			w.day._begin_morning(false)
			await get_tree().create_timer(1.0).timeout
			if scenario == "paper_picked":
				w.day.choose_headline(0)
		"prep", "prep_folded":   # hook: V3 (the morning HUD: the Today panel open, or folded to its strip)
			Events.notify("Opening stock: on the house!", &"tip")   # hook: V3
			await get_tree().create_timer(0.5).timeout   # hook: V3
			if scenario == "prep_folded":   # hook: V3
				w.hud.open_today(false)   # hook: V3
				Events.notify("The fridge door is open.", &"warning")   # hook: V3
		"pause":   # hook: V3 (the pause menu, with whoever is playing)
			await get_tree().create_timer(0.5).timeout   # hook: V3 (the player cards first)
			w.hud.pause_menu.open()   # hook: V3
		"guide", "tipslog", "checklist", "kitchen_tools":   # hook: T1
			await _teaching_scenario(w)   # hook: T1
		"catalog":
			var p2: PlayerCharacter = w.players()[0]
			# --tab=upgrades|workshop|... opens that tab; --bought shows a
			# restaurant a few days in, with some upgrades and plans owned.
			var tab := ""
			for a in OS.get_cmdline_user_args():
				if a.begins_with("--tab="):
					tab = a.substr(6)
			if "--bought" in OS.get_cmdline_user_args():
				w.day.day = 3
				w.economy.reputation = 1.6
				w.economy.earn(3000.0, "shot")
				for id in ["sharp_knives", "sharp_knives", "hot_burners", "more_plates", "warm_welcome"]:
					w.build.buy_upgrade(StringName(id))
				w.build.buy_blueprint(&"bp_conveyor")
				w.build.buy_upgrade(&"belt_gearbox")
				w.economy.money = 420.0
			# hook: U1: --late shows a restaurant on day 18 with a good crew:
			# most plans and several upgrade levels owned, some money to spend.
			# --day=, --stars= and --money= override the state.
			if "--late" in OS.get_cmdline_user_args():
				w.day.day = 18
				w.career.best_stars = 3.6
				w.economy.reputation = 3.6
				w.economy.money = 100000.0
				for pass_n in 5:
					for b in Content.sorted_values(Content.blueprints):
						if (b as BlueprintDef).price < 400.0 and w.build.blueprint_offered(b):
							w.build.buy_blueprint(b.id)
				for id in ["sharp_knives", "sharp_knives", "sharp_knives", "hot_burners", "hot_burners", "warm_welcome", "warm_welcome", "smart_uniforms",
						"staff_training", "staff_training", "belt_gearbox", "belt_gearbox", "servo_motors", "loyalty_card", "loyalty_card", "ice_packs",
						"ice_packs", "ice_packs", "fire_safe_hoods", "fire_safe_hoods", "pro_toolkit", "big_bin_bags", "big_bin_bags", "big_bin_bags"]:
					w.build.buy_upgrade(StringName(id))
				w.economy.money = 640.0
			for a in OS.get_cmdline_user_args():
				if a.begins_with("--day="):
					w.day.day = int(a.substr(6))
				elif a.begins_with("--stars="):
					w.career.best_stars = float(a.substr(8))
					w.economy.reputation = float(a.substr(8))
				elif a.begins_with("--money="):
					w.economy.money = float(a.substr(8))
			w.hud.catalog.open_for(p2, tab)
			for a in OS.get_cmdline_user_args():
				if a.begins_with("--scroll="):
					await get_tree().create_timer(0.5).timeout
					w.hud.catalog._scroll.scroll_vertical = int(a.substr(9))
			await get_tree().create_timer(1.5).timeout


## hook: T1. --scenario=guide --step=N|id (a step of the guided first day),
## tipslog (the pause menu's tips log, filled; --step=topic), checklist
## (prep with crates still on the dock), kitchen_tools (a test kitchen with
## test tables; --modal gives its tools the focus).
func _teaching_scenario(w: GameWorld) -> void:
	var step := "0"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--step="):
			step = a.substr(7)
	GuideMemory.use_path("user://shot_guide.json")
	GuideMemory.reset()
	var setup: Dictionary = main.setup_from_args()
	match scenario:
		"guide":
			setup.merge({"teach": true, "guide": true}, true)
			main.start_offline(false, setup)
			await get_tree().create_timer(0.6).timeout
			w = _world()
			var tu := w.tutorial
			var i := int(step) if step.is_valid_int() else tu.walk_ids().find(step)
			i = clampi(i, 0, tu.walk_ids().size() - 1)
			var id: String = tu.walk_ids()[i]
			if id in ["order", "ticket", "serve", "clear", "wash", "bin", "real_table"]:
				w.day.open_restaurant()
			tu._walk_i = tu.walk_ids().find("order") if id in ["ticket", "serve"] else i
			tu._entered = false
			await get_tree().create_timer(1.5).timeout
			if id in ["order", "ticket", "serve"]:
				Engine.time_scale = 4.0
				var t := 0.0
				while t < 30.0 and tu.guest_state() != CustomerGroup.State.READY:
					await get_tree().create_timer(0.5).timeout
					t += 0.5
				Engine.time_scale = 1.0
				if id != "order" and tu.guest:
					w.players()[0].global_position = tu.guest.tables[0].global_position + Vector3(1.2, 0, 0)
					tu.guest.take_order(w.players()[0])
					await get_tree().create_timer(1.5).timeout
		"tipslog":
			setup.merge({"teach": true, "guide": true}, true)
			main.start_offline(false, setup)
			await get_tree().create_timer(0.6).timeout
			w = _world()
			for st in GuideScript.walkthrough(w.tutorial):
				GuideMemory.remember(String(st["id"]), String(st["topic"]), String(st["text"]))
			for t in GuideScript.tips(w.tutorial):
				for st in t["steps"]:
					GuideMemory.remember(String(st["id"]), String(st["topic"]), String(st["text"]))
			w.tutorial.skip_walk()
			w.hud.pause_menu.open()
			for c in w.hud.pause_menu.get_children():
				if c is GuideTipsLog:
					(c as GuideTipsLog).open()
					await get_tree().create_timer(0.3).timeout
					(c as GuideTipsLog).show_topic(step if GuideScript.TOPICS.has(step) else "cooking")
		"checklist":
			setup.merge({"teach": true}, true)
			main.start_offline(false, setup)
			await get_tree().create_timer(9.0).timeout
			if step == "paper":
				# Day 2: the first Morning Paper, with its tip.
				w = _world()
				w.day.day = 2
				w.day.held = true   # no hazard warning taking the tip's place
				w.day._begin_morning(false)
				await get_tree().create_timer(2.5).timeout
		"kitchen_tools":
			setup["mode"] = "kitchen"
			main.start_offline(false, setup)
			await get_tree().create_timer(1.0).timeout
			w = _world()
			w.sandbox.send_table("", "")
			w.sandbox.fill_tickets()
			await get_tree().create_timer(6.0).timeout
			if "--modal" in OS.get_cmdline_user_args():
				(w.hud.get_node("SandboxPanel") as SandboxPanel).open_modal()


func _stage_kitchen(w: GameWorld) -> void:
	# Put food on stations so the screenshot shows cooking states.
	var k := 0
	for f in w.grid.all_fixtures():
		var cook := f.get_component("Cooker") as Cooker
		if cook == null or f.primary_slot().item:
			continue
		var raw := 0.2 if k % 2 else 0.75
		k += 1
		match cook.heat:
			&"grill":
				w.spawn_item(&"patty", {"ck": raw}, {"slot": [f.net_id, 0]})
			&"fryer":
				w.spawn_item(&"wings" if w.format.menu.has(&"wings") and k % 2 else &"fries", {"ck": raw + 0.1}, {"slot": [f.net_id, 0]})
			&"oven":
				if w.format.menu.has(&"pizza"):
					w.spawn_item(&"dishware", {"p": 1, "m": 0, "c": [{"id": "dough", "ck": raw}, {"id": "sauce"}, {"id": "cheese"}, {"id": "pepperoni"}]}, {"slot": [f.net_id, 0]})
				elif w.format.menu.has(&"muffin") and k % 2 == 0:
					w.spawn_item(&"muffin_tray", {"ck": raw}, {"slot": [f.net_id, 0]})
				else:
					w.spawn_item(&"croissant", {"ck": raw}, {"slot": [f.net_id, 0]})
	for f in w.grid.fixtures_of(&"mixing_bowl"):
		var mx := f.get_component("Mixer") as Mixer
		mx.added.assign([&"flour", &"egg"])
		mx.work = 1.2
		f.mark_dirty()
	var boards := w.grid.fixtures_of(&"cutting_board")
	var raw_veg := [&"tomato", &"lettuce"] if not w.format.menu.has(&"pizza") else [&"mushroom", &"tomato"]
	for i in mini(boards.size(), 2):
		w.spawn_item(raw_veg[i], {"ch": 0.8} if i == 0 else {}, {"slot": [boards[i].net_id, 0]})
	# One of each plated dish on the free counters.
	var counters := w.grid.fixtures_of(&"counter").filter(func(c): return c.primary_slot().item == null)
	var i := 0
	for r in Content.menu_for(w.format, 99):
		if r.container == "mug" or i >= counters.size():
			continue
		var contents := []
		for id in r.required + r.optional:
			var d := Content.item(id)
			var ck := 0.0
			if d.cook_profile:
				ck = (d.cook_profile.stage_ends[d.cook_profile.perfect_stage - 1] + d.cook_profile.stage_ends[d.cook_profile.perfect_stage]) * 0.5
			contents.push_back({"id": String(id), "ck": ck})
		w.spawn_item(&"dishware", {"p": 1, "m": 0, "c": contents}, {"slot": [counters[i].net_id, 0]})
		i += 1
	for f in w.grid.all_fixtures():
		if f.get_component("CoffeeBrewer"):
			w.spawn_item(&"dishware", {"p": 0, "m": 1}, {"slot": [f.net_id, 0]})


## hook: P1. Career moments: a milestone mid-service, a day-3 results screen
## with a milestone, a medal and the rent, or a final notice with the loan.
func _career_scenario(w: GameWorld) -> void:
	Profile.use_path("user://shot_profile.json")
	w.day.auto_open = false
	w.day.day = 3
	w.economy.reputation = 1.82
	w.day.stats["rep_start"] = 1.82
	if scenario == "results_final":
		w.career.trouble_days = Career.FINAL_NOTICE_AT - 1
		w.career.trouble_reason = "debt"
	w.debug_command("start_service", [])
	for a in ["family", "work_crew", "regular_folks"]:
		var g := w.customers.spawn_group(Content.archetype(StringName(a)), true)
		if scenario != "milestone" and g:
			w.day.record_group(g, 0.92, false)
	if scenario == "results_final":
		var g2 := w.customers.spawn_group(Content.archetype(&"regular_folks"), true)
		w.day.record_group(g2, 0.0, true)
	await get_tree().create_timer(0.6).timeout
	w.economy.change_reputation(2.02 - w.economy.reputation)
	if scenario == "milestone":
		await get_tree().create_timer(0.5).timeout
		return
	if scenario == "results_final":
		w.economy.money = -420.0
	w.day.stats["revenue"] = 212.0
	w.day.stats["people_served"] = 7
	w.debug_command("end_service", [])
	await get_tree().create_timer(0.3).timeout
	w.debug_command("end_service", [])
	await get_tree().create_timer(2.5).timeout


## hook: P1. A profile with a few medals and unlocks, for the profile screen.
func _seed_profile() -> void:
	Profile.use_path("user://shot_profile.json")
	Profile.award_medal("main_street", "diner", "gold")
	Profile.award_medal("main_street", "coffee_shop", "bronze")
	Profile.award_medal("express", "coffee_shop", "silver")
	Profile.award_medal("orbital", "bar", "bronze")
	for id in [&"hat_cap", &"apron_red", &"hat_bandana", &"apron_green", &"hat_crown"]:
		Profile.unlock_cosmetic(id)
	Profile.set_choice(0, "hat", &"hat_crown")
	Profile.set_choice(0, "apron", &"apron_red")
	var life: Dictionary = Profile.data["lifetime"]
	life["days"] = 41
	life["guests"] = 1287
	life["earned"] = 18650.0
	life["restaurants"] = 4
	life["milestones"] = 19
	life["legendary"] = 1
	life["best_stars"] = 5.0
	Profile.data["best_tour"] = 3820
	Profile.data["best_tour_leg"] = 4
	Profile.record_restaurant({"seed": 1, "name": "The Corner Diner", "location": "main_street", "format": "diner", "place": "Main Street", "type": "Diner", "best": 5.0, "days": 23, "served": 790, "outcome": "legendary"})
	Profile.record_restaurant({"seed": 2, "name": "Platform Nine Coffee", "location": "express", "format": "coffee_shop", "place": "Dining Car Express", "type": "Coffee Shop", "best": 3.6, "days": 11, "served": 402, "outcome": "open"})


## Two little lines and a crossing (package A1): potatoes from a hopper over
## a bridge, through the auto-chopper and the fryer to a smart arm; buns
## across the bridge; tomatoes in from the storeroom through an item hatch,
## shared out by a splitter and sorted; a long arm reaching over two parts.
func _stage_machines(w: GameWorld) -> void:
	w.economy.earn(5000.0, "shot")
	for b in Content.blueprints.values():
		w.build.blueprints.push_back((b as BlueprintDef).id)
	for x in range(10, 16):
		for z in range(1, 8):
			var f := w.grid.fixture_at(Vector2i(x, z))
			if f:
				w.despawn(f)
	for c in [Vector2i(16, 2), Vector2i(17, 2)]:
		var f2 := w.grid.fixture_at(c)
		if f2:
			w.despawn(f2)
	var E := 1
	var S := 0
	var W := 3
	var hop := w.spawn_fixture(&"hopper", Vector2i(10, 3), E)
	w.spawn_crate(&"supply_potatoes", 8, {"slot": [hop.net_id, 0]})
	w.spawn_fixture(&"belt_bridge", Vector2i(11, 3), E)
	w.spawn_fixture(&"auto_chopper", Vector2i(12, 3), E)
	w.spawn_fixture(&"conveyor", Vector2i(13, 3), S)
	w.spawn_fixture(&"fryer", Vector2i(13, 4), W)
	var smart := w.spawn_fixture(&"smart_arm", Vector2i(13, 5), S)
	var ck := Content.item(&"fries").cook_profile
	(smart.get_component("Grabber") as Grabber).set_filter("fries@%d" % ck.perfect_stage)
	w.spawn_fixture(&"counter", Vector2i(13, 6), 0)
	var buns := w.spawn_fixture(&"hopper", Vector2i(11, 1), S)
	w.spawn_crate(&"supply_buns", 6, {"slot": [buns.net_id, 0]})
	w.spawn_fixture(&"conveyor", Vector2i(11, 2), S)
	w.spawn_fixture(&"conveyor", Vector2i(11, 4), S)
	w.spawn_fixture(&"buffer_shelf", Vector2i(11, 5), S)
	w.spawn_fixture(&"counter", Vector2i(11, 6), 0)
	var cold := w.spawn_fixture(&"cold_hopper", Vector2i(12, 4), S)
	w.spawn_crate(&"supply_lettuce", 6, {"slot": [cold.net_id, 0]})
	w.spawn_fixture(&"counter", Vector2i(12, 5), 0)
	w.spawn_fixture(&"long_arm", Vector2i(12, 6), S)
	var shelf := w.spawn_fixture(&"counter", Vector2i(17, 2), 0)
	w.spawn_crate(&"supply_tomatoes", 8, {"slot": [shelf.net_id, 0]})
	w.spawn_fixture(&"grabber", Vector2i(16, 2), W)
	w.build.toggle_hatch(Vector2i(15, 2), Vector2i(16, 2))
	w.spawn_fixture(&"conveyor", Vector2i(15, 2), W)
	w.spawn_fixture(&"conveyor", Vector2i(14, 2), S)
	w.spawn_fixture(&"conveyor", Vector2i(14, 3), S)
	w.spawn_fixture(&"splitter", Vector2i(14, 4), S)
	w.spawn_fixture(&"buffer_shelf", Vector2i(15, 4), S)
	w.spawn_fixture(&"conveyor", Vector2i(14, 5), S)
	var so := w.spawn_fixture(&"sorter", Vector2i(14, 6), S)
	(so.get_component("Sorter") as Sorter).set_filter("tomato")
	w.spawn_fixture(&"counter", Vector2i(14, 7), 0)
	w.spawn_fixture(&"conveyor", Vector2i(10, 4), S)
	w.players()[0].global_position = Vector3(10.5, 0, 6.6)
	if "--carry" in OS.get_cmdline_user_args():
		# Holding a boxed splitter shows its build-mode ghost with arrows.
		var pl: PlayerCharacter = w.players()[0]
		pl.hold(w.spawn_package(&"splitter", {"none": true}))
		pl.input_override = true
		pl.global_position = Vector3(9.55, 0, 6.5)
		pl.rotation.y = PI * 0.5
		pl.facing = Vector3(1, 0, 0)


## hook: V1. A dining room in full service: every kind of guest, all four
## staff and six players at work. "crowd" tops the guests up to 40 (with
## --drawcalls it prints what the characters cost to draw).
func _stage_characters(w: GameWorld) -> void:
	w.economy.earn(5000.0, "shot")
	w.debug_command("start_service", [])
	for id in [&"dish_hand", &"busser", &"stocker", &"waiter"]:
		w.staff.hire(id)
	for i in range(w.players().size(), 6):
		w.add_local_player(Inputs.PAD_BASE + i)
	Engine.time_scale = 4.0
	var groups := []
	# The first few take the tables; the rest wait in line out front.
	for a in ["tourists", "date", "business", "critic", "family", "work_crew", "sports_fans", "student", "night_owls", "commuter", "traveler", "regular", "regular_folks", "family"]:
		var g := w.customers.spawn_group(Content.archetype(StringName(a)), true)
		if g:
			groups.push_back(g)
		await get_tree().create_timer(0.4).timeout
	var t := 0.0
	while t < 34.0:
		await get_tree().create_timer(1.0).timeout
		t += 1.0
		for g in groups:
			if g.state == CustomerGroup.State.READY and t > 22.0 and g.id % 3 != 0:
				g.take_order(w.players()[0])
	var k := 0
	for g in groups:
		if g.state != CustomerGroup.State.WAITING_FOOD:
			continue
		for m in g.members:
			k += 1
			if k % 2 == 0:
				continue
			for o in m.orders:
				var pl: PlayerCharacter = w.players()[0]
				pl.hold(_plated(w, Content.recipe(o["recipe"]), o.get("extras", [])))
				if not g.serve(pl, pl.held(), m.seat_table):
					w.despawn(pl.take_held())
	if scenario == "crowd":
		var n := 0
		while w.get_tree().get_nodes_in_group(&"customers").size() < 40 and n < 30:
			n += 1
			w.customers.spawn_group(Content.archetype(&"regular_folks"), true)
		await get_tree().create_timer(3.0).timeout
	Engine.time_scale = 1.0
	_stage_players(w)
	await get_tree().create_timer(1.0).timeout
	if "--drawcalls" in OS.get_cmdline_user_args():
		await _measure_draw_calls(w)


func _plated(w: GameWorld, r: RecipeDef, extras: Array) -> DishItem:
	var contents := []
	for id in r.required + extras:
		var d := Content.item(id)
		var ck := 0.0
		if d.cook_profile:
			ck = (d.cook_profile.stage_ends[d.cook_profile.perfect_stage - 1] + d.cook_profile.stage_ends[d.cook_profile.perfect_stage]) * 0.5
		contents.push_back({"id": String(id), "ck": ck})
	return w.spawn_item(&"dishware", {"p": 0 if r.container == "mug" else 1, "m": 1 if r.container == "mug" else 0, "c": contents})


## Puts the players at work: chopping, washing, carrying a crate, a plate and
## a pile of dirty dishes, and one pinging in the dining room.
func _stage_players(w: GameWorld) -> void:
	var ps: Array = w.players()
	for p in ps:
		(p as PlayerCharacter).input_override = true
	var jobs := [[&"cutting_board", CharacterRig.Anim.CHOP], [&"sink", CharacterRig.Anim.SCRUB], [&"grill", CharacterRig.Anim.COOK]]
	for i in mini(jobs.size(), ps.size()):
		var fl := w.grid.fixtures_of(jobs[i][0])
		if fl.is_empty():
			continue
		_stand_at(w, ps[i], fl[0])
		(ps[i] as PlayerCharacter).play_action(jobs[i][1], 999.0)
	if ps.size() > 3:
		var p3: PlayerCharacter = ps[3]
		p3.hold(w.spawn_crate(&"supply_tomatoes", 6, {"none": true}))
		p3.global_position = Vector3(16.5, 0, 5.5)
		p3.rotation.y = -PI * 0.5
	if ps.size() > 4:
		var p4: PlayerCharacter = ps[4]
		p4.hold(w.spawn_item(&"dishware", {"p": 3, "m": 0, "dt": true}))
		p4.global_position = Vector3(9.2, 0, 6.5)
		p4.rotation.y = PI * 0.5
	if ps.size() > 5:
		var p5: PlayerCharacter = ps[5]
		var r: RecipeDef = Content.menu_for(w.format, 99)[0]
		p5.hold(_plated(w, r, []))
		p5.global_position = Vector3(5.5, 0, 6.0)
		p5.rotation.y = PI


func _stand_at(w: GameWorld, p: PlayerCharacter, f: Fixture) -> void:
	for d in [Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, 0), Vector2i(-1, 0)]:
		var c: Vector2i = f.cell + d
		if w.grid.fixture_at(c) == null and w.grid.walkable(c):
			var pos := GameConst.cell_center(c)
			p.global_position = pos - Vector3(d.x, 0, d.y) * 0.1
			p.rotation.y = atan2(-d.x, -d.y)
			p.facing = Vector3(-d.x, 0, -d.y)
			return


## Draw calls with every character shown, then with their bodies hidden.
func _measure_draw_calls(w: GameWorld) -> void:
	var rigs: Array = []
	var instances := 0
	for a in get_tree().get_nodes_in_group(&"actors"):
		var r = a.get("rig")
		if r is Node3D:
			rigs.push_back(r)
			instances += _count_meshes(r)
	var shown := await _avg_draw_calls(20)
	for r in rigs:
		if is_instance_valid(r):
			(r as Node3D).visible = false
	var hidden := await _avg_draw_calls(20)
	for r in rigs:
		if is_instance_valid(r):
			(r as Node3D).visible = true
	print("DRAWCALLS characters=%d mesh_instances=%d total=%.0f without=%.0f characters_cost=%.0f per_character=%.2f" % [rigs.size(), instances, shown, hidden, shown - hidden, (shown - hidden) / maxf(rigs.size(), 1)])


func _avg_draw_calls(frames: int) -> float:
	for i in 3:
		await RenderingServer.frame_post_draw
	var sum := 0.0
	for i in frames:
		await RenderingServer.frame_post_draw
		sum += Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
	return sum / frames


func _count_meshes(n: Node) -> int:
	var c := 1 if n is MeshInstance3D else 0
	for ch in n.get_children():
		c += _count_meshes(ch)
	return c


## Package A2: a real burger line in the middle of the kitchen (from the live
## plan): buns and plates down one belt, patties off a grill by an arm,
## tomatoes through an auto-chopper, all into an assembler set to a burger
## with tomato, which puts each one on the counter in front.
func _stage_factory(w: GameWorld) -> void:   # hook: A2
	w.economy.earn(5000.0, "shot")
	for b in Content.blueprints.values():
		w.build.blueprints.push_back((b as BlueprintDef).id)
	var k := w.grid.rooms[w.grid.room_by_id(&"kitchen")]["rect"] as Rect2i
	for x in range(k.position.x, k.end.x):
		for z in range(k.position.y, k.end.y):
			var f := w.grid.fixture_at(Vector2i(x, z))
			if f:
				w.despawn(f)
	var o := k.position + Vector2i(1, 1)
	var at := func(dx: int, dz: int) -> Vector2i: return o + Vector2i(dx, dz)
	var S := 0
	var E := 1
	var N := 2
	var W := 3
	var a := w.spawn_fixture(&"assembler", at.call(3, 3), S)
	w.spawn_fixture(&"counter", at.call(3, 4), 0)
	var hb := w.spawn_fixture(&"hopper", at.call(3, 0), S)
	w.spawn_fixture(&"conveyor", at.call(3, 1), S)
	w.spawn_fixture(&"conveyor", at.call(3, 2), S)
	var disp := w.spawn_fixture(&"plate_dispenser", at.call(2, 1), E)
	(disp.get_component("DishDispenser") as DishDispenser).count = 8
	var hp := w.spawn_fixture(&"cold_hopper", at.call(1, 2), S)
	w.spawn_fixture(&"grill", at.call(1, 3), N)
	w.spawn_fixture(&"grabber", at.call(2, 3), E)
	var ht := w.spawn_fixture(&"hopper", at.call(5, 2), S)
	w.spawn_fixture(&"auto_chopper", at.call(5, 3), W)
	w.spawn_fixture(&"conveyor", at.call(4, 3), W)
	w.spawn_crate(&"supply_buns", 8, {"slot": [hb.net_id, 0]})
	w.spawn_crate(&"supply_beef", 8, {"slot": [hp.net_id, 0]})
	w.spawn_crate(&"supply_tomatoes", 8, {"slot": [ht.net_id, 0]})
	(a.get_component("Assembler") as Assembler).set_job(MakingRules.code_of(&"burger", [&"tomato_sliced"]))
	# A ticket assembler and an order valve beside it, for the look.
	w.spawn_fixture(&"ticket_assembler", at.call(0, 5), S)
	w.spawn_fixture(&"order_valve", at.call(1, 5), W)
	w.spawn_fixture(&"cup_dispenser", at.call(5, 5), W)
	w.players()[0].global_position = GameConst.cell_center(at.call(1, 6))


## Package A2: every Machines II part in a few rows in the kitchen, with a
## little in each so they look used.
func _stage_parts(w: GameWorld) -> void:   # hook: A2
	var k := w.grid.rooms[w.grid.room_by_id(&"kitchen")]["rect"] as Rect2i
	for x in range(k.position.x, k.end.x):
		for z in range(k.position.y, k.end.y):
			var f := w.grid.fixture_at(Vector2i(x, z))
			if f:
				w.despawn(f)
	var o := k.position + Vector2i(1, 1)
	var ids := [&"plate_dispenser", &"cup_dispenser", &"assembler", &"ticket_assembler", &"order_valve",
		&"auto_stirrer", &"scoop_arm", &"clockwork_arm", &"cellar_chute", &"pneumatic_tube",
		&"overhead_rail", &"larder_hopper", &"tractor_pad"]
	for i in ids.size():
		var f2 := w.spawn_fixture(ids[i], o + Vector2i((i % 4) * 2, (i / 4) * 2), 0)
		var dd := f2.get_component("DishDispenser") as DishDispenser
		if dd:
			dd.count = 6
		if ids[i] == &"larder_hopper":
			for n in 2:
				Automation.try_insert(f2, w.spawn_crate(&"supply_beef", 6, {"none": true}))
		if ids[i] == &"overhead_rail":
			w.spawn_item(&"bun", {}, {"slot": [f2.net_id, 0]})
		if ids[i] == &"assembler":
			(f2.get_component("Assembler") as Assembler).set_job(MakingRules.code_of(&"burger", [&"lettuce_chopped"]))
	w.players()[0].global_position = GameConst.cell_center(o + Vector2i(3, 3))


## Serving and returning (package A3): a dining belt between the tables with
## guests taking their dishes off it, the table board, a heated pass with a
## waiter, and the way back: dish drop, belt, dishwasher, belt, plate rack.
## Built from the live layout, so it works in every place.
func _stage_serving(w: GameWorld) -> void:
	var SL = load("res://tests/serving_layout.gd")
	w.economy.earn(5000.0, "shot")
	for b in Content.blueprints.values():
		if not w.build.blueprints.has((b as BlueprintDef).id):
			w.build.blueprints.push_back((b as BlueprintDef).id)
	w.debug_command("start_service", [])
	w.customers.schedule.clear()
	w.customers.clear_all()
	w.stats.set_source(&"shot:patient", {&"patience": {"mul": 20.0}})
	var run: Dictionary = SL.find_run(w, 5)
	var ret: Dictionary = SL.build_return(w, run["cells"][4] if not run.is_empty() else Vector2i(-99999, -99999))
	print("serving: belt %s, way back %s" % [run.get("cells", []), (ret["drop"] as Fixture).cell if not ret.is_empty() else "none"])
	if run.is_empty():
		print("serving: no room for a dining belt")
		return
	var f: Vector2i = run["f"]
	var rot := GameConst.rot_from_dir(f)
	var belts := []
	for c in run["cells"]:
		belts.push_back(SL.spawn(w, &"dining_belt", c, rot))
	var head: Vector2i = run["cells"][0] - f
	var src: Fixture = null
	if w.grid.fixture_at(head) == null and w.grid.is_building(head) and w.grid.walkable(head):
		src = SL.spawn(w, &"buffer_shelf", head, rot)
	w.customers.mark_tables_dirty()
	await get_tree().create_timer(0.3).timeout
	RecipeManager.menu = [&"burger", &"fries", &"salad"] as Array[StringName]
	var groups := []
	var seen := {}
	for e in run["chairs"]:
		var key := str(e["table"].cell)
		for c in w.customers.clusters():
			if c["tables"].has(e["table"]):
				key = str(c["tables"][0].cell)
		if seen.has(key):
			continue
		seen[key] = true
		var g: CustomerGroup = SL.seat_guest(w, e["table"], e["side"])
		groups.push_back([g, int(e["k"])])
		(e["table"].get_component("SeatingTable") as SeatingTable).set_pad(groups.size() % 2 == 0)
	await get_tree().create_timer(0.4).timeout
	for e in groups:
		(e[0] as CustomerGroup).take_order(w.players()[0])
	# Dishes on their way: the first guest's is arriving, the rest a cell or
	# two short of their guests or waiting on the stand-in shelf.
	var i := 0
	for e in groups:
		var g2: CustomerGroup = e[0]
		for m in g2.members:
			for o in m.orders:
				var d: DishItem = SL.dish(w, o["recipe"], o.get("extras", []))
				var k := maxi(int(e[1]) - 2 - i % 2, 0) if i > 0 else int(e[1])
				var slot: ItemSlot = (belts[k] as Fixture).slot(0)
				if slot.item == null:
					slot.put(d)
				elif src and src.slot(i % 4).item == null:
					src.slot(i % 4).put(d)
				else:
					w.despawn(d)
				i += 1
	# The way back, busy.
	if not ret.is_empty():
		var dd := (ret["drop"] as Fixture).get_component("DishDrop") as DishDrop
		dd.machine_insert(w.spawn_item(&"dishware", {"p": 7, "m": 2, "dt": true}), Automation.NO_CELL)
		(ret["belt2"] as Fixture).slot(0).put(w.spawn_item(&"dishware", {"p": 5, "m": 0}))
		((ret["rack"] as Fixture).get_component("DishRack") as DishRack).count = 6
		w.staff.hire(&"busser")
		w.staff.workers().back().global_position = (ret["drop"] as Fixture).global_position + Vector3(0.6, 0, 0.9)
	var pass_row: Dictionary = SL.find_row(w, SL.kitchen_rooms(w), 2, &"conveyor", run["cells"][4])
	if not pass_row.is_empty():
		var hp: Fixture = SL.spawn(w, &"heated_pass", pass_row["cells"][1], GameConst.rot_from_dir(pass_row["f"]))
		(hp.get_component("HeatedPass") as HeatedPass).machine_insert(SL.dish(w, &"burger"), Automation.NO_CELL)
		(hp.get_component("HeatedPass") as HeatedPass).machine_insert(SL.dish(w, &"fries"), Automation.NO_CELL)
		w.staff.hire(&"waiter")
		w.staff.workers().back().global_position = hp.global_position + Vector3(0.8, 0, 0.8)
	var board_row: Dictionary = SL.find_row(w, SL.kitchen_rooms(w), 1, &"status_board", run["cells"][4])
	if not board_row.is_empty():
		SL.spawn(w, &"status_board", board_row["cells"][0], 0)
	# Frame the dining belt and the kitchen side together.
	var mid := GameConst.cell_center(run["cells"][2])
	if not ret.is_empty():
		mid = (mid * 2.0 + (ret["washer"] as Fixture).global_position) / 3.0
	w.players()[0].global_position = mid
	w.camera.zoom_bias = -0.3
	await get_tree().create_timer(0.5).timeout


## Package C2: the new appliances in a row by the plate rack, each loaded
## with something mid-job, so the picture shows slots, parts and models.
func _stage_menu2(w: GameWorld) -> void:
	var bar := w.format.id == &"bar"
	var ids: Array = [&"batter_station", &"cocktail_shaker", &"broiler", &"ale_tap"] if bar else [&"pasta_pot", &"dough_board", &"chiller", &"cocktail_shaker"]
	var block := TestUtil.free_block(w.grid, &"kitchen", Vector2i(ids.size(), 2), 1)
	if block.size == Vector2i.ZERO:
		block = TestUtil.free_block(w.grid, &"kitchen", Vector2i(ids.size(), 2))
	var fx := {}
	for k in ids.size():
		fx[ids[k]] = w.spawn_fixture(ids[k], block.position + Vector2i(k, 0), 0)
	w.players()[0].global_position = GameConst.cell_center(block.position + Vector2i(ids.size() / 2, 1))
	var tira := [{"id": "ladyfingers"}, {"id": "mascarpone", "ck": 1.1}, {"id": "cocoa_dust"}]
	var nachos := [{"id": "tortilla_chips"}, {"id": "nacho_cheese", "ck": 0.95}, {"id": "jalapeno_sliced"}]
	if bar:
		var st: Fixture = fx[&"batter_station"]
		w.spawn_item(&"onion_sliced", {"ch": 0.6}, {"slot": [st.net_id, 1]})
		var sh: Fixture = fx[&"cocktail_shaker"]
		w.spawn_item(&"sunset_shaker", {"ck": 0.3}, {"slot": [sh.net_id, 1]})
		w.spawn_item(&"dishware", {"p": 1, "m": 0, "c": nachos}, {"slot": [(fx[&"broiler"] as Fixture).net_id, 0]})
		var tap: Fixture = fx[&"ale_tap"]
		(tap.get_component("CoffeeBrewer") as CoffeeBrewer).beans = 12
		w.spawn_item(&"dishware", {"p": 0, "m": 1, "c": [{"id": "ale", "ck": 0.9}]}, {"slot": [tap.net_id, 0]})
	else:
		var pot: Fixture = fx[&"pasta_pot"]
		w.spawn_item(&"spaghetti", {"ck": 0.5}, {"slot": [pot.net_id, 1]})
		w.spawn_item(&"spaghetti", {"ck": 0.95}, {"slot": [pot.net_id, 2]})
		w.spawn_item(&"calzone_open", {"ch": 0.8}, {"slot": [(fx[&"dough_board"] as Fixture).net_id, 1]})
		w.spawn_item(&"dishware", {"p": 1, "m": 0, "c": tira}, {"slot": [(fx[&"chiller"] as Fixture).net_id, 0]})
		w.spawn_item(&"lemonade_jug", {"ck": 0.3}, {"slot": [(fx[&"cocktail_shaker"] as Fixture).net_id, 1]})


## hook: X1. The Main Street self-running diner (tests/autodiner_layout.gd)
## in service: guests order on pads, the ticket assembler builds their
## burgers, the dining belt carries them out, the busser and the dish return
## bring the plates home. Grow the kitchen first with --expand=... for the
## fully grown look.
func _stage_autodiner(w: GameWorld) -> void:
	var AD = load("res://tests/autodiner_layout.gd")
	w.economy.earn(5000.0, "shot")
	RecipeManager.menu = [&"burger"] as Array[StringName]
	var built: Dictionary = AD.build_diner(w)
	if built.is_empty():
		print("autodiner: the line doesn't fit")
		return
	w.staff.hire(&"busser")
	w.debug_command("start_service", [])
	w.customers.schedule.clear()
	w.customers.clear_all()
	w.disasters.set_physics_process(false)
	var fr: Dictionary = built["frame"]
	var k: Vector2i = fr["k"]
	var f: Vector2i = fr["f"]
	w.players()[0].global_position = GameConst.cell_center(w.grid.delivery_zone[0])
	Engine.time_scale = 3.0
	for a in ["regular_folks", "date", "business", "regular_folks", "date", "traveler", "regular_folks"]:
		w.customers.spawn_group(Content.archetype(StringName(a)), true, Vector2i(-99999, 0), 2)
		await get_tree().create_timer(2.0).timeout
	await get_tree().create_timer(24.0).timeout
	Engine.time_scale = 1.0
	# Frame the line and the dining belt together.
	var p: PlayerCharacter = w.players()[0]
	p.input_override = true
	var aim := k + f * 2
	var best := aim
	var best_d := 1 << 20
	for dx in range(-4, 5):
		for dz in range(-4, 5):
			var c := aim + Vector2i(dx, dz)
			if w.grid.fixture_at(c) == null and w.grid.walkable(c) and not w.grid.is_customer_area(c) and dx * dx + dz * dz < best_d:
				best_d = dx * dx + dz * dz
				best = c
	p.global_position = GameConst.cell_center(best)
	w.camera.zoom_bias = -0.3
	var lit := [0, 0, 0, 0, 0]   # hook: A4 (Lamp.IDLE, standing by)
	for role in built["parts"]:
		for c in (built["parts"][role] as Fixture).components:
			if c is Machine:
				lit[int((c as Machine).lamp)] += 1
				if (c as Machine).lamp == Machine.Lamp.STOP:
					print("autodiner: red %s: %s" % [role, (c as Machine).why])
	print("autodiner: lamps %d green, %d standing by, %d amber, %d red" % [lit[1], lit[4], lit[2], lit[3]])   # hook: A4
	await get_tree().create_timer(0.5).timeout


func _report_bad_transforms(n: Node) -> void:
	if n is Node3D and n.is_inside_tree():
		var t := (n as Node3D).transform
		if not (t.origin.is_finite() and t.basis.x.is_finite() and t.basis.y.is_finite() and t.basis.z.is_finite()):
			print("BAD TRANSFORM: ", n.get_path(), " ", t)
			return
	for c in n.get_children():
		_report_bad_transforms(c)
