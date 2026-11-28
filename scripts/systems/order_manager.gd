class_name OrderManager
extends Node
## Active order tickets. The authority keeps the canonical list; a compact
## ticket list is replicated to clients for the HUD rail.

var world: GameWorld
var orders: Array = []      ## server: [{id, group, member, recipe, extras, table, created}]
var tickets: Array = []     ## all peers: [{id, recipe, extras, table, patience}]
var struck := {}            ## raw ingredient id -> true: crossed off the menu board
var _next := 1
var _sync_t := 0.0

## The cookbook (docs/dev/MENUS.md): dishes this restaurant knows, and the
## ones on today's menu. Host-owned, saved, and published on "cookbook".
var learned: Array[StringName] = []
var active: Array[StringName] = []
var _menu_loaded := false

signal menu_changed

## Each dish on the menu beyond the restaurant's starters brings this many
## more guests (menu_appeal) and raises every bill by this much (menu_spend).
const APPEAL_PER_DISH := 0.06
const SPEND_PER_DISH := 0.03


func _ready() -> void:
	world = get_parent().get_parent() as GameWorld
	Net.register_request("learn_dish", _req_learn, {"args": [TYPE_STRING]})
	Net.register_request("menu_dish", _req_menu, {"args": [TYPE_STRING, TYPE_BOOL]})
	Replicator.register_channel(&"cookbook", func(d: Dictionary):
		if GameWorld.current:
			GameWorld.current.orders.apply_shared_cookbook(d))
	Events.world_ready.connect(_on_world_ready)


func add_order(g: CustomerGroup, m: Customer, order: Dictionary) -> void:
	var table := 0
	if m.seat_table:
		var st := m.seat_table.get_component("SeatingTable") as SeatingTable
		table = st.number if st else 0
	orders.push_back({"id": _next, "group": g, "member": m, "recipe": order["recipe"], "extras": order.get("extras", []), "table": table, "created": world.day.elapsed, "round": int(order.get("round", 1))})
	_next += 1
	_publish()


func mark_served(m: Customer, order: Dictionary) -> void:
	for i in orders.size():
		var o: Dictionary = orders[i]
		if o["member"] == m and o["recipe"] == order["recipe"] and o.get("extras", []) == order.get("extras", []):
			orders.remove_at(i)
			break
	_publish()


func cancel_group(g: CustomerGroup) -> void:
	var n := 0
	for i in range(orders.size() - 1, -1, -1):
		if orders[i]["group"] == g:
			orders.remove_at(i)
			n += 1
	if n > 0:
		world.day.stats_add(&"orders_missed", n)
	_publish()


func clear() -> void:
	orders.clear()
	_publish()


func pending_count(recipe: StringName = &"") -> int:
	if recipe == &"":
		return tickets.size()
	var n := 0
	for t in tickets:
		if StringName(t["recipe"]) == recipe:
			n += 1
	return n


func _physics_process(delta: float) -> void:
	if not Net.is_authority() or world == null:
		return
	_sync_t -= delta
	if _sync_t <= 0.0:
		_sync_t = 0.5
		_publish()


func _publish() -> void:
	if not Net.is_authority():
		return
	var out := []
	for o in orders:
		var g: CustomerGroup = o["group"]
		var ex := []
		for e in o.get("extras", []):
			ex.push_back(String(e))
		out.push_back({
			"id": o["id"],
			"recipe": String(o["recipe"]),
			"extras": ex,
			"table": o["table"],
			"patience": snappedf(g.patience if g else 1.0, 0.02),
			"round": int(o.get("round", 1)),
		})
	tickets = out
	if world.replicator:
		world.replicator.publish(&"orders", {"t": out})
	Events.orders_changed.emit()


func apply_shared(d: Dictionary) -> void:
	tickets = d.get("t", [])
	Events.orders_changed.emit()


# -----------------------------------------------------------------------------
# Menu board: ingredients crossed off the menu
# -----------------------------------------------------------------------------

func is_struck(ingredient: StringName) -> bool:
	return struck.has(ingredient)


## True if any required component of `r` comes from a struck ingredient.
func recipe_blocked(r: RecipeDef) -> bool:
	for c in r.required:
		for b in Content.base_ingredients(c):
			if struck.has(b):
				return true
	return false


func set_struck(ingredient: StringName, on: bool) -> void:
	if on:
		struck[ingredient] = true
	else:
		struck.erase(ingredient)
	_publish_menu()
	Events.notify(("%s crossed off the menu" if on else "%s back on the menu") % Content.display_name(ingredient), &"info")


func _publish_menu() -> void:
	var out := []
	for k in struck:
		out.push_back(String(k))
	if world and world.replicator:
		world.replicator.publish(&"menu", {"s": out})
	Events.orders_changed.emit()


func apply_shared_menu(d: Dictionary) -> void:
	struck.clear()
	for k in d.get("s", []):
		struck[StringName(k)] = true
	Events.orders_changed.emit()


func save_menu() -> Dictionary:
	var out := []
	for k in struck:
		out.push_back(String(k))
	return {"struck": out}


func load_menu(d: Dictionary) -> void:
	struck.clear()
	for k in d.get("struck", []):
		struck[StringName(k)] = true
	_publish_menu()


# -----------------------------------------------------------------------------
# Cookbook: learning dishes and choosing the menu
# -----------------------------------------------------------------------------

## The restaurant's starter menu: known from day one, always on the menu.
func starters() -> Array[StringName]:
	var out: Array[StringName] = []
	if world and world.format:
		out.assign(world.format.menu)
	return out


func is_starter(id: StringName) -> bool:
	return starters().has(id)


## Every dish this kind of restaurant can ever serve: starters, then the
## cookbook in its listed order.
func all_dishes() -> Array[StringName]:
	var out: Array[StringName] = starters()
	if world and world.format:
		for id in world.format.cookbook:
			if not out.has(id) and Content.recipe(id):
				out.push_back(id)
	return out


func is_learned(id: StringName) -> bool:
	return learned.has(id) or is_starter(id)


func is_active(id: StringName) -> bool:
	return active.has(id)


func menu_cap() -> int:
	return maxi(world.format.menu_cap if world and world.format else 8, starters().size())


## Dishes on the menu beyond the starters.
func extra_dishes() -> int:
	var n := 0
	for id in active:
		if not is_starter(id):
			n += 1
	return n


## Why `id` can't be learned yet ("" when it can).
func learn_lock_reason(id: StringName) -> String:
	var r := Content.recipe(id)
	if r == null or not all_dishes().has(id):
		return "Not in this cookbook"
	if is_learned(id):
		return "Already learned"
	if world.day and r.unlock_day > world.day.day:
		return "From day %d" % r.unlock_day
	if r.learn_stars > 0.0 and world.economy.reputation < r.learn_stars - 0.001:
		return "Needs %s" % BuildManager.stars_text(r.learn_stars)
	if world.economy.money < r.learn_price:
		return "Not enough money"
	return ""


## Why `id` can't go on (or come off) the menu ("" when it can).
func menu_lock_reason(id: StringName, on: bool) -> String:
	if not is_learned(id):
		return "Learn it first"
	if not on and is_starter(id):
		return "Starters stay on the menu"
	if on and not active.has(id) and active.size() >= menu_cap():
		return "The menu is full (%d dishes)" % menu_cap()
	if world.day and world.day.phase in [GameConst.Phase.SERVICE, GameConst.Phase.CLOSING]:
		return "Change the menu before opening"
	return ""


## Host: buys a dish into the cookbook and puts it on the menu if there's room.
func learn(id: StringName) -> bool:
	if not Net.is_authority() or learn_lock_reason(id) != "":
		return false
	var r := Content.recipe(id)
	if r.learn_price > 0.0 and not world.economy.spend(r.learn_price, "Recipe: %s" % r.display_name):
		return false
	learned.push_back(id)
	if menu_lock_reason(id, true) == "":
		active.push_back(id)
	Events.notify("Learned %s" % r.display_name, &"good")
	_menu_updated()
	return true


## Host: puts a learned dish on the menu or takes it off.
func set_on_menu(id: StringName, on: bool) -> bool:
	if not Net.is_authority() or is_active(id) == on or menu_lock_reason(id, on) != "":
		return false
	if on:
		active.push_back(id)
	else:
		active.erase(id)
	_menu_updated()
	return true


func _req_learn(a: Array, _from: int) -> void:
	learn(StringName(a[0]))


func _req_menu(a: Array, _from: int) -> void:
	set_on_menu(StringName(a[0]), bool(a[1]))


## A fresh restaurant (or an old save without a cookbook): the starter menu.
func reset_menu() -> void:
	learned.clear()
	active = starters()
	_menu_updated()


func _on_world_ready(w: Node) -> void:
	if w != world:
		return
	if Net.is_authority() and not _menu_loaded:
		reset_menu()
	elif Net.is_authority():
		_menu_updated()
	else:
		_apply_menu()


## Keeps the menu in its listed order (starters, then the cookbook), applies
## it to recipe matching and the stats, and tells everyone.
func _menu_updated() -> void:
	var order := all_dishes()
	active.sort_custom(func(a, b): return order.find(a) < order.find(b))
	_apply_menu()
	if Net.is_authority() and world and world.replicator:
		world.replicator.publish(&"cookbook", _cookbook_data())


func _apply_menu() -> void:
	if world == null or world.format == null:
		return
	RecipeManager.menu_format = world.format.id
	RecipeManager.menu = active.duplicate() if not active.is_empty() else starters()
	if Net.is_authority() and world.stats:
		var n := extra_dishes()
		if n == 0:
			world.stats.clear_source(&"menu:cookbook")
		else:
			world.stats.set_source(&"menu:cookbook", {
				&"menu_appeal": {"mul": 1.0 + APPEAL_PER_DISH * n},
				&"menu_spend": {"mul": 1.0 + SPEND_PER_DISH * n}})
	menu_changed.emit()
	Events.orders_changed.emit()


func _cookbook_data() -> Dictionary:
	return {"l": learned.map(func(x): return String(x)), "a": active.map(func(x): return String(x))}


func apply_shared_cookbook(d: Dictionary) -> void:
	learned.clear()
	for x in d.get("l", []):
		learned.push_back(StringName(x))
	active.clear()
	for x in d.get("a", []):
		active.push_back(StringName(x))
	_apply_menu()


## Saved under "Orders" (contract 3.1): what's learned and what's on.
func save_data() -> Dictionary:
	return _cookbook_data()


## Accepts {} and old saves (the starter menu); skips dishes this version
## doesn't have.
func load_data(d: Dictionary) -> void:
	learned.clear()
	active.clear()
	if not d.has("a"):
		_menu_loaded = false
		return
	_menu_loaded = true
	var all := all_dishes()
	for x in d.get("l", []):
		var id := StringName(x)
		if all.has(id) and not is_starter(id) and not learned.has(id):
			learned.push_back(id)
		elif not all.has(id):
			push_warning("Cookbook: unknown dish %s skipped" % x)
	active = starters()
	for x in d.get("a", []):
		var id2 := StringName(x)
		if is_learned(id2) and not active.has(id2) and active.size() < menu_cap():
			active.push_back(id2)
	_menu_updated()
