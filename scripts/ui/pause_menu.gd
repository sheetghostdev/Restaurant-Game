class_name PauseMenu
extends Control
## Pause / options overlay. Pauses the simulation only in offline games.

var hud: HUD
var _list: VBoxContainer
var _settings: SettingsPanel
var _help: Label
var _save_btn: Button          # hook: N2 (hidden for joiners: only the host saves)
var _people: VBoxContainer     # hook: N2 (who is connected)


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	visible = false
	var dim := ColorRect.new()
	dim.color = Color(0.08, 0.07, 0.1, 0.6)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var card := UITheme.panel()
	card.custom_minimum_size = Vector2(520, 0)
	center.add_child(card)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	card.add_child(v)
	var t := UITheme.heading("Paused", 44)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(t)
	_list = VBoxContainer.new()
	_list.add_theme_constant_override("separation", 8)
	v.add_child(_list)
	_list.add_child(UITheme.button("Resume", close))
	_save_btn = UITheme.button("Save game", func():   # hook: N2 (kept in _save_btn)
		# Only at a safe point (morning, results, evening); mid-day it says
		# that today will restart from this morning.
		Saves.save_now(hud.world if hud else GameWorld.current))
	_list.add_child(_save_btn)
	_list.add_child(UITheme.button("Recipe book", func():
		close()
		if hud:
			hud.recipe_book.open()))
	_list.add_child(UITheme.button("Settings & controls", _toggle_settings))
	GuideTipsLog.add_pause_buttons(self, _list)   # hook: T1 (tips log, "I know this", kitchen tools)
	_list.add_child(UITheme.button("Quit to title", func():
		close()
		get_tree().call_group(&"main", "return_to_menu")))
	_people = LobbyPanel.people_box()   # hook: N2
	_list.add_child(_people)   # hook: N2
	_settings = SettingsPanel.make(true)   # hook: F5
	_settings.visible = false
	_settings.back_requested.connect(_toggle_settings)   # hook: F5
	v.add_child(_settings)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("pause"):
		if visible:
			close()
		elif hud and not hud.catalog.visible:
			open()
		get_viewport().set_input_as_handled()


func open() -> void:
	visible = true
	_save_btn.visible = Net.is_authority()   # hook: N2
	LobbyPanel.fill_people(_people)   # hook: N2
	if not Net.is_online():
		get_tree().paused = true
	(_list.get_child(0) as Button).grab_focus.call_deferred()


func close() -> void:
	visible = false
	_settings.visible = false
	_list.visible = true   # hook: F5
	get_tree().paused = false


func _toggle_settings() -> void:
	_settings.visible = not _settings.visible
	# hook: F5 (the settings take the place of the menu buttons, so they fit)
	_list.visible = not _settings.visible
	if _settings.visible:
		_settings.focus_first.call_deferred()
	else:
		(_list.get_child(0) as Button).grab_focus.call_deferred()
