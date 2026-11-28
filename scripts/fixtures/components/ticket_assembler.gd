class_name TicketAssembler
extends Assembler
## An assembler that reads the open order tickets instead of being set. It
## builds exactly what a guest is waiting for, extras included, oldest ticket
## first, and never a dish nobody ordered.
##
## The rule against double-booking (MakingRules.uncovered, docs/dev/
## MACHINES.md): a ticket is taken when a dish in the kitchen will already
## satisfy it (on a counter, a belt, in someone's hands, in an assembler's
## out spot, or a latte on its way to the coffee machine), or when another
## ticket assembler has claimed it. Each ticket assembler claims one ticket
## at a time and lets go of it the moment its dish is made (the dish then
## covers it), or when the ticket goes away. A plate a player is still
## building by hand can't be known about and is not counted.
##
## Oldest first, with one exception so a missing ingredient can't hold up
## the whole kitchen: if the oldest ticket's food isn't here but everything
## for a younger one is, the younger one goes ahead. It also gathers the
## ingredients of the next few waiting tickets on its tray.

## How often it re-reads the tickets (seconds).
const READ_EVERY := 0.5
## Tickets beyond the one it builds whose ingredients it gathers.
const LOOK_AHEAD := 3

var claim_id := -1
var claim_code := ""
var _ahead: Array = []
var _read_t := 0.0


func claimed_ticket() -> int:
	return claim_id


func current_code() -> String:
	return claim_code


func intake_codes() -> Array:
	var out := []
	if claim_code != "":
		out.push_back(claim_code)
	out.append_array(_ahead)
	return out


func idle_refusal() -> String:
	return "has no open ticket that needs it"


func idle_text() -> String:
	return "No open tickets to make"


func refresh_job(delta: float) -> void:
	_read_t -= delta
	if _read_t > 0.0:
		return
	_read_t = READ_EVERY
	read_tickets()


func _release() -> void:
	if claim_id >= 0 or claim_code != "":
		claim_id = -1
		claim_code = ""
		fixture.mark_dirty()


## Can this machine do any of the work for `code` from where it stands?
func _makeable(code: String) -> bool:
	var any := false
	for id in MakingRules.needs(code):
		if MakingRules.station_kind(id) == "":
			any = true
	if not any and not _pours_ahead(code):
		return false
	var d := dish()
	if d and not d.contents.is_empty():
		return _dish_fits(d, code)
	if d:
		return _dish_fits(d, code)
	return not _needs_before(code)


## A drink that is only poured (coffee, beer) is still this machine's work
## when the drink machine in front pours it: it gives the cup (A4: a coffee
## bar where one assembler and one machine make both lattes and coffees).
func _pours_ahead(code: String) -> bool:
	var front := neighbour(fixture.front_dir())
	var cb := front.get_component("CoffeeBrewer") as CoffeeBrewer if front else null
	if cb == null:
		return false
	for id in MakingRules.needs(code):
		if MakingRules.station_kind(id) != "after" or id != cb.product:
			return false
	return true


## Could the dish for `code` be finished with what is here now?
func _all_here(code: String) -> bool:
	var have: Array = dish().content_ids() if dish() else []
	var left: Array = []
	for id in MakingRules.minus(MakingRules.needs(code), have):
		if MakingRules.station_kind(id) == "":
			left.push_back(id)
	return MakingRules.within(left, staged_ids())


func read_tickets() -> void:
	var w := world()
	if w == null:
		return
	if claim_id >= 0:
		var open := false
		for o in w.orders.orders:
			if int(o["id"]) == claim_id:
				open = true
				break
		if not open:
			_release()
	var cands := []
	for o in MakingRules.uncovered(w, self, true):
		if _makeable(o["code"]):
			cands.push_back(o)
	var d := dish()
	var started := d != null and not d.contents.is_empty()
	var keep := false
	for o in cands:
		if o["id"] == claim_id:
			keep = true
	if not keep:
		_release()
	if claim_id < 0 or (not started and not _all_here(claim_code)):
		var pick := {}
		for o in cands:
			if _all_here(o["code"]):
				pick = o
				break
		if pick.is_empty() and claim_id < 0 and not cands.is_empty():
			pick = cands[0]
		if not pick.is_empty() and pick["id"] != claim_id:
			claim_id = pick["id"]
			claim_code = pick["code"]
			fixture.mark_dirty()
	# Gather for the next tickets only as far as the tray can hold them next
	# to what the claimed dish still needs (hook: X1). Taking more than fits
	# filled the tray with later tickets' food while the claimed one's last
	# ingredient waited behind them on the same belt: a jam.
	_ahead.clear()
	var pool := MakingRules.minus(staged_ids(), remaining())
	var budget := tray().size() - staged_ids().size() - MakingRules.minus(remaining(), staged_ids()).size()
	for o in cands:
		if o["id"] == claim_id or _ahead.size() >= look_ahead() or budget < 0:
			continue
		# What is already on the tray for it needs no more room.
		var need := tray_needs(o["code"])
		var k := MakingRules.minus(need, pool).size()
		if k > budget:
			budget = -1   # oldest first: nothing younger jumps the queue
			continue
		budget -= k
		pool = MakingRules.minus(pool, need)
		_ahead.push_back(o["code"])


## How many more of `id` it takes now. Besides the tickets it gathers for, it
## takes one thing at a time that a dish on today's menu uses while the tray
## has room to spare beyond the claimed dish: something let through for a
## ticket that has since gone (the guests gave up on dessert) or moved back
## in the queue would otherwise block its belt for good. It waits on the tray
## for the next ticket that wants it (hook: X1).
func wanted(id: StringName) -> int:
	var n := super.wanted(id)
	if n > 0 or claim_code == "":
		return n
	var d := Content.item(id)
	if d == null or d.melt_seconds > 0.0 or MakingRules.station_kind(id) != "":
		return n
	var used := false
	for r in RecipeManager.menu_recipes():
		if r.required.has(id) or r.optional.has(id):
			used = true
	if not used:
		return n
	var free := tray().size() - staged_ids().size()
	return 1 if free - 1 >= MakingRules.minus(remaining(), staged_ids()).size() else n


## What a dish for `code` puts on the tray on its way (everything the
## assembler adds itself).
static func tray_needs(code: String) -> Array[StringName]:
	var out: Array[StringName] = []
	for id in MakingRules.needs(code):
		if MakingRules.station_kind(id) == "":
			out.push_back(id)
	return out


## Tickets beyond the one it builds whose food it gathers (Wider Ticket
## Board adds more). # hook: U1
func look_ahead() -> int:
	return LOOK_AHEAD + int(stat_add(&"ticket_lookahead"))


func on_dish_in(_d: DishItem) -> void:
	_read_t = 0.0
	read_tickets()


func on_built(_d: DishItem, _code: String) -> void:
	# The dish itself covers the ticket from now on.
	_release()
	_read_t = 0.0


func machine_tick(delta: float) -> void:
	super.machine_tick(delta)
	var d := dish()
	if claim_code == "" and d and not d.contents.is_empty() and (asked == Lamp.WAIT or asked == Lamp.IDLE):
		set_status(Lamp.WAIT, "Holding %s until a ticket wants it" % d.display_name().to_lower())


func _use_query(_held: Item) -> Dictionary:
	return {"label": "It reads the order tickets by itself", "blocked": true}


func perform(actor: Node, verb: int, delta: float) -> bool:
	if verb == GameConst.Verb.USE:
		return false
	return super.perform(actor, verb, delta)


func status_text() -> String:
	if why == "":
		return ""
	if claim_code == "":
		return why
	return "Ticket: %s · %s" % [MakingRules.job_name(claim_code).to_lower(), why]


func get_state() -> Dictionary:
	var d := super.get_state()
	if claim_id >= 0:
		d["c"] = claim_id
		d["cc"] = claim_code
	return d


func set_state(d: Dictionary) -> void:
	super.set_state(d)
	claim_id = int(d.get("c", -1))
	claim_code = String(d.get("cc", ""))
