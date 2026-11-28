class_name Hopper
extends Machine
## Holds one crate and lets one unit at a time down its chute onto whatever
## stands in front (a belt, a chopper, a counter). A fresh crate can come from
## a player, an arm or a belt; the empty one is stacked on the side for
## someone to take to the loading dock. The cold hopper keeps its crate
## chilled like a fridge (its slots are marked cold, and it needs power).
##
## It remembers what it holds (`holds`): learned from the first crate put
## in, or set with USE holding a crate or one of the food (USE with empty
## hands, while it is empty, forgets it). A sign above it shows the food and
## how many are left (the number turns amber while it is running low, red
## once it is empty); the lamp is amber for both, at once: it is waiting
## for a crate, not broken. The Stocker keeps it topped up (StaffBrain, package A4).

@export var interval := 1.4:
	get: return interval / stat_mul(&"arm_speed")
@export var crate_slot := 0
@export var mouth_slot := 1
@export var empties_slot := 2
@export var gauge_path: NodePath
## Empty crates the side stack holds before it has to be cleared.
@export var max_empties := 4:
	get: return max_empties + int(stat_add(&"hopper_empties"))   # hook: U1
## Where the sign floats (local space): above the back of the bin.
@export var sign_pos := Vector3(-0.3, 1.2, -0.3)

## Item id of the food this hopper is set to hold; &"" = not set yet.
var holds: StringName = &""

var t := 0.0
var _gauge: Node3D
var _gauge_key := ""
var _sign: Node3D
var _sign_count: Label3D
var _shown_sign := "~"
var _count_key := -1


func _ready() -> void:
	super._ready()
	takes_input = true
	if not gauge_path.is_empty():
		_gauge = get_node_or_null(gauge_path)


func crate() -> CrateItem:
	var s := fixture.slot(crate_slot)
	return s.item as CrateItem if s else null


func units_left() -> int:
	var c := crate()
	return c.count if c else 0


## Units it holds when full: one crate of its food.
func full_units() -> int:
	var sd := Content.supply_for_item(holds) if holds != &"" else null
	return sd.quantity if sd else 0


## Units still to come out: in the crate(s) and the one waiting in the chute.
func stock_left() -> int:
	var n := units_left()
	var m := fixture.slot(mouth_slot).item if fixture else null
	if m and holds != &"" and m.def_id == holds:
		n += 1
	return n


## At or below this many it warns (amber) and the Stocker tops it up.
func low_at() -> int:
	return maxi(2, int(ceil(full_units() * 0.25)))


func is_low() -> bool:
	return holds != &"" and stock_left() <= low_at()


## Sets the food it holds (&"" forgets it).
func set_holds(id: StringName) -> void:
	if id == holds:
		return
	holds = id
	why = ""
	_show_sign()
	if fixture:
		fixture.mark_dirty()


## Would it take a crate of `id`? (Anything until it is set.)
func takes_food(id: StringName) -> bool:
	return holds == &"" or id == holds


## The Stocker's view: how many units of its food it has room for now (0 if
## the stack of empties underneath must be cleared first).
func room() -> int:
	if holds == &"":
		return 0
	var c := crate()
	if c == null:
		return full_units()
	if c.count <= 0:
		var es := fixture.slot(empties_slot).item as CrateItem
		if es != null and es.empties + 2 > max_empties:
			return 0
		return full_units()
	return maxi(0, c.capacity - c.count)


## Empty crates waiting on the stack underneath.
func empties_waiting() -> int:
	var es := fixture.slot(empties_slot).item as CrateItem
	return es.empties + 1 if es else 0


func machine_tick(delta: float) -> void:
	if not check_working():
		return
	var mouth := fixture.slot(mouth_slot)
	var c := crate()
	if c and c.count > 0 and holds == &"":
		set_holds(c.content_id)
	if mouth.item == null:
		if c == null or c.count <= 0:
			t = 0.0
			if holds == &"":
				set_status(Lamp.IDLE, "Waiting for a crate")
			elif c == null:
				set_status(Lamp.WAIT, "Empty: bring a crate of %s" % _food_words(2), true)
			else:
				set_status(Lamp.WAIT, "Empty: swap in a fresh crate", true)
			return
		t += delta
		if t < interval:
			_show_left()
			return
		t = 0.0
		var one := c.take_one()
		if one == null:
			return
		mouth.put(one)
		one.mark_dirty()
		fixture.mark_dirty()
	if pass_slot(mouth, fixture.front_dir()):
		Audio.play_at(&"hopper_drop", fixture.global_position, -10.0)  # hook: W1
		_show_left()
		fixture.mark_dirty()
	elif is_low() and asked != Lamp.STOP:
		# Queued behind a valve or a belt, but running low: say so (amber).
		set_status(Lamp.WAIT, "Running low: " + _left_text(), true)


## Green with what's left, or amber once it is running low.
func _show_left() -> void:
	if is_low():
		set_status(Lamp.WAIT, "Running low: " + _left_text(), true)
	else:
		set_status(Lamp.GO, _left_text())


## "tomatoes" / "tomato": the food it holds, for status lines.
func _food_words(n: int) -> String:
	return Automation.plural(Content.display_name(holds).to_lower(), n) if holds != &"" else "food"


func _left_text() -> String:
	var c := crate()
	if c == null:
		return "Waiting for a crate"
	var cd := c.content_def()
	return "%d %s left" % [c.count, Automation.plural(cd.display_name.to_lower() if cd else "unit", c.count)]


# -----------------------------------------------------------------------------
# Taking crates
# -----------------------------------------------------------------------------

## A fresh crate in, the empty one onto the side stack. False if there is
## nowhere for the empty to go.
func _swap_in(it: CrateItem) -> bool:
	var s := fixture.slot(crate_slot)
	var old := crate()
	if old and old.count > 0:
		return false
	if old:
		var es := fixture.slot(empties_slot)
		var held := es.item as CrateItem
		if held == null:
			es.put(old)
			old.mark_dirty()
		elif held.empties + old.empties + 2 <= max_empties and held.can_receive(old):
			held.receive(old)   # stacks: the stack's count goes up, nothing is lost
		else:
			return false
	s.put(it)
	it.mark_dirty()
	fixture.mark_dirty()
	return true


## Puts an empty crate on the stack under the hopper; false if there's no room.
func _stack_empty(cr: CrateItem) -> bool:
	var es := fixture.slot(empties_slot)
	var held := es.item as CrateItem
	if held == null:
		cr.detach()
		es.put(cr)
		cr.mark_dirty()
		return true
	if held.empties + cr.empties + 2 <= max_empties and held.can_receive(cr):
		cr.detach()
		held.receive(cr)
		return true
	return false


func machine_insert(it: Item, _from: Vector2i) -> bool:
	var c := crate()
	if it is CrateItem:
		var cr := it as CrateItem
		if cr.count <= 0 or not takes_food(cr.content_id):
			return false
		if holds == &"":
			set_holds(cr.content_id)
		if c and c.count > 0:
			if not c.can_receive(cr):
				return false
			c.receive(cr)   # pour it in; any units that don't fit stay in the crate
			fixture.mark_dirty()
			# Poured out to the last unit: the empty crate is stacked under
			# the hopper too, or it would block the shelf or belt it came off
			# with an empty crate nothing takes (hook: X1).
			if cr.count <= 0 and _stack_empty(cr):
				return true
			return Automation._absorbed(cr)
		return _swap_in(cr)
	# A single unit of the same thing goes back in the crate.
	if c and c.can_receive(it):
		c.receive(it)
		fixture.mark_dirty()
		return true
	return false


func refuse_reason(it: Item, _from: Vector2i) -> String:
	var c := crate()
	if it is CrateItem:
		if (it as CrateItem).count <= 0:
			return "doesn't take empty crates"
		if not takes_food((it as CrateItem).content_id):
			return "is set to hold %s" % _food_words(2)
		if c and c.count > 0:
			return "already holds %s" % c.display_name().to_lower()
		return "has no room for another empty crate"
	if it:
		return "only takes crates"
	return "is full"


func has_room(_from: Vector2i) -> bool:
	var c := crate()
	return c == null or c.count <= 0 or c.count < c.capacity


## Arms take the unit waiting in the chute, or one straight from the crate.
func machine_extract(_to: Vector2i) -> Item:
	var mouth := fixture.slot(mouth_slot)
	if mouth.item:
		fixture.mark_dirty()
		return mouth.take()
	var c := crate()
	if c and c.count > 0:
		fixture.mark_dirty()
		return c.take_one()
	return null


func machine_peek() -> String:
	var mouth := fixture.slot(mouth_slot)
	if mouth.item:
		return Automation.kind_key(mouth.item)
	var c := crate()
	if c and c.count > 0:
		return String(c.content_id) + ("~spoiled" if c.spoiled else "")
	return ""


# -----------------------------------------------------------------------------
# Players
# -----------------------------------------------------------------------------

func query(actor: Node, verb: int) -> Dictionary:
	if verb == GameConst.Verb.USE:
		return _use_query(actor.held())
	if verb != GameConst.Verb.GRAB:
		return super.query(actor, verb)
	var held: Item = actor.held()
	var c := crate()
	if held is CrateItem and (held as CrateItem).count > 0 and not takes_food((held as CrateItem).content_id):
		return {"label": "It is set to hold %s" % _food_words(2), "blocked": true}
	if held is CrateItem and (held as CrateItem).count > 0 and c and c.count <= 0:
		return {"label": "Swap in the fresh crate"}
	if held == null:
		var es := fixture.slot(empties_slot)
		if es.item:
			return {"label": "Take the empty crates"}
		var mouth := fixture.slot(mouth_slot)
		if mouth.item and c == null:
			return {"label": "Pick up %s" % mouth.item.display_name()}
	return {}


func perform(actor: Node, verb: int, delta: float) -> bool:
	if verb == GameConst.Verb.USE:
		var q := _use_query(actor.held())
		if q.is_empty() or q.get("blocked", false):
			return false
		set_holds(_food_of(actor.held()))
		Audio.play_at(&"ui_click", fixture.global_position)
		return true
	if verb != GameConst.Verb.GRAB:
		return super.perform(actor, verb, delta)
	var held: Item = actor.held()
	var c := crate()
	if held is CrateItem and (held as CrateItem).count > 0 and c and c.count <= 0:
		# Swap by hand: the empty one goes into the player's hands.
		if not takes_food((held as CrateItem).content_id):
			return false
		var fresh: CrateItem = actor.take_held()
		var old := fixture.slot(crate_slot).take()
		fixture.slot(crate_slot).put(fresh)
		actor.hold(old)
		fresh.mark_dirty()
		old.mark_dirty()
		Audio.play_at(&"drop_heavy", fixture.global_position)
		fixture.mark_dirty()
		return true
	if held == null:
		var es := fixture.slot(empties_slot)
		var mouth := fixture.slot(mouth_slot)
		var it := es.item if es.item else (mouth.item if c == null else null)
		if it:
			actor.hold(it)
			it.mark_dirty()
			Audio.play_at(&"pickup", fixture.global_position)
			return true
	return false


## The food a held thing names: a crate's contents, or one unit of food that
## comes in crates.
func _food_of(it: Item) -> StringName:
	if it is CrateItem:
		return (it as CrateItem).content_id if (it as CrateItem).count > 0 else &""
	if it is FoodItem and Content.supply_for_item(it.def_id) != null:
		return it.def_id
	return &""


## USE holding a crate (or one of the food) sets what it holds; USE with
## empty hands forgets it, only while it is empty (so it never holds one
## food while set to another).
func _use_query(held: Item) -> Dictionary:
	if held:
		var id := _food_of(held)
		if id == &"":
			return {}
		if id == holds:
			return {"label": "Already holds %s" % _food_words(2), "blocked": true}
		if units_left() > 0 and crate().content_id != id:
			return {"label": "Empty it first: it holds %s" % _food_words(2), "blocked": true}
		return {"label": "Hold %s here" % Automation.plural(Content.display_name(id).to_lower(), 2)}
	if holds != &"" and units_left() <= 0:
		return {"label": "Forget %s" % _food_words(2)}
	return {}


func output_cells() -> Array[Vector2i]:
	return [fixture.front_cell()]


func status_text() -> String:
	var t0 := super.status_text()
	if holds == &"" or t0.to_lower().contains(Content.display_name(holds).to_lower()):
		return t0
	return "%s · Holds %s" % [t0, _food_words(2)] if t0 != "" else "Holds %s" % _food_words(2)


func get_state() -> Dictionary:
	var d := super.get_state()
	if holds != &"":
		d["h"] = String(holds)
	return d


func set_state(d: Dictionary) -> void:
	super.set_state(d)
	var h := StringName(String(d.get("h", "")))
	if h != holds and (h == &"" or Content.item(h) != null):
		holds = h
		_show_sign()


func _process(_delta: float) -> void:
	if fixture == null:
		return
	_show_count()
	if _gauge == null:
		return
	var c := crate()
	var frac := clampf(float(c.count) / maxf(c.capacity, 1), 0.0, 1.0) if c else 0.0
	var key := "%.2f" % frac
	if key == _gauge_key:
		return
	_gauge_key = key
	_gauge.visible = frac > 0.0
	_gauge.scale = Vector3(1, maxf(frac, 0.02), 1)
	var col := c.content_def().color if c and c.content_def() else Pal.MUSTARD
	for mi in Item._mesh_instances(_gauge):
		mi.set_instance_shader_parameter(&"mult", Vector3(col.r, col.g, col.b))


# -----------------------------------------------------------------------------
# The sign: what it holds and how many are left
# -----------------------------------------------------------------------------

func _show_sign() -> void:
	if fixture == null or not fixture.is_inside_tree() or _shown_sign == String(holds):
		return
	_shown_sign = String(holds)
	if _sign:
		_sign.queue_free()
		_sign = null
		_sign_count = null
	if holds == &"":
		return
	_sign = Node3D.new()
	_sign.position = sign_pos
	fixture.add_child(_sign)
	_sign.add_child(Models.instance(&"filter_sign"))
	var info := Automation.kind_model(String(holds))
	if not info.is_empty():
		var m := Models.instance(info["model"])
		m.position = Vector3(0, 0.1, 0)
		m.scale = Vector3.ONE * float(info["scale"])
		_sign.add_child(m)
	_sign_count = Label3D.new()
	_sign_count.font = load("res://art/fonts/AlfaSlabOne-Regular.ttf")
	_sign_count.font_size = 40
	_sign_count.pixel_size = 0.004
	_sign_count.outline_size = 10
	_sign_count.outline_modulate = Pal.UI_INK
	_sign_count.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_sign_count.position = Vector3(0.22, 0.14, 0)
	_sign.add_child(_sign_count)
	_count_key = -1


## The number on the sign: white, amber while low, red when empty.
func _show_count() -> void:
	if _shown_sign != String(holds):
		_show_sign()
	if _sign_count == null:
		return
	var n := stock_left()
	var key := n * 4 + (2 if n <= 0 else (1 if is_low() else 0))
	if key == _count_key:
		return
	_count_key = key
	_sign_count.text = str(n)
	_sign_count.modulate = LAMP_COLORS[Lamp.STOP] if n <= 0 else (LAMP_COLORS[Lamp.WAIT] if is_low() else Color.WHITE)
