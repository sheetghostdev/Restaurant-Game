class_name CustomerGroup
extends RefCounted
## Server-side brain for a party of customers. Drives the flow:
## arrive → queue → seat → browse → order → wait → eat → pay → leave
## (or get upset and walk out). Members are Customer entities.

enum State { ARRIVING, QUEUED, SEATING, BROWSING, READY, WAITING_FOOD, EATING, PAYING, LEAVING, GONE }

var tag := ""               ## "booking" (coach party), "party" (birthday) or ""
var id := 0
var archetype: CustomerArchetype
var members: Array[Customer] = []
var state := State.ARRIVING
var tables: Array = []            ## Fixtures of the reserved cluster
var seats: Array = []             ## [{table, side}]
var manager: CustomerManager
var patience := 1.0               ## 0..1 for the current wait
var _wait_total := 1.0
var _wait_left := 1.0
var _timer := 0.0
var _arrived := 0
var _order_time := 0.0
var satisfaction_sum := 0.0
var satisfaction_n := 0
var revenue := 0.0
var upset := false
var queue_index := -1
## 1: mains (and starters, drinks); 2: the dessert round some tables order
## after their mains when a dessert is on the menu.
var meal_round := 1
var _dessert_for: Array[Customer] = []
## Order pads (package A3): seconds this round's guests have spent on the
## table's pad, and whether this round was ordered on it.
var _pad_t := 0.0
var pad_round := false

## The dessert round's patience is shorter than the first round's.
const DESSERT_PATIENCE := 0.7
## Guests at a table with an order pad order on it by themselves after this
## long (a waiter or player who gets there first takes the order at once).
const PAD_DELAY := 8.0
## Tips on dishes ordered on a pad, against an order taken by hand.
const PAD_TIP := 0.7


func world() -> GameWorld:
	return manager.world


func is_leaving() -> bool:
	return state in [State.PAYING, State.LEAVING, State.GONE]


func can_take_order() -> bool:
	return state == State.READY


func state_waiting_food() -> bool:
	return state == State.WAITING_FOOD or state == State.EATING


func status_text() -> String:
	if state == State.READY and has_pad():
		return "Ordering dessert on the pad" if meal_round == 2 else "Ordering on the pad"
	if meal_round == 2:
		match state:
			State.BROWSING: return "Thinking about dessert"
			State.READY: return "Ready to order dessert!"
			State.WAITING_FOOD: return "Waiting for dessert"
			State.EATING: return "Eating dessert"
	match state:
		State.SEATING: return "Being seated"
		State.BROWSING: return "Reading the menu"
		State.READY: return "Ready to order!"
		State.WAITING_FOOD: return "Waiting for food"
		State.EATING: return "Eating"
		State.PAYING: return "Paying"
		State.LEAVING: return "Leaving"
	return ""


func _set_wait(seconds: float) -> void:
	_wait_total = maxf(seconds * archetype.patience * Difficulty.factor("patience") * (1.0 + manager.ambience_bonus()) * Stats.mul_of(world(), &"patience"), 1.0)   # hook: F4
	_wait_left = _wait_total
	patience = 1.0


# -----------------------------------------------------------------------------
# Lifecycle
# -----------------------------------------------------------------------------

func start(spawn: Vector3) -> void:
	state = State.ARRIVING
	_set_wait(manager.queue_patience())   # hook: U1
	_arrived = 0
	for m in members:
		m.bubble = ""
		m.mark_dirty()


func tick(delta: float) -> void:
	match state:
		State.ARRIVING, State.QUEUED:
			# Waiting outside before opening doesn't count against us.
			if world().day.phase != GameConst.Phase.MORNING:
				_tick_patience(delta * (0.6 if state == State.ARRIVING else 1.0) * manager.queue_patience_factor(self))
		State.SEATING:
			pass
		State.BROWSING:
			_timer -= delta
			if _timer <= 0.0:
				_become_ready()
		State.READY:
			_tick_patience(delta)
			_tick_pad(delta)
		State.WAITING_FOOD, State.EATING:
			_tick_eating(delta)
			if state == State.WAITING_FOOD or _anyone_waiting():
				_tick_patience(delta)
		State.PAYING:
			_timer -= delta
			if _timer <= 0.0:
				_leave()
	_update_moods()


func _tick_patience(delta: float) -> void:
	_wait_left -= delta
	patience = clampf(_wait_left / _wait_total, 0.0, 1.0)
	if _wait_left <= 0.0:
		_get_upset()


func _update_moods() -> void:
	for m in members:
		var target := patience if state in [State.QUEUED, State.ARRIVING, State.READY, State.WAITING_FOOD, State.EATING] else m.mood
		if state == State.EATING and m.done_eating:
			target = maxf(target, 0.8)
		if absf(m.mood - target) > 0.04:
			m.mood = target
			m.mark_dirty()


# --- Queue / seating -----------------------------------------------------------

func on_reached_queue() -> void:
	_arrived += 1
	if state == State.ARRIVING and _arrived >= members.size():
		state = State.QUEUED


func seat_at(cluster_tables: Array, cluster_seats: Array) -> void:
	tables = cluster_tables
	seats = cluster_seats.slice(0, members.size())
	state = State.SEATING
	_arrived = 0
	Audio.play_at(&"door_bell", manager.front_door_pos())
	for i in members.size():
		var m := members[i]
		if m.has_meta(&"bench"):
			m.remove_meta(&"bench")
		var seat: Dictionary = seats[i]
		var table: Fixture = seat["table"]
		var side: int = seat["side"]
		var chair: Vector2i = table.cell + SeatingTable.SIDES[side]
		var cb := func(): _member_seated(m, table, side)
		m.bubble = ""
		if not m.walk_to_cell(chair, cb):
			# No path (blocked layout): sit anyway after a moment rather than
			# freezing the group.
			_member_seated(m, table, side)


func _member_seated(m: Customer, table: Fixture, side: int) -> void:
	m.sit_at(table, side)
	m.anim = CharacterRig.Anim.SIT
	m.mark_dirty()
	_arrived += 1
	if _arrived >= members.size() and state == State.SEATING:
		state = State.BROWSING
		_timer = randf_range(3.0, 6.0) * (1.6 if archetype.id == &"tourists" else 1.0)
		for mm in members:
			mm.bubble = "think"
			mm.anim = CharacterRig.Anim.THINK
			mm.mark_dirty()


func _become_ready() -> void:
	state = State.READY
	_pad_t = 0.0
	_set_wait(manager.ORDER_PATIENCE * (DESSERT_PATIENCE if meal_round == 2 else 1.0))
	var caller: Customer = _dessert_for[0] if meal_round == 2 and not _dessert_for.is_empty() else members[0]
	for i in members.size():
		var m := members[i]
		m.bubble = "order" if m == caller else ""
		m.anim = CharacterRig.Anim.WAVE if m == caller else CharacterRig.Anim.SIT
		m.mark_dirty()
	Audio.play_at(&"order_ready", members[0].global_position)


# --- Order pads (package A3) -------------------------------------------------------

## True if a table this group sits at has an order pad fitted.
func has_pad() -> bool:
	for t in tables:
		if is_instance_valid(t):
			var st := (t as Fixture).get_component("SeatingTable") as SeatingTable
			if st and st.pad:
				return true
	return false


## Ready to order with a pad on the table: after PAD_DELAY they order on it
## themselves. Nobody has to come over, but it is slower and tips less.
func _tick_pad(delta: float) -> void:
	if not has_pad():
		_pad_t = 0.0
		return
	_pad_t += delta
	if _pad_t >= manager.pad_delay():   # hook: U1
		_pad_t = 0.0
		take_order(null)


## Notes when an order was placed (the longest-waiting guest is served
## first by belts and waiters) and whether it came from a pad.
func _stamp(o: Dictionary) -> void:
	o["at"] = world().day.elapsed if world().day else 0.0
	if pad_round:
		o["pad"] = true


# --- Ordering -------------------------------------------------------------------

func take_order(actor: Node) -> void:
	if state != State.READY:
		return
	pad_round = actor == null and has_pad()
	if meal_round == 2:
		_take_dessert_order()
		return
	state = State.WAITING_FOOD
	var total_dishes := 0
	for m in members:
		var res := manager.choose_orders(archetype, m.is_child)
		m.orders = res["orders"]
		m.menu_penalty = res["penalty"]
		if res["note"] != "":
			# Wanted something that's crossed off the menu.
			world().fx.popup_text(m.global_position + Vector3(0, 2.3, 0), res["note"], Pal.UI_WARN)
		total_dishes += m.orders.size()
		for o in m.orders:
			_stamp(o)
			world().orders.add_order(self, m, o)
		m.anim = CharacterRig.Anim.SIT
		_refresh_bubble(m)
	if total_dishes == 0:
		# Nothing they want is on the menu.
		Events.notify("A table left: nothing they wanted is on the menu", &"warning")
		_get_upset()
		return
	_set_wait(manager.FOOD_PATIENCE + total_dishes * 9.0)
	_order_time = world().day.elapsed
	Audio.play_at(&"ui_confirm", members[0].global_position)
	world().fx.popup_text(members[0].global_position + Vector3(0, 2.0, 0), "Ordered on the pad" if pad_round else "Order up!", Pal.UI_ACCENT)


## Second round: each guest who fancied dessert orders one.
func _take_dessert_order() -> void:
	state = State.WAITING_FOOD
	var n := 0
	for m in _dessert_for:
		if not is_instance_valid(m) or not members.has(m):
			continue
		var o := manager.choose_dessert(archetype)
		if o.is_empty():
			continue
		_stamp(o)
		m.orders.push_back(o)
		world().orders.add_order(self, m, o)
		m.done_eating = false
		m.anim = CharacterRig.Anim.SIT
		_refresh_bubble(m)
		n += 1
	if n == 0:
		# Nothing they'd have: they settle up happily instead.
		for m in members:
			_finish_eating(m)
		_pay()
		return
	_set_wait((manager.FOOD_PATIENCE + n * 9.0) * DESSERT_PATIENCE)
	_order_time = world().day.elapsed
	world().stats_add(&"dessert_rounds", 1)
	Audio.play_at(&"ui_confirm", members[0].global_position)
	world().fx.popup_text(members[0].global_position + Vector3(0, 2.0, 0), "Ordered on the pad" if pad_round else "Dessert, please!", Pal.UI_ACCENT)


## After the mains: does anyone at the table want dessert? Only while
## service is on and a dessert is on the menu. Starts the second round.
func _start_dessert_round() -> bool:
	if meal_round != 1 or not RecipeManager.has_course("dessert"):
		return false
	if world().day.phase != GameConst.Phase.SERVICE:
		return false
	_dessert_for.clear()
	var p := manager.dessert_chance(archetype)
	for m in members:
		if randf() < minf(p + (0.15 if m.is_child else 0.0), 1.0):
			_dessert_for.push_back(m)
	if _dessert_for.is_empty():
		return false
	meal_round = 2
	state = State.BROWSING
	_timer = randf_range(2.0, 3.5)
	for m in _dessert_for:
		m.bubble = "think"
		m.anim = CharacterRig.Anim.THINK
		m.mark_dirty()
	return true


func _anyone_waiting() -> bool:
	for m in members:
		for o in m.orders:
			if not o.get("served", false):
				return true
	return false


## Finds a member at this table cluster who ordered what the dish satisfies.
## Prefers a member sitting at `near_table`.
func find_member_for(dish: DishItem, near_table: Fixture) -> Customer:
	if state != State.WAITING_FOOD and state != State.EATING:
		return null
	# Best: someone who ordered exactly this (right extras), at this table.
	var best: Customer = null
	var best_score := -1
	for m in members:
		if _slot_for(m, dish) == null:
			continue
		var o := _order_for(m, dish)
		if o.is_empty():
			continue
		var score := (2 if RecipeManager.is_exact(o, dish) else 0) + (1 if m.seat_table == near_table else 0) + (4 if _slot_free(m, dish) else 0)
		if score > best_score:
			best_score = score
			best = m
	return best


## The member's unserved order this dish fits, preferring an exact match.
func _order_for(m: Customer, dish: DishItem) -> Dictionary:
	var fallback := {}
	for o in m.orders:
		if o.get("served", false):
			continue
		var r := Content.recipe(o["recipe"])
		if r == null or not RecipeManager.satisfies(r, dish):
			continue
		if RecipeManager.is_exact(o, dish):
			return o
		if fallback.is_empty():
			fallback = o
	return fallback


## Where `dish` goes in front of `m`: a free place setting, or (in the
## dessert round) one holding their finished dish, which the server takes
## away in the same move.
func _slot_for(m: Customer, dish: DishItem) -> ItemSlot:
	if m.seat_table == null:
		return null
	var st := m.seat_table.get_component("SeatingTable") as SeatingTable
	var first := st.side_slot(m.seat_side, 1 if dish.is_mug() else 0)
	if first and first.item == null:
		return first
	var second := st.side_slot(m.seat_side, 0 if dish.is_mug() else 1)
	if second and second.item == null:
		return second
	for s in [first, second]:
		if s and s.item is DishItem and (s.item as DishItem).dirty:
			return s
	return null


func _slot_free(m: Customer, dish: DishItem) -> bool:
	var s := _slot_for(m, dish)
	return s != null and s.item == null


func serve(actor: Node, dish: DishItem, near_table: Fixture) -> bool:
	var m := find_member_for(dish, near_table)
	if m == null:
		return false
	var slot := _slot_for(m, dish)
	if slot == null:
		return false
	var order := _order_for(m, dish)
	if order.is_empty():
		return false
	actor.take_held()
	if slot.item:
		# Dessert round: swap their empty plate for the dessert.
		actor.hold(slot.take())
	return _deliver(m, dish, order, slot)


# --- Dining belts (package A3) -------------------------------------------------

## The unserved order of `m` this dish matches exactly (same extras), or {}.
## Guests only ever take exactly what they ordered off a belt.
func _exact_order(m: Customer, dish: DishItem) -> Dictionary:
	for o in m.orders:
		if o.get("served", false):
			continue
		var r := Content.recipe(o["recipe"])
		if r and RecipeManager.satisfies(r, dish) and RecipeManager.is_exact(o, dish):
			return o
	return {}


## Could guest `m` take this dish off a belt right now? Waiting for exactly
## it, seated, and with room in front of them (in the dessert round the
## empty plate makes room: see take_from_belt).
func can_take_from_belt(m: Customer, dish: DishItem) -> bool:
	if not state_waiting_food() or not members.has(m) or not m.seated:
		return false
	if RecipeManager.dish_quality(dish) <= 0.0 or _exact_order(m, dish).is_empty():
		return false
	return _slot_for(m, dish) != null


## A seated guest takes `dish` off the dining belt `belt`. In the dessert
## round their empty plate goes onto the other empties in front of them, or
## else onto the belt in the dessert's place (it rides off to be parked).
## Nothing is created or lost. True if they took it.
func take_from_belt(m: Customer, dish: DishItem, belt: Fixture) -> bool:
	if not can_take_from_belt(m, dish):
		return false
	var slot := _slot_for(m, dish)
	var order := _exact_order(m, dish)
	var bslot := belt.primary_slot()
	dish.detach()
	if slot.item:
		var old := slot.take() as DishItem
		var st := m.seat_table.get_component("SeatingTable") as SeatingTable
		var other := st.side_slot(m.seat_side, 0 if slot == st.side_slot(m.seat_side, 1) else 1)
		if other and other.item is DishItem and (other.item as DishItem).can_stack_with(old):
			(other.item as DishItem).receive(old)
		elif bslot and bslot.can_hold(old):
			bslot.put(old)
			old.set_meta(&"ride", DiningBelt.PARK_AFTER)
			old.mark_dirty()
		else:
			slot.put(old)
			bslot.put(dish)
			return false
	m.anim = CharacterRig.Anim.EAT
	return _deliver(m, dish, order, slot)


## Puts a served dish in front of guest `m` and settles what it earns.
func _deliver(m: Customer, dish: DishItem, order: Dictionary, slot: ItemSlot) -> bool:
	slot.put(dish)
	dish.bump()
	dish.mark_dirty()
	var r := Content.recipe(order["recipe"])
	var q := RecipeManager.dish_quality(dish)
	var strict := archetype.strictness
	var wait_frac := patience
	if q <= 0.0:
		# Refused: burnt, raw or spoiled food.
		Audio.play_at(&"customer_angry", m.global_position)
		world().fx.popup_text(m.global_position + Vector3(0, 2.0, 0), "%s?!" % RecipeManager.worst_stage(dish), Pal.UI_BAD)
		m.mood = maxf(m.mood - 0.3, 0.0)
		_wait_left -= 10.0
		dish.make_dirty()
		world().stats_add(&"refused", 1)
		return true
	order["served"] = true
	order["quality"] = q
	if q >= 0.95:
		world().stats_add(&"perfect", 1)
	if int(order.get("round", 1)) == 2:
		world().stats_add(&"desserts", 1)
	var sat := q * 0.65 + wait_frac * 0.35 - strict * (1.0 - q)
	# Wrong extras: they wanted tomato and got none, or got lettuce they didn't ask for.
	var diff := RecipeManager.extras_diff(order, dish)
	var wrong: int = diff["missing"].size() + diff["unwanted"].size()
	sat -= 0.15 * wrong
	# Disappointment from items crossed off the menu (counted once per guest).
	sat -= m.menu_penalty
	m.menu_penalty = 0.0
	sat = clampf(sat, 0.0, 1.0)
	order["satisfaction"] = sat
	satisfaction_sum += sat
	satisfaction_n += 1
	var price := RecipeManager.order_price(order) * archetype.spend * world().day.price_mult(r) * Stats.mul_of(world(), &"menu_spend")
	var tip := price * 0.25 * archetype.tip * sat * sat * (1.0 + world().day.tip_bonus() + manager.decor_bonus("tips")) * world().day.tips_mult() * Stats.mul_of(world(), &"tips")   # hook: F4
	if order.get("pad", false):
		tip *= manager.pad_tip()   # ordered on a pad: no personal touch   # hook: U1
	revenue += price + tip
	order["price"] = price
	order["tip"] = tip
	world().orders.mark_served(m, order)
	Events.order_served.emit(order["recipe"], q, dish.global_position)
	Audio.play_at(&"serve", dish.global_position)
	if wrong > 0:
		var what: StringName = diff["missing"][0] if not diff["missing"].is_empty() else diff["unwanted"][0]
		var word := Content.display_name(Content.base_ingredient(what)).to_lower()
		var msg := ("No %s?" % word) if not diff["missing"].is_empty() else ("I didn't want %s" % word)
		world().fx.popup_text(m.global_position + Vector3(0, 2.0, 0), msg, Pal.UI_WARN)
	else:
		world().fx.popup_text(m.global_position + Vector3(0, 2.0, 0), RecipeManager.quality_word(q), Pal.UI_GOOD if q >= 0.7 else Pal.UI_WARN)
	m.anim = CharacterRig.Anim.EAT
	m.eat_left = maxf(m.eat_left, r.eat_time / archetype.eat_speed / (1.0 + manager.decor_bonus("eat_speed")) / Stats.mul_of(world(), &"eat_speed"))   # hook: F4
	m.eat_total = m.eat_left
	m.done_eating = false
	_refresh_bubble(m)
	if state == State.WAITING_FOOD:
		state = State.EATING
	# Each delivery restores a little patience for the rest of the table.
	_wait_left = minf(_wait_left + 12.0, _wait_total)
	return true


func _refresh_bubble(m: Customer) -> void:
	var codes := []
	for o in m.orders:
		if not o.get("served", false):
			codes.push_back(RecipeManager.order_code(o))
	m.bubble = ("r:" + ",".join(codes)) if not codes.is_empty() else ""
	m.mark_dirty()


func _tick_eating(delta: float) -> void:
	var all_done := true
	for m in members:
		var waiting := false
		for o in m.orders:
			if not o.get("served", false):
				waiting = true
		if m.eat_left > 0.0:
			m.eat_left -= delta
			_sip(m)
			if m.eat_left <= 0.0 and not waiting:
				_finish_eating(m)
		elif not waiting and not m.done_eating and not m.orders.is_empty():
			_finish_eating(m)
		if not m.done_eating:
			all_done = false
	if all_done and not _start_dessert_round():
		_pay()


## Drinks go down while a guest drinks them (in quarters, so the dish only
## changes a few times).
func _sip(m: Customer) -> void:
	if m.eat_total <= 0.0 or m.seat_table == null:
		return
	var st := m.seat_table.get_component("SeatingTable") as SeatingTable
	if st == null:
		return
	var lv := float(DishPlating.quarters(clampf(m.eat_left / m.eat_total, 0.0, 1.0))) / 4.0
	for setting in 2:
		var s := st.side_slot(m.seat_side, setting)
		var d := s.item as DishItem if s else null
		if d and d.is_mug() and not d.dirty and not d.contents.is_empty() and not is_equal_approx(d.level, lv):
			d.level = lv
			d.rebuild_visual()
			d.mark_dirty()


func _finish_eating(m: Customer) -> void:
	m.done_eating = true
	m.anim = CharacterRig.Anim.SIT
	m.bubble = ""
	m.mark_dirty()
	var st := m.seat_table.get_component("SeatingTable") as SeatingTable if m.seat_table else null
	if st:
		for setting in 2:
			var s := st.side_slot(m.seat_side, setting)
			if s and s.item is DishItem:
				(s.item as DishItem).make_dirty()


# --- Paying / leaving -------------------------------------------------------------

func _pay() -> void:
	state = State.PAYING
	_timer = 1.6
	var sat := satisfaction_sum / maxf(satisfaction_n, 1)
	world().economy.add_sale(revenue, members[0].global_position + Vector3(0, 1.6, 0))
	world().day.record_group(self, sat, false)
	for m in members:
		m.bubble = "pay" if m == members[0] else ("happy" if sat > 0.8 else "")
		m.anim = CharacterRig.Anim.CHEER if sat > 0.85 else CharacterRig.Anim.SIT
		m.mark_dirty()
	# Mess: families and kids leave crumbs, some spills.
	var mess_chance := archetype.mess * (1.0 - manager.decor_bonus("tidy")) * Stats.mul_of(world(), &"mess")   # hook: F4
	for m in members:
		if m.is_child:
			mess_chance += 0.2
	if randf() < mess_chance and not tables.is_empty():
		var t: Fixture = tables[randi() % tables.size()]
		var st := t.get_component("SeatingTable") as SeatingTable
		if st:
			st.make_messy()
	if randf() < mess_chance * 0.35:
		var mm := members[randi() % members.size()]
		world().disasters.spawn_mess(&"crumbs" if randf() < 0.6 else &"spill", mm.global_position + Vector3(randf_range(-0.3, 0.3), 0, randf_range(-0.3, 0.3)))


## What the guests would still have paid for (orders not yet served).
func unserved_value() -> float:
	var v := 0.0
	for m in members:
		for o in m.orders:
			if not o.get("served", false):
				v += RecipeManager.order_price(o) * archetype.spend
	return v


## "Red table", or "A family in line" before they were seated.
func label() -> String:
	for t in tables:
		var st := (t as Fixture).get_component("SeatingTable") as SeatingTable if is_instance_valid(t) else null
		if st and st.number > 0:
			return "%s table" % SeatingTable.name_of(st.number)
	return "A %s group in line" % archetype.display_name.to_lower()


## Last orders: guests who were served finish up and pay; anyone still
## waiting for food leaves unhappy.
func go_home() -> void:
	if is_leaving():
		return
	world().orders.cancel_group(self)
	if satisfaction_n > 0:
		for m in members:
			_finish_eating(m)
		_pay()
	else:
		_get_upset()


func _get_upset() -> void:
	if upset or is_leaving():
		return
	if meal_round == 2:
		_skip_dessert()
		return
	upset = true
	var was_seated := state in [State.READY, State.WAITING_FOOD, State.EATING]
	Audio.play_at(&"customer_angry", members[0].global_position)
	world().fx.popup_text(members[0].global_position + Vector3(0, 2.1, 0), "We're leaving!", Pal.UI_BAD)
	world().fx.alert(members[0].global_position + Vector3(0, 1.0, 0), &"walkout", 8.0)   # hook: V2 (an arrow at the screen edge if it's off screen)
	world().orders.cancel_group(self)
	if revenue > 0.0:
		world().economy.add_sale(revenue * 0.6, members[0].global_position + Vector3(0, 1.6, 0))
	world().day.record_group(self, 0.0, true)
	for m in members:
		m.mood = 0.0
		m.bubble = "angry"
		m.anim = CharacterRig.Anim.UPSET
		m.mark_dirty()
	# Leave any served food behind as mess on the table
	if was_seated:
		for m in members:
			_finish_eating(m)
	_leave()


## Waited too long for dessert: they give up on it, pay for everything they
## had and leave a little disappointed. Not a walkout: the meal was served.
func _skip_dessert() -> void:
	Audio.play_at(&"customer_angry", members[0].global_position, -6.0)
	world().fx.popup_text(members[0].global_position + Vector3(0, 2.1, 0), "Forget dessert!", Pal.UI_WARN)
	world().orders.cancel_group(self)
	world().stats_add(&"desserts_missed", 1)
	# Counts as one more (unhappy) course in their verdict.
	satisfaction_n += 1
	for m in members:
		m.mood = minf(m.mood, 0.3)
		_finish_eating(m)
	_pay()


func _leave() -> void:
	state = State.LEAVING
	manager.release_tables(self)
	var exit_cell := manager.exit_cell()
	# Iterate a copy: members that can't path (or already stand on the exit)
	# leave immediately and are erased from `members`.
	for m in members.duplicate():
		m.seated = false
		if m.has_meta(&"bench"):
			m.remove_meta(&"bench")
		if m.bubble == "pay" or m.bubble == "think":
			m.bubble = ""
		m.anim = CharacterRig.Anim.IDLE
		m.speed = archetype.walk_speed * (1.25 if upset else 1.0)
		m.mark_dirty()
		var mm: Customer = m
		var cb := func(): _member_left(mm)
		if not m.walk_to_cell(exit_cell, cb):
			_member_left(m)


func _member_left(m: Customer) -> void:
	members.erase(m)
	if is_instance_valid(m):
		world().despawn(m)
	if members.is_empty():
		state = State.GONE
		manager.on_group_gone(self)
