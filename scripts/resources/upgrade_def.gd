class_name UpgradeDef
extends Resource
## A purchase with levels that changes rules or adds capacity. Most upgrades
## change stats (see Stats and docs/dev/STATS.md); some also hand over
## something real each time a level is bought (`grants`: six more plates).

@export var id: StringName
@export var display_name := ""
@export_enum("kitchen", "service", "supply", "building", "staff", "machines") var category := "kitchen"
@export var icon := ""                            ## Catalog icon key ("fixture:grill"); a flat-pack box if empty.
## Highest level. 0 means it can be bought again and again (more plates).
@export var max_level := 1
## Price of each level in turn; the last one repeats for later levels.
## Empty: `price` for every level.
@export var prices: PackedFloat32Array = []
@export var price := 100.0
## stat -> {"mul": x, "add": y}, per level. A number is the change per level
## (mul 0.2: +20% at level 1, +40% at level 2; mul -0.1: 10% less, 20% less);
## an Array gives the value at each level ([1.15, 1.35, 1.6]).
@export var effects := {}
## One-off effects that are not stats, applied each time a level is bought:
## {"extra_plates": 6}, {"extra_mugs": 4}, {"extinguisher": 1}.
@export var grants := {}
@export var requires: StringName                  ## Another upgrade needed first...
@export var requires_level := 1                   ## ...at least at this level.
@export var requires_blueprint: StringName        ## Plans that must be owned (belt upgrades need belts).
@export var unlock_stars := 0.0
@export var unlock_day := 1
@export var only_theme := ""                      ## Only offered at places with this theme ("space").
@export_multiline var description := ""
## Older upgrade definitions: a single repeatable effect. Still understood.
@export var effect: StringName
@export var amount := 1.0
@export var repeatable := false


func unlimited() -> bool:
	return max_level <= 0 or repeatable


func is_maxed(level: int) -> bool:
	return not unlimited() and level >= max_level


## Price of buying `level` (1 = the first purchase).
func price_for(level: int) -> float:
	if prices.is_empty():
		return price
	return float(prices[clampi(level - 1, 0, prices.size() - 1)])


## What level `level` does to stats: {stat: {"mul": m, "add": a}} (absolute
## values for that level, not per-level steps). Empty at level 0.
func effects_at(level: int) -> Dictionary:
	var out := {}
	if level <= 0:
		return out
	for stat in effects:
		var e = effects[stat]
		if not (e is Dictionary):
			continue
		var entry := {}
		if (e as Dictionary).has("mul"):
			entry["mul"] = _level_value(e["mul"], level, true)
		if (e as Dictionary).has("add"):
			entry["add"] = _level_value(e["add"], level, false)
		out[StringName(stat)] = entry
	return out


static func _level_value(v, level: int, is_mul: bool) -> float:
	if v is Array or v is PackedFloat32Array or v is PackedFloat64Array:
		if v.is_empty():
			return 1.0 if is_mul else 0.0
		return float(v[clampi(level - 1, 0, v.size() - 1)])
	if is_mul:
		return maxf(1.0 + float(v) * level, 0.05)
	return float(v) * level


## One-off grants, including an older definition's `effect`/`amount`.
func all_grants() -> Dictionary:
	var g := grants.duplicate()
	if effect != &"" and not g.has(effect) and not g.has(String(effect)):
		g[effect] = amount
	return g


const GRANT_WORDS := {
	"extra_plates": "%d more plates on your rack",
	"extra_mugs": "%d more cups on your rack",
	"extinguisher": "a fire extinguisher stand",
}


## Plain words for what owning `level` means: "belts run 40% faster".
func describe_level(level: int) -> String:
	var parts: Array[String] = []
	var fx := effects_at(level)
	var keys := fx.keys()
	keys.sort()
	for stat in keys:
		var e: Dictionary = fx[stat]
		var s := Stats.describe(stat, float(e.get("mul", 1.0)), float(e.get("add", 0.0)))
		if s != "":
			parts.push_back(s)
	var g := all_grants()
	for k in g:
		var w: String = GRANT_WORDS.get(String(k), String(k).capitalize() + " ×%d")
		parts.push_back(w % int(g[k]) if w.contains("%d") else w)
	var text := "; ".join(parts)
	return text.substr(0, 1).to_upper() + text.substr(1) if text != "" else ""
