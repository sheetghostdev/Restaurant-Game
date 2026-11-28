class_name Stats
extends Node
## Named numbers that upgrades (and later machine parts, places and stories)
## change: "how much faster do belts run?", "how much less do supplies cost?".
##
## Systems keep their own base numbers and multiply them by `mul(&"stat")`
## (default 1.0) or add `add(&"stat")` (default 0.0). Each change comes from a
## named source (`upgrade:belt_gearbox`, `paper`, ...) so it can be replaced or
## removed without touching the others. Multipliers from different sources
## multiply; additions add.
##
## Stats are derived state: the host rebuilds them from what is owned (see
## BuildManager) after a load, and publishes them so clients read the same
## numbers. They are never saved. Every stat name is listed in
## docs/dev/STATS.md.

signal changed

## source id -> {stat: {"mul": float, "add": float}}
var sources := {}
var _mul := {}
var _add := {}
var world: GameWorld


func _ready() -> void:
	world = get_parent().get_parent() as GameWorld


## How much `stat` is multiplied by (1.0 when nothing changes it).
func mul(stat: StringName) -> float:
	return float(_mul.get(stat, 1.0))


## How much is added to `stat` (0.0 when nothing changes it).
func add(stat: StringName) -> float:
	return float(_add.get(stat, 0.0))


## `stat`'s multiplier for whoever asks, even with no world (icon previews,
## the model gallery): systems can call this without checking first.
static func mul_of(w: GameWorld, stat: StringName) -> float:
	return w.stats.mul(stat) if w != null and w.stats != null else 1.0


static func add_of(w: GameWorld, stat: StringName) -> float:
	return w.stats.add(stat) if w != null and w.stats != null else 0.0


## Sets (or replaces) everything one source does:
## `{&"belt_speed": {"mul": 1.2}, &"bin_capacity": {"add": 4}}`.
func set_source(source_id: StringName, effects: Dictionary) -> void:
	var clean := {}
	for k in effects:
		var e = effects[k]
		if not (e is Dictionary):
			continue
		var entry := {}
		if (e as Dictionary).has("mul"):
			entry["mul"] = float(e["mul"])
		if (e as Dictionary).has("add"):
			entry["add"] = float(e["add"])
		if not entry.is_empty():
			clean[StringName(k)] = entry
	if clean.is_empty():
		clear_source(source_id)
		return
	if sources.get(source_id) == clean:
		return
	sources[source_id] = clean
	_recompute()


func clear_source(source_id: StringName) -> void:
	if sources.erase(source_id):
		_recompute()


## Removes every source whose id starts with `prefix` ("upgrade:").
func clear_sources(prefix: String) -> void:
	var gone := false
	for k in sources.keys():
		if String(k).begins_with(prefix):
			sources.erase(k)
			gone = true
	if gone:
		_recompute()


func has_source(source_id: StringName) -> bool:
	return sources.has(source_id)


func _recompute() -> void:
	_combine()
	_publish()
	changed.emit()


## Multipliers from every source multiply; additions add up.
func _combine() -> void:
	_mul.clear()
	_add.clear()
	for sid in sources:
		var fx: Dictionary = sources[sid]
		for stat in fx:
			var e: Dictionary = fx[stat]
			if e.has("mul"):
				_mul[stat] = float(_mul.get(stat, 1.0)) * float(e["mul"])
			if e.has("add"):
				_add[stat] = float(_add.get(stat, 0.0)) + float(e["add"])


# -----------------------------------------------------------------------------
# Network
# -----------------------------------------------------------------------------

func _publish() -> void:
	if world and world.replicator and Net.is_authority():
		world.replicator.publish(&"stats", {"s": _to_wire()})


func _to_wire() -> Dictionary:
	var out := {}
	for sid in sources:
		var fx := {}
		for stat in sources[sid]:
			fx[String(stat)] = (sources[sid][stat] as Dictionary).duplicate()
		out[String(sid)] = fx
	return out


## Client: the host's sources, replacing ours.
func apply_shared(d: Dictionary) -> void:
	sources.clear()
	var s: Dictionary = d.get("s", {})
	for sid in s:
		var fx := {}
		for stat in s[sid]:
			var e: Dictionary = s[sid][stat]
			var entry := {}
			for key in ["mul", "add"]:
				if e.has(key):
					entry[key] = float(e[key])
			fx[StringName(stat)] = entry
		sources[StringName(sid)] = fx
	_combine()
	changed.emit()


# -----------------------------------------------------------------------------
# Plain words
# -----------------------------------------------------------------------------

## What each stat means, for the catalog: [words when it goes up, words when
## it goes down]. "%s" becomes "20%" (multipliers) or "4" (additions).
## Add a line here when you add a stat (and one in docs/dev/STATS.md).
const WORDS := {
	&"cook_speed": ["food cooks %s faster", "food cooks %s slower"],
	&"chop_speed": ["chopping is %s faster", "chopping is %s slower"],
	&"wash_speed": ["washing up is %s faster", "washing up is %s slower"],
	&"patience": ["guests wait %s longer", "guests wait %s less"],
	&"tips": ["tips are %s bigger", "tips are %s smaller"],
	&"eat_speed": ["guests eat %s faster", "guests eat %s slower"],
	&"mess": ["guests make %s more mess", "guests make %s less mess"],
	&"supply_price": ["supplies cost %s more", "supplies cost %s less"],
	&"rush_markup": ["rush orders cost %s more on top", "the rush surcharge is %s lower"],
	&"spoil_rate": ["food spoils %s faster", "food spoils %s slower"],
	&"fire_spread": ["fires spread %s faster", "fires spread %s slower"],
	&"repair_speed": ["repairs are %s faster", "repairs are %s slower"],
	&"bin_capacity": ["bins hold %s more", "bins hold %s less"],
	&"staff_speed": ["staff work and walk %s faster", "staff work and walk %s slower"],
	&"staff_wage": ["wages are %s higher", "wages are %s lower"],
	&"belt_speed": ["belts run %s faster", "belts run %s slower"],
	&"arm_speed": ["grabber arms move %s faster", "grabber arms move %s slower"],
	&"auto_chop_speed": ["auto-choppers work %s faster", "auto-choppers work %s slower"],
	&"player_speed": ["you move %s faster", "you move %s slower"],
	&"guests": ["%s more guests", "%s fewer guests"],   # hook: P1
	&"rep_loss": ["walkouts cost %s more", "walkouts cost %s less"],   # hook: P1
	&"truck_delay": ["traffic holds deliveries up %s longer", "traffic holds deliveries up %s less"],  # hook: L1
	&"power_dip": ["power dips last %s longer", "power dips last %s less"],  # hook: L1
	&"tunnel_dark": ["tunnels are %s darker", "tunnels are %s less dark"],  # hook: L1
	&"track_rough": ["rough track rattles %s more", "rough track rattles %s less"],  # hook: L1
	&"gravity_drift": ["things drift %s further", "things drift %s less"],  # hook: L1
	&"flare_pause": ["solar flares stop things %s longer", "solar flares stop things %s less"],  # hook: L1
	# Package U1 (the full upgrade tree).
	&"mix_speed": ["whisking and blending is %s faster", "whisking and blending is %s slower"],
	&"rack_capacity": ["racks hold %s more dishes", "racks hold %s fewer dishes"],
	&"staff_walk": ["staff walk %s faster", "staff walk %s slower"],
	&"skill_server": ["waiters work %s faster", "waiters work %s slower"],
	&"skill_busser": ["bussers work %s faster", "bussers work %s slower"],
	&"skill_stocker": ["stockers work %s faster", "stockers work %s slower"],
	&"skill_dishwasher": ["dish hands work %s faster", "dish hands work %s slower"],
	&"queue_patience": ["guests at the door wait %s longer", "guests at the door wait %s less"],
	&"pad_penalty": ["the order-pad tip penalty is %s bigger", "the order-pad tip penalty is %s smaller"],
	&"pad_delay": ["order pads take %s longer to fill in", "order pads are filled in %s sooner"],
	&"dessert_chance": ["%s more guests want dessert", "%s fewer guests want dessert"],
	&"menu_spend": ["dishes sell for %s more", "dishes sell for %s less"],
	&"menu_appeal": ["%s more guests come for the menu", "%s fewer guests come for the menu"],
	&"rush_delay": ["rush orders take %s longer", "rush orders arrive %s sooner"],
	&"order_limit": ["you can order %s more crates of each food", "you can order %s fewer crates of each food"],
	&"deal_slots": ["supplier deals a day: %s more", "supplier deals a day: %s fewer"],
	&"market_price": ["market stalls charge %s more", "market stalls charge %s less"],
	&"printer_price": ["the food printer costs %s more", "the food printer costs %s less"],
	&"grow_speed": ["plants grow %s faster", "plants grow %s slower"],
	&"rent": ["rent is %s higher", "rent is %s lower"],
	&"build_cost": ["building costs %s more", "building costs %s less"],
	&"equip_price": ["equipment costs %s more", "equipment costs %s less"],
	&"decor": ["decor works %s harder", "decor works %s less"],
	&"hopper_empties": ["hoppers stack %s more empty crates", "hoppers stack %s fewer empty crates"],
	&"dispenser_capacity": ["dispensers hold %s more dishes", "dispensers hold %s fewer dishes"],
	&"pass_hold": ["the heated pass keeps food fresh %s longer", "the heated pass keeps food fresh %s less"],
	&"assembler_speed": ["assemblers work %s faster", "assemblers work %s slower"],
	&"valve_slack": ["order valves send %s more ahead of the tickets", "order valves send %s fewer ahead of the tickets"],
	&"ticket_lookahead": ["ticket assemblers look ahead %s more", "ticket assemblers look ahead %s fewer"],
	&"dining_belt_speed": ["dining belts run %s faster", "dining belts run %s slower"],
}


## "belts run 20% faster", for a multiplier of 1.2 on belt_speed.
static func describe(stat: StringName, m := 1.0, a := 0.0) -> String:
	var w: Array = WORDS.get(stat, ["%s up: %%s" % String(stat), "%s down: %%s" % String(stat)])
	var parts: Array[String] = []
	if not is_equal_approx(m, 1.0):
		var pct := "%d%%" % roundi(absf(m - 1.0) * 100.0)
		parts.push_back(String(w[0] if m > 1.0 else w[1]) % pct)
	if not is_zero_approx(a):
		var n := ("%d" % roundi(absf(a))) if is_equal_approx(a, roundf(a)) else ("%.1f" % absf(a))
		parts.push_back(String(w[0] if a > 0.0 else w[1]) % n)
	return ", ".join(parts)
