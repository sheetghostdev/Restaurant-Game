extends Node
## Headless test of the machines that make dishes (package A2, Machines II):
## the plate and cup dispensers, the assembler (setting it, its refusals, a
## burger with tomato built from belts and arms, layered dishes, a pizza
## handed on to an oven), the ticket assembler (three tickets in order,
## nothing without tickets, no double-booking), the order valve, the
## attachments (auto-stirrer, scoop arm, the mixing bowl whisking by itself),
## one machine-made dish of every course in the Diner and the Coffee Shop
## from crates to a counter, the place-only parts, conservation in a messy
## layout and the Workshop gates.
## Every position comes from the live floor plan: the middle of the kitchen.
## Run: tools/dev/gd.sh test making_test

const TU := preload("res://tests/test_util.gd")

const S := 0   ## rot facing +Z
const E := 1   ## rot facing +X
const N := 2   ## rot facing -Z
const W := 3   ## rot facing -X

var failures := 0
var checks := 0
var main: Node
var w: GameWorld
var p: PlayerCharacter
var area := Rect2i()
var _log: Array[String] = []
var _ticket := 1000


func _ready() -> void:
	Saves.active_slot = "making_test"
	Saves.delete()
	Engine.time_scale = 4.0
	seed(5150)
	main = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await get_tree().process_frame
	await _start(&"diner")
	t_rules()
	t_dispenser()
	t_assembler_setting()
	t_assembler_refusals()
	t_burger_line()
	t_layered()
	t_pizza()
	t_ticket_assembler()
	t_double_booking()
	t_valve()
	t_attachments()
	t_diner_courses()
	t_place_parts()
	t_conservation()
	t_blueprints()
	await t_look()
	await _start(&"coffee_shop")
	t_cafe_courses()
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


func _start(fid: StringName) -> void:
	print("[%s]" % fid)
	main.start_offline(false, {"location": "main_street", "format": String(fid)})
	await wait(0.6)
	w = GameWorld.current
	p = w.players()[0]
	w.day.auto_open = false
	w.economy.money = 100000.0
	w.format.menu_cap = 14
	w.day.day = 3
	w.economy.change_reputation(2.0 - w.economy.reputation)
	for id in w.format.cookbook:
		w.orders.learn(id)
		w.orders.set_on_menu(id, true)
	for b in Content.blueprints.values():
		w.build.blueprints.push_back((b as BlueprintDef).id)
	# The test area: the kitchen less a cell all round, from the live plan.
	var k := TU.room_rect(w.grid, &"kitchen")
	area = Rect2i(k.position + Vector2i(1, 1), k.size - Vector2i(2, 2))
	# Out of the way, in the dining room.
	var d := TU.room_rect(w.grid, &"dining")
	p.global_position = GameConst.cell_center(d.position + Vector2i(1, 1))
	w.set_physics_process(false)
	w.machines.set_physics_process(false)
	clear()


## A cell of the test area, counted from its corner.
func c(dx: int, dz: int) -> Vector2i:
	return area.position + Vector2i(dx, dz)


func clear() -> void:
	for x in range(area.position.x, area.end.x):
		for z in range(area.position.y, area.end.y):
			var f := w.grid.fixture_at(Vector2i(x, z))
			if f:
				w.despawn(f)
	for it in w.loose_items():
		w.despawn(it)
	w.orders.orders.clear()
	w.disasters.power_out = false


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
	for comp in f.components:
		if comp is Machine:
			return comp
	return null


func asm(f: Fixture) -> Assembler:
	return mach(f) as Assembler


func sim(sec: float, dt := 1.0 / 30.0) -> void:
	var n := int(round(sec / dt))
	for i in n:
		for e in w.entities.values():
			if is_instance_valid(e) and e.is_inside_tree() and not e.is_queued_for_deletion():
				e.server_tick(dt)
		w.machines.tick(dt)


func sim_until(cond: Callable, limit: float, dt := 1.0 / 30.0) -> float:
	var t := 0.0
	while t < limit:
		if cond.call():
			return t
		sim(dt, dt)
		t += dt
	return -1.0


func perfect_ck(id: StringName) -> float:
	var pr := Content.item(id).cook_profile
	if pr == null:
		return 0.0
	var st := pr.perfect_stage
	return (pr.stage_ends[st - 1] + pr.stage_ends[st]) * 0.5 if st > 0 else pr.stage_ends[0] * 0.5


## A finished dish holding `ids`, each cooked just right.
func dish_of(ids: Array, mug := false) -> DishItem:
	var cc := []
	for id in ids:
		cc.push_back({"id": String(id), "ck": perfect_ck(StringName(id))})
	return w.spawn_item(&"dishware", {"p": 0 if mug else 1, "m": 1 if mug else 0, "c": cc}) as DishItem


func plate() -> DishItem:
	return w.spawn_item(&"dishware", {"p": 1, "m": 0}) as DishItem


func cup() -> DishItem:
	return w.spawn_item(&"dishware", {"p": 0, "m": 1}) as DishItem


## Holds `it` and presses `verb` on `f`; what's left in the hands is removed.
func act(f: Fixture, it: Item, verb := GameConst.Verb.USE) -> bool:
	if p.held():
		w.despawn(p.held())
	if it:
		p.hold(it)
	p.global_position = f.global_position + Vector3(0, 0, 0.85)
	p.global_position.y = 0
	var ok := w.interaction._perform(f, p, verb, 0.0)
	if p.held():
		w.despawn(p.held())
	return ok


func query(f: Fixture, it: Item, verb := GameConst.Verb.USE) -> Dictionary:
	if p.held():
		w.despawn(p.held())
	if it:
		p.hold(it)
	var q := f.interact_query(p, verb)
	if p.held():
		w.despawn(p.held())
	return q


func code(d: Item) -> String:
	return MakingRules.example_code(d as DishItem) if d is DishItem else ""


## Removes the dish on `f` (a waiter taking it away), returning its code.
func take_off(f: Fixture) -> String:
	var it := item_on(f)
	if it == null:
		return ""
	var k := code(it)
	w.despawn(it)
	return k


func add_ticket(recipe: StringName, extras: Array = []) -> int:
	_ticket += 1
	var ex: Array[StringName] = []
	for e in extras:
		ex.push_back(StringName(e))
	w.orders.orders.push_back({"id": _ticket, "group": null, "member": null, "recipe": recipe, "extras": ex,
		"table": 1, "created": float(_ticket), "round": 1})
	return _ticket


func drop_ticket(id: int) -> void:
	for i in range(w.orders.orders.size() - 1, -1, -1):
		if int(w.orders.orders[i]["id"]) == id:
			w.orders.orders.remove_at(i)


func crate_in(hop: Fixture, supply: StringName, n: int) -> CrateItem:
	return w.spawn_crate(supply, n, {"slot": [hop.net_id, 0]})


func dispenser(cell: Vector2i, rot: int, n := 6, cups := false) -> Fixture:
	var f := place(&"cup_dispenser" if cups else &"plate_dispenser", cell, rot)
	(mach(f) as DishDispenser).count = n
	return f


# -----------------------------------------------------------------------------
# Rules
# -----------------------------------------------------------------------------

func t_rules() -> void:
	print("[rules]")
	check(MakingRules.code_of(&"burger", [&"tomato_sliced", &"lettuce_chopped"]) == "burger+lettuce_chopped+tomato_sliced", "order codes list the extras in a fixed order")
	check(MakingRules.needs("club_sandwich") == Content.recipe(&"club_sandwich").required, "a layered dish needs its layers in order")
	var raw := w.spawn_item(&"patty") as FoodItem
	var done := w.spawn_item(&"patty", {"ck": perfect_ck(&"patty")}) as FoodItem
	var burnt := w.spawn_item(&"patty", {"ck": 5.0}) as FoodItem
	var dough := w.spawn_item(&"dough") as FoodItem
	var off := w.spawn_item(&"tomato_sliced") as FoodItem
	off.spoil()
	check(MakingRules.plate_refusal(raw).contains("isn't done"), "nothing raw goes on a dish: \"%s\"" % MakingRules.plate_refusal(raw))
	check(MakingRules.plate_refusal(burnt).contains("burnt"), "nothing burnt: \"%s\"" % MakingRules.plate_refusal(burnt))
	check(MakingRules.plate_refusal(off).contains("spoiled"), "nothing spoiled: \"%s\"" % MakingRules.plate_refusal(off))
	check(MakingRules.plate_refusal(done) == "" and MakingRules.plate_refusal(dough) == "", "a perfect patty and raw pizza dough (baked on the plate) are fine")
	check(MakingRules.station_kind(&"coffee") == "after" and MakingRules.station_kind(&"tomato_soup") == "before"
		and MakingRules.station_kind(&"pie_slice") == "before" and MakingRules.station_kind(&"ice_cream") == "", "coffee is poured after, soup and slices are served before, scoops are added")
	var latte_part := dish_of([&"milk"], true)
	check(MakingRules.covers(latte_part, "latte") and not MakingRules.covers(latte_part, "coffee"), "a cup of milk on its way to the coffee machine covers a latte ticket")
	for it in [raw, done, burnt, dough, off, latte_part]:
		w.despawn(it)


# -----------------------------------------------------------------------------
# Plate and cup dispensers
# -----------------------------------------------------------------------------

func t_dispenser() -> void:
	print("[dispenser]")
	clear()
	var disp := dispenser(c(0, 0), E, 3)
	var dd := mach(disp) as DishDispenser
	var b1 := place(&"conveyor", c(1, 0), E)
	var b2 := place(&"conveyor", c(2, 0), E)
	var dst := place(&"counter", c(3, 0), 0)
	sim(12.0)
	check(item_on(dst) is DishItem and item_on(b1) == null and item_on(b2) == null, "one plate reaches the counter; the belts stay clear")
	check(dd.count == 2, "only one left the dispenser (%d left)" % dd.count)
	check(dd.lamp == Machine.Lamp.IDLE and dd.why.contains("has a plate already"), "it stands by and says why: \"%s\"" % dd.why)   # A4: was amber
	w.despawn(item_on(dst))
	sim(8.0)
	check(item_on(dst) is DishItem and dd.count == 1, "take the plate away and the next one comes (%d left)" % dd.count)
	# With an assembler at the end of the line it gives one only when the
	# assembler is ready for a new dish.
	w.despawn(dst)
	var a := place(&"assembler", c(3, 0), E)
	asm(a).set_job("salad")
	dd.count = 4
	sim(15.0)
	check(asm(a).dish() != null and dd.count == 3 and item_on(b1) == null and item_on(b2) == null, "an assembler waiting on food gets one plate, not a flood (%d left)" % dd.count)
	# It tops itself up from a plate rack behind it.
	var rack := place(&"plate_rack", c(0, 1), 0)
	var dr := rack.get_component("DishRack") as DishRack
	dr.count = 3
	var d2 := dispenser(c(1, 1), E, 0)
	sim(3.0)
	check((mach(d2) as DishDispenser).count >= 1 and dr.count < 3, "an empty dispenser pulls clean plates from the rack behind it")
	check(not Automation.try_insert(disp, w.spawn_item(&"dishware", {"p": 1, "dt": true})) and not Automation.try_insert(disp, cup()), "a plate dispenser refuses dirty plates and cups")
	var cd := dispenser(c(4, 3), S, 0, true)
	check(Automation.try_insert(cd, w.spawn_item(&"dishware", {"p": 0, "m": 3})) and (mach(cd) as DishDispenser).count == 3, "a cup dispenser loads a pile of clean cups")
	check(dd.status_text().begins_with("3 clean plates"), "it says what it holds: \"%s\"" % dd.status_text())
	clear()


# -----------------------------------------------------------------------------
# The assembler
# -----------------------------------------------------------------------------

func t_assembler_setting() -> void:
	print("[assembler: setting]")
	clear()
	var a := place(&"assembler", c(2, 2), S)
	var am := asm(a)
	check(am.job == "" and Automation.try_insert(a, plate()) == false, "a new assembler is not set and takes nothing")
	var example := dish_of([&"bun", &"patty", &"tomato_sliced"])
	var q := query(a, example)
	check(q.get("label", "") == "Make classic burger (tomato slices)", "USE holding a burger with tomato: \"%s\"" % q.get("label", ""))
	act(a, dish_of([&"bun", &"patty", &"tomato_sliced"]))
	check(am.job == "burger+tomato_sliced", "copies that exact dish, extras and all (%s)" % am.job)
	check(query(a, dish_of([&"bun"])).get("blocked", false), "an unfinished dish can't set it")
	act(a, null)
	check(am.job == "", "USE with empty hands clears it")
	act(a, dish_of([&"lettuce_chopped", &"tomato_sliced"]))
	check(am.job == "salad", "and a salad sets it again")
	sim(0.2)
	check(am.lamp == Machine.Lamp.IDLE and am.why.begins_with("Waiting for a clean plate"), "it says what it waits for (calm until it has waited too long): \"%s\"" % am.why)   # A4: was amber
	var st: Dictionary = a.get_state()
	var a2 := place(&"assembler", c(4, 2), S)
	a2.set_state(st)
	check(asm(a2).job == "salad", "the dish it makes is saved with it")
	clear()


func t_assembler_refusals() -> void:
	print("[assembler: refusals]")
	clear()
	var a := place(&"assembler", c(2, 2), S)
	var am := asm(a)
	am.set_job("burger+tomato_sliced")
	var back := c(2, 1)
	var front := c(2, 3)
	var cases := [
		[w.spawn_item(&"patty"), "isn't done yet", "a raw patty"],
		[w.spawn_item(&"patty", {"ck": 5.0}), "burnt", "a burnt patty"],
		[w.spawn_item(&"lettuce_chopped"), "doesn't need", "lettuce (not on this burger)"],
		[w.spawn_crate(&"supply_buns", 4, {"none": true}), "crates", "a crate"],
		[w.spawn_item(&"dishware", {"p": 1, "dt": true}), "dirty", "a dirty plate"],
		[cup(), "needs a plate", "a cup"],
	]
	var off := w.spawn_item(&"tomato_sliced") as FoodItem
	off.spoil()
	cases.push_back([off, "spoiled", "spoiled tomato"])
	for cs in cases:
		var it: Item = cs[0]
		var why := am.refuse_reason(it, back)
		check(not Automation.try_insert(a, it, back) and why.contains(cs[1]), "refuses %s: \"%s\"" % [cs[2], Automation.refusal(a, it, "in front", back)])
		w.despawn(it)
	check(Automation.try_insert(a, w.spawn_item(&"bun"), back), "takes a bun from behind")
	check(Automation.try_insert(a, w.spawn_item(&"bun"), back), "and one for the next burger")
	var bun2 := w.spawn_item(&"bun")
	check(not Automation.try_insert(a, bun2, back) and am.refuse_reason(bun2, back).contains("already has enough"), "but not a third: \"%s\"" % am.refuse_reason(bun2, back))
	var pl := plate()
	check(not Automation.try_insert(a, pl, front), "nothing comes in through its front: \"%s\"" % am.refuse_reason(pl, front))
	check(Automation.try_insert(a, pl, c(1, 2)), "a plate from the side is fine")
	var q := query(a, w.spawn_item(&"patty"), GameConst.Verb.GRAB)
	check(q.get("blocked", false) and String(q.get("label", "")).contains("isn't done"), "a player holding a raw patty is told why: \"%s\"" % q.get("label", ""))
	w.despawn(bun2)
	clear()


## crates → hoppers → belts, a grill and an auto-chopper, arms → an
## assembler set to a burger with tomato → a counter. Nobody touches it.
func t_burger_line() -> void:
	print("[burger line]")
	clear()
	var a := place(&"assembler", c(3, 3), S)
	var dst := place(&"counter", c(3, 4), 0)
	# Buns down the back, plates merged onto the same belt.
	var hb := place(&"hopper", c(3, 0), S)
	place(&"conveyor", c(3, 1), S)
	place(&"conveyor", c(3, 2), S)
	var disp := dispenser(c(2, 1), E, 4)
	# Patties: a cold hopper drops them on the grill; an arm lifts them off.
	var hp := place(&"cold_hopper", c(1, 2), S)
	var grill := place(&"grill", c(1, 3), N)
	place(&"grabber", c(2, 3), E)
	# Tomatoes: hopper → auto-chopper → a belt into the assembler's side.
	var ht := place(&"hopper", c(5, 2), S)
	place(&"auto_chopper", c(5, 3), W)
	place(&"conveyor", c(4, 3), W)
	crate_in(hb, &"supply_buns", 3)
	crate_in(hp, &"supply_beef", 3)
	crate_in(ht, &"supply_tomatoes", 3)
	act(a, dish_of([&"bun", &"patty", &"tomato_sliced"]))
	p.global_position = GameConst.cell_center(TU.room_rect(w.grid, &"dining").position + Vector2i(1, 1))
	var t := sim_until(func(): return item_on(dst) != null, 90.0)
	var got := item_on(dst) as DishItem
	check(got != null, "a dish came out of the assembler onto the counter (%.1fs)" % t)
	if got:
		check(got.recipe() and got.recipe().id == &"burger", "it is a burger")
		check(RecipeManager.is_exact({"recipe": &"burger", "extras": [&"tomato_sliced"]}, got), "with tomato and nothing else: %s" % [got.content_ids()])
		check(got.quality() >= 0.95, "cooked just right (%s)" % RecipeManager.quality_word(got.quality()))
	check(grill.primary_slot().item == null or (grill.primary_slot().item as FoodItem).stage() <= 2, "nothing left burning on the grill")
	take_off(dst)
	t = sim_until(func(): return item_on(dst) != null, 60.0)
	check(t > 0.0 and code(item_on(dst)) == "burger+tomato_sliced", "and it makes the next one the same (%.1fs)" % t)
	check((mach(disp) as DishDispenser).count >= 1, "using one plate per burger (%d left of 4)" % (mach(disp) as DishDispenser).count)
	clear()


## A club sandwich: toast from a toaster, the rest on one belt in the wrong
## order. The assembler holds them on its tray and stacks them in order.
func t_layered() -> void:
	print("[layered]")
	clear()
	var a := place(&"assembler", c(3, 3), S)
	var dst := place(&"counter", c(3, 4), 0)
	asm(a).set_job("club_sandwich")
	var hb := place(&"hopper", c(0, 3), E)
	place(&"toaster", c(1, 3), S)
	place(&"grabber", c(2, 3), E)
	crate_in(hb, &"supply_bread", 2)
	var b0 := place(&"conveyor", c(3, 0), S)
	var b1 := place(&"conveyor", c(3, 1), S)
	var b2 := place(&"conveyor", c(3, 2), S)
	food(&"lettuce_chopped", b2)
	food(&"tomato_sliced", b1)
	food(&"cheese", b0)
	var disp := dispenser(c(4, 2), W, 2)
	var t := sim_until(func(): return item_on(dst) != null, 80.0)
	var got := item_on(dst) as DishItem
	if got == null:
		_dump()
	check(got != null and got.recipe() != null and got.recipe().id == &"club_sandwich", "a club sandwich came out, built from a scrambled belt (%.1fs)" % t)
	if got:
		check(got.content_ids() == Array(Content.recipe(&"club_sandwich").required), "stacked in order: %s" % [got.content_ids()])
		check(got.quality() > 0.9, "on golden toast (%s)" % RecipeManager.quality_word(got.quality()))
	var waiting := (1 if asm(a).dish() else 0)
	for bf in [b0, b1, b2]:
		if item_on(bf) is DishItem:
			waiting += 1
	check(2 - (mach(disp) as DishDispenser).count - waiting == 1, "one plate used for it (the next is on its way)")
	clear()


## A pizza is built raw on its plate and handed on to an oven line.
func t_pizza() -> void:
	print("[pizza]")
	clear()
	var keep := RecipeManager.menu.duplicate()
	RecipeManager.menu.push_back(&"pizza")
	var a := place(&"assembler", c(1, 2), E)
	asm(a).set_job(MakingRules.code_of(&"pizza", [&"pepperoni"]))
	var feed := place(&"conveyor", c(1, 1), S)
	var feed2 := place(&"conveyor", c(0, 2), E)
	place(&"conveyor", c(2, 2), E)
	var oven := place(&"oven", c(3, 2), E)
	place(&"grabber", c(4, 2), E)
	var dst := place(&"counter", c(5, 2), 0)
	var hop := place(&"hopper", c(1, 0), S)
	crate_in(hop, &"supply_dough", 1)
	food(&"sauce", feed2)
	var disp := dispenser(c(0, 1), E, 1)
	var extra := [&"cheese", &"pepperoni"]
	sim_until(func(): return asm(a).dish() != null, 10.0)
	for id in extra:
		sim_until(func(): return item_on(feed2) == null, 10.0)
		food(id, feed2)
	var t := sim_until(func(): return oven.primary_slot().item is DishItem, 40.0)
	var raw := oven.primary_slot().item as DishItem
	check(t > 0.0 and raw != null and MakingRules.covers(raw, "pizza+pepperoni"), "the assembler built a raw pizza and the belt took it to the oven (%.1fs)" % t)
	t = sim_until(func(): return item_on(dst) != null, 40.0)
	var got := item_on(dst) as DishItem
	check(got != null and got.recipe() != null and got.recipe().id == &"pizza" and got.quality() > 0.9, "the arm took it out of the oven baked golden (%s)" % (RecipeManager.quality_word(got.quality()) if got else "nothing"))
	RecipeManager.menu = keep
	clear()


# -----------------------------------------------------------------------------
# The ticket assembler
# -----------------------------------------------------------------------------

func t_ticket_assembler() -> void:
	print("[ticket assembler]")
	clear()
	var ta := place(&"ticket_assembler", c(2, 3), S)
	var tm := mach(ta) as TicketAssembler
	var dst := place(&"counter", c(2, 4), 0)
	var b0 := place(&"conveyor", c(2, 0), S)
	var b1 := place(&"conveyor", c(2, 1), S)
	var b2 := place(&"conveyor", c(2, 2), S)
	var disp := dispenser(c(1, 2), E, 6)
	# No tickets: it builds nothing and takes nothing.
	food(&"bun", b2)
	sim(6.0)
	check(tm.dish() == null and item_on(b2) != null and item_on(dst) == null, "with no tickets it takes nothing and builds nothing")
	check(tm.why == "No open tickets to make", "and says so: \"%s\"" % tm.why)
	check(not Automation.try_insert(ta, w.spawn_item(&"bun"), c(2, 2)), "a bun is refused: \"%s\"" % Automation.refusal(ta, w.spawn_item(&"bun"), "in front", c(2, 2)))
	w.despawn(item_on(b2))
	# Three different tickets, oldest first.
	var t1 := add_ticket(&"burger", [&"tomato_sliced"])
	var t2 := add_ticket(&"salad")
	var t3 := add_ticket(&"waffles", [&"maple_syrup"])
	var want := ["burger+tomato_sliced", "salad", "waffles+maple_syrup"]
	var made := []
	var feeds := [[&"bun", &"patty", &"tomato_sliced"], [&"lettuce_chopped", &"tomato_sliced"], [&"waffle", &"maple_syrup"]]
	var ids := [t1, t2, t3]
	for k in 3:
		for id in feeds[k]:
			sim_until(func(): return item_on(b0) == null, 20.0)
			food(id, b0, 0, {"ck": perfect_ck(id)})
		var t := sim_until(func(): return item_on(dst) != null, 40.0)
		var got := take_off(dst)
		made.push_back(got)
		drop_ticket(ids[k])   # the waiter serves it
		print("    ticket %d: %s after %.1fs" % [k + 1, got, t])
	check(made == want, "three different tickets served in order: %s" % [made])
	sim(4.0)
	check(tm.claimed_ticket() < 0 and tm.dish() == null and item_on(dst) == null, "and nothing more once they are served")
	check((mach(disp) as DishDispenser).count == 3, "three plates used, no more (%d left)" % (mach(disp) as DishDispenser).count)
	clear()


func t_double_booking() -> void:
	print("[double-booking]")
	clear()
	var a1 := place(&"ticket_assembler", c(1, 2), S)
	var a2 := place(&"ticket_assembler", c(4, 2), S)
	var m1 := mach(a1) as TicketAssembler
	var m2 := mach(a2) as TicketAssembler
	var t1 := add_ticket(&"salad")
	m1.read_tickets()
	m2.read_tickets()
	check(m1.claimed_ticket() == t1 and m2.claimed_ticket() < 0, "two ticket assemblers, one ticket: only one takes it")
	var t2 := add_ticket(&"salad")
	m2.read_tickets()
	check(m2.claimed_ticket() == t2, "a second ticket goes to the other one")
	drop_ticket(t1)
	drop_ticket(t2)
	m1.read_tickets()
	m2.read_tickets()
	check(m1.claimed_ticket() < 0 and m2.claimed_ticket() < 0, "tickets that go away are let go")
	# A finished dish already in the kitchen covers a ticket.
	var shelf := place(&"counter", c(3, 4), 0)
	var ready := dish_of([&"lettuce_chopped", &"tomato_sliced"])
	shelf.primary_slot().put(ready)
	var t3 := add_ticket(&"salad")
	m1.read_tickets()
	check(m1.claimed_ticket() < 0, "a salad already on a counter covers the salad ticket: nothing is built")
	w.despawn(ready)
	var held := dish_of([&"lettuce_chopped", &"tomato_sliced"])
	p.hold(held)
	m1.read_tickets()
	check(m1.claimed_ticket() < 0, "so does one in a player's hands")
	w.despawn(p.take_held())
	m1.read_tickets()
	check(m1.claimed_ticket() == t3, "once it's gone the ticket is taken")
	# The order valve counts the same way (finished dishes only).
	check(MakingRules.uncovered(w, null, false).size() == 1 and MakingRules.uncovered(w, m2, true).is_empty(), "the ticket counts as covered for the other assembler, still open for the valve")
	clear()


# -----------------------------------------------------------------------------
# The order valve
# -----------------------------------------------------------------------------

func t_valve() -> void:
	print("[order valve]")
	clear()
	var hop := place(&"hopper", c(0, 2), E)
	var valve := place(&"order_valve", c(1, 2), E)
	var vm := mach(valve) as OrderValve
	place(&"conveyor", c(2, 2), E)
	place(&"conveyor", c(3, 2), E)
	var dst := place(&"counter", c(4, 2), 0)
	var cr := crate_in(hop, &"supply_tomatoes", 6)
	sim(10.0)
	check(item_on(dst) == null and item_on(valve) != null, "nothing ordered: the valve holds the line")
	check(vm.why.contains("no ticket needs it") and vm.lamp == Machine.Lamp.IDLE, "and says why, standing by: \"%s\"" % vm.why)   # A4: was amber
	var left := cr.count
	var t1 := add_ticket(&"salad")
	sim(8.0)
	check(item_on(dst) != null and item_on(dst).def_id == &"tomato", "a salad ticket lets one tomato through")
	sim(6.0)
	check(item_on(valve) != null and cr.count == left - 1, "only one: the line ahead holds enough for the ticket (%s)" % vm.why)
	add_ticket(&"burger", [&"tomato_sliced"])
	var dst_n := func() -> int:
		var n := 0
		for x in range(2, 4):
			if item_on(w.grid.fixture_at(c(x, 2))):
				n += 1
		return n + (1 if item_on(dst) else 0)
	sim(8.0)
	check(dst_n.call() == 2, "a burger with tomato lets a second one through (%d on the line)" % dst_n.call())
	drop_ticket(t1)
	clear()


# -----------------------------------------------------------------------------
# Attachments and appliances that now run for machines
# -----------------------------------------------------------------------------

func t_attachments() -> void:
	print("[attachments]")
	clear()
	var st := place(&"auto_stirrer", c(0, 0), S)
	place(&"counter", c(0, 1), 0)
	sim(0.2)
	check(mach(st).lamp == Machine.Lamp.STOP and mach(st).why == "Face me to a soup pot or a milk pan", "a stirrer facing a counter: \"%s\"" % mach(st).why)
	var sa := place(&"scoop_arm", c(2, 1), S)
	place(&"counter", c(2, 0), 0)
	place(&"counter", c(2, 2), 0)
	sim(0.2)
	check(mach(sa).why == "Put an ice cream freezer behind me", "a scoop arm with no freezer behind: \"%s\"" % mach(sa).why)
	# With a freezer behind and an assembler that doesn't want ice cream in
	# front, it never scoops.
	var fz := place(&"ice_cream_freezer", c(2, 0), S)
	var tub := food(&"ice_cream_tub", fz, 1)
	var a := place(&"assembler", c(2, 2), S)
	asm(a).set_job("salad")
	sim(8.0)
	check((tub as FoodItem).portions_left() == 8 and item_on(sa) == null, "it only scoops when the machine in front wants a scoop (%s)" % mach(sa).why)
	asm(a).set_job("sundae")
	# hook: X1: ice cream is scooped only once the rest of the sundae is in.
	Automation.try_insert(a, plate(), c(1, 2))
	Automation.try_insert(a, w.spawn_item(&"fudge"), c(1, 2))
	var t := sim_until(func(): return (tub as FoodItem).portions_left() < 8, 10.0)
	check(t > 0.0 and (tub as FoodItem).portions_left() == 7, "set to sundaes, it scoops one for the assembler once the plate and fudge are in (%.1fs)" % t)
	sim(6.0)
	check((tub as FoodItem).portions_left() == 7, "and only the one it needs")
	# The waffle iron: batter off a belt, flipped by itself, an arm takes the
	# golden waffle (arms couldn't see it before).
	clear()
	var hb := place(&"cold_hopper", c(0, 2), E)
	place(&"conveyor", c(1, 2), E)
	place(&"waffle_iron", c(2, 2), E)
	place(&"grabber", c(3, 2), E)
	var dst := place(&"counter", c(4, 2), 0)
	crate_in(hb, &"supply_waffle_batter", 1)
	t = sim_until(func(): return item_on(dst) != null, 40.0)
	var wf := item_on(dst) as FoodItem
	check(wf != null and wf.def_id == &"waffle" and wf.quality() >= 0.95, "a machine-fed waffle iron flips itself; an arm takes the golden waffle (%.1fs)" % t)
	# The mixing bowl: hand whisking still beats the machine's.
	clear()
	var bowl := place(&"mixing_bowl", c(1, 1), S)
	var mx := bowl.get_component("Mixer") as Mixer
	Automation.try_insert(bowl, w.spawn_item(&"flour"), c(1, 0))
	Automation.try_insert(bowl, w.spawn_item(&"egg"), c(1, 0))
	check(mx.machine_fed, "filled by a machine, the bowl whisks by itself")
	sim(3.0)
	check(bowl.primary_slot().item == null and mx.work > 0.0, "slowly: not done after 3 s (%.1f of %.1f)" % [mx.work, Content.item(&"muffin_tray").mix_work])
	t = sim_until(func(): return bowl.primary_slot().item != null, 10.0)
	check(t > 0.0, "a tray of batter after %.1fs more (by hand: 2.5 s)" % t)
	clear()


# -----------------------------------------------------------------------------
# A machine-made dish of every course: the Diner
# -----------------------------------------------------------------------------

func t_diner_courses() -> void:
	print("[diner: every course by machine]")
	_soup_line()
	_sundae_line()
	_coffee_line()


## Starter: tomato soup. Hoppers fill the pot, a dispenser brings bowls, the
## auto-stirrer keeps it at a simmer (stirring needed hands before), an arm
## carries each bowl to a shelf.
func _soup_line() -> void:
	clear()
	var ht := place(&"hopper", c(0, 2), E)
	var hm := place(&"cold_hopper", c(1, 1), S)
	place(&"conveyor", c(1, 2), E)
	var pot := place(&"soup_pot", c(2, 2), S)
	var stir := place(&"auto_stirrer", c(2, 1), S)
	var disp := dispenser(c(3, 2), W, 4)
	place(&"grabber", c(2, 3), S)
	var b := place(&"conveyor", c(2, 4), E)
	var shelf := place(&"buffer_shelf", c(3, 4), E)
	crate_in(ht, &"supply_tomatoes", 2)
	crate_in(hm, &"supply_milk", 1)
	var sp := pot.get_component("SimmerPot") as SimmerPot
	var bowls := func() -> int:
		var n := 0
		for s in shelf.slots:
			if s.item is DishItem and (s.item as DishItem).recipe() and (s.item as DishItem).recipe().id == &"tomato_soup":
				n += 1
		return n
	var t := sim_until(func(): return bowls.call() >= 4, 120.0)
	check(t > 0.0, "diner starter: four bowls of tomato soup made by machines alone (%.1fs)" % t)
	var worst := 1.0
	for s in shelf.slots:
		if s.item is DishItem:
			worst = minf(worst, (s.item as DishItem).quality())
	check(worst > 0.0 and not sp._boiled, "none boiled over, every bowl is good (worst %s)" % RecipeManager.quality_word(worst))
	check(mach(stir).why.begins_with("Waiting") or mach(stir).lamp != Machine.Lamp.STOP, "the stirrer kept it at a simmer: \"%s\"" % mach(stir).why)
	# Without the stirrer the same pot boils over before four bowls are out.
	clear()
	pot = place(&"soup_pot", c(2, 2), S)
	sp = pot.get_component("SimmerPot") as SimmerPot
	for id in [&"tomato", &"tomato", &"milk"]:
		sp.add_ingredient(w.spawn_item(id), true)
	sim(60.0)
	check(sp._boiled, "left alone, the same pot boils over: the stirrer is what saves it")
	clear()


## Dessert: a sundae. A cold hopper loads a tub of ice cream into the
## freezer, the scoop arm scoops (it needed hands before), fudge from a
## hopper, a plate from the dispenser, the assembler builds it.
func _sundae_line() -> void:
	clear()
	# freezer → scoop arm → assembler in a row; the tub and the fudge come
	# from hoppers, the plate from a dispenser.
	var fz := place(&"ice_cream_freezer", c(0, 2), E)
	var arm := place(&"scoop_arm", c(1, 2), E)
	var a := place(&"assembler", c(2, 2), E)
	var dst := place(&"counter", c(3, 2), 0)
	asm(a).set_job("sundae")
	var hi := place(&"cold_hopper", c(0, 0), S)
	place(&"conveyor", c(0, 1), S)
	var hf := place(&"hopper", c(2, 0), S)
	place(&"conveyor", c(2, 1), S)
	var disp := dispenser(c(2, 3), N, 2)
	crate_in(hi, &"supply_ice_cream", 1)
	crate_in(hf, &"supply_fudge", 2)
	var t := sim_until(func(): return item_on(dst) != null, 60.0)
	var got := item_on(dst) as DishItem
	check(got != null and got.recipe() != null and got.recipe().id == &"sundae", "diner dessert: a sundae made by machines alone, scooped by the scoop arm (%.1fs)" % t)
	if got:
		check(got.quality() >= 0.9, "served before it melts (%s)" % RecipeManager.quality_word(got.quality()))
	check((fz.get_component("IceCreamFreezer") as IceCreamFreezer).tub() != null, "the tub went into the freezer off the hopper's belt")
	check(mach(arm).lamp != Machine.Lamp.STOP, "the scoop arm: \"%s\"" % mach(arm).why)
	check((mach(disp) as DishDispenser).count + (1 if asm(a).dish() else 0) == 1, "one plate used (the next one is already waiting in the assembler)")
	clear()


## Drink: coffee. Beans from a hopper load the machine, the cup dispenser
## puts a cup under it, an arm takes it once it's a full pour.
func _coffee_line() -> void:
	clear()
	var hb := place(&"hopper", c(1, 0), S)
	place(&"conveyor", c(1, 1), S)
	var cm := place(&"coffee_machine", c(1, 2), S)
	dispenser(c(0, 2), E, 2, true)
	place(&"grabber", c(1, 3), S)
	var dst := place(&"counter", c(1, 4), 0)
	crate_in(hb, &"supply_coffee", 1)
	var t := sim_until(func(): return item_on(dst) != null, 40.0)
	var got := item_on(dst) as DishItem
	check(got != null and got.recipe() != null and got.recipe().id == &"coffee" and got.quality() > 0.9, "diner drink: coffee poured to just right by machines alone (%.1fs)" % t)
	check((cm.get_component("CoffeeBrewer") as CoffeeBrewer).beans > 0, "the beans came off the hopper's belt")
	clear()


# -----------------------------------------------------------------------------
# A machine-made dish of every course: the Coffee Shop
# -----------------------------------------------------------------------------

func t_cafe_courses() -> void:
	print("[coffee shop: every course by machine]")
	_muffin_line()
	_parfait_line()
	_affogato_line()
	_latte_line()


## Main: a muffin. Flour and eggs into the mixing bowl, which whisks by
## itself when a machine fills it (it needed hands before); an arm puts the
## tray in the oven and takes it out golden; the assembler serves a muffin
## from the tray onto each plate.
func _muffin_line() -> void:
	clear()
	var hf := place(&"hopper", c(0, 1), E)
	var he := place(&"cold_hopper", c(1, 0), S)
	place(&"conveyor", c(1, 1), S)
	var bowl := place(&"mixing_bowl", c(1, 2), S)
	place(&"grabber", c(2, 2), E)
	var oven := place(&"oven", c(3, 2), S)
	place(&"grabber", c(3, 3), S)
	var a := place(&"assembler", c(3, 4), E)
	var dst := place(&"counter", c(4, 4), 0)
	var disp := dispenser(c(2, 4), E, 3)
	asm(a).set_job("muffin")
	crate_in(hf, &"supply_flour", 1)
	crate_in(he, &"supply_eggs", 1)
	var mx := bowl.get_component("Mixer") as Mixer
	var t0 := sim_until(func(): return bowl.primary_slot().item != null or oven.primary_slot().item != null, 40.0)
	check(t0 > 0.0, "the bowl whisked a tray of batter by itself (%.1fs)" % t0)
	var t := sim_until(func(): return item_on(dst) != null, 80.0)
	var got := item_on(dst) as DishItem
	check(got != null and got.recipe() != null and got.recipe().id == &"muffin" and got.quality() > 0.9, "coffee shop main: a golden muffin made by machines alone (%.1fs)" % t)
	take_off(dst)
	t = sim_until(func(): return item_on(dst) != null, 20.0)
	check(t > 0.0 and code(item_on(dst)) == "muffin", "the next plate gets the next muffin off the same tray")
	check(mx.machine_fed == false and mx.added.is_empty(), "the bowl is empty again")
	clear()


## Starter: a yogurt parfait, layered. Three hoppers on one belt; the
## assembler takes them as they come and layers them in order.
func _parfait_line() -> void:
	clear()
	var a := place(&"assembler", c(3, 3), S)
	var dst := place(&"counter", c(3, 4), 0)
	asm(a).set_job("parfait")
	var b0 := place(&"conveyor", c(1, 2), E)
	place(&"conveyor", c(2, 2), E)
	var turn := place(&"conveyor", c(3, 2), S)
	var hg := place(&"hopper", c(0, 2), E)
	var hb := place(&"cold_hopper", c(1, 1), S)
	var hy := place(&"cold_hopper", c(2, 1), S)
	dispenser(c(4, 3), W, 2, true)
	# Granola first, then berries, then yogurt: the wrong way up.
	crate_in(hg, &"supply_granola", 1)
	crate_in(hb, &"supply_berries", 1)
	crate_in(hy, &"supply_yogurt", 1)
	var t := sim_until(func(): return item_on(dst) != null, 60.0)
	var got := item_on(dst) as DishItem
	check(got != null and got.recipe() != null and got.recipe().id == &"parfait", "coffee shop starter: a parfait made by machines alone (%.1fs)" % t)
	if got:
		check(got.content_ids() == Array(Content.recipe(&"parfait").required), "layered yogurt, berries, granola: %s" % [got.content_ids()])
	clear()


## Dessert: an affogato. A cup into the freezer for a scoop, an arm to the
## coffee machine, an arm out once the pour is full.
func _affogato_line() -> void:
	clear()
	var hi := place(&"cold_hopper", c(1, 0), S)
	place(&"conveyor", c(1, 1), S)
	var fz := place(&"ice_cream_freezer", c(1, 2), E)
	dispenser(c(0, 2), E, 2, true)
	place(&"grabber", c(2, 2), E)
	var cm := place(&"coffee_machine", c(3, 2), E)
	(cm.get_component("CoffeeBrewer") as CoffeeBrewer).beans = 5
	place(&"grabber", c(4, 2), E)
	var dst := place(&"counter", c(5, 2), 0)
	crate_in(hi, &"supply_ice_cream", 1)
	var t := sim_until(func(): return item_on(dst) != null, 60.0)
	var got := item_on(dst) as DishItem
	check(got != null and got.recipe() != null and got.recipe().id == &"affogato" and got.quality() > 0.5, "coffee shop dessert: an affogato made by machines alone (%.1fs, %s)" % [t, RecipeManager.quality_word(got.quality()) if got else "-"])
	check((fz.get_component("IceCreamFreezer") as IceCreamFreezer).tub() != null, "the freezer was loaded off the hopper's belt")
	clear()


## Drink: a latte. The assembler puts milk in a cup and hands it straight on
## to the coffee machine in front of it; an arm takes it at a full pour.
func _latte_line() -> void:
	clear()
	var a := place(&"assembler", c(2, 2), S)
	act(a, dish_of([&"milk", &"coffee"], true))
	check(asm(a).job == "latte", "an assembler shown a latte makes lattes")
	var hm := place(&"cold_hopper", c(2, 0), S)
	place(&"conveyor", c(2, 1), S)
	dispenser(c(1, 2), E, 2, true)
	var cm := place(&"coffee_machine", c(2, 3), S)
	(cm.get_component("CoffeeBrewer") as CoffeeBrewer).beans = 5
	place(&"grabber", c(2, 4), S)
	var dst := place(&"counter", c(2, 5), 0)
	crate_in(hm, &"supply_milk", 1)
	var t := sim_until(func(): return item_on(dst) != null, 60.0)
	var got := item_on(dst) as DishItem
	check(got != null and got.recipe() != null and got.recipe().id == &"latte" and got.quality() > 0.9, "coffee shop drink: a latte, milk by the assembler, coffee by the machine (%.1fs)" % t)
	check(asm(a).why.begins_with("Built it") or asm(a).why.begins_with("Waiting") or asm(a).why.begins_with("Handed"), "the assembler says the coffee goes in at the machine: \"%s\"" % asm(a).why)
	clear()


# -----------------------------------------------------------------------------
# Parts only one place has
# -----------------------------------------------------------------------------

func t_place_parts() -> void:
	print("[place parts]")
	var themes := {&"clockwork_arm": "street", &"cellar_chute": "street", &"overhead_rail": "train",
		&"larder_hopper": "train", &"pneumatic_tube": "space", &"tractor_pad": "space"}
	var by_theme := {}
	for id in themes:
		var fd := Content.fixture(id)
		check(fd != null and fd.only_theme == themes[id], "%s exists only at %s" % [id, themes[id]])
		by_theme[themes[id]] = int(by_theme.get(themes[id], 0)) + 1
	check(by_theme.get("street", 0) >= 2 and by_theme.get("train", 0) >= 2 and by_theme.get("space", 0) >= 2, "at least two parts for each place")
	check(not w.build.buy_fixture(&"overhead_rail") and not w.build.buy_fixture(&"pneumatic_tube"), "Main Street can't buy the train's or the station's parts")
	check(not w.build.blueprint_offered(Content.blueprint(&"bp_overhead_rail")) and w.build.blueprint_offered(Content.blueprint(&"bp_cellar_chute")), "nor see their plans; it sees its own")
	clear()
	# Clockwork arm: no power needed.
	var src := place(&"counter", c(0, 0), 0)
	var arm := place(&"clockwork_arm", c(1, 0), E)
	var dst := place(&"counter", c(2, 0), 0)
	var src2 := place(&"counter", c(0, 1), 0)
	var arm2 := place(&"grabber", c(1, 1), E)
	var dst2 := place(&"counter", c(2, 1), 0)
	food(&"bun", src)
	food(&"bun", src2)
	w.disasters.power_out = true
	sim(6.0)
	check(item_on(dst) != null and item_on(dst2) == null, "in a power cut the clockwork arm keeps working; a grabber stops")
	if mach(arm2).why != "No power":
		_dump()
	check(mach(arm2).why == "No power" and mach(arm).lamp != Machine.Lamp.STOP, "the grabber says \"%s\"" % mach(arm2).why)
	w.disasters.power_out = false
	clear()
	# Cellar chute: crates through the wall between the kitchen and the store.
	var pair := TU.wall_pairs(w.grid, &"kitchen", &"storage")
	check(not pair.is_empty(), "there's a wall between the kitchen and the storeroom")
	if not pair.is_empty():
		var kc: Vector2i = pair[0][0]
		var sc: Vector2i = pair[0][1]
		var d: Vector2i = sc - kc
		for cc in [kc, sc, sc + d, kc - d]:
			var o := w.grid.fixture_at(cc)
			if o:
				w.despawn(o)
		var ch_in := w.spawn_fixture(&"cellar_chute", sc, _rot_of(-d))
		var ch_out := w.spawn_fixture(&"cellar_chute", kc, _rot_of(-d))
		var hop := w.spawn_fixture(&"hopper", kc - d, _rot_of(-d))
		var cr := w.spawn_crate(&"supply_tomatoes", 5, {"none": true})
		check(Automation.try_insert(ch_in, cr, sc + d), "a crate drops into the cellar chute in the storeroom")
		check(not Automation.try_insert(ch_in, w.spawn_item(&"tomato"), sc + d), "a loose tomato doesn't: \"%s\"" % mach(ch_in).refuse_reason(w.spawn_item(&"tomato"), sc + d))
		var t := sim_until(func(): return (mach(hop) as Hopper).crate() == cr, 20.0)
		check(t > 0.0, "and comes up in the kitchen's chute, through the wall, into the hopper (%.1fs)" % t)
		(mach(ch_out) as LinkedPort).set_channel(2)
		var cr2 := w.spawn_crate(&"supply_buns", 3, {"none": true})
		Automation.try_insert(ch_in, cr2, sc + d)
		sim(1.0)
		check(mach(ch_in).lamp == Machine.Lamp.STOP and mach(ch_in).why.contains("No other chute"), "on different bands they don't link: \"%s\"" % mach(ch_in).why)
		for f in [ch_in, ch_out, hop]:
			w.despawn(f)
	clear()
	# Pneumatic tube: one thing at a time across the kitchen.
	var tin := place(&"pneumatic_tube", c(0, 0), E)
	var tout := place(&"pneumatic_tube", c(area.size.x - 1, area.size.y - 2), S)
	var tdst := place(&"counter", c(area.size.x - 1, area.size.y - 1), 0)
	var feed := place(&"conveyor", c(0, 1), N)
	food(&"tomato", feed)
	var t2 := sim_until(func(): return item_on(tdst) != null, 10.0)
	check(t2 > 0.0 and item_on(tdst).def_id == &"tomato", "a tube shoots a tomato to the far tube (%.1fs)" % t2)
	check(not Automation.try_insert(tin, w.spawn_crate(&"supply_buns", 2, {"none": true}), c(0, 1)), "crates don't fit in a tube")
	clear()
	# Overhead rail: people walk under it.
	var r1 := place(&"overhead_rail", c(1, 2), E)
	var r2 := place(&"overhead_rail", c(2, 2), E)
	var rdst := place(&"counter", c(3, 2), 0)
	check(w.grid.walkable(c(1, 2)) and w.grid.walkable(c(2, 2)), "the overhead rail's cells stay walkable")
	food(&"bun", r1)
	var t3 := sim_until(func(): return item_on(rdst) != null, 10.0)
	check(t3 > 0.0, "and it carries a bun along and down onto the counter (%.1fs)" % t3)
	check(r2.slot(0).position.y > 1.8, "high above the aisle")
	clear()
	# Ice-box larder: three crates of one food, chilled.
	var lh := place(&"larder_hopper", c(1, 1), S)
	var lb := place(&"conveyor", c(1, 2), S)
	var ldst := place(&"counter", c(1, 3), 0)
	var lm := mach(lh) as LarderHopper
	for k in 3:
		check(Automation.try_insert(lh, w.spawn_crate(&"supply_beef", 2, {"none": true}), c(1, 0)), "the larder takes crate %d of patties" % (k + 1))
	var other := w.spawn_crate(&"supply_buns", 2, {"none": true})
	check(not Automation.try_insert(lh, other, c(1, 0)) and lm.refuse_reason(other, c(1, 0)).contains("only holds"), "but not a crate of buns: \"%s\"" % lm.refuse_reason(other, c(1, 0)))
	check(lh.slot(0).item.is_cold() and lh.slot(2).item.is_cold(), "its crates are kept cold")
	check(lm.units_left() == 6, "six patties in three crates")
	sim(20.0)
	check(item_on(ldst) != null and item_on(ldst).def_id == &"patty", "and it feeds the line one at a time")
	w.despawn(other)
	clear()
	# Tractor pad: gathers up loose things.
	var pad := place(&"tractor_pad", c(2, 2), E)
	var pb := place(&"conveyor", c(3, 2), E)
	var loose := w.spawn_item(&"tomato")
	loose.place_on_floor(GameConst.cell_center(c(1, 3)) + Vector3(0.2, 0, 0.1))
	var junk := w.spawn_item(&"trash_bag")
	junk.place_on_floor(GameConst.cell_center(c(2, 3)))
	check(w.grid.walkable(c(2, 2)), "the pad lies flat: people walk over it")
	var t4 := sim_until(func(): return item_on(pb) == loose, 10.0)
	check(t4 > 0.0, "a loose tomato on the floor is pulled onto the pad and handed to the belt (%.1fs)" % t4)
	check(junk.is_loose(), "a trash bag is left alone")
	w.despawn(junk)
	clear()


## Every machine in the area and what it says (for a failing check).
func _dump() -> void:
	for m in w.machines.all():
		if area.has_point(m.fixture.cell):
			var held := []
			for s in m.fixture.slots:
				if s.item:
					held.push_back(s.item.display_name())
			print("    %s %s lamp %d: %s %s" % [m.fixture.def_id, m.fixture.cell - area.position, m.lamp, m.why, held])


func _rot_of(d: Vector2i) -> int:
	for r in 4:
		if GameConst.dir_from_rot(r) == d:
			return r
	return 0


# -----------------------------------------------------------------------------
# Conservation
# -----------------------------------------------------------------------------

## Every unit of food, every crate and every dish (dispenser stacks count).
func census() -> Dictionary:
	var food_n := 0
	var crates := 0
	var dishes := 0
	for e in w.entities.values():
		if not is_instance_valid(e) or e.is_queued_for_deletion():
			continue
		if e is CrateItem:
			food_n += (e as CrateItem).count
			crates += 1 + (e as CrateItem).empties
		elif e is DishItem:
			dishes += (e as DishItem).plates + (e as DishItem).mugs
			food_n += (e as DishItem).contents.size()
		elif e is FoodItem:
			food_n += 1
		elif e is Fixture:
			var dd := (e as Fixture).get_component("DishDispenser") as DishDispenser
			if dd:
				dishes += dd.count
	return {"food": food_n, "crates": crates, "dishes": dishes}


func t_conservation() -> void:
	print("[conservation]")
	clear()
	seed(777)
	# Also clear the cells round the area, so nothing outside takes part.
	var kr := TU.room_rect(w.grid, &"kitchen")
	for x in range(kr.position.x, kr.end.x):
		for z in range(kr.position.y, kr.end.y):
			var o := w.grid.fixture_at(Vector2i(x, z))
			if o:
				w.despawn(o)
	# A ring of belts (with an overhead rail in it) round the area, and
	# splitters off it into an assembler, a ticket assembler behind an order
	# valve and a pair of pneumatic tubes; a dispenser, a hopper and arms top
	# it up; outputs merge back into the ring; food scattered everywhere.
	var lay := [
		[&"conveyor", 0, 0, E], [&"conveyor", 1, 0, E], [&"splitter", 2, 0, E], [&"overhead_rail", 3, 0, E], [&"overhead_rail", 4, 0, E], [&"conveyor", 5, 0, S],
		[&"conveyor", 5, 1, S], [&"splitter", 5, 2, S], [&"conveyor", 5, 3, S], [&"conveyor", 5, 4, S], [&"conveyor", 5, 5, W],
		[&"conveyor", 4, 5, W], [&"conveyor", 3, 5, W], [&"conveyor", 2, 5, W], [&"conveyor", 1, 5, W], [&"conveyor", 0, 5, N],
		[&"conveyor", 0, 4, N], [&"splitter", 0, 3, N], [&"conveyor", 0, 2, N], [&"conveyor", 0, 1, N],
		[&"plate_dispenser", 1, 1, E], [&"conveyor", 2, 1, S], [&"hopper", 3, 1, W], [&"pneumatic_tube", 4, 1, N],
		[&"grabber", 1, 2, W], [&"assembler", 2, 2, S], [&"ticket_assembler", 3, 2, S], [&"order_valve", 4, 2, W],
		[&"pneumatic_tube", 1, 3, S], [&"conveyor", 2, 3, S], [&"conveyor", 3, 3, S], [&"counter", 4, 3, 0],
		[&"conveyor", 1, 4, S], [&"conveyor", 2, 4, S], [&"conveyor", 3, 4, S], [&"grabber", 4, 4, S],
	]
	var fx := {}
	for r in lay:
		var cell := c(r[1], r[2])
		if area.has_point(cell):
			fx[Vector2i(r[1], r[2])] = place(r[0], cell, r[3])
	check(fx.size() == 36, "a messy layout of %d parts" % fx.size())
	asm(fx[Vector2i(2, 2)]).set_job("salad")
	(mach(fx[Vector2i(1, 1)]) as DishDispenser).count = 5
	add_ticket(&"salad")
	add_ticket(&"burger", [&"lettuce_chopped"])
	w.spawn_crate(&"supply_tomatoes", 5, {"slot": [fx[Vector2i(3, 1)].net_id, 0]})
	w.spawn_item(&"dishware", {"p": 1}, {"slot": [fx[Vector2i(4, 3)].net_id, 0]})
	var foods := [&"tomato_sliced", &"lettuce_chopped", &"bun", &"tomato", &"cheese"]
	for k in fx:
		var f: Fixture = fx[k]
		if f.get_component("Conveyor") and f.primary_slot().item == null and randf() < 0.7:
			if randf() < 0.12:
				w.spawn_item(&"dishware", {"p": 1}, {"slot": [f.net_id, 0]})
			else:
				var id: StringName = foods[randi() % foods.size()]
				food(id, f)
	var before := census()
	var where := {}
	for e in w.entities.values():
		if e is Item and (e as Item).slot:
			where[e] = (e as Item).slot
	var moves := 0
	for k in 60:
		sim(1.0)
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
		if area.has_point(GameConst.world_to_cell((it as Item).global_position)):
			on_floor += 1
	check(on_floor == 0, "and nothing was dropped on the floor (%d)" % on_floor)
	_dump()
	var lit := {Machine.Lamp.GO: 0, Machine.Lamp.WAIT: 0, Machine.Lamp.STOP: 0}
	for m in w.machines.all():
		if lit.has(m.lamp):
			lit[m.lamp] += 1
	print("  (lamps at the end: %d green, %d amber, %d red)" % [lit[Machine.Lamp.GO], lit[Machine.Lamp.WAIT], lit[Machine.Lamp.STOP]])
	clear()


# -----------------------------------------------------------------------------
# The Workshop
# -----------------------------------------------------------------------------

func t_blueprints() -> void:
	print("[workshop]")
	var parts := [&"plate_dispenser", &"cup_dispenser", &"auto_stirrer", &"scoop_arm", &"assembler", &"ticket_assembler", &"order_valve",
		&"clockwork_arm", &"cellar_chute", &"overhead_rail", &"larder_hopper", &"pneumatic_tube", &"tractor_pad"]
	var ok := true
	for id in parts:
		var fd := Content.fixture(id)
		if fd == null or fd.blueprint == &"" or Content.blueprint(fd.blueprint) == null or fd.price <= 0.0:
			ok = false
			print("  (no plans or price for %s)" % id)
		if not MachineRegistry.GHOST.has(id):
			ok = false
			print("  (no ghost arrows for %s)" % id)
	check(ok, "every new part has a price, plans in the Workshop and ghost arrows")
	var ba := Content.blueprint(&"bp_assembler")
	var bt := Content.blueprint(&"bp_ticket_assembler")
	check(ba.unlock_stars >= 2.5 and ba.unlock_day >= 5, "the assembler is a mid-game goal (%.1f★, day %d)" % [ba.unlock_stars, ba.unlock_day])
	check(bt.unlock_stars >= 4.0 and bt.unlock_day >= 8 and bt.requires.has(&"bp_assembler"), "the ticket assembler a late one (%.1f★, day %d)" % [bt.unlock_stars, bt.unlock_day])
	check(Content.blueprint(&"bp_order_valve").requires.has(&"bp_sorter") and Content.blueprint(&"bp_dish_dispenser").requires.has(&"bp_hopper"), "they hang off the first machines' tree")
	# Star gates read the best rating ever reached, not today's.
	var keep := w.build.blueprints.duplicate()
	w.build.blueprints.clear()
	for id in [&"bp_conveyor", &"bp_hopper", &"bp_grabber", &"bp_dish_dispenser"]:
		w.build.blueprints.push_back(id)
	w.day.day = 9
	w.economy.change_reputation(1.0 - w.economy.reputation)
	w.career.best_stars = 3.4
	check(w.build.blueprint_lock_reason(ba) == "", "a restaurant that once reached 3.4★ can buy assembler plans on a 1★ day (\"%s\")" % w.build.blueprint_lock_reason(ba))
	w.career.best_stars = 1.0
	check(w.build.blueprint_lock_reason(ba).begins_with("Needs"), "one that never did can't: \"%s\"" % w.build.blueprint_lock_reason(ba))
	w.day.day = 20   # (U1: the ticket assembler plans open on day 14)
	check(w.build.blueprint_lock_reason(bt).begins_with("Needs"), "nor ticket assembler plans: \"%s\"" % w.build.blueprint_lock_reason(bt))
	w.day.day = 4
	w.career.best_stars = 5.0
	check(w.build.blueprint_lock_reason(ba).begins_with("From day"), "and the day gate holds: \"%s\"" % w.build.blueprint_lock_reason(ba))
	w.build.blueprints = keep
	w.day.day = 3
	w.career.best_stars = 0.0
	w.economy.change_reputation(2.0 - w.economy.reputation)


# -----------------------------------------------------------------------------
# Readable: lamps, words, pictures
# -----------------------------------------------------------------------------

func t_look() -> void:
	print("[look]")
	clear()
	var parts := [&"plate_dispenser", &"cup_dispenser", &"auto_stirrer", &"scoop_arm", &"assembler", &"ticket_assembler", &"order_valve",
		&"clockwork_arm", &"cellar_chute", &"overhead_rail", &"larder_hopper", &"pneumatic_tube", &"tractor_pad"]
	var placed := []
	var k := 0
	for id in parts:
		var cell := c(k % area.size.x, k / area.size.x * 2)
		placed.push_back(place(id, cell, S))
		k += 1
	sim(1.0)
	await get_tree().process_frame
	await get_tree().process_frame
	var lamps := 0
	var words := 0
	for f in placed:
		var m := mach(f)
		if m and m._lamp_mi != null:
			lamps += 1
		if f.status_text() != "":
			words += 1
		else:
			print("  (no words from %s)" % f.def_id)
	check(lamps == parts.size(), "every new part has a status lamp (%d/%d)" % [lamps, parts.size()])
	check(words == parts.size(), "and says what it is doing (%d/%d)" % [words, parts.size()])
	var a: Fixture = placed[4]
	asm(a).set_job("burger+tomato_sliced")
	asm(a)._look_t = 0.0
	await get_tree().process_frame
	check(asm(a)._sign != null and asm(a)._sign.get_child_count() >= 3, "the assembler shows a picture of its dish and what it waits for")
	for id in parts:
		var g := MachineRegistry.ghost_arrows(Content.fixture(id))
		check(g != null, "%s's ghost shows its arrows" % id)
		if g:
			g.free()
	clear()
