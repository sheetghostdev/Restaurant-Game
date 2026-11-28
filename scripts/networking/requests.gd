class_name NetRequests
extends RefCounted
## The built-in UI requests (catalog, supplies, results, Tour, saves, debug),
## registered with Net in one place. Each handler runs on the host only, after
## Net has checked the sender, the phase and the argument types; handlers
## still check ids against the content and clamp every number.
##
## New systems register their own requests in their own _ready() with
## Net.register_request (see docs/dev/SPEC_1_0.md, contract 3.2).

const RUSH_MAX := 9            ## crates per rush order
const STANDING_STEP := 9       ## largest +/- change to a standing order
const DEBUG_NUMBER := 100000.0 ## debug commands' numbers are clamped to ±this

var net: Node


func register_all(n: Node) -> void:
	net = n
	var S := TYPE_STRING
	var I := TYPE_INT
	var B := TYPE_BOOL
	n.register_request("buy_fixture", _buy_fixture, {"args": [S]})
	n.register_request("call_rep", _call_rep)
	n.register_request("buy_upgrade", _buy_upgrade, {"args": [S]})
	n.register_request("buy_blueprint", _buy_blueprint, {"args": [S]})
	n.register_request("buy_expansion", _buy_expansion, {"args": [S]})
	n.register_request("hire", _hire, {"args": [S]})
	n.register_request("dismiss", _dismiss, {"args": [I]})
	n.register_request("rush_order", _rush_order, {"args": [S, I]})
	n.register_request("standing", _standing, {"args": [S, I]})
	n.register_request("auto_order", _auto_order, {"args": [S, B]})
	n.register_request("strike", _strike, {"args": [S, B]})
	n.register_request("continue_results", _continue_results, {"phases": [GameConst.Phase.RESULTS]})
	n.register_request("headline", _headline, {"args": [I], "phases": [GameConst.Phase.MORNING]})
	# Session-wide or destructive: the host decides.
	n.register_request("tour_next", _tour_next, {"host_only": true, "phases": [GameConst.Phase.RESULTS]})
	n.register_request("tour_end", _tour_end, {"host_only": true, "phases": [GameConst.Phase.RESULTS]})
	n.register_request("save", _save, {"host_only": true})
	if n.dev_tools_enabled():
		n.register_request("debug", _debug, {"args": [S], "extra": 2, "host_only": true})


## Host: shared state that only exists for clients' screens, refreshed right
## before a late-join snapshot.
func refresh_shared(w: GameWorld) -> void:
	publish_upgrades(w)


## Upgrade levels and plans owned, so clients' catalogs match the host's.
## (BuildManager also publishes after every purchase.)
static func publish_upgrades(w: GameWorld) -> void:
	if w == null or w.build == null:
		return
	w.build._publish_purchases()


func _w() -> GameWorld:
	return GameWorld.current


func _buy_fixture(a: Array, _from: int) -> void:
	if Content.fixture(StringName(a[0])):
		_w().build.buy_fixture(StringName(a[0]))


func _call_rep(_a: Array, _from: int) -> void:
	_w().build.call_rep()


func _buy_upgrade(a: Array, _from: int) -> void:
	var id := StringName(a[0])
	if Content.upgrades.has(id):
		_w().build.buy_upgrade(id)


func _buy_blueprint(a: Array, _from: int) -> void:
	var id := StringName(a[0])
	if Content.blueprints.has(id):
		_w().build.buy_blueprint(id)


func _buy_expansion(a: Array, _from: int) -> void:
	if Content.expansions.has(StringName(a[0])):
		_w().build.buy_expansion(StringName(a[0]))


func _hire(a: Array, _from: int) -> void:
	if Content.staff.has(StringName(a[0])):
		_w().staff.hire(StringName(a[0]))


func _dismiss(a: Array, _from: int) -> void:
	var wk := _w().get_entity(int(a[0])) as Worker
	if wk:
		_w().staff.dismiss(wk)


func _rush_order(a: Array, _from: int) -> void:
	var n := int(a[1])
	if n < 1 or Content.supply(StringName(a[0])) == null:
		return
	_w().deliveries.rush_order(StringName(a[0]), mini(n, RUSH_MAX))


func _standing(a: Array, _from: int) -> void:
	if Content.supply(StringName(a[0])):
		_w().deliveries.adjust_order(StringName(a[0]), clampi(int(a[1]), -STANDING_STEP, STANDING_STEP))


func _auto_order(a: Array, _from: int) -> void:
	if Content.supply(StringName(a[0])):
		_w().deliveries.set_auto(StringName(a[0]), bool(a[1]))


func _strike(a: Array, _from: int) -> void:
	if Content.item(StringName(a[0])):
		_w().orders.set_struck(StringName(a[0]), bool(a[1]))


func _continue_results(_a: Array, _from: int) -> void:
	_w().day.continue_from_results()


func _headline(a: Array, _from: int) -> void:
	_w().day.choose_headline(clampi(int(a[0]), -1, 9))


func _tour_verdict() -> String:
	var w := _w()
	if w.tour.is_empty():
		return ""
	return String((w.day.last_results.get("tour", {}) as Dictionary).get("verdict", ""))


func _tour_next(_a: Array, _from: int) -> void:
	if _tour_verdict() == "franchised":
		net.get_tree().call_group.call_deferred(&"main", "start_next_leg")


func _tour_end(_a: Array, _from: int) -> void:
	if Tour.is_over(_tour_verdict()):
		net.get_tree().call_group.call_deferred(&"main", "end_tour")


func _save(_a: Array, _from: int) -> void:
	Saves.save_game(_w())


func _debug(a: Array, _from: int) -> void:
	var rest := []
	for v in a.slice(1):
		if v is int:
			rest.push_back(clampi(v, -int(DEBUG_NUMBER), int(DEBUG_NUMBER)))
		elif v is float:
			rest.push_back(clampf(v, -DEBUG_NUMBER, DEBUG_NUMBER))
		else:
			rest.push_back(v)
	_w().debug_command(String(a[0]), rest)
