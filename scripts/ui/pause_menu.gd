class_name PauseMenu
extends Control
## Pause / options overlay. Pauses the simulation only in offline games.
## Resume is the main action; Save shows only for whoever hosts (and says
## plainly when the game can't be saved right now); the card lists who is
## playing (local players with their controller, or everyone online).

var hud: HUD
var _list: VBoxContainer
var _settings: SettingsPanel
var _help: Label
var _save_btn: Button          # hook: N2 (hidden for joiners: only the host saves)
var _save_note: Label
var _people: VBoxContainer     # hook: N2 (who is connected)
var _people_card: PanelContainer
var _locals: VBoxContainer
var _sub: Label
var _hints: Control
var _settings_btn: Button


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	visible = false
	add_child(UITheme.shade(0.6))
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var card := UITheme.panel()
	var cs := UITheme.card()
	cs.content_margin_left = 22
	cs.content_margin_right = 22
	cs.content_margin_top = 16
	cs.content_margin_bottom = 16
	card.add_theme_stylebox_override("panel", cs)
	card.custom_minimum_size = Vector2(520, 0)
	center.add_child(card)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", UITheme.GAP_M)
	card.add_child(v)
	var t := UITheme.heading("Paused", UITheme.TITLE)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(t)
	_sub = UITheme.label("", UITheme.SMALL, "bold", UITheme.INK_SOFT)
	_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_sub)
	_list = VBoxContainer.new()
	_list.add_theme_constant_override("separation", UITheme.GAP_S)
	v.add_child(_list)
	_list.add_child(UITheme.primary(UITheme.button("Resume", close)))
	_save_btn = UITheme.button("Save game", _save)   # hook: N2 (kept in _save_btn)
	_list.add_child(_save_btn)
	_list.add_child(UITheme.button("Recipe book", func():
		close()
		if hud:
			hud.recipe_book.open()))
	_settings_btn = UITheme.button("Settings & controls", _toggle_settings)
	_list.add_child(_settings_btn)
	GuideTipsLog.add_pause_buttons(self, _list)   # hook: T1 (tips log, "I know this", kitchen tools)
	_list.add_child(UITheme.danger(UITheme.button("Quit to title", func():
		close()
		get_tree().call_group(&"main", "return_to_menu"))))
	_save_note = UITheme.para("", UITheme.CAPTION, "bold", UITheme.INK_SOFT, 440.0)
	_save_note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_save_note.visible = false
	_list.add_child(_save_note)
	# Who is playing.
	_people_card = PanelContainer.new()
	_people_card.add_theme_stylebox_override("panel", UITheme.card(UITheme.CARD, UITheme.PAPER_DEEP, 12, 2, false))
	_list.add_child(_people_card)
	var pv := VBoxContainer.new()
	pv.add_theme_constant_override("separation", UITheme.GAP_XS)
	_people_card.add_child(pv)
	_locals = VBoxContainer.new()
	_locals.add_theme_constant_override("separation", UITheme.GAP_XS)
	pv.add_child(_locals)
	_people = LobbyPanel.people_box()   # hook: N2
	pv.add_child(_people)   # hook: N2
	_settings = SettingsPanel.make(true)   # hook: F5
	_settings.visible = false
	_settings.back_requested.connect(_toggle_settings)   # hook: F5
	v.add_child(_settings)
	_hints = UINav.hint_bar([["accept", "Select"], ["back", "Resume"]])
	_hints.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_child(_hints)


func _unhandled_input(event: InputEvent) -> void:
	if not visible and event.is_action_pressed("pause"):
		if hud and not hud.catalog.visible:
			open()
			get_viewport().set_input_as_handled()
		return
	if not visible:
		return
	# Pause or Back: the settings close first, then the menu.
	if event.is_action_pressed("pause") or (event.is_action_pressed("ui_cancel") and not _settings.visible):
		if _settings.visible:
			_toggle_settings()
		else:
			close()
		get_viewport().set_input_as_handled()


func open() -> void:
	visible = true
	_save_btn.visible = Net.is_authority()   # hook: N2
	_save_note.visible = false
	var w := hud.world if hud else GameWorld.current
	if w and w.day:
		_sub.text = "%s · Day %d" % [w.restaurant_name, w.day.day]
	_fill_locals()
	LobbyPanel.fill_people(_people)   # hook: N2
	_people_card.visible = _people.visible or _locals.get_child_count() > 0
	if hud:
		hud._toasts.visible = false   # (the HUD stops while paused; it shows them again after)
	if not Net.is_online():
		get_tree().paused = true
	(_list.get_child(0) as Button).grab_focus.call_deferred()


func close() -> void:
	visible = false
	_settings.visible = false
	_list.visible = true   # hook: F5
	get_tree().paused = false


## Only the host saves. It says what happened: saved, or why not.
func _save() -> void:
	if not Net.is_authority():
		return
	var w := hud.world if hud else GameWorld.current
	var ok := Saves.save_now(w)
	_save_note.visible = true
	if ok:
		_save_note.text = "Saved. You can quit safely."
		_save_note.add_theme_color_override("font_color", UITheme.GOOD.darkened(0.2))
	else:
		_save_note.text = Saves.MIDDAY_NOTE if w and not Saves.can_save_now(w) else "Could not save the game. Check there is free disk space."
		_save_note.add_theme_color_override("font_color", UITheme.BAD.darkened(0.1))


## Offline: the players at this screen, each with their colour and device.
func _fill_locals() -> void:
	for c in _locals.get_children():
		_locals.remove_child(c)
		c.queue_free()
	var w := hud.world if hud else GameWorld.current
	if w == null or Net.is_online():
		return
	var ps := w.players()
	_locals.add_child(UITheme.label("WHO'S PLAYING", UITheme.CAPTION, "bold", UITheme.INK_SOFT))
	for p in ps:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", UITheme.GAP_S)
		var sw := ColorRect.new()
		sw.color = p.actor_color()
		sw.custom_minimum_size = Vector2(14, 14)
		sw.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(sw)
		var l := UITheme.label(p.player_name, UITheme.BODY, "bold", UITheme.INK)
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		row.add_child(l)
		row.add_child(UITheme.label(Inputs.device_name(p.device), UITheme.CAPTION, "regular", UITheme.INK_SOFT))
		_locals.add_child(row)
	if ps.size() < GameConst.MAX_PLAYERS:
		var g := HBoxContainer.new()
		g.add_theme_constant_override("separation", 6)
		g.add_child(UITheme.label("Another controller joins with", UITheme.CAPTION, "regular", UITheme.INK_SOFT))
		g.add_child(InputGlyph.for_code(Inputs.PAD_BASE, JOY_BUTTON_A, 20.0))
		_locals.add_child(g)


func _toggle_settings() -> void:
	_settings.visible = not _settings.visible
	# hook: F5 (the settings take the place of the menu buttons, so they fit)
	_list.visible = not _settings.visible
	_hints.visible = not _settings.visible
	if _settings.visible:
		_settings.focus_first.call_deferred()
	else:
		_settings_btn.grab_focus.call_deferred()   # back where it was opened
