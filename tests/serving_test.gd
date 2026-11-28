extends Node
## Headless test of serving and returning (package A3, Machines III): order
## pads, the dining belt and its fairness rules, the heated pass and the
## waiter (yielding to a player), the dish drop, the self-starting
## dishwasher and the way back to the racks, the table board, dining-room
## placement rules, the dessert round through a pad and a belt, two
## end-to-end proofs nobody touches, conservation over a busy 90 seconds, and
## each of the three places. Positions come from the live layout
## (tests/test_util.gd). The simulation is run by hand (sim()), seeded.
## Run: tools/dev/gd.sh test serving_test

const TU := preload("res://tests/test_util.gd")

## The kitchen stand-in: a buffer shelf the test loads with finished dishes
## for the open tickets (see cook_tickets). When a real ticket assembler
## exists, this is the one line to change: name its fixture id here and the
## shelf-loading step switches itself off.
const KITCHEN := &"buffer_shelf"

const DIRS: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]

var failures := 0
var checks := 0
var main: Node
var w: GameWorld
var p: PlayerCharacter
var place_id := ""
var _log: Array[String] = []
var _placed: Array = []
var _menu_keep: Array[StringName] = []
## --only=<part of a test name> runs just those (and the places with "place").
var _only := ""


func _ready() -> void:
	Saves.active_slot = "serving_test"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--only="):
			_only = a.substr(7)
	Saves.delete()
	Engine.time_scale = 4.0
	seed(4242)
	main = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await get_tree().process_frame
	await start_place("main_street")
	t_pad_fitting()
	await open_service()
	var tests := [t_pass, t_dish_drop, t_washer, t_sink_and_bin, t_board, t_pad_orders, t_fairness,
		t_wrong_dishes, t_unwanted, t_placement, t_waiter, t_waiter_clears, t_e2e_belt, t_e2e_waiter, t_dessert,
		t_conservation, t_online_state]
	for t in tests:
		if _only == "" or String(t.get_method()).contains(_only):
			t.call()
	for loc in ["express", "orbital"]:
		if _only != "" and not loc.contains(_only) and _only != "place":
			continue
		await start_place(loc)
		await open_service()
		t_place(loc)
	print("")
	print("==== %d checks, %d failures ====" % [checks, failures])
	for l in _log:
		print(l)
	Saves.delete()
	Engine.time_scale = 1.0
	get_tree().quit(1 if failures > 0 else 0)


# -----------------------------------------------------------------------------
# Helpers
# -----------------------------------------------------------------------------

func check(cond: bool, msg: String) -> void:
	checks += 1
	if cond:
		print("  ok   ", msg)
	else:
		failures += 1
		print("  FAIL ", msg)
		_log.push_back("FAIL: [%s] %s" % [place_id, msg])


func wait(sec: float) -> void:
	await get_tree().create_timer(sec).timeout


func start_place(loc: String) -> void:
	place_id = loc
	print("[%s]" % loc)
	_placed.clear()
	main.start_offline(false, {"location": loc, "format": "diner"})
	await wait(0.8)
	w = GameWorld.current
	p = w.players()[0]
	w.day.auto_open = false
	w.economy.money = 100000.0
	for b in Content.blueprints.values():
		if not w.build.blueprints.has((b as BlueprintDef).id):
			w.build.blueprints.push_back((b as BlueprintDef).id)
	park_player()


## The player stands out of the way (on the delivery dock) and touches nothing.
func park_player() -> void:
	var c: Vector2i = w.grid.delivery_zone[0] if not w.grid.delivery_zone.is_empty() else Vector2i(-3, -3)
	p.global_position = GameConst.cell_center(c)
	p.velocity = Vector3.ZERO
	if p.held():
		w.despawn(p.held())


func open_service() -> void:
	w.debug_command("start_service", [])
	await wait(0.3)
	w.customers.schedule.clear()
	w.customers.clear_all()
	w.stats.set_source(&"test:patient", {&"patience": {"mul": 20.0}})
	manual()


## The test runs the host's simulation itself (sim()).
func manual() -> void:
	w.set_physics_process(false)
	w.machines.set_physics_process(false)
	w.customers.set_physics_process(false)
	w.day.set_physics_process(false)
	w.disasters.set_physics_process(false)
	if w.theme_node:
		w.theme_node.set_physics_process(false)
		w.theme_node.set_process(false)


## Runs the host's simulation for `sec` seconds: every entity, the machine
## registry, the guests, the day clock.
func sim(sec: float, dt := 1.0 / 30.0) -> void:
	var n := int(round(sec / dt))
	for i in n:
		_step(dt)


func _step(dt: float) -> void:
	for e in w.entities.values():
		if is_instance_valid(e) and e.is_inside_tree() and not e.is_queued_for_deletion():
			e.server_tick(dt)
	w.machines.tick(dt)
	w.customers._physics_process(dt)
	w.day.elapsed += dt


func sim_until(cond: Callable, limit: float, dt := 1.0 / 30.0) -> float:
	var t := 0.0
	while t < limit:
		if cond.call():
			return t
		_step(dt)
		t += dt
	return -1.0 if not cond.call() else t


func place(id: StringName, cell: Vector2i, rot := 0) -> Fixture:
	var old := w.grid.fixture_at(cell)
	if old:
		w.despawn(old)
	var f := w.spawn_fixture(id, cell, rot)
	_placed.push_back(f)
	w.customers.mark_tables_dirty()
	return f


func cleanup() -> void:
	for f in _placed:
		if is_instance_valid(f) and not f.is_queued_for_deletion():
			for s in f.slots:
				if s.item:
					w.despawn(s.item)
			w.despawn(f)
	_placed.clear()
	for it in w.items_root.get_children():
		if it is Item:
			w.despawn(it)
	for st in w.staff.workers():
		w.staff.dismiss(st)
	w.customers.clear_all()
	tidy_tables()
	restore_menu()
	park_player()
	w.customers.mark_tables_dirty()
	w.customers._rebuild_clusters()


func tidy_tables() -> void:
	for t in w.grid.all_fixtures():
		var st := t.get_component("SeatingTable") as SeatingTable
		if st == null:
			continue
		for s in t.slots:
			if s.item:
				w.despawn(s.item)
		st.messy = false


func rot_of(d: Vector2i) -> int:
	return GameConst.rot_from_dir(d)


func mach(f: Fixture) -> Machine:
	for c in f.components:
		if c is Machine:
			return c
	return null


func why(f: Fixture) -> String:
	return mach(f).why


func perfect_ck(id: StringName) -> float:
	var pr := Content.item(id).cook_profile
	return (pr.stage_ends[pr.perfect_stage - 1] + pr.stage_ends[pr.perfect_stage]) * 0.5


## A dish made perfectly from `r` with these extras.
func dish(rid: StringName, extras: Array = [], burnt := false) -> DishItem:
	var r := Content.recipe(rid)
	var contents := []
	for id in r.required + extras:
		var d := Content.item(id)
		var ck := 0.0
		if d.cook_profile:
			ck = perfect_ck(id) if not burnt else float(d.cook_profile.stage_ends[d.cook_profile.stage_ends.size() - 1]) + 50.0
		contents.push_back({"id": String(id), "ck": ck})
	return w.spawn_item(&"dishware", {"p": 0 if r.container == "mug" else 1, "m": 1 if r.container == "mug" else 0, "c": contents}) as DishItem


func dirty(plates: int, mugs := 0) -> DishItem:
	return w.spawn_item(&"dishware", {"p": plates, "m": mugs, "dt": true}) as DishItem


func put_on(f: Fixture, it: Item, slot := 0) -> void:
	f.slot(slot).put(it)
	it.mark_dirty()


## Only these dishes on the menu while guests choose (restored by cleanup).
func with_menu(ids: Array) -> void:
	if _menu_keep.is_empty():
		_menu_keep = RecipeManager.menu.duplicate()
	var arr: Array[StringName] = []
	for id in ids:
		arr.push_back(StringName(id))
	RecipeManager.menu = arr


func restore_menu() -> void:
	if not _menu_keep.is_empty():
		RecipeManager.menu = _menu_keep
		_menu_keep = []


func tables() -> Array:
	var out := []
	for f in w.grid.all_fixtures():
		if f.get_component("SeatingTable") and not f.lifted:
			out.push_back(f)
	out.sort_custom(func(a, b): return a.cell.y < b.cell.y or (a.cell.y == b.cell.y and a.cell.x < b.cell.x))
	return out


func st_of(t: Fixture) -> SeatingTable:
	return t.get_component("SeatingTable") as SeatingTable


func cluster_of(t: Fixture) -> Array:
	for c in w.customers.clusters():
		if c["tables"].has(t):
			return c["tables"]
	return [t]


## One guest seated at `table` on `side`, about to be ready to order.
func seat_guest(table: Fixture, side: int, arch := &"regular_folks") -> CustomerGroup:
	var fd := w.grid.front_door
	var g := w.customers.spawn_group(Content.archetype(arch), true, Vector2i(fd.x, fd.y), 1)
	var ts := cluster_of(table)
	for t in ts:
		w.customers._reserved[t] = g
	g.seat_at(ts, [{"table": table, "side": side}])
	for m in g.members:
		m.path.clear()
		g._member_seated(m, table, side)
	g._timer = 0.05
	sim(0.2)
	return g


## A seated guest with an order taken by hand for `rid` (they pick it from a
## menu narrowed to it).
func guest_ordering(table: Fixture, side: int, rid: StringName) -> CustomerGroup:
	with_menu([rid])
	var g := seat_guest(table, side)
	g.take_order(p)
	return g


func order_of(g: CustomerGroup) -> Dictionary:
	for m in g.members:
		for o in m.orders:
			if not o.get("served", false):
				return o
	return {}


func dish_for(g: CustomerGroup) -> DishItem:
	var o := order_of(g)
	return dish(o["recipe"], o.get("extras", []))


## The stand-in kitchen makes every open ticket's dish perfectly onto
## `src`, taking a clean plate (or cup) off a rack for each, so dishes are
## conserved. With a real assembler (KITCHEN changed) it does nothing.
func cook_tickets(src: Fixture, made: Dictionary) -> int:
	if KITCHEN != &"buffer_shelf":
		return 0
	var n := 0
	for o in w.orders.orders:
		if made.has(o["id"]):
			continue
		var free: ItemSlot = null
		for s in src.slots:
			if s.item == null:
				free = s
				break
		if free == null:
			break
		var r := Content.recipe(o["recipe"])
		var rack := rack_of(r.container)
		if rack == null:
			break   # out of plates: the kitchen waits for clean ones
		rack.count -= 1
		rack.fixture.mark_dirty()
		made[o["id"]] = true
		free.put(dish(o["recipe"], o.get("extras", [])))
		n += 1
	return n


## A rack of that kind with a dish on it.
func rack_of(kind: String) -> DishRack:
	for f in w.grid.all_fixtures():
		var r := f.get_component("DishRack") as DishRack
		if r and r.kind == kind and not f.lifted and r.count > 0:
			return r
	return null


## Every plate and cup in the restaurant: loose and in hands, on tables and
## belts, in racks, sinks, dishwashers and dish drops.
func dishware() -> int:
	var n := 0
	for e in w.entities.values():
		if is_instance_valid(e) and not e.is_queued_for_deletion() and e is DishItem:
			n += (e as DishItem).count()
	for f in w.grid.all_fixtures():
		for c in f.components:
			if c is DishRack:
				n += (c as DishRack).count
			elif c is Sink:
				n += (c as Sink).dirty_total() + (c as Sink).clean_total()
			elif c is Dishwasher:
				n += (c as Dishwasher).total()
			elif c is DishDrop:
				n += (c as DishDrop).total()
	return n


func free_cell(c: Vector2i) -> bool:
	return TU.is_free(w.grid, c)


func dining(c: Vector2i) -> bool:
	return w.grid.is_customer_area(c) and free_cell(c)


## A straight run of `n` free cells in room `room` (cells, dir), every cell
## placeable for `def` as far as guests go; walls between them not allowed.
func find_row(rooms: Array, n: int, def_id := &"conveyor") -> Dictionary:
	var fd := Content.fixture(def_id)
	for id in rooms:
		var r := TU.room_rect(w.grid, id)
		var ri := w.grid.room_by_id(id)
		for z in range(r.position.y + 1, r.end.y - 1):
			for x in range(r.position.x + 1, r.end.x - 1):
				for f in DIRS:
					var cells: Array[Vector2i] = []
					var ok := true
					for k in n:
						var c := Vector2i(x, z) + f * k
						if w.grid.room_index(c) != ri or not free_cell(c) or (k > 0 and w.grid.wall_between(c - f, c)):
							ok = false
							break
						cells.push_back(c)
					# Keep a free cell behind and on both sides of the first one
					# so people can still get round.
					if ok and not (free_cell(cells[0] - f) and free_cell(cells[0] + Vector2i(f.y, -f.x))):
						ok = false
					if ok and fd:
						for c in cells:
							if Serving.placement_refusal(w, c, fd) != "":
								ok = false
					if ok:
						return {"cells": cells, "f": f}
	return {}


## Chairs (table, side) whose chair cell touches `c`.
func chairs_at(c: Vector2i) -> Array:
	var out := []
	for t in tables():
		var st := st_of(t)
		for side in st.seated_sides():
			var chair: Vector2i = t.cell + SeatingTable.SIDES[side]
			if absi(chair.x - c.x) + absi(chair.y - c.y) == 1 and not w.grid.wall_between(chair, c):
				out.push_back({"table": t, "side": side})
	return out


## A serving lane in the dining room: [kitchen stand-in, belt, belt] in a
## straight line (dir f), with a seated chair touching the last belt cell.
## Every cell can be built on without cutting a table off.
func find_lane() -> Dictionary:
	var conv := Content.fixture(&"dining_belt")
	for t in tables():
		for side in st_of(t).seated_sides():
			var chair: Vector2i = t.cell + SeatingTable.SIDES[side]
			for d in DIRS:
				var b: Vector2i = chair + d
				if b == t.cell or not dining(b) or w.grid.wall_between(chair, b):
					continue
				for f in [Vector2i(d.y, d.x), Vector2i(-d.y, -d.x)]:
					var cells: Array[Vector2i] = [b - f * 2, b - f, b]
					var ok := true
					for c in cells:
						if not free_cell(c) or not w.grid.is_building(c) or Serving.placement_refusal(w, c, conv) != "":
							ok = false
					for k in [1, 2]:
						if ok and w.grid.wall_between(cells[k - 1], cells[k]):
							ok = false
					# Don't build over another chair of the same table.
					for c in cells:
						if ok and c != b and _is_chair(c):
							ok = false
					if ok:
						return {"cells": cells, "f": f, "table": t, "side": side}
	return {}


func _is_chair(c: Vector2i) -> bool:
	for t in tables():
		for side in st_of(t).seated_sides():
			if t.cell + SeatingTable.SIDES[side] == c:
				return true
	return false


## Builds a lane: the kitchen stand-in and two dining belts. Returns
## {"src": Fixture, "belts": [Fixture, Fixture]} or {} (and says why).
func build_lane(lane: Dictionary) -> Dictionary:
	if lane.is_empty():
		return {}
	var f: Vector2i = lane["f"]
	var cells: Array = lane["cells"]
	var src := place(KITCHEN, cells[0], rot_of(f))
	var b1 := place(&"dining_belt", cells[1], rot_of(f))
	var conv := Content.fixture(&"dining_belt")
	var why2 := Serving.placement_refusal(w, cells[2], conv)
	var b2 := place(&"dining_belt", cells[2], rot_of(f))
	check(why2 == "", "the lane's last belt can go there (%s)" % why2)
	return {"src": src, "belts": [b1, b2]}


## A row for the way back: dish drop, belt, dishwasher, belt, plate rack.
func build_return() -> Dictionary:
	var kitchen_rooms := []
	for r in w.grid.rooms:
		var rt := w.grid.room_type_at(Rect2i(r["rect"]).position)
		if rt and rt.staff_only and not rt.cold:
			kitchen_rooms.push_back(r["id"])
	var row := find_row([&"kitchen"] + kitchen_rooms, 5)
	if row.is_empty():
		return {}
	var c: Array = row["cells"]
	var f: Vector2i = row["f"]
	var drop := place(&"dish_drop", c[0], rot_of(f))
	var b1 := place(&"conveyor", c[1], rot_of(f))
	var dw := place(&"dishwasher", c[2], rot_of(f))
	var b2 := place(&"conveyor", c[3], rot_of(f))
	var rack := place(&"plate_rack", c[4], rot_of(f))
	(rack.get_component("DishRack") as DishRack).count = 0
	return {"drop": drop, "belt1": b1, "washer": dw, "belt2": b2, "rack": rack}


# -----------------------------------------------------------------------------
# Order pads: fitting
# -----------------------------------------------------------------------------

func t_pad_fitting() -> void:
	print("[order pad: fitting]")
	var t: Fixture = tables()[0]
	var st := st_of(t)
	p.global_position = t.global_position + Vector3(0, 0, 0.9)
	var bps := w.build.blueprints.duplicate()
	w.build.blueprints.erase(&"bp_order_pad")
	check(w.interaction._query(t, p, GameConst.Verb.USE).is_empty(), "no plans: no pad to fit")
	w.build.blueprints = bps
	var q := w.interaction._query(t, p, GameConst.Verb.USE)
	check(String(q.get("label", "")).begins_with("Fit an order pad"), "with the plans, USE on an empty table offers a pad: \"%s\"" % q.get("label", ""))
	var money := w.economy.money
	w.interaction._perform(t, p, GameConst.Verb.USE, 0.0)
	check(st.pad and is_equal_approx(w.economy.money, money - SeatingTable.PAD_PRICE), "fitted for %s" % GameConst.money(SeatingTable.PAD_PRICE))
	check(st.get_state().get("p", false) and st.status_text().contains("order pad"), "saved and shown: \"%s\"" % st.status_text())
	check(String(w.interaction._query(t, p, GameConst.Verb.USE).get("label", "")).begins_with("Take off the order pad"), "and can be taken off again")
	w.interaction._perform(t, p, GameConst.Verb.USE, 0.0)
	check(not st.pad and is_equal_approx(w.economy.money, money), "taken off, money back (so a pad fitted by mistake costs nothing)")
	st.set_pad(true)
	park_player()


# -----------------------------------------------------------------------------
# The heated pass
# -----------------------------------------------------------------------------

func t_pass() -> void:
	print("[heated pass]")
	var row := find_row([&"kitchen"], 3)
	check(not row.is_empty(), "room in the kitchen for a little line")
	if row.is_empty():
		return
	var c: Array = row["cells"]
	var f: Vector2i = row["f"]
	var belt := place(&"conveyor", c[0], rot_of(f))
	var pas := place(&"heated_pass", c[1], rot_of(f))
	var hp := pas.get_component("HeatedPass") as HeatedPass
	var tom := w.spawn_item(&"tomato")
	put_on(belt, tom)
	sim(2.0)
	check(belt.slot(0).item == tom and why(belt).contains("only holds finished dishes"), "raw food is refused: \"%s\"" % why(belt))
	w.despawn(tom)
	var dp := dirty(1)
	put_on(belt, dp)
	sim(2.0)
	check(belt.slot(0).item == dp, "so is a dirty plate")
	w.despawn(dp)
	var burger := dish(&"burger")
	put_on(belt, burger)
	sim(2.0)
	check(burger.slot != null and burger.slot.owner_entity == pas, "a finished burger lands on the pass")
	check(mach(pas).lamp == Machine.Lamp.GO and why(pas).contains("classic burger"), "green, and says what's next: \"%s\"" % why(pas))
	# Never from the front.
	var front := place(&"conveyor", c[2], rot_of(-f))
	var fr := dish(&"fries")
	put_on(front, fr)
	sim(2.0)
	check(front.slot(0).item == fr and why(front).contains("faces me"), "nothing comes in from its front: \"%s\"" % why(front))
	w.despawn(fr)
	# Four and it's full.
	for i in 3:
		hp.machine_insert(dish(&"fries"), Automation.NO_CELL)
	check(hp.held_count() == 4 and not hp.has_room(Automation.NO_CELL), "it holds four")
	sim(0.6)
	check(mach(pas).lamp == Machine.Lamp.STOP and why(pas).begins_with("Full"), "and says it's full: \"%s\"" % why(pas))
	# An arm takes the oldest first.
	var got := hp.machine_extract(Automation.NO_CELL)
	check(got == burger, "an arm takes the oldest dish first")
	w.despawn(got)
	for s in pas.slots:
		if s.item:
			w.despawn(s.item)
	# Kept from melting for a while.
	var sundae := dish(&"sundae")
	hp.machine_insert(sundae, Automation.NO_CELL)
	sim(30.0, 0.1)
	var ic := _melt(sundae)
	check(ic == 0.0, "ice cream doesn't melt on the pass (%.1fs melted after 30s)" % ic)
	sim(HeatedPass.HOLD - 25.0, 0.1)
	check(_melt(sundae) > 0.0, "after %ds it starts to melt like anywhere else (%.1f)" % [int(HeatedPass.HOLD), _melt(sundae)])
	var on_counter := dish(&"sundae")
	var cnt := place(&"counter", c[2], 0)
	put_on(cnt, on_counter)
	sim(5.0, 0.1)
	check(_melt(on_counter) > 0.0, "while one on a plain counter melts straight away")
	cleanup()


func _melt(d: DishItem) -> float:
	for c in d.contents:
		if c.has("mt"):
			return float(c["mt"])
	return 0.0


# -----------------------------------------------------------------------------
# The dish drop
# -----------------------------------------------------------------------------

func t_dish_drop() -> void:
	print("[dish drop]")
	var row := find_row([&"kitchen"], 3)
	if row.is_empty():
		check(false, "room for a dish drop line")
		return
	var c: Array = row["cells"]
	var f: Vector2i = row["f"]
	var drop := place(&"dish_drop", c[0], rot_of(f))
	var belt := place(&"conveyor", c[1], rot_of(f))
	var cnt := place(&"counter", c[2], 0)
	var dd := drop.get_component("DishDrop") as DishDrop
	p.global_position = drop.global_position - Vector3(f.x, 0, f.y) * 0.9
	p.hold(dirty(5, 2))
	check(String(w.interaction._query(drop, p, GameConst.Verb.GRAB).get("label", "")) == "Drop off dirty dishes", "a player can drop dirty dishes off")
	w.interaction._perform(drop, p, GameConst.Verb.GRAB, 0.0)
	check(dd.total() == 7 and p.held() == null, "it holds them (%d)" % dd.total())
	p.hold(dish(&"fries"))
	check(w.interaction._query(drop, p, GameConst.Verb.GRAB).is_empty() or w.interaction._query(drop, p, GameConst.Verb.GRAB).get("blocked", false), "food isn't dirty dishes")
	w.despawn(p.held())
	check(not dd.machine_insert(w.spawn_item(&"dishware", {"p": 1}), Automation.NO_CELL), "machines can't put clean dishes in it either")
	check(dd.refuse_reason(w.spawn_item(&"dishware", {"p": 1}), Automation.NO_CELL) == "only takes dirty dishes", "and it says why")
	var biggest := 0
	var t := 0.0
	while t < 12.0:
		sim(0.1)
		t += 0.1
		var it := belt.slot(0).item as DishItem
		if it:
			biggest = maxi(biggest, it.count())
	check(biggest > 0 and biggest <= DishDrop.STACK, "it sends them on in small stacks (at most %d, saw %d)" % [DishDrop.STACK, biggest])
	var pile := cnt.slot(0).item as DishItem
	check(dd.total() == 0 and pile != null and pile.count() == 7 and pile.dirty, "all seven reached the counter, none lost (%d)" % (pile.count() if pile else 0))
	park_player()
	cleanup()


# -----------------------------------------------------------------------------
# The dishwasher, loaded and unloaded by machines
# -----------------------------------------------------------------------------

func t_washer() -> void:
	print("[dishwasher]")
	var ret := build_return()
	check(not ret.is_empty(), "room for the way back: dish drop, belt, dishwasher, belt, plate rack")
	if ret.is_empty():
		return
	var dd := (ret["drop"] as Fixture).get_component("DishDrop") as DishDrop
	var dw := (ret["washer"] as Fixture).get_component("Dishwasher") as Dishwasher
	var rack := (ret["rack"] as Fixture).get_component("DishRack") as DishRack
	dd.machine_insert(dirty(6, 2), Automation.NO_CELL)
	sim_until(func(): return dd.total() == 0 and ret["belt1"].slot(0).item == null, 15.0)
	check(dw.total() == 8 and dw.state == Dishwasher.State.LOADING, "the belt loaded the dishwasher (%d)" % dw.total())
	check(dw.status_text().contains("starts in"), "which says it will start by itself: \"%s\"" % dw.status_text())
	sim(Dishwasher.AUTO_START + 0.5)
	check(dw.state == Dishwasher.State.RUNNING, "loaded by machines, it started itself")
	sim(dw.cycle_time + 1.0)
	var t := sim_until(func(): return rack.count >= 6, 15.0)
	check(rack.count == 6, "the clean plates went out on the belt to the rack (%d)" % rack.count)
	sim(3.0)
	var b2 := ret["belt2"] as Fixture
	var cups := b2.slot(0).item as DishItem
	check(cups != null and cups.is_mug() and cups.count() == 2 and not cups.dirty, "the cups came out as their own stack")
	check(why(b2).contains("only takes"), "the plate rack won't take cups and the belt says so: \"%s\"" % why(b2))
	check(dw.total() == 0 and dw.state == Dishwasher.State.LOADING, "the washer is empty and ready again")
	check(mach(ret["washer"]).lamp != Machine.Lamp.OFF, "the dishwasher has a status lamp now")
	# Loaded by hand, it waits for someone to press start.
	p.global_position = (ret["washer"] as Fixture).global_position + Vector3(0.9, 0, 0)
	p.hold(dirty(3))
	w.interaction._perform(ret["washer"], p, GameConst.Verb.GRAB, 0.0)
	sim(Dishwasher.AUTO_START + 2.0)
	check(dw.state == Dishwasher.State.LOADING and dw.total() == 3, "loaded by hand it waits for USE")
	park_player()
	cleanup()


# -----------------------------------------------------------------------------
# The sink and the bin
# -----------------------------------------------------------------------------

func t_sink_and_bin() -> void:
	print("[sink and bin]")
	var row := find_row([&"kitchen"], 3)
	if row.is_empty():
		check(false, "room for a sink line")
		return
	var c: Array = row["cells"]
	var f: Vector2i = row["f"]
	var belt := place(&"conveyor", c[0], rot_of(f))
	var sink := place(&"sink", c[1], rot_of(f))
	var sk := sink.get_component("Sink") as Sink
	put_on(belt, dirty(3))
	sim(2.0)
	check(sk.dirty_total() == 3, "a belt can load the sink")
	sim(10.0)
	check(sk.dirty_total() == 3 and sk.clean_total() == 0, "but nothing scrubs itself")
	p.global_position = sink.global_position + Vector3(f.x, 0, f.y) * 0.9
	for i in 200:
		w.interaction._perform(sink, p, GameConst.Verb.USE, 1.0 / 30.0)
	check(sk.clean_total() > 0, "hands do (%d clean)" % sk.clean_total())
	var arm := place(&"grabber", c[2], rot_of(f))
	var cnt := place(&"counter", c[2] + f, 0)
	sim(4.0)
	check(cnt.slot(0).item is DishItem and not (cnt.slot(0).item as DishItem).dirty, "an arm lifts clean dishes off the drain board")
	park_player()
	cleanup()
	# The bin: machines never feed it.
	row = find_row([&"kitchen"], 2)
	c = row["cells"]
	f = row["f"]
	belt = place(&"conveyor", c[0], rot_of(f))
	var bin := place(&"trash_bin", c[1], 0)
	var burnt := dish(&"burger", [], true)
	put_on(belt, burnt)
	sim(3.0)
	check(belt.slot(0).item == burnt and why(belt).contains("machines never throw things away"), "a belt won't tip anything into a bin: \"%s\"" % why(belt))
	cleanup()


# -----------------------------------------------------------------------------
# The table board
# -----------------------------------------------------------------------------

func t_board() -> void:
	print("[table board]")
	var row := find_row([&"kitchen"], 1, &"status_board")
	if row.is_empty():
		check(false, "room for a board")
		return
	var board := place(&"status_board", row["cells"][0], 0)
	var sb := board.get_component("StatusBoard") as StatusBoard
	var t: Fixture = tables()[tables().size() - 1]
	for tt in cluster_of(t):
		st_of(tt).set_pad(false)
	var st := st_of(t)
	with_menu([&"burger"])
	var g := seat_guest(t, st.seated_sides()[0])
	sim(0.6)
	check(sb.words_for(st.number) == "ready to order", "a ready table shows on the board: %s" % sb.words_for(st.number))
	check(sb.lamp == Machine.Lamp.WAIT and why(board).contains(SeatingTable.name_of(st.number)), "amber, naming it: \"%s\"" % why(board))
	g.take_order(p)
	sim(0.6)
	check(sb.words_for(st.number) == "waiting" and why(board).contains("Waiting for food"), "then waiting for food: \"%s\"" % why(board))
	check(not sb.get_state().get("b", []).is_empty(), "the board's tiles are in its replicated state")
	var b := sb.board.filter(func(e): return int(e[0]) == st.number)
	check(not b.is_empty() and int(b[0][3]) == 1, "one dish waiting")
	cleanup()


# -----------------------------------------------------------------------------
# Order pads: guests order themselves
# -----------------------------------------------------------------------------

func t_pad_orders() -> void:
	print("[order pad: ordering]")
	var ts := tables()
	var pad_t: Fixture = ts[0]
	var hand_t: Fixture = null
	for t in ts:
		if not cluster_of(pad_t).has(t):
			hand_t = t
			break
	st_of(pad_t).set_pad(true)
	st_of(hand_t).set_pad(false)
	with_menu([&"burger"])
	var g := seat_guest(pad_t, st_of(pad_t).seated_sides()[0])
	check(g.state == CustomerGroup.State.READY and g.status_text() == "Ordering on the pad", "a table with a pad orders on it: \"%s\"" % g.status_text())
	var tickets0 := w.orders.orders.size()
	sim(CustomerGroup.PAD_DELAY - 1.0)
	check(g.state == CustomerGroup.State.READY, "it takes them a while (%ds)" % int(CustomerGroup.PAD_DELAY))
	sim(1.5)
	check(g.state == CustomerGroup.State.WAITING_FOOD and w.orders.orders.size() == tickets0 + 1, "then the order arrives as a ticket, nobody took it")
	var o := order_of(g)
	check(o.get("pad", false) and g.pad_round, "marked as a pad order")
	# A person who gets there first takes it at once.
	var g2 := seat_guest(ts[ts.size() - 1], st_of(ts[ts.size() - 1]).seated_sides()[0])
	st_of(ts[ts.size() - 1]).set_pad(true)
	sim(1.0)
	g2.take_order(p)
	check(g2.state == CustomerGroup.State.WAITING_FOOD and not order_of(g2).get("pad", false), "a player who comes over takes it by hand, no waiting")
	# Pad orders tip a little less.
	var g3 := seat_guest(hand_t, st_of(hand_t).seated_sides()[0])
	g3.take_order(p)
	var o3 := order_of(g3)
	var o1 := order_of(g)
	for pair in [[g, o1], [g3, o3]]:
		var gg: CustomerGroup = pair[0]
		gg.patience = 1.0
		p.hold(dish_for(gg))
		gg.serve(p, p.held() as DishItem, gg.members[0].seat_table)
	var r1 := float(o1.get("tip", 0.0)) / maxf(float(o1.get("price", 1.0)), 0.01)
	var r3 := float(o3.get("tip", 0.0)) / maxf(float(o3.get("price", 1.0)), 0.01)
	check(r3 > 0.0 and absf(r1 / r3 - CustomerGroup.PAD_TIP) < 0.02, "pad orders tip %d%% of a hand-taken order (%.3f vs %.3f)" % [int(CustomerGroup.PAD_TIP * 100), r1, r3])
	st_of(ts[ts.size() - 1]).set_pad(false)
	cleanup()


# -----------------------------------------------------------------------------
# The dining belt: who gets a dish
# -----------------------------------------------------------------------------

## A run of dining belt cells with chairs of two different tables along it:
## {"cells", "f", "up": {table, side, k}, "down": {...}}.
func find_shared_line(same_cell: bool) -> Dictionary:
	var conv := Content.fixture(&"dining_belt")
	for t in tables():
		for c0 in _cells_near(t):
			for f in DIRS:
				var cells: Array[Vector2i] = []
				var ok := true
				for k in 4:
					var c: Vector2i = c0 + f * k
					if not dining(c) or _is_chair(c) or (k > 0 and w.grid.wall_between(c - f, c)) or Serving.placement_refusal(w, c, conv) != "":
						ok = false
						break
					cells.push_back(c)
				if not ok:
					continue
				var seen := []
				for k in cells.size():
					for e in chairs_at(cells[k]):
						e["k"] = k
						seen.push_back(e)
				for a in seen:
					for b in seen:
						if cluster_of(a["table"]).has(b["table"]):
							continue
						if same_cell and a["k"] == b["k"]:
							return {"cells": cells, "f": f, "up": a, "down": b}
						if not same_cell and a["k"] < b["k"] - 1:
							return {"cells": cells, "f": f, "up": a, "down": b}
	return {}


func _cells_near(t: Fixture) -> Array:
	var out := []
	for dx in range(-3, 4):
		for dz in range(-3, 4):
			out.push_back(t.cell + Vector2i(dx, dz))
	return out


func lay_line(cells: Array, f: Vector2i) -> Array:
	var out := []
	var conv := Content.fixture(&"dining_belt")
	for c in cells:
		if Serving.placement_refusal(w, c, conv) != "":
			check(false, "a dining belt may go at %s" % str(c))
		out.push_back(place(&"dining_belt", c, rot_of(f)))
	return out


func t_fairness() -> void:
	print("[dining belt: who gets the dish]")
	var line := find_shared_line(false)
	check(not line.is_empty(), "a line passing two tables")
	if line.is_empty():
		return
	var belts := lay_line(line["cells"], line["f"])
	w.customers._rebuild_clusters()
	# The table further along ordered first.
	var gd := guest_ordering(line["down"]["table"], line["down"]["side"], &"fries")
	sim(1.0)
	var gu := guest_ordering(line["up"]["table"], line["up"]["side"], &"fries")
	var first := dish_for(gd)
	put_on(belts[0], first)
	var t := sim_until(func(): return first.slot == null or first.holder() is Fixture and (first.holder() as Fixture).get_component("SeatingTable") != null, 20.0)
	check(order_of(gd).is_empty() and not order_of(gu).is_empty(), "the guest who waited longest got it, though it passed the other first (%.1fs)" % t)
	check(first.holder() == gd.members[0].seat_table, "it's on their table")
	var second := dish_for(gu)
	put_on(belts[0], second)
	sim_until(func(): return order_of(gu).is_empty(), 10.0)
	check(order_of(gu).is_empty(), "the next one went to the other guest")
	cleanup()
	# Two guests reaching the same belt cell: the longest-waiting one.
	line = find_shared_line(true)
	if line.is_empty():
		print("     (no belt cell here touches two tables' chairs)")
		return
	belts = lay_line(line["cells"], line["f"])
	w.customers._rebuild_clusters()
	var older := guest_ordering(line["up"]["table"], line["up"]["side"], &"fries")
	sim(2.0)
	var newer := guest_ordering(line["down"]["table"], line["down"]["side"], &"fries")
	var k := int(line["up"]["k"])
	var d1 := dish_for(older)
	put_on(belts[k], d1)
	sim(1.0)
	check(order_of(older).is_empty() and not order_of(newer).is_empty(), "at one cell, the guest who ordered first takes it")
	cleanup()


func t_wrong_dishes() -> void:
	print("[dining belt: never the wrong dish]")
	var lane := find_lane()
	check(not lane.is_empty(), "a lane past a table")
	if lane.is_empty():
		return
	var built := build_lane(lane)
	var belt: Fixture = built["belts"][1]
	with_menu([&"burger"])
	var g := seat_guest(lane["table"], lane["side"])
	g.take_order(p)
	var o := order_of(g)
	var wrong_extras: Array = [] if not o.get("extras", []).is_empty() else [Content.recipe(&"burger").optional[0]]
	for case in [["fries", dish(&"fries")], ["a burger with other extras", dish(&"burger", wrong_extras)], ["a burnt burger", dish(&"burger", o.get("extras", []), true)]]:
		var d: DishItem = case[1]
		put_on(belt, d)
		sim(3.0)
		check(d.holder() == belt and not order_of(g).is_empty(), "%s goes by untouched" % case[0])
		w.despawn(d)
	var right := dish_for(g)
	put_on(belt, right)
	sim(1.0)
	check(right.holder() == g.members[0].seat_table and order_of(g).is_empty(), "the exact order is taken")
	check(g.members[0].anim == CharacterRig.Anim.EAT, "and they tuck in")
	cleanup()


func t_unwanted() -> void:
	print("[dining belt: dishes nobody wants]")
	var lane := find_lane()
	if lane.is_empty():
		check(false, "a lane past a table")
		return
	var built := build_lane(lane)
	var b1: Fixture = built["belts"][0]
	var b2: Fixture = built["belts"][1]
	w.despawn(built["src"])
	var f: Vector2i = lane["f"]
	var side := Vector2i(f.y, -f.x)
	var park_cell: Vector2i = b1.cell + side
	if not dining(park_cell) or w.grid.wall_between(b1.cell, park_cell):
		side = -side
		park_cell = b1.cell + side
	var shelf: Fixture = null
	if dining(park_cell) and not w.grid.wall_between(b1.cell, park_cell):
		shelf = place(&"buffer_shelf", park_cell, rot_of(side))
	var nobody := dish(&"fries")
	put_on(b2, nobody)
	sim(3.0)
	check(nobody.holder() == b2 and mach(b2).lamp == Machine.Lamp.IDLE and why(b2).begins_with("Nobody here ordered"), "an unwanted dish waits at the end, calm at first: \"%s\"" % why(b2))   # A4
	sim(mach(b2).late_after)
	check(nobody.holder() == b2 and mach(b2).lamp == Machine.Lamp.WAIT, "and amber once it has waited too long: \"%s\"" % why(b2))   # A4: was amber at once
	var sundae := dish(&"sundae")
	w.despawn(nobody)
	put_on(b2, sundae)
	sim(5.0, 0.1)
	check(_melt(sundae) > 0.0, "food on a belt still melts")
	w.despawn(sundae)
	if shelf:
		var late := dish(&"fries")
		put_on(b1, late)
		sim(3.0)
		check(late.holder() == b2, "an unwanted dish rides on")
		w.despawn(late)
		var stale := dish(&"fries")
		put_on(b1, stale)
		stale.set_meta(&"ride", DiningBelt.PARK_AFTER + 1.0)
		sim(1.0)
		check(stale.holder() == shelf, "after %ds it turns off onto the shelf beside the line" % int(DiningBelt.PARK_AFTER))
		var plate := dirty(1)
		put_on(b1, plate)
		sim(1.0)
		check(plate.holder() == shelf, "a dirty plate turns off at once")
	else:
		print("     (no room beside this lane for a parking shelf)")
	cleanup()
	# A loop: round and round, nothing lost.
	var loop := _find_loop()
	if loop.is_empty():
		print("     (no 2x2 of free dining floor for a loop)")
		return
	var belts := []
	for e in loop:
		belts.push_back(place(&"dining_belt", e[0], rot_of(e[1])))
	var lap := dish(&"fries")
	put_on(belts[0], lap)
	var seen := {}
	for i in 40:
		sim(0.5)
		if lap.holder() is Fixture:
			seen[lap.holder()] = true
	check(seen.size() == 4 and is_instance_valid(lap) and lap.holder() is Fixture and (lap.holder() as Fixture).get_component("DiningBelt") != null, "on a loop it keeps going round (%d cells visited)" % seen.size())
	cleanup()


## Four free dining cells in a square, as [[cell, direction]] going round.
func _find_loop() -> Array:
	var conv := Content.fixture(&"dining_belt")
	for t in tables():
		for c in _cells_near(t):
			var sq := [c, c + Vector2i(1, 0), c + Vector2i(1, 1), c + Vector2i(0, 1)]
			var ok := true
			for x in sq:
				if not dining(x) or _is_chair(x):
					ok = false
			if not ok:
				continue
			for k in 4:
				if w.grid.wall_between(sq[k], sq[(k + 1) % 4]):
					ok = false
			if not ok:
				continue
			# Check it can be built cell by cell.
			var placed := []
			for x in sq:
				if Serving.placement_refusal(w, x, conv) != "":
					ok = false
					break
				placed.push_back(w.spawn_fixture(&"dining_belt", x, 0))
			for f in placed:
				w.despawn(f)
			if ok:
				return [[sq[0], Vector2i(1, 0)], [sq[1], Vector2i(0, 1)], [sq[2], Vector2i(-1, 0)], [sq[3], Vector2i(0, -1)]]
	return []


# -----------------------------------------------------------------------------
# Belts and guest paths
# -----------------------------------------------------------------------------

func t_placement() -> void:
	print("[dining room: keep a way to every table]")
	place_refusals()


## Boxes one table's last chair in with belts and checks the last gap is
## refused, with a plain reason; somewhere harmless is fine.
func place_refusals() -> void:
	var conv := Content.fixture(&"conveyor")
	var fd := w.grid.front_door
	check(not w.build.can_place_at(Vector2i(fd.x, fd.y), conv), "never on the front door's cell")
	var target: Fixture = null
	var keep: Vector2i
	var gaps: Array[Vector2i] = []
	for t in tables():
		var chairs: Array[Vector2i] = []
		for tt in cluster_of(t):
			for side in st_of(tt).seated_sides():
				chairs.push_back(tt.cell + SeatingTable.SIDES[side])
		if chairs.is_empty():
			continue
		keep = chairs[0]
		var access: Array[Vector2i] = []
		for d in DIRS:
			var n: Vector2i = keep + d
			if w.grid.walkable(n) and w.grid.is_building(n) and not w.grid.wall_between(keep, n) and w.grid.fixture_at(n) == null and not chairs.has(n):
				access.push_back(n)
		if access.size() >= 1:
			target = t
			gaps = access
			for c in chairs:
				if c != keep:
					place(&"conveyor", c, 0)
			break
	check(target != null, "a table to box in")
	if target == null:
		return
	# Fill the way in one cell at a time (as a player would): the one that
	# would cut the table off is refused, with a plain reason.
	var refused := Vector2i(-99999, -99999)
	var reason := ""
	for g in gaps:
		reason = Serving.placement_refusal(w, g, conv)
		if reason != "":
			refused = g
			break
		check(w.build.can_place_at(g, conv), "a belt that leaves a way in is fine (%s)" % str(g))
		place(&"conveyor", g, 0)
	var tname := SeatingTable.name_of(st_of(target).number).to_lower()
	check(refused.x > -99999 and not w.build.can_place_at(refused, conv) and reason.contains(tname), "the belt that would cut the %s table off is refused: \"%s\"" % [tname, reason])
	var row := find_row([&"kitchen"], 1)
	if not row.is_empty():
		check(w.build.can_place_at(row["cells"][0], conv), "a belt in the kitchen is fine")
	cleanup()


# -----------------------------------------------------------------------------
# The waiter
# -----------------------------------------------------------------------------

func hire(id: StringName, at: Vector3) -> Worker:
	w.economy.money = 100000.0
	w.staff.hire(id)
	var ws := w.staff.workers()
	var wk: Worker = ws[ws.size() - 1]
	wk.global_position = at
	wk.path.clear()
	return wk


## A heated pass somewhere staff and players can reach from the dining room.
func place_pass() -> Fixture:
	var lane := find_lane()
	if lane.is_empty():
		return null
	var c: Vector2i = lane["cells"][2]
	return place(&"heated_pass", c, rot_of(-lane["f"]))


func t_waiter() -> void:
	print("[waiter]")
	var pas := place_pass()
	check(pas != null, "room for a pass")
	if pas == null:
		return
	var hp := pas.get_component("HeatedPass") as HeatedPass
	var wk := hire(&"waiter", pas.global_position + Vector3(2.5, 0, 0))
	var base_speed := wk.speed
	w.stats.set_source(&"test:training", {&"staff_speed": {"mul": 1.5}})
	check(is_equal_approx(wk.speed, base_speed * 1.5), "staff training speeds the waiter up (%.2f -> %.2f)" % [base_speed, wk.speed])
	w.stats.clear_source(&"test:training")
	var ts := tables()
	ts.sort_custom(func(a, b): return a.global_position.distance_to(pas.global_position) < b.global_position.distance_to(pas.global_position))
	var ta: Fixture = ts[0]
	var tb: Fixture = null
	for t in ts:
		if not cluster_of(ta).has(t):
			tb = t
			break
	st_of(ta).set_pad(false)
	st_of(tb).set_pad(false)
	# Two tables: the one that ordered first is served first.
	var ga := guest_ordering(tb, st_of(tb).seated_sides()[0], &"fries")
	sim(1.0)
	var gb := guest_ordering(ta, st_of(ta).seated_sides()[0], &"fries")
	hp.machine_insert(dish_for(gb), Automation.NO_CELL)
	hp.machine_insert(dish_for(ga), Automation.NO_CELL)
	var first_served: CustomerGroup = null
	var t := 0.0
	while t < 40.0 and (not order_of(ga).is_empty() or not order_of(gb).is_empty()):
		sim(0.25)
		t += 0.25
		if first_served == null:
			if order_of(ga).is_empty():
				first_served = ga
			elif order_of(gb).is_empty():
				first_served = gb
	check(order_of(ga).is_empty() and order_of(gb).is_empty(), "the waiter carried both dishes from the pass (%.0fs)" % t)
	check(first_served == ga, "the table that ordered first got theirs first")
	# A player already on their way: the waiter steps aside.
	var gc := seat_guest(ta, st_of(ta).seated_sides()[0] if st_of(ta).seated_sides().size() < 2 else st_of(ta).seated_sides()[1])
	with_menu([&"fries"])
	gc.take_order(p)
	wk.global_position = pas.global_position + Vector3(3.0, 0, 0)
	wk.task = {}
	wk.path.clear()
	var d := dish_for(gc)
	hp.machine_insert(d, Automation.NO_CELL)
	var front: Vector2i = pas.front_cell()
	p.global_position = GameConst.cell_center(front)
	var touched := false
	for i in 30:
		sim(0.1)
		if d.holder() == wk:
			touched = true
	check(not touched and d.holder() == pas, "with a player standing at the pass, the waiter leaves the dish to them")
	check(wk.status_text() in ["Letting you take it", "Idle"] or not wk.task.get("target") == pas, "and isn't heading for it: \"%s\"" % wk.status_text())
	# The player takes it (the pass hands them the dish for the longest-waiting guest).
	var to := pas.global_position - p.global_position
	p.rotation.y = atan2(to.x, to.z)
	w.interaction._perform(pas, p, GameConst.Verb.GRAB, 0.0)
	check(p.held() == d, "the player picks it up")
	gc.serve(p, d, gc.members[0].seat_table)
	check(order_of(gc).is_empty(), "and serves it")
	park_player()
	cleanup()


## A dish nobody wants stuck at the end of a dining belt with nowhere to
## park: the waiter takes it back to the pass, and the line moves again.
func t_waiter_clears() -> void:
	print("[waiter: clearing the dining belt]")
	var lane := find_lane()
	var row := find_row([&"kitchen"], 1)
	if lane.is_empty() or row.is_empty():
		check(false, "room for a lane and a pass")
		return
	var built := build_lane(lane)
	w.despawn(built["src"])
	var end: Fixture = built["belts"][1]
	var pas := place(&"heated_pass", row["cells"][0], 0)
	var stale := dish(&"salad")
	put_on(end, stale)
	sim(1.5)
	check(not (end.get_component("DiningBelt") as DiningBelt).is_stale(), "a fresh unwanted dish isn't taken off yet")
	stale.set_meta(&"ride", DiningBelt.PARK_AFTER)
	hire(&"waiter", end.global_position + Vector3(1.5, 0, 1.5))
	var t := sim_until(func(): return stale.holder() == pas, 40.0)
	check(stale.holder() == pas, "the waiter took it off and put it back on the pass (%.0fs)" % t)
	cleanup()


# -----------------------------------------------------------------------------
# End to end, nobody touching anything
# -----------------------------------------------------------------------------

## Runs until the group has gone and its plate is back in the rack.
func _run_until_home(g: CustomerGroup, src: Fixture, rack: DishRack, rack0: int, limit: float) -> Dictionary:
	var made := {}
	var t := 0.0
	var served_t := -1.0
	var gone_t := -1.0
	var touched := false
	while t < limit:
		cook_tickets(src, made)
		sim(0.25)
		t += 0.25
		if p.held() != null:
			touched = true
		if served_t < 0.0 and not g.members.is_empty() and order_of(g).is_empty() and g.state_waiting_food():
			served_t = t
		if gone_t < 0.0 and g.state in [CustomerGroup.State.LEAVING, CustomerGroup.State.GONE]:
			gone_t = t
		if gone_t > 0.0 and rack.count > rack0:
			break
	return {"served": served_t, "gone": gone_t, "t": t, "touched": touched}


func t_e2e_belt() -> void:
	print("[end to end: pad, dining belt, busser, dish return]")
	var lane := find_lane()
	var built := build_lane(lane)
	var ret := build_return()
	check(not built.is_empty() and not ret.is_empty(), "room for a serving lane and the way back")
	if built.is_empty() or ret.is_empty():
		cleanup()
		return
	var table: Fixture = lane["table"]
	st_of(table).set_pad(true)
	var drop: Fixture = ret["drop"]
	hire(&"busser", drop.global_position + Vector3(0.0, 0, 0) - Vector3(ret["belt1"].cell.x - drop.cell.x, 0, ret["belt1"].cell.y - drop.cell.y))
	var rack := (ret["rack"] as Fixture).get_component("DishRack") as DishRack
	var src_rack := rack_of("plate")
	var total0 := dishware()
	with_menu([&"fries"])
	var g := seat_guest(table, lane["side"])
	var r := _run_until_home(g, built["src"], rack, 0, 180.0)
	check(r["served"] > 0.0, "ordered on the pad, cooked by the stand-in, taken off the dining belt (%.0fs)" % r["served"])
	check(r["gone"] > 0.0 and not g.upset, "they ate, paid and left happy (%.0fs)" % r["gone"])
	check(rack.count >= 1, "their plate came back: busser, dish drop, belt, dishwasher, belt, rack (%.0fs)" % r["t"])
	check(not r["touched"], "no player touched anything")
	check(dishware() == total0, "no dish made or lost (%d / %d)" % [dishware(), total0])
	cleanup()


func t_e2e_waiter() -> void:
	print("[end to end: pad, pass, waiter, dish return]")
	var lane := find_lane()
	var ret := build_return()
	check(not lane.is_empty() and not ret.is_empty(), "room for a pass and the way back")
	if lane.is_empty() or ret.is_empty():
		cleanup()
		return
	var f: Vector2i = lane["f"]
	var cells: Array = lane["cells"]
	# The stand-in feeds the pass; the pass faces into the room.
	var src := place(KITCHEN, cells[0], rot_of(f))
	var pas := place(&"heated_pass", cells[1], rot_of(f))
	var table: Fixture = lane["table"]
	st_of(table).set_pad(true)
	hire(&"waiter", pas.global_position + Vector3(f.y, 0, f.x) * 1.2)
	var rack := (ret["rack"] as Fixture).get_component("DishRack") as DishRack
	var total0 := dishware()
	with_menu([&"fries"])
	var g := seat_guest(table, lane["side"])
	var r := _run_until_home(g, src, rack, 0, 200.0)
	check(r["served"] > 0.0, "ordered on the pad, the waiter brought it from the pass (%.0fs)" % r["served"])
	check(r["gone"] > 0.0 and not g.upset, "they ate, paid and left happy (%.0fs)" % r["gone"])
	check(rack.count >= 1, "the waiter bussed the plate to the dish drop and it came back to the rack (%.0fs)" % r["t"])
	check(not r["touched"], "no player touched anything")
	check(dishware() == total0, "no dish made or lost (%d / %d)" % [dishware(), total0])
	cleanup()


# -----------------------------------------------------------------------------
# The dessert round through a pad and a belt
# -----------------------------------------------------------------------------

func t_dessert() -> void:
	print("[dessert round: pad and belt]")
	w.orders.learn(&"sundae")
	w.format.dessert_chance = {"*": 1.0}
	var lane := find_lane()
	var built := build_lane(lane)
	if built.is_empty():
		check(false, "a lane past a table")
		return
	var table: Fixture = lane["table"]
	st_of(table).set_pad(true)
	with_menu([&"fries", &"sundae"])
	var g := seat_guest(table, lane["side"])
	var made := {}
	var t := 0.0
	while t < 120.0 and not (g.meal_round == 2 and g.state == CustomerGroup.State.WAITING_FOOD):
		cook_tickets(built["src"], made)
		sim(0.25)
		t += 0.25
	check(g.meal_round == 2 and g.state == CustomerGroup.State.WAITING_FOOD, "the first round came by belt, then they ordered dessert on the pad (%.0fs)" % t)
	var o := order_of(g)
	check(o.get("recipe", &"") == &"sundae" and o.get("pad", false) and int(o.get("round", 1)) == 2, "a dessert ticket, from the pad")
	# Both places in front of them are taken: their empty plate and a cup.
	var m := g.members[0]
	var st := st_of(m.seat_table)
	var cup_slot := st.side_slot(m.seat_side, 1)
	if cup_slot.item == null:
		cup_slot.put(dirty(0, 1))
	var desserts0 := int(w.day.stats.get("desserts", 0))
	var ware0 := dishware()
	t = 0.0
	while t < 30.0 and not order_of(g).is_empty():
		cook_tickets(built["src"], made)
		sim(0.25)
		t += 0.25
	check(order_of(g).is_empty() and int(w.day.stats.get("desserts", 0)) == desserts0 + 1, "the sundae came by belt and they took it")
	var stacked := st.side_slot(m.seat_side, 1).item as DishItem
	check(stacked != null and stacked.dirty and stacked.count() == 2, "their empty plate went onto their empty cup to make room")
	check(dishware() == ware0, "nothing lost making room")
	sim_until(func(): return g.is_leaving(), 60.0)
	check(g.is_leaving() and not g.upset, "they finished dessert, paid and left")
	cleanup()


# -----------------------------------------------------------------------------
# Conservation: a busy 90 seconds with everything running
# -----------------------------------------------------------------------------

func t_conservation() -> void:
	print("[conservation: 90 busy seconds]")
	var lane := find_lane()
	var built := build_lane(lane)
	var ret := build_return()
	if built.is_empty() or ret.is_empty():
		check(false, "room for everything")
		cleanup()
		return
	var row := find_row([&"kitchen"], 2)
	var pass_src: Fixture = null
	var pas: Fixture = null
	if not row.is_empty():
		pass_src = place(KITCHEN, row["cells"][0], rot_of(row["f"]))
		pas = place(&"heated_pass", row["cells"][1], rot_of(row["f"]))
	var board_row := find_row([&"kitchen"], 1, &"status_board")
	if not board_row.is_empty():
		place(&"status_board", board_row["cells"][0], 0)
	hire(&"waiter", (ret["drop"] as Fixture).global_position + Vector3(0, 0, 1))
	hire(&"busser", (ret["drop"] as Fixture).global_position + Vector3(1, 0, 1))
	hire(&"dish_hand", (ret["washer"] as Fixture).global_position + Vector3(1, 0, 1))
	for t in tables():
		st_of(t).set_pad(true)
	with_menu([&"fries", &"burger", &"salad"])
	var ware0 := dishware()
	var seated := {}
	var made := {}
	var made2 := {}
	var t := 0.0
	var guests := 0
	var wrong := 0
	while t < 90.0:
		# Keep the tables full.
		for c in w.customers.clusters():
			var tf: Fixture = c["tables"][0]
			if w.customers.group_at_table(tf) == null and st_of(tf).is_clean() and not c["seats"].is_empty():
				var s0: Dictionary = c["seats"][0]
				seat_guest(s0["table"], s0["side"])
				guests += 1
		# Half the kitchen's work goes to the belt, half to the pass.
		cook_tickets(built["src"], made)
		if pass_src:
			cook_tickets(pass_src, made2)
			for k in made2:
				made[k] = true
			for k in made:
				made2[k] = true
		sim(0.5)
		t += 0.5
		if dishware() != ware0:
			wrong += 1
	check(guests >= 3, "%d groups came in" % guests)
	check(wrong == 0 and dishware() == ware0, "every plate and cup accounted for, every half second (%d now, %d at the start)" % [dishware(), ware0])
	var loose := 0
	for it in w.items_root.get_children():
		if it is Item:
			loose += 1
	check(loose == 0, "nothing ended up on the floor (%d)" % loose)
	check(int(w.day.stats.get("refused", 0)) == 0, "no guest was given the wrong thing")
	cleanup()


# -----------------------------------------------------------------------------
# Online state (what a joining client reads)
# -----------------------------------------------------------------------------

func t_online_state() -> void:
	print("[replicated state]")
	var t: Fixture = tables()[0]
	st_of(t).set_pad(true)
	var d := t.get_state()
	check(d.get("SeatingTable", {}).get("p", false), "the table's pad is in its state")
	var wk := hire(&"waiter", t.global_position + Vector3(1, 0, 1))
	wk.task = {"label": "Picking up an order"}
	wk._show_label()
	check(wk.get_state().get("t", "") == "Picking up an order", "the waiter's job is in its state")
	cleanup()


# -----------------------------------------------------------------------------
# Each place
# -----------------------------------------------------------------------------

func t_place(loc: String) -> void:
	print("[%s: belt, pad and paths]" % loc)
	var lane := find_lane()
	check(not lane.is_empty(), "%s: a serving lane fits past a table" % loc)
	if lane.is_empty():
		return
	var built := build_lane(lane)
	var table: Fixture = lane["table"]
	st_of(table).set_pad(true)
	with_menu([&"fries"])
	var g := seat_guest(table, lane["side"])
	var made := {}
	var t := 0.0
	while t < 40.0 and not (g.state_waiting_food() and order_of(g).is_empty()):
		cook_tickets(built["src"], made)
		sim(0.25)
		t += 0.25
	check(order_of(g).is_empty() and not g.members.is_empty(), "%s: ordered on the pad, took it off the dining belt (%.0fs)" % [loc, t])
	cleanup()
	place_refusals()
	# Busser to a dish drop and back to the rack, in this place's kitchen.
	var ret := build_return()
	check(not ret.is_empty(), "%s: the way back fits in the kitchen" % loc)
	if ret.is_empty():
		return
	var tb: Fixture = tables()[0]
	var slot := st_of(tb).side_slot(st_of(tb).seated_sides()[0], 0)
	slot.put(dirty(1))
	var rack := (ret["rack"] as Fixture).get_component("DishRack") as DishRack
	hire(&"busser", (ret["drop"] as Fixture).global_position + Vector3(0.5, 0, 0.5))
	sim_until(func(): return rack.count >= 1, 90.0)
	check(rack.count >= 1, "%s: the busser's plate went round to the rack" % loc)
	cleanup()
