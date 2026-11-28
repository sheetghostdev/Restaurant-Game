class_name PlaytestCook
extends RefCounted
## How the simulated crew works out a dish from the content data alone
## (docs/dev/BALANCE.md, "The simulated crew"). Nothing here names a dish:
## every route is read from ItemDef fields (chop_into, cook_profile, becomes,
## fill_with, mixed_from, made_of / made_at, portions) and RecipeDef
## (required, optional, layered, container). The bot (PlaytestBot) turns a
## route into walks, presses and holds through the real interactions.
##
## Routes for one dish component, `how(id)`:
##   pour       a drink a machine pours into the cup (coffee, soda, beer)
##   portion    a portion of a batch (soup, a slice, a scoop) taken onto the dish
##   cook       food cooked loose in an appliance, then added (patty, fries, toast)
##   platecook  goes on the dish raw; the whole dish is then cooked (pizza dough)
##   waffle     poured into an appliance as something else, flipped (batter)
##   hand       anything else: brought to the dish by hand (raw, chopped, coated)
## Routes to get a raw thing into your hands, `raw(id)`:
##   crate, chop, board (coat or fold), fill (a shell), mix (a bowl),
##   station (pot, pan, blender, shaker), portion (scooped by hand)

## Heat -> the tag an item needs to be cooked loose on it.
const LOOSE_TAG := {&"grill": "grillable", &"fryer": "fryable", &"oven": "ovenable", &"toast": "toastable", &"boil": "boilable"}
## Heats that cook a whole dish in its appliance.
const PLATE_HEATS := [&"oven", &"chill", &"broil"]

static var _how := {}
static var _raw := {}


static func clear_cache() -> void:
	_how.clear()
	_raw.clear()


## The components of an order, in the order they go on the dish.
static func components(r: RecipeDef, extras: Array) -> Array[StringName]:
	var out: Array[StringName] = []
	for id in r.required:
		out.push_back(id)
	for e in extras:
		out.push_back(StringName(e))
	if r.layered:
		return out
	# Pours last, melting things just before them, everything else first.
	var first: Array[StringName] = []
	var melt: Array[StringName] = []
	var pours: Array[StringName] = []
	for id in out:
		var k := String(how(id).get("k", ""))
		var d := Content.item(id)
		if k == "pour":
			pours.push_back(id)
		elif d and d.melt_seconds > 0.0:
			melt.push_back(id)
		else:
			first.push_back(id)
	return first + melt + pours


## Does this dish get cooked whole after it is put together?
static func plate_heat(r: RecipeDef, extras: Array) -> StringName:
	for id in components(r, extras):
		var h := how(id)
		if String(h.get("k", "")) == "platecook":
			return StringName(h["heat"])
	return &""


static func how(id: StringName) -> Dictionary:
	if _how.has(id):
		return _how[id]
	var d := Content.item(id)
	var out := {"k": "hand"}
	if d == null:
		out = {"k": "none"}
	elif d.has_tag("drink") and d.cook_profile and d.cook_profile.heat in [&"brew", &"pour"]:
		out = {"k": "pour"}
	elif batch_of(id) != &"" and not _portion_by_hand(id):
		out = {"k": "portion", "batch": batch_of(id)}
	elif d.cook_profile and LOOSE_TAG.has(d.cook_profile.heat) and d.has_tag(String(LOOSE_TAG[d.cook_profile.heat])):
		out = {"k": "cook", "heat": d.cook_profile.heat}
	elif d.cook_profile and d.cook_profile.heat == &"waffle":
		out = {"k": "waffle", "from": made_by_becomes(id)}
	elif d.cook_profile and d.cook_profile.heat in PLATE_HEATS and d.has_tag("plateable"):
		out = {"k": "platecook", "heat": d.cook_profile.heat}
	_how[id] = out
	return out


## A portion item that a person scoops by hand to work on further (a vanilla
## scoop to be coated) rather than onto the dish.
static func _portion_by_hand(id: StringName) -> bool:
	var d := Content.item(id)
	return d != null and d.becomes != &""


## The batch whose portions are `id` (a tub, a pot, a pie), or &"".
static func batch_of(id: StringName) -> StringName:
	for k in Content.items:
		var b: ItemDef = Content.items[k]
		if b.portions > 0 and b.portion_item == id:
			return b.id
	return &""


static func made_by_becomes(id: StringName) -> StringName:
	for k in Content.items:
		var b: ItemDef = Content.items[k]
		if b.becomes == id:
			return b.id
	return &""


static func chopped_from(id: StringName) -> StringName:
	for k in Content.items:
		var b: ItemDef = Content.items[k]
		if b.chop_into == id:
			return b.id
	return &""


static func shell_for(id: StringName) -> StringName:
	for k in Content.items:
		var b: ItemDef = Content.items[k]
		if b.fill_into == id and not b.fill_with.is_empty():
			return b.id
	return &""


## How to get a raw `id` into your hands (before any cooking).
static func raw(id: StringName) -> Dictionary:
	if _raw.has(id):
		return _raw[id]
	var d := Content.item(id)
	var out := {"k": "none"}
	if d == null:
		pass
	elif Content.supply_for_item(id) != null:
		out = {"k": "crate"}
	elif chopped_from(id) != &"":
		out = {"k": "chop", "from": chopped_from(id)}
	elif made_by_becomes(id) != &"" and Content.item(made_by_becomes(id)).cook_profile == null:
		out = {"k": "board", "from": made_by_becomes(id)}
	elif shell_for(id) != &"":
		out = {"k": "fill", "shell": shell_for(id)}
	elif not d.mixed_from.is_empty():
		out = {"k": "mix"}
	elif not d.made_of.is_empty() and d.made_at != &"":
		out = {"k": "station", "at": d.made_at}
	elif batch_of(id) != &"":
		out = {"k": "portion", "batch": batch_of(id)}
	_raw[id] = out
	return out


## Every raw supply (sold item id) a dish needs, repeats counted: what the
## evening order and the train's market run are planned from.
static func supplies_for(r: RecipeDef, extras: Array = []) -> Array[StringName]:
	var out: Array[StringName] = []
	for c in components(r, extras):
		_collect(c, out, 0)
	return out


static func _collect(id: StringName, out: Array[StringName], depth: int) -> void:
	if depth > 6:
		return
	var h := how(id)
	if String(h.get("k", "")) == "pour":
		var d := Content.item(id)
		if d and d.made_from != &"":
			out.push_back(d.made_from)
		return
	if String(h.get("k", "")) == "portion":
		_collect(StringName(h["batch"]), out, depth + 1)
		return
	if String(h.get("k", "")) == "waffle":
		_collect(StringName(h["from"]), out, depth + 1)
		return
	var r := raw(id)
	match String(r.get("k", "")):
		"crate":
			out.push_back(id)
		"chop", "board":
			_collect(StringName(r["from"]), out, depth + 1)
		"fill":
			var sh := Content.item(StringName(r["shell"]))
			_collect(sh.id, out, depth + 1)
			for f in sh.fill_with:
				_collect(f, out, depth + 1)
		"mix":
			for x in Content.item(id).mixed_from:
				_collect(x, out, depth + 1)
		"station":
			for x in Content.item(id).made_of:
				_collect(x, out, depth + 1)
		"portion":
			_collect(StringName(r["batch"]), out, depth + 1)
