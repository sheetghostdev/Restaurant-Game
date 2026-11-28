class_name MakingRules
## Shared rules for the machines that make dishes (package A2, Machines II):
## the assembler, the ticket assembler and the order valve. Written down in
## docs/dev/MACHINES.md ("Making").
##
##   * A job is an order code: "burger+tomato_sliced" (recipe, then each
##     chosen extra, extras sorted). `needs(code)` is what goes on the dish.
##   * Nothing raw, burnt or spoiled goes on a dish (`plate_refusal`). Food
##     that is cooked as a whole after assembly (pizza dough, baked on its
##     plate) is the one exception: it goes on raw.
##   * Some parts of a dish are not the assembler's to add:
##       - "after" items are poured by a drink machine once the rest is in
##         (coffee onto the milk of a latte): the assembler builds the rest
##         and hands the dish on;
##       - "before" items are served onto the dish by a station first (a
##         slice off the dessert stand, a ladle of soup): the dish must
##         arrive with them on.
##   * A ticket is covered when a dish that will satisfy it already exists
##     in the kitchen (`covers`), or a ticket assembler has claimed it. See
##     `uncovered`.

## Item id -> "after" / "before" / "" (cached: content never changes in a run).
static var _station_kind := {}
## Item id -> component id -> true: what raw things a component comes from.
static var _relates := {}


# -----------------------------------------------------------------------------
# Jobs
# -----------------------------------------------------------------------------

## Canonical order code: the recipe, then its extras sorted.
static func code_of(recipe: StringName, extras: Array) -> String:
	var ex: Array[String] = []
	for e in extras:
		ex.push_back(String(e))
	ex.sort()
	var parts: Array[String] = [String(recipe)]
	parts.append_array(ex)
	return "+".join(parts)


static func canonical(code: String) -> String:
	var o := RecipeManager.parse_code(code)
	return code_of(o["recipe"], o["extras"])


static func recipe_of(code: String) -> RecipeDef:
	if code == "":
		return null
	return Content.recipe(RecipeManager.parse_code(code)["recipe"])


## What goes on the dish for `code`, in order for layered dishes.
static func needs(code: String) -> Array[StringName]:
	var out: Array[StringName] = []
	var r := recipe_of(code)
	if r == null:
		return out
	out.append_array(r.required)
	for e in RecipeManager.parse_code(code)["extras"]:
		out.push_back(StringName(e))
	return out


## The code a finished dish shows (recipe plus the extras on it), or "".
static func example_code(dish: DishItem) -> String:
	if dish == null or not dish.is_single() or dish.dirty or dish.contents.is_empty():
		return ""
	var r := dish.recipe()
	if r == null:
		return ""
	var extras := []
	var ids := dish.content_ids()
	for opt in r.optional:
		if extras.has(opt):
			continue
		for k in mini(ids.count(opt), r.optional.count(opt)):
			extras.push_back(opt)
	return code_of(r.id, extras)


## "Burger (tomato slices)" for a code.
static func job_name(code: String) -> String:
	var r := recipe_of(code)
	if r == null:
		return "nothing"
	var ex := []
	for e in RecipeManager.parse_code(code)["extras"]:
		ex.push_back(Content.display_name(StringName(e)).to_lower())
	return r.display_name + (" (%s)" % ", ".join(ex) if not ex.is_empty() else "")


# -----------------------------------------------------------------------------
# What may go on a dish
# -----------------------------------------------------------------------------

## Food cooked as a whole on its dish after it is built: pizza dough. (The
## oven takes it only on a plate.)
static func cooked_on_dish(d: ItemDef) -> bool:
	return d != null and d.cook_profile != null and d.cook_profile.heat == &"oven" and not d.has_tag("ovenable")


## Why `it` may not go on a dish ("" when it may): raw, burnt or spoiled.
## Reads after "The assembler in front ...".
static func plate_refusal(it: Item) -> String:
	if not (it is FoodItem):
		return ""
	var f := it as FoodItem
	var name := f.def.display_name.to_lower()
	if f.spoiled:
		return "won't plate spoiled %s" % name
	var p := f.def.cook_profile
	if p == null:
		return ""
	if cooked_on_dish(f.def):
		return "won't plate burnt %s" % name if f.quality() <= 0.0 and f.stage() > 0 else ""
	if f.stage() < p.perfect_stage:
		return "won't plate %s that isn't done yet (%s)" % [name, p.stage_name(f.cook).to_lower()]
	if f.quality() <= 0.0:
		return "won't plate burnt %s" % name
	return ""


## "after": poured by a drink machine once the rest is in (coffee, soda,
## beer). "before": served onto the dish by a station (soup, slices, shakes).
## "": the assembler adds it.
static func station_kind(id: StringName) -> String:
	if _station_kind.has(id):
		return _station_kind[id]
	var k := ""
	var d := Content.item(id)
	if d and d.has_tag("drink"):
		k = "after"
	else:
		for other in Content.items.values():
			var b := other as ItemDef
			if b.portion_item == id and b.portions > 0 and (b.made_at != &"" or b.cut_work > 0.0):
				k = "before"
				break
	_station_kind[id] = k
	return k


## A batch the assembler may hold and take portions from itself (a baked
## tray of muffins): not a station's pot, a whole cake (the dessert stand
## cuts those) or a tub of ice cream (it melts out of the freezer).
static func serves_portions(d: ItemDef) -> bool:
	return d != null and d.portions > 0 and d.portion_item != &"" and d.made_at == &"" \
		and d.cut_work <= 0.0 and not d.has_tag("tub")


## Is this batch ready to hand out portions? (Baked, not burnt, not off.)
static func batch_ready(f: FoodItem) -> bool:
	if f == null or f.spoiled or f.portions_left() <= 0:
		return false
	var p := f.def.cook_profile
	return p == null or (f.stage() >= p.perfect_stage and f.quality() > 0.0)


# -----------------------------------------------------------------------------
# Multisets
# -----------------------------------------------------------------------------

static func count_in(a: Array, x) -> int:
	var n := 0
	for y in a:
		if StringName(y) == StringName(x):
			n += 1
	return n


## a − b, keeping repeats (["bread", "bread"] − ["bread"] = ["bread"]).
static func minus(a: Array, b: Array) -> Array[StringName]:
	var out: Array[StringName] = []
	for x in a:
		out.push_back(StringName(x))
	for y in b:
		var i := out.find(StringName(y))
		if i >= 0:
			out.remove_at(i)
	return out


## Every element of `part` (with repeats) is in `whole`.
static func within(part: Array, whole: Array) -> bool:
	return minus(whole, part).size() == whole.size() - part.size()


# -----------------------------------------------------------------------------
# Covering tickets
# -----------------------------------------------------------------------------

## True if `dish` is (or is on its way to being, with only a drink machine's
## pour still to come) exactly the dish `code` asks for.
static func covers(dish: DishItem, code: String) -> bool:
	if dish == null or not dish.is_single() or dish.dirty or dish.contents.is_empty():
		return false
	var r := recipe_of(code)
	if r == null or RecipeManager.container_of(dish) != r.container:
		return false
	if RecipeManager.dish_quality(dish) <= 0.0:
		return false
	var n := needs(code)
	var c := dish.content_ids()
	if not within(c, n):
		return false
	for left in minus(n, c):
		if station_kind(left) != "after":
			return false
	if r.layered:
		return r.is_partial(c)
	return true


## A dish already with a guest (being eaten, or a served plate): not the
## kitchen's to count.
static func _with_guest(dish: DishItem) -> bool:
	var h := dish.holder()
	if h == null:
		return false
	if h is Fixture:
		return (h as Fixture).get_component("SeatingTable") != null
	return h is Customer


## Open tickets on the host, oldest first: [{id, code, created}].
static func open_orders(w: GameWorld) -> Array:
	var out := []
	if w == null or w.orders == null:
		return out
	for o in w.orders.orders:
		out.push_back({"id": int(o["id"]), "code": code_of(o["recipe"], o.get("extras", [])), "created": float(o.get("created", 0.0))})
	out.sort_custom(func(a, b): return a["created"] < b["created"] or (a["created"] == b["created"] and a["id"] < b["id"]))
	return out


## How many dishes in the kitchen already cover each code in `codes`
## (each dish counts once, for the first code it covers).
static func kitchen_cover(w: GameWorld, codes: Array) -> Dictionary:
	var out := {}
	if codes.is_empty():
		return out
	for e in w.entities.values():
		if not (e is DishItem) or not is_instance_valid(e) or e.is_queued_for_deletion():
			continue
		var d := e as DishItem
		if d.contents.is_empty() and not d.dirty and d.is_single():
			# An empty cup a drink machine is pouring into, or one a ticket
			# assembler has finished for the machine in front, covers a
			# ticket for just that drink (A4: else a second cup was made).
			var pour := _pour_for(d)
			if pour != &"":
				for c in codes:
					var nd := needs(c)
					if nd.size() == 1 and nd[0] == pour:
						out[c] = int(out.get(c, 0)) + 1
						break
			continue
		if d.dirty or not d.is_single() or _with_guest(d):
			continue
		for c in codes:
			if covers(d, c):
				out[c] = int(out.get(c, 0)) + 1
				break
	return out


## The drink an empty cup is about to get: it stands in a drink machine, or
## in the out spot of an assembler with a drink machine in front. &"" if none.
static func _pour_for(d: DishItem) -> StringName:
	var h := d.holder() as Fixture
	if h == null:
		return &""
	var cb := h.get_component("CoffeeBrewer") as CoffeeBrewer
	if cb:
		return cb.product
	for c in h.components:
		if c is Assembler and (c as Assembler).out_slot() and (c as Assembler).out_slot().item == d:
			var front := h.world.grid.fixture_at(h.front_cell()) if h.world else null
			var fcb := front.get_component("CoffeeBrewer") as CoffeeBrewer if front else null
			return fcb.product if fcb else &""
	return &""


## The open tickets nobody is covering yet, oldest first. Tickets claimed by
## a ticket assembler other than `me` are left out when `claims` is true. A
## dish in the kitchen that will satisfy a ticket covers the oldest ticket
## that asks for it.
static func uncovered(w: GameWorld, me: Object = null, claims := true) -> Array:
	var orders := open_orders(w)
	if orders.is_empty():
		return orders
	var codes := []
	for o in orders:
		if not codes.has(o["code"]):
			codes.push_back(o["code"])
	var cover := kitchen_cover(w, codes)
	var claimed := {}
	if claims and w.machines:
		for m in w.machines.all():
			if m != me and is_instance_valid(m) and m.has_method("claimed_ticket"):
				var id: int = m.claimed_ticket()
				if id >= 0:
					claimed[id] = true
	var out := []
	for o in orders:
		if claimed.has(o["id"]):
			continue
		if int(cover.get(o["code"], 0)) > 0:
			cover[o["code"]] = int(cover[o["code"]]) - 1
			continue
		out.push_back(o)
	return out


# -----------------------------------------------------------------------------
# Ingredients and what they become (the order valve)
# -----------------------------------------------------------------------------

## Does the item `id` (raw or prepared) go into the dish component `comp`?
## A tomato goes into tomato slices, batter into a waffle, flour and an egg
## into a muffin, a muffin tray into muffins.
static func relates(id: StringName, comp: StringName) -> bool:
	if id == comp:
		return true
	if not _relates.has(id):
		_relates[id] = {}
	var memo: Dictionary = _relates[id]
	if memo.has(comp):
		return memo[comp]
	var yes := false
	var d := Content.item(id)
	if d and d.portion_item == comp:
		yes = true
	elif d and d.chop_into == comp:
		yes = true
	elif d and d.becomes == comp:
		yes = true
	else:
		yes = Content.base_ingredients(comp).has(id)
	memo[comp] = yes
	return yes
