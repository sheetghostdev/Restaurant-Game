class_name RecipeBook
extends Control
## The optional recipe book (R / right stick, or from the pause menu): one card
## per dish on today's menu, showing each ingredient's journey as pictures,
## raw › station › ready. It doesn't pause or
## block anyone: the kitchen keeps running behind it.

var hud: HUD
var _grid: GridContainer
var _built_for := ""
var _hint: Label
var _pages_label: Label
var _glyph_box: HBoxContainer
var _card: PanelContainer
## A long menu is shown a few cards at a time; the book key turns the page.
var page := 0

const PAGE_SIZE := 4

## Which machine handles each kind of heat, and which takes each refill.
const HEAT_STATION := {&"grill": &"grill", &"fryer": &"fryer", &"oven": &"oven", &"brew": &"coffee_machine", &"pour": &"soda_fountain",
	&"toast": &"toaster", &"waffle": &"waffle_iron", &"simmer": &"soup_pot",
	&"boil": &"pasta_pot", &"chill": &"chiller", &"broil": &"broiler"}   # hook: C2
const REFILL_STATION := {&"coffee_beans": &"coffee_machine", &"soda_syrup": &"soda_fountain", &"keg": &"beer_tap", &"ale_keg": &"ale_tap"}   # hook: C2
const VERB := {&"grill": "Grill", &"fryer": "Fry", &"oven": "Bake", &"brew": "Brew", &"pour": "Pour", &"toast": "Toast", &"waffle": "Cook", &"simmer": "Simmer",
	&"boil": "Boil", &"chill": "Chill", &"broil": "Broil"}   # hook: C2
## Which appliance makes batches of each ItemDef.made_at kind.
const KIND_STATION := {&"pot": &"soup_pot", &"pan": &"milk_pan", &"blender": &"blender"}


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false
	get_viewport().size_changed.connect(func():
		if visible:
			_fit())
	var card := UITheme.panel()
	_card = card
	# Wrapped step names only know their height once laid out.
	card.minimum_size_changed.connect(func(): _fit.call_deferred())
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(card)   # placed and sized by _fit
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	card.add_child(v)
	var head := HBoxContainer.new()
	v.add_child(head)
	head.add_child(UITheme.heading("Recipe Book", 32))
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(sp)
	# The page hint: the book's real button, drawn, and what it does now.
	var hint_row := HBoxContainer.new()
	hint_row.add_theme_constant_override("separation", 8)
	hint_row.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(hint_row)
	_pages_label = UITheme.label("", UITheme.SMALL, "bold", Pal.UI_INK_SOFT)
	_pages_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hint_row.add_child(_pages_label)
	_glyph_box = HBoxContainer.new()
	hint_row.add_child(_glyph_box)
	_hint = UITheme.label("%s: close" % _book_key(), 16, "bold", Pal.UI_INK_SOFT)   # hook: C2
	_hint.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hint_row.add_child(_hint)
	_grid = GridContainer.new()
	_grid.add_theme_constant_override("h_separation", 12)
	_grid.add_theme_constant_override("v_separation", 12)
	v.add_child(_grid)


## Opens the book, turns to the next page, or closes it after the last.
func toggle() -> void:
	if visible:
		if page + 1 < pages():
			page += 1
			_rebuild()
			Audio.play_ui(&"ui_click")
		else:
			close()
	else:
		open()


## The recipe book's real binding for the first player's device, so the page
## hint never names a key that has been rebound. # hook: C2
static func _book_key() -> String:
	return Inputs.glyph(Inputs.p1_device, "recipe_book")


func pages() -> int:
	var n := _menu().size()
	return 1 if n <= PAGE_SIZE else ceili(float(n) / PAGE_SIZE)


func open() -> void:
	page = 0
	_rebuild()
	visible = true
	Audio.play_ui(&"ui_confirm")


func close() -> void:
	visible = false
	Audio.play_ui(&"ui_back")


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("recipe_book"):
		if hud and hud.world and not hud.pause_menu.visible:
			toggle()
			get_viewport().set_input_as_handled()
	elif visible and (event.is_action_pressed("pause") or event.is_action_pressed("ui_cancel")):
		close()
		get_viewport().set_input_as_handled()


func _process(_delta: float) -> void:
	# The menu can change during the day (menu board): keep the cards current.
	if visible and _key() != _built_for:
		_rebuild()
	if visible:
		_fit()


## Today's menu, course by course (starters, mains, desserts, drinks).
func _menu() -> Array[RecipeDef]:
	var out: Array[RecipeDef] = []
	if hud == null or hud.world == null or hud.world.format == null:
		return out
	for course in RecipeManager.COURSE_ORDER:
		out.append_array(RecipeManager.menu_recipes(course))
	return out


func _key() -> String:
	var ids := []
	for r in _menu():
		ids.push_back(String(r.id))
	return ",".join(ids) + String(DishPlating.cup)


func _rebuild() -> void:
	_built_for = _key()
	for c in _grid.get_children():
		_grid.remove_child(c)
		c.queue_free()
	var menu := _menu()
	var n := pages()
	page = clampi(page, 0, n - 1)
	if n > 1:
		menu = menu.slice(page * PAGE_SIZE, (page + 1) * PAGE_SIZE)
		_hint.text = "Next page" if page + 1 < n else "Close"   # hook: C2
		_pages_label.text = "Page %d of %d  " % [page + 1, n]
	else:
		_hint.text = "Close"   # hook: C2
		_pages_label.text = ""
	for c in _glyph_box.get_children():
		_glyph_box.remove_child(c)
		c.queue_free()
	_glyph_box.add_child(InputGlyph.make(Inputs.p1_device if Inputs.p1_device >= 0 else Inputs.KB_A, "recipe_book", 26.0))
	_grid.columns = 3 if menu.size() == 3 else 2
	for r in menu:
		_grid.add_child(make_card(r))
	_fit.call_deferred()


## A page with long recipes can be bigger than a small screen: the book is
## then drawn smaller (never larger), centred, so every step stays in view.
func _fit() -> void:
	if not is_inside_tree() or _card == null:
		return
	var need := _card.get_combined_minimum_size()
	if _card.size != need:
		_card.size = need
	var vp := get_viewport_rect().size
	var room := vp - Vector2(24, 24)
	var k := minf(1.0, minf(room.x / maxf(need.x, 1.0), room.y / maxf(need.y, 1.0)))
	var at := ((vp - need * k) * 0.5).floor()
	if not is_equal_approx(_card.scale.x, k) or _card.position != at:
		_card.pivot_offset = Vector2.ZERO
		_card.scale = Vector2(k, k)
		_card.position = at


## How much the page is drawn down to fit the screen (1 = full size).
func fit_scale() -> float:
	return _card.scale.x if _card else 1.0


# -----------------------------------------------------------------------------
# Cards (static so tests and other screens can use them)
# -----------------------------------------------------------------------------

static func make_card(r: RecipeDef) -> Control:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", UITheme.card(Color("fffaf0"), Pal.UI_INK_SOFT, 10, 2, false))
	p.custom_minimum_size = Vector2(420, 0)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 4)
	p.add_child(v)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	v.add_child(head)
	head.add_child(_icon("recipe:%s" % r.id, 64))
	var hv := VBoxContainer.new()
	hv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hv.add_child(UITheme.label(r.display_name, 22, "bold"))
	var vessel := "on a plate" if r.container == "plate" else "in a %s" % DishPlating.cup_word().to_lower()
	if r.container == "mug" and _in_glass(r):
		vessel = "in a glass"
	hv.add_child(UITheme.label("%s · %s · served %s" % [RecipeManager.course_name(r.course), GameConst.money(r.price), vessel], 15, "regular", Pal.UI_INK_SOFT))
	head.add_child(hv)
	for row in recipe_rows(r):
		v.add_child(_row_ui(row))
	return p


static func _row_ui(row: Dictionary) -> Control:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 2)
	var steps: Array = row["steps"]
	for i in steps.size():
		if i > 0:
			var arrow := UITheme.label("+" if steps[i].get("plus", false) else "›", 26, "bold", Pal.UI_INK_SOFT)
			arrow.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
			arrow.custom_minimum_size = Vector2(0, 44)
			arrow.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			h.add_child(arrow)
		h.add_child(_chip(steps[i]))
	if row.get("extra", false):
		var tag := UITheme.label("extra, if they ask", 14, "regular", Pal.UI_ACCENT)
		tag.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		tag.custom_minimum_size = Vector2(0, 44)
		tag.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		h.add_child(tag)
	return h


static func _chip(step: Dictionary) -> Control:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 0)
	v.custom_minimum_size = Vector2(78, 0)
	if step.has("icon"):
		var c := CenterContainer.new()
		c.add_child(_icon(step["icon"], 50))
		v.add_child(c)
	var l := UITheme.label(step.get("text", ""), 13, "bold", Pal.UI_INK)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size = Vector2(78, 0)
	v.add_child(l)
	return v


static func _icon(key: String, size: int) -> TextureRect:
	var tr := TextureRect.new()
	tr.custom_minimum_size = Vector2(size, size)
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	tr.texture = IconRenderer.get_icon(key)
	return tr


# -----------------------------------------------------------------------------
# Working out the steps from the item data
# -----------------------------------------------------------------------------

## One row per ingredient: [{icon, text}, ...] from raw to ready, plus a
## final row where the dish is put together under a machine or in the oven.
## Drinks with their own glass (beer, soda, shakes, parfaits).
static func _in_glass(r: RecipeDef) -> bool:
	for id in r.required:
		var d := Content.item(id)
		if d and d.vessel != &"":
			return true
	return false


static func recipe_rows(r: RecipeDef) -> Array:
	var mine := MenuPages.rows_for(r)   # hook: C2 (dishes whose steps the generic page can't tell)
	if not mine.is_empty():
		return mine
	var rows := []
	if r.container == "mug":
		return _drink_rows(r)
	if r.layered:
		return _layered_rows(r)
	# Pizza-style: build the plate first, then bake the whole thing.
	var bake := {}
	for id in r.required:
		var d := Content.item(id)
		if d and d.cook_profile and d.cook_profile.heat == &"oven" and r.required.size() > 1:
			bake = {"id": id, "profile": d.cook_profile}
	var together := []
	var seen := {}
	for id in r.required + r.optional:
		if seen.has(id):
			continue
		seen[id] = true
		var batch := batch_rows(id)
		if not batch.is_empty():
			for row in batch:
				row["extra"] = id in r.optional
				rows.push_back(row)
			continue
		var steps := ingredient_steps(id, not bake.is_empty())
		# When baking the whole plate, plain toppings share one "a + b + c" row.
		if not bake.is_empty() and steps.size() == 1 and id in r.required:
			if not together.is_empty():
				steps[0]["plus"] = true
			together.append_array(steps)
			continue
		rows.push_back({"steps": steps, "extra": id in r.optional})
	if not together.is_empty():
		rows.push_front({"steps": together})
	if not bake.is_empty():
		var prof: CookProfile = bake["profile"]
		rows.push_back({"steps": [
			{"icon": "model:plate", "text": "Build it on a plate"},
			{"icon": "station:oven", "text": "Bake: %s" % prof.stage_names[prof.perfect_stage]},
			{"icon": "recipe:%s" % r.id, "text": r.display_name}]})
	return rows


## How one ingredient gets ready: chopped from something, cooked, or
## straight from its box ("just plate it").
static func ingredient_steps(id: StringName, skip_cooking := false) -> Array:
	var d := Content.item(id)
	if d == null:
		return []
	var steps := []
	var src := chopped_from(id)
	if src != &"":
		steps.push_back({"icon": "item:%s" % src, "text": Content.display_name(src)})
		steps.push_back({"icon": "station:cutting_board", "text": "Chop"})
	var cooks := d.cook_profile != null and not skip_cooking
	var from := Content.item(d.made_from) if d.made_from != &"" else null
	if from and from.becomes == id and d.cook_profile:
		# Poured in as something else (waffle batter becomes a waffle).
		var prof0 := d.cook_profile
		steps.push_back({"icon": "item:%s" % from.id, "text": from.display_name})
		steps.push_back({"icon": "station:%s" % HEAT_STATION.get(prof0.heat, &"grill"), "text": "Flip it when it beeps"})
		steps.push_back({"icon": "cooked:%s" % id, "text": "%s: %s" % [d.display_name, prof0.stage_names[prof0.perfect_stage]]})
		return steps
	steps.push_back({"icon": "item:%s" % id, "text": ("Raw " + d.display_name.to_lower()) if cooks and src == &"" else d.display_name})
	if cooks:
		var prof := d.cook_profile
		steps.push_back({"icon": "station:%s" % HEAT_STATION.get(prof.heat, &"grill"), "text": "%s: %s" % [VERB.get(prof.heat, "Cook"), prof.stage_names[prof.perfect_stage]]})
		steps.push_back({"icon": "cooked:%s" % id, "text": d.display_name})
	elif src == &"" and not skip_cooking:
		steps.push_back({"text": "No cooking: just plate it"})
	return steps


## A dish stacked in a set order (a club sandwich): how each layer is made,
## then the stack itself, bottom to top.
static func _layered_rows(r: RecipeDef) -> Array:
	var rows := []
	var seen := {}
	for id in r.required:
		if seen.has(id):
			continue
		seen[id] = true
		var steps := ingredient_steps(id)
		if steps.size() > 2:
			rows.push_back({"steps": steps})
	var stack := [{"icon": "model:plate", "text": "Stack in order"}]
	for i in r.required.size():
		var id2: StringName = r.required[i]
		stack.push_back({"icon": "cooked:%s" % id2, "text": "%d. %s" % [i + 1, Content.display_name(id2)], "plus": i > 0})
	rows.push_back({"steps": stack})
	return rows


static func _drink_rows(r: RecipeDef) -> Array:
	var rows := []
	var cup := "model:%s" % ("glass" if _in_glass(r) else "mug")
	var main := [{"icon": cup, "text": "Clean " + ("glass" if cup == "model:glass" else "mug")}]
	var station := &""
	var verb := "Pour"
	for id in r.required:
		var d := Content.item(id)
		if d == null:
			continue
		var batch := batch_rows(id)
		if not batch.is_empty():
			# Poured or scooped from a pan, jug or tub.
			rows.append_array(batch)
			main.push_back({"icon": "cooked:%s" % id, "text": "%s it in" % FoodItem.portion_verb(batch_of(id))})
			continue
		if d.made_from != &"":
			station = REFILL_STATION.get(d.made_from, &"coffee_machine")
			if d.cook_profile:
				verb = "%s: %s" % [VERB.get(d.cook_profile.heat, "Pour"), d.cook_profile.stage_names[d.cook_profile.perfect_stage]]
			rows.push_back({"steps": [
				{"icon": "item:%s" % d.made_from, "text": Content.display_name(d.made_from)},
				{"icon": "station:%s" % station, "text": "Keep it loaded"}]})
		else:
			main.push_back({"icon": "item:%s" % id, "text": "Add " + d.display_name.to_lower()})
	if station != &"":
		main.push_back({"icon": "station:%s" % station, "text": verb})
	main.push_back({"icon": "recipe:%s" % r.id, "text": r.display_name})
	rows.push_front({"steps": main})
	return rows


## The batch `id` is a portion of (a muffin's tray, soup's pot), or null.
static func batch_of(id: StringName) -> ItemDef:
	for d in Content.sorted_values(Content.items):
		if (d as ItemDef).portion_item == id and (d as ItemDef).portions > 0:
			return d
	return null


## Food that comes out of a batch (a muffin from a tray): the batch is
## whisked from its ingredients, baked, then taken out one at a time. Pots,
## pans and blender jugs are made at their station; pies are filled by hand;
## ice cream is scooped from a tub in the freezer.
static func batch_rows(id: StringName) -> Array:
	var batch := batch_of(id)
	if batch == null:
		return []
	if batch.made_at == &"shaker":   # hook: C2
		return MenuPages.shaker_rows(batch, id)   # hook: C2
	if batch.made_at != &"" and not batch.made_of.is_empty():
		return _station_rows(batch, id)
	if batch.mixed_from.is_empty() and not batch.made_of.is_empty():
		return _filled_rows(batch, id)
	if batch.ingredients().is_empty():
		# Straight from its tub: scooped at the freezer.
		return [{"steps": [
			{"icon": "item:%s" % batch.id, "text": batch.display_name},
			{"icon": "station:ice_cream_freezer", "text": "Hold USE: scoop"},
			{"icon": "item:%s" % id, "text": "Melts fast!"}]}]
	var mix := []
	for ing in batch.mixed_from:
		mix.push_back({"icon": "item:%s" % ing, "text": Content.display_name(ing), "plus": not mix.is_empty()})
	mix.push_back({"icon": "station:mixing_bowl", "text": "Whisk"})
	mix.push_back({"icon": "item:%s" % batch.id, "text": "Tray of batter"})
	var bake := [{"icon": "item:%s" % batch.id, "text": "Batter"}]
	if batch.cook_profile:
		var prof := batch.cook_profile
		bake.push_back({"icon": "station:%s" % HEAT_STATION.get(prof.heat, &"oven"), "text": "%s: %s" % [VERB.get(prof.heat, "Cook"), prof.stage_names[prof.perfect_stage]]})
		bake.push_back({"icon": "cooked:%s" % batch.id, "text": "%d %ss" % [batch.portions, Content.display_name(id).to_lower()]})
	if batch.cut_work > 0.0:
		bake.push_back({"icon": "station:dessert_stand", "text": "Cut into %d" % batch.portions})
		bake.push_back({"icon": "cooked:%s" % id, "text": "A slice each"})
	else:
		bake.push_back({"icon": "cooked:%s" % id, "text": "USE: take one"})
	return [{"steps": mix}, {"steps": bake}]


## Made at a station from ingredients (soup pot, milk pan, blender).
static func _station_rows(batch: ItemDef, id: StringName) -> Array:
	var station: StringName = KIND_STATION.get(batch.made_at, &"")
	var add := []
	var seen := {}
	for ing in batch.made_of:
		if seen.has(ing):
			continue
		seen[ing] = true
		var n := batch.made_of.count(ing)
		add.push_back({"icon": "item:%s" % ing, "text": ("%d × %s" % [n, Content.display_name(ing)]) if n > 1 else Content.display_name(ing), "plus": not add.is_empty()})
	var work := "Hold USE: blend (hold the lid!)"
	if batch.cook_profile:
		work = "%s: stir when it bubbles" % batch.cook_profile.stage_names[batch.cook_profile.perfect_stage]
	add.push_back({"icon": "station:%s" % station, "text": work})
	var pd := Content.item(id)
	var cup := "plate"
	if pd and pd.vessel != &"":
		cup = "glass"
	elif pd and pd.mug_fill != &"":
		cup = "mug"
	var serve := [
		{"icon": "cooked:%s" % batch.id, "text": "Makes %d" % batch.portions},
		{"icon": "model:%s" % cup, "text": "%s it out" % FoodItem.portion_verb(batch)},
		{"icon": "cooked:%s" % id, "text": Content.display_name(id)}]
	return [{"steps": add}, {"steps": serve}]


## Filled by hand, then baked whole and cut (an apple pie).
static func _filled_rows(batch: ItemDef, id: StringName) -> Array:
	var rows := []
	var fill := []
	var seen := {}
	for ing in batch.made_of:
		if seen.has(ing):
			continue
		seen[ing] = true
		var src := chopped_from(ing)
		if src != &"":
			rows.push_back({"steps": [
				{"icon": "item:%s" % src, "text": Content.display_name(src)},
				{"icon": "station:cutting_board", "text": "Chop"},
				{"icon": "item:%s" % ing, "text": Content.display_name(ing)}]})
		var n := batch.made_of.count(ing)
		fill.push_back({"icon": "item:%s" % ing, "text": ("%d × %s" % [n, Content.display_name(ing)]) if n > 1 else Content.display_name(ing), "plus": not fill.is_empty()})
	fill.push_back({"icon": "item:%s" % batch.id, "text": "Fill it"})
	rows.push_back({"steps": fill})
	var bake := []
	if batch.cook_profile:
		var prof := batch.cook_profile
		bake.push_back({"icon": "station:%s" % HEAT_STATION.get(prof.heat, &"oven"), "text": "%s it whole: %s" % [VERB.get(prof.heat, "Cook"), prof.stage_names[prof.perfect_stage]]})
	bake.push_back({"icon": "station:dessert_stand", "text": "Cut into %d" % batch.portions})
	bake.push_back({"icon": "cooked:%s" % id, "text": "A slice each"})
	rows.push_back({"steps": bake})
	return rows


## The whole item `id` is chopped from (potato for fries), if any.
static func chopped_from(id: StringName) -> StringName:
	for d in Content.items.values():
		if d.chop_into == id:
			return d.id
	return &""
