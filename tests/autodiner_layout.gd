extends RefCounted
## The self-running restaurants of package X1, built from the LIVE floor plan
## (tests/test_util.gd) so a new layout moves them instead of breaking them.
## Shared by tests/autodiner_test, tests/net_autodiner_test and the
## `autodiner` screenshot scenario. The worked layout is drawn in
## docs/dev/MACHINES.md ("A restaurant that runs itself").
##
## A line is written in a local frame around an item hatch in the wall
## between the kitchen and the dining room: `a` counts cells from the
## kitchen side of the hatch into the kitchen, `b` counts cells sideways.
## Facings are local too: IN (deeper into the kitchen), OUT (towards the
## dining room), L and R (sideways, +b and -b).
## Use: const AD := preload("res://tests/autodiner_layout.gd")

const TU := preload("res://tests/test_util.gd")

const IN := 0
const OUT := 1
const L := 2
const R := 3

## The Main Street burger line (and the sundae for the dessert round).
## [a, b, fixture id, facing, role]
const BURGER := [
	# Out through the hatch.
	[0, 0, &"conveyor", OUT, "out"],
	[1, 0, &"ticket_assembler", OUT, "ta"],
	# One feed belt into its back carries plates, buns, lettuce, tomato and
	# fudge. Each is let on by an order valve only while a ticket needs it
	# and the assembler will take it, so nothing waits at its door.
	[2, 0, &"conveyor", OUT, "feed1"],
	[3, 0, &"conveyor", OUT, "feed2"],
	[4, 0, &"conveyor", OUT, "feed3"],
	# Buns through a valve; a shelf of spare bun crates tops the hopper up
	# from the side.
	[5, 0, &"order_valve", OUT, "bun_valve"],
	[6, 0, &"hopper", OUT, "bun_hopper"],
	[6, 1, &"buffer_shelf", R, "bun_store"],
	# Cooked food never waits on a shared belt: patties go from two cold
	# hoppers through a valve onto the grill, and an arm puts each one
	# straight into the assembler's side once it is done.
	[1, -1, &"grabber", L, "patty_arm"],
	[1, -2, &"grill", L, "grill"],
	[2, -2, &"order_valve", OUT, "patty_valve"],
	[3, -2, &"cold_hopper", OUT, "beef_hopper"],
	[2, -3, &"cold_hopper", L, "beef_hopper2"],
	# Fudge for the sundae, through its own valve onto the first belt (two
	# kinds through one valve would wait behind each other).
	[2, -1, &"order_valve", L, "fudge_valve"],
	[3, -1, &"hopper", OUT, "fudge_hopper"],
	# Tomatoes and lettuce from the other side: hopper, valve, auto-chopper
	# onto the belt (a shelf of spare tomato crates behind).
	[3, 1, &"auto_chopper", R, "tomato_chopper"],
	[3, 2, &"order_valve", R, "tomato_valve"],
	[3, 3, &"hopper", R, "tomato_hopper"],
	[3, 4, &"buffer_shelf", R, "tomato_store"],
	[4, 1, &"auto_chopper", R, "lettuce_chopper"],
	[4, 2, &"order_valve", R, "lettuce_valve"],
	[4, 3, &"cold_hopper", R, "lettuce_hopper"],
	[5, 2, &"cold_hopper", OUT, "lettuce_hopper2"],
	# The scoop arm off the ice cream freezer into the assembler's other
	# side (ice cream melts: it never waits on a belt either); a cold hopper
	# of tubs keeps the freezer filled.
	[1, 1, &"scoop_arm", R, "scoop"],
	[1, 2, &"ice_cream_freezer", R, "freezer"],
	[1, 3, &"cold_hopper", R, "ice_cream_hopper"],
	# Plates: the dispenser onto the last feed belt (it hands one out only
	# when the assembler is ready for it), fed by the way back.
	[2, 1, &"plate_dispenser", R, "dispenser"],
	[2, 2, &"conveyor", R, "return_belt"],
	[2, 3, &"dishwasher", R, "washer"],
	[2, 4, &"dish_drop", R, "drop"],
]

## Crates loaded at the start of a service: role -> [supply, crates].
const BURGER_STOCK := {
	"bun_hopper": [&"supply_buns", 1],
	"bun_store": [&"supply_buns", 2],
	"tomato_store": [&"supply_tomatoes", 2],
	"beef_hopper": [&"supply_beef", 1],
	"beef_hopper2": [&"supply_beef", 1],
	"lettuce_hopper": [&"supply_lettuce", 1],
	"lettuce_hopper2": [&"supply_lettuce", 1],
	"tomato_hopper": [&"supply_tomatoes", 1],
	"fudge_hopper": [&"supply_fudge", 1],
	"ice_cream_hopper": [&"supply_ice_cream", 1],
}


# -----------------------------------------------------------------------------
# The frame
# -----------------------------------------------------------------------------

## World direction of a local facing.
static func dir_of(fr: Dictionary, facing: int) -> Vector2i:
	var f: Vector2i = fr["f"]
	var l: Vector2i = fr["l"]
	match facing:
		IN: return f
		OUT: return -f
		L: return l
	return -l


static func cell_of(fr: Dictionary, a: int, b: int) -> Vector2i:
	return (fr["k"] as Vector2i) + (fr["f"] as Vector2i) * a + (fr["l"] as Vector2i) * b


## Cells next to a doorway (either side) stay clear for people.
static func _door_cells(g: RestaurantGrid) -> Dictionary:
	var out := {}
	for r in g.rooms:
		for r2 in g.rooms:
			if r == r2:
				continue
			for p in TU.doorways(g, r["id"], r2["id"]):
				out[p[0]] = true
				out[p[1]] = true
	var fd := g.front_door
	out[Vector2i(fd.x, fd.y)] = true
	return out


## Can this fixture stand at `c` once what's there is cleared? Inside the
## room, not on a doorway, no wall in the way of its hand-overs is checked by
## the machines themselves (they say so).
static func _usable(g: RestaurantGrid, c: Vector2i, room: StringName, doors: Dictionary) -> bool:
	if doors.has(c) or String(g.room_at(c).get("id", "")) != String(room):
		return false
	var f := g.fixture_at(c)
	if f and (f.def.category in ["storage"] or KEEP.has(f.def_id)):
		return false
	return true


## Every frame `plan` fits in, best first: the kitchen-to-dining wall edges
## nearest the middle of the dining room's side, both sideways directions.
## `tube`: the kitchen and dining room don't touch (the station); the line
## ends at a pneumatic tube on the kitchen's edge facing the dining room, and
## the frame's "e" is where the other end stands in the dining room.
static func find_frames(w: GameWorld, plan: Array, kitchen := &"kitchen", dining := &"dining", belt_len := 6, tube := false) -> Array:
	var g := w.grid
	var doors := _door_cells(g)
	var dr := TU.room_rect(g, dining)
	var kr := TU.room_rect(g, kitchen)
	var mid := Vector2(dr.position) + Vector2(dr.size) * 0.5
	var pairs := []
	if not tube:
		for p in TU.wall_pairs(g, kitchen, dining):
			pairs.push_back({"k": p[0], "d": p[1], "f": (p[0] as Vector2i) - (p[1] as Vector2i)})
	else:
		# The kitchen edge facing the dining room, and the dining room's edge
		# facing the kitchen, row by row.
		var f := Vector2i(1, 0) if kr.position.x >= dr.end.x else Vector2i(-1, 0)
		var kx := kr.position.x if f.x > 0 else kr.end.x - 1
		var ex := dr.end.x - 1 if f.x > 0 else dr.position.x
		for z in range(maxi(kr.position.y, dr.position.y), mini(kr.end.y, dr.end.y)):
			pairs.push_back({"k": Vector2i(kx, z), "e": Vector2i(ex, z), "d": Vector2i(ex, z) - f, "f": f})
	var out := []
	for p in pairs:
		var f: Vector2i = p["f"]
		var d: Vector2i = p["d"]
		for l in [Vector2i(-f.y, f.x), Vector2i(f.y, -f.x)]:
			var fr: Dictionary = p.duplicate()
			fr["l"] = l
			var ok := true
			for e in plan:
				if not _usable(g, cell_of(fr, e[0], e[1]), kitchen, doors):
					ok = false
					break
			if tube and ok and (doors.has(fr["e"]) or String(g.room_at(fr["e"]).get("id", "")) != String(dining)):
				ok = false
			# The dining belt runs straight out from the hatch (or tube).
			for i in belt_len:
				var c := d - f * i
				if not ok or doors.has(c) or String(g.room_at(c).get("id", "")) != String(dining) or (i > 0 and g.wall_between(c + f, c)):
					ok = false
			if ok:
				fr["score"] = (Vector2(d) - mid).length() + (0.01 if l.x + l.y < 0 else 0.0)
				out.push_back(fr)
	out.sort_custom(func(x, y): return x["score"] < y["score"])
	return out


# -----------------------------------------------------------------------------
# Building
# -----------------------------------------------------------------------------

static func place(w: GameWorld, id: StringName, c: Vector2i, rot: int) -> Fixture:
	var old := w.grid.fixture_at(c)
	if old:
		for s in old.slots:
			if s.item:
				w.despawn(s.item)
		w.despawn(old)
	return w.spawn_fixture(id, c, rot)


## Unlocks every plan (tests don't depend on prices or gates).
static func unlock_all(w: GameWorld) -> void:
	for b in Content.blueprints.values():
		if not w.build.blueprints.has((b as BlueprintDef).id):
			w.build.blueprints.push_back((b as BlueprintDef).id)


## Grows the kitchen as far as the place allows (money, days and stars
## provided). Returns how many steps were built.
static func grow(w: GameWorld) -> int:
	var n := 0
	w.economy.money += 50000.0
	w.day.day = maxi(w.day.day, 30)
	w.economy.change_reputation(5.0 - w.economy.reputation)
	for k in 4:
		for e in w.build.available_expansions():
			if w.build.buy_expansion(e.id):
				n += 1
	return n


## Fixtures a cleared kitchen keeps: safety, cleaning and storage.
const KEEP := [&"extinguisher_station", &"mop_station", &"fridge", &"shelf", &"cold_shelf"]


## Takes every station, counter and rack out of a room (what was on them
## goes too): an automated kitchen starts from a bare floor.
static func clear_room(w: GameWorld, room: StringName) -> void:
	var ri := w.grid.room_by_id(room)
	for f in w.grid.all_fixtures():
		if f.lifted or w.grid.room_index(f.cell) != ri or KEEP.has(f.def_id):
			continue
		for s in f.slots:
			if s.item:
				w.despawn(s.item)
		w.despawn(f)


## Builds `plan` in frame `fr`: {role: Fixture}. Machines are spawned after
## the cells are cleared, so nothing is lost: anything standing there goes.
static func build_plan(w: GameWorld, fr: Dictionary, plan: Array) -> Dictionary:
	var out := {}
	for e in plan:
		var c := cell_of(fr, e[0], e[1])
		out[e[4]] = place(w, e[2], c, GameConst.rot_from_dir(dir_of(fr, e[3])))
	return out


## The dining side: an item hatch (or the far end of the tube), a dining
## belt of `n` cells straight out from it, and single tables with order pads
## on both sides of the belt, every third cell, each touching the belt
## (guests reach across their own table). {"belts": [...], "tables": [...]}.
static func build_dining(w: GameWorld, fr: Dictionary, n: int, pads := true) -> Dictionary:
	var g := w.grid
	var k: Vector2i = fr["k"]
	var d: Vector2i = fr["d"]
	var f: Vector2i = fr["f"]
	var l: Vector2i = fr["l"]
	if not fr.has("e") and not g.has_hatch(k, d):
		g.set_hatch(k, d, true)
		w.replicator.publish(&"layout", g.save_layout())
	var room := String(g.room_at(d).get("id", ""))
	# The old tables go; the register, signs and decor stay where they are.
	for t in g.all_fixtures():
		if t.get_component("SeatingTable") and String(g.room_at(t.cell).get("id", "")) == room:
			w.despawn(t)
	var doors := _door_cells(g)
	var belts := []
	var rot := GameConst.rot_from_dir(-f)
	for i in n:
		belts.push_back(place(w, &"dining_belt", d - f * i, rot))
	var tables := []
	var i := 1
	while i < n:
		for side in [l, -l]:
			var tc: Vector2i = d - f * i + side
			var ok := String(g.room_at(tc).get("id", "")) == room and not doors.has(tc)
			for c in [tc + side, tc + f, tc - f]:
				if doors.has(c):
					ok = false
			var there := g.fixture_at(tc)
			if there and there.def.blocks_movement:
				ok = false
			if ok:
				tables.push_back(place(w, &"table", tc, 0))
		i += 3
	# Every chair must be one guests can walk to (not boxed in by the belt
	# and a plant pot).
	var reach := Serving.guest_reach(w, Vector2i(-99999, -99999))
	for t in tables.duplicate():
		var st := t.get_component("SeatingTable") as SeatingTable
		for side in st.seated_sides():
			if not reach.has(st.chair_cell(side)):
				tables.erase(t)
				w.despawn(t)
				break
	w.customers.mark_tables_dirty()
	w.customers._rebuild_clusters()
	for t in tables:
		(t.get_component("SeatingTable") as SeatingTable).set_pad(pads)
	return {"belts": belts, "tables": tables}


## Puts stock in the hoppers: {role: [supply, crates]}. One crate goes in
## each hopper; a buffer shelf or larder can hold several.
static func stock(w: GameWorld, parts: Dictionary, what: Dictionary) -> void:
	for role in what:
		var f: Fixture = parts.get(role)
		if f == null:
			continue
		var e: Array = what[role]
		var sd := Content.supply(e[0])
		for k in int(e[1]):
			var s: ItemSlot = f.slots[k]
			if s.item:
				w.despawn(s.item)
			w.spawn_crate(e[0], sd.quantity, {"slot": [f.net_id, k]})


## Builds a whole self-running restaurant: `plan` in the kitchen (in the
## first frame where people can still walk it), `stock` in its hoppers, and
## the dining room. opts: "kitchen", "dining", "belt_len", "tube" (kitchen
## and dining room apart: link them with a pneumatic tube), "dishes" {role:
## count} for dispensers, "filters" {role: kind key}.
## {"frame", "parts", "belts", "tables"} or {} if it fits nowhere.
static func build_line(w: GameWorld, plan: Array, what: Dictionary, opts := {}) -> Dictionary:
	var kitchen: StringName = opts.get("kitchen", &"kitchen")
	var dining: StringName = opts.get("dining", &"dining")
	var belt_len: int = opts.get("belt_len", 8)
	var tube: bool = opts.get("tube", false)
	unlock_all(w)
	clear_room(w, kitchen)
	var fr := {}
	var parts := {}
	for cand in find_frames(w, plan, kitchen, dining, belt_len, tube):
		parts = build_plan(w, cand, plan)
		var wp := walk_problems(w, parts)
		if wp.is_empty():
			fr = cand
			break
		if opts.get("verbose", false):
			print("    no good: frame at %s (sideways %s): %s" % [cand["k"], cand["l"], wp])
		for role in parts:
			w.despawn(parts[role])
		parts = {}
	if fr.is_empty():
		return {}
	stock(w, parts, what)
	var dishes: Dictionary = opts.get("dishes", {})
	for role in dishes:
		(parts[role].get_component("DishDispenser") as DishDispenser).count = int(dishes[role])
	var filters: Dictionary = opts.get("filters", {})
	for role in filters:
		for c in (parts[role] as Fixture).components:
			if c is Machine:
				(c as Machine).set_filter(filters[role])
	if tube:
		parts["tube_dining"] = place(w, &"pneumatic_tube", fr["e"], GameConst.rot_from_dir(-(fr["f"] as Vector2i)))
	var dn := build_dining(w, fr, belt_len)
	return {"frame": fr, "parts": parts, "belts": dn["belts"], "tables": dn["tables"]}


## The whole Main Street self-running diner.
static func build_diner(w: GameWorld, plates := 12, belt_len := 8) -> Dictionary:
	var built := build_line(w, BURGER, BURGER_STOCK, {"belt_len": belt_len, "dishes": {"dispenser": plates}})
	if not built.is_empty():
		built["tub"] = w.spawn_item(&"ice_cream_tub", {}, {"slot": [built["parts"]["freezer"].net_id, 1]})
	return built


## The burger line of tests/loop_test (package A4): BURGER without the
## dessert parts and the shelves of spare crates, because the Stocker now
## keeps every hopper topped up from the dock and the storeroom.
## Tomatoes go in a cold hopper: a crate that waits overnight in a warm one
## goes off on the second day.
static func loop_plan() -> Array:
	var drop := ["bun_store", "tomato_store", "fudge_valve", "fudge_hopper", "scoop", "freezer", "ice_cream_hopper"]
	var out := []
	for e in BURGER:
		if drop.has(e[4]):
			continue
		if e[4] == "tomato_hopper":
			e = [e[0], e[1], &"cold_hopper", e[3], e[4]]
		out.push_back(e)
	return out


## What each hopper of a line is set to hold (the player's USE with a crate):
## {role: item id}.
const LOOP_HOLDS := {
	"bun_hopper": &"bun", "beef_hopper": &"patty", "beef_hopper2": &"patty",
	"tomato_hopper": &"tomato", "lettuce_hopper": &"lettuce", "lettuce_hopper2": &"lettuce",
}


static func set_holds(parts: Dictionary, holds: Dictionary) -> void:
	for role in holds:
		var f: Fixture = parts.get(role)
		if f == null:
			continue
		for c in f.components:
			if c is Hopper:
				(c as Hopper).set_holds(holds[role])


# -----------------------------------------------------------------------------
# Lines of other shapes (package A4, "puzzle depth"): small rigs on a bare
# kitchen floor, [x, z, fixture id, facing, role], facing "S" (+z), "E" (+x),
# "N", "W". Drawn in docs/dev/MACHINES.md ("Other shapes").
# -----------------------------------------------------------------------------

## Pizza Parlor: a ticket assembler builds the pizza raw (dough, sauce and
## cheese each through its own valve), a splitter shares the raw pizzas
## between two ovens, an arm out of each, and the two belts merge.
const PIZZA_RIG := [
	[2, 0, &"hopper", "S", "dough_hopper"],
	[2, 1, &"order_valve", "S", "dough_valve"],
	[2, 2, &"conveyor", "S", "feed"],
	[1, 2, &"plate_dispenser", "E", "dispenser"],
	[2, 3, &"ticket_assembler", "S", "ta"],
	[0, 3, &"hopper", "E", "sauce_hopper"],
	[1, 3, &"order_valve", "E", "sauce_valve"],
	[4, 3, &"cold_hopper", "W", "cheese_hopper"],
	[3, 3, &"order_valve", "W", "cheese_valve"],
	[2, 4, &"conveyor", "S", "out1"],
	[2, 5, &"splitter", "S", "split"],
	[1, 5, &"oven", "S", "oven_a"],
	[3, 5, &"oven", "S", "oven_b"],
	[1, 6, &"grabber", "S", "arm_a"],
	[3, 6, &"grabber", "S", "arm_b"],
	[1, 7, &"conveyor", "E", "merge_a"],
	[3, 7, &"conveyor", "W", "merge_b"],
	[2, 7, &"conveyor", "S", "merge"],
	[2, 8, &"heated_pass", "S", "end"],
]
const PIZZA_STOCK := {"dough_hopper": &"supply_dough", "sauce_hopper": &"supply_sauce", "cheese_hopper": &"supply_cheese"}

## Coffee Shop: one coffee machine pours both drinks. Cups come from a
## dispenser into a ticket assembler (milk from a cold hopper for a latte,
## nothing for a coffee), which hands the cup on to the machine in front.
const CAFE_RIG := [
	[0, 1, &"cup_dispenser", "E", "cups"],
	[1, 1, &"ticket_assembler", "E", "ta"],
	[1, 0, &"cold_hopper", "S", "milk_hopper"],
	[2, 1, &"coffee_machine", "S", "coffee_machine"],
	[2, 0, &"hopper", "S", "beans_hopper"],
	[3, 1, &"grabber", "E", "arm"],
	[4, 1, &"conveyor", "E", "out"],
	[5, 1, &"heated_pass", "S", "end"],
]
const CAFE_RIG_STOCK := {"milk_hopper": &"supply_milk", "beans_hopper": &"supply_coffee"}

## Bar & Grill: wings from the fryer and dip through a valve into a ticket
## assembler; beer from the tap, a cup let through only for a beer ticket;
## both branches merge onto one belt out.
const BAR_RIG := [
	[0, 0, &"cold_hopper", "S", "wings_hopper"],
	[0, 1, &"order_valve", "S", "wings_valve"],
	[0, 2, &"fryer", "S", "fryer"],
	[1, 2, &"grabber", "E", "wings_arm"],
	[2, 1, &"plate_dispenser", "S", "dispenser"],
	[2, 2, &"ticket_assembler", "S", "ta"],
	[3, 2, &"order_valve", "W", "dip_valve"],
	[4, 2, &"hopper", "W", "dip_hopper"],
	[2, 3, &"conveyor", "S", "out"],
	[2, 4, &"conveyor", "S", "out2"],
	[2, 5, &"heated_pass", "S", "end"],
	[4, 4, &"beer_tap", "S", "beer_tap"],
	[5, 4, &"hopper", "W", "keg_hopper"],
	[4, 5, &"order_valve", "N", "cup_valve"],
	[4, 6, &"cup_dispenser", "N", "cups"],
	[3, 4, &"grabber", "W", "beer_arm"],
]
const BAR_RIG_STOCK := {"wings_hopper": &"supply_wings", "dip_hopper": &"supply_dip", "keg_hopper": &"supply_kegs"}

## Gap: a strained drink. Lemons and sugar from two hoppers straight into the
## cocktail shaker, a cup dispenser on its third side (it hands a cup over
## only while the drink is ready), an arm out of the fourth.
const LEMONADE_RIG := [
	[0, 1, &"hopper", "E", "lemon_hopper"],
	[1, 0, &"hopper", "S", "sugar_hopper"],
	[1, 1, &"cocktail_shaker", "S", "shaker"],
	[1, 2, &"cup_dispenser", "N", "cups"],
	[2, 1, &"grabber", "E", "arm"],
	[3, 1, &"heated_pass", "S", "end"],
]
const LEMONADE_STOCK := {"lemon_hopper": &"supply_lemons", "sugar_hopper": &"supply_sugar"}

## Gap: fried ice cream. The scoop arm hands a loose vanilla scoop to the
## batter station (only for an open ticket), an arm takes the coated scoop
## to the fryer, another into a ticket assembler (fudge through a valve).
const FRIED_RIG := [
	[0, 0, &"cold_hopper", "S", "tub_hopper"],
	[0, 1, &"ice_cream_freezer", "S", "freezer"],
	[1, 1, &"scoop_arm", "E", "scoop"],
	[2, 1, &"batter_station", "S", "board"],
	[3, 1, &"grabber", "E", "board_arm"],
	[4, 1, &"fryer", "S", "fryer"],
	[4, 2, &"grabber", "S", "fry_arm"],
	[4, 3, &"ticket_assembler", "W", "ta"],
	[5, 3, &"plate_dispenser", "W", "dispenser"],
	[4, 4, &"order_valve", "N", "fudge_valve"],
	[4, 5, &"hopper", "N", "fudge_hopper"],
	[3, 3, &"conveyor", "W", "out"],
	[2, 3, &"heated_pass", "S", "end"],
]
const FRIED_STOCK := {"tub_hopper": &"supply_vanilla", "fudge_hopper": &"supply_fudge"}


static func rig_size(rig: Array) -> Vector2i:
	var mx := 0
	var mz := 0
	for e in rig:
		mx = maxi(mx, int(e[0]))
		mz = maxi(mz, int(e[1]))
	return Vector2i(mx + 1, mz + 1)


## Builds a rig with its top-left corner at `o`: {role: Fixture}.
static func build_rig(w: GameWorld, o: Vector2i, rig: Array) -> Dictionary:
	var rots := {"S": 0, "E": 1, "N": 2, "W": 3}
	var out := {}
	for e in rig:
		out[e[4]] = place(w, e[2], o + Vector2i(int(e[0]), int(e[1])), rots[e[3]])
	return out


## One full crate in each hopper named in `what` {role: supply}.
static func stock_rig(w: GameWorld, parts: Dictionary, what: Dictionary) -> void:
	for role in what:
		var f: Fixture = parts.get(role)
		if f == null:
			continue
		var sd := Content.supply(what[role])
		w.spawn_crate(what[role], sd.quantity, {"slot": [f.net_id, 0]})


## The cheapest set of plans that allows these fixtures: each part's plan and
## every plan it needs first. {"plans": [ids], "price": total}.
static func plans_for(ids: Array) -> Dictionary:
	var need := {}
	var stack := []
	for id in ids:
		var fd := Content.fixture(StringName(id))
		if fd and fd.blueprint != &"":
			stack.push_back(fd.blueprint)
	while not stack.is_empty():
		var b: StringName = stack.pop_back()
		if need.has(b):
			continue
		var bd: BlueprintDef = Content.blueprints.get(b)
		if bd == null:
			continue
		need[b] = bd
		for r in bd.requires:
			stack.push_back(r)
	var price := 0.0
	var names := []
	for b in need:
		price += (need[b] as BlueprintDef).price
		names.push_back(String(b))
	names.sort()
	return {"plans": names, "price": price}


## The Dining Car Express coffee shop: coffee and croissants (with or
## without jam). The galley is narrow, so the line out to the hatch crosses
## the aisle on an overhead rail and the croissants wait, chilled, three
## crates to a cell, in an ice-box larder.
const CAFE := [
	[0, 0, &"overhead_rail", OUT, "out"],
	[1, 0, &"conveyor", OUT, "out2"],
	[2, 0, &"ticket_assembler", OUT, "ta"],
	# Croissants: larder, valve, oven, an arm into the assembler's back.
	[3, 0, &"grabber", OUT, "croissant_arm"],
	[4, 0, &"oven", OUT, "oven"],
	[5, 0, &"order_valve", OUT, "croissant_valve"],
	[6, 0, &"larder_hopper", OUT, "croissant_larder"],
	# Jam (an extra) through its own valve into one side, plates the other.
	[2, -1, &"order_valve", L, "jam_valve"],
	[2, -2, &"hopper", L, "jam_hopper"],
	[2, 1, &"plate_dispenser", R, "dispenser"],
	# Coffee: the cup dispenser, a valve (a cup only for a coffee ticket), the
	# coffee machine filled with beans by a hopper, an arm onto the line out.
	[1, 1, &"grabber", R, "coffee_arm"],
	[1, 2, &"coffee_machine", OUT, "coffee_machine"],
	[2, 2, &"order_valve", OUT, "cup_valve"],
	[3, 2, &"cup_dispenser", OUT, "cups"],
	[0, 2, &"hopper", IN, "beans_hopper"],
	# The way back: dish drop, dishwasher, a sorter sends cups on to the cup
	# dispenser and plates round to the plate dispenser.
	[7, 2, &"dish_drop", OUT, "drop"],
	[6, 2, &"dishwasher", OUT, "washer"],
	[5, 2, &"sorter", OUT, "sorter"],
	[4, 2, &"conveyor", OUT, "cup_return"],
	[5, 1, &"conveyor", OUT, "plate_return"],
	[4, 1, &"conveyor", OUT, "plate_return2"],
	[3, 1, &"conveyor", OUT, "plate_return3"],
]

const CAFE_STOCK := {
	"croissant_larder": [&"supply_croissants", 3],
	"jam_hopper": [&"supply_jam", 1],
	"beans_hopper": [&"supply_coffee", 1],
}


static func build_cafe(w: GameWorld) -> Dictionary:
	return build_line(w, CAFE, CAFE_STOCK, {"belt_len": 8, "dishes": {"dispenser": 10, "cups": 10}, "filters": {"sorter": "mug"}})


## The Orbital Galley bar: beer and wings. The galley and the lounge don't
## touch, so pneumatic tubes carry every dish across the station: one for
## the food, one (another band) for the beer, both landing on the dining
## belt. A tractor pad by the dish drop gathers anything a gravity hiccup
## scatters across the kitchen floor. (Dip is crossed off the menu board:
## this line has no way to add it.)
const BAR := [
	[0, 0, &"pneumatic_tube", OUT, "tube"],
	[1, 0, &"conveyor", OUT, "out"],
	[2, 0, &"ticket_assembler", OUT, "ta"],
	# Plates straight into its back from the dispenser.
	[3, 0, &"plate_dispenser", OUT, "dispenser"],
	# Wings: two cold hoppers into a valve, the fryer, an arm into its side.
	[2, 1, &"grabber", R, "wings_arm"],
	[2, 2, &"fryer", OUT, "fryer"],
	[2, 3, &"order_valve", R, "wings_valve"],
	[1, 3, &"cold_hopper", IN, "wings_hopper"],
	[2, 4, &"cold_hopper", R, "wings_hopper3"],
	# The way back: dish drop, dishwasher, a sorter sends plates straight on
	# to the plate dispenser and cups off to the cup dispenser.
	[6, 1, &"dish_drop", R, "drop"],
	[6, 2, &"tractor_pad", R, "pad"],
	[6, 0, &"dishwasher", OUT, "washer"],
	[5, 0, &"sorter", OUT, "sorter"],
	[4, 0, &"conveyor", OUT, "plate_return"],
	[5, 1, &"conveyor", L, "cup_return"],
	# Beer: the cup dispenser, a valve (a cup only for a beer ticket), the tap
	# filled with kegs by a hopper, an arm into the beer's own tube.
	[5, 2, &"cup_dispenser", L, "cups"],
	[5, 3, &"order_valve", L, "cup_valve"],
	[5, 4, &"beer_tap", OUT, "beer_tap"],
	[5, 5, &"hopper", R, "keg_hopper"],
	[4, 4, &"grabber", OUT, "beer_arm"],
	[3, 4, &"pneumatic_tube", OUT, "beer_tube"],
]

const BAR_STOCK := {
	"wings_hopper": [&"supply_wings", 1],
	"wings_hopper2": [&"supply_wings", 1],
	"keg_hopper": [&"supply_kegs", 1],
}


static func build_bar(w: GameWorld) -> Dictionary:
	w.orders.set_struck(&"dip", true)
	var built := build_line(w, BAR, BAR_STOCK, {"belt_len": 6, "tube": true, "dishes": {"dispenser": 10, "cups": 10}, "filters": {"sorter": "plate"}})
	if built.is_empty():
		return built
	# The beer's tube lands beside the head of the dining belt.
	var fr: Dictionary = built["frame"]
	var parts: Dictionary = built["parts"]
	var c: Vector2i = (fr["d"] as Vector2i) + (fr["l"] as Vector2i)
	parts["beer_tube_dining"] = place(w, &"pneumatic_tube", c, GameConst.rot_from_dir(-(fr["l"] as Vector2i)))
	for role in ["beer_tube", "beer_tube_dining"]:
		(parts[role].get_component("LinkedPort") as LinkedPort).set_channel(1)
	w.customers.mark_tables_dirty()
	return built


## Problems people would have walking this kitchen: [] when staff from the
## loading dock can reach the dining room and every part's own spot (the
## dish drop, each hopper for a fresh crate).
static func walk_problems(w: GameWorld, parts: Dictionary) -> Array:
	var g := w.grid
	var out := []
	var from := g.street_point("staff_spawn", Vector2i(20, 4))
	var dr := TU.room_rect(g, &"dining")
	var din := Vector2i(-99999, 0)
	for x in range(dr.position.x, dr.end.x):
		for z in range(dr.position.y, dr.end.y):
			var c := Vector2i(x, z)
			if din.x == -99999 and g.walkable(c) and g.nav.reachable(from, c):
				din = c
	if din.x == -99999:
		out.push_back("staff can't reach the dining room")
	for role in parts:
		var f: Fixture = parts[role]
		if not (role == "drop" or String(role).contains("_hopper") or String(role).ends_with("_store")):
			continue
		var ok := _reachable(g, f, from)
		# A hopper topped up by a shelf of crates is stocked through the shelf.
		for d in TU.SIDES:
			var sh := g.fixture_at(f.cell + d)
			if sh and sh.def_id == &"buffer_shelf" and sh.front_cell() == f.cell and _reachable(g, sh, from):
				ok = true
		if not ok:
			out.push_back("nobody can get to the %s" % role)
	return out


static func _reachable(g: RestaurantGrid, f: Fixture, from: Vector2i) -> bool:
	for d in TU.SIDES:
		var c: Vector2i = f.cell + d
		if g.walkable(c) and not g.wall_between(f.cell, c) and g.nav.reachable(from, c):
			return true
	return false


## The kitchen and dining room the line stands in, one cell bigger all round.
static func picture_rect(w: GameWorld, built: Dictionary, kitchen := &"kitchen", dining := &"dining") -> Rect2i:
	var r := TU.room_rect(w.grid, kitchen).merge(TU.room_rect(w.grid, dining))
	return r.grow(1)


## A picture of the floor around the line for the logs: one character a cell.
static func ascii(w: GameWorld, rect: Rect2i) -> String:
	var sym := {&"conveyor": "=", &"dining_belt": "~", &"ticket_assembler": "T", &"assembler": "A", &"order_valve": "v",
		&"hopper": "H", &"cold_hopper": "C", &"grabber": "a", &"grill": "G", &"auto_chopper": "K", &"plate_dispenser": "P",
		&"dishwasher": "W", &"dish_drop": "D", &"table": "t", &"scoop_arm": "s", &"ice_cream_freezer": "F",
		&"heated_pass": "h", &"buffer_shelf": "b"}
	var lines := []
	for z in range(rect.position.y, rect.end.y):
		var row := ""
		for x in range(rect.position.x, rect.end.x):
			var c := Vector2i(x, z)
			var f := w.grid.fixture_at(c)
			if not w.grid.is_building(c):
				row += " "
			elif f:
				row += sym.get(f.def_id, "#")
			elif not w.grid.walkable(c):
				row += "%"
			else:
				row += "."
		lines.push_back(row)
	return "\n".join(lines)
