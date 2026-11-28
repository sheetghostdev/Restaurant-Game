class_name StaffBrain
## Decision rules for each staff role. Each returns the next task:
## {target: Node, verb: Verb, label: String} or {} when there's nothing to do.


static func next_task(w: Worker) -> Dictionary:
	match w.role:
		&"dishwasher": return _dishwasher(w)
		&"busser": return _busser(w)
		&"server": return _server(w)
		&"stocker": return _stocker(w)
	return {}


static func access_cell(world: GameWorld, target: Node3D, from: Vector3) -> Vector2i:
	var g := world.grid
	if target is Fixture:
		var f := target as Fixture
		var best := Vector2i(-9999, -9999)
		var best_d := INF
		var cands: Array[Vector2i] = [f.front_cell()]
		for d in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
			cands.push_back(f.cell + d)
		var here := GameConst.world_to_cell(from)
		for c in cands:
			if not g.walkable(c) or g.wall_between(f.cell, c):
				continue
			# A side nobody can walk to (a chair boxed in by a belt and a
			# plant) is no good: the worker gave up and stood idle, trying
			# the same table again and again (hook: X1).
			if g.nav and c != here and not g.nav.reachable(here, c):
				continue
			var dd := GameConst.cell_center(c).distance_to(from) + (0.0 if c == f.front_cell() else 0.6)
			if dd < best_d:
				best_d = dd
				best = c
		return best
	return GameConst.world_to_cell(target.global_position)


static func _fixtures(w: Worker, comp: String) -> Array:
	var out := []
	for f in w.world.grid.all_fixtures():
		if f.get_component(comp) and not f.is_blocked():
			out.push_back(f)
	out.sort_custom(func(a, b): return a.global_position.distance_to(w.global_position) < b.global_position.distance_to(w.global_position))
	return out


## A task. `yields`: the worker gives it up if a player gets there first
## (Serving.player_ahead), checked while walking and on arrival.
static func _t(target: Node, verb: int, label: String, yields := false) -> Dictionary:
	var t := {"target": target, "verb": verb, "label": label}
	if yields:
		t["yield"] = true
	return t


## Another worker is already on its way to `target`.
static func _taken(w: Worker, target: Node) -> bool:
	for o in w.world.all_of_kind(&"staff"):
		if o != w and is_instance_valid(o) and (o as Worker).task.get("target") == target:
			return true
	return false


static func _put_away(w: Worker, held: Item) -> Dictionary:
	var d := held as DishItem
	if d and Serving.is_finished(d):
		return _return_dish(w, d)
	if d and d.dirty and w.role in [&"busser", &"server"]:
		# Clearing the dining room: the dish drop takes them on by belt.
		for f in _fixtures(w, "DishDrop"):
			var dd := f.get_component("DishDrop") as DishDrop
			if dd.total() + d.count() <= dd.capacity and f.is_working():
				return _t(f, GameConst.Verb.GRAB, "Dropping off dirty dishes")
	if d and not d.dirty and d.contents.is_empty():
		for f in _fixtures(w, "DishRack"):
			var r := f.get_component("DishRack") as DishRack
			if ((r.kind == "plate" and d.plates > 0) or (r.kind == "mug" and d.mugs > 0)) and r.count < r.capacity:
				return _t(f, GameConst.Verb.GRAB, "Putting dishes away")
	if d and d.dirty:
		for f in _fixtures(w, "Dishwasher"):
			var dw := f.get_component("Dishwasher") as Dishwasher
			if dw.state == Dishwasher.State.LOADING and dw.total() + d.count() <= dw.capacity and f.is_working():
				return _t(f, GameConst.Verb.GRAB, "Loading the dishwasher")
		for f in _fixtures(w, "Sink"):
			var s := f.get_component("Sink") as Sink
			if s.dirty_total() + d.count() <= s.capacity:
				return _t(f, GameConst.Verb.GRAB, "Dropping off dishes")
	# Can't put it anywhere sensible: set it down on a free counter.
	for f in w.world.grid.all_fixtures():
		if f.def_id == &"counter" and f.primary_slot() and f.primary_slot().item == null:
			return _t(f, GameConst.Verb.GRAB, "Setting it down")
	return {}


static func _dishwasher(w: Worker) -> Dictionary:
	var held := w.held()
	if held:
		return _put_away(w, held)
	for f in _fixtures(w, "Dishwasher"):
		var dw := f.get_component("Dishwasher") as Dishwasher
		var out := f.get_component("WasherOutput") as WasherOutput
		if dw.state == Dishwasher.State.DONE and not (out and out.has_line()):
			return _t(f, GameConst.Verb.GRAB, "Unloading the dishwasher")
		if dw.state == Dishwasher.State.LOADING and dw.total() > 0 and f.is_working():
			# Start a half-full load if the racks are running low.
			var low := true
			for rf in _fixtures(w, "DishRack"):
				if (rf.get_component("DishRack") as DishRack).count > 3:
					low = false
			if low:
				return _t(f, GameConst.Verb.USE, "Starting the dishwasher")
	for f in _fixtures(w, "Sink"):
		var s := f.get_component("Sink") as Sink
		if s.dirty_total() > 0:
			return _t(f, GameConst.Verb.USE, "Washing dishes")
		if s.clean_total() > 0:
			return _t(f, GameConst.Verb.GRAB, "Collecting clean dishes")
	return {}


static func _busser(w: Worker) -> Dictionary:
	var held := w.held()
	if held:
		if held is DishItem and (held as DishItem).dirty and held.count() < 6:
			var more := _dirty_table(w, held as DishItem)
			if not more.is_empty():
				return more
		return _put_away(w, held)
	var t := _dirty_table(w, null)
	if not t.is_empty():
		return t
	for f in _fixtures(w, "SeatingTable"):
		var st := f.get_component("SeatingTable") as SeatingTable
		var g := st.group()
		if st.messy and (g == null or g.is_leaving()):
			return _t(f, GameConst.Verb.USE, "Wiping a table")
	return {}


static func _dirty_table(w: Worker, pile: DishItem) -> Dictionary:
	for f in _fixtures(w, "SeatingTable"):
		var st := f.get_component("SeatingTable") as SeatingTable
		if st.can_clear_into(pile):
			return _t(f, GameConst.Verb.GRAB, "Clearing a table")
	return {}


## The Waiter: takes orders, carries finished dishes from the pass to the
## tables that ordered them (the longest-waiting guest first), and buses
## tables in between. Never races a player: a table or pass a player is
## closer to and heading for is left to them.
static func _server(w: Worker) -> Dictionary:
	var held := w.held()
	if held and Serving.is_finished(held):
		return _deliver(w, held as DishItem)
	if held:
		return _busser(w)
	for f in _fixtures(w, "SeatingTable"):
		var st := f.get_component("SeatingTable") as SeatingTable
		var g := st.group()
		if g and g.can_take_order() and not _taken(w, f) and not Serving.player_ahead(w.world, w, f):
			return _t(f, GameConst.Verb.USE, "Taking an order", true)
	var pick := _pass_pickup(w)
	if not pick.is_empty():
		return pick
	# A dish stuck on a dining belt that nobody along it wants (and with
	# nowhere to park): take it off so the line moves again.
	for f in _fixtures(w, "DiningBelt"):
		if (f.get_component("DiningBelt") as DiningBelt).is_stale() and not _taken(w, f) and not Serving.player_ahead(w.world, w, f):
			return _t(f, GameConst.Verb.GRAB, "Clearing the dining belt", true)
	return _busser(w)


## Where the dish in the waiter's hands goes: the table of the guest who has
## waited longest for it (exact orders first). {} while a player is already
## on the way there with it; back to the pass if nobody wants it any more.
static func _deliver(w: Worker, dish: DishItem) -> Dictionary:
	var all := Serving.wanters(w.world, dish)
	var exact := all.filter(func(e): return e["exact"])
	var rest := all.filter(func(e): return not e["exact"])
	for e in exact + rest:
		var t: Fixture = (e["m"] as Customer).seat_table
		if t and not Serving.player_ahead(w.world, w, t):
			return _t(t, GameConst.Verb.GRAB, "Serving %s" % dish.display_name().to_lower(), true)
	if not all.is_empty():
		return {"label": "Letting you serve that", "wait": 1.0}
	return _return_dish(w, dish)


## A finished dish nobody wants (served by someone else meanwhile): back on
## a pass, or down on a free counter. Never in the bin: that's a person's call.
static func _return_dish(w: Worker, dish: DishItem) -> Dictionary:
	for f in _fixtures(w, "HeatedPass"):
		if (f.get_component("HeatedPass") as HeatedPass).has_room(Automation.NO_CELL):
			return _t(f, GameConst.Verb.GRAB, "Putting it back on the pass")
	for f in w.world.grid.fixtures_of(&"pass_counter"):
		if not f.lifted and f.primary_slot() and f.primary_slot().item == null:
			return _t(f, GameConst.Verb.GRAB, "Putting it back on the pass")
	for f in w.world.grid.all_fixtures():
		if f.def_id == &"counter" and f.primary_slot() and f.primary_slot().item == null:
			return _t(f, GameConst.Verb.GRAB, "Setting it down")
	return {}


## The pass (heated pass or pass counter) holding the dish for the guest who
## has waited longest.
static func _pass_pickup(w: Worker) -> Dictionary:
	var best: Fixture = null
	var best_at := INF
	for f in w.world.grid.all_fixtures():
		if f.lifted or f.is_blocked():
			continue
		var dishes := []
		if f.get_component("HeatedPass"):
			for s in f.slots:
				if s.item:
					dishes.push_back(s.item)
		elif f.def_id == &"pass_counter" and f.primary_slot() and f.primary_slot().item:
			dishes.push_back(f.primary_slot().item)
		for d in dishes:
			if not Serving.is_finished(d):
				continue
			var e := Serving.best_wanter(w.world, d as DishItem)
			if not e.is_empty() and float(e["at"]) < best_at:
				best_at = float(e["at"])
				best = f
	if best == null or Serving.player_ahead(w.world, w, best):
		return {}
	return _t(best, GameConst.Verb.GRAB, "Picking up an order", true)


## The Stocker: carries deliveries from the dock onto shelves (cold food into
## fridges first) and keeps machine feed points (hoppers, cold hoppers, the
## ice-box larder) topped up with the food each one is set to hold, from the
## dock or from storage. Package A4. The rules, in order:
##   1. A hopper running low (amber) or empty (red) whose food is on today's
##      menu gets a crate: from the dock if one is there, else from shelves
##      and fridges, part-used crates first.
##   2. Storage keeps a reserve for people cooking by hand: one good crate of
##      each food stays on the shelves and in the fridges (a delivery of a
##      food storage has none of goes there first). The Stocker takes that
##      last crate only when the line would stop without it (the hoppers of
##      that food are down to their last unit) and nobody is cooking with it by
##      hand (no player holds it, no station without a machine feeding it has
##      it on). So: order one crate a day more than the machines use.
##   3. Cold food only goes into a cold hopper (or larder) and back into cold
##      storage; nothing spoiled is fed to a machine.
##   4. It only carries food today's menu or a machine wants.
##   5. When nothing else needs doing it takes the empty crates stacked under
##      hoppers back to the dock for the driver.
## Anything a player is closer to and heading for is left to them.
static func _stocker(w: Worker) -> Dictionary:
	var held := w.held()
	var world := w.world
	if held:
		var cr := held as CrateItem
		if cr and cr.count > 0 and not cr.spoiled:
			var feed := _feed_for(w, cr, true)
			if feed and not (_from_dock(w) and _needs_reserve(w, cr)):
				return _t(feed, GameConst.Verb.GRAB, "Filling the %s" % feed.display_name().to_lower())
		var dest: Fixture = _storage_for(w, cr) if cr else null
		if dest and cr.count > 0 and _needs_cold(cr.content_id) and not dest.primary_slot().is_cold():
			# Only a warm shelf left: a cold hopper with room is better.
			var cold := _feed_for(w, cr, false)
			if cold:
				return _t(cold, GameConst.Verb.GRAB, "Filling the %s" % cold.display_name().to_lower())
		if dest:
			return _t(dest, GameConst.Verb.GRAB, "Stocking shelves")
		if cr and cr.count > 0 and not cr.spoiled:
			# Storage is full: any hopper of this food with room will do.
			var any := _feed_for(w, cr, false)
			if any:
				return _t(any, GameConst.Verb.GRAB, "Filling the %s" % any.display_name().to_lower())
		# Empty, or storage filled up on the way: leave it on the dock rather
		# than holding it forever.
		return _drop_task(w, "Returning a crate to the dock")
	var from := GameConst.world_to_cell(w.global_position)
	# 1. A hopper running low: fetch a crate for it.
	var fetch := _fetch_for_hopper(w, from)
	if not fetch.is_empty():
		return fetch
	# 2. Nearest reachable delivered crate on the floor that has somewhere to go.
	var crates := []
	for it in world.items_root.get_children():
		if it is CrateItem and (it as CrateItem).count > 0 and (it as CrateItem).is_loose():
			crates.push_back(it)
	crates.sort_custom(func(a, b): return a.global_position.distance_to(w.global_position) < b.global_position.distance_to(w.global_position))
	for cr in crates:
		if not _wanted(w, cr):
			continue
		if _storage_for(w, cr) == null and _feed_for(w, cr, false) == null:
			continue
		if not world.grid.nav.reachable(from, GameConst.world_to_cell(cr.global_position)):
			continue
		return {"target": cr, "verb": GameConst.Verb.GRAB, "label": "Unloading the delivery"}
	# 3. Empty crates stacked under hoppers go back to the dock.
	for f in _feed_points(w):
		if _hopper_of(f).empties_waiting() > 0 and not _taken(w, f) and not Serving.player_ahead(world, w, f):
			return _t(f, GameConst.Verb.GRAB, "Clearing empty crates", true)
	return {}


## Hoppers and the larder: every machine feed point that holds a crate.
static func _feed_points(w: Worker) -> Array:
	var out := []
	for f in w.world.grid.all_fixtures():
		if not f.lifted and not f.is_blocked() and _hopper_of(f):
			out.push_back(f)
	out.sort_custom(func(a, b): return a.global_position.distance_to(w.global_position) < b.global_position.distance_to(w.global_position))
	return out


static func _hopper_of(f: Fixture) -> Hopper:
	for c in f.components:
		if c is Hopper:
			return c
	return null


## Raw food today's menu uses, less anything crossed off the menu board.
static func _menu_food(w: Worker) -> Array[StringName]:
	var out: Array[StringName] = []
	if w.world.format:
		for id in Content.menu_ingredients(w.world.format):
			if not w.world.orders.is_struck(id):
				out.push_back(id)
	return out


## Food that must be kept cold (its supply comes in a cold crate).
static func _needs_cold(id: StringName) -> bool:
	var sd := Content.supply_for_item(id)
	return sd != null and sd.needs_cold


## Today's menu (or a machine) wants this crate's food.
static func _wanted(w: Worker, cr: CrateItem) -> bool:
	if _menu_food(w).has(cr.content_id):
		return true
	for f in _feed_points(w):
		if _hopper_of(f).holds == cr.content_id:
			return true
	return false


## A feed point set to this crate's food that should get it: running low
## (`low_only`) or with room at all. Cold food only into a cold one.
static func _feed_for(w: Worker, cr: CrateItem, low_only: bool) -> Fixture:
	var cold := _needs_cold(cr.content_id)
	var menu := _menu_food(w)
	for f in _feed_points(w):
		var h := _hopper_of(f)
		if h.holds != cr.content_id or not menu.has(h.holds) or not f.is_working():
			continue
		if h.room() <= 0 or (low_only and not h.is_low()):
			continue
		var s: ItemSlot = f.slot(h.crate_slot)
		if cold and not (s and s.is_cold()):
			continue
		if _taken(w, f) or Serving.player_ahead(w.world, w, f):
			continue
		if access_cell(w.world, f, w.global_position) == Vector2i(-9999, -9999):
			continue
		return f
	return null


## The worker is standing in the loading area (it just picked this up there).
static func _from_dock(w: Worker) -> bool:
	var c := GameConst.world_to_cell(w.global_position)
	var rt := w.world.grid.room_type_at(c)
	return c in w.world.grid.delivery_zone or (rt != null and rt.id == &"loading")


## Storage fixtures holding a good crate of `id`.
static func _in_storage(w: Worker, id: StringName) -> Array:
	var out := []
	for f in w.world.grid.all_fixtures():
		if f.def.category != "storage" or f.lifted:
			continue
		var s: ItemSlot = f.primary_slot()
		var c := s.item as CrateItem if s else null
		if c and c.content_id == id and c.count > 0 and not c.spoiled:
			out.push_back(f)
	return out


## The reserve is missing: storage has no good crate of this food, and room
## for one (and the line can do without this crate).
static func _needs_reserve(w: Worker, cr: CrateItem) -> bool:
	return _in_storage(w, cr.content_id).is_empty() and _storage_for(w, cr) != null and not _may_take_reserve(w, cr.content_id)


## The reserve may go to the machines: the hoppers set to `id` have at most
## one unit left between them, and nobody is cooking with it by hand.
static func _may_take_reserve(w: Worker, id: StringName) -> bool:
	var left := 0
	var low := 0
	for f in _feed_points(w):
		var h := _hopper_of(f)
		if h.holds == id:
			left += h.stock_left()
			low = maxi(low, h.low_at())
	if low == 0 or left > 1:
		return false
	return not _cooked_by_hand(w, id)


## A player holds this food (or a crate or dish of it), or a station that no
## machine part feeds has it on: someone is cooking with it by hand.
static func _cooked_by_hand(w: Worker, id: StringName) -> bool:
	for pl in w.world.players():
		if _has_food((pl as Node).call("held"), id):
			return true
	for f in w.world.grid.all_fixtures():
		if f.lifted or Automation.machine_of(f) != null or f.def.category == "storage":
			continue
		if not (f.get_component("Cooker") or f.get_component("Processor") or f.get_component("MenuStation")):
			continue
		var used := false
		for s in f.slots:
			if _has_food(s.item, id):
				used = true
		if used and not _machine_fed(w, f):
			return true
	return false


static func _has_food(it, id: StringName) -> bool:
	if it == null or not (it is Item):
		return false
	if it is CrateItem:
		return (it as CrateItem).content_id == id and (it as CrateItem).count > 0
	if it is DishItem:
		for c in (it as DishItem).content_ids():
			if Content.base_ingredients(c).has(id):
				return true
		return false
	return Content.base_ingredients((it as Item).def_id).has(id)


## A machine part next to `f` hands things into it (an arm, a belt, a valve
## or a hopper facing it).
static func _machine_fed(w: Worker, f: Fixture) -> bool:
	for d in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
		var n := w.world.grid.fixture_at(f.cell + d)
		if n == null or n.lifted:
			continue
		var m := Automation.machine_of(n)
		if m == null:
			for c in n.components:
				if c is Machine:
					m = c
		if m and f.cell in m.output_cells():
			return true
	return false


## Rule 1: the nearest low hopper a crate can be fetched for, and the crate
## to fetch (on the dock, or in storage beyond the reserve).
static func _fetch_for_hopper(w: Worker, from: Vector2i) -> Dictionary:
	var world := w.world
	var menu := _menu_food(w)
	for f in _feed_points(w):
		var h := _hopper_of(f)
		if h.holds == &"" or not menu.has(h.holds) or not h.is_low() or h.room() <= 0 or not f.is_working():
			continue
		if _taken(w, f) or access_cell(world, f, w.global_position) == Vector2i(-9999, -9999):
			continue
		var s: ItemSlot = f.slot(h.crate_slot)
		if _needs_cold(h.holds) and not (s and s.is_cold()):
			continue   # a warm hopper set to cold food: left to a person
		# A delivered crate still on the floor first.
		for it in world.items_root.get_children():
			var cr := it as CrateItem
			if cr == null or cr.content_id != h.holds or cr.count <= 0 or cr.spoiled or not cr.is_loose() or _taken(w, cr):
				continue
			if world.grid.nav.reachable(from, GameConst.world_to_cell(cr.global_position)) and not _needs_reserve(w, cr):
				return {"target": cr, "verb": GameConst.Verb.GRAB, "label": "Fetching %s for the %s" % [Content.display_name(h.holds).to_lower(), f.display_name().to_lower()]}
		# Then storage, never the last crate (unless the line would stop):
		# part-used crates first.
		var shelves := _in_storage(w, h.holds)
		if shelves.is_empty() or (shelves.size() < 2 and not _may_take_reserve(w, h.holds)):
			continue
		# Part-used crates first, then the oldest: the reserve left behind is
		# the freshest full one.
		shelves.sort_custom(func(a, b):
			var ca := a.primary_slot().item as CrateItem
			var cb := b.primary_slot().item as CrateItem
			var pa := ca.count < ca.capacity
			var pb := cb.count < cb.capacity
			if pa != pb:
				return pa
			if pa and ca.count != cb.count:
				return ca.count < cb.count
			return ca.spoil_time > cb.spoil_time)
		for sf in (shelves if shelves.size() == 1 else shelves.slice(0, shelves.size() - 1)):
			if _taken(w, sf) or Serving.player_ahead(world, w, sf):
				continue
			if access_cell(world, sf, w.global_position) == Vector2i(-9999, -9999):
				continue
			return _t(sf, GameConst.Verb.GRAB, "Fetching %s for the %s" % [Content.display_name(h.holds).to_lower(), f.display_name().to_lower()], true)
	return {}


## The best empty storage slot for a crate (cold first for perishables).
static func _storage_for(w: Worker, cr: CrateItem) -> Fixture:
	if cr == null or cr.count <= 0:
		return null
	var world := w.world
	var want_cold := cr.content_def() != null and cr.content_def().perishable
	var fallback: Fixture = null
	for f in world.grid.all_fixtures():
		if f.def.category != "storage" or f.lifted:
			continue
		var s: ItemSlot = f.primary_slot()
		if s == null or s.item != null or not s.accepts_item(cr):
			continue
		if not want_cold or s.is_cold():
			return f
		if fallback == null:
			fallback = f
	return fallback


static func _drop_task(w: Worker, label: String) -> Dictionary:
	var zone := w.world.grid.delivery_zone
	var best := GameConst.world_to_cell(w.global_position)
	var best_d := INF
	for c in zone:
		var d := GameConst.cell_center(c).distance_to(w.global_position)
		if d < best_d and w.world.grid.walkable(c):
			best_d = d
			best = c
	return {"drop_at": best, "label": label}
