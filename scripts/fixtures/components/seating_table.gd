class_name SeatingTable
extends FixtureComponent
## A dining table. Adjacent tables form a cluster that seats one group, so
## players can push tables together for big families. Chairs come with the
## table: every side facing free dining-room floor gets one
## (not the sides joined to another table, against a wall or blocked by
## something solid). Each side has a food and a drink place setting (slots).
##
## Players interact with tables to take orders (USE), serve dishes (GRAB),
## clear dirty dishes (GRAB) and wipe crumbs (hold USE).

const SIDES := [Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0)]

var number := 0
var messy := false
var wipe := 0.0
var _view := {}        ## seated group as clients see it (see _group_view)
var _crumbs: Node3D
var _cloth: Node3D
var _painted := -1
var _chairs: Node3D    ## chair models, placed in world space around the table
var _chairs_key := ""
## An order pad is fitted (package A3): guests order on it by themselves.
var pad := false
var _pad_vis: Node3D
var _pad_screen: MeshInstance3D
var _pad_lit := -1

## What fitting an order pad to a table costs (needs the Order Pad plans).
const PAD_PRICE := 40.0
const PAD_PLANS := &"bp_order_pad"

## Table colours, in table-number order. Tickets name tables by colour
## ("Red table") instead of numbers nobody wants to memorise.
const COLORS := [
	["Red", Color("d9483b")], ["Blue", Color("3d7fd1")], ["Yellow", Color("f2c230")],
	["Green", Color("4fa85a")], ["Purple", Color("8e5cc4")], ["Orange", Color("ef8a2c")],
	["Pink", Color("e979a6")], ["Teal", Color("2fa7a0")], ["Brown", Color("8a5a3c")],
	["Grey", Color("8d9196")],
]


static func color_of(table_number: int) -> Color:
	if table_number <= 0:
		return Color.WHITE
	return COLORS[(table_number - 1) % COLORS.size()][1]


## "Red", or "Red 2" for the eleventh table onwards.
static func name_of(table_number: int) -> String:
	if table_number <= 0:
		return "Unknown"
	var base: String = COLORS[(table_number - 1) % COLORS.size()][0]
	var lap := (table_number - 1) / COLORS.size()
	return base if lap == 0 else "%s %d" % [base, lap + 1]


func _paint_cloth() -> void:
	if _cloth == null or not _cloth.is_inside_tree() or _painted == number:
		return
	_painted = number
	var c := color_of(number)
	for mi in Item._mesh_instances(_cloth):
		mi.set_instance_shader_parameter(&"mult", Vector3(c.r, c.g, c.b))


func _ready() -> void:
	# A coloured cloth names the table ("Red table") on the order tickets.
	_cloth = Models.instance(&"table_cloth")
	_cloth.position = Vector3(0, 0.72, 0)
	fixture.add_child.call_deferred(_cloth)
	_paint_cloth.call_deferred()


## Slot for a given world side (0..3) and setting (0 food, 1 drink).
func side_slot(side: int, setting: int) -> ItemSlot:
	# Slots are authored in table-local space; convert world side to local.
	var local_side := posmod(side - _side_shift(), 4)
	return fixture.slot(local_side * 2 + setting)


func _side_shift() -> int:
	# rot r rotates local sides counter-clockwise; SIDES are in world order
	# N, E, S, W which corresponds to a clockwise sequence seen from above.
	match fixture.rot:
		1: return 3
		2: return 2
		3: return 1
	return 0


func seat_world_dir(side: int) -> Vector2i:
	return SIDES[side]


func chair_cell(side: int) -> Vector2i:
	return fixture.cell + SIDES[side]


## The sides that get a chair: free dining-room floor next to the table.
func seated_sides() -> Array[int]:
	var out: Array[int] = []
	var w := world()
	if w == null or w.grid == null or fixture.lifted:
		return out
	var g := w.grid
	for i in 4:
		var c := chair_cell(i)
		if g.wall_between(fixture.cell, c) or not g.is_customer_area(c):
			continue
		var f := g.fixture_at(c)
		if f and not f.lifted and f != fixture:
			# Joined to another table, or something solid is in the way. (A
			# rug or wall art doesn't stop a chair.)
			if f.get_component("SeatingTable") or (f.def and f.def.blocks_movement):
				continue
		if _claimed_by_other(c):
			continue
		out.push_back(i)
	return out


## Two tables one cell apart would both put a chair in the cell between them:
## the one nearer the top-left keeps it.
func _claimed_by_other(c: Vector2i) -> bool:
	var g := world().grid
	for d in SIDES:
		var n: Vector2i = c + d
		if n == fixture.cell:
			continue
		var t := g.fixture_at(n)
		if t == null or t.lifted or t.get_component("SeatingTable") == null or g.wall_between(n, c):
			continue
		if n.x < fixture.cell.x or (n.x == fixture.cell.x and n.y < fixture.cell.y):
			return true
	return false


## Chair models on the seated sides, rebuilt when the sides change (a table
## pushed alongside, a plant put in the way, the table picked up).
func _update_chairs() -> void:
	var sides := seated_sides()
	var key := "%s|%s|%s" % [fixture.cell, sides, fixture.lifted]
	if key == _chairs_key:
		return
	_chairs_key = key
	if _chairs == null:
		_chairs = Node3D.new()
		_chairs.top_level = true
		fixture.add_child(_chairs)
	for c in _chairs.get_children():
		c.queue_free()
	_chairs.global_transform = Transform3D.IDENTITY
	for side in sides:
		var m := Models.instance(&"chair")
		var d: Vector2i = SIDES[side]
		m.position = GameConst.cell_center(chair_cell(side))
		m.rotation.y = atan2(-d.x, -d.y)   # facing the table
		_chairs.add_child(m)


func has_dirty_dishes() -> bool:
	for s in fixture.slots:
		if s.item is DishItem and (s.item as DishItem).dirty:
			return true
	return false


func has_items() -> bool:
	for s in fixture.slots:
		if s.item:
			return true
	return false


func group() -> CustomerGroup:
	var w := world()
	if w == null or w.customers == null:
		return null
	return w.customers.group_at_table(fixture)


func is_clean() -> bool:
	return not messy and not has_items()


# -----------------------------------------------------------------------------
# Interaction
# -----------------------------------------------------------------------------

## The seated group reduced to what interaction hints need. Groups only exist
## on the server, so this is replicated in the table state for clients.
func _group_view() -> Dictionary:
	if not Net.is_authority():
		return _view
	var g := group()
	if g == null:
		return {}
	var want := []
	if g.state_waiting_food():
		for m in g.members:
			for o in m.orders:
				if not o.get("served", false):
					want.push_back(RecipeManager.order_code(o))
	return {"o": g.can_take_order(), "w": g.state_waiting_food(), "l": g.is_leaving(), "s": g.status_text(), "r": want}


func _wants(view: Dictionary, d: DishItem) -> bool:
	if Net.is_authority():
		var g := group()
		return g != null and g.find_member_for(d, fixture) != null
	for code in view.get("r", []):
		var r := Content.recipe(RecipeManager.parse_code(String(code))["recipe"])
		if r and RecipeManager.satisfies(r, d):
			return true
	return false


func server_tick(_delta: float) -> void:
	# Re-send the table when its group's visible state changes.
	if not Net.is_online():
		return
	var v := _group_view()
	if v != _view:
		_view = v
		fixture.mark_dirty()


func query(actor: Node, verb: int) -> Dictionary:
	var held: Item = actor.held()
	var gv := _group_view()
	var seated := not gv.is_empty()
	if verb == GameConst.Verb.USE:
		if gv.get("o", false):
			return {"label": "Take order", "anim": CharacterRig.Anim.THINK}
		if messy and (not seated or gv.get("l", false)):
			return {"label": "Wipe table", "hold": true, "anim": CharacterRig.Anim.WIPE, "progress": wipe / 1.2}
		return _pad_query(held, seated)
	# GRAB
	if held is DishItem:
		var d := held as DishItem
		if d.dirty:
			if can_clear_into(d):
				return {"label": "Clear dishes"}
			return {}
		if not d.contents.is_empty() or d.is_mug():
			if seated and _wants(gv, d):
				var r := d.recipe()
				return {"label": "Serve %s" % (r.display_name if r else d.display_name())}
			if gv.get("w", false):
				return {"label": "Nobody here ordered that", "blocked": true}
		return {}
	if held == null and has_dirty_dishes():
		return {"label": "Clear dishes"}
	return {}


func perform(actor: Node, verb: int, delta: float) -> bool:
	var held: Item = actor.held()
	var g := group()
	if verb == GameConst.Verb.USE:
		if g and g.can_take_order():
			g.take_order(actor)
			return true
		if messy and (g == null or g.is_leaving()):
			wipe += delta
			if wipe >= 1.2:
				wipe = 0.0
				messy = false
				Audio.play_at(&"mop_loop", fixture.global_position, -6.0, 1.4)
				world().fx.sparkle(fixture.global_position + Vector3(0, 0.9, 0), Color(1, 1, 1))
				fixture.mark_dirty()
			return true
		return _pad_perform(held, g != null)
	if held is DishItem:
		var d := held as DishItem
		if d.dirty:
			return _clear_into(actor, d)
		if g:
			return g.serve(actor, d, fixture)
		return false
	if held == null and has_dirty_dishes():
		return _clear_into(actor, null)
	return false


## True if at least one dirty dish here fits onto `pile` (null = empty hands).
func can_clear_into(pile: DishItem) -> bool:
	for s in fixture.slots:
		if s.item is DishItem and (s.item as DishItem).dirty:
			if pile == null or pile.count() + s.item.count() <= pile.max_stack():
				return true
	return false


func _clear_into(actor: Node, pile: DishItem) -> bool:
	var took := false
	for s in fixture.slots:
		if s.item is DishItem and (s.item as DishItem).dirty:
			var d := s.item as DishItem
			if pile == null:
				pile = s.take() as DishItem
				actor.hold(pile)
				took = true
			elif pile.count() + d.count() <= pile.max_stack():
				s.take()
				pile.plates += d.plates
				pile.mugs += d.mugs
				world().despawn(d)
				took = true
	if took and pile:
		pile.rebuild_visual()
		pile.mark_dirty()
		Audio.play_at(&"dish_stack", fixture.global_position)
		fixture.mark_dirty()
	return took


# -----------------------------------------------------------------------------
# Order pad (package A3)
# -----------------------------------------------------------------------------

## Fitting or taking off an order pad: USE with empty hands on an empty
## table in a calm phase (morning or evening), like fitting an item hatch.
func _pad_query(held: Item, seated: bool) -> Dictionary:
	var w := world()
	if held != null or seated or w == null or w.day == null or not w.is_calm():
		return {}
	if pad:
		return {"label": "Take off the order pad (+%s back)" % GameConst.money(PAD_PRICE)}
	if w.build and w.build.has_blueprint(PAD_PLANS):
		return {"label": "Fit an order pad (%s)" % GameConst.money(PAD_PRICE)}
	return {}


func _pad_perform(held: Item, seated: bool) -> bool:
	if _pad_query(held, seated).is_empty():
		return false
	if pad:
		# Refunded in full (an undone expense, not income), so fitting one by
		# mistake costs nothing.
		world().economy.charge(-PAD_PRICE, "Order pad taken off")
		set_pad(false)
	else:
		if not world().economy.spend(PAD_PRICE, "Order pad"):
			return false
		set_pad(true)
	Audio.play_at(&"construct", fixture.global_position, -6.0)
	world().fx.dust(fixture.global_position + Vector3(0, 0.7, 0))
	return true


func set_pad(on: bool) -> void:
	pad = on
	fixture.mark_dirty()


## The pad on the table top: a little tablet whose screen lights while the
## table orders on it.
func _show_pad() -> void:
	if pad and _pad_vis == null:
		_pad_vis = Models.instance(&"order_pad")
		_pad_vis.position = Vector3(0.3, 0.72, -0.3)
		_pad_vis.rotation.y = PI * 0.25
		_pad_vis.scale = Vector3.ONE * 1.5   # drawn larger than life, like the food
		fixture.add_child(_pad_vis)
		_pad_screen = Models.instance(&"order_pad_screen") as MeshInstance3D
		_pad_screen.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_pad_vis.add_child(_pad_screen)
		_pad_lit = -1
	elif not pad and _pad_vis:
		_pad_vis.queue_free()
		_pad_vis = null
		_pad_screen = null
	if _pad_screen:
		var lit := 1 if _group_view().get("o", false) else 0
		if lit != _pad_lit:
			_pad_lit = lit
			_pad_screen.material_override = Models.mat_emissive(Color("ffc23d") if lit == 1 else Color("5fd0c8"), 2.4 if lit == 1 else 0.9)


func make_messy() -> void:
	messy = true
	fixture.mark_dirty()


func _process(_delta: float) -> void:
	if fixture == null:
		return
	if messy and _crumbs == null:
		_crumbs = Models.instance(&"crumbs")
		_crumbs.position = Vector3(0, 0.725, 0)
		_crumbs.scale = Vector3(0.9, 1, 0.9)
		fixture.add_child(_crumbs)
	elif not messy and _crumbs:
		_crumbs.queue_free()
		_crumbs = null
	_paint_cloth()
	_show_pad()
	if fixture.is_inside_tree():
		_update_chairs()


func status_text() -> String:
	var gv := _group_view()
	if not gv.is_empty():
		return String(gv.get("s", ""))
	if messy:
		return "Needs wiping"
	if has_dirty_dishes():
		return "Dirty dishes"
	return "%s table · %d seats%s" % [name_of(number), seated_sides().size(), " · order pad" if pad else ""]


func on_placed() -> void:
	if world() and world().customers:
		world().customers.mark_tables_dirty()


func on_lifted() -> void:
	if world() and world().customers:
		world().customers.mark_tables_dirty()


func get_state() -> Dictionary:
	var d := {"n": number}
	if messy:
		d["m"] = true
	if pad:
		d["p"] = true
	if not _view.is_empty():
		d["g"] = _view
	return d


func set_state(d: Dictionary) -> void:
	number = d.get("n", number)
	messy = d.get("m", false)
	pad = d.get("p", false)
	if not Net.is_authority():
		_view = d.get("g", {})
