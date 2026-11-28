class_name ProfilePanel
extends PanelContainer
## The profile screen, from the title menu: a medal for each place and kind
## of restaurant, lifetime numbers, the best Tour, the restaurants so far,
## and the wardrobe (each local player picks a hat, an apron and a badge from
## what their medals and milestones unlocked). Every control is a button, so
## a keyboard or gamepad can reach all of it; Back (or cancel) closes it.

signal closed

const PLACES := ["main_street", "express", "orbital"]
const TYPES := ["diner", "coffee_shop", "pizza_parlor", "bar"]

var _player := 0
var _body: VBoxContainer
var _wardrobe: VBoxContainer
var _back: Button


static func make() -> ProfilePanel:
	var p := ProfilePanel.new()
	p.add_theme_stylebox_override("panel", UITheme.card(Pal.UI_PAPER, Pal.UI_INK, 18, 4))
	return p


func _ready() -> void:
	_body = VBoxContainer.new()
	_body.add_theme_constant_override("separation", 10)
	add_child(_body)
	refresh()


func refresh() -> void:
	for c in _body.get_children():
		c.queue_free()
	var head := HBoxContainer.new()
	_body.add_child(head)
	head.add_child(UITheme.heading("Your Profile", 34))
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(sp)
	_back = UITheme.button("Back ✕", func(): closed.emit(), 18)
	head.add_child(_back)
	if Profile.last_message != "":
		_body.add_child(UITheme.label(Profile.last_message, 16, "bold", Pal.UI_WARN))
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 26)
	_body.add_child(top)
	top.add_child(_medals())
	top.add_child(_lifetime())
	_body.add_child(HSeparator.new())
	_wardrobe = VBoxContainer.new()
	_wardrobe.add_theme_constant_override("separation", 6)
	_body.add_child(_wardrobe)
	_build_wardrobe()
	_body.add_child(HSeparator.new())
	_body.add_child(_recent())


func _medals() -> Control:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	v.add_child(UITheme.heading("Medals", 24, Pal.UI_ACCENT))
	v.add_child(UITheme.label("Bronze at %.0f★, silver at %.1f★, gold when a restaurant turns legendary." % [Profile.BRONZE_STARS, Profile.SILVER_STARS], 14, "regular", Pal.UI_INK_SOFT))
	var g := GridContainer.new()
	g.columns = TYPES.size() + 1
	g.add_theme_constant_override("h_separation", 6)
	g.add_theme_constant_override("v_separation", 6)
	v.add_child(g)
	g.add_child(Control.new())
	for t in TYPES:
		var fd: RestaurantFormatDef = Content.formats.get(StringName(t))
		var l := UITheme.label(fd.display_name if fd else t, 14, "bold", Pal.UI_INK_SOFT)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.custom_minimum_size = Vector2(104, 0)
		g.add_child(l)
	for p in PLACES:
		var ld: LocationDef = Content.locations.get(StringName(p))
		g.add_child(UITheme.label(ld.display_name if ld else p, 15, "bold", Pal.UI_INK))
		for t in TYPES:
			g.add_child(_medal_cell(Profile.medal(p, t)))
	return v


func _medal_cell(tier: String) -> Control:
	var col := Pal.UI_INK_SOFT
	match tier:
		"gold": col = Pal.UI_STAR
		"silver": col = Color("9aa3ad")
		"bronze": col = Color("c07a3e")
	var box := PanelContainer.new()
	box.custom_minimum_size = Vector2(104, 40)
	box.add_theme_stylebox_override("panel", UITheme.card(Color("fffaf0") if tier != "" else Color(0, 0, 0, 0.05), col, 10, 3 if tier != "" else 1, false))
	var l := UITheme.label(("● " + tier.capitalize()) if tier != "" else "—", 16, "bold", col.darkened(0.15) if tier != "" else Pal.UI_INK_SOFT)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(l)
	return box


func _lifetime() -> Control:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 2)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_child(UITheme.heading("All time", 24, Pal.UI_ACCENT))
	var life := Profile.lifetime()
	var rows := [
		["Days played", str(int(life.get("days", 0)))],
		["Guests served", str(int(life.get("guests", 0)))],
		["Money taken", GameConst.money(float(life.get("earned", 0.0)))],
		["Restaurants opened", str(int(life.get("restaurants", 0)))],
		["Best rating", "%.1f★" % float(life.get("best_stars", 0.0))],
		["Milestones", str(int(life.get("milestones", 0)))],
		["Legendary restaurants", str(int(life.get("legendary", 0)))],
		["Restaurants closed", str(int(life.get("closures", 0)))],
		["Best Franchise Tour", "%d (%d places)" % [Profile.best_tour(), int(Profile.data.get("best_tour_leg", 0))]],
	]
	for r in rows:
		var h := HBoxContainer.new()
		var a := UITheme.label(String(r[0]), 17, "body", Pal.UI_INK_SOFT)
		a.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		h.add_child(a)
		h.add_child(UITheme.label(String(r[1]), 17, "bold", Pal.UI_INK))
		v.add_child(h)
	return v


## One player's hat, apron and badge: ◂ / ▸ step through what's unlocked.
func _build_wardrobe() -> void:
	for c in _wardrobe.get_children():
		c.queue_free()
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	_wardrobe.add_child(head)
	head.add_child(UITheme.heading("Wardrobe", 24, Pal.UI_ACCENT))
	var have := Profile.cosmetics_unlocked().size()
	head.add_child(UITheme.label("%d of %d unlocked" % [have, Profile.COSMETICS.size()], 15, "bold", Pal.UI_INK_SOFT))
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(sp)
	head.add_child(UITheme.button("<", func(): _step_player(-1), 18))
	var pl := UITheme.label("Player %d · %s" % [_player + 1, Pal.PLAYER_COLOR_NAMES[_player]], 18, "bold", Pal.player_color(_player).darkened(0.2))
	pl.custom_minimum_size = Vector2(190, 0)
	pl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	head.add_child(pl)
	head.add_child(UITheme.button(">", func(): _step_player(1), 18))
	for kind in Profile.KINDS:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		_wardrobe.add_child(row)
		var kl := UITheme.label(String(kind).capitalize(), 17, "bold")
		kl.custom_minimum_size = Vector2(70, 0)
		row.add_child(kl)
		var k: String = kind
		row.add_child(UITheme.button("<", func(): _step(k, -1), 16))
		var cur := Profile.choice(_player, k)
		var name_l := UITheme.label(Profile.cosmetic_name(cur), 17, "bold", Pal.UI_INK)
		name_l.custom_minimum_size = Vector2(170, 0)
		name_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		row.add_child(name_l)
		row.add_child(UITheme.button(">", func(): _step(k, 1), 16))
		# Everything of this kind: unlocked ones in ink, locked ones say how.
		var flow := HFlowContainer.new()
		flow.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		flow.add_theme_constant_override("h_separation", 6)
		row.add_child(flow)
		for id in Profile.cosmetics_of_kind(k):
			var unlocked := Profile.is_unlocked(id)
			var chip := UITheme.label(Profile.cosmetic_name(id) if unlocked else Profile.cosmetic_name(id) + " (locked)", 14, "bold" if id == cur else "regular", Pal.UI_ACCENT if id == cur else (Pal.UI_INK if unlocked else Color(Pal.UI_INK_SOFT, 0.7)))
			chip.tooltip_text = String(Profile.COSMETICS[id].get("how", ""))
			chip.mouse_filter = Control.MOUSE_FILTER_PASS
			flow.add_child(chip)


func _step_player(d: int) -> void:
	_player = posmod(_player + d, GameConst.MAX_PLAYERS)
	_build_wardrobe()
	_refocus(0)


func _step(kind: String, d: int) -> void:
	var opts: Array[StringName] = []
	for id in Profile.cosmetics_of_kind(kind):
		if Profile.is_unlocked(id):
			opts.push_back(id)
	if opts.is_empty():
		return
	var i := opts.find(Profile.choice(_player, kind))
	var next := opts[posmod(i + d, opts.size())]
	Profile.set_choice(_player, kind, next)
	Profile.flush()
	_build_wardrobe()
	_refocus(1 + Profile.KINDS.find(kind), d > 0)


## Keeps the focus on the arrow just pressed after the wardrobe is rebuilt.
func _refocus(row: int, right := true) -> void:
	await get_tree().process_frame
	if row >= _wardrobe.get_child_count():
		return
	var buttons := _wardrobe.get_child(row).get_children().filter(func(c): return c is Button)
	if buttons.is_empty():
		return
	(buttons[buttons.size() - 1] if right else buttons[0]).grab_focus()


func _recent() -> Control:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 2)
	v.add_child(UITheme.heading("Restaurants", 24, Pal.UI_ACCENT))
	var list := Profile.restaurants()
	if list.is_empty():
		v.add_child(UITheme.label("None yet. Open one from the title screen!", 16, "regular", Pal.UI_INK_SOFT))
	for i in mini(list.size(), 4):
		var e: Dictionary = list[i]
		var how := String({"legendary": "legendary", "closed": "closed"}.get(String(e.get("outcome", "")), "open"))
		var t := "%s · %s, %s · %s · best %.1f★ · %d days · %d guests" % [String(e.get("name", "")), String(e.get("type", "")), String(e.get("place", "")), how, float(e.get("best", 0.0)), int(e.get("days", 0)), int(e.get("served", 0))]
		v.add_child(UITheme.label(t, 15, "regular", Pal.UI_INK))
	return v


func focus_first() -> void:
	if is_instance_valid(_back):
		_back.grab_focus()


func _unhandled_input(event: InputEvent) -> void:
	if visible and event.is_action_pressed("ui_cancel"):
		closed.emit()
		get_viewport().set_input_as_handled()
