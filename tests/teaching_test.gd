extends Node
## Headless tests of package T1 (teaching): the guided first day, played by
## a scripted player through the real input path in each of the three
## places; wrong actions; skipping; the held clock; co-op; the "first time"
## tips; the tips log; today's checklist; and the test kitchen.
## Positions come from the live layout (the guide's own markers and
## tests/test_util.gd), never from hard-coded cells.
## Run: tools/dev/gd.sh test teaching_test

const TU := preload("res://tests/test_util.gd")

var failures := 0
var checks := 0
var main: Node
var w: GameWorld
var p: PlayerCharacter
var _log: Array[String] = []


func _ready() -> void:
	Saves.active_slot = "teaching_test"
	Saves.delete()
	Saves.delete(Sandbox.KITCHEN_SLOT)
	GuideMemory.use_path("user://teaching_test_guide.json")
	GuideMemory.reset()
	seed(4242)
	Engine.time_scale = 2.0
	main = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await get_tree().process_frame
	# "-- --only=a,b" runs some of them (while working on one).
	var only := []
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--only="):
			only = arg.substr(7).split(",")
	var run := func(n: String) -> bool: return only.is_empty() or only.has(n)
	if run.call("off"): await t_off_by_default()
	if run.call("street"): await t_guided_day("main_street", "diner")
	if run.call("train"): await t_guided_day("express", "diner")
	if run.call("orbit"): await t_guided_day("orbital", "coffee_shop")
	if run.call("adapts"): await t_adapts()
	if run.call("wrong"): await t_wrong_actions()
	if run.call("held"): await t_held_clock()
	if run.call("skip"): await t_skip()
	if run.call("coop"): await t_coop()
	if run.call("tips"): await t_tips()
	if run.call("log"): await t_tips_log()
	if run.call("checklist"): await t_checklist()
	if run.call("kitchen"): await t_kitchen()
	print("")
	print("==== %d checks, %d failures ====" % [checks, failures])
	for l in _log:
		print(l)
	Saves.delete()
	Saves.delete(Sandbox.KITCHEN_SLOT)
	Saves.active_slot = "teaching_test"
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


func frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame


func start(loc: String, fmt: String, extra := {}) -> void:
	var setup := {"location": loc, "format": fmt}
	setup.merge(extra, true)
	Saves.active_slot = "teaching_test"
	main.start_offline(false, setup)
	await wait(0.5)
	w = GameWorld.current
	p = w.players()[0]
	p.input_override = true
	p.set_input(Vector2.ZERO, false, false, false, false)
	w.interaction.rng.seed = 7


func step_id() -> String:
	return w.tutorial.current_step_id()


# -----------------------------------------------------------------------------
# Driving the player (the real input path: teleport, face, press)
# -----------------------------------------------------------------------------

func face_dir(d: Vector3) -> void:
	d.y = 0
	d = d.normalized()
	p.facing = d
	p.rotation.y = atan2(d.x, d.z)


## Stands in front of a fixture (any free side it can be reached from) so the
## real targeting picks it.
func stand_at(f: Fixture) -> bool:
	var g := w.grid
	var sides: Array[Vector2i] = [f.front_cell()]
	for d in TU.SIDES + [Vector2i(1, 1), Vector2i(-1, 1), Vector2i(1, -1), Vector2i(-1, -1)]:
		if not sides.has(f.cell + d):
			sides.push_back(f.cell + d)
	for c in sides:
		if not g.walkable(c) or g.fixture_at(c) != null:
			continue
		p.global_position = GameConst.cell_center(c)
		p.velocity = Vector3.ZERO
		face_dir(GameConst.cell_center(f.cell) - p.global_position)
		await frames(3)
		if w.interaction.target_of(p) == f:
			return true
	return false


## Stands next to a loose item on the floor, facing it.
func stand_by_item(it: Item) -> bool:
	var at := it.global_position
	for a in 8:
		var off := Vector3(cos(a * PI / 4.0), 0, sin(a * PI / 4.0)) * 0.7
		var c := GameConst.world_to_cell(at + off)
		if not w.grid.walkable(c) or w.grid.line_crosses_wall(at + off, at):
			continue
		p.global_position = at + off
		p.velocity = Vector3.ZERO
		face_dir(at - p.global_position)
		await frames(3)
		if w.interaction.target_of(p) == it:
			return true
	return false


func stand_by(n: Node) -> bool:
	if n is Fixture:
		return await stand_at(n)
	if n is Item and (n as Item).holder() is Fixture:
		return await stand_at((n as Item).holder())
	if n is Item:
		return await stand_by_item(n)
	return false


func press(btn: String, hold := 0.06) -> void:
	p.set_input(Vector2.ZERO, btn == "grab", btn == "use", btn == "alt", btn == "dash")
	await wait(hold)
	p.set_input(Vector2.ZERO, false, false, false, false)
	await frames(3)


func free_slot_fixture(def_id: StringName, it: Item) -> Fixture:
	for f in w.grid.fixtures_of(def_id):
		for s in (f as Fixture).slots:
			if s.can_hold(it):
				return f
	return null


func put_on(def_id: StringName) -> bool:
	var it := p.held()
	if it == null:
		return false
	var f := free_slot_fixture(def_id, it)
	if f == null or not await stand_at(f):
		return false
	await press("grab")
	return p.held() == null


## Puts whatever is in hand on a free counter.
func set_down() -> void:
	if p.held() == null:
		return
	for id in [&"counter", &"pass_counter", &"shelf"]:
		if await put_on(id):
			return


func take_from_crate(item_id: StringName) -> bool:
	for c in w.items_in_world():
		if c is CrateItem and (c as CrateItem).content_id == item_id and (c as CrateItem).count > 0 and not ((c as Item).holder() is PlayerCharacter):
			if await stand_by(c):
				await press("use")
				if p.held() is FoodItem:
					return true
	return false


func wait_until(cond: Callable, timeout: float) -> bool:
	var t := 0.0
	while t < timeout:
		if cond.call():
			return true
		await wait(0.1)
		t += 0.1
	return cond.call()


# -----------------------------------------------------------------------------
# One step, done the way a player would
# -----------------------------------------------------------------------------

func do_step(id: String) -> void:
	var tu := w.tutorial
	var ch := tu.chain
	match id:
		"move":
			p.set_input(Vector2(1, 0), false, false, false, false)
			await wait(0.6)
			p.set_input(Vector2(-1, 0), false, false, false, false)
			await wait(0.6)
			p.set_input(Vector2.ZERO, false, false, false, false)
		"dash":
			p.set_input(Vector2(0, 1), false, false, false, true)
			await frames(4)
			p.set_input(Vector2.ZERO, false, false, false, false)
			await wait(0.3)
		"pickup":
			var it := tu.target_of_view() as Item
			if it and await stand_by(it):
				await press("grab")
				p.global_position += p.facing * -0.2
				await press("grab")
		"market":
			var st := tu.target_of_view() as Fixture
			if st and await stand_at(st):
				await press("grab")
		"grow":
			await set_down()
			await wait_until(func(): return not tu.ripe_planters().is_empty(), 60.0)
			var gr := tu.target_of_view() as Fixture
			if gr and await stand_at(gr):
				await press("grab")
			await set_down()
		"printer":
			var fp := tu.target_of_view() as Fixture
			if fp and await stand_at(fp):
				await press("use")
		"shelf":
			if not (p.held() is CrateItem) or (p.held() as CrateItem).is_perishable():
				await set_down()
				var c = tu.target_of_view()
				if c is CrateItem and await stand_by(c):
					await press("grab")
			if p.held() is CrateItem:
				await put_on(&"shelf")
		"fridge":
			await set_down()
			var c2 = tu.target_of_view()
			if c2 is CrateItem and await stand_by(c2):
				await press("grab")
			if p.held() is CrateItem:
				await put_on(&"fridge")
		"take_one":
			await set_down()
			await take_from_crate(ch["base"])
		"chop":
			var board := tu.target_of_view() as Fixture
			if board and await stand_at(board):
				await press("use")
				await press("use", 2.5)
				if p.held() == null:
					await press("grab")
		"cook":
			if p.held() == null:
				var it2 = tu.target_of_view()
				if it2 is Fixture and await stand_at(it2):
					await press("grab")
			var cooker := GuideScript.cooker_for(w, ch["heat"])
			for f in tu.cookers(ch["heat"]):
				if (f as Fixture).primary_slot() and (f as Fixture).primary_slot().item == null:
					cooker = f
					break
			if p.held() is FoodItem and await stand_at(cooker):
				await press("grab")
				var food := (cooker.primary_slot().item) as FoodItem
				if food:
					await wait_until(func(): return is_instance_valid(food) and food.stage() >= food.def.cook_profile.perfect_stage, 60.0)
					await stand_at(cooker)
					await press("grab")
		"plate":
			var rack := tu.target_of_view() as Fixture
			var at := await stand_at(rack) if rack else false
			if at:
				await press("grab")
			else:
				print("      (plate: rack %s reachable %s, holding %s, hint %s)" % [rack, at, p.held(), w.interaction.hint_for(p)])
		"drink":
			await set_down()
			var mugs := w.grid.fixtures_of(&"mug_rack")
			if not mugs.is_empty() and await stand_at(mugs[0]):
				await press("grab")
			var mach := tu.target_of_view() as Fixture
			if mach and p.held() is DishItem and await stand_at(mach):
				await press("grab")
				var mug := mach.primary_slot().item as DishItem
				if mug:
					await wait_until(func(): return is_instance_valid(mug) and tu.poured(mug, GuideScript.drink_machine(w)["product"]), 40.0)
					await stand_at(mach)
					await press("grab")
					await set_down()
		"open":
			var sign := tu.target_of_view() as Fixture
			if sign and await stand_at(sign):
				await press("use", 2.2)
		"order":
			await wait_until(func(): return tu.guest_state() == CustomerGroup.State.READY, 40.0)
			var tbl := tu.guest_spot() as Fixture
			if tbl and await stand_at(tbl):
				await press("use")
		"ticket":
			if not tu.guest_dish_ready():
				await _make_for(tu.guest)
		"serve":
			await _fetch_ready_dish(tu.guest)
			var tb2 := tu.guest_spot() as Fixture
			if tb2 and await stand_at(tb2):
				await press("grab")
		"clear":
			await set_down()
			await wait_until(func(): return tu.dirty_on_tables(), 90.0)
			var dt := tu.target_of_view() as Fixture
			if dt and await stand_at(dt):
				await press("grab")
		"wash":
			var sink := tu.target_of_view() as Fixture
			if sink and await stand_at(sink):
				await press("grab")
				await press("use", 2.0)
		"bin":
			await set_down()
			await take_from_crate(ch["base"] if not ch.is_empty() else &"potato")
			var bin := tu.target_of_view() as Fixture
			if bin and await stand_at(bin):
				await press("grab", 0.6)
		"real_table":
			await _serve_real(tu.real)
		"supplies":
			var desk := tu.target_of_view() as Fixture
			if desk and await stand_at(desk):
				await press("use")
				w.hud.catalog.close()
			# What the Supplies tab's "+" does:
			Net.request("standing", [String(Content.supplies_for(w.format)[0].id), 1])
		"shop":
			var desk2 := tu.target_of_view() as Fixture
			if desk2 and await stand_at(desk2):
				await press("use")
				await wait(0.2)
				w.hud.catalog.close()
		"tomorrow":
			var s2 := tu.target_of_view() as Fixture
			if s2 and await stand_at(s2):
				await press("use", 2.2)
		_:
			await wait(0.3)


## Makes the guide's teaching dish again (the first guest orders it).
func _make_for(_g: CustomerGroup) -> void:
	var ch := w.tutorial.chain
	await set_down()
	await take_from_crate(ch["base"])
	if ch["chopped"] != &"":
		for b in w.tutorial.fixtures("Processor"):
			if await stand_at(b):
				await press("use")
				await press("use", 2.5)
				await press("grab")
				break
	if ch["heat"] != &"":
		for f in w.tutorial.cookers(ch["heat"]):
			if (f as Fixture).primary_slot().item == null and await stand_at(f):
				await press("grab")
				var food := (f as Fixture).primary_slot().item as FoodItem
				if food:
					await wait_until(func(): return is_instance_valid(food) and food.stage() >= food.def.cook_profile.perfect_stage, 60.0)
					await stand_at(f)
					await press("grab")
				break
	for r in w.grid.fixtures_of(&"plate_rack"):
		if await stand_at(r):
			await press("grab")
			break


## Picks up a dish that satisfies the group (from a counter or the hands).
func _fetch_ready_dish(g: CustomerGroup) -> void:
	if p.held() is DishItem and not (p.held() as DishItem).contents.is_empty():
		return
	await set_down()
	for it in w.items_in_world():
		if it is DishItem and not (it as DishItem).dirty and not (it as DishItem).contents.is_empty():
			var h := (it as Item).holder()
			if h is Fixture and await stand_at(h):
				await press("grab")
				return


## The real table: take the order at the table, then serve each dish they
## want through GRAB on the table (the dishes are handed over ready-made:
## the cooking of every menu dish is covered by other suites).
func _serve_real(g: CustomerGroup) -> void:
	if g == null:
		return
	await set_down()
	var t0 := Time.get_ticks_msec()
	while not w.tutorial.real_gone() and Time.get_ticks_msec() - t0 < 150000:
		if g.state == CustomerGroup.State.READY and not g.tables.is_empty() and await stand_at(g.tables[0]):
			await press("use")
		if g.state == CustomerGroup.State.WAITING_FOOD or g.state == CustomerGroup.State.EATING:
			for m in g.members:
				for o in m.orders:
					if o.get("served", false):
						continue
					var dish := _dish_for(o)
					p.hold(dish)
					await stand_at(m.seat_table if m.seat_table else g.tables[0])
					await press("grab")
					if p.held() == dish:
						w.despawn(p.take_held())
		await wait(1.0)


func _dish_for(o: Dictionary) -> DishItem:
	var r := Content.recipe(o["recipe"])
	var contents := []
	for id in r.required + o.get("extras", []):
		var d := Content.item(id)
		var ck := 0.0
		if d.cook_profile:
			ck = (d.cook_profile.stage_ends[d.cook_profile.perfect_stage - 1] + d.cook_profile.stage_ends[d.cook_profile.perfect_stage]) * 0.5
		contents.push_back({"id": String(id), "ck": ck})
	return w.spawn_item(&"dishware", {"p": 0 if r.container == "mug" else 1, "m": 1 if r.container == "mug" else 0, "c": contents})


## Plays the walkthrough from wherever it is to the end (or `stop_at`).
func run_walk(stop_at := "", budget := 300.0) -> Array:
	var seen := []
	var t0 := Time.get_ticks_msec()
	while w.tutorial.walk_active() and (Time.get_ticks_msec() - t0) < budget * 1000.0:
		var id := step_id()
		if id == "" or w.tutorial._beat > 0.0:
			# Between steps, or the next part waits for the evening.
			if w.tutorial._walk_i >= 0 and w.tutorial._walk_i < w.tutorial._walk.size() and not w.tutorial._walk_visible():
				await _to_evening()
			else:
				await wait(0.15)
			continue
		if id == stop_at:
			break
		if seen.is_empty() or seen.back() != id:
			seen.push_back(id)
			print("    > %s (%.1f s)" % [id, (Time.get_ticks_msec() - t0) / 1000.0])
		await do_step(id)
		await wait_until(func(): return step_id() != id or w.tutorial._beat > 0.0, 6.0)
		await wait(0.1)
	return seen


## Plays out the rest of the day quickly (the guide waits for the evening).
func _to_evening() -> void:
	w.day.auto_open = true
	var guard := 0
	while w.day.phase != GameConst.Phase.EVENING and guard < 12:
		guard += 1
		w.debug_command("end_service", [])
		if w.day.phase == GameConst.Phase.CLOSING:
			w.customers.clear_all()
		await wait(0.4)


# -----------------------------------------------------------------------------
# Tests
# -----------------------------------------------------------------------------

func t_off_by_default() -> void:
	print("[off by default]")
	await start("main_street", "diner")
	check(not w.tutorial.teach and not w.tutorial.walk_active(), "a dev/test start has no tips and no guided day")
	check(not w.day.held, "the clock is not held")
	check(not w.tutorial.view.get("on", false), "nothing on screen")


func t_guided_day(loc: String, fmt: String) -> void:
	print("[guided day: %s / %s]" % [loc, fmt])
	GuideMemory.reset(true)
	await start(loc, fmt, {"teach": true, "guide": true})
	var tu := w.tutorial
	check(tu.walk_active() and w.day.held, "the guided day starts and holds the clock")
	check(not tu.chain.is_empty(), "a teaching dish was chosen from the menu (%s)" % tu.chain.get("recipe", ""))
	await wait(0.6)
	check(tu.view.get("on", false) and String(tu.view.get("id", "")) == "move", "the first step is on screen")
	var seen := await run_walk()
	print("    steps: ", seen)
	check(tu.walk_state == "done", "the whole day was completed by playing it (state %s, at %s)" % [tu.walk_state, step_id()])
	check(GuideMemory.walk_state() == "done", "the profile remembers the guided day is done")
	check(not w.day.held, "the clock runs again")
	var want := ["move", "dash", "pickup", "shelf", "open", "order", "ticket", "serve", "clear", "wash", "bin", "real_table", "shop", "tomorrow"]
	match w.location.supply_mode:
		"market": want.push_back("market")
		"grow":
			want.push_back("printer")
			if not tu.growing_planters().is_empty():
				want.push_back("grow")
		"truck": want.push_back("supplies")
	var missing := want.filter(func(s): return not seen.has(s))
	check(missing.is_empty(), "every expected step was shown and done (missing %s)" % str(missing))
	check(w.day.day == 2 and w.day.phase == GameConst.Phase.MORNING, "the next day started from the OPEN sign")
	p.input_override = false


## The script comes from data: a coffee shop teaches its oven and coffee
## machine (no grill, no chopping); the train its market; the station its
## planters and printer.
func t_adapts() -> void:
	print("[adapts to the place and the menu]")
	await start("orbital", "coffee_shop", {"teach": true, "guide": true})
	var ids := w.tutorial.walk_ids()
	check(ids.has("drink") and ids.has("cook") and not ids.has("chop"), "coffee shop: oven and coffee machine, no chopping %s" % str(ids))
	check(String(w.tutorial.chain.get("cooker", "")).contains("oven"), "the oven is named (%s)" % w.tutorial.chain.get("cooker", ""))
	check(ids.has("printer") and not ids.has("supplies"), "the station: the printer, no truck order")
	await start("orbital", "diner", {"teach": true, "guide": true})
	check(w.tutorial.walk_ids().has("grow") and not w.tutorial.growing_planters().is_empty(), "a diner in orbit is taught its planters")
	await start("express", "bar", {"teach": true, "guide": true})
	ids = w.tutorial.walk_ids()
	check(ids.has("market") and not ids.has("supplies"), "the train: the platform market instead of the truck")
	check(String(w.tutorial.chain.get("cooker", "")).contains("fryer"), "a bar cooks in the fryer (%s)" % w.tutorial.chain.get("cooker", ""))
	await start("main_street", "pizza_parlor", {"teach": true, "guide": true})
	ids = w.tutorial.walk_ids()
	check(ids.has("chop") and ids.has("assemble") and ids.has("supplies"), "pizza parlor: chop and assemble a salad, order from the truck %s" % str(ids))


func t_wrong_actions() -> void:
	print("[wrong actions don't count]")
	await start("main_street", "diner", {"teach": true, "guide": true})
	await run_walk("take_one")
	check(step_id() == "take_one", "reached the take-one step")
	# GRAB lifts the whole crate: not "take one out".
	var base: StringName = w.tutorial.chain["base"]
	for c in w.tutorial.crates_of(base):
		if await stand_by(c):
			await press("grab")
			break
	await wait(1.2)
	check(p.held() is CrateItem and step_id() == "take_one", "lifting the crate with GRAB doesn't finish the step")
	await set_down()
	await take_from_crate(base)
	await wait_until(func(): return step_id() != "take_one", 4.0)
	check(step_id() != "take_one", "USE on the crate does")
	# Chopping something else doesn't count either: put the potato down, wait.
	await wait_until(func(): return step_id() == "chop", 4.0)
	await set_down()
	await wait(1.5)
	check(step_id() == "chop", "the chop step waits for the chop")
	# A tap on the OPEN sign is not the hold it asks for.
	await take_from_crate(base)
	await run_walk("open")
	var sign := w.tutorial.target_of_view() as Fixture
	await stand_at(sign)
	await press("use")
	await wait(0.8)
	check(step_id() == "open" and w.day.phase == GameConst.Phase.MORNING, "a tap on the OPEN sign isn't a hold (%s, phase %d)" % [step_id(), w.day.phase])
	w.tutorial.skip_walk()


func t_held_clock() -> void:
	print("[the clock is held, then released]")
	await start("main_street", "diner", {"teach": true, "guide": true})
	var pl := w.day.prep_left
	await wait(1.5)
	check(is_equal_approx(w.day.prep_left, pl), "no morning countdown during the guided day")
	await run_walk("order")
	check(w.day.phase == GameConst.Phase.SERVICE, "the doors opened from the walkthrough")
	var h := w.day.hour
	var groups := w.customers.active_groups()
	await wait(2.0)
	check(is_equal_approx(w.day.hour, h) and is_equal_approx(w.day.elapsed, 0.0), "no service clock while held (no closing time)")
	check(w.customers.active_groups() == groups and groups == 1, "only the guide's own guest came in")
	check(w.day.rep_mult() == 0.0, "the rating can't move")
	check(w.stats.mul(&"patience") > 4.0, "guests are very patient")
	check(w.tutorial.guest != null and w.tutorial.guest.members.size() == 1, "the first guest is one person")
	w.tutorial.skip_walk()
	await wait(1.0)
	check(not w.day.held and w.day.elapsed > 0.0, "released: the service clock runs")
	check(w.stats.mul(&"patience") < 2.0 and w.day.rep_mult() > 0.0, "patience and the rating are normal again")
	check(w.day.day == 1, "still day one: not behind for having done it")


func t_skip() -> void:
	print("[skipping]")
	GuideMemory.reset(true)
	await start("main_street", "diner", {"teach": true, "guide": true})
	await wait(0.6)
	# The pause menu's "I know this".
	w.hud.pause_menu.open()
	await frames(2)
	var btn: Button = null
	for b in w.hud.pause_menu._list.get_children():
		if b is Button and (b as Button).text.begins_with("I know this"):
			btn = b
	check(btn != null and btn.visible, "the pause menu offers \"I know this\"")
	if btn:
		btn.pressed.emit()
	await wait(0.5)
	check(w.tutorial.walk_state == "skipped" and not w.day.held, "skipped: the day runs normally")
	check(GuideMemory.walk_state() == "skipped", "the profile remembers it was skipped")
	check(not GuideMemory.should_offer_walk(), "the new-game screen won't tick \"Show me how\" again")
	var pl := w.day.prep_left
	await wait(1.0)
	check(w.day.prep_left < pl, "the prep countdown runs")
	w.hud.pause_menu.open()
	await frames(2)
	check(btn and not btn.visible, "no \"I know this\" once it's gone")
	w.hud.pause_menu.close()
	# The new-game screen only offers it to a new profile.
	var panel := NewGamePanel.make()
	add_child(panel)
	await frames(2)
	check(not panel._guide.button_pressed, "\"Show me how\" starts unticked after a skip")
	GuideMemory.reset(true)
	panel.queue_free()
	var panel2 := NewGamePanel.make()
	add_child(panel2)
	await frames(2)
	var fresh := int(Profile.lifetime().get("restaurants", 0)) == 0 and int(Profile.lifetime().get("days", 0)) == 0
	check(panel2._guide.button_pressed == fresh, "...and ticked only for a brand-new profile (%s)" % fresh)
	panel2._guide.button_pressed = true
	var got := []
	panel2.started.connect(func(s, _h): got.push_back(s))
	panel2._pick_mode("career")
	Saves.delete()
	panel2._go(false)
	check(not got.is_empty() and got[0].get("guide", false) and got[0].get("teach", false), "\"Show me how\" asks for the guided day and tips")
	panel2.queue_free()


func t_coop() -> void:
	print("[co-op: anyone finishes a step]")
	GuideMemory.reset(true)
	await start("main_street", "diner", {"teach": true, "guide": true})
	var p2 := w.add_local_player(Inputs.KB_B)
	await wait(0.6)
	check(step_id() == "move", "on the first step")
	p2.input_override = true
	p2.set_input(Vector2(0, 1), false, false, false, false)
	await wait(0.8)
	p2.set_input(Vector2.ZERO, false, false, false, false)
	await wait_until(func(): return step_id() != "move", 4.0)
	check(step_id() != "move", "the second player walking finished it for everyone")
	check(String(w.replicator.shared.get(&"guide", {}).get("id", "")) == w.tutorial.view.get("id", "x"), "the step is on the shared channel for other screens")
	# A screen joining late gets the same step from the snapshot.
	var late := {}
	late = w.replicator.shared.get(&"guide", {}).duplicate()
	check(late.get("on", false) and late.has("text"), "a late joiner would see the current step")
	w.tutorial.skip_walk()


func t_tips() -> void:
	print("[first time tips]")
	GuideMemory.reset(true)
	await start("main_street", "diner", {"teach": true})
	var tu := w.tutorial
	var got := {}
	# Play day one to its evening (an evening tip may come up: noted, finished).
	w.debug_command("start_service", [])
	w.debug_command("end_service", [])
	await wait(0.3)
	w.debug_command("end_service", [])
	await wait(0.4)
	w.debug_command("end_service", [])
	await wait(1.5)
	await drain(got)
	# The first Morning Paper.
	w.day.start_next_day()
	w.day.held = true   # no natural events: the tips below are brought on one by one
	await wait_until(func(): return String(tu.view.get("id", "")) == "paper", 4.0)
	check(String(tu.view.get("id", "")) == "paper", "the first Morning Paper is explained (%s)" % tu.view.get("id", ""))
	w.day.choose_headline(-1)
	await wait_until(func(): return String(tu.view.get("id", "")) != "paper", 8.0)
	check(GuideMemory.has_seen("paper") and String(tu.view.get("id", "")) != "paper", "picking the story finishes the tip (view %s, tip %s, pending %s, beat %.1f, shown %.1f)" % [tu.view.get("id", ""), tu._tip.get("id", ""), w.day.paper_pending(), tu._beat, tu._shown_t])
	# An evening with money: an upgrade, plans, a dish.
	await drain(got)
	w.economy.earn(5000.0, "test")
	w.day.day = 6
	w.economy.reputation = 3.6
	w.day.phase = GameConst.Phase.EVENING
	var t := 0.0
	while t < 40.0 and not (got.has("upgrade") and got.has("dish") and got.has("plans")):
		await drain(got)
		await wait(1.2)
		t += 1.5
	check(got.has("upgrade") and got.has("dish") and got.has("plans"), "upgrade, dish and plans tips fire in an evening with money %s" % str(got.keys()))
	w.day.phase = GameConst.Phase.SERVICE
	await wait(1.2)
	await drain(got)
	# A walkout.
	Events.customer_left.emit(false, Vector3.ZERO)
	await wait_until(func(): return String(tu.view.get("id", "")) == "walkout", 4.0)
	check(String(tu.view.get("id", "")) == "walkout", "the first walkout is explained (%s)" % tu.view.get("id", ""))
	await wait_until(func(): return tu.view.get("id", "") == "walkout_recover", 15.0)
	check(String(tu.view.get("id", "")) == "walkout_recover", "...with how to recover (two steps)")
	await wait_until(func(): return tu._tip.is_empty(), 15.0)
	# A second player: toss and ping, finished by doing them.
	var p2 := w.add_local_player(Inputs.KB_B)
	p2.input_override = true
	await wait_until(func(): return String(tu.view.get("id", "")) == "coop_toss", 4.0)
	check(String(tu.view.get("id", "")) == "coop_toss", "a second player: the toss is explained")
	var it := w.spawn_item(&"potato", {}, {"none": true})
	p.hold(it)
	face_dir(p2.global_position - p.global_position)
	await frames(3)
	await press("alt")
	await wait_until(func(): return String(tu.view.get("id", "")) == "coop_ping", 5.0)
	check(String(tu.view.get("id", "")) == "coop_ping", "tossing finishes it; then the ping")
	if p.held():
		w.despawn(p.take_held())
	await wait(0.4)
	await press("alt")
	await wait_until(func(): return tu._tip.is_empty(), 5.0)
	check(tu._tip.is_empty(), "pinging finishes it")
	# A hazard warning.
	await wait_until(func(): return w.disasters.hazards.phase == PlaceHazards.Phase.NONE, 90.0)   # (a natural one may still be on)
	await drain(got)
	w.disasters.hazards.start(&"power_dip")
	await wait_until(func(): return String(tu.view.get("id", "")).begins_with("hazard"), 4.0)
	check(String(tu.view.get("id", "")) == "hazard_street", "the first hazard warning on Main Street is explained (view %s, tip %s, hz %s %d)" % [tu.view.get("id", ""), tu._tip.get("id", ""), w.disasters.hazards.id, w.disasters.hazards.phase])
	await drain(got)
	await wait(12.0)
	# Each fires once.
	Events.customer_left.emit(false, Vector3.ZERO)
	w.disasters.hazards.start(&"traffic_jam")
	var again := []
	for k in 16:
		var vid := String(tu.view.get("id", ""))
		if vid != "":
			again.push_back(vid)
		await wait(0.25)
	check(again.is_empty(), "nothing fires twice %s" % str(again))
	for id in ["paper", "walkout", "coop", "hazard_street", "upgrade", "dish", "plans"]:
		check(GuideMemory.has_seen(id), "tip %s is remembered" % id)
	# A new restaurant doesn't repeat them.
	await start("main_street", "diner", {"teach": true})
	w.economy.earn(5000.0, "test")
	w.day.phase = GameConst.Phase.EVENING
	w.day.day = 6
	w.economy.reputation = 3.6
	await wait(3.0)
	check(not w.tutorial.view.get("on", false), "a second restaurant doesn't repeat tips already seen (%s)" % w.tutorial.view.get("id", ""))
	w.day.phase = GameConst.Phase.MORNING
	check(w.tutorial.force_tip("rent"), "the rent tip exists")
	await wait(0.6)
	check(String(w.tutorial.view.get("id", "")) == "rent", "the rent tip shows")


func t_tips_log() -> void:
	print("[tips log]")
	var ids := GuideMemory.log_entries().map(func(e): return String(e["id"]))
	for id in ["move", "dash", "pickup", "shelf", "cook", "plate", "order", "ticket", "serve", "wash", "bin", "shop", "paper", "walkout", "coop_toss", "coop_ping"]:
		check(ids.has(id), "the log holds \"%s\"" % id)
	var g := GuideTipsLog.grouped()
	check(g.has("day") and (g["day"] as Array).size() >= GuideScript.DAY_PAGE.size(), "the log has the how-a-day-works page")
	var all_topics := true
	for e in GuideMemory.log_entries():
		if not GuideScript.TOPICS.has(String(e["topic"])):
			all_topics = false
	check(all_topics, "every line has a topic")
	# The panel from the pause menu, with glyphs for the device.
	w.hud.pause_menu.open()
	await frames(2)
	var log := w.hud.pause_menu.get_children().filter(func(c): return c is GuideTipsLog)
	check(not log.is_empty(), "the pause menu has the tips log")
	if log.is_empty():
		return
	var tl := log[0] as GuideTipsLog
	tl.open()
	await frames(3)
	tl.show_topic("moving")
	await frames(2)
	var texts := tl.shown_texts()
	var key := Inputs.glyph(p.device, "grab")
	check(texts.any(func(t): return String(t).contains(key)), "lines show this device's button (%s)" % key)
	check(texts.all(func(t): return not String(t).contains("{grab}")), "no raw tokens on screen")
	check(get_viewport().gui_get_focus_owner() is Button, "keyboard/gamepad focus is in the log")
	tl.close()
	w.hud.pause_menu.close()
	check(GuideText.plain("Press {grab}", [Inputs.PAD_BASE]).contains("[A]"), "a gamepad sees its own button")


func t_checklist() -> void:
	print("[today's checklist]")
	await start("main_street", "diner", {"teach": true})
	await wait_until(func(): return not w.tutorial.loose_crates(false).is_empty(), 30.0)
	var has := func(s: String) -> bool:
		return GuideChecklist.lines(w).any(func(l): return String(l[0]).contains(s))
	check(has.call("on the dock"), "crates on the dock are listed %s" % str(GuideChecklist.lines(w)))
	check(has.call("out of the fridge"), "a chilled crate out of the fridge is listed (urgent)")
	for c in w.tutorial.loose_crates(false):
		var holder: Fixture = null
		for id in [&"fridge", &"shelf", &"counter"]:
			holder = free_slot_fixture(id, c)
			if holder:
				break
		if holder:
			for s in holder.slots:
				if s.can_hold(c):
					s.put(c)
					break
	await frames(2)
	check(not has.call("on the dock"), "...and cleared once they're put away")
	for c in w.tutorial.warm_chilled_crates():
		var fr := free_slot_fixture(&"fridge", c)
		if fr:
			for s in fr.slots:
				if s.can_hold(c):
					(c as Item).detach()
					s.put(c)
					break
	await frames(2)
	check(not has.call("out of the fridge") or w.tutorial.warm_chilled_crates().size() > 0, "chilled crates in the fridge clear the warning")
	var racks := []
	for f in w.grid.all_fixtures():
		var r := (f as Fixture).get_component("DishRack") as DishRack
		if r and r.kind == "plate":
			racks.push_back([r, r.count])
			r.count = 0
	check(has.call("No clean plates"), "no clean plates is listed")
	for e in racks:
		e[0].count = e[1]
	check(not has.call("No clean plates"), "...and cleared with plates back")
	w.debug_command("start_service", [])
	w.debug_command("end_service", [])
	await wait(0.3)
	w.debug_command("end_service", [])
	await wait(0.4)
	w.debug_command("end_service", [])
	await wait(0.4)
	check(w.day.phase == GameConst.Phase.EVENING, "evening")
	w.deliveries.order.clear()
	check(has.call("Nothing ordered"), "nothing ordered for tomorrow is listed in the evening")
	w.deliveries.set_order(Content.supplies_for(w.format)[0].id, 1)
	check(not has.call("Nothing ordered"), "...and cleared by ordering")
	# The card on the HUD: shown in the evening, hidden in service unless urgent.
	var card := w.hud.get_node("GuideChecklist") as GuideChecklist
	card._refresh()
	check(card.visible == not GuideChecklist.lines(w).is_empty(), "the card is shown in the evening when there's something to do")
	var tickets_rect := Rect2(Vector2(w.hud._tickets.position.x, 0), Vector2(w.hud._tickets.size.x, HUD.TOP + PaperTicket.BAND))
	card._place()
	check(not card.get_rect().intersects(tickets_rect), "the checklist stays clear of the ticket rail")


func t_kitchen() -> void:
	print("[test kitchen]")
	var medals := Profile.medals()
	var reached_before := int(Profile.lifetime().get("milestones", 0))
	Saves.active_slot = "teaching_test"
	main.start_offline(false, {"location": "main_street", "format": "diner", "mode": "kitchen"})
	await wait(0.8)
	w = GameWorld.current
	p = w.players()[0]
	var sb := w.sandbox
	check(sb.active and Saves.active_slot == Sandbox.KITCHEN_SLOT, "a test kitchen saves in its own slot")
	check(w.day.held and w.day.day >= Sandbox.UNLOCK_DAY and w.economy.reputation >= 5.0, "the clock is held, every gate open")
	var bp_all := true
	for b in Content.blueprints.values():
		if w.build.blueprint_offered(b) and not w.build.has_blueprint(b.id):
			bp_all = false
	check(bp_all, "every machine plan is owned")
	var learned := w.orders.all_dishes().all(func(id): return w.orders.is_learned(id))
	check(learned, "every dish is learned")
	var up_ok := true
	for u in Content.upgrades.values():
		if w.build.upgrade_offered(u) and not u.is_maxed(w.build.upgrade_level(u.id)) and w.build.upgrade_lock_reason(u) != "" and not w.build.upgrade_lock_reason(u).begins_with("Needs"):
			up_ok = false
	check(up_ok, "no upgrade is locked by day or stars")
	var fx_locked := Content.fixtures.values().filter(func(fd): return fd.purchasable and (fd.only_theme == "" or fd.only_theme == w.location.theme) and (fd.unlock_day > w.day.day or fd.unlock_reputation > w.economy.reputation or not w.build.fixture_unlocked(fd)))
	check(fx_locked.is_empty(), "every part and appliance is in the catalog (%d locked)" % fx_locked.size())
	var u0: UpgradeDef = null
	for u in Content.sorted_values(Content.upgrades):
		if w.build.upgrade_offered(u) and w.build.upgrade_lock_reason(u) == "":
			u0 = u
			break
	check(u0 != null and w.build.buy_upgrade(u0.id), "an upgrade can be bought")
	await frames(3)
	check(w.economy.money >= Sandbox.BANK - 0.5, "...and it was free (money is back to %s)" % GameConst.money(w.economy.money))
	check(w.build.buy_fixture(&"grabber"), "a machine part can be bought")
	await frames(3)
	check(w.economy.money >= Sandbox.BANK - 0.5, "...free as well")
	# Time controls.
	sb.set_speed(2.0)
	check(is_equal_approx(Engine.time_scale, 4.0), "2x speed (on top of the test's own speed)")
	sb.set_speed(0.0)
	check(Engine.time_scale == 0.0, "pause the kitchen")
	sb.set_speed(1.0)
	check(is_equal_approx(Engine.time_scale, 2.0), "back to normal")
	# A test table with a chosen guest and order.
	var g := sb.send_table("family", "fries")
	check(g != null and w.day.phase == GameConst.Phase.SERVICE, "a test table comes in (the doors open)")
	await wait_until(func(): return g.state >= CustomerGroup.State.WAITING_FOOD, 40.0)
	var all_fries := true
	for m in g.members:
		for o in m.orders:
			if StringName(o["recipe"]) != &"fries":
				all_fries = false
	check(g.state >= CustomerGroup.State.WAITING_FOOD and all_fries and not w.orders.tickets.is_empty(), "...ordering what was chosen (fries)")
	var n := sb.fill_tickets()
	check(n > 0, "fill the tickets sends a table for every free table (%d)" % n)
	await wait(8.0)
	check(w.orders.tickets.size() > 2, "the ticket rail fills up (%d tickets)" % w.orders.tickets.size())
	await wait(2.0)
	check(is_equal_approx(w.day.elapsed, 0.0) and w.day.phase == GameConst.Phase.SERVICE, "no closing time")
	sb.close_doors()
	check(w.day.phase == GameConst.Phase.MORNING and w.customers.active_groups() == 0, "close the doors")
	check(Profile.medals() == medals and int(Profile.lifetime().get("milestones", 0)) == reached_before and w.career.reached.is_empty(), "no medals, milestones or career in a test kitchen")
	# The layout code round trip.
	var counter := w.grid.fixtures_of(&"counter")[0] as Fixture
	var free := TU.free_block_in(w.grid, [&"kitchen", &"dining", &"storage"], Vector2i(1, 1))
	check(free.size != Vector2i.ZERO, "a free cell for a new part")
	w.spawn_fixture(&"conveyor", free.position, 1)
	var before := _layout_set()
	var code := sb.export_code()
	print("    code length: ", code.length())
	check(code.begins_with(Sandbox.CODE_PREFIX) and code.length() < 1200, "the layout is a short text code (%d letters)" % code.length())
	check(not Sandbox.decode(code).is_empty() and Sandbox.decode("MEC1.12.nonsense").is_empty() and Sandbox.decode("hello").is_empty(), "codes decode; junk doesn't")
	check(sb.import_code(code), "importing a code opens a new kitchen")
	await wait(1.2)
	w = GameWorld.current
	var after := _layout_set()
	check(w.sandbox.active and after == before, "the imported kitchen has every piece where it was (%d pieces)" % after.size())
	check(not w.grid.fixtures_of(&"conveyor").is_empty(), "including the part that was added")
	# Saved in its slot; reset.
	check(w.sandbox.save_kitchen() and Saves.has_save(Sandbox.KITCHEN_SLOT), "the kitchen saves to its own slot")
	check(String(Saves.meta("teaching_test").get("mode", "career")) != "kitchen", "...not over the restaurant slot")
	var m := Saves.meta(Sandbox.KITCHEN_SLOT)
	check(String(m.get("mode", "")) == "kitchen", "the save says it's a test kitchen")
	w.sandbox.reset()
	await wait(1.2)
	w = GameWorld.current
	check(w.sandbox.active and w.grid.fixtures_of(&"conveyor").is_empty(), "reset: a fresh kitchen from the place's layout")
	# Loading the saved kitchen.
	main.start_offline(true)
	await wait(1.0)
	w = GameWorld.current
	check(w.sandbox.active and w.day.held, "the saved kitchen opens again as a test kitchen")
	check(not w.day.paper_pending(), "no Morning Paper in a test kitchen")
	main.return_to_menu()
	await wait(0.5)
	check(Saves.active_slot == "teaching_test", "back at the title, the restaurant slot is active again (%s)" % Saves.active_slot)
	main.start_offline(false, {"location": "main_street", "format": "diner"})
	await wait(0.5)
	w = GameWorld.current


## Notes whatever tip is up and finishes it (as if read), so the next one
## being tested can come.
func drain(got: Dictionary) -> void:
	var tu := w.tutorial
	var guard := 0
	while not tu._tip.is_empty() and guard < 20:
		guard += 1
		got[String(tu._tip["id"])] = true
		tu._tip = {}
		tu._tip_i = -1
		tu._entered = false
		await wait(0.3)


func _layout_set() -> Array:
	var out := []
	for f in w.grid.all_fixtures():
		if (f as Fixture).def.id != &"market_stall":
			out.push_back("%s@%d,%d,%d" % [(f as Fixture).def.id, (f as Fixture).cell.x, (f as Fixture).cell.y, posmod((f as Fixture).rot, 4)])
	out.sort()
	return out
