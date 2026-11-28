class_name PlayerChip
extends PanelContainer
## Bottom-of-screen card for one local player: identity colour, what they're
## holding, and what GRAB / USE / ALT will do right now, each with the real
## button for their device. Never an empty box: with nothing to do it shows
## the always-available moves (dash, ping).

const GLYPH_H := 22.0

var player: PlayerCharacter
var _name: Label
var _held: Label
var _hints: HFlowContainer   ## wraps to a second line on a narrow card
var _last := ""


var _max_word := 150.0


## The card's width: narrower when many players share the bottom edge (the
## action words are then cut sooner).
func set_width(w: float) -> void:
	if absf(custom_minimum_size.x - w) < 1.0:
		return
	custom_minimum_size.x = w
	_max_word = clampf(w * 0.3, 64.0, 150.0)
	_last = ""


func _ready() -> void:
	var col := player.actor_color()
	var sb := UITheme.card(Color("fffaf0"), col, 12, 4)
	sb.border_width_left = 12
	add_theme_stylebox_override("panel", sb)
	if custom_minimum_size.x <= 0.0:
		custom_minimum_size = Vector2(270, 0)
	clip_contents = true
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 1)
	add_child(v)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	v.add_child(row)
	_name = UITheme.label(player.player_name, 18, "display", col.darkened(0.25))
	_name.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_name.custom_minimum_size = Vector2(minf(UITheme.font("display").get_string_size(player.player_name, HORIZONTAL_ALIGNMENT_LEFT, -1, 18).x + 2.0, 110.0), 0)
	row.add_child(_name)
	_held = UITheme.label("", 15, "bold", Pal.UI_INK_SOFT)
	_held.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_held.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_held.custom_minimum_size = Vector2(48, 0)
	row.add_child(_held)
	_hints = HFlowContainer.new()
	_hints.add_theme_constant_override("h_separation", 12)
	_hints.add_theme_constant_override("v_separation", 2)
	v.add_child(_hints)
	Inputs.bindings_changed.connect(func(): _last = "")


## The prompts to show: [action, label, flags] with flags "hold", "danger",
## "off" (shown greyed: not possible right now).
static func parts_for(h: Dictionary, toggle: bool) -> Array:
	var parts := []
	if h.has("grab") and String(h["grab"]) != "":
		var flags := []
		if h.get("grab_hold", false):
			flags.push_back("hold")
		if h.get("grab_twice", false):
			flags.push_back("twice")
		if h.get("grab_danger", false):
			flags.push_back("danger")
		if h.get("grab_blocked", false):
			flags.push_back("off")
		parts.push_back(["grab", String(h["grab"]), flags])
	if h.has("use") and String(h["use"]) != "":
		var uf := []
		if h.get("use_hold", false) and not toggle:
			uf.push_back("hold")
		if h.get("use_blocked", false):
			uf.push_back("off")
		parts.push_back(["use", String(h["use"]), uf])
	if h.get("lift", false) and String(h.get("grab", "")) != "Move":
		parts.push_back(["grab", "Move", ["hold"]])
	if h.has("alt") and String(h["alt"]) != "":
		parts.push_back(["alt", String(h["alt"]), []])
	if h.get("idle", false) or parts.size() <= 1:
		parts.push_back(["dash", "Dash", []])
	return parts


func update_hint(h: Dictionary) -> void:
	if player == null or not is_instance_valid(player):
		return
	var held: Item = player.held()
	var held_text := ""
	if player.carried_fixture:
		held_text = player.carried_fixture.display_name()
	elif held:
		held_text = held.display_name()
	var leaving := Inputs.leave_progress(player.device)
	var parts := parts_for(h, Inputs.toggle_hold())
	if h.get("idle", false) and player.device != Inputs.p1_device:
		parts.push_back(["back", "Leave", ["hold"]])
	var extra := ""
	if h.get("idle", false) and String(h.get("name", "")) != "":
		extra = String(h["name"])
	var key := "%s|%s|%s|%d|%s|%s" % [held_text, str(parts), extra, player.device, str(h.get("reminder", false)), "L" if leaving > 0.0 else ""]
	if key == _last:
		return
	_last = key
	_held.text = ("· " + held_text) if held_text != "" else ""
	if leaving > 0.0:
		_held.text = "· hold to leave…"
	for c in _hints.get_children():
		_hints.remove_child(c)
		c.queue_free()
	if extra != "":
		_hints.add_child(UITheme.label(extra, 15, "regular", Pal.UI_INK_SOFT))
	for p in parts:
		_hints.add_child(_prompt(p, h.get("reminder", false)))


func _prompt(p: Array, reminder: bool) -> Control:
	var flags: Array = p[2]
	var box := HBoxContainer.new()
	box.add_theme_constant_override("separation", 5)
	var danger := "danger" in flags
	var off := "off" in flags
	if "hold" in flags:
		var hl := UITheme.label("Hold", 14, "bold", Pal.UI_BAD if danger else Pal.UI_INK_SOFT)
		if reminder and danger:
			hl.add_theme_font_size_override("font_size", 17)
		box.add_child(hl)
	elif "twice" in flags:
		box.add_child(UITheme.label("Twice", 14, "bold", Pal.UI_BAD if danger else Pal.UI_INK_SOFT))
	var g := Inputs.glyph_control(player.device, String(p[0]), GLYPH_H) as InputGlyph
	g.dim = off
	box.add_child(g)
	var col := Pal.UI_BAD if danger else (Pal.UI_INK_SOFT if off else Pal.UI_INK)
	var text := String(p[1])
	var t := UITheme.label(text, 15, "bold", col)
	# Long labels ("Take clean dishes (10)") are cut with an ellipsis rather
	# than stretching the card across the screen.
	var wpx := UITheme.font("bold").get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x
	t.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	t.clip_text = true
	t.custom_minimum_size = Vector2(minf(ceilf(wpx) + 2.0, _max_word), 0)
	box.add_child(t)
	return box
