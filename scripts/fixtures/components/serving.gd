class_name Serving
## Shared rules for the serving and returning parts (package A3, Machines
## III): who wants a finished dish, who may take one off a dining belt, and
## where machine parts may stand in a dining room. The rules are written
## down in docs/dev/MACHINES.md ("Serving and returning").
##
##   * A guest only ever takes the dish they ordered, exactly (the same extras)
##     and still eatable. Of everyone who can reach a dish, the one who has
##     waited longest for it gets it.
##   * Machine parts in the dining room block walking like furniture. A part
##     may not go where it would cut a table off from the front door.
##   * Guests' tables stay off limits to machines: no belt or arm puts
##     anything on a table or takes anything off one.

const SIDES: Array[Vector2i] = [Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0)]

## Build-mode ghost arrows for these parts (see MachineRegistry.ghost_arrows).
const GHOST := {&"dining_belt": "belt", &"dish_drop": "out", &"heated_pass": "arm1"}

static var _reach_key := ""
static var _reach_hit := ""


# -----------------------------------------------------------------------------
# Who wants a dish
# -----------------------------------------------------------------------------

## A finished dish a guest could be served: one clean dish with something in
## (or on) it.
static func is_finished(it: Item) -> bool:
	var d := it as DishItem
	return d != null and d.is_single() and not d.dirty and not d.contents.is_empty()


## Every seated guest still waiting for something this dish satisfies:
## [{"m": Customer, "g": CustomerGroup, "o": order, "at": when ordered,
## "exact": same extras}], longest-waiting first. `exact_only` leaves out
## orders with different extras; ruined food (quality 0) is wanted by nobody.
static func wanters(w: GameWorld, dish: DishItem, exact_only := false) -> Array:
	var out := []
	if w == null or w.customers == null or not is_finished(dish):
		return out
	if RecipeManager.dish_quality(dish) <= 0.0:
		return out
	for g in w.customers.groups:
		if not g.state_waiting_food():
			continue
		for m in g.members:
			if not is_instance_valid(m) or m.seat_table == null:
				continue
			for o in m.orders:
				if o.get("served", false):
					continue
				var r := Content.recipe(o["recipe"])
				if r == null or not RecipeManager.satisfies(r, dish):
					continue
				var exact := RecipeManager.is_exact(o, dish)
				if exact_only and not exact:
					continue
				out.push_back({"m": m, "g": g, "o": o, "at": float(o.get("at", 0.0)), "exact": exact})
	out.sort_custom(func(a, b): return a["at"] < b["at"] or (a["at"] == b["at"] and int(a["m"].net_id) < int(b["m"].net_id)))
	return out


## The guest a waiter (or the pass) should bring this dish to: the
## longest-waiting exact order, else the longest-waiting one it satisfies.
## {} if nobody wants it.
static func best_wanter(w: GameWorld, dish: DishItem) -> Dictionary:
	var all := wanters(w, dish)
	for e in all:
		if e["exact"]:
			return e
	return all[0] if not all.is_empty() else {}


## Is anyone at all waiting for this kind of dish? (Status lines.)
static func anyone_wants(w: GameWorld, dish: DishItem) -> bool:
	return not wanters(w, dish, true).is_empty()


## Cells a seated guest can reach a dining belt from: their chair and their
## table.
static func reach_cells(m: Customer) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	if m == null or m.seat_table == null or m.seat_side < 0:
		return out
	out.push_back(m.seat_table.cell + SIDES[m.seat_side])
	out.push_back(m.seat_table.cell)
	return out


## Can guest `m` take something off the belt standing on `belt_cell`? Their
## chair or their table must touch the belt cell, with no wall between.
static func can_reach(w: GameWorld, m: Customer, belt_cell: Vector2i) -> bool:
	if not m.seated:
		return false
	for c in reach_cells(m):
		if absi(c.x - belt_cell.x) + absi(c.y - belt_cell.y) == 1 and not w.grid.wall_between(c, belt_cell):
			return true
	return false


## Would `f` take a stack of `n` dirty dishes from `from` right now? Asked
## before a stack is made, so nothing is made just to be refused.
static func takes_dirty(f: Fixture, n: int, from: Vector2i) -> bool:
	if f == null or not f.is_working() or f.lifted:
		return false
	var dw := f.get_component("Dishwasher") as Dishwasher
	if dw:
		return dw.can_take(n)
	var sk := f.get_component("Sink") as Sink
	if sk:
		return sk.dirty_total() + n <= sk.capacity
	var dd := f.get_component("DishDrop") as DishDrop
	if dd:
		return dd.has_room(from) and dd.total() + n <= dd.capacity
	return Automation.has_room(f, from)


# -----------------------------------------------------------------------------
# Players nearby (staff yield to them)
# -----------------------------------------------------------------------------

## True if a player is closer to `target` than the worker and is heading
## there (walking toward it, standing at it, or has it highlighted). Staff
## never race a player for the same dish or table.
static func player_ahead(w: GameWorld, worker: Node3D, target: Node3D) -> bool:
	if w == null or target == null or not is_instance_valid(target):
		return false
	var tp := target.global_position
	tp.y = 0.0
	var wp := worker.global_position
	wp.y = 0.0
	var dw := wp.distance_to(tp)
	for p in w.players():
		var pc := p as PlayerCharacter
		if pc == null or pc.carried_fixture:
			continue
		var pp := pc.global_position
		pp.y = 0.0
		var dp := pp.distance_to(tp)
		if dp >= dw:
			continue
		if dp < 1.4:
			return true
		if w.interaction and w.interaction.target_of(pc) == target:
			return true
		var v := Vector3(pc.velocity.x, 0, pc.velocity.z)
		if v.length() > 0.5 and v.normalized().dot((tp - pp).normalized()) > 0.6:
			return true
	return false


# -----------------------------------------------------------------------------
# Machine parts in the dining room
# -----------------------------------------------------------------------------

## Why `def` can't stand at `c` ("" when it can, as far as guests are
## concerned): a machine part that blocks walking may not cut any table off
## from the front door. Called by BuildManager.can_place_at (and the ghost,
## every frame while carrying), so the answer is cached per layout.
static func placement_refusal(w: GameWorld, c: Vector2i, def: FixtureDef, ignore: Fixture = null) -> String:
	if w == null or w.grid == null or def == null or not def.blocks_movement or def.category != "automation":
		return ""
	if not w.grid.is_customer_area(c):
		return ""
	var ep := w.machines.epoch if w.machines else 0
	var key := "%d|%d|%s|%s|%d" % [w.get_instance_id(), ep, c, def.id, ignore.net_id if ignore else 0]
	if key == _reach_key:
		return _reach_hit
	_reach_key = key
	_reach_hit = _refusal(w, c)
	return _reach_hit


static func _refusal(w: GameWorld, c: Vector2i) -> String:
	var g := w.grid
	var fd := g.front_door
	var entry := Vector2i(fd.x, fd.y)
	if c == entry:
		return "Guests come in here: keep the door clear"
	var before := guest_reach(w, Vector2i(-99999, -99999))
	if not before.has(c):
		return ""   # nobody walks here anyway
	var after := guest_reach(w, c)
	# Tables pushed together seat one group (they share a number): the group
	# is cut off when none of their chairs can be reached any more.
	var was := {}
	var still := {}
	var names := {}
	for f in g.all_fixtures():
		var st := f.get_component("SeatingTable") as SeatingTable
		if st == null or f.lifted:
			continue
		var key = st.number if st.number > 0 else f
		names[key] = st.number
		for d in SIDES:
			var chair: Vector2i = f.cell + d
			if g.wall_between(f.cell, chair):
				continue
			if before.has(chair):
				was[key] = true
			if chair != c and after.has(chair):
				still[key] = true
	for key in was:
		if not still.has(key):
			return "That would cut the %s table off from the door" % SeatingTable.name_of(int(names[key])).to_lower()
	return ""


## Cells guests can walk to from the front door (inside the building),
## treating `blocked` as taken.
static func guest_reach(w: GameWorld, blocked: Vector2i) -> Dictionary:
	var g := w.grid
	var fd := g.front_door
	var start := Vector2i(fd.x, fd.y)
	var seen := {}
	if start == blocked or not _guest_ok(g, start):
		return seen
	seen[start] = true
	var stack: Array[Vector2i] = [start]
	while not stack.is_empty():
		var cur: Vector2i = stack.pop_back()
		for d in SIDES:
			var n: Vector2i = cur + d
			if seen.has(n) or n == blocked or not g.is_building(n) or g.wall_between(cur, n):
				continue
			if not _guest_ok(g, n):
				continue
			seen[n] = true
			stack.push_back(n)
	return seen


static func _guest_ok(g: RestaurantGrid, c: Vector2i) -> bool:
	return g.walkable(c) and not g.is_staff_only(c)
