class_name Tutorial
extends Node
## The guide: a guided first day that teaches by doing, and short "first
## time" tips later on. Lives at GameWorld/Systems/Tutorial (saved there).
##
## The script itself is data (GuideScript builds it from the restaurant type
## and the place). This node runs it on the host: one step at a time, each
## finished by what a player really does (the interaction system's `acted`
## signal and the state of the world), never by pressing OK. Any player can
## finish a step. Every screen shows the current step from the shared
## "guide" channel; a late joiner gets it in the snapshot.
##
## While the guided part of the first day runs, the day is held
## (DayManager.held): no countdown, no closing time, no scheduled guests,
## hazards or events, and the rating doesn't move; guests are very patient.
## It is released after the first real table, so the day then plays as a
## normal day one. docs/dev/TEACHING.md explains how to add a step.

## View changed (every peer): the card and the marker redraw.
signal changed

## Seconds the "Nice!" tick shows between two steps.
const BEAT := 1.3
## A step is on screen at least this long before it can complete.
const MIN_SHOW := 0.8
## How often step conditions are looked at (they scan items and fixtures).
const CHECK_EVERY := 0.2
## How often "first time" tips look for their moment.
const TIP_SCAN := 1.0
## Guests are this much more patient while the walkthrough holds the day.
const GUIDE_PATIENCE := 8.0

var world: GameWorld
## Tips are on for this restaurant (set from the new-game screen; off in
## tests and dev starts unless asked for).
var teach := false
## "" (none), "running" (the held part), "evening" (the rest waits for the
## evening), "done", "skipped".
var walk_state := ""
var chain := {}
## Per-step scratch space (cleared when a step starts).
var mem := {}
var guest: CustomerGroup
var real: CustomerGroup
## Unhappy guests since this tutorial started (for the walkout tip).
var walkouts := 0
var holding := false
## What every screen shows: {on, kind, id, topic, text, p, tg, ok}.
var view := {}

var _walk: Array = []
var _walk_i := -1
var _tips: Array = []
var _tip: Dictionary = {}
var _tip_i := -1
var _step: Dictionary = {}
var _entered := false
var _shown_t := 0.0
var _beat := 0.0
var _check_t := 0.0
var _scan_t := 0.0
var _events: Array = []
var _served := 0
var _here_seen := {}
var _menu_keep: Array[StringName] = []
var _menu_swapped := false
var _started := false
var _published := {}


func _ready() -> void:
	if world == null:
		world = get_parent().get_parent() as GameWorld
	Replicator.register_channel(&"guide", apply_shared)
	Net.register_request("guide_skip", func(_a: Array, _f: int): skip_walk())
	Events.order_served.connect(_on_served)
	Events.customer_left.connect(_on_left)


func _on_served(_r: StringName, _q: float, _p: Vector3) -> void:
	_served += 1


func _on_left(happy: bool, _p: Vector3) -> void:
	if not happy:
		walkouts += 1


func _exit_tree() -> void:
	_restore_menu()


# -----------------------------------------------------------------------------
# Starting
# -----------------------------------------------------------------------------

## Main, before GameWorld.start_new: the new-game screen's choices.
## "teach": tips on; "guide": the guided first day ("Show me how").
func prepare(setup: Dictionary) -> void:
	teach = bool(setup.get("teach", false)) or bool(setup.get("guide", false))
	walk_state = "running" if bool(setup.get("guide", false)) else ""


## GameWorld._after_start, on every peer (new game, loaded game or joined).
func on_started() -> void:
	_started = true
	if world.interaction and not world.interaction.acted.is_connected(_on_acted):
		world.interaction.acted.connect(_on_acted)
	if not Net.is_authority():
		return
	_tips = GuideScript.tips(self)
	if walk_state in ["running", "evening"]:
		_begin_walk(walk_state == "evening")


func _begin_walk(at_evening: bool) -> void:
	chain = GuideScript.teaching_chain(world)
	_walk = GuideScript.walkthrough(self)
	_walk_i = 0
	if at_evening:
		while _walk_i < _walk.size() and not (_walk[_walk_i] as Dictionary).has("when"):
			_walk_i += 1
	else:
		_hold(true)
	_entered = false
	_beat = 0.0


func _hold(on: bool) -> void:
	holding = on
	if world.day:
		world.day.held = on
	if world.stats:
		if on:
			world.stats.set_source(&"guide", {&"patience": {"mul": GUIDE_PATIENCE}})
		else:
			world.stats.clear_source(&"guide")


# -----------------------------------------------------------------------------
# Running (host)
# -----------------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	if not _started or world == null or world.day == null or not Net.is_authority():
		return
	if not _tip.is_empty() and teach and String(_tip["id"]) != "paper" and _beat <= 0.0 \
			and world.day.paper_pending() and not GuideMemory.has_seen("paper"):
		# The Morning Paper is up and needs its tip now: the other one waits.
		var id := String(_tip["id"])
		_here_seen.erase(id)
		GuideMemory.unsee(id)
		_tip = {}
		_tip_i = -1
		_entered = false
		_scan_t = 0.0
	if not _tip.is_empty():
		_run(delta, true)
	elif _walk_i >= 0 and _walk_i < _walk.size() and _walk_visible():
		_run(delta, false)
	else:
		_set_view({})
		if teach:
			_scan_t -= delta
			if _scan_t <= 0.0:
				_scan_t = TIP_SCAN
				_look_for_tip()


func _walk_visible() -> bool:
	var st: Dictionary = _walk[_walk_i]
	if _entered or _beat > 0.0:
		return true   # once a step is up, it stays until it's done
	if st.has("when") and not (st["when"] as Callable).call(self):
		if holding:
			_hold(false)
			walk_state = "evening"
		return false
	return true


## One frame of the current walkthrough step or tip step.
func _run(delta: float, tip: bool) -> void:
	if _beat > 0.0:
		_beat -= delta
		if _beat <= 0.0:
			_next(tip)
		return
	var list: Array = (_tip["steps"] as Array) if tip else _walk
	var i := _tip_i if tip else _walk_i
	if i < 0 or i >= list.size():
		_next(tip)
		return
	if not _entered:
		_step = list[i]
		_enter_step()
		if _step.has("skip") and (_step["skip"] as Callable).call(self):
			_entered = false
			_next(tip)
			return
	_shown_t += delta
	_check_t -= delta
	_swap_menu_for_order()
	if anyone_dashing():
		mem["dashed"] = true   # a dash is short: look every frame (players only)
	if _check_t > 0.0:
		return
	_check_t = CHECK_EVERY
	var done := false
	if _shown_t >= MIN_SHOW and _step.has("done"):
		done = (_step["done"] as Callable).call(self)
	if not done and _step.has("read") and _shown_t >= float(_step["read"]):
		done = true
	_publish_step(tip, false)
	if done:
		_publish_step(tip, true)
		_beat = BEAT
		Audio.play_ui(&"ui_confirm", -6.0)


func _enter_step() -> void:
	_entered = true
	mem = {}
	_events.clear()
	_served = 0
	_shown_t = 0.0
	_check_t = 0.0
	if _step.has("enter"):
		(_step["enter"] as Callable).call(self)


func _next(tip: bool) -> void:
	_entered = false
	_restore_menu()
	if tip:
		_tip_i += 1
		if _tip_i >= (_tip["steps"] as Array).size():
			_tip = {}
			_tip_i = -1
		return
	_walk_i += 1
	if _walk_i >= _walk.size():
		_finish_walk("done")


func _finish_walk(state: String) -> void:
	var was_holding := holding
	_restore_menu()
	_hold(false)
	walk_state = state
	_walk_i = -1
	GuideMemory.set_walk_state(state)
	_set_view({})
	if was_holding and world.day.phase == GameConst.Phase.SERVICE:
		Events.notify("The clock is running: have a great first day!", &"big", Pal.UI_GOOD)


## "I know this": the walkthrough stops for good (this restaurant and
## every new one), the day plays on normally.
func skip_walk() -> void:
	if not Net.is_authority():
		Net.request("guide_skip")
		return
	if walk_state in ["running", "evening"]:
		_finish_walk("skipped")


func walk_active() -> bool:
	var ws := walk_state if Net.is_authority() else String(view.get("ws", ""))
	return ws in ["running", "evening"]


func _look_for_tip() -> void:
	var modal := world.hud != null and world.hud.is_modal_open()
	# Only the paper's own tip may show over the Morning Paper.
	var paper_only := modal and world.hud.paper.visible and not (world.hud.results.visible or world.hud.catalog.visible or world.hud.pause_menu.visible)
	if modal and not paper_only:
		return
	for tdef in _tips:
		var id := String(tdef["id"])
		if paper_only and id != "paper":
			continue
		if _here_seen.has(id) or GuideMemory.has_seen(id):
			continue
		if (tdef["when"] as Callable).call(self):
			_here_seen[id] = true
			GuideMemory.mark_seen(id)
			_tip = tdef
			_tip_i = 0
			_entered = false
			_beat = 0.0
			return


## Host, tests: show tip `id` now (as if its moment had come).
func force_tip(id: String) -> bool:
	for tdef in _tips:
		if String(tdef["id"]) == id:
			_here_seen[id] = true
			GuideMemory.mark_seen(id)
			_tip = tdef
			_tip_i = 0
			_entered = false
			return true
	return false


func current_step_id() -> String:
	return String(_step.get("id", "")) if _entered and (not _tip.is_empty() or _walk_i >= 0) else ""


func walk_ids() -> Array:
	return _walk.map(func(s): return String(s["id"]))


# -----------------------------------------------------------------------------
# The shared view
# -----------------------------------------------------------------------------

func _publish_step(tip: bool, ok: bool) -> void:
	var text := String(_step.get("text", ""))
	if _step.has("wait") and not ok:
		var wt := String((_step["wait"] as Callable).call(self))
		if wt != "":
			text = wt
	var tg := {}
	if _step.has("target") and not ok:
		tg = _target_ref((_step["target"] as Callable).call(self))
	var p := 0.0
	if not tip and not _walk.is_empty():
		p = float(_walk_i) / float(_walk.size())
	_set_view({"on": true, "kind": "tip" if tip else "walk", "id": String(_step.get("id", "")),
		"topic": String(_step.get("topic", "")), "text": text, "p": snappedf(p, 0.01), "tg": tg, "ok": ok,
		"main": String(_step.get("text", "")), "hold": holding})


func _target_ref(t: Variant) -> Dictionary:
	if t is String and t == "tickets":
		return {"hud": "tickets"}
	if t is Vector3:
		return {"p": [t.x, t.y, t.z]}
	if t is Node and is_instance_valid(t) and (t as Node).get("net_id") != null:
		return {"e": int((t as Node).get("net_id"))}
	return {}


func _set_view(v: Dictionary) -> void:
	v["ws"] = walk_state   # other screens' pause menus offer "I know this" from it
	if v == _published:
		return
	_published = v.duplicate(true)
	view = v
	if world.replicator:
		world.replicator.publish(&"guide", v)
	_remember(v)
	changed.emit()


func apply_shared(d: Dictionary) -> void:
	if Net.is_authority():
		return
	view = d
	_remember(d)
	changed.emit()


## The tips log keeps every line the guide has shown (its main text, not
## the "wait" variants).
func _remember(v: Dictionary) -> void:
	if v.get("on", false) and not v.get("ok", false):
		GuideMemory.remember(String(v.get("id", "")), String(v.get("topic", "")), String(v.get("main", v.get("text", ""))))


## Where the marker is: a Node, a world point, the string "tickets", or null.
func target_of_view() -> Variant:
	var tg: Dictionary = view.get("tg", {})
	if tg.has("hud"):
		return String(tg["hud"])
	if tg.has("p"):
		var a: Array = tg["p"]
		return Vector3(a[0], a[1], a[2])
	if tg.has("e"):
		return world.get_entity(int(tg["e"]))
	return null


# -----------------------------------------------------------------------------
# Saves
# -----------------------------------------------------------------------------

func save_data() -> Dictionary:
	return {"teach": teach, "walk": walk_state}


## Saves from before the guide existed are real players' games: tips on.
func load_data(d: Dictionary) -> void:
	teach = bool(d.get("teach", true))
	walk_state = String(d.get("walk", ""))
	if not (walk_state in ["", "running", "evening", "done", "skipped"]):
		walk_state = ""


# -----------------------------------------------------------------------------
# What players did (host)
# -----------------------------------------------------------------------------

func _on_acted(p: Node, target: Node, verb: int, label: String) -> void:
	if not Net.is_authority():
		return
	var held: Item = p.held() if p and p.has_method("held") else null
	_events.push_back({"p": p, "t": target, "v": verb, "l": label, "h": held})
	if _events.size() > 60:
		_events.pop_front()


func acted_on(component: String, verb := -1, holds_crate := false) -> bool:
	for e in _events:
		var t = e["t"]
		if not (t is Fixture) or not is_instance_valid(t) or (t as Fixture).get_component(component) == null:
			continue
		if verb >= 0 and int(e["v"]) != verb:
			continue
		if holds_crate and not (e["h"] is CrateItem):
			continue
		return true
	return false


func acted_on_def(ids: Array, verb := -1) -> bool:
	for e in _events:
		var t = e["t"]
		if t is Fixture and is_instance_valid(t) and (t as Fixture).def.id in ids and (verb < 0 or int(e["v"]) == verb):
			return true
	return false


## A toss (true) or a ping (false) since the step began.
func saw_alt(toss: bool) -> bool:
	for e in _events:
		if int(e["v"]) == InteractionSystem.VERB_ALT and (String(e["l"]) == "Ping") != toss and String(e["l"]) != "Rotate":
			return true
	return false


## The same player picked something up with GRAB, then put it down with GRAB.
func picked_and_put_down() -> bool:
	var picked := {}
	for e in _events:
		if int(e["v"]) != GameConst.Verb.GRAB:
			continue
		var p = e["p"]
		if e["h"] != null:
			picked[p] = true
		elif picked.has(p):
			return true
	return false


func served_since() -> int:
	return _served


# -----------------------------------------------------------------------------
# Looking at the world (host; used by GuideScript's steps)
# -----------------------------------------------------------------------------

func mode() -> String:
	return world.location.supply_mode if world.location else "truck"


func positions() -> Dictionary:
	var out := {}
	for p in world.players():
		out[p] = (p as Node3D).global_position
	return out


func walked(dist: float) -> bool:
	var start: Dictionary = mem.get("start", {})
	for p in world.players():
		if not start.has(p):
			start[p] = (p as Node3D).global_position
			mem["start"] = start
		var a: Vector3 = start[p]
		var b: Vector3 = (p as Node3D).global_position
		if Vector2(b.x - a.x, b.z - a.z).length() >= dist:
			return true
	return false


func anyone_dashing() -> bool:
	for p in world.players():
		if (p as PlayerCharacter).is_dashing():
			return true
	return false


func either(a: Variant, b: Variant) -> Variant:
	return a if a != null else b


## The one of `nodes` nearest to any player (null if none).
func nearest(nodes: Array) -> Node:
	var best: Node = null
	var bd := INF
	var ps := world.players()
	for n in nodes:
		if not (n is Node3D) or not is_instance_valid(n):
			continue
		var pos := (n as Node3D).global_position
		for p in ps:
			var d := (p as Node3D).global_position.distance_squared_to(pos)
			if d < bd:
				bd = d
				best = n
		if ps.is_empty() and best == null:
			best = n
	return best


func fixtures(component: String) -> Array:
	var out := []
	for f in world.grid.all_fixtures():
		if (f as Fixture).get_component(component) and not (f as Fixture).lifted:
			out.push_back(f)
	return out


func fixtures_def(id: StringName) -> Array:
	var out := []
	for f in world.grid.fixtures_of(id):
		if not (f as Fixture).lifted:
			out.push_back(f)
	return out


## Planters that have something to grow for this menu.
func growing_planters() -> Array:
	return fixtures("Grower").filter(func(f): return not ((f as Fixture).get_component("Grower") as Grower).crops().is_empty())


func ripe_planters() -> Array:
	return growing_planters().filter(func(f): return ((f as Fixture).get_component("Grower") as Grower).stock > 0)


func cookers(heat: StringName) -> Array:
	var out := []
	for f in fixtures("Cooker"):
		if ((f as Fixture).get_component("Cooker") as Cooker).heat == heat:
			out.push_back(f)
	return out


## The cooker where `food` is cooking right now (the marker follows it).
func cooking_food(food: StringName) -> Node:
	for f in fixtures("Cooker"):
		var it := ((f as Fixture).get_component("Cooker") as Cooker).cooking_item()
		if it and it.def_id == food:
			return f
	return null


func loose_items() -> Array:
	return world.loose_items()


func all_crates() -> Array:
	return _crates().filter(func(c): return not ((c as Item).holder() is PlayerCharacter))


func _crates() -> Array:
	var out := []
	for it in world.items_in_world():
		if it is CrateItem and (it as CrateItem).count > 0:
			out.push_back(it)
	return out


static func _on_storage(c: Item) -> bool:
	var h := c.holder()
	return h is Fixture and (h as Fixture).def.category == "storage" and not c.is_cold()


## Crates lying on the floor (on the dock, or put down anywhere).
func loose_crates(chilled_only: bool) -> Array:
	var out := []
	for c in _crates():
		if (c as Item).holder() == null and (not chilled_only or (c as CrateItem).is_perishable()):
			out.push_back(c)
	return out


func crate_ids_on_shelves() -> Array:
	var out := []
	for c in _crates():
		if _on_storage(c):
			out.push_back(int(c.net_id))
	return out


func crate_newly_shelved() -> bool:
	var was: Array = mem.get("was", [])
	for c in _crates():
		if _on_storage(c) and not was.has(int(c.net_id)):
			return true
	return false


func warm_chilled_crates() -> Array:
	var out := []
	for c in _crates():
		if (c as CrateItem).is_perishable() and not (c as Item).is_cold():
			out.push_back(c)
	return out


func cold_crate_ids() -> Array:
	var out := []
	for c in _crates():
		if (c as CrateItem).is_perishable() and (c as Item).is_cold():
			out.push_back(int(c.net_id))
	return out


func crate_newly_cold() -> bool:
	var was: Array = mem.get("was", [])
	for c in _crates():
		if (c as CrateItem).is_perishable() and (c as Item).is_cold() and not was.has(int(c.net_id)):
			return true
	return false


func crates_of(item_id: StringName) -> Array:
	var out := []
	for c in _crates():
		if (c as CrateItem).content_id == item_id and not ((c as Item).holder() is PlayerCharacter):
			out.push_back(c)
	return out


## Crates holding what the teaching dish still needs (assemble step).
func crates_for_rest() -> Array:
	var out := []
	for id in chain.get("rest", []):
		var src := GuideScript._source(world, id)
		if not src.is_empty():
			out.append_array(crates_of(src["base"]))
	return out


func count_food(id: StringName) -> int:
	var n := 0
	for it in world.items_in_world():
		if it is FoodItem and (it as FoodItem).def_id == id:
			n += 1
	return n


func someone_holds(pred: Callable) -> bool:
	for p in world.players():
		var it: Item = (p as PlayerCharacter).held()
		if it and pred.call(it):
			return true
	return false


func dish_with(food: StringName) -> bool:
	for it in world.items_in_world():
		if it is DishItem and (it as DishItem).is_single() and not (it as DishItem).dirty and (it as DishItem).content_ids().has(food):
			return true
	return false


func dish_matching(recipe_id: StringName) -> bool:
	for it in world.items_in_world():
		if it is DishItem and not (it as DishItem).dirty:
			var r := RecipeManager.match_dish(it as DishItem)
			if r and r.id == recipe_id:
				return true
	return false


## A cup of `product` poured up to (at least) its perfect stage.
func poured(d: DishItem, product: StringName) -> bool:
	if d.dirty or not d.is_mug():
		return false
	var prof := Content.item(product).cook_profile if Content.item(product) else null
	for c in d.contents:
		if StringName(c["id"]) == product:
			return prof == null or prof.stage_index(float(c.get("ck", 0.0))) >= prof.perfect_stage
	return false


func washed() -> int:
	return int(world.day.stats.get("dishes_washed", 0))


func dirty_tables() -> Array:
	var out := []
	for f in fixtures("SeatingTable"):
		if ((f as Fixture).get_component("SeatingTable") as SeatingTable).has_dirty_dishes():
			out.push_back(f)
	return out


func dirty_on_tables() -> bool:
	return not dirty_tables().is_empty()


# --- The guide's guests ------------------------------------------------------

## The first guest: one person, very patient (the day is held).
func spawn_guest() -> void:
	if guest and world.customers.groups.has(guest):
		return
	var arch: CustomerArchetype = null
	if world.format and not world.format.archetypes.is_empty():
		arch = Content.archetype(world.format.archetypes[0])
	if arch == null:
		arch = Content.archetype(&"regular_folks")
	guest = world.customers.spawn_group(arch, true, Vector2i(-99999, 0), 1)


func guest_state() -> int:
	return group_state(guest)


func group_state(g: CustomerGroup) -> int:
	if g == null or not world.customers.groups.has(g):
		return CustomerGroup.State.GONE
	return g.state


func guest_spot() -> Node:
	return group_spot(guest)


## A group's table once seated, the first of them before that.
func group_spot(g: CustomerGroup) -> Node:
	if g == null or not world.customers.groups.has(g):
		return null
	if g.state >= CustomerGroup.State.SEATING and not g.tables.is_empty():
		return g.tables[0]
	return g.members[0] if not g.members.is_empty() else null


func guest_dish_ready() -> bool:
	if guest == null or not world.customers.groups.has(guest):
		return false
	var wanted := []
	for m in guest.members:
		for o in m.orders:
			if not o.get("served", false):
				wanted.push_back(Content.recipe(StringName(o["recipe"])))
	for it in world.items_in_world():
		if it is DishItem and not (it as DishItem).dirty and (it as DishItem).is_single():
			for r in wanted:
				if r and RecipeManager.satisfies(r, it as DishItem):
					return true
	return false


## The day's first planned group comes in now (still held: patient guests,
## no clock), for the "real table" step.
func call_real_table() -> void:
	var before := world.customers.groups.duplicate()
	world.customers.early_arrival()
	real = null
	for g in world.customers.groups:
		if not before.has(g):
			real = g


func real_gone() -> bool:
	return real == null or not world.customers.groups.has(real)


## While the guide's guest waits to order, the menu holds only the dish the
## player just practised: the first ticket is something they know how to
## make. Put back as soon as the order is taken (or the step ends).
func _swap_menu_for_order() -> void:
	var want := String(_step.get("id", "")) == "order" and not chain.is_empty() and guest_state() == CustomerGroup.State.READY
	if want and not _menu_swapped:
		_menu_keep = RecipeManager.menu.duplicate()
		var one: Array[StringName] = [StringName(chain["recipe"])]
		RecipeManager.menu = one
		_menu_swapped = true
	elif not want and _menu_swapped:
		_restore_menu()


func _restore_menu() -> void:
	if _menu_swapped:
		RecipeManager.menu = _menu_keep
		_menu_swapped = false


# --- Tip moments ---------------------------------------------------------------

func can_buy_upgrade() -> bool:
	if world.day.phase != GameConst.Phase.EVENING:
		return false
	for u in Content.upgrades.values():
		var ud := u as UpgradeDef
		if world.build.upgrade_offered(ud) and world.build.upgrade_lock_reason(ud) == "" and world.economy.can_afford(world.build.upgrade_price(ud)):
			return true
	return false


## (Dish and plans tips wait for an evening: the time for shopping.)
func can_learn_dish() -> bool:
	if world.day.phase != GameConst.Phase.EVENING or world.orders == null:
		return false
	for id in world.orders.all_dishes():
		if world.orders.learn_lock_reason(id) == "":
			return true
	return false


func can_buy_plans() -> bool:
	if world.day.phase != GameConst.Phase.EVENING:
		return false
	for b in Content.blueprints.values():
		var bd := b as BlueprintDef
		if world.build.blueprint_offered(bd) and world.build.blueprint_lock_reason(bd) == "" and world.economy.can_afford(bd.price):
			return true
	return false


func has_filter_part() -> bool:
	return not world.grid.fixtures_of(&"smart_arm").is_empty() or not world.grid.fixtures_of(&"sorter").is_empty()


func rent_due_today() -> bool:
	return world.career and world.career.rent_applies() and world.day.phase == GameConst.Phase.MORNING \
		and world.day.day > 1 and world.career.rent_day(world.day.day) == world.day.day


func hazard_warning() -> bool:
	var hz: PlaceHazards = world.disasters.hazards if world.disasters else null
	return hz != null and hz.phase == PlaceHazards.Phase.WARNING
