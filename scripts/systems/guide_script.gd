class_name GuideScript
extends RefCounted
## The guide's script, built from data: what the restaurant type cooks, what
## equipment its kitchen has and how the place gets its stock. Nothing here
## names a particular restaurant: a coffee shop ends up teaching the oven and
## the coffee machine, a diner the fryer, the train its platform market and
## the space station its planters, because that is what their data says.
##
## A step is a Dictionary:
##   id      unique name (also the tips log's key)
##   topic   tips log group (see TOPICS)
##   text    one or two short sentences; buttons as {grab} {use} {alt}
##           {dash} {move} tokens (GuideText draws the real binding)
##   how     how completion is detected (for docs/dev/TEACHING.md)
##   done    Callable(t: Tutorial) -> bool, from what players really did
##   target  Callable(t) -> Node / Vector3 / "tickets" / null: the marker
##   wait    Callable(t) -> String: shown instead of `text` while the step
##           can't be done yet ("" = not waiting)
##   enter   Callable(t): when the step starts
##   skip    Callable(t) -> bool: checked on entering; true skips the step
##   when    Callable(t) -> bool: the step stays hidden until this is true
##   read    seconds: a tip with no action completes after this long
##
## docs/dev/TEACHING.md has the whole first day as a table.

const TOPICS := {
	"day": "How a day works",
	"moving": "Moving and carrying",
	"stock": "Stock and storage",
	"cooking": "Cooking",
	"serving": "Serving guests",
	"cleaning": "Cleaning up",
	"evening": "Evenings and shopping",
	"machines": "Machines",
	"place": "Your place",
	"together": "Playing together",
}
const TOPIC_ORDER := ["day", "moving", "stock", "cooking", "serving", "cleaning", "evening", "machines", "place", "together"]


# -----------------------------------------------------------------------------
# What this restaurant teaches with
# -----------------------------------------------------------------------------

## The dish the first day is taught with, and how it is made here:
## {recipe, base (from a crate), supply, chopped, cooked, heat, cooker
## (display name), rest (other required ingredients)}. Prefers a one-item
## dish that is chopped and cooked, on a plate, with no optional extras.
static func teaching_chain(w: GameWorld) -> Dictionary:
	var best := {}
	var best_score := -1
	var menu: Array = w.format.menu if w.format else []
	for rid in menu:
		var r := Content.recipe(StringName(rid))
		if r == null or r.container == "mug" or r.required.is_empty():
			continue
		var link := _source(w, r.required[0])
		if link.is_empty():
			continue
		var ok := true
		for i in range(1, r.required.size()):
			if _source(w, r.required[i]).is_empty():
				ok = false
		if not ok:
			continue
		var score: int = (3 if link.get("heat", &"") != &"" else 0) + (2 if link.get("chopped", &"") != &"" else 0) \
			+ (2 if r.required.size() == 1 else 0) + (1 if r.optional.is_empty() else 0)
		if r.required.size() > 1 and link.get("heat", &"") != &"":
			score -= 4   # baked whole once assembled (a pizza): not a first lesson
		if score > best_score:
			best_score = score
			best = link.duplicate()
			best["recipe"] = r.id
			var rest: Array[StringName] = []
			for i in range(1, r.required.size()):
				rest.push_back(r.required[i])
			best["rest"] = rest
	return best


## Where `item_id` comes from: straight from a crate this restaurant buys,
## or chopped from one; and what cooks it here. {} if neither (or it needs a
## cooker this kitchen hasn't got).
static func _source(w: GameWorld, item_id: StringName) -> Dictionary:
	var supplies := Content.supplies_for(w.format)
	var out := {}
	for s in supplies:
		if (s as SupplyDef).item_id == item_id:
			out = {"base": item_id, "supply": (s as SupplyDef).id, "chopped": &""}
			break
	if out.is_empty():
		for s in supplies:
			var d := Content.item((s as SupplyDef).item_id)
			if d and d.chop_into == item_id:
				out = {"base": d.id, "supply": (s as SupplyDef).id, "chopped": item_id}
				break
	if out.is_empty():
		return {}
	var d2 := Content.item(item_id)
	out["cooked"] = item_id
	out["heat"] = &""
	if d2 and d2.cook_profile:
		var cooker := cooker_for(w, d2.cook_profile.heat)
		if cooker == null:
			return {}
		out["heat"] = d2.cook_profile.heat
		out["cooker"] = cooker.def.display_name.to_lower()
	return out


static func cooker_for(w: GameWorld, heat: StringName) -> Fixture:
	for f in w.grid.all_fixtures():
		var ck := (f as Fixture).get_component("Cooker") as Cooker
		if ck and ck.heat == heat:
			return f
	return null


## A drink machine worth teaching: the restaurant type is drink-heavy and
## has a machine that pours a drink on its menu. {fixture def id, name,
## product} or {}.
static func drink_machine(w: GameWorld) -> Dictionary:
	if w.format == null or w.format.drink_bonus < 0.3:
		return {}
	for f in w.grid.all_fixtures():
		var cb := (f as Fixture).get_component("CoffeeBrewer") as CoffeeBrewer
		if cb == null:
			continue
		for rid in w.format.menu:
			var r := Content.recipe(StringName(rid))
			if r and r.container == "mug" and r.required.has(cb.product):
				return {"def": f.def.id, "name": f.def.display_name.to_lower(), "product": cb.product}
	return {}


static func _name(id: StringName) -> String:
	return Content.display_name(id).to_lower()


# -----------------------------------------------------------------------------
# The guided first day
# -----------------------------------------------------------------------------

static func walkthrough(t: Tutorial) -> Array:
	var w := t.world
	var steps := []
	var mode := w.location.supply_mode if w.location else "truck"
	var ch := t.chain
	steps.push_back({"id": "move", "topic": "moving",
		"text": "Welcome to your kitchen! Walk around with {move}.",
		"how": "a player walks 2 m",
		"enter": func(tt): tt.mem["start"] = tt.positions(),
		"done": func(tt): return tt.walked(2.0)})
	steps.push_back({"id": "dash", "topic": "moving",
		"text": "In a hurry? Tap {dash} to dash.",
		"how": "a player dashes",
		"done": func(tt): return tt.mem.get("dashed", false)})
	steps.push_back({"id": "pickup", "topic": "moving",
		"text": "Press {grab} to pick something up, and {grab} again to put it down.",
		"how": "the same player picks something up with GRAB, then puts it down with GRAB",
		"target": func(tt): return tt.either(tt.nearest(tt.loose_items()), tt.nearest(tt.all_crates())),
		"done": func(tt): return tt.picked_and_put_down()})
	if mode == "market":
		steps.push_back({"id": "market", "topic": "place",
			"text": "No truck comes to a train. Buy crates at the market stalls on the platform: {grab} a stall.",
			"how": "GRAB on a market stall buys a crate",
			"target": func(tt): return tt.nearest(tt.fixtures("MarketStall")),
			"skip": func(tt): return tt.fixtures("MarketStall").is_empty(),
			"done": func(tt): return tt.acted_on("MarketStall", GameConst.Verb.GRAB, true)})
	elif mode == "grow":
		steps.push_back({"id": "grow", "topic": "place",
			"text": "Nothing is delivered in orbit. Planters grow your vegetables: {grab} a ripe one to harvest it.",
			"how": "a player harvests a planter (GRAB)",
			"wait": func(tt): return "" if tt.ripe_planters().size() > 0 else "Nothing is delivered in orbit. Planters grow your vegetables: this one is nearly ripe.",
			"target": func(tt): return tt.either(tt.nearest(tt.ripe_planters()), tt.nearest(tt.growing_planters())),
			"skip": func(tt): return tt.growing_planters().is_empty(),
			"done": func(tt): return tt.acted_on("Grower", GameConst.Verb.GRAB)})
		steps.push_back({"id": "printer", "topic": "place",
			"text": "The food printer makes the rest, for credits: {use} to choose, {grab} to take it.",
			"how": "a player uses the food printer",
			"target": func(tt): return tt.nearest(tt.fixtures("FoodPrinter")),
			"skip": func(tt): return tt.fixtures("FoodPrinter").is_empty(),
			"done": func(tt): return tt.acted_on("FoodPrinter")})
	var where := "on the loading dock" if mode == "truck" else "by the door"
	steps.push_back({"id": "shelf", "topic": "stock",
		"text": "Your stock is %s. Carry a crate to a shelf: {grab} to lift it, {grab} to set it down." % where,
		"how": "a crate that was not on a shelf ends up on one",
		"enter": func(tt): tt.mem["was"] = tt.crate_ids_on_shelves(),
		"wait": func(tt): return "" if not tt.loose_crates(false).is_empty() or tt.mode() != "truck" else "The delivery truck is on its way with your stock. Here it comes!",
		"target": func(tt): return tt.either(tt.nearest(tt.loose_crates(false)), tt.nearest(tt.fixtures_def(&"shelf"))),
		"done": func(tt): return tt.crate_newly_shelved()})
	steps.push_back({"id": "fridge", "topic": "stock",
		"text": "Chilled crates go bad if they stay out. Put one in the fridge.",
		"how": "a chilled crate that was not cold is now in a fridge",
		"enter": func(tt): tt.mem["was"] = tt.cold_crate_ids(),
		"skip": func(tt): return tt.warm_chilled_crates().is_empty(),
		"target": func(tt): return tt.either(tt.nearest(tt.warm_chilled_crates()), tt.nearest(tt.fixtures_def(&"fridge"))),
		"done": func(tt): return tt.crate_newly_cold()})
	if ch.is_empty():
		return _service_steps(t, steps)
	var base: StringName = ch["base"]
	var r := Content.recipe(ch["recipe"])
	steps.push_back({"id": "take_one", "topic": "stock",
		"text": "Press {use} on a crate of %s to take one out." % Content.supply(ch["supply"]).display_name.to_lower(),
		"how": "a player holds a %s taken from a crate (USE, not GRAB)" % base,
		"target": func(tt): return tt.nearest(tt.crates_of(base)),
		"done": func(tt): return tt.someone_holds(func(it): return it is FoodItem and it.def_id == base)})
	if ch["chopped"] != &"":
		var chopped: StringName = ch["chopped"]
		steps.push_back({"id": "chop", "topic": "cooking",
			"text": "Put the %s on a cutting board with {use}, then hold {use} to chop it." % _name(base),
			"how": "one more %s exists than when the step began" % chopped,
			"enter": func(tt): tt.mem["n"] = tt.count_food(chopped),
			"target": func(tt): return tt.nearest(tt.fixtures("Processor")),
			"done": func(tt): return tt.count_food(chopped) > int(tt.mem.get("n", 0))})
	var food: StringName = ch["cooked"]
	if ch["heat"] != &"":
		var heat: StringName = ch["heat"]
		steps.push_back({"id": "cook", "topic": "cooking",
			"text": "Put it on the %s with {grab}. Watch the ring: take it off with {grab} when it turns green." % String(ch["cooker"]),
			"how": "a player holds %s at its perfect cooking stage" % food,
			"wait": func(tt): return "That one went too far. Hold {grab} at the bin to throw it away, then cook another." if tt.someone_holds(func(it): return it is FoodItem and it.def_id == food and it.stage() > it.def.cook_profile.perfect_stage) else "",
			"target": func(tt): return tt.either(tt.cooking_food(food), tt.nearest(tt.cookers(heat))),
			"done": func(tt): return tt.someone_holds(func(it): return it is FoodItem and it.def_id == food and it.stage() == it.def.cook_profile.perfect_stage)})
	steps.push_back({"id": "plate", "topic": "cooking",
		"text": "Now plate it: hold the %s and press {grab} on the plate rack." % _name(food),
		"how": "a clean single plate holds %s" % food,
		"target": func(tt): return tt.nearest(tt.fixtures_def(&"plate_rack")),
		"done": func(tt): return tt.dish_with(food)})
	if not (ch["rest"] as Array).is_empty():
		var names := []
		for id in ch["rest"]:
			names.push_back(_name(id))
		steps.push_back({"id": "assemble", "topic": "cooking",
			"text": "Add the rest of the %s: %s. Hold the plate and {use} a crate to add straight onto it." % [r.display_name.to_lower(), " and ".join(names)],
			"how": "a finished %s exists on a plate" % r.id,
			"target": func(tt): return tt.nearest(tt.crates_for_rest()),
			"done": func(tt): return tt.dish_matching(r.id)})
	var dm := drink_machine(t.world)
	if not dm.is_empty():
		var product: StringName = dm["product"]
		steps.push_back({"id": "drink", "topic": "cooking",
			"text": "Drinks: take a cup from the cup rack and put it in the %s with {grab}. It fills by itself; take it when it's full." % String(dm["name"]),
			"how": "a player holds a cup of %s poured to the perfect stage" % product,
			"target": func(tt): return tt.nearest(tt.fixtures_def(dm["def"])),
			"done": func(tt): return tt.someone_holds(func(it): return it is DishItem and tt.poured(it, product))})
	return _service_steps(t, steps)


static func _service_steps(t: Tutorial, steps: Array) -> Array:
	steps.push_back({"id": "open", "topic": "day",
		"text": "Ready for your first guest? Hold {use} on the OPEN sign.",
		"how": "the day manager is in service (the sign was held)",
		"target": func(tt): return tt.nearest(tt.fixtures("OpenSign")),
		"done": func(tt): return tt.world.day.phase != GameConst.Phase.MORNING})
	steps.push_back({"id": "order", "topic": "serving",
		"text": "Your first guest is waving! Press {use} on their table to take the order.",
		"how": "the guide's guest has ordered (USE on their table)",
		"enter": func(tt): tt.spawn_guest(),
		"skip": func(tt): return tt.guest == null,
		"wait": func(tt): return "" if tt.guest_state() == CustomerGroup.State.READY else "Your first guest is coming in. Wait for them to sit down and wave.",
		"target": func(tt): return tt.guest_spot(),
		"done": func(tt): return tt.guest_state() >= CustomerGroup.State.WAITING_FOOD})
	steps.push_back({"id": "ticket", "topic": "serving",
		"text": "Their order is now a ticket at the top of the screen. Make exactly what it shows.",
		"how": "a dish exists that satisfies one of the guest's open orders",
		"skip": func(tt): return tt.guest == null,
		"target": func(tt): return "tickets",
		"done": func(tt): return tt.guest_dish_ready() or tt.served_since() > 0})
	steps.push_back({"id": "serve", "topic": "serving",
		"text": "Carry it to their table and press {grab} to serve it.",
		"how": "an order was served",
		"skip": func(tt): return tt.guest == null,
		"target": func(tt): return tt.guest_spot(),
		"done": func(tt): return tt.served_since() > 0 or tt.guest_state() >= CustomerGroup.State.PAYING})
	steps.push_back({"id": "clear", "topic": "cleaning",
		"text": "Clear the table: press {grab} on the dirty plate to pick it up.",
		"how": "a player holds dirty dishes",
		"wait": func(tt): return "" if tt.dirty_on_tables() else "Let them enjoy it. When they're done, the plate needs clearing.",
		"target": func(tt): return tt.nearest(tt.dirty_tables()),
		"done": func(tt): return tt.someone_holds(func(it): return it is DishItem and it.dirty)})
	steps.push_back({"id": "wash", "topic": "cleaning",
		"text": "You only have so many plates. Put it in the sink with {grab}, then hold {use} to wash it.",
		"how": "the day's washed-dishes count went up",
		"enter": func(tt): tt.mem["n"] = tt.washed(),
		"target": func(tt): return tt.nearest(tt.fixtures("Sink")),
		"done": func(tt): return tt.washed() > int(tt.mem.get("n", 0))})
	var junk := "a %s" % _name(t.chain["base"]) if not t.chain.is_empty() else "something"
	steps.push_back({"id": "bin", "topic": "cleaning",
		"text": "Burnt or spoiled food goes in the bin. Practise with %s: hold {grab} at the bin." % junk,
		"how": "something was thrown in a bin (a held GRAB on it)",
		"target": func(tt): return tt.nearest(tt.fixtures_def(&"trash_bin")),
		"done": func(tt): return tt.acted_on("TrashBin", GameConst.Verb.GRAB)})
	steps.push_back({"id": "real_table", "topic": "serving",
		"text": "Here comes a real table. Look after them yourself: order, cook, serve, clear.",
		"how": "the day's first scheduled group has left",
		"enter": func(tt): tt.call_real_table(),
		"skip": func(tt): return tt.real == null,
		"target": func(tt): return tt.group_spot(tt.real),
		"done": func(tt): return tt.real_gone()})
	var evening := func(tt): return tt.world.day.phase == GameConst.Phase.EVENING
	if t.mode() == "truck":
		steps.push_back({"id": "supplies", "topic": "evening",
			"text": "Evening is for planning. The truck only brings what you order: {use} the manager's desk and order tomorrow's supplies.",
			"how": "something is on tomorrow's order",
			"when": evening,
			"target": func(tt): return tt.nearest(tt.fixtures("Terminal")),
			"done": func(tt): return tt.world.deliveries.ordered_crates() > 0})
	steps.push_back({"id": "shop", "topic": "evening",
		"text": "The manager's desk also sells equipment and teaches new dishes. Have a look: {use} the desk.",
		"how": "a player opened the catalog at the desk",
		"when": evening,
		"target": func(tt): return tt.nearest(tt.fixtures("Terminal")),
		"done": func(tt): return tt.acted_on("Terminal", GameConst.Verb.USE)})
	steps.push_back({"id": "tomorrow", "topic": "day",
		"text": "That's everything! Hold {use} on the OPEN sign when you're ready for tomorrow.",
		"how": "the next morning has started",
		"when": evening,
		"target": func(tt): return tt.nearest(tt.fixtures("OpenSign")),
		"done": func(tt): return tt.world.day.phase == GameConst.Phase.MORNING})
	return steps


# -----------------------------------------------------------------------------
# "First time" tips
# -----------------------------------------------------------------------------

## Each tip: {id, when: Callable(t) -> bool, steps: [...]}. A tip fires once
## per profile, the first time `when` holds and nothing else is on screen.
static func tips(t: Tutorial) -> Array:
	var out := []
	out.push_back({"id": "paper", "when": func(tt): return tt.world.day.paper_pending(),
		"steps": [{"id": "paper", "topic": "day",
			"text": "The Morning Paper! Pick one story: each one changes today a little.",
			"how": "the paper's story was picked or binned",
			"done": func(tt): return not tt.world.day.paper_pending()}]})
	out.push_back({"id": "upgrade", "when": func(tt): return tt.can_buy_upgrade(),
		"steps": [{"id": "upgrade", "topic": "evening",
			"text": "You can afford an upgrade! Find them in the Upgrades tab at the manager's desk.",
			"how": "a player opened the catalog, or after a while",
			"read": 14.0,
			"target": func(tt): return tt.nearest(tt.fixtures("Terminal")),
			"done": func(tt): return tt.acted_on("Terminal", GameConst.Verb.USE)}]})
	out.push_back({"id": "dish", "when": func(tt): return tt.can_learn_dish(),
		"steps": [{"id": "dish", "topic": "evening",
			"text": "A new dish is ready to learn. The Menu tab at the manager's desk has your cookbook.",
			"how": "a player opened the catalog, or after a while",
			"read": 14.0,
			"target": func(tt): return tt.nearest(tt.fixtures("Terminal")),
			"done": func(tt): return tt.acted_on("Terminal", GameConst.Verb.USE)}]})
	out.push_back({"id": "plans", "when": func(tt): return tt.can_buy_plans(),
		"steps": [
			{"id": "plans", "topic": "machines",
				"text": "You can afford machine plans! The Workshop tab at the manager's desk sells them.",
				"how": "a player opened the catalog, or after a while",
				"read": 12.0,
				"target": func(tt): return tt.nearest(tt.fixtures("Terminal")),
				"done": func(tt): return tt.acted_on("Terminal", GameConst.Verb.USE)},
			{"id": "plans_arrows", "topic": "machines",
				"text": "Machines move things the way their arrows point. Carry one and press {alt} to turn it.",
				"how": "read", "read": 9.0},
			{"id": "plans_lamp", "topic": "machines",
				"text": "Every machine has a lamp: green is working, amber is waiting, red is stuck. Look at it to see why.",
				"how": "read", "read": 9.0}]})
	out.push_back({"id": "filter", "when": func(tt): return tt.has_filter_part(),
		"steps": [{"id": "filter", "topic": "machines",
			"text": "Smart parts take only one kind of thing. Hold an item and press {use} on one to set its filter.",
			"how": "a player used a smart arm or sorter, or after a while",
			"read": 12.0,
			"target": func(tt): return tt.nearest(tt.fixtures_def(&"smart_arm") + tt.fixtures_def(&"sorter")),
			"done": func(tt): return tt.acted_on_def([&"smart_arm", &"sorter"], GameConst.Verb.USE)}]})
	out.push_back({"id": "rent", "when": func(tt): return tt.rent_due_today(),
		"steps": [{"id": "rent", "topic": "evening",
			"text": "Rent is due tonight, every %d days. Keep some money back for it." % Career.RENT_EVERY,
			"how": "read", "read": 10.0}]})
	var theme := t.world.location.theme if t.world.location else "street"
	var soften := {"street": "Upgrades can soften it: look for them in the Upgrades tab.",
		"train": "Upgrades can soften it: look for them in the Upgrades tab.",
		"space": "Upgrades can soften it: look for them in the Upgrades tab."}
	out.push_back({"id": "hazard_%s" % theme, "when": func(tt): return tt.hazard_warning(),
		"steps": [
			{"id": "hazard_%s" % theme, "topic": "place",
				"text": "Trouble ahead! Warnings come a few seconds early, with a countdown under the clock.",
				"how": "read", "read": 8.0},
			{"id": "hazard_soften_%s" % theme, "topic": "place",
				"text": String(soften.get(theme, soften["street"])),
				"how": "read", "read": 7.0}]})
	out.push_back({"id": "walkout", "when": func(tt): return tt.walkouts > 0,
		"steps": [
			{"id": "walkout", "topic": "serving",
				"text": "A table walked out. You lose their bill and a little of your rating.",
				"how": "read", "read": 8.0},
			{"id": "walkout_recover", "topic": "serving",
				"text": "Take orders quickly and watch the ticket bars. After a rough day, the next one is gentler.",
				"how": "read", "read": 9.0}]})
	out.push_back({"id": "coop", "when": func(tt): return tt.world.players().size() >= 2,
		"steps": [
			{"id": "coop_toss", "topic": "together",
				"text": "There are two of you! Hold something and press {alt} to toss it to a teammate.",
				"how": "a player tossed something, or after a while",
				"read": 25.0,
				"done": func(tt): return tt.saw_alt(true)},
			{"id": "coop_ping", "topic": "together",
				"text": "With empty hands, {alt} pings a spot so everyone knows where to look.",
				"how": "a player pinged, or after a while",
				"read": 20.0,
				"done": func(tt): return tt.saw_alt(false)}]})
	return out


## The "how a day works" page of the tips log (always there).
const DAY_PAGE := [
	"Morning: stock the shelves and fridge, prep food. The doors open when the countdown runs out, or when you hold {use} on the OPEN sign.",
	"Service: guests wave when they're ready. Take the order, cook what the ticket shows, serve it, then clear and wash the plates.",
	"Closing: no new guests. When the last table leaves, the day's results come in.",
	"Evening: plan tomorrow. Order supplies, buy equipment, learn dishes and move furniture with {grab}.",
	"Rush hours are marked on the day bar under the clock. Busy days come with more guests.",
]
