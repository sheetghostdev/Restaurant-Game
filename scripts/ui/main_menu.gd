class_name MainMenu
extends Node
## Title screen over a slowly turning miniature of the starting restaurant.

var main: Node
var _backdrop: Node3D
var _cam: Camera3D
var _angle := 0.0
var _status: Label
var _buttons: VBoxContainer
var _name: LineEdit
var _lobby: LobbyPanel
var _lobby_shade: Control
var _rejoin_label := ""       ## set after a dropped connection: offers "Rejoin"
var _host_setup := {}         ## a new restaurant waiting for "how will friends join?"
var _host_picked := false     ## the host way was picked on the way into the new-game screen
var _settings: SettingsPanel
var _settings_btn: Button   # hook: F5
var _profile_btn: Button   # hook: P1
var _profile: Control   # hook: P1 (the profile screen's card)
var _center := Vector3(11, 0, 4)
var _radius := 27.0
var _confirm_new := false
var _left: Control
var _new_panel: NewGamePanel
var _preview_key := ""
var _logo: GameLogo
var _hints: Control
var _nav: UINav
var _name_card: Control
var _foot: Control


func _ready() -> void:
	add_child(IconRenderer.new())
	_pick_active_slot()
	var m := Saves.meta() if Saves.has_save() else {}
	_build_backdrop(StringName(m.get("location", "main_street")), StringName(m.get("format", "diner")))
	_build_ui()


## The slowly turning miniature behind the menu: the saved restaurant, or the
## place being picked on the new-game screen.
func _build_backdrop(loc_id: StringName, fmt_id: StringName) -> void:
	var key := "%s|%s" % [loc_id, fmt_id]
	if key == _preview_key:
		return
	_preview_key = key
	if _backdrop:
		_backdrop.queue_free()
		_backdrop = null
	_backdrop = Node3D.new()
	add_child(_backdrop)
	var loc: LocationDef = Content.locations.get(loc_id, Content.locations.get(&"main_street"))
	var fmt: RestaurantFormatDef = Content.formats.get(fmt_id, Content.formats.get(&"diner"))
	var light := LightingRig.new()
	light.space = loc != null and loc.theme == "space"
	_backdrop.add_child(light)
	light.set_hour(15.5, true)
	if loc == null:
		return
	var f := FileAccess.open(loc.layout_path, FileAccess.READ)
	if f == null:
		return
	var layout: Dictionary = JSON.parse_string(f.get_as_text())
	var grid := RestaurantGrid.new()
	_backdrop.add_child(grid)
	grid.load_layout(layout)
	var builder := RestaurantBuilder.new()
	_backdrop.add_child(builder)
	builder.setup(grid, layout)
	if fmt:
		builder.sign_text = fmt.sign_text
	builder.rebuild()
	light.builder = builder
	var fixtures: Array = layout.get("fixtures", []).duplicate()
	var slots: Array = layout.get("stations", [])
	if fmt:
		for i in mini(slots.size(), fmt.stations.size()):
			var sc: Array = slots[i]
			fixtures.push_back({"def": String(fmt.stations[i]), "cell": [sc[0], sc[1]], "rot": sc[2] if sc.size() > 2 else 0})
	if loc.theme == "train":
		# The rolling stock and a platform, standing at a station.
		TrainLine.dress(_backdrop, grid, builder.ground_y, grid.lot.position.x, grid.lot.end.x)
		for x in range(grid.lot.position.x, grid.lot.end.x):
			var slab := Models.instance(&"platform_slab")
			slab.position = Vector3(x + 0.5, 0, 7.5)
			_backdrop.add_child(slab)
	if loc.theme == "space":
		var lc := Vector2(grid.lot.get_center())
		SpaceOrbit.add_starfield(_backdrop, lc)
		SpaceOrbit.add_planet(_backdrop, lc)
	for fx in fixtures:
		var fd := Content.fixture(StringName(fx["def"]))
		if fd == null:
			continue
		var m := Models.instance(fd.model if fd.model != &"" else fd.id)
		var c: Array = fx["cell"]
		m.position = GameConst.cell_center(Vector2i(c[0], c[1]))
		m.rotation.y = int(fx.get("rot", 0)) * PI * 0.5
		_backdrop.add_child(m)
	var b := grid.building_bounds()
	_center = Vector3(b.get_center().x, 0, b.get_center().y)
	_radius = clampf(maxf(b.size.x, b.size.y) * 1.1, 24.0, 34.0)
	# A few diners to bring it to life
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	for i in 7:
		var rig := CharacterRig.new()
		_backdrop.add_child(rig)
		var app := CharacterRig.random_appearance(rng)
		if i < 2:
			app = PlayerCharacter.appearance_for(i)
		rig.build(app)
		rig.position = Vector3(rng.randf_range(b.position.x + 1, b.end.x - 1), 0, rng.randf_range(b.position.y + 1, b.end.y - 1))
		rig.rotation.y = rng.randf() * TAU
		rig.anim = CharacterRig.Anim.IDLE
	_cam = Camera3D.new()
	_cam.fov = 32
	_backdrop.add_child(_cam)
	_cam.current = true
	_apply_blur()


## The backdrop's miniature blur follows the tilt-shift setting, like the
## game's own camera.
func _apply_blur() -> void:
	if _cam == null:
		return
	if not bool(Settings.get_value("tilt_shift")):
		_cam.attributes = null
		return
	var attrs := CameraAttributesPractical.new()
	attrs.dof_blur_far_enabled = true
	attrs.dof_blur_far_distance = 34.0
	attrs.dof_blur_far_transition = 12.0
	attrs.dof_blur_near_enabled = true
	attrs.dof_blur_near_distance = 14.0
	attrs.dof_blur_near_transition = 6.0
	attrs.dof_blur_amount = 0.06
	_cam.attributes = attrs


func _build_ui() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.theme = UITheme.get_theme()
	layer.add_child(root)
	# A soft shade on the left, so the menu reads over any backdrop.
	var shade := TextureRect.new()
	var grad := Gradient.new()
	grad.set_color(0, Color(0.09, 0.07, 0.08, 0.72))
	grad.set_color(1, Color(0.09, 0.07, 0.08, 0.0))
	grad.add_point(0.55, Color(0.09, 0.07, 0.08, 0.5))
	var gt := GradientTexture2D.new()
	gt.gradient = grad
	gt.width = 256
	gt.height = 4
	shade.texture = gt
	shade.stretch_mode = TextureRect.STRETCH_SCALE
	shade.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	shade.anchor_bottom = 1.0
	shade.offset_right = 900
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(shade)
	var v := VBoxContainer.new()
	_left = v
	v.position = Vector2(56, 34)
	v.custom_minimum_size = Vector2(600, 0)
	v.add_theme_constant_override("separation", UITheme.GAP_S)
	root.add_child(v)
	_logo = GameLogo.new()
	_logo.custom_minimum_size = Vector2(600, 290)
	v.add_child(_logo)
	var sub := UITheme.over_scene(UITheme.label("Build it. Stock it. Somehow keep it running.", 22, "bold", UITheme.CARD), 8)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(sub)
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 6)
	v.add_child(gap)
	# The menu card: the restaurants first, then everything else.
	var card := UITheme.panel()
	var cs := UITheme.card()
	cs.content_margin_left = 16
	cs.content_margin_right = 16
	cs.content_margin_top = 12
	cs.content_margin_bottom = 14
	card.add_theme_stylebox_override("panel", cs)
	v.add_child(card)
	_buttons = VBoxContainer.new()
	_buttons.add_theme_constant_override("separation", UITheme.GAP_S)
	card.add_child(_buttons)
	_status = UITheme.over_scene(UITheme.label("", 18, "bold", Pal.MUSTARD), 6)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(_status)
	# Your name, top right: who you are when you play together.
	var name_card := UITheme.panel()
	_name_card = name_card
	name_card.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	name_card.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	name_card.position = Vector2(-28, 28)
	root.add_child(name_card)
	var name_row := HBoxContainer.new()
	name_row.add_theme_constant_override("separation", UITheme.GAP_S)
	name_card.add_child(name_row)
	var nl := UITheme.label("Playing as", UITheme.SMALL, "bold", UITheme.INK_SOFT)
	nl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	name_row.add_child(nl)
	_name = LineEdit.new()
	_name.text = Settings.get_value("player_name")
	_name.max_length = 16
	_name.custom_minimum_size = Vector2(200, 0)
	_name.add_theme_font_override("font", UITheme.font("bold"))
	_name.text_changed.connect(func(t): Settings.set_value("player_name", t.substr(0, 16)))
	name_row.add_child(_name)
	var settings_card := UITheme.panel()
	settings_card.visible = false
	_settings = SettingsPanel.make(true)   # hook: F5
	var sv := VBoxContainer.new()
	sv.add_theme_constant_override("separation", UITheme.GAP_S)
	settings_card.add_child(sv)
	var st := UITheme.heading("Settings", UITheme.H1)
	st.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sv.add_child(st)
	sv.add_child(_settings)
	_settings.back_requested.connect(func(): _show_settings(false))   # hook: F5
	settings_card.set_anchors_preset(Control.PRESET_CENTER)   # hook: F5 (centred, grows both ways)
	settings_card.grow_horizontal = Control.GROW_DIRECTION_BOTH
	settings_card.grow_vertical = Control.GROW_DIRECTION_BOTH
	root.add_child(settings_card)
	_settings.set_meta(&"card", settings_card)
	# Version, bottom right; button hints, bottom left.
	var foot := UITheme.over_scene(UITheme.label("v%s%s" % [ProjectSettings.get_setting("application/config/version"), " · Godot %s · F1 in game for debug tools" % Engine.get_version_info()["string"] if Net.dev_tools_enabled() else ""], UITheme.CAPTION, "bold", Color(UITheme.CARD, 0.9)), 5)  # hook: F2
	foot.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_foot = foot
	root.add_child(foot)
	foot.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT, Control.PRESET_MODE_MINSIZE, 18)
	foot.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	foot.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_hints = UINav.hint_bar([["accept", "Select"], ["back", "Back"]], true)
	_hints.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_hints.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_hints.position = Vector2(24, -40)
	root.add_child(_hints)
	_new_panel = NewGamePanel.make()
	_new_panel.visible = false
	_new_panel.set_anchors_preset(Control.PRESET_CENTER)
	root.add_child(_new_panel)
	_new_panel.preview_changed.connect(func(l, f): _build_backdrop(l, f))
	_new_panel.closed.connect(func():
		_new_panel.visible = false
		_left.visible = true
		shade.visible = true
		var m := Saves.meta() if Saves.has_save() else {}
		_build_backdrop(StringName(m.get("location", "main_street")), StringName(m.get("format", "diner")))
		refresh())
	_new_panel.started.connect(func(setup: Dictionary, host: bool):
		if String(setup.get("mode", "")) == "kitchen":   # hook: T1 (the test kitchen has its own slot)
			Sandbox.use_kitchen_slot()   # hook: T1
			if setup.get("continue", false):   # hook: T1
				if host:   # hook: T1
					_host_setup = {}   # hook: T1
					_open_lobby("host")   # hook: T1
				else:   # hook: T1
					main.start_offline(true)   # hook: T1
				return   # hook: T1
		if host and not _host_picked:
			# Ask how friends will join first; the restaurant opens after.
			_host_setup = setup
			_open_lobby("host")
			return
		Saves.delete()
		if host:
			main.start_host(setup)
		else:
			main.start_offline(false, setup))
	_new_panel.set_meta(&"shade", shade)
	_lobby_shade = shade
	_nav = UINav.attach(root)
	_nav.track(_left)
	_nav.track(_new_panel)
	_nav.track(settings_card)
	Settings.changed.connect(func(k: String):
		if k == "tilt_shift" or k == "quality_preset":
			_apply_blur())
	if "--lobby=join" in OS.get_cmdline_user_args() or "--lobby=host" in OS.get_cmdline_user_args():
		_open_lobby.call_deferred("join" if "--lobby=join" in OS.get_cmdline_user_args() else "host")   # dev: screenshots
	# The letters tumble into place (at once with reduced flashing).
	if not Settings.reduce_flashing():
		_logo.settle = 0.0
		var tw := create_tween()
		tw.tween_property(_logo, "settle", 1.0, 0.9).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


## Back closes whatever is open over the menu.
func _unhandled_input(event: InputEvent) -> void:
	if not event.is_action_pressed("ui_cancel"):
		return
	# The new-game and profile screens close themselves; the lobby and the
	# settings are closed here.
	if is_instance_valid(_lobby) and _lobby.visible:
		_lobby.closed.emit()
	else:
		return
	get_viewport().set_input_as_handled()


## Playing together: the host or join screen (LobbyPanel) in place of the menu.
func _open_lobby(m: String) -> void:
	_close_lobby()
	_lobby = LobbyPanel.make(m)
	var root := _left.get_parent() as Control
	root.add_child(_lobby)
	_center_lobby.call_deferred()
	_left.visible = false
	_new_panel.visible = false
	_lobby_shade.visible = false
	_lobby.closed.connect(func():
		_close_lobby()
		_host_setup = {}
		_left.visible = true
		_lobby_shade.visible = true
		refresh())
	_lobby.host_chosen.connect(_on_host_chosen)
	_lobby.join_chosen.connect(func(target: Dictionary):
		_lobby.set_status("")
		main.start_join_target(target))
	_lobby.address_chosen.connect(func(text: String):
		Settings.set_value("last_address", text.strip_edges())
		_lobby.set_status("")
		main.start_join(text))
	_lobby.focus_first.call_deferred()


func _center_lobby() -> void:
	if is_instance_valid(_lobby):
		_lobby.reset_size()
		var at := (_lobby.get_parent_area_size() - _lobby.size) * 0.5
		_lobby.position = Vector2(maxf(at.x, 0.0), maxf(at.y, 0.0))


func _close_lobby() -> void:
	if is_instance_valid(_lobby):
		_lobby.queue_free()
	_lobby = null


func _on_host_chosen(kind: StringName, opts: Dictionary) -> void:
	main.host_method = {"kind": kind, "opts": opts}
	if not _host_setup.is_empty():
		# A new restaurant, opened for friends.
		var setup := _host_setup
		_host_setup = {}
		_close_lobby()
		Saves.delete()
		main.start_host(setup)
	elif Saves.has_save():
		_close_lobby()
		main.start_host()
	else:
		# Nothing saved: pick the restaurant next, then it opens for friends.
		_close_lobby()
		_host_picked = true
		_new_game()


var _slot_detail: Label


## hook: P1. The profile screen takes the place of the menu while it is open.
func show_profile(on: bool) -> void:
	if on and _profile == null:
		var panel := ProfilePanel.make()
		panel.set_anchors_preset(Control.PRESET_CENTER)
		panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
		panel.grow_vertical = Control.GROW_DIRECTION_BOTH
		panel.closed.connect(func(): show_profile(false))
		_left.get_parent().add_child(panel)
		_profile = panel
	if _profile:
		_profile.visible = on
		if on:
			(_profile as ProfilePanel).refresh()
			(_profile as ProfilePanel).focus_first.call_deferred()
	_left.visible = not on
	(_new_panel.get_meta(&"shade") as Control).visible = not on
	if not on and is_instance_valid(_profile_btn):
		_profile_btn.grab_focus.call_deferred()


## hook: F5. The settings take the place of the menu while they are open.
func _show_settings(on: bool) -> void:
	(_settings.get_meta(&"card") as Control).visible = on
	_left.visible = not on
	(_new_panel.get_meta(&"shade") as Control).visible = not on
	if on:
		_settings.focus_first.call_deferred()
	elif is_instance_valid(_settings_btn):
		_settings_btn.grab_focus.call_deferred()


func refresh() -> void:
	for c in _buttons.get_children():
		_buttons.remove_child(c)
		c.queue_free()
	_confirm_new = false
	_pick_active_slot()
	var first: Control = null
	var first_detail := ""
	var any_save := false
	for info in Saves.list_slots():
		var row := _slot_row(info)
		_buttons.add_child(row)
		if info["status"] in [Saves.ST_OK, Saves.ST_BACKUP]:
			any_save = true
		if first == null or info["slot"] == Saves.active_slot:
			first = row.get_child(0) as Control
			first_detail = _slot_detail_text(info)
	_slot_detail = UITheme.label(first_detail, UITheme.CAPTION, "bold", UITheme.INK_SOFT)
	_slot_detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_slot_detail.custom_minimum_size = Vector2(500, 0)
	_buttons.add_child(_slot_detail)
	var rule := HSeparator.new()
	var rs := StyleBoxLine.new()
	rs.color = UITheme.PAPER_DEEP
	rs.thickness = 2
	rule.add_theme_stylebox_override("separator", rs)
	_buttons.add_child(rule)
	var new_btn := UITheme.button("New Restaurant", func():
		var free := Saves.first_empty_slot()
		if free == "":
			set_status("All %d slots are in use. Delete one first, or pick a slot to play." % Saves.slots.size())
			Audio.play_ui(&"error")
			return
		Saves.active_slot = free
		_new_game(), 24)
	if not any_save:
		UITheme.primary(new_btn)
	_buttons.add_child(new_btn)
	var has_save: bool = Saves.has_save()
	_host_picked = false
	var online := HBoxContainer.new()
	online.add_theme_constant_override("separation", UITheme.GAP_S)
	_buttons.add_child(online)
	var host := UITheme.button("Host (this restaurant)" if has_save else "Host Online", func(): _open_lobby("host"), 20)
	var join := UITheme.button("Join Online", func(): _open_lobby("join"), 20)
	for b in [host, join]:
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		online.add_child(b)
	var more := HBoxContainer.new()
	more.add_theme_constant_override("separation", UITheme.GAP_S)
	_buttons.add_child(more)
	_profile_btn = UITheme.button("Profile & Medals", func(): show_profile(true), 20)   # hook: P1
	_settings_btn = UITheme.button("Settings", func(): _show_settings(true), 20)   # hook: F5
	var quit := UITheme.button("Quit", func(): get_tree().quit(), 20)
	_profile_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_settings_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	quit.custom_minimum_size = Vector2(96, 0)
	for b in [_profile_btn, _settings_btn, quit]:
		more.add_child(b)
	if _rejoin_label != "":
		var rj := UITheme.primary(UITheme.button("Rejoin %s" % _rejoin_label, func():
			_rejoin_label = ""
			main.rejoin(), 22))
		_buttons.add_child(rj)
		_buttons.move_child(rj, 0)
		first = rj
	first.grab_focus.call_deferred()


## The player's slots: the title screen opens the one played last. (Tests
## that redirect saves to their own slot are left alone.)
func _pick_active_slot() -> void:
	Sandbox.restore_slot()   # hook: T1 (the test kitchen's own slot is not a restaurant)
	if Saves.active_slot in Saves.slots and not Saves.has_save():
		var latest := Saves.latest_slot()
		Saves.active_slot = latest if latest != "" else Saves.DEFAULT_SLOT


const PHASE_LABELS := {"morning": "morning", "results": "end of day", "evening": "evening"}

## The focused slot's details, on one line under the slot list.
func _slot_detail_text(info: Dictionary) -> String:
	match String(info["status"]):
		Saves.ST_NONE:
			return "An empty slot: choose it to start a new restaurant there."
		Saves.ST_OK, Saves.ST_BACKUP:
			var t: Dictionary = info["tour"]
			var mode := "Career"
			if not t.is_empty():
				mode = "Endless tour, place %d" % (Tour.leg(t) + 1) if Tour.is_loop(t) else "Franchise Tour, leg %d of %d" % [Tour.leg(t) + 1, Tour.LEGS.size()]
			var out := "%s · %s · %s · %.1f stars" % [String(info["place"]), String(info["type"]), mode, float(info["stars"])]
			if String(info["saved_at"]) != "":
				out += " · saved %s" % String(info["saved_at"]).replace("T", " ").substr(0, 16)
			if info["status"] == Saves.ST_BACKUP:
				out += "\nIts latest save is damaged: an earlier copy will load."
			return out
	return String(info["message"])


func _show_slot_detail(text: String) -> void:
	if is_instance_valid(_slot_detail):
		_slot_detail.text = text


## One slot: play (or start) it, copy it to a free slot, delete it.
func _slot_row(info: Dictionary) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	var slot := String(info["slot"])
	var n := int(info["index"])
	var status := String(info["status"])
	var text := ""
	var play: Callable
	match status:
		Saves.ST_NONE:
			text = "Slot %d · empty" % n
			play = func():
				Saves.active_slot = slot
				_new_game()
		Saves.ST_OK, Saves.ST_BACKUP:
			var when := "Day %d" % int(info["day"])
			if String(info["phase"]) != "morning":
				when += ", %s" % PHASE_LABELS.get(String(info["phase"]), "")
			text = "Slot %d · %s · %s · %s" % [n, String(info["name"]), when, GameConst.money(float(info["money"]))]
			play = func():
				Saves.active_slot = slot
				main.start_offline(true)
		_:
			var label := "damaged, can't be opened"
			if status == Saves.ST_TOO_NEW:
				label = "%s: needs a newer version of the game" % String(info["name"])
			elif status == Saves.ST_UNPLAYABLE:
				label = "%s: can't be opened by this version" % String(info["name"])
			text = "Slot %d — %s" % [n, label]
			var why := String(info["message"])
			play = func():
				set_status(why)
				Audio.play_ui(&"error")
	var b := UITheme.button(text, play, 18)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	b.custom_minimum_size = Vector2(240, 0)
	if status == Saves.ST_NONE:
		b.add_theme_color_override("font_color", UITheme.INK_SOFT)
	elif status in [Saves.ST_OK, Saves.ST_BACKUP] and slot == Saves.active_slot:
		UITheme.primary(b)
	var detail := _slot_detail_text(info)
	b.tooltip_text = detail
	b.focus_entered.connect(func(): _show_slot_detail(detail))
	b.mouse_entered.connect(func(): _show_slot_detail(detail))
	row.add_child(b)
	if status in [Saves.ST_OK, Saves.ST_BACKUP]:
		row.add_child(UITheme.button("Copy", func():
			var to := Saves.first_empty_slot()
			if to == "":
				set_status("No empty slot to copy into. Delete one first.")
				Audio.play_ui(&"error")
			elif Saves.copy_slot(slot, to):
				set_status("Copied slot %d to slot %d." % [n, Saves.slots.find(to) + 1])
				refresh()
			else:
				set_status("Could not copy that save."), 16))
	if status != Saves.ST_NONE:
		var del := UITheme.danger(UITheme.button("Delete", func(): pass, 16))
		del.pressed.connect(func():
			if not del.has_meta(&"armed"):
				del.set_meta(&"armed", true)
				del.text = "Sure?"
				set_status("Press \"Sure?\" to delete slot %d for good." % n)
				return
			Saves.delete(slot)
			set_status("Slot %d deleted." % n)
			refresh())
		del.focus_exited.connect(func():
			if is_instance_valid(del) and del.has_meta(&"armed"):
				del.remove_meta(&"armed")
				del.text = "Delete")
		row.add_child(del)
	return row


func _new_game() -> void:
	_left.visible = false
	(_new_panel.get_meta(&"shade") as Control).visible = false
	_new_panel.visible = true
	_new_panel.reset_size()
	_new_panel.position = (_new_panel.get_parent_area_size() - _new_panel.size) * 0.5
	_new_panel.focus_first.call_deferred()
	_build_backdrop(_new_panel.location_id, _new_panel.format_id)


func set_status(text: String) -> void:
	if _status:
		_status.text = text
	if is_instance_valid(_lobby):
		_lobby.set_status(text)


## After a dropped connection: a "Rejoin" button at the top ("" removes it).
func show_rejoin(label: String) -> void:
	_rejoin_label = label if label != "" else "the game"
	refresh()


func has_rejoin() -> bool:
	return _rejoin_label != ""


func clear_rejoin() -> void:
	if _rejoin_label != "":
		_rejoin_label = ""
		refresh()


func _process(delta: float) -> void:
	if _name_card:
		_name_card.visible = _left.visible
		_foot.visible = _left.visible   # (the bigger screens reach the corner)
	if _cam == null:
		return
	_angle += delta * 0.05
	var r := _radius
	_cam.position = _center + Vector3(sin(_angle) * r, r * 0.63, cos(_angle) * r)
	_cam.look_at(_center + Vector3(-3.5, 0, 0).rotated(Vector3.UP, _angle), Vector3.UP)
