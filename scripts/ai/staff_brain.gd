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


static func _stocker(w: Worker) -> Dictionary:
	var held := w.held()
	var world := w.world
	if held:
		var dest: Fixture = _storage_for(w, held as CrateItem) if held is CrateItem else null
		if dest:
			return _t(dest, GameConst.Verb.GRAB, "Stocking shelves")
		# Empty, or storage filled up on the way: leave it on the dock rather
		# than holding it forever.
		return _drop_task(w, "Returning a crate to the dock")
	# Nearest reachable delivered crate on the floor that has somewhere to go.
	var from := GameConst.world_to_cell(w.global_position)
	var crates := []
	for it in world.items_root.get_children():
		if it is CrateItem and (it as CrateItem).count > 0 and (it as CrateItem).is_loose():
			crates.push_back(it)
	crates.sort_custom(func(a, b): return a.global_position.distance_to(w.global_position) < b.global_position.distance_to(w.global_position))
	for cr in crates:
		if _storage_for(w, cr) == null:
			continue
		if not world.grid.nav.reachable(from, GameConst.world_to_cell(cr.global_position)):
			continue
		return {"target": cr, "verb": GameConst.Verb.GRAB, "label": "Unloading the delivery"}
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
