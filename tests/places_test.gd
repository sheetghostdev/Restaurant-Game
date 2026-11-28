extends Node
## Headless test of the three places (package L1): every place with every
## kind of restaurant builds, fills its station slots, lets guests reach every
## seat and the way out without crossing the kitchen, keeps its supply route
## and staff routes; then every expansion is bought in order and all of that
## is checked again, with the kitchen floor count, the camera framing and the
## scenery. Then each place's two hazards (warned ahead, biting, softened by
## their upgrade) and opening saves from before the new floor plans.
## Run: tools/dev/gd.sh test places_test

const PLACES := [&"main_street", &"express", &"orbital"]
const FORMATS := [&"diner", &"coffee_shop", &"pizza_parlor", &"bar"]
const SLOT := "places_test"
const TU := preload("res://tests/test_util.gd")   # (read its header: how to wait in this suite)

var failures := 0
var checks := 0
var main: Node
var w: GameWorld
var _log: Array[String] = []


func _ready() -> void:
	Saves.active_slot = SLOT
	Saves.delete()
	TU.fast_time()
	main = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await get_tree().process_frame
	var only := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--only="):
			only = a.substr(7)
	if only == "" or only == "build":
		for loc in PLACES:
			for fmt in FORMATS:
				await t_place(loc, fmt, fmt == &"diner")
	if only == "" or only == "hazards":
		await t_street_hazards()
		await t_train_hazards()
		await t_station_hazards()
	if only == "" or only == "saves":
		await t_old_saves()
	print("")
	print("==== %d checks, %d failures ====" % [checks, failures])
	for l in _log:
		print(l)
	Saves.delete()
	TU.slow_time()
	get_tree().quit(1 if failures > 0 else 0)


func check(cond: bool, msg: String) -> void:
	checks += 1
	if cond:
		print("  ok   ", msg)
	else:
		failures += 1
		print("  FAIL ", msg)
		_log.push_back("FAIL: " + msg)


## `sec` seconds of GAME time (physics frames), not a timer: see test_util.gd.
## Only for "let this much time pass"; to wait for something use TU.until.
func wait(sec: float) -> void:
	await TU.sim(get_tree(), sec)


## Waits for the world of a freshly started or loaded game to exist.
func _world_up(old: Object) -> void:
	await TU.until(get_tree(), func(): return GameWorld.current != null and GameWorld.current != old and not GameWorld.current.players().is_empty(), 30.0, "the world to start")
	await TU.sim(get_tree(), 0.2)


func start(loc: StringName, fmt: StringName) -> void:
	Saves.delete()
	var old: Object = w
	main.start_offline(false, {"location": String(loc), "format": String(fmt)})
	await _world_up(old)
	w = GameWorld.current
	w.day.auto_open = false


# -----------------------------------------------------------------------------
# Building, routes and growth
# -----------------------------------------------------------------------------

func t_place(loc: StringName, fmt: StringName, full: bool) -> void:
	print("[%s · %s]" % [loc, fmt])
	await start(loc, fmt)
	var tag := "%s/%s" % [loc, fmt]
	check(w != null and w.location.id == loc and w.format.id == fmt and w.builder.get_child_count() > 3, "%s: the world builds" % tag)
	# Station slots, in order, hold the restaurant type's equipment.
	var slots: Array = w.layout_data().get("stations", [])
	var filled := 0
	var want := 0
	for i in mini(slots.size(), w.format.stations.size()):
		if w.format.stations[i] == &"":
			continue
		want += 1
		var f := w.grid.fixture_at(Vector2i(int(slots[i][0]), int(slots[i][1])))
		if f and f.def_id == w.format.stations[i]:
			filled += 1
	check(slots.size() == 8 and filled == want, "%s: all %d station slots filled (%d)" % [tag, want, filled])
	var shelves: Array = w.layout_data().get("pantry", [])
	var stocked := 0
	for c in shelves:
		var sf := w.grid.fixture_at(Vector2i(int(c[0]), int(c[1])))
		if sf and sf.primary_slot() and sf.primary_slot().item != null:
			stocked += 1
	check(shelves.size() == 4 and stocked == mini(w.format.pantry.size(), 4), "%s: opening stock on the pantry shelves (%d)" % [tag, stocked])
	check(w.grid.delivery_zone.size() >= 4 and w.grid.street.has("player_spawn") and w.grid.street.has("staff_spawn"), "%s: delivery spot and spawns" % tag)
	_routes(tag + " start")
	_supply(tag)
	if not full:
		return
	# Grow: every expansion, in the order the place offers them.
	var kitchen0 := w.grid.kitchen_cells().size()
	w.day.day = 30
	w.economy.reputation = 5.0
	w.economy.money = 99999.0
	var kitchen_steps := 0
	var dining_steps := 0
	var ktype := w.grid.kitchen_type()
	for id in w.location.expansions:
		var e: ExpansionDef = Content.expansions[id]
		var before := w.grid.kitchen_cells().size()
		var ok := w.build.buy_expansion(id)
		await wait(0.2)
		check(ok, "%s: built %s" % [tag, e.display_name])
		if w.grid.kitchen_cells().size() > before:
			kitchen_steps += 1
		var rt := Content.room_type(e.room_type)
		if rt and rt.customer_area:
			dining_steps += 1
		_routes("%s + %s" % [tag, id])
	var kitchen1 := w.grid.kitchen_cells().size()
	print("    kitchen floor: %d at the start, %d fully grown (%s)" % [kitchen0, kitchen1, ktype])
	check(kitchen1 >= 150, "%s: kitchen floor fully grown is %d cells (≥150)" % [tag, kitchen1])
	check(kitchen_steps >= 3, "%s: the kitchen grows in %d steps (≥3)" % [tag, kitchen_steps])
	check(dining_steps >= 2, "%s: the dining side grows in %d steps (≥2)" % [tag, dining_steps])
	check(w.build.available_expansions().is_empty(), "%s: nothing left to build" % tag)
	_supply(tag + " grown")
	await _camera_frames(tag + " grown")


## Guests: every seat and the way out, never through staff-only rooms.
## Staff: every station, shelf, delivery spot, table and the front door.
func _routes(tag: String) -> void:
	var g := w.grid
	var fd := g.front_door
	var entry := Vector2i(fd.x, fd.y)
	var outside := Vector2i(fd.z, fd.w)
	var spawn_a := g.street_point("spawn_a")
	var spawn_b := g.street_point("spawn_b")
	var queue := g.street_point("queue")
	check(g.guest_nav.reachable(spawn_a, entry) and g.guest_nav.reachable(entry, spawn_b) and g.guest_nav.reachable(spawn_a, queue),
		"%s: guests get from the street to the door and back out" % tag)
	check(g.is_customer_area(entry) and not g.is_staff_only(outside), "%s: the front door opens into the dining room" % tag)
	var seats := 0
	var bad_seat := ""
	var through_staff := ""
	var tables_without := 0
	for cl in w.customers.clusters():
		if (cl["seats"] as Array).is_empty():
			tables_without += 1
		for s in cl["seats"]:
			var t: Fixture = s["table"]
			var c: Vector2i = t.cell + SeatingTable.SIDES[s["side"]]
			seats += 1
			if not g.guest_nav.reachable(spawn_a, c):
				bad_seat = str(c)
			var path := g.guest_nav.find_path(GameConst.cell_center(spawn_a), c, false)
			for p in path:
				if g.is_staff_only(GameConst.world_to_cell(p)):
					through_staff = str(GameConst.world_to_cell(p))
	var tables := 0
	for f in g.all_fixtures():
		if f.get_component("SeatingTable"):
			tables += 1
	check(seats >= tables and bad_seat == "" and tables_without == 0, "%s: guests reach all %d seats at %d tables %s" % [tag, seats, tables, bad_seat])
	check(through_staff == "", "%s: no guest path crosses a staff-only room %s" % [tag, through_staff])
	var staff_cells := 0
	for r in g.rooms:
		var rect: Rect2i = r["rect"]
		for x in range(rect.position.x, rect.end.x):
			for z in range(rect.position.y, rect.end.y):
				if g.is_staff_only(Vector2i(x, z)) and g.guest_nav._ok(Vector2i(x, z)):
					staff_cells += 1
	check(staff_cells == 0, "%s: guests can't step into the kitchen side" % tag)
	# Staff routes, from where hired help appears.
	var from := g.street_point("staff_spawn")
	var missing: Array[String] = []
	for f in g.all_fixtures():
		if f.lifted or f.def_id == &"market_stall":
			continue
		if not _can_use(from, f):
			missing.push_back("%s@%s" % [f.def_id, f.cell])
	for c in g.delivery_zone:
		if not g.nav.reachable(from, c):
			missing.push_back("drop%s" % c)
	if not g.nav.reachable(from, entry):
		missing.push_back("front door")
	check(missing.is_empty(), "%s: staff can get to everything (%s)" % [tag, ", ".join(missing)])
	# Nothing in the scenery stands inside a room.
	var inside := _scenery_inside()
	check(inside.is_empty(), "%s: no scenery inside a room %s" % [tag, inside])


## A fixture is usable if a walkable cell next to it, or diagonally next to
## it with no wall in the way (hands reach a corner counter), can be reached.
func _can_use(from: Vector2i, f: Fixture) -> bool:
	for d in [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT, Vector2i(1, 1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(-1, -1)]:
		var n: Vector2i = f.cell + d
		if w.grid.walkable(n) and not w.grid.line_crosses_wall(GameConst.cell_center(f.cell), GameConst.cell_center(n)) and w.grid.nav.reachable(from, n):
			return true
	return false


## Every scenery piece standing in a room, as text ("" if none): layout
## props, the train's rolling stock and lineside scenery, Main Street's
## walkers, the station's ships.
func _scenery_inside() -> String:
	var out: Array[String] = []
	var props := w.builder.get_node_or_null("Props")
	if props:
		for n in props.get_children():
			if n is Node3D and not n.has_meta(&"indoor") and not String(n.name).begins_with("@") and not (n is Light3D) and not (n is Label3D):
				var p := (n as Node3D).global_position
				if w.grid.in_any_room(Vector2(p.x, p.z)):
					out.push_back("%s(%.1f,%.1f)" % [n.name, p.x, p.z])
	var tl := w.theme_node as TrainLine
	if tl:
		for e in tl._scenery_parts:
			var p2: Vector3 = (e[0] as Node3D).global_position
			if p2.y > -0.5 and _in_indoor_room(Vector2(p2.x, p2.z)):   # (sleepers lie on the track bed, under the floor)
				out.push_back("lineside(%.1f,%.1f)" % [p2.x, p2.z])
		var cars := tl.get_node_or_null("Cars")
		for n2 in cars.get_children() if cars else []:
			if n2.name.begins_with("locomotive") or n2.name.begins_with("passenger_car"):
				var x0 := (n2 as Node3D).global_position.x
				var span := [0.5, 4.0, 8.5] if n2.name.begins_with("locomotive") else [-3.5, 0.0, 3.5]
				for dx in span:
					if _in_indoor_room(Vector2(x0 + dx, 3.0)):
						out.push_back("%s(%.1f)" % [n2.name, x0 + dx])
	var sl := w.theme_node as StreetLife
	if sl:
		for e2 in sl._walkers:
			var p3: Vector3 = (e2[0] as Node3D).global_position
			if w.grid.in_any_room(Vector2(p3.x, p3.z)):
				out.push_back("walker(%.1f,%.1f)" % [p3.x, p3.z])
	var so := w.theme_node as SpaceOrbit
	if so:
		for e3 in so._ships:
			var p4: Vector3 = (e3[0] as Node3D).global_position
			if p4.y > -3.0:
				out.push_back("ship at deck height")
	return ", ".join(out)


func _in_indoor_room(p: Vector2) -> bool:
	for r in w.grid.rooms:
		var rt := Content.room_type(r["type"])
		if rt and not rt.outdoor and Rect2(r["rect"]).has_point(p):
			return true
	return false


## How supplies arrive here still works: the truck's drop spot, the train's
## platform market, the station's planters and printer.
func _supply(tag: String) -> void:
	var g := w.grid
	var from := g.street_point("staff_spawn")
	match w.location.supply_mode:
		"truck":
			var path: Array = g.street.get("truck_path", [])
			var last := Vector2(float(path[-1][0]), float(path[-1][1])) if not path.is_empty() else Vector2.ZERO
			var near := INF
			for c in g.delivery_zone:
				near = minf(near, last.distance_to(Vector2(c) + Vector2(0.5, 0.5)))
			check(path.size() >= 2 and near < 5.0 and not g.in_any_room(last), "%s: the truck backs up to the drop spot (%.1f m)" % [tag, near])
		"market":
			var cells: Array = w.layout_data().get("market_cells", [])
			var ok := not cells.is_empty()
			for c in cells:
				var mc := Vector2i(int(c[0]), int(c[1]))
				var plat := g.room_at(mc)
				if plat.is_empty() or plat["id"] != &"platform" or not g.nav.reachable(from, mc + Vector2i(0, -1)):
					ok = false
			check(ok and not w.grid.fixtures_of(&"market_stall").is_empty(), "%s: market stalls on the platform, reachable through the doors" % tag)
		"grow":
			var growers := g.fixtures_of(&"hydro_planter")
			var printers := g.fixtures_of(&"food_printer")
			var ok2 := growers.size() >= 4 and printers.size() >= 1
			for f in growers + printers:
				if not _can_use(from, f):
					ok2 = false
			check(ok2, "%s: planters (%d) and the printer within reach" % [tag, growers.size()])


## With the overview on, all four corners of the building are on screen.
func _corners_off() -> int:
	var b := Rect2(w.grid.building_bounds())
	var vp := w.camera.get_viewport().get_visible_rect().size
	var off := 0
	for c in [b.position, Vector2(b.end.x, b.position.y), Vector2(b.position.x, b.end.y), b.end]:
		var sp := w.camera.unproject_position(Vector3(c.x, 0.0, c.y))
		if sp.x < -2.0 or sp.y < -2.0 or sp.x > vp.x + 2.0 or sp.y > vp.y + 2.0:
			off += 1
	return off


func _camera_frames(tag: String) -> void:
	w.camera.overview = true
	w.camera.snap()
	await wait(0.5)
	await TU.until(get_tree(), func(): return _corners_off() == 0, 10.0, "the overview camera to settle on the whole place")
	var off := _corners_off()
	check(off == 0, "%s: the camera frames the whole place (%d corners off screen)" % [tag, off])
	w.camera.overview = false


# -----------------------------------------------------------------------------
# Hazards
# -----------------------------------------------------------------------------

func hz() -> PlaceHazards:
	return w.disasters.hazards


## Starts `id`, checks the warning comes at least five seconds ahead, then
## waits until it bites.
func _warned(id: StringName, tag: String) -> void:
	check(hz().start(id), "%s: %s starts" % [tag, id])
	check(hz().id == id and hz().phase == PlaceHazards.Phase.WARNING and hz().left >= 5.0, "%s: warned %.0f s ahead" % [tag, hz().left])
	check(w.theme_node.status_line().contains(Content.events[id].display_name), "%s: the HUD counts down (%s)" % [tag, w.theme_node.status_line().replace("\n", " / ")])
	await wait(2.0)
	check(hz().phase == PlaceHazards.Phase.WARNING, "%s: still only a warning 2 s in" % tag)


func _until_active() -> void:
	await TU.until(get_tree(), func(): return hz().phase != PlaceHazards.Phase.WARNING, 60.0, "the warning to run out")


func _until_done() -> void:
	await TU.until(get_tree(), func(): return hz().phase == PlaceHazards.Phase.NONE, 90.0, "the hazard to pass")


func _own(upgrade: StringName, level: int) -> void:
	w.day.day = maxi(w.day.day, 10)
	w.economy.money = 99999.0
	while w.build.upgrade_level(upgrade) < level:
		if not w.build.buy_upgrade(upgrade):
			check(false, "could buy %s" % upgrade)
			return


func t_street_hazards() -> void:
	print("[Main Street hazards]")
	await start(&"main_street", &"diner")
	var sl := w.theme_node as StreetLife
	check(sl != null, "Main Street has its street life")
	check(sl != null and sl._walkers.size() >= 4, "people walk along the pavements")
	# Traffic jam: deliveries held up.
	w.deliveries.schedule_extra([{"supply": "supply_buns"}], 3.0, "Test delivery")
	var due: float = w.deliveries.pending[-1]["at"]
	await _warned(&"traffic_jam", "traffic jam")
	check(sl._jam.size() >= 4, "cars back up along the road (%d)" % sl._jam.size())
	await _until_active()
	var late: float = w.deliveries.pending[-1]["at"] - due if not w.deliveries.pending.is_empty() else 0.0
	check(late >= PlaceHazards.JAM_DELAY * 0.95, "the delivery is %.0f s late" % late)
	hz().left = 0.1
	await _until_done()
	_own(&"back_alley_route", 1)
	w.deliveries.schedule_extra([{"supply": "supply_buns"}], 3.0, "Test delivery")
	due = w.deliveries.pending[-1]["at"]
	check(hz().start(&"traffic_jam"), "another jam")
	await _until_active()
	var late2: float = w.deliveries.pending[-1]["at"] - due
	check(late2 < late * 0.5, "with the back-alley route it's only %.0f s late" % late2)
	hz().left = 0.1
	await _until_done()
	# Power dip: powered machines stop.
	var grill: Fixture = w.grid.fixtures_of(&"grill")[0]
	await _warned(&"power_dip", "power dip")
	check(sl._flicker, "the street lights flicker before it")
	check(grill.is_working(), "machines still run during the warning")
	await _until_active()
	check(not grill.is_working() and w.builder.power_dim > 0.0, "the grill stops and the lights dim")
	await _until_done()
	check(grill.is_working() and w.builder.power_dim == 0.0, "power's back")
	_own(&"backup_generator", 2)
	check(hz().start(&"power_dip"), "another dip")
	await _until_active()
	check(grill.is_working(), "with the backup generator the grill keeps going")
	await _until_done()


func t_train_hazards() -> void:
	print("[train hazards]")
	await start(&"express", &"diner")
	var tl := w.theme_node as TrainLine
	w.debug_command("start_service", [])
	await TU.until(get_tree(), func(): return tl.state == TrainLine.State.MOVING, 60.0, "the train to pull out")
	check(tl.state == TrainLine.State.MOVING, "the train is moving")
	# Tunnel: dark, and hand work slows.
	await _warned(&"tunnel", "tunnel")
	check(tl._tunnel != null and tl._tunnel.position.x > tl._nose_x(), "the tunnel mouth comes up the line ahead of the engine")
	await _until_active()
	var chop := w.stats.mul(&"chop_speed")
	check(chop < 0.7 and w.builder.dark > 0.5 and hz()._overlay != null, "lights out: chopping at %d%%" % roundi(chop * 100))
	await _until_done()
	check(is_equal_approx(w.stats.mul(&"chop_speed"), 1.0) and w.builder.dark == 0.0, "out of the tunnel")
	_own(&"battery_lamps", 1)
	check(hz().start(&"tunnel"), "another tunnel")
	await _until_active()
	check(w.stats.mul(&"chop_speed") >= 0.85, "with battery lamps chopping is at %d%%" % roundi(w.stats.mul(&"chop_speed") * 100))
	await _until_done()
	# Rough track: a tall stack in hand topples.
	var p: PlayerCharacter = w.players()[0]
	p.global_position = Vector3(13.5, 0, 2.5)
	var pile: DishItem = w.spawn_item(&"dishware", {"p": 4, "m": 0})
	p.hold(pile)
	await _warned(&"rough_track", "rough track")
	check(tl._board != null, "a warning board by the line")
	check(p.held() == pile, "nothing falls during the warning")
	await _until_active()
	# (The stack is gone from their hands. When all four plates break the game despawns
	# the pile itself, so do not compare with `pile` inside the wait: it may be freed.)
	await TU.until(get_tree(), func(): return p.held() == null or hz().phase == PlaceHazards.Phase.NONE, 90.0, "the stack to rattle out of their hands")
	check(p.held() == null or (is_instance_valid(pile) and p.held() != pile), "the stack of four rattled out of their hands (waited %.0f s)" % TU.last_wait)
	await _until_done()
	_own(&"sprung_bogies", 2)
	if p.held():
		w.despawn(p.take_held())
	var pile2: DishItem = w.spawn_item(&"dishware", {"p": 4, "m": 0})
	p.hold(pile2)
	check(hz().start(&"rough_track"), "more rough track")
	await _until_active()
	await _until_done()
	check(p.held() == pile2, "with sprung bogies the stack stays put through the whole stretch")
	check(w.grid.is_inside(GameConst.world_to_cell(p.global_position)), "nobody was moved")


func t_station_hazards() -> void:
	print("[station hazards]")
	await start(&"orbital", &"diner")
	var so := w.theme_node as SpaceOrbit
	check(so != null and so._ships.size() >= 2, "shuttles pass the station")
	# Gravity hiccup: loose things drift.
	var crate: CrateItem = w.spawn_crate(&"supply_buns", -1, {"floor": [11.5, 0.0, 5.5, 0.0]})
	var at := crate.global_position
	await _warned(&"gravity_hiccup", "gravity hiccup")
	check(not so._beacons.is_empty(), "warning beacons flash")
	await _until_active()
	await _until_done()
	var moved := Vector2(crate.global_position.x - at.x, crate.global_position.z - at.z).length()
	check(moved > 0.6 and w.grid.is_inside(GameConst.world_to_cell(crate.global_position)) and crate.is_loose(), "the crate drifted %.1f m and landed indoors" % moved)
	_own(&"mag_floor", 2)
	at = crate.global_position
	check(hz().start(&"gravity_hiccup"), "another hiccup")
	await _until_active()
	await _until_done()
	check(crate.global_position.distance_to(at) < 0.01, "with magnetic floors it stays put")
	# Solar flare: planters and printer stop.
	var pl: Fixture = w.grid.fixtures_of(&"hydro_planter")[0]
	var pr: Fixture = w.grid.fixtures_of(&"food_printer")[0]
	await _warned(&"solar_flare", "solar flare")
	check(so._flare != null, "the flare glows over the planet")
	check(pl.is_working(), "planters still grow during the warning")
	await _until_active()
	var g := pl.get_component("Grower") as Grower
	var prog := g.progress
	await wait(1.0)
	check(not pl.is_working() and not pr.is_working() and is_equal_approx(g.progress, prog), "planters and printer shut down")
	await _until_done()
	check(pl.is_working() and pr.is_working(), "back on after the flare")
	_own(&"flare_shield", 2)
	check(hz().start(&"solar_flare"), "another flare")
	await _until_active()
	check(pl.is_working() and pr.is_working(), "with shielding they keep going")
	await _until_done()


# -----------------------------------------------------------------------------
# Saves from before the new floor plans
# -----------------------------------------------------------------------------

func _write_save(d: Dictionary) -> void:
	Saves.delete()
	DirAccess.make_dir_recursive_absolute(Saves.DIR)
	var f := FileAccess.open(Saves.path_for(), FileAccess.WRITE)
	f.store_string(JSON.stringify(d))
	f.close()


func _read(path: String) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	var d = JSON.parse_string(f.get_as_text())
	return d if d is Dictionary else {}


func _reload() -> bool:
	main._hide_menu()
	var old: Object = w
	var ok: bool = main._launch(true)
	await _world_up(old)
	w = GameWorld.current
	if w:
		w.day.auto_open = false
	return ok


## Every fixture on a cell of its own, where it may stand.
func _all_placed() -> String:
	var seen := {}
	for f in w.all_of_kind(&"fixture"):
		var fx := f as Fixture
		if fx.def_id == &"market_stall":
			continue   # the platform market: set up by the train at each stop
		if seen.has(fx.cell) or w.grid.fixture_at(fx.cell) != fx or not w.grid.can_place(fx.cell, fx.def, fx):
			return "%s@%s" % [fx.def_id, fx.cell]
		seen[fx.cell] = true
	return ""


func t_old_saves() -> void:
	print("[saves from the old floor plans]")
	# A genuine v1 Main Street save, with a kitchen extension and a dish room
	# built on the old plan (the dish room is no longer offered).
	var ms := _read("res://tests/fixtures/v1_main_street_day3.json")
	ms["layout"]["built_expansions"] = ["kitchen_extension", "dish_room"]
	for r in ms["layout"]["rooms"]:
		if r["id"] == "kitchen":
			r["rect"] = [9, -3, 7, 12]
	ms["layout"]["rooms"].push_back({"id": "dish_room", "type": "kitchen", "rect": [9, -7, 7, 4]})
	ms["entities"].push_back({"k": "fixture", "id": 9901, "def": "sink", "st": {}, "loc": {"cell": [10, -7], "rot": 0}})
	var money: float = ms["economy"]["money"]
	_write_save(ms)
	check(await _reload() and w.location.id == &"main_street", "an old Main Street save opens")
	check(w.grid.plan == 2 and w.grid.room_by_id(&"storage") >= 0 and (w.grid.rooms[w.grid.room_by_id(&"storage")]["rect"] as Rect2i).position.y == -4, "it moved into the new floor plan")
	check(&"kitchen_extension" in w.grid.built_expansions and not (&"dish_room" in w.grid.built_expansions), "the kitchen extension was rebuilt; the dish room wasn't")
	check(absf(w.economy.money - (money + Content.expansions[&"dish_room"].price)) < 0.01, "the dish room was refunded (%s)" % GameConst.money(w.economy.money - money))
	check(_all_placed() == "", "every fixture has a valid spot %s" % _all_placed())
	check(w.grid.fixtures_of(&"sink").size() + _packages(&"sink") >= 2, "the dish room's sink wasn't lost")
	_routes("old Main Street")
	# A genuine v1 train save.
	_write_save(_read("res://tests/fixtures/v1_express_day2.json"))
	check(await _reload() and w.location.id == &"express", "an old Dining Car Express save opens")
	check(w.grid.plan == 2 and _all_placed() == "", "on the new plan, every fixture placed %s" % _all_placed())
	_routes("old train")
	# The station on its old plan: hub-less, planters along the galley side.
	await start(&"orbital", &"coffee_shop")
	var d := w.make_save()
	d["layout"] = {"lot": [-8, -4, 32, 15], "rooms": [
		{"id": "airlock", "type": "airlock", "rect": [-4, 3, 4, 3]}, {"id": "dining", "type": "lounge", "rect": [0, 0, 9, 9]},
		{"id": "kitchen", "type": "space_galley", "rect": [9, 0, 7, 9]}, {"id": "hydro", "type": "hydroponics", "rect": [16, 0, 5, 4]},
		{"id": "cargo", "type": "cargo", "rect": [16, 4, 5, 5]}],
		"openings": [[8, 3, 9, 3, "swing"], [15, 4, 16, 4, "door"], [18, 3, 18, 4, "door"]],
		"front_door": [0, 4, -1, 4], "delivery_zone": [[17, 5], [18, 5], [17, 6], [18, 6]],
		"street": {"spawn_a": [-3, 3], "spawn_b": [-3, 5], "queue": [-1, 4], "queue_dir": [-1, 0], "player_spawn": [12, 5], "staff_spawn": [19, 6]},
		"built_expansions": ["galley_module"]}
	var planters := 0
	for e in d["entities"]:
		if e["k"] == "fixture" and e["def"] == "hydro_planter":
			e["loc"] = {"cell": [16 + planters, 0], "rot": 0}
			planters += 1
	d["meta"]["phase"] = "morning"
	_write_save(d)
	check(await _reload() and w.location.id == &"orbital", "an old Orbital Galley save opens")
	check(w.grid.plan == 2 and &"galley_module" in w.grid.built_expansions, "on the new plan, its galley module docked again")
	check(_all_placed() == "", "every fixture placed %s" % _all_placed())
	check(w.grid.fixtures_of(&"hydro_planter").size() + _packages(&"hydro_planter") == 4, "all four planters kept")
	_routes("old station")
	Saves.delete()


func _packages(def_id: StringName) -> int:
	var n := 0
	for it in w.items_in_world():
		if it is PackageItem and (it as PackageItem).fixture_def() and (it as PackageItem).fixture_def().id == def_id:
			n += 1
	return n
