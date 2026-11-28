class_name GuideChecklist
extends PanelContainer
## "Today": a small card on the left with the two or three things that
## matter right now ("3 crates still on the dock", "Nothing ordered for
## tomorrow", "No clean plates"), worked out from the world each second,
## not scripted. Shown during prep and the evening; during service only
## when something is urgent. It fades when a player walks behind it.

const MAX_LINES := 3
const WIDTH := 262.0

var hud: HUD
var _box: VBoxContainer
var _title: Label
var _key := ""
var _t := 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_theme_stylebox_override("panel", UITheme.card(Color("fffaf0"), Pal.UI_INK_SOFT, 10, 2))
	custom_minimum_size = Vector2(WIDTH, 0)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 2)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(v)
	_title = UITheme.label("TO DO", 14, "bold", Pal.UI_INK_SOFT)
	v.add_child(_title)
	_box = VBoxContainer.new()
	_box.add_theme_constant_override("separation", 2)
	_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(_box)
	visible = false


func _process(delta: float) -> void:
	if hud == null or hud.world == null or hud.world.day == null:
		return
	_t -= delta
	if _t <= 0.0:
		_t = 1.0
		_refresh()
	if visible:
		_place()


func _refresh() -> void:
	var w := hud.world
	var d := w.day
	var service := d.phase in [GameConst.Phase.SERVICE, GameConst.Phase.CLOSING]
	# Part of the teaching: on when tips are (a real game), off in a test
	# kitchen, at the results and behind menus.
	var quiet := d.phase == GameConst.Phase.RESULTS or hud.is_modal_open() or (w.sandbox and w.sandbox.active) \
		or w.tutorial == null or not w.tutorial.teach
	var all := [] if quiet else lines(w)
	var shown := []
	for l in all:
		if l[1] or not service:
			shown.push_back(l)
		if shown.size() >= MAX_LINES:
			break
	visible = not shown.is_empty()
	var key := str(shown)
	if key == _key:
		return
	_key = key
	for c in _box.get_children():
		_box.remove_child(c)
		c.queue_free()
	for l in shown:
		var lab := UITheme.label(("! " if l[1] else "• ") + String(l[0]), 15, "bold", Pal.UI_BAD if l[1] else Pal.UI_INK)
		lab.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		lab.custom_minimum_size = Vector2(WIDTH - 28.0, 0)
		lab.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_box.add_child(lab)
	reset_size()


## Under the clock card and any alerts; never over the ticket rail.
func _place() -> void:
	var y := maxf(hud._top_left.position.y + hud._top_left.size.y + 12.0, hud._alerts.position.y)   # layout (V3): under the hazard card too
	if hud._alerts.get_child_count() > 0:
		y = maxf(y, hud._alerts.position.y + hud._alerts.get_combined_minimum_size().y + 10.0)
	var sp := hud.get_node_or_null("SandboxPanel") as Control
	if sp and sp.visible:
		y = maxf(y, sp.position.y + sp.size.y + 10.0)
	position = Vector2(18, y)
	custom_minimum_size.x = maxf(WIDTH, hud._top_left.size.x)   # layout (V3): one edge with the clock card
	var behind := false
	var cam := get_viewport().get_camera_3d()
	if cam:
		for p in hud.world.players():
			if p.is_local() and not cam.is_position_behind(p.global_position):
				if get_global_rect().grow(30.0).has_point(cam.unproject_position(p.global_position + Vector3(0, 0.9, 0))):
					behind = true
	modulate.a = move_toward(modulate.a, 0.25 if behind else 1.0, get_process_delta_time() * 5.0)


static func _plural(n: int, one: String, many: String) -> String:
	return "%d %s" % [n, one if n == 1 else many]


## The things that matter now, most urgent first: [[text, urgent], ...].
static func lines(w: GameWorld) -> Array:
	var urgent := []
	var calm := []
	var d := w.day
	var dock := 0
	var warm := 0
	var units := {}
	for it in w.items_in_world():
		if it is CrateItem:
			var c := it as CrateItem
			if c.count <= 0:
				continue
			units[c.content_id] = int(units.get(c.content_id, 0)) + c.count
			if c.holder() == null:
				var cell := GameConst.world_to_cell(c.global_position)
				var rt := w.grid.room_type_at(cell)
				if cell in w.grid.delivery_zone or (rt and rt.id == &"loading") or not w.grid.is_inside(cell):
					dock += 1
			if c.is_perishable() and not c.is_cold() and not (c.holder() is PlayerCharacter):
				warm += 1
		elif it is FoodItem:
			units[(it as FoodItem).def_id] = int(units.get((it as FoodItem).def_id, 0)) + 1
	if warm > 0:
		urgent.push_back([_plural(warm, "chilled crate is", "chilled crates are") + " out of the fridge", true])
	var plates := 0
	var racks := 0
	for f in w.grid.all_fixtures():
		var fx := f as Fixture
		var r := fx.get_component("DishRack") as DishRack
		if r and r.kind == "plate":
			racks += 1
			plates += r.count
		var s := fx.get_component("Sink") as Sink
		if s:
			plates += s.clean_plates
		var cb := fx.get_component("CoffeeBrewer") as CoffeeBrewer
		if cb and cb.beans <= 0 and fx.def:
			urgent.push_back(["The %s needs a refill" % fx.def.display_name.to_lower(), true])
	if racks > 0 and plates <= 0:
		urgent.push_back(["No clean plates: wash some", true])
	if d.phase == GameConst.Phase.EVENING:
		# (During service the game's own alerts already say it.)
		for id in Content.menu_ingredients(w.format):
			if Content.supply_for_item(id) and int(units.get(id, 0)) <= 0:
				calm.push_back(["Out of %s: order more" % Content.display_name(id).to_lower(), false])
				break
	if dock > 0:
		calm.push_back([_plural(dock, "crate", "crates") + " still on the dock", false])
	if d.phase == GameConst.Phase.EVENING and w.location and w.location.supply_mode == "truck" and w.deliveries.ordered_crates() == 0:
		calm.push_front(["Nothing ordered for tomorrow", false])
	if d.phase == GameConst.Phase.MORNING and w.career and w.career.rent_applies() and d.day > 1 and w.career.rent_day(d.day) == d.day:
		calm.push_back(["Rent %s is due tonight" % GameConst.money(w.career.rent_amount()), false])
	return urgent + calm
