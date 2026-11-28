extends Node
## Headless test of the machine parts (package A1, Machines I): belts, corners,
## merges, the bridge, arms (grabber, long, smart), splitter fairness, the
## sorter, filters and prepared states, hoppers and the cold hopper, the
## buffer shelf, walls and item hatches, status lamps and texts, the
## registry, a full crate-to-counter fries line nobody touches, conservation
## in a deliberately messy layout, compatibility with the cookers, drink
## machines, mixing bowl and racks, the Workshop tree, and old saves.
## Most checks run the simulation by hand (sim()), so they are exact and fast.
## Run: tools/dev/gd.sh test machines_test

const TU := preload("res://tests/test_util.gd")

var failures := 0
var checks := 0
var main: Node
var w: GameWorld
var p: PlayerCharacter
var _log: Array[String] = []

## The test area: the middle of the Main Street kitchen (x 10..15, z 2..7).
## Tests that need a wall find it in the live floor plan (see test_util.gd).
const AREA := Rect2i(10, 2, 6, 6)
const E := 1   ## rot facing +X
const S := 0   ## rot facing +Z
const N := 2   ## rot facing -Z
const W := 3   ## rot facing -X


func _ready() -> void:
	Saves.active_slot = "machines_test"
	Saves.delete()
	Engine.time_scale = 4.0
	seed(1234)
	main = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await get_tree().process_frame
	main.start_offline(false, {"location": "main_street", "format": "diner"})
	await wait(0.6)
	w = GameWorld.current
	p = w.players()[0]
	w.day.auto_open = false
	w.economy.money = 100000.0
	p.global_position = Vector3(10.5, 0, 0.9)
	for b in Content.blueprints.values():
		w.build.blueprints.push_back((b as BlueprintDef).id)
	await t_registry()
	manual()
	t_belts()
	t_walls_and_hatches()
	t_filters()
	t_arms()
	t_splitter()
	t_sorter()
	t_bridge()
	t_hopper()
	t_buffer()
	t_status()
	t_compat()
	t_full_line()
	t_conservation()
	t_blueprints()
	await t_ghost()
	await t_old_save()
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
		_log.push_back("FAIL: " + msg)


func wait(sec: float) -> void:
	await get_tree().create_timer(sec).timeout


## Stops the live simulation: the test runs it by hand with sim().
func manual() -> void:
	w.set_physics_process(false)
	w.machines.set_physics_process(false)


## Runs the host's simulation for `sec` seconds, exactly as the world does:
## every entity's server_tick, then the machine registry.
func sim(sec: float, dt := 1.0 / 60.0) -> void:
	var n := int(round(sec / dt))
	for i in n:
		for e in w.entities.values():
			if is_instance_valid(e) and e.is_inside_tree() and not e.is_queued_for_deletion():
				e.server_tick(dt)
		w.machines.tick(dt)


## Runs until `cond` is true (or `limit` seconds pass); returns the time taken.
func sim_until(cond: Callable, limit: float, dt := 1.0 / 60.0) -> float:
	var t := 0.0
	while t < limit:
		if cond.call():
			return t
		sim(dt, dt)
		t += dt
	return -1.0


func clear(area := AREA) -> void:
	for x in range(area.position.x, area.end.x):
		for z in range(area.position.y, area.end.y):
			var f := w.grid.fixture_at(Vector2i(x, z))
			if f:
				w.despawn(f)
	for c in w.grid.hatches.keys():
		w.grid.hatches.erase(c)


func place(def_id: StringName, cell: Vector2i, rot := 0) -> Fixture:
	var old := w.grid.fixture_at(cell)
	if old:
		w.despawn(old)
	return w.spawn_fixture(def_id, cell, rot)


func food(id: StringName, f: Fixture, slot := 0, st := {}) -> Item:
	return w.spawn_item(id, st, {"slot": [f.net_id, slot]})


func item_on(f: Fixture, slot := 0) -> Item:
	var s := f.slot(slot)
	return s.item if s else null


func mach(f: Fixture) -> Machine:
	for c in f.components:
		if c is Machine:
			return c
	return null


func lamp_of(f: Fixture) -> int:
	return mach(f).lamp


func why(f: Fixture) -> String:
	return mach(f).why


## Holds `it` in the player's hands and presses USE on `f`.
func use_holding(f: Fixture, it: Item) -> bool:
	if p.held():
		w.despawn(p.held())
	if it:
		p.hold(it)
	_approach(f)
	var ok := w.interaction._perform(f, p, GameConst.Verb.USE, 0.0)
	if p.held():
		w.despawn(p.held())
	return ok


func _approach(t: Node3D) -> void:
	p.global_position = t.global_position + Vector3(0, 0, 0.85)
	p.global_position.y = 0
	var to := t.global_position - p.global_position
	p.rotation.y = atan2(to.x, to.z)
	p.facing = Vector3(sin(p.rotation.y), 0, cos(p.rotation.y))


func perfect_ck(id: StringName) -> float:
	var pr := Content.item(id).cook_profile
	var st := pr.perfect_stage
	return (pr.stage_ends[st - 1] + pr.stage_ends[st]) * 0.5


## Every unit of food, every crate and every dish in the world.
func census() -> Dictionary:
	var food_n := 0
	var crates := 0
	var dishes := 0
	for e in w.entities.values():
		if not is_instance_valid(e) or e.is_queued_for_deletion() or not (e is Item):
			continue
		if e is CrateItem:
			food_n += (e as CrateItem).count
			crates += 1 + (e as CrateItem).empties
		elif e is DishItem:
			dishes += (e as DishItem).plates + (e as DishItem).mugs
			food_n += (e as DishItem).contents.size()
		elif e is FoodItem:
			food_n += 1
	return {"food": food_n, "crates": crates, "dishes": dishes}


# -----------------------------------------------------------------------------
# Tests
# -----------------------------------------------------------------------------

func t_registry() -> void:
	print("[registry]")
	clear()
	var n0 := w.machines.count()
	var belt := place(&"conveyor", Vector2i(10, 2), E)
	var dst := place(&"counter", Vector2i(11, 2), 0)
	check(w.machines.count() == n0 + 1 and belt.get_component("Conveyor") in w.machines.all(), "a placed belt joins the machine registry")
	check(w.get_node_or_null("Systems/Machines") == w.machines, "the registry lives under Systems")
	# The live game ticks it (not the every-entity loop: server_tick does nothing).
	var bun := food(&"bun", belt)
	(belt.get_component("Conveyor") as Conveyor).server_tick(5.0)
	check(item_on(belt) == bun, "a machine's server_tick does nothing: machines tick from the registry")
	var t := 0.0
	while item_on(dst) == null and t < 6.0:
		await wait(0.1)
		t += 0.1
	check(item_on(dst) == bun, "the live registry ticked the belt and the bun arrived (%.1fs)" % t)
	w.build.try_lift(p, belt)
	check(not (belt.get_component("Conveyor") in w.machines.all()), "a lifted machine leaves the registry")
	w.build.drop_carried(p)
	check(belt.get_component("Conveyor") in w.machines.all(), "and joins again when put down")
	w.despawn(belt)
	check(w.machines.count() == n0, "a removed machine is gone from the registry")
	w.despawn(bun)
	w.despawn(dst)


func t_belts() -> void:
	print("[belts]")
	clear()
	# A line: belt, belt, belt, counter.
	var b1 := place(&"conveyor", Vector2i(10, 2), E)
	var b2 := place(&"conveyor", Vector2i(11, 2), E)
	var b3 := place(&"conveyor", Vector2i(12, 2), E)
	var dst := place(&"counter", Vector2i(13, 2), 0)
	var tom := food(&"tomato", b1)
	sim(0.1)
	check(lamp_of(b1) == Machine.Lamp.GO and why(b1).begins_with("Carrying"), "a loaded belt is green: \"%s\"" % why(b1))
	check(lamp_of(b3) == Machine.Lamp.IDLE and why(b3) == "Waiting for something to carry", "an empty belt is standing by (calm blue): \"%s\"" % why(b3))   # A4: was amber
	var t := sim_until(func(): return item_on(dst) == tom, 10.0)
	check(t > 3.0 and t < 3.6, "a tomato crossed three belts in %.2fs (3 × 1.1s)" % t)
	# Merging: a belt feeding into the side of another.
	var side := place(&"conveyor", Vector2i(11, 3), N)   # faces -Z, into b2's side
	var cs := b2.get_component("Conveyor") as Conveyor
	var f2 := cs.feeds()
	check(f2["back"] and (f2["left"] or f2["right"]), "and from the side belt (back %s, left %s, right %s)" % [f2["back"], f2["left"], f2["right"]])
	check(cs.shape() == &"straight", "fed from behind and a side, the belt stays straight")
	w.despawn(dst)
	var dst2 := place(&"counter", Vector2i(13, 2), 0)
	var bun := food(&"bun", side)
	sim_until(func(): return item_on(dst2) == bun, 6.0)
	check(item_on(dst2) == bun, "an item fed into a belt's side merges into the line")
	# A corner: b2 fed only from the side bends.
	w.despawn(b1)
	sim(0.02)
	check(cs.shape() != &"straight", "fed only from one side, the belt bends into a corner (%s)" % cs.shape())
	await_frames_model(b2)
	var model := b2.get_node("Model") as ProceduralModel
	check(model.model_key == &"belt_curve_l" or model.model_key == &"belt_curve_r", "and its model shows the bend (%s)" % model.model_key)
	# Never from the front: two belts head to head don't ping-pong.
	clear()
	var a := place(&"conveyor", Vector2i(10, 4), E)
	var b := place(&"conveyor", Vector2i(11, 4), W)
	var x := food(&"bun", a)
	sim(2.0)
	check(item_on(a) == x and item_on(b) == null, "a belt won't take things from its front")
	check(lamp_of(a) == Machine.Lamp.STOP and why(a).contains("faces me"), "and says why: \"%s\"" % why(a))
	# Jams.
	(b.get_component("Conveyor") as Conveyor).jam()
	sim(0.05)
	check(lamp_of(b) == Machine.Lamp.STOP and why(b).begins_with("Jammed"), "a jammed belt is red: \"%s\"" % why(b))
	_approach(b)
	w.interaction._perform(b, p, GameConst.Verb.USE, 0.1)
	check(not (b.get_component("Conveyor") as Conveyor).is_jammed(), "holding USE clears the jam")
	clear()


## Belts pick their model in _process; give them a frame's worth.
func await_frames_model(f: Fixture) -> void:
	(f.get_component("Conveyor") as Conveyor)._process(0.016)


func t_walls_and_hatches() -> void:
	print("[walls and hatches]")
	clear()
	# The wall the kitchen shares with the storeroom, wherever the plan puts
	# it: two places along it with a spot to stand a part on each side, the
	# doorway excluded.
	var pairs := TU.wall_pairs(w.grid, &"kitchen", &"storage")
	check(pairs.size() >= 2, "the kitchen and the storeroom share a wall with room for two lines (%d spots, not counting the doorway)" % pairs.size())
	if pairs.size() < 2:
		return
	var ka: Vector2i = pairs[0][0]   # kitchen side, a belt going out
	var sa: Vector2i = pairs[0][1]
	var kb: Vector2i = pairs[1][0]   # kitchen side, an arm taking from the storeroom
	var sb: Vector2i = pairs[1][1]
	var out_a := GameConst.rot_from_dir(sa - ka)
	var in_b := GameConst.rot_from_dir(kb - sb)   # facing from the storeroom into the kitchen
	var behind_b := kb + (kb - sb)                # the kitchen cell the arm puts things on
	check(w.grid.wall_between(ka, sa), "there is a wall between the kitchen and the storeroom (%s | %s)" % [str(ka), str(sa)])
	var old := w.grid.fixture_at(sa)
	if old:
		w.despawn(old)
	var belt := place(&"conveyor", ka, out_a)
	var dst := w.spawn_fixture(&"counter", sa, 0)
	var bun := food(&"bun", belt)
	sim(3.0)
	check(item_on(belt) == bun and item_on(dst) == null, "a belt doesn't push through a wall")
	check(lamp_of(belt) == Machine.Lamp.STOP and why(belt).begins_with("A wall is in the way"), "it says so: \"%s\"" % why(belt))
	var arm := place(&"grabber", kb, in_b)   # takes from the storeroom side
	old = w.grid.fixture_at(sb)
	if old:
		w.despawn(old)
	var src := w.spawn_fixture(&"counter", sb, 0)
	var dst2 := place(&"counter", behind_b, 0)
	var egg := food(&"bun", src)
	sim(4.0)
	check(item_on(src) == egg and item_on(dst2) == null, "an arm doesn't reach through a wall")
	check(why(arm).begins_with("A wall is in the way"), "and says so: \"%s\"" % why(arm))
	# Fit hatches (as a player would, at the wall handles, in a calm phase).
	var money := w.economy.money
	check(w.build.toggle_hatch(ka, sa), "fitted an item hatch")
	check(absf(w.economy.money - (money - BuildManager.HATCH_COST)) < 0.01, "for %s" % GameConst.money(BuildManager.HATCH_COST))
	w.build.toggle_hatch(kb, sb)
	check(w.grid.has_hatch(sa, ka), "the hatch is part of the layout")
	check(w.grid.save_layout().has("hatches") and (w.grid.save_layout()["hatches"] as Array).size() == 2, "and saved with it")
	check(w.grid.wall_between(ka, sa), "people still can't walk through a hatch")
	check(w.grid.line_crosses_wall(GameConst.cell_center(ka), GameConst.cell_center(sa)), "or reach through it")
	sim(2.0)
	check(item_on(dst) == bun, "the belt passes its bun through the hatch")
	check(item_on(dst2) == egg, "and the arm reaches through its hatch")
	await_deferred()
	var hn := w.machines.hatch_root()
	check(hn != null and hn.get_child_count() == 2, "both hatches are drawn in the wall")
	# The wall handle offers it with GRAB: on a stretch of the kitchen's outer
	# wall, which has no hatch yet.
	var outer := TU.outer_wall_pairs(w.grid, &"kitchen")
	var h := WallHandle.new()
	h.manager = w.build
	h.a = outer[0][0] if not outer.is_empty() else Vector2i.ZERO
	h.b = outer[0][1] if not outer.is_empty() else Vector2i.ZERO
	w.effects_root.add_child(h)
	var q := h.interact_query(p, GameConst.Verb.GRAB)
	check(String(q.get("label", "")).begins_with("Fit an item hatch"), "the wall handle offers a hatch: \"%s\"" % q.get("label", ""))
	h.queue_free()
	w.build.toggle_hatch(ka, sa)
	check(not w.grid.has_hatch(ka, sa), "and a hatch can be taken out again")
	w.build.toggle_hatch(kb, sb)
	for f in [dst, src, belt, arm, dst2]:
		w.despawn(f)
	clear()


## Lets deferred calls (hatch drawing) run without awaiting.
func await_deferred() -> void:
	w.machines._draw_hatches()


func t_filters() -> void:
	print("[filters]")
	clear()
	var tom := w.spawn_item(&"tomato") as FoodItem
	var sl := w.spawn_item(&"tomato_sliced") as FoodItem
	var raw := w.spawn_item(&"fries") as FoodItem
	var crisp := w.spawn_item(&"fries", {"ck": perfect_ck(&"fries")}) as FoodItem
	check(Automation.kind_key(tom) != Automation.kind_key(sl), "a sliced tomato is not a tomato (%s vs %s)" % [Automation.kind_key(tom), Automation.kind_key(sl)])
	check(Automation.kind_key(raw) != Automation.kind_key(crisp), "perfect fries are not raw fries (%s vs %s)" % [Automation.kind_key(raw), Automation.kind_key(crisp)])
	check(Automation.kind_name(Automation.kind_key(crisp)).to_lower().contains("fries ("), "and say so in words: \"%s\"" % Automation.kind_name(Automation.kind_key(crisp)))
	tom.spoil()
	check(Automation.kind_key(tom).ends_with("~spoiled"), "a spoiled tomato is not a fresh one")
	check(Automation.with_article("tomato") == "a tomato" and Automation.with_article("egg") == "an egg", "plain words: \"%s\", \"%s\"" % [Automation.with_article("tomato"), Automation.with_article("egg")])
	for it in [tom, sl, raw, crisp]:
		w.despawn(it)
	# Setting a filter: USE holding an item copies it; USE with empty hands clears it.
	var arm := place(&"smart_arm", Vector2i(11, 3), E)
	var m := mach(arm)
	check(use_holding(arm, w.spawn_item(&"tomato_sliced")) and m.filter == "tomato_sliced", "USE holding tomato slices sets the filter (%s)" % m.filter)
	var vis := arm.get_children().filter(func(c): return c is Node3D and c.position.is_equal_approx(m.filter_pos))
	check(not vis.is_empty() and (vis[0] as Node3D).get_child_count() >= 2, "the arm shows a little picture of its filter")
	var src := place(&"counter", Vector2i(10, 3), 0)
	var dst := place(&"counter", Vector2i(12, 3), 0)
	var whole := food(&"tomato", src)
	sim(3.0)
	check(item_on(src) == whole and item_on(dst) == null, "a smart arm set to slices leaves a whole tomato alone")
	check(lamp_of(arm) == Machine.Lamp.IDLE and why(arm) == "Waiting for tomato slices", "and stands by for slices: \"%s\"" % why(arm))   # A4: was amber
	w.despawn(whole)
	var slices := food(&"tomato_sliced", src)
	sim(3.0)
	check(item_on(dst) == slices, "it carries the slices")
	check(use_holding(arm, null) and m.filter == "", "USE with empty hands clears the filter")
	check(arm.interact_query(p, GameConst.Verb.USE).is_empty(), "with no filter and empty hands there's nothing to clear")
	clear()


func t_arms() -> void:
	print("[arms]")
	clear()
	# A grabber is a dispenser in front of a crate.
	var shelf := place(&"counter", Vector2i(10, 2), 0)
	var arm := place(&"grabber", Vector2i(11, 2), E)
	var dst := place(&"counter", Vector2i(12, 2), 0)
	var crate := w.spawn_crate(&"supply_potatoes", 3, {"slot": [shelf.net_id, 0]})
	sim(3.5)
	check(item_on(dst) is FoodItem and item_on(dst).def_id == &"potato" and crate.count == 2, "a grabber takes one potato out of a crate")
	sim(3.0)
	check(crate.count == 2 and item_on(arm) == null, "and doesn't pick up another while nothing in front could take it")
	check(lamp_of(arm) == Machine.Lamp.IDLE and why(arm) == "The counter in front is full", "it waits, calm at first: \"%s\"" % why(arm))   # A4: amber only once late
	sim(mach(arm).late_after)
	check(lamp_of(arm) == Machine.Lamp.WAIT and why(arm) == "The counter in front is full", "and amber once it has waited too long: \"%s\"" % why(arm))
	# A long arm reaches over a counter and a belt.
	clear()
	var src := place(&"counter", Vector2i(10, 4), 0)
	place(&"counter", Vector2i(11, 4), 0)
	var long := place(&"long_arm", Vector2i(12, 4), E)
	place(&"conveyor", Vector2i(13, 4), S)
	var far := place(&"counter", Vector2i(14, 4), 0)
	var bun := food(&"bun", src)
	sim(3.5)
	check(item_on(far) == bun, "a long arm reaches two cells each way, over a counter and a belt")
	check(item_on(w.grid.fixture_at(Vector2i(11, 4))) == null, "leaving what's in between alone")
	clear()


func t_splitter() -> void:
	print("[splitter]")
	clear()
	# In from a buffer behind; out left and right into buffer shelves.
	var feed := place(&"buffer_shelf", Vector2i(12, 2), S)
	var sp := place(&"splitter", Vector2i(12, 3), S)
	var left := place(&"buffer_shelf", Vector2i(13, 3), E)    # the splitter faces +Z: its left is +X
	var right := place(&"buffer_shelf", Vector2i(11, 3), W)
	for i in 4:
		food(&"bun", feed, i)
	sim(8.0)
	var bs_l := left.get_component("BufferShelf") as BufferShelf
	var bs_r := right.get_component("BufferShelf") as BufferShelf
	check(bs_l.held_count() == 2 and bs_r.held_count() == 2, "four buns shared two and two (left %d, right %d)" % [bs_l.held_count(), bs_r.held_count()])
	# Block the left: everything goes right.
	for i in 4:
		if left.slot(i).item == null:
			food(&"bun", left, i)
	# Empty the right so it has room.
	for i in 4:
		if right.slot(i).item:
			w.despawn(right.slot(i).item)
	for i in 3:
		food(&"tomato", feed, i)
	sim(8.0)
	check(bs_r.held_count() == 3, "with the left full, all three tomatoes went right (%d)" % bs_r.held_count())
	# Nothing to hand to.
	clear()
	var lone := place(&"splitter", Vector2i(12, 5), S)
	food(&"bun", lone)
	sim(1.5)
	check(lamp_of(lone) == Machine.Lamp.STOP and why(lone).begins_with("Nothing to hand to"), "a splitter with no outputs says so: \"%s\"" % why(lone))
	clear()


func t_sorter() -> void:
	print("[sorter]")
	clear()
	var feed := place(&"buffer_shelf", Vector2i(12, 2), S)
	var so := place(&"sorter", Vector2i(12, 3), S)
	var ahead := place(&"buffer_shelf", Vector2i(12, 4), S)
	var off := place(&"buffer_shelf", Vector2i(11, 3), W)    # its right (facing +Z, right is -X)
	check(use_holding(so, w.spawn_item(&"tomato")) and mach(so).filter == "tomato", "the sorter's filter is set to tomatoes")
	food(&"tomato", feed, 0)
	food(&"bun", feed, 1)
	food(&"tomato", feed, 2)
	food(&"tomato_sliced", feed, 3)
	sim(8.0)
	var a := ahead.get_component("BufferShelf") as BufferShelf
	var o := off.get_component("BufferShelf") as BufferShelf
	var ahead_ids := []
	for s in ahead.slots:
		if s.item:
			ahead_ids.push_back(s.item.def_id)
	check(a.held_count() == 2 and ahead_ids.all(func(x): return x == &"tomato"), "tomatoes go straight on (%s)" % [ahead_ids])
	check(o.held_count() == 2, "the bun and the slices turn off (%d)" % o.held_count())
	check(mach(so).status_text().contains("Straight on: tomato"), "the sorter says what goes straight on: \"%s\"" % mach(so).status_text())
	clear()


func t_bridge() -> void:
	print("[bridge]")
	clear()
	# East-west line under, north-south line over.
	var w_in := place(&"conveyor", Vector2i(11, 4), E)
	var br := place(&"belt_bridge", Vector2i(12, 4), E)
	var e_out := place(&"counter", Vector2i(13, 4), 0)
	var n_in := place(&"conveyor", Vector2i(12, 3), S)
	var s_out := place(&"counter", Vector2i(12, 5), 0)
	var bun := food(&"bun", w_in)
	var tom := food(&"tomato", n_in)
	sim(4.0)
	check(item_on(e_out) == bun, "the low lane carries the bun straight through")
	check(item_on(s_out) == tom, "the high lane carries the tomato across, unmixed")
	check(br.slot(0).item == null and br.slot(1).item == null, "and the bridge is empty again")
	clear()


func t_hopper() -> void:
	print("[hopper]")
	clear()
	var hop := place(&"hopper", Vector2i(10, 2), E)
	var belt := place(&"conveyor", Vector2i(11, 2), E)
	var buf := place(&"buffer_shelf", Vector2i(12, 2), E)
	var hm := hop.get_component("Hopper") as Hopper
	sim(0.1)
	check(lamp_of(hop) == Machine.Lamp.IDLE and why(hop) == "Waiting for a crate", "an empty hopper that isn't set yet stands by: \"%s\"" % why(hop))   # A4: was amber
	var crate := w.spawn_crate(&"supply_tomatoes", 3, {"slot": [hop.net_id, 0]})
	sim(0.1)
	check(why(hop).contains("left"), "with a crate it says how much is left: \"%s\"" % why(hop))
	sim(8.0)
	var bs := buf.get_component("BufferShelf") as BufferShelf
	check(bs.held_count() == 3 and crate.count == 0, "it let all three tomatoes down one at a time (%d on the shelf)" % bs.held_count())
	check(why(hop).begins_with("Empty"), "then says it's empty: \"%s\"" % why(hop))
	# A fresh crate arrives on a belt: the empty goes on the side stack.
	w.despawn(belt)
	var feed := place(&"conveyor", Vector2i(10, 1 + 2), N)   # (10,3) faces -Z into the hopper's side
	var fresh := w.spawn_crate(&"supply_tomatoes", 5, {"slot": [feed.net_id, 0]})
	sim(2.0)
	check(hm.crate() == fresh, "a belt delivered a fresh crate into the hopper")
	check(hop.slot(2).item == crate, "and the empty one is stacked on the side")
	# A player swaps by hand and gets the empty back.
	fresh.count = 0
	var hand := w.spawn_crate(&"supply_tomatoes", 4, {"none": true})
	p.hold(hand)
	_approach(hop)
	check(String(hop.interact_query(p, GameConst.Verb.GRAB).get("label", "")) == "Swap in the fresh crate", "a player holding a crate is offered a swap")
	w.interaction._perform(hop, p, GameConst.Verb.GRAB, 0.0)
	check(hm.crate() == hand and p.held() == fresh, "swapped: the fresh crate in, the empty in hand")
	w.despawn(p.held())
	# The cold hopper keeps its crate cold.
	var cold := place(&"cold_hopper", Vector2i(13, 5), E)
	var beef := w.spawn_crate(&"supply_beef", 2, {"slot": [cold.net_id, 0]})
	check(beef != null and beef.is_cold(), "a cold hopper keeps its crate chilled")
	check(not crate.is_cold(), "an ordinary hopper doesn't")
	w.disasters.power_out = true
	check(not beef.is_cold(), "and needs power to do it")
	w.disasters.power_out = false
	clear()


func t_buffer() -> void:
	print("[buffer shelf]")
	clear()
	var buf := place(&"buffer_shelf", Vector2i(11, 2), E)
	var belt := place(&"conveyor", Vector2i(12, 2), E)
	var dst := place(&"buffer_shelf", Vector2i(13, 2), E)
	var order := [&"tomato", &"bun", &"potato", &"lettuce"]
	var fed := place(&"conveyor", Vector2i(10, 2), E)
	for id in order:
		food(id, fed)
		sim(1.2)
	sim(8.0)
	var got := []
	for s in dst.slots:
		if s.item:
			got.push_back(s.item.def_id)
	check(got == order, "first in, first out: %s" % [got])
	check(item_on(belt) == null and item_on(buf) == null, "and the shelf passed everything on")
	clear()


func t_status() -> void:
	print("[status lamps]")
	clear()
	var arm := place(&"grabber", Vector2i(12, 3), E)
	sim(1.6)
	check(lamp_of(arm) == Machine.Lamp.STOP and why(arm) == "Nothing behind me", "an arm with nothing behind it: red, \"%s\"" % why(arm))
	place(&"counter", Vector2i(11, 3), 0)
	sim(0.1)
	check(lamp_of(arm) == Machine.Lamp.STOP and why(arm) == "Nothing in front of me", "nothing in front: red, \"%s\"" % why(arm))
	place(&"counter", Vector2i(13, 3), 0)
	sim(1.6)
	check(lamp_of(arm) == Machine.Lamp.IDLE and why(arm) == "Waiting for something behind me", "an empty counter behind: standing by, \"%s\"" % why(arm))   # A4: was amber
	var smart := place(&"smart_arm", Vector2i(12, 5), E)
	place(&"counter", Vector2i(11, 5), 0)
	place(&"counter", Vector2i(13, 5), 0)
	food(&"bun", w.grid.fixture_at(Vector2i(11, 5)))
	mach(smart).set_filter("tomato")
	sim(1.6)
	check(lamp_of(smart) == Machine.Lamp.IDLE and why(smart) == "Waiting for a tomato", "a smart arm set to tomatoes: \"%s\"" % why(smart))   # A4: was amber
	# A belt in front of a busy grill.
	var belt := place(&"conveyor", Vector2i(10, 6), E)
	var grill := place(&"grill", Vector2i(11, 6), S)
	food(&"patty", grill)
	food(&"patty", belt)
	sim(1.5)
	check(lamp_of(belt) == Machine.Lamp.STOP and why(belt) == "The flat-top grill in front is full", "a belt at a busy grill: red, \"%s\"" % why(belt))
	w.despawn(grill)
	sim(0.1)
	check(why(belt) == "Nothing in front of me", "with nothing in front: \"%s\"" % why(belt))
	var lone := place(&"grabber", Vector2i(14, 2), E)
	var bk := mach(lone) as Grabber
	bk.fixture.get_component("Breakable").break_down()
	sim(0.1)
	check(lamp_of(lone) == Machine.Lamp.STOP and lone.status_text().begins_with("Broken"), "a broken arm is red and says how to fix it: \"%s\"" % lone.status_text())
	w.disasters.power_out = true
	sim(0.1)
	check(lamp_of(belt) == Machine.Lamp.STOP and why(belt) == "No power", "a power cut: \"%s\"" % why(belt))
	w.disasters.power_out = false
	mach(belt)._build_lamp()   # normally deferred to the next frame
	var lamp_mi := mach(belt)._lamp_mi
	check(lamp_mi != null and lamp_mi.material_override == Models.mat_emissive(Machine.LAMP_COLORS[Machine.Lamp.STOP], 2.2), "the lamp on the model shows red")
	clear()


func t_compat() -> void:
	print("[stations]")
	clear()
	# Coffee: a cup comes out of the machine only with a full pour.
	var cm := place(&"coffee_machine", Vector2i(11, 2), S)
	var brew := cm.get_component("CoffeeBrewer") as CoffeeBrewer
	brew.beans = 5
	var arm := place(&"grabber", Vector2i(12, 2), E)
	var dst := place(&"counter", Vector2i(13, 2), 0)
	var cup := w.spawn_item(&"dishware", {"p": 0, "m": 1}, {"slot": [cm.net_id, 0]}) as DishItem
	sim(1.0)
	check(item_on(cm) == cup and item_on(arm) == null, "an arm leaves a cup that's still pouring")
	var t := sim_until(func(): return item_on(dst) == cup, 20.0)
	var pr := Content.item(&"coffee").cook_profile
	var ck := float(cup.contents[0].get("ck", 0.0)) if not cup.contents.is_empty() else 0.0
	check(t > 0.0 and pr.stage_index(ck) >= pr.perfect_stage, "and takes it once the pour is full (%s)" % pr.stage_name(ck))
	# Beans handed over by a belt load the hopper.
	clear()
	cm = place(&"coffee_machine", Vector2i(12, 3), S)
	brew = cm.get_component("CoffeeBrewer") as CoffeeBrewer
	brew.beans = 0
	var belt := place(&"conveyor", Vector2i(12, 2), S)
	food(&"coffee_beans", belt)
	sim(1.5)
	check(brew.beans == brew.servings_per_bag and item_on(belt) == null, "a bag of beans off a belt loads the coffee machine")
	# The mixing bowl takes its ingredients from a belt.
	clear()
	var bowl := place(&"mixing_bowl", Vector2i(12, 3), S)
	var mx := bowl.get_component("Mixer") as Mixer
	belt = place(&"conveyor", Vector2i(12, 2), S)
	food(&"flour", belt)
	sim(1.5)
	check(mx.added == [&"flour"] and bowl.primary_slot().item == null, "a belt drops flour into the mixing bowl, not into its tray spot")
	food(&"bun", belt)
	sim(1.5)
	check(item_on(belt) != null and lamp_of(belt) == Machine.Lamp.STOP and why(belt).contains("doesn't need"), "it won't take a bun: \"%s\"" % why(belt))
	# Plate racks hand out single plates to an arm.
	clear()
	var rack := place(&"plate_rack", Vector2i(11, 4), 0)
	(rack.get_component("DishRack") as DishRack).count = 2
	place(&"grabber", Vector2i(12, 4), E)
	var c2 := place(&"counter", Vector2i(13, 4), 0)
	sim(3.0)
	check(item_on(c2) is DishItem and (item_on(c2) as DishItem).is_empty_clean(), "an arm takes a clean plate off the rack")
	# The auto-chopper takes from a belt and drops what it cut onto a belt.
	clear()
	var b0 := place(&"conveyor", Vector2i(10, 5), E)
	var ch := place(&"auto_chopper", Vector2i(11, 5), E)
	place(&"conveyor", Vector2i(12, 5), E)
	var out := place(&"counter", Vector2i(13, 5), 0)
	food(&"tomato", b0)
	t = sim_until(func(): return item_on(out) != null, 12.0)
	check(item_on(out) != null and item_on(out).def_id == &"tomato_sliced", "belt → auto-chopper → belt: slices arrive (%.1fs)" % t)
	check(lamp_of(ch) == Machine.Lamp.IDLE, "the chopper has a lamp too: \"%s\"" % why(ch))   # A4: was amber
	# A chopper used by hand keeps its food (it only drops onto belts).
	clear()
	ch = place(&"auto_chopper", Vector2i(11, 6), E)
	place(&"counter", Vector2i(12, 6), 0)
	food(&"tomato", ch)
	sim(5.0)
	check(item_on(ch) != null and item_on(ch).def_id == &"tomato_sliced", "with a counter in front, the chopper keeps its slices")
	check(why(ch).begins_with("Done"), "and says so: \"%s\"" % why(ch))
	# Guests' tables are off limits for now.
	var table := w.grid.fixtures_of(&"table")[0] as Fixture
	var bun := w.spawn_item(&"bun")
	check(not Automation.try_insert(table, bun) and Automation.try_extract(table) == null, "machines leave guests' tables alone")
	w.despawn(bun)
	clear()


func t_full_line() -> void:
	print("[full line]")
	clear()
	# crate → hopper → belt → auto-chopper → belt → fryer → smart arm → counter
	var hop := place(&"hopper", Vector2i(10, 4), E)
	place(&"conveyor", Vector2i(11, 4), E)
	place(&"auto_chopper", Vector2i(12, 4), E)
	var turn := place(&"conveyor", Vector2i(13, 4), S)
	place(&"fryer", Vector2i(13, 5), W)
	var arm := place(&"smart_arm", Vector2i(13, 6), S)
	var dst := place(&"counter", Vector2i(13, 7), 0)
	check(use_holding(arm, w.spawn_item(&"fries", {"ck": perfect_ck(&"fries")})), "the smart arm is shown perfect fries")
	var crate := w.spawn_crate(&"supply_potatoes", 2, {"slot": [hop.net_id, 0]})
	var t := sim_until(func(): return item_on(dst) != null, 60.0)
	var got := item_on(dst) as FoodItem
	check(got != null and got.def_id == &"fries", "fries came off the end of the line, untouched by anyone (%.1fs)" % t)
	if got:
		check(got.stage() == got.def.cook_profile.perfect_stage, "cooked to perfect: %s" % got.def.cook_profile.stage_name(got.cook))
	check(crate.count < 2, "made from the crate's potatoes (%d left)" % crate.count)
	check((turn.get_component("Conveyor") as Conveyor).shape() != &"straight", "the belt that turns the corner bends")
	clear()


func t_conservation() -> void:
	print("[conservation]")
	# The layout below was drawn with its east column on x 15. Slide it so that
	# column stands against the kitchen's east wall, wherever that is: a belt
	# in it can then go out through a hatch, and the one beside it into the bare
	# wall. (Past that wall, beside the storeroom, there is no room: the
	# counters out there are just places for things to land.)
	var ox := (TU.room_rect(w.grid, &"kitchen").end.x - 1) - (AREA.end.x - 1)
	var area := Rect2i(AREA.position + Vector2i(ox, 0), AREA.size)
	clear(area)
	seed(4242)
	# A loop of belts round the area, with things branching off and merging
	# back in, a crossing, a hopper topping it up, a belt into a bare wall,
	# one through a hatch, arms in between and food scattered everywhere.
	var layout := [
		[&"conveyor", 10 + ox, 2, E], [&"conveyor", 11 + ox, 2, E], [&"splitter", 12 + ox, 2, E], [&"conveyor", 13 + ox, 2, E], [&"conveyor", 14 + ox, 2, S],
		[&"splitter", 14 + ox, 3, S], [&"belt_bridge", 14 + ox, 4, S], [&"conveyor", 14 + ox, 5, S], [&"conveyor", 14 + ox, 6, W],
		[&"conveyor", 13 + ox, 6, W], [&"conveyor", 12 + ox, 6, W], [&"conveyor", 11 + ox, 6, W], [&"conveyor", 10 + ox, 6, N],
		[&"conveyor", 10 + ox, 5, N], [&"conveyor", 10 + ox, 4, N], [&"conveyor", 10 + ox, 3, N],
		[&"conveyor", 12 + ox, 3, S], [&"sorter", 12 + ox, 4, S], [&"conveyor", 12 + ox, 5, S], [&"conveyor", 11 + ox, 4, W],
		[&"grabber", 11 + ox, 3, N], [&"hopper", 13 + ox, 3, S], [&"conveyor", 13 + ox, 4, S], [&"buffer_shelf", 13 + ox, 5, S],
		[&"counter", 15 + ox, 2, 0], [&"grabber", 15 + ox, 3, S], [&"conveyor", 15 + ox, 4, W], [&"conveyor", 15 + ox, 5, E],
		[&"conveyor", 15 + ox, 6, E], [&"cold_hopper", 15 + ox, 7, N], [&"counter", 14 + ox, 7, 0], [&"counter", 13 + ox, 7, 0],
		[&"long_arm", 12 + ox, 7, W], [&"conveyor", 11 + ox, 7, N], [&"counter", 10 + ox, 7, 0], [&"smart_arm", 11 + ox, 5, S],
	]
	var fx := {}
	for r in layout:
		fx[Vector2i(r[1], r[2])] = place(r[0], Vector2i(r[1], r[2]), r[3])
	check(fx.size() == area.get_area(), "a messy layout of %d parts filling the area" % fx.size())
	mach(fx[Vector2i(12 + ox, 4)]).set_filter("tomato")
	mach(fx[Vector2i(11 + ox, 5)]).set_filter("bun")
	w.spawn_crate(&"supply_potatoes", 8, {"slot": [fx[Vector2i(13 + ox, 3)].net_id, 0]})
	w.spawn_crate(&"supply_tomatoes", 5, {"slot": [fx[Vector2i(15 + ox, 2)].net_id, 0]})
	w.spawn_crate(&"supply_lettuce", 4, {"slot": [fx[Vector2i(15 + ox, 7)].net_id, 0]})
	w.spawn_item(&"dishware", {"p": 1}, {"slot": [fx[Vector2i(14 + ox, 7)].net_id, 0]})
	food(&"potato", fx[Vector2i(13 + ox, 7)])
	food(&"bun", fx[Vector2i(15 + ox, 5)])
	# Out through a hatch to a counter in the storeroom; a bare wall next to it.
	var wall_x := area.end.x   # the first cell past the wall
	for c in [Vector2i(wall_x, 5), Vector2i(wall_x, 6)]:
		var o := w.grid.fixture_at(c)
		if o:
			w.despawn(o)
	var store := w.spawn_fixture(&"counter", Vector2i(wall_x, 6), 0)
	var wall_side := w.spawn_fixture(&"counter", Vector2i(wall_x, 5), 0)
	w.build.toggle_hatch(Vector2i(wall_x - 1, 6), Vector2i(wall_x, 6))
	var foods := [&"tomato", &"potato", &"bun", &"lettuce", &"tomato_sliced", &"fries"]
	for c in fx:
		var f: Fixture = fx[c]
		if f.get_component("Conveyor") and f.primary_slot().item == null and randf() < 0.6:
			if randf() < 0.1:
				w.spawn_item(&"dishware", {"p": 1}, {"slot": [f.net_id, 0]})
			else:
				food(foods[randi() % foods.size()], f)
	var before := census()
	var where := {}
	for e in w.entities.values():
		if e is Item and (e as Item).slot:
			where[e] = (e as Item).slot
	var moves := 0
	for k in 60:
		sim(1.0, 1.0 / 30.0)
		for e in where.keys():
			if is_instance_valid(e) and (e as Item).slot != where[e]:
				moves += 1
				where[e] = (e as Item).slot
	var after := census()
	check(moves >= 60, "things really moved around (%d hand-overs seen)" % moves)
	check(after["food"] == before["food"], "60 s later no food was made or lost (%d → %d)" % [before["food"], after["food"]])
	check(after["crates"] == before["crates"], "no crate was made or lost (%d → %d)" % [before["crates"], after["crates"]])
	check(after["dishes"] == before["dishes"], "no dish was made or lost (%d → %d)" % [before["dishes"], after["dishes"]])
	var on_floor := 0
	for it in w.loose_items():
		var c := GameConst.world_to_cell((it as Item).global_position)
		if area.has_point(c):
			on_floor += 1
	check(on_floor == 0, "and nothing was dropped on the floor (%d)" % on_floor)
	check(item_on(store) != null and item_on(wall_side) == null, "things left through the hatch, none through the wall")
	var lit := {Machine.Lamp.GO: 0, Machine.Lamp.WAIT: 0, Machine.Lamp.STOP: 0}
	for m in w.machines.all():
		if lit.has(m.lamp):
			lit[m.lamp] += 1
	print("  (lamps at the end: %d green, %d amber, %d red)" % [lit[Machine.Lamp.GO], lit[Machine.Lamp.WAIT], lit[Machine.Lamp.STOP]])
	w.build.toggle_hatch(Vector2i(wall_x - 1, 6), Vector2i(wall_x, 6))
	w.despawn(store)
	w.despawn(wall_side)
	clear(area)


func t_blueprints() -> void:
	print("[workshop]")
	var ids := [&"conveyor", &"belt_bridge", &"grabber", &"long_arm", &"smart_arm", &"splitter", &"sorter",
		&"hopper", &"cold_hopper", &"buffer_shelf", &"auto_chopper"]
	var all_planned := true
	for id in ids:
		var fd := Content.fixture(id)
		if fd == null or fd.blueprint == &"" or Content.blueprint(fd.blueprint) == null:
			all_planned = false
			print("  (no plans for %s)" % id)
	check(all_planned, "every machine part has plans in the Workshop")
	var starters := 0
	var clever := 0
	for b in Content.blueprints.values():
		var bd := b as BlueprintDef
		if bd.unlock_day <= 2 and bd.unlock_stars <= 1.5:
			starters += 1
		if bd.unlock_stars >= 2.0:
			clever += 1
		for r in bd.requires:
			if Content.blueprint(r) == null:
				check(false, "%s needs %s, which exists" % [bd.id, r])
	check(starters >= 3, "cheap starters on day 2 (%d)" % starters)
	check(clever >= 6, "the clever parts need 2★ or more (%d plans)" % clever)
	check(Content.blueprint(&"bp_sorter").unlock_stars >= 3.0 and Content.blueprint(&"bp_sorter").requires.has(&"bp_smart_arm"), "the sorter is near the top of the tree")


func t_ghost() -> void:
	print("[ghost]")
	var g := w.build._make_ghost(Content.fixture(&"splitter"))
	var keep := 0
	for mi in Item._mesh_instances(g):
		if mi.has_meta(&"keep_mat"):
			keep += 1
	check(keep >= 3, "a carried splitter's ghost shows its in and out arrows (%d)" % keep)
	g.free()
	check(MachineRegistry.ghost_arrows(Content.fixture(&"counter")) == null, "a counter's ghost has none")
	await wait(0.05)


func t_old_save() -> void:
	print("[old saves]")
	clear()
	w.set_physics_process(true)
	w.machines.set_physics_process(true)
	var src := place(&"counter", Vector2i(10, 4), 0)
	var arm := place(&"grabber", Vector2i(11, 4), E)
	var belt := place(&"conveyor", Vector2i(12, 4), E)
	var ch := place(&"auto_chopper", Vector2i(13, 4), E)
	w.spawn_crate(&"supply_potatoes", 3, {"slot": [src.net_id, 0]})
	food(&"tomato", belt)
	var ids := [arm.net_id, belt.net_id, ch.net_id]
	var d := w.make_save()
	# Make it look like a save from before machines had lamps and filters.
	d["layout"].erase("hatches")
	for r in d["entities"]:
		if r is Dictionary and int(r.get("id", 0)) in ids:
			var st: Dictionary = r.get("st", {})
			for k in st.keys():
				if k in ["Conveyor", "Grabber", "AutoOutput"]:
					st.erase(k)
			if int(r["id"]) == belt.net_id:
				st["Conveyor"] = {"j": true}   # a jammed belt, as old saves wrote it
			r["st"] = st
	check(Saves.write_data(d), "wrote a save with an old-style belt, arm and chopper")
	main._hide_menu()
	var ok: bool = main._launch(true)
	await wait(0.6)
	w = GameWorld.current
	w.day.auto_open = false
	check(ok and w != null, "it loads")
	var belt2 := w.grid.fixture_at(Vector2i(12, 4))
	var arm2 := w.grid.fixture_at(Vector2i(11, 4))
	var ch2 := w.grid.fixture_at(Vector2i(13, 4))
	check(belt2 and belt2.def_id == &"conveyor" and arm2 and arm2.def_id == &"grabber" and ch2 and ch2.def_id == &"auto_chopper", "the belt, arm and chopper are back")
	check(belt2 and (belt2.get_component("Conveyor") as Conveyor).is_jammed(), "the belt's jam came back")
	check(belt2 and item_on(belt2) and item_on(belt2).def_id == &"tomato", "with the tomato still on it")
	check(arm2 and arm2.get_component("Grabber") in w.machines.all(), "and the machines are in the registry")
	(belt2.get_component("Conveyor") as Conveyor)._jammed = false
	var t := 0.0
	while t < 12.0 and not (item_on(ch2) and item_on(ch2).def_id == &"tomato_sliced"):
		await wait(0.2)
		t += 0.2
	check(item_on(ch2) != null and item_on(ch2).def_id == &"tomato_sliced", "and they work: the tomato reached the chopper and was cut (%.1fs)" % t)
