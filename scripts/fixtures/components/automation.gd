class_name Automation
## Shared rules for machines that move items between fixtures (belts, arms,
## hoppers...). The rules are written down in docs/dev/MACHINES.md:
##   * machines only do what a player could do (the same insertion rules),
##   * they never create, destroy or duplicate an item,
##   * they never act through a wall (an item hatch lets items through).
##
## A fixture's components can take part with these optional methods:
##   auto_insert(it) -> bool     take `it` (all of it, or part of a pile)
##   auto_refuse(it) -> String   why `it` is refused outright ("" = no objection)
##   auto_extract() -> Item      hand out one item
##   auto_keeps(it) -> bool      the item in the main slot must stay (still cooking)
##   auto_peek() -> String       kind key of what auto_extract would hand out
## Machines (Machine components with `takes_input`) handle their own input
## with machine_insert(it, from_cell) and machine_extract(to_cell).

## "No cell": the item comes from a player, a script or nowhere in particular.
const NO_CELL := Vector2i(-99999, -99999)


# -----------------------------------------------------------------------------
# Walls
# -----------------------------------------------------------------------------

## Can an item pass from cell a to the neighbouring cell b? Walls stop it
## unless an item hatch is fitted; open doorways let it through.
static func items_pass(w: GameWorld, a: Vector2i, b: Vector2i) -> bool:
	if w == null or w.grid == null:
		return true
	if not w.grid.wall_between(a, b):
		return true
	return w.grid.has_hatch(a, b) and w.grid.opening_type(a, b) == ""


## The fixture `steps` cells from `from` in direction `d`, as long as no wall
## stands anywhere along the way. {"f": Fixture or null, "wall": bool}.
static func reach(w: GameWorld, from: Vector2i, d: Vector2i, steps := 1) -> Dictionary:
	var c := from
	for i in steps:
		var n := c + d
		if not items_pass(w, c, n):
			return {"f": null, "wall": true}
		c = n
	var f := w.grid.fixture_at(c)
	if f and f.lifted:
		f = null
	return {"f": f, "wall": false}


# -----------------------------------------------------------------------------
# Handing over
# -----------------------------------------------------------------------------

## The Machine on `f` that handles incoming items itself, if any.
static func machine_of(f: Fixture) -> Machine:
	if f == null:
		return null
	for c in f.components:
		if c is Machine and (c as Machine).takes_input:
			return c
	return null


## Hand steps kept on purpose (package A4, docs/dev/MACHINES.md "The
## automation map"): the few hand-overs a machine never makes, so the dishes
## that need them keep one step for a person. "" when a machine may.
##   * straining a shaken drink: a glass is only held under the shaker by hand,
##   * cutting a whole pie or cake: only a person puts it on the dessert stand
##     (and then cuts it; machines plate the slices),
##   * pouring a shake or a smoothie: a glass is only held under the jug by hand.
static func hand_step(f: Fixture, it: Item) -> String:
	if f == null or it == null:
		return ""
	if it is DishItem:
		if f.get_component("Shaker"):
			return "strains into a glass only for a person"
		if f.get_component("Blender"):
			return "pours into a glass only for a person"
	elif it is FoodItem and (it as FoodItem).def.cut_work > 0.0 and f.get_component("DessertStand"):
		return "cuts a whole one only for a person: put it on yourself"
	return ""


## Fixtures machines leave alone: guests' tables (serving comes later) and
## anything without a place to put things.
static func _off_limits(f: Fixture) -> bool:
	return f.get_component("SeatingTable") != null


## Tries to put `it` into `f`. Returns true if the fixture took it. `from`
## is the cell the item comes from (machines that care about sides use it).
## On false, `it` is still the caller's (or part of a pile is).
static func try_insert(f: Fixture, it: Item, from := NO_CELL) -> bool:
	if f == null or it == null or not f.is_working() or f.lifted or _off_limits(f):
		return false
	if hand_step(f, it) != "":
		return false
	var m := machine_of(f)
	if m:
		return m.machine_insert(it, from)
	for c in f.components:
		if c.has_method("auto_refuse") and String(c.auto_refuse(it)) != "":
			return false
	for c in f.components:
		if c.has_method("auto_insert"):
			if c.auto_insert(it):
				# A partial insert (rack fills up mid-stack) leaves the rest
				# with the caller, which puts it back where it came from.
				return _absorbed(it)
	return slot_insert(f.primary_slot(), it)


## The player's GRAB rules for one slot, used by machines too.
static func slot_insert(s: ItemSlot, it: Item) -> bool:
	if s == null:
		return false
	if s.item == null:
		if s.can_hold(it):
			s.put(it)
			it.mark_dirty()
			return true
		return false
	if s.item.can_receive(it):
		# Pouring a crate into a fuller one may leave units behind.
		s.item.receive(it)
		return _absorbed(it)
	if not (s.item is CrateItem) and it.can_receive(s.item):
		# e.g. a plate arriving at a counter holding finished fries. (Never a
		# crate pouring backwards: that would ping-pong units between belts.)
		var inner := s.item
		it.receive(inner)
		if inner.slot == s:
			return false
		s.put(it)
		it.mark_dirty()
		return true
	return false


## True once `it` is gone (despawned into its target) or placed somewhere real.
static func _absorbed(it: Item) -> bool:
	if not is_instance_valid(it) or it.is_queued_for_deletion():
		return true
	var parent := it.get_parent()
	return parent != null and not (GameWorld.current and parent == GameWorld.current.limbo)


## Could `f` take something right now, as far as can be told without trying?
## Arms ask before they pick anything up, so they don't stand holding an
## item nothing will take.
static func has_room(f: Fixture, from := NO_CELL) -> bool:
	if f == null or not f.is_working() or f.lifted or _off_limits(f):
		return false
	var m := machine_of(f)
	if m:
		return m.has_room(from)
	for c in f.components:
		if c.has_method("auto_insert"):
			return true
	var s := f.primary_slot()
	if s == null:
		return false
	return s.item == null or s.item is CrateItem or s.item is DishItem


## Why `f` refuses `it`, in plain words for a status line ("The deep fryer
## in front is full"). `where` says where `f` is from the machine asking.
static func refusal(f: Fixture, it: Item, where := "in front", from := NO_CELL) -> String:
	if f == null:
		return "Nothing %s of me" % where if where == "in front" else "Nothing %s me" % where
	var name := "The %s %s" % [f.display_name().to_lower(), where]
	if f.lifted:
		return "%s is being moved" % name
	if not f.is_working():
		if f.def and f.def.powered and f.world and f.world.disasters and f.world.disasters.power_out:
			return "%s has no power" % name
		return "%s isn't working" % name
	if _off_limits(f):
		return "%s is for guests" % name
	var hs := hand_step(f, it)
	if hs != "":
		return "%s %s" % [name, hs]
	var what := kind_name(kind_key(it)).to_lower() if it else "that"
	var m := machine_of(f)
	if m:
		var r := m.refuse_reason(it, from)
		return "%s %s" % [name, r] if r != "" else "%s is full" % name
	for c in f.components:
		if c.has_method("auto_refuse"):
			var r2 := String(c.auto_refuse(it))
			if r2 != "":
				return "%s %s" % [name, r2]
	var s := f.primary_slot()
	if s == null:
		return "%s can't hold anything" % name
	if s.item != null:
		return "%s is full" % name
	return "%s doesn't take %s" % [name, what]


## Tries to take one item out of `f` for transport. `filter` (a kind key,
## see kind_key) limits what may be taken; "" takes anything.
static func try_extract(f: Fixture, to := NO_CELL, filter := "") -> Item:
	if f == null or f.lifted or f.is_blocked() or _off_limits(f):
		return null
	if filter != "" and peek_key(f) != filter:
		return null
	for c in f.components:
		if c is Machine:
			if (c as Machine).takes_input:
				return (c as Machine).machine_extract(to)
	for c in f.components:
		if c.has_method("auto_extract"):
			var got: Item = c.auto_extract()
			if got:
				return got
	var s := f.primary_slot()
	if s == null or s.item == null:
		return null
	var it := s.item
	for c in f.components:
		if c.has_method("auto_keeps") and c.auto_keeps(it):
			return null
	if it is CrateItem:
		return (it as CrateItem).take_one() if (it as CrateItem).count > 0 else null
	return s.take()


## Kind key of what try_extract(f) would hand out next, or "".
static func peek_key(f: Fixture) -> String:
	if f == null or f.lifted or f.is_blocked() or _off_limits(f):
		return ""
	for c in f.components:
		if c is Machine and (c as Machine).takes_input:
			return (c as Machine).machine_peek()
	for c in f.components:
		if c.has_method("auto_peek"):
			var k := String(c.auto_peek())
			if k != "":
				return k
	var s := f.primary_slot()
	if s == null or s.item == null:
		return ""
	for c in f.components:
		if c.has_method("auto_keeps") and c.auto_keeps(s.item):
			return ""
	if s.item is CrateItem:
		var cr := s.item as CrateItem
		if cr.count <= 0:
			return ""
		return cr.content_id if not cr.spoiled else "%s~spoiled" % cr.content_id
	return kind_key(s.item)


# -----------------------------------------------------------------------------
# Kinds (what filters compare)
# -----------------------------------------------------------------------------

## A short key that says what an item is, including how it is prepared:
## "tomato", "tomato_sliced", "fries@2" (cooked to stage 2), "crate:potato",
## "plate", "mug", "dirty", "plate:burger" (a finished dish). Spoiled food
## gets "~spoiled" so it never passes a filter set from fresh food.
static func kind_key(it: Item) -> String:
	if it == null:
		return ""
	var k := ""
	if it is CrateItem:
		var cr := it as CrateItem
		k = "crate:%s" % (cr.content_id if cr.count > 0 else "empty")
	elif it is DishItem:
		var d := it as DishItem
		if d.dirty:
			k = "dirty"
		else:
			k = "mug" if d.is_mug() else "plate"
			if d.count() == 1 and not d.contents.is_empty():
				var r := d.recipe()
				k += ":%s" % (String(r.id) if r else "mixed")
	elif it is FoodItem:
		var f := it as FoodItem
		k = String(f.def_id)
		if f.def.cook_profile:
			k += "@%d" % f.stage()
	else:
		k = String(it.def_id)
	if it.spoiled:
		k += "~spoiled"
	return k


## Plain words for a kind key: "Fries (crispy)", "Crate of potatoes".
static func kind_name(key: String) -> String:
	if key == "":
		return "nothing"
	var spoiled := key.ends_with("~spoiled")
	var k := key.trim_suffix("~spoiled")
	var out := ""
	if k.begins_with("crate:"):
		var cid := k.substr(6)
		out = "Empty crate" if cid == "empty" else "Crate of %s" % Content.display_name(StringName(cid)).to_lower()
	elif k == "dirty":
		out = "Dirty dishes"
	elif k.begins_with("plate") or k.begins_with("mug"):
		var parts := k.split(":")
		var base := "Plate" if parts[0] == "plate" else DishPlating.cup_word()
		if parts.size() > 1:
			var r := Content.recipe(StringName(parts[1])) if parts[1] != "mixed" else null
			out = r.display_name if r else "Unfinished %s" % base.to_lower()
		else:
			out = "Clean %s" % base.to_lower()
	else:
		var at := k.find("@")
		var id := k if at < 0 else k.substr(0, at)
		var d := Content.item(StringName(id))
		out = d.display_name if d else id.capitalize()
		if at >= 0 and d and d.cook_profile:
			var st := int(k.substr(at + 1))
			var p := d.cook_profile
			if st >= 0 and st < p.stage_names.size():
				out += " (%s)" % String(p.stage_names[st]).to_lower()
	return ("Spoiled " + out.to_lower()) if spoiled else out


## "a tomato", "an egg", "crispy fries": for "Waiting for ..." lines.
static func with_article(key: String) -> String:
	var n := kind_name(key)
	var at := n.find(" (")
	if at >= 0:
		# "Fries (crispy)" reads better as "crispy fries".
		n = n.substr(at + 2, n.length() - at - 3) + " " + n.substr(0, at)
	n = n.to_lower()
	if n.ends_with("s") or n.begins_with("spoiled"):
		return n
	return ("an " if "aeiou".contains(n.substr(0, 1)) else "a ") + n


## "3 tomatoes", "1 tomato", "2 burger buns", "4 patties".
static func plural(word: String, n: int) -> String:
	if n == 1 or word.ends_with("s"):
		return word
	if word.ends_with("o"):
		return word + "es"
	if word.ends_with("y") and not "aeiou".contains(word.substr(word.length() - 2, 1)):
		return word.substr(0, word.length() - 1) + "ies"
	return word + "s"


## The item model a kind key shows on a filter sign, and its cook stage.
static func kind_model(key: String) -> Dictionary:
	var k := key.trim_suffix("~spoiled")
	if k.begins_with("crate:"):
		return {"model": &"crate", "scale": 0.45}
	if k == "dirty" or k.begins_with("plate"):
		return {"model": &"plate", "scale": 0.8}
	if k.begins_with("mug"):
		return {"model": &"mug", "scale": 0.8}
	var at := k.find("@")
	var id := StringName(k if at < 0 else k.substr(0, at))
	var d := Content.item(id)
	if d == null:
		return {}
	var out := {"model": d.model, "scale": 0.9}
	if at >= 0 and d.cook_profile:
		var st := int(k.substr(at + 1))
		var p := d.cook_profile
		var lo := 0.0 if st <= 0 else float(p.stage_ends[st - 1])
		var hi := float(p.stage_ends[mini(st, p.stage_ends.size() - 1)])
		out["color"] = p.color_at((lo + hi) * 0.5 if hi > lo else lo)
	return out
