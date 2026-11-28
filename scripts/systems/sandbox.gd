class_name Sandbox
extends Node
## The Test Kitchen (spec 5.2): a place to try layouts and machines. Any
## place and restaurant type; every part, appliance, plan, upgrade and dish
## available and free; no rent, career, medals or closing time; guests only
## when you send them. Lives at GameWorld/Systems/Sandbox; in a normal game
## it does nothing (active = false).
##
## How it is done with the game's own rules rather than around them:
##   - the day is held (DayManager.held): no clock, no scheduled guests,
##     events or hazards, and the rating never moves;
##   - the calendar says day UNLOCK_DAY and the rating 5 stars, so every
##     day and star gate is open (Career ignores the rating here: no
##     milestones, no profile medals or cosmetics);
##   - money is topped up to BANK after every purchase (free);
##   - every plan is owned and every cookbook dish learned;
##   - building is allowed at any time (GameWorld.is_calm), and the doors
##     open for test tables and close again by themselves.
## It saves in its own slot (KITCHEN_SLOT), never over a restaurant, and a
## layout travels as a short text code (export_code / import_code).
## Commands come through the "sandbox" request, so any player in a co-op
## kitchen can use the tools; the host runs them.

const KITCHEN_SLOT := "kitchen"
const UNLOCK_DAY := 30
const BANK := 99999.0
const CODE_PREFIX := "MEC1."
## Longest layout code a request carries (in STRING_MAX pieces).
const CODE_PIECES := 40
const SPEEDS := [0.0, 1.0, 2.0, 4.0]

static var _prev_slot := ""

var world: GameWorld
var active := false
var speed := 1.0
## Test tables: [{g: CustomerGroup, dish: StringName (or &"" for any), auto: bool}]
var tests: Array = []
var _code := ""
var _base_scale := 1.0
var _poll := 0.0
var _empty_t := 0.0
var _save_t := -1.0
var _refilling := false
## The tools panel has the keyboard/gamepad focus (players don't move).
var modal := false


func _ready() -> void:
	if world == null:
		world = get_parent().get_parent() as GameWorld
	Replicator.register_channel(&"sandbox", apply_shared)
	Net.register_request("sandbox", _req, {"args": [TYPE_STRING], "extra": 2})
	Net.register_request("sandbox_code", _req_code, {"args": [TYPE_STRING], "extra": CODE_PIECES})
	Events.money_changed.connect(_on_money)
	Events.build_changed.connect(_on_build_changed)


func _exit_tree() -> void:
	if active:
		Engine.time_scale = _base_scale
		if GameWorld.current == null or GameWorld.current == world:
			restore_slot()


# -----------------------------------------------------------------------------
# Starting
# -----------------------------------------------------------------------------

## Main, before GameWorld.start_new.
func prepare(setup: Dictionary) -> void:
	active = String(setup.get("mode", "")) == "kitchen"
	_code = String(setup.get("code", ""))
	if active:
		use_kitchen_slot()


## The test kitchen saves in its own slot; the slot that was active before
## comes back when the title screen shows (restore_slot).
static func use_kitchen_slot() -> void:
	if Saves.active_slot != KITCHEN_SLOT:
		_prev_slot = Saves.active_slot
	Saves.active_slot = KITCHEN_SLOT


static func restore_slot() -> void:
	if Saves.active_slot == KITCHEN_SLOT and _prev_slot != "":
		Saves.active_slot = _prev_slot
		_prev_slot = ""


## Main menu: a kitchen is being opened or started (any path). Returns true
## if it was handled here.
static func has_saved_kitchen() -> bool:
	return Saves.has_save(KITCHEN_SLOT)


func on_started() -> void:
	if not active or not Net.is_authority():
		return
	_base_scale = Engine.time_scale
	world.day.held = true
	# After the world says it's ready (the cookbook resets its menu then).
	_setup.call_deferred()


func _setup() -> void:
	var d := world.day
	d.held = true
	d.day = UNLOCK_DAY
	if d.paper_pending():
		d.choose_headline(-1)
	if world.economy.reputation < 5.0:
		world.economy.change_reputation(5.0 - world.economy.reputation)
	_refill()
	for b in Content.sorted_values(Content.blueprints):
		var bd := b as BlueprintDef
		if world.build.blueprint_offered(bd) and not world.build.has_blueprint(bd.id):
			world.build.blueprints.push_back(bd.id)
	world.build._publish_purchases()
	world.build.purchases_changed.emit()
	# Every dish in the cookbook, as many on the menu as it takes.
	var om := world.orders
	for id in om.all_dishes():
		if not om.is_learned(id):
			om.learned.push_back(id)
	for id in om.all_dishes():
		if not om.is_active(id) and om.active.size() < om.menu_cap():
			om.active.push_back(id)
	om._menu_updated()
	if _code != "":
		_apply_code(_code)
		_code = ""
	stock_up()   # something of everything the whole cookbook needs
	_publish()


func save_data() -> Dictionary:
	return {"on": active}


func load_data(d: Dictionary) -> void:
	active = bool(d.get("on", false))
	if active:
		use_kitchen_slot()


func _publish() -> void:
	if world.replicator:
		world.replicator.publish(&"sandbox", {"on": active, "sp": speed})


func apply_shared(d: Dictionary) -> void:
	if Net.is_authority():
		return
	active = bool(d.get("on", false))
	speed = float(d.get("sp", 1.0))


## While the tools panel has the focus nobody's character moves.
func blocks_input() -> bool:
	return active and modal


# -----------------------------------------------------------------------------
# Free, always
# -----------------------------------------------------------------------------

func _on_money(_amount: float, _delta: float) -> void:
	if active and Net.is_authority() and world.economy and world.economy.money < BANK - 0.5 and not _refilling:
		_refilling = true
		_refill.call_deferred()


func _refill() -> void:
	_refilling = false
	if world.economy.money < BANK:
		world.economy.earn(BANK - world.economy.money, "Test kitchen")
		world.economy.ledger.clear()


func _fill_racks() -> void:
	for f in world.grid.all_fixtures():
		var r := (f as Fixture).get_component("DishRack") as DishRack
		if r and r.count < r.capacity:
			r.count = r.capacity
			(f as Fixture).mark_dirty()


# -----------------------------------------------------------------------------
# Running (host)
# -----------------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	if not active or not Net.is_authority() or world == null or world.day == null:
		return
	_poll -= delta
	if _poll <= 0.0:
		_poll = 0.25
		_order_for_tests()
	# The doors close again once every test guest has gone, so the kitchen
	# can save and the menu can change.
	if world.day.phase == GameConst.Phase.SERVICE and world.customers.active_groups() == 0:
		_empty_t += delta
		if _empty_t > 2.0:
			close_doors()
	else:
		_empty_t = 0.0
	if _save_t > 0.0:
		_save_t -= delta
		if _save_t <= 0.0 and world.day.phase == GameConst.Phase.MORNING:
			Saves.save_game(world)


func _on_build_changed() -> void:
	if active and Net.is_authority():
		_save_t = 4.0


## Test tables order the moment they're ready: a chosen dish, or anything.
func _order_for_tests() -> void:
	for e in tests.duplicate():
		var g: CustomerGroup = e["g"]
		if not world.customers.groups.has(g):
			tests.erase(e)
			continue
		if not e["auto"] or g.state != CustomerGroup.State.READY:
			continue
		var who: Node = world.players()[0] if not world.players().is_empty() else null
		var dish: StringName = e["dish"]
		if dish != &"" and Content.recipe(dish):
			var keep := RecipeManager.menu.duplicate()
			var one: Array[StringName] = [dish]
			RecipeManager.menu = one
			g.take_order(who)
			RecipeManager.menu = keep
		else:
			g.take_order(who)
		e["auto"] = false


func _open() -> void:
	if world.day.phase == GameConst.Phase.MORNING:
		world.day.open_restaurant()
	_empty_t = 0.0


## A test table: `arch` (guest type id, "" for the first this place has)
## ordering `dish` ("" lets them choose, and you take the order).
func send_table(arch: String, dish: String) -> CustomerGroup:
	var a := Content.archetype(StringName(arch)) if arch != "" else null
	if a == null:
		a = Content.archetype(world.format.archetypes[0]) if not world.format.archetypes.is_empty() else Content.archetype(&"regular_folks")
	_open()
	var g := world.customers.spawn_group(a, true)
	if g:
		tests.push_back({"g": g, "dish": StringName(dish), "auto": dish != ""})
		Events.notify("Test table: %s%s" % [a.display_name, (" ordering %s" % Content.recipe(StringName(dish)).display_name) if dish != "" and Content.recipe(StringName(dish)) else ""], &"info")
	return g


## Fills every free table with guests who order straight away.
func fill_tickets() -> int:
	_open()
	var free := 0
	for c in world.customers.clusters():
		if not (c["seats"] as Array).is_empty():
			free += 1
	free = maxi(free - world.customers.active_groups(), 0)
	var archs: Array = world.format.archetypes
	for i in free:
		var a := Content.archetype(archs[i % archs.size()]) if not archs.is_empty() else Content.archetype(&"regular_folks")
		var g := world.customers.spawn_group(a, true)
		if g:
			tests.push_back({"g": g, "dish": &"", "auto": true})
	if free > 0:
		Events.notify("%d test tables on their way" % free, &"info")
	return free


func close_doors() -> void:
	_empty_t = 0.0
	tests.clear()
	if world.day.phase == GameConst.Phase.MORNING:
		return
	world.customers.clear_all()
	world.day.set_phase_quietly(GameConst.Phase.MORNING)


## A crate of everything this kitchen uses, on the dock, free.
func stock_up() -> void:
	for s in Content.supplies_for(world.format):
		world.deliveries.drop_one({"supply": String((s as SupplyDef).id)})
	_fill_racks()


func set_speed(x: float) -> void:
	speed = clampf(x, 0.0, 4.0)
	Engine.time_scale = _base_scale * speed
	_publish()


func save_kitchen() -> bool:
	close_doors()
	var ok := Saves.save_game(world)
	Events.notify("Test kitchen saved" if ok else "Could not save the test kitchen", &"info" if ok else &"warning")
	return ok


func reset() -> void:
	world.get_tree().call_group.call_deferred(&"main", "restart_kitchen",
		{"location": String(world.location.id), "format": String(world.format.id), "mode": "kitchen"})


# -----------------------------------------------------------------------------
# Layout codes
# -----------------------------------------------------------------------------

## This kitchen as a short text code: the place, the restaurant type, the
## rooms built and every piece of furniture and machinery.
func export_code() -> String:
	var by_def := {}
	for f in world.grid.all_fixtures():
		var fx := f as Fixture
		if fx.def == null or fx.def.id == &"market_stall" or fx.lifted:
			continue
		var k := String(fx.def.id)
		if not by_def.has(k):
			by_def[k] = []
		(by_def[k] as Array).push_back("%d.%d.%d" % [fx.cell.x, fx.cell.y, posmod(fx.rot, 4)])
	var keys := by_def.keys()
	keys.sort()
	var parts := []
	for k in keys:
		parts.push_back("%s@%s" % [k, ",".join(by_def[k])])
	var d := {"l": String(world.location.id), "f": String(world.format.id),
		"x": world.grid.built_expansions.map(func(e): return String(e)), "p": ";".join(parts)}
	return encode(d)


static func encode(d: Dictionary) -> String:
	var raw := JSON.stringify(d).to_utf8_buffer()
	var packed := raw.compress(FileAccess.COMPRESSION_DEFLATE)
	var b := Marshalls.raw_to_base64(packed).replace("+", "-").replace("/", "_").replace("=", "")
	return CODE_PREFIX + str(raw.size()) + "." + b


## {} if the code isn't one of ours or is damaged.
static func decode(code: String) -> Dictionary:
	var c := code.strip_edges().replace(" ", "").replace("\n", "")
	if not c.begins_with(CODE_PREFIX):
		return {}
	c = c.substr(CODE_PREFIX.length())
	var dot := c.find(".")
	if dot <= 0 or not c.substr(0, dot).is_valid_int():
		return {}
	var size := int(c.substr(0, dot))
	if size <= 0 or size > 200000:
		return {}
	var b := c.substr(dot + 1).replace("-", "+").replace("_", "/")
	while b.length() % 4 != 0:
		b += "="
	var packed := Marshalls.base64_to_raw(b)
	if packed.is_empty():
		return {}
	var raw := packed.decompress(size, FileAccess.COMPRESSION_DEFLATE)
	if raw.size() != size:
		return {}
	var d = JSON.parse_string(raw.get_string_from_utf8())
	if not (d is Dictionary) or not Content.locations.has(StringName(String(d.get("l", "")))) or not Content.formats.has(StringName(String(d.get("f", "")))):
		return {}
	return d


## Opens a fresh kitchen built from `code`. False if the code is no good.
func import_code(code: String) -> bool:
	var d := decode(code)
	if d.is_empty():
		Events.notify("That layout code doesn't work. Check it was copied whole.", &"warning")
		return false
	world.get_tree().call_group.call_deferred(&"main", "restart_kitchen",
		{"location": String(d["l"]), "format": String(d["f"]), "mode": "kitchen", "code": code.strip_edges()})
	return true


## A new kitchen's layout from a code: rooms first, then every fixture where
## the code says (anything that doesn't fit is left out).
func _apply_code(code: String) -> void:
	var d := decode(code)
	if d.is_empty():
		return
	for e in d.get("x", []):
		var id := StringName(String(e))
		if Content.expansions.has(id) and not (id in world.grid.built_expansions):
			world.build.buy_expansion(id)
	for f in world.grid.all_fixtures().duplicate():
		if (f as Fixture).def.id != &"market_stall":
			world.despawn(f)
	var placed := 0
	for part in String(d.get("p", "")).split(";", false):
		var at := part.find("@")
		if at <= 0:
			continue
		var fd := Content.fixture(StringName(part.substr(0, at)))
		if fd == null:
			continue
		for spot in part.substr(at + 1).split(",", false):
			var n := spot.split(".")
			if n.size() != 3:
				continue
			var cell := Vector2i(int(n[0]), int(n[1]))
			if world.grid.can_place(cell, fd):
				if world.spawn_fixture(fd.id, cell, int(n[2])):
					placed += 1
	world.customers.mark_tables_dirty()
	_refill()
	Events.notify("Kitchen built from a code: %d pieces" % placed, &"info")


# -----------------------------------------------------------------------------
# Requests (any player; the host runs them)
# -----------------------------------------------------------------------------

## Every peer's tools panel calls this.
func command(cmd: String, a := "", b := "") -> void:
	Net.request("sandbox", [cmd, a, b])


func send_code(code: String) -> void:
	var pieces := [str(code.length())]
	var c := code.strip_edges()
	while c != "" and pieces.size() <= CODE_PIECES:
		pieces.push_back(c.left(Net.STRING_MAX))
		c = c.substr(Net.STRING_MAX)
	Net.request("sandbox_code", pieces)


func _req(a: Array, _from: int) -> void:
	if not active:
		return
	var arg1 := String(a[1]) if a.size() > 1 else ""
	var arg2 := String(a[2]) if a.size() > 2 else ""
	match String(a[0]):
		"table": send_table(arg1, arg2)
		"fill": fill_tickets()
		"close": close_doors()
		"stock": stock_up()
		"speed": set_speed(float(arg1))
		"save": save_kitchen()
		"reset": reset()


func _req_code(a: Array, _from: int) -> void:
	if not active:
		return
	var code := ""
	for i in range(1, a.size()):
		code += String(a[i])
	import_code(code)


# -----------------------------------------------------------------------------
# The HUD in a test kitchen
# -----------------------------------------------------------------------------

## HUD._process: the clock card and the money say what this is.
static func dress_hud(hud: HUD) -> void:
	var w := hud.world
	if w == null or w.sandbox == null or not w.sandbox.active:
		return
	hud._day_label.text = "TEST"
	hud._clock_label.text = "KITCHEN"
	hud._phase_label.text = "Doors open: test guests" if w.day.phase == GameConst.Phase.SERVICE else "Building: everything is free"
	hud._money_label.text = "Free"
