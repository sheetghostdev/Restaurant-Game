class_name LarderHopper
extends Hopper
## The Dining Car Express's ice-box larder: a tall chilled hopper that holds
## three crates of the same food and feeds a line one unit at a time, oldest
## crate first. On the train stock only comes aboard at the stops, so this is
## where a stop's shopping waits, cold, in a single cell of a narrow galley.
## Empties go on the stack underneath like any hopper's.

## Slots 0..2 are the crates (front one first), then the chute, then empties.
const CRATES := 3


func _ready() -> void:
	super._ready()
	mouth_slot = CRATES
	empties_slot = CRATES + 1


func crate_slots() -> Array[ItemSlot]:
	var out: Array[ItemSlot] = []
	for i in CRATES:
		out.push_back(fixture.slot(i))
	return out


## The crate it feeds from: the first with something left in it.
func crate() -> CrateItem:
	var any: CrateItem = null
	for s in crate_slots():
		var c := s.item as CrateItem
		if c and c.count > 0:
			return c
		if c and any == null:
			any = c
	return any


func units_left() -> int:
	var n := 0
	for s in crate_slots():
		if s.item is CrateItem:
			n += (s.item as CrateItem).count
	return n


func content_id() -> StringName:
	for s in crate_slots():
		var c := s.item as CrateItem
		if c and c.count > 0:
			return c.content_id
	return holds


## Three crates of its food when full.
func full_units() -> int:
	return super.full_units() * CRATES


## Room for more of its food: each free or empty spot holds a crate.
func room() -> int:
	if holds == &"":
		return 0
	var sd := Content.supply_for_item(holds)
	var q := sd.quantity if sd else 0
	var n := 0
	for s in crate_slots():
		var c := s.item as CrateItem
		if c == null or c.count <= 0:
			n += q
		else:
			n += maxi(0, c.capacity - c.count)
	return n


func _left_text() -> String:
	var n := units_left()
	var id := content_id()
	if id == &"":
		return "Waiting for a crate"
	return "%d %s left" % [n, Automation.plural(Content.display_name(id).to_lower(), n)]


## An empty crate off its spot onto the stack underneath.
func _clear_empty() -> bool:
	var es := fixture.slot(empties_slot)
	for s in crate_slots():
		var c := s.item as CrateItem
		if c and c.count <= 0:
			var held := es.item as CrateItem
			if held == null:
				es.put(s.take())
				c.mark_dirty()
				return true
			if held.empties + c.empties + 2 <= max_empties and held.can_receive(c):
				held.receive(c)
				return true
	return false


func _free_spot() -> ItemSlot:
	for s in crate_slots():
		if s.item == null:
			return s
	if _clear_empty():
		for s in crate_slots():
			if s.item == null:
				return s
	return null


func machine_insert(it: Item, _from: Vector2i) -> bool:
	if it is CrateItem:
		var cr := it as CrateItem
		if cr.count <= 0:
			return false
		var id := content_id()
		if id != &"" and cr.content_id != id:
			return false
		if holds == &"":
			set_holds(cr.content_id)
		# Top up a part-used crate of the same food first.
		for s in crate_slots():
			var c := s.item as CrateItem
			if c and c.count > 0 and c.count < c.capacity and c.can_receive(cr):
				c.receive(cr)
				fixture.mark_dirty()
				if Automation._absorbed(cr):
					return true
		var spot := _free_spot()
		if spot == null:
			return false
		spot.put(cr)
		cr.mark_dirty()
		fixture.mark_dirty()
		return true
	var cur := crate()
	if cur and cur.count > 0 and cur.can_receive(it):
		cur.receive(it)
		fixture.mark_dirty()
		return true
	return false


func refuse_reason(it: Item, _from: Vector2i) -> String:
	if it is CrateItem:
		if (it as CrateItem).count <= 0:
			return "doesn't take empty crates"
		var id := content_id()
		if id != &"" and (it as CrateItem).content_id != id:
			return "only holds %s" % Content.display_name(id).to_lower()
		return "is full: three crates already"
	return "only takes crates" if it else "is full"


func has_room(_from: Vector2i) -> bool:
	for s in crate_slots():
		var c := s.item as CrateItem
		if c == null or c.count <= 0 or c.count < c.capacity:
			return true
	return false


func query(actor: Node, verb: int) -> Dictionary:
	if verb != GameConst.Verb.GRAB:
		return super.query(actor, verb)
	var held: Item = actor.held()
	if held is CrateItem and (held as CrateItem).count > 0:
		var id := content_id()
		if id != &"" and (held as CrateItem).content_id != id:
			return {"label": "It only holds %s" % Content.display_name(id).to_lower(), "blocked": true}
		return {"label": "Load the crate"} if has_room(Automation.NO_CELL) else {"label": "It's full", "blocked": true}
	if held == null:
		if fixture.slot(empties_slot).item:
			return {"label": "Take the empty crates"}
		for s in crate_slots():
			if s.item is CrateItem and (s.item as CrateItem).count <= 0:
				return {"label": "Take the empty crate"}
	return {}


func perform(actor: Node, verb: int, delta: float) -> bool:
	if verb != GameConst.Verb.GRAB:
		return super.perform(actor, verb, delta)
	var held: Item = actor.held()
	if held is CrateItem and (held as CrateItem).count > 0:
		var cr: Item = actor.take_held()
		if machine_insert(cr, Automation.NO_CELL):
			Audio.play_at(&"drop_heavy", fixture.global_position)
			return true
		actor.hold(cr)
		return false
	if held == null:
		var es := fixture.slot(empties_slot)
		var it: Item = es.item
		if it == null:
			for s in crate_slots():
				if s.item is CrateItem and (s.item as CrateItem).count <= 0:
					it = s.item
					break
		if it:
			actor.hold(it)
			it.mark_dirty()
			fixture.mark_dirty()
			Audio.play_at(&"pickup", fixture.global_position)
			return true
	return false
