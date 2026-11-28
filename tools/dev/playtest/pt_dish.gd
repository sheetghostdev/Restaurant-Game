class_name PlaytestDish
extends RefCounted
## One bot making one ordered dish from raw supplies, the way PlaytestCook
## says from the data, and taking it to the guest. Every step is a walk and a
## press or a hold through PlaytestBot. Long cooks are started first; while
## they cook the bot does the cold prep and keeps an eye on the heat (`tend`),
## taking food off when it is done, flipping, lifting the pasta basket.

var b: PlaytestBot
var w: GameWorld
var crew: Node
var order: Dictionary
var r: RecipeDef
var extras: Array = []
var comps: Array[StringName] = []
## Food cooking for this dish: {id, f (appliance), it, state: "cooking"|"parked", late}
var cooking: Array = []
## Components waiting on a counter: id -> [Fixture]
var parked := {}
var dish: DishItem
var why := ""
var _dbg := ""


func _init(bot: PlaytestBot, o: Dictionary) -> void:
	b = bot
	w = bot.w
	crew = bot.crew
	order = o
	r = Content.recipe(StringName(o["recipe"]))
	extras = Array(o.get("extras", [])).duplicate()


func order_alive() -> bool:
	return crew.order_open(order)


# -----------------------------------------------------------------------------
# The whole dish
# -----------------------------------------------------------------------------

func make_and_serve() -> bool:
	if r == null:
		return false
	_maybe_mistake()
	# What can't be had today: an extra is left off (the guest minds a
	# little), a missing main part means the dish can't be made.
	for e in extras.duplicate():
		if not crew.can_source(StringName(e)):
			extras.erase(e)
	comps = PlaytestCook.components(r, extras)
	for c in comps:
		if not crew.can_source(c):
			crew.rush_for(c)
			why = "no %s" % c
			crew.note_fail(order, why)
			return false
	var ok := await _make()
	if not ok:
		await _abandon()
		return false
	return await serve()


## A tired or new cook sometimes gets an extra wrong.
func _maybe_mistake() -> void:
	if r.optional.is_empty() or b.rng.randf() >= float(b.skill["mistake"]):
		return
	b.mistakes += 1
	var e: StringName = r.optional[b.rng.randi_range(0, r.optional.size() - 1)]
	if extras.has(e):
		extras.erase(e)
	else:
		extras.push_back(e)


func _make() -> bool:
	# 1. Long cooks first.
	for i in comps.size():
		var c := comps[i]
		var k := String(PlaytestCook.how(c).get("k", ""))
		if k == "cook" or k == "waffle":
			var more_toast := false
			for j in range(i + 1, comps.size()):
				var hj := PlaytestCook.how(comps[j])
				if String(hj.get("k", "")) == "cook" and hj.get("heat") == &"toast":
					more_toast = true
			if not await start_cook(c, more_toast):
				why = "cook %s" % c
				return false
		if not order_alive():
			return false
	# 2. Batches the dish takes a portion of.
	for c in comps:
		if String(PlaytestCook.how(c).get("k", "")) == "portion":
			if await crew.ensure_batch(b, StringName(PlaytestCook.how(c)["batch"]), self) == null:
				why = "batch for %s" % c
				return false
			await tend()
	# 3. Cold prep that can't come straight off a crate.
	for c in comps:
		var k2 := String(PlaytestCook.how(c).get("k", ""))
		if (k2 == "hand" or k2 == "platecook") and not _direct(c):
			if not await prep_to_counter(c):
				why = "prep %s" % c
				return false
			await tend()
		if not order_alive():
			return false
	# 4. Food that needs hands to finish (flip, lift) comes off first.
	if not await b.wait_until(func(): return _hands_free_cooks_done(), 45.0, "cooking"):
		pass
	while not _hands_free_cooks_done():
		await tend()
		if not await b.wait_until(func(): return _hands_free_cooks_done() or _needs_tending(), 30.0, "cooking"):
			break
	await tend()
	# 5. The plate or cup.
	if not await take_container():
		why = "no clean %s" % r.container
		return false
	# 6. Everything onto it: in order for a layered dish; otherwise food that
	# is done on the heat first (it would burn), then the rest in order.
	var left: Array[StringName] = []
	for c in comps:
		if String(PlaytestCook.how(c).get("k", "")) != "pour":
			left.push_back(c)
	while not left.is_empty():
		var c: StringName = left[0]
		if not r.layered:
			for x in left:
				var e := _entry(x)
				if not e.is_empty() and e["state"] == "cooking" and _ready(e):
					c = x
					break
		left.erase(c)
		if not await add_comp(c):
			why = "add %s (%s)" % [c, _dbg]
			return false
	# 7. Cooked whole.
	var heat := PlaytestCook.plate_heat(r, extras)
	if heat != &"":
		if not await plate_cook(heat):
			why = "bake the dish"
			return false
	# 8. Drinks poured last.
	for c in comps:
		if String(PlaytestCook.how(c).get("k", "")) == "pour":
			if not await pour(c):
				why = "pour %s" % c
				return false
	dish = b.held() as DishItem
	return dish != null and RecipeManager.satisfies(r, dish)


## Can this component go straight from a crate onto the dish (USE on the
## crate with the dish in hand)?
func _direct(c: StringName) -> bool:
	return String(PlaytestCook.raw(c).get("k", "")) == "crate" and crew.find_crate(c, b.p.global_position) != null


func _hands_free_cooks_done() -> bool:
	for e in cooking:
		if e["state"] != "cooking":
			continue
		var f: Fixture = e["f"]
		if not is_instance_valid(f):
			continue
		if f.get_component("PastaPot") or f.get_component("WaffleIron"):
			return false
	return true


func _needs_tending() -> bool:
	for e in cooking:
		if e["state"] == "cooking" and _ready(e):
			return true
		if e["state"] == "cooking" and is_instance_valid(e["f"]) and (e["f"] as Fixture).get_component("WaffleIron"):
			if String(b.query(e["f"], GameConst.Verb.USE).get("label", "")) == "Flip!":
				return true
	return false


# -----------------------------------------------------------------------------
# Getting a raw thing into empty hands
# -----------------------------------------------------------------------------

func obtain(id: StringName, depth := 0) -> bool:
	if depth > 5 or not b.alive():
		return false
	if b.held() and b.held().def_id == id:
		return true
	if b.held():
		await b.clear_hands()
	# Something already made and lying about (a spare chopped tomato).
	var spare: Fixture = crew.find_loose_ready(id, b)
	if spare:
		crew.claim(spare, b)
		var ok := await b.grab(spare, "Pick up")
		crew.release(spare, b)
		if ok and b.held() and b.held().def_id == id:
			return true
	var rt := PlaytestCook.raw(id)
	match String(rt.get("k", "")):
		"crate":
			return await crew.take_supply(b, id)
		"chop":
			if not await obtain(StringName(rt["from"]), depth + 1):
				return false
			return await chop_held(id)
		"board":
			if not await obtain(StringName(rt["from"]), depth + 1):
				return false
			return await board_held(id)
		"fill":
			return await fill_shell(id, StringName(rt["shell"]), depth)
		"mix":
			return await mix(id, depth)
		"portion":
			var src: Fixture = await crew.ensure_batch(b, StringName(rt["batch"]), self)
			if src == null:
				return false
			return await crew.take_portion(b, src, null)
	return false


func chop_held(id: StringName) -> bool:
	var board: Fixture = await crew.wait_free(b, "board", func(): return crew.free_station(&"Processor", b), 30.0)
	if board == null:
		return false
	var ok: bool = await b.grab(board, "Put down")
	if not ok:
		ok = await b.use(board, "Place")
	if ok:
		await b.use(board, "Chop", 6.0, func(): return board.primary_slot().item == null or board.primary_slot().item.def_id == id)
		ok = await b.grab(board, "Pick up")
	crew.release(board, b)
	return ok and b.held() != null and b.held().def_id == id


func board_held(id: StringName) -> bool:
	var tag := ""
	var it := b.held()
	for t in ["board_coat", "board_fold"]:
		if it and it.matches(t):
			tag = t
	var board: Fixture = await crew.wait_free(b, "board", func(): return crew.free_workboard(StringName(tag), b), 30.0)
	if board == null:
		return false
	var ok: bool = await b.grab(board, "Put")
	if ok:
		var wb := board.get_component("WorkBoard") as WorkBoard
		await b.use(board, "", 6.0, func(): return wb.piece() == null or wb.piece().def_id == id)
		ok = await b.grab(board, "Take")
	crew.release(board, b)
	return ok and b.held() != null and b.held().def_id == id


## A shell filled by hand (pie shell + apples): set it down, bring each
## filling, pick up the filled thing.
func fill_shell(id: StringName, shell: StringName, depth: int) -> bool:
	if not await obtain(shell, depth + 1):
		return false
	var spot: Fixture = await b.park()
	if spot == null:
		return false
	var fills: Array[StringName] = Content.item(shell).fill_with.duplicate()
	for f in fills:
		if not await obtain(f, depth + 1):
			crew.release(spot, b)
			return false
		if not await b.grab(spot):
			crew.release(spot, b)
			return false
	await b.step()
	var ok: bool = spot.primary_slot().item != null and spot.primary_slot().item.def_id == id
	if ok:
		ok = await b.grab(spot, "Pick up")
	crew.release(spot, b)
	return ok and b.held() != null and b.held().def_id == id


func mix(id: StringName, depth: int) -> bool:
	var bowl: Fixture = await crew.wait_free(b, "bowl", func(): return crew.free_station(&"Mixer", b), 40.0)
	if bowl == null:
		return false
	var ok := true
	for x in Content.item(id).mixed_from:
		if not await obtain(x, depth + 1) or not await b.grab(bowl, "Add"):
			ok = false
			break
	if ok:
		await b.use(bowl, "Whisk", 8.0)
		ok = await b.grab(bowl)
	crew.release(bowl, b)
	return ok and b.held() != null and b.held().def_id == id


# -----------------------------------------------------------------------------
# Cooking
# -----------------------------------------------------------------------------

func start_cook(c: StringName, more_toast: bool) -> bool:
	var h := PlaytestCook.how(c)
	var heat: StringName = StringName(h.get("heat", &""))
	var raw_id := c
	if String(h["k"]) == "waffle":
		heat = &"waffle"
		raw_id = StringName(h["from"])
	# A toaster with room that this dish already uses.
	var f: Fixture = null
	if heat == &"toast":
		for e in cooking:
			var tf: Fixture = e["f"]
			var tc := tf.get_component("Toaster") as Toaster if is_instance_valid(tf) else null
			if tc and not tc.down and tc._loaded().size() < 2:
				f = tf
	if f == null:
		f = await crew.wait_free(b, String(heat), func(): return crew.free_heat(heat, b), 40.0)
	if f == null:
		return false
	if not await obtain(raw_id):
		crew.release(f, b)
		return false
	var it := b.held()
	var ok := await b.grab(f)
	if not ok or b.held() == it:
		crew.release(f, b)
		return false
	cooking.push_back({"id": c, "f": f, "it": it, "state": "cooking", "late": -1.0})
	if heat == &"toast" and not more_toast:
		await b.use(f, "Press")
	return true


func _ready(e: Dictionary) -> bool:
	var it = e["it"]
	if not is_instance_valid(it):
		return false
	var fi := it as FoodItem
	var f: Fixture = e["f"]
	if f and is_instance_valid(f):
		var tc := f.get_component("Toaster") as Toaster
		if tc and tc.down:
			return false
		var wi := f.get_component("WaffleIron") as WaffleIron
		if wi:
			var wf := wi.waffle()
			return wf != null and wi.flipped and wf.stage() >= wf.def.cook_profile.perfect_stage
	if fi.def_id != e["id"]:
		return false
	return fi.def.cook_profile != null and fi.stage() >= fi.def.cook_profile.perfect_stage


## Between steps: food done on the heat comes off onto a counter (unless
## the cook is daydreaming), a waffle is flipped at the beep, the pasta
## basket is lifted at al dente. Only with empty hands.
func tend() -> void:
	if b.held() != null:
		return
	for e in cooking:
		if e["state"] != "cooking":
			continue
		var f: Fixture = e["f"]
		if not is_instance_valid(f) or not is_instance_valid(e["it"]):
			e["state"] = "lost"
			continue
		var wi := f.get_component("WaffleIron") as WaffleIron
		if wi and not wi.flipped and String(b.query(f, GameConst.Verb.USE).get("label", "")) == "Flip!":
			if not _late(e):
				await b.use(f, "Flip!")
			continue
		if not _ready(e):
			if wi:
				var wf := wi.waffle()
				if wf and wf.def_id != &"waffle_batter":
					e["it"] = wf
			continue
		if _late(e):
			continue
		var pp := f.get_component("PastaPot") as PastaPot
		if pp:
			await b.use(f, "Lift", 3.0, func(): return not pp.drained.is_empty())
		var it = e["it"]
		if wi:
			it = wi.waffle()
		if await b.grab(f) and b.held() != null:
			var food := b.held() as FoodItem
			if food and PlaytestCrew.ruined(food):
				b.burnt += 1
				await b.bin_held()
				e["state"] = "lost"
				continue
			var spot: Fixture = await b.park()
			crew.release(f, b)
			if spot:
				e["f"] = spot
				e["it"] = food
				e["state"] = "parked"
			else:
				e["state"] = "lost"


## The forgetful cook: once food is ready, sometimes it waits a while.
func _late(e: Dictionary) -> bool:
	if float(b.skill["forget"]) <= 0.0:
		return false
	var now: float = crew.clock
	if float(e["late"]) < 0.0 and _ready(e):
		e["late"] = now + (b.rng.randf_range(3.0, 8.0) if b.rng.randf() < float(b.skill["forget"]) else 0.0)
	return float(e["late"]) > now


# -----------------------------------------------------------------------------
# Cold prep
# -----------------------------------------------------------------------------

## A component that has to be made by hand (chopped, coated...) goes onto a
## counter to wait for the plate.
func prep_to_counter(c: StringName) -> bool:
	if crew.find_loose_ready(c, b) != null:
		var f: Fixture = crew.find_loose_ready(c, b)
		crew.claim(f, b)
		_park_add(c, f)
		return true
	if not await obtain(c):
		return false
	var spot: Fixture = await b.park()
	if spot == null:
		return false
	_park_add(c, spot)
	return true


func _park_add(c: StringName, f: Fixture) -> void:
	if not parked.has(c):
		parked[c] = []
	(parked[c] as Array).push_back(f)


# -----------------------------------------------------------------------------
# Putting it together
# -----------------------------------------------------------------------------

func take_container() -> bool:
	for attempt in 3:
		if b.held() and b.held() is DishItem and (b.held() as DishItem).contents.is_empty() and not (b.held() as DishItem).dirty and (b.held() as DishItem).is_single():
			return true
		await b.clear_hands()
		var rack: Fixture = crew.rack(r.container)
		if rack and (rack.get_component("DishRack") as DishRack).count > 0:
			if await b.grab(rack, "Take"):
				return true
		else:
			# Out of clean ones: wash some first.
			await crew.wash_now(b, r.container)
	return false


func _held_dish() -> DishItem:
	return b.held() as DishItem


func add_comp(c: StringName) -> bool:
	var d := _held_dish()
	if d == null:
		return false
	var before := d.contents.size()
	var grew := func(): return is_instance_valid(d) and d.contents.size() > before
	var k := String(PlaytestCook.how(c).get("k", ""))
	if k == "cook" or k == "waffle":
		var e := _entry(c)
		if e.is_empty():
			return false
		if e["state"] == "cooking":
			var f: Fixture = e["f"]
			await b.go_to(f)
			var tc := f.get_component("Toaster") as Toaster
			if tc:
				# A toaster that didn't pop (a power dip): pop it by hand once done.
				await b.wait_until(func(): return _ready(e) or not is_instance_valid(e["it"]) or (tc.down and (e["it"] as FoodItem).stage() >= (e["it"] as FoodItem).def.cook_profile.perfect_stage), 40.0, String(f.def_id))
				if tc.down and is_instance_valid(e["it"]):
					var dspot: Fixture = await b.park()
					await b.use(f, "Pop")
					if dspot:
						await b.grab(dspot, "Pick up")
						crew.release(dspot, b)
			if not await b.wait_until(func(): return _ready(e) or not is_instance_valid(e["it"]), 40.0, String(f.def_id)):
				_dbg = "never ready: %s" % (e["it"].display_name() if is_instance_valid(e["it"]) else "gone")
				return false
			if not _late_ok(e):
				await b.wait_s(maxf(float(e["late"]) - crew.clock, 0.0))
			var food = e["it"]
			if is_instance_valid(food) and PlaytestCrew.ruined(food as FoodItem):
				b.burnt += 1
				_dbg = "burnt"
				# Off the heat before it catches fire.
				var keep: Fixture = await b.park()
				if await b.grab(f, "Pick up"):
					await b.bin_held()
				if keep:
					await b.grab(keep, "Pick up")
					crew.release(keep, b)
				crew.release(f, b)
				return false
			await b.grab(f, "Add")
			crew.release(f, b)
			e["state"] = "used"
			return grew.call()
		if e["state"] == "parked":
			var spot: Fixture = e["f"]
			await b.grab(spot, "Add")
			crew.release(spot, b)
			e["state"] = "used"
			return grew.call()
		return false
	if k == "portion":
		var src: Fixture = await crew.ensure_batch(b, StringName(PlaytestCook.how(c)["batch"]), self)
		if src == null or not is_instance_valid(d) or b.held() != d:
			return false
		return await crew.take_portion(b, src, d)
	# By hand: off a counter it waits on, else straight from a crate.
	if parked.has(c) and not (parked[c] as Array).is_empty():
		var spot2: Fixture = (parked[c] as Array).pop_front()
		await b.grab(spot2, "Add")
		crew.release(spot2, b)
		if grew.call():
			return true
	var crate: Node3D = crew.find_crate(c, b.p.global_position)
	if crate:
		await b.use(crate, "Add")
		if grew.call():
			return true
	# Nothing to hand: make one, with the dish set down meanwhile.
	var dspot: Fixture = await b.park()
	if dspot == null:
		return false
	var ok := await obtain(c)
	if ok:
		var mid: Fixture = await b.park()
		if mid:
			_park_add(c, mid)
	ok = await b.grab(dspot, "Pick up") and ok
	crew.release(dspot, b)
	if not ok:
		return false
	d = _held_dish()
	if d == null:
		return false
	before = d.contents.size()
	if parked.has(c) and not (parked[c] as Array).is_empty():
		var spot3: Fixture = (parked[c] as Array).pop_front()
		await b.grab(spot3, "Add")
		crew.release(spot3, b)
	return d.contents.size() > before


func _late_ok(e: Dictionary) -> bool:
	return not _late(e)


func _entry(c: StringName) -> Dictionary:
	for e in cooking:
		if e["id"] == c and e["state"] in ["cooking", "parked"]:
			return e
	return {}


## The whole dish goes into the oven (pizza), the chill cabinet (tiramisu)
## or under the broiler (nachos), until its content is done.
func plate_cook(heat: StringName) -> bool:
	var f: Fixture = await crew.wait_free(b, String(heat), func(): return crew.free_heat(heat, b, true), 40.0)
	if f == null:
		return false
	var d := _held_dish()
	if not await b.grab(f):
		crew.release(f, b)
		return false
	var done := func() -> bool:
		if not is_instance_valid(d):
			return true
		var cc := d.content_on(heat)
		if cc.is_empty():
			return true
		var pr := Content.item(cc["id"]).cook_profile
		return pr.stage_index(float(cc.get("ck", 0.0))) >= pr.perfect_stage
	await b.wait_until(done, 45.0, String(f.def_id))
	var ok := await b.grab(f, "Pick up")
	crew.release(f, b)
	return ok and b.held() == d


## A drink machine pours into the cup (refilled first if it ran dry).
func pour(c: StringName) -> bool:
	var m: Fixture = await crew.wait_free(b, "drinks", func(): return crew.free_pourer(c, b), 40.0)
	if m == null:
		return false
	var cb := m.get_component("CoffeeBrewer") as CoffeeBrewer
	if cb.beans <= 0:
		var spot: Fixture = await b.park()
		var ok0: bool = await crew.refill(b, m)
		if spot:
			await b.grab(spot, "Pick up")
			crew.release(spot, b)
		if not ok0 or cb.beans <= 0:
			crew.release(m, b)
			return false
	var d := _held_dish()
	if d == null or not await b.grab(m, "Put down"):
		crew.release(m, b)
		return false
	var pr := Content.item(c).cook_profile
	var full := func() -> bool:
		if not is_instance_valid(d):
			return true
		for x in d.contents:
			if x["id"] == c:
				return pr.stage_index(float(x.get("ck", 0.0))) >= pr.perfect_stage
		return false
	await b.wait_until(full, 20.0, String(m.def_id))
	var ok := await b.grab(m, "Pick up")
	crew.release(m, b)
	return ok and b.held() == d


# -----------------------------------------------------------------------------
# Serving
# -----------------------------------------------------------------------------

func serve() -> bool:
	var d := _held_dish()
	if d == null:
		return false
	var ok: bool = await crew.serve_held(b, order)
	return ok


## The order went away (or a step failed): leave nothing half-done in the
## way. Cooked food and parts stay on counters for the next dish to use;
## a plate with food on it nobody can use goes in the bin.
func _abandon() -> void:
	crew.note_fail(order, why)
	# Food already on the heat comes off when done: the next dish can use it.
	if b.held() == null:
		var t := 0.0
		while t < 15.0 and b.alive() and cooking.any(func(e): return e["state"] == "cooking" and is_instance_valid(e["f"]) and is_instance_valid(e["it"])):
			await tend()
			await b.wait_s(0.25)
			t += 0.25
	for e in cooking:
		if e["state"] == "cooking" and is_instance_valid(e["f"]):
			# Leave it cooking: tend() of a later dish can't see it, so take
			# it off if it is done or nearly; else let it be found later.
			crew.release(e["f"], b)
		elif e["state"] == "parked" and is_instance_valid(e["f"]):
			crew.release(e["f"], b)
	for c in parked:
		for f in parked[c]:
			crew.release(f, b)
	var d := _held_dish()
	if d and not d.contents.is_empty():
		if Serving.wanters(w, d).size() > 0:
			await crew.serve_held(b)
		elif b.held() == d:
			await b.bin_held()
		if b.held() == d:
			await b.park()
