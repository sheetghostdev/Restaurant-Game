class_name LobbyPanel
extends PanelContainer
## Playing together, from the title screen.
##
## Host: pick how friends get in (Steam, the home network, or an address),
## showing only what works on this computer and saying plainly why the rest
## doesn't. Join: Steam friends' games and games on the home network in one
## list, refreshed as they come and go, plus "enter an address". Everything
## is a button or a text box, so a keyboard or a gamepad drives it all; it
## fits a 1280x800 screen.
##
## `people_box()` is the in-game part (the pause menu): who is connected,
## how friends get in, invite and remove.

signal closed
## Host: the player picked a way for friends to get in.
signal host_chosen(kind: StringName, opts: Dictionary)
## Join: a game from the list.
signal join_chosen(target: Dictionary)
## Join: an address typed in.
signal address_chosen(text: String)

const WIDTH := 760.0
const LIST_HEIGHT := 300.0

var mode := "host"
var _choice: StringName = &""
var _choice_opts := {}
var _choice_btns := {}
var _explain: Label
var _list: VBoxContainer
var _looking: Label
var _addr: LineEdit
var _first: Control
var _go: Button
var _status: Label
var _keys: Array = []
var _look_started := 0


static func make(m: String) -> LobbyPanel:
	var p := LobbyPanel.new()
	p.mode = m
	p.add_theme_stylebox_override("panel", UITheme.card(Pal.UI_PAPER, Pal.UI_INK, 18, 4))
	p.custom_minimum_size = Vector2(WIDTH, 0)
	return p


func _ready() -> void:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	add_child(v)
	var head := HBoxContainer.new()
	head.add_child(UITheme.heading("Host a Game" if mode == "host" else "Join a Game", 34))
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(sp)
	var back := UITheme.button("Back ✕", func(): closed.emit(), 18)
	head.add_child(back)
	v.add_child(head)
	var note := NetTransports.fallback_note(Net.transports)
	if note != "":
		var n := UITheme.label(note, 17, "bold", Pal.UI_INK_SOFT)
		n.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		n.custom_minimum_size = Vector2(WIDTH - 40, 0)
		v.add_child(n)
	if mode == "host":
		_build_host(v)
	else:
		_build_join(v)
	_status = UITheme.label("", 17, "bold", Pal.UI_BAD)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.custom_minimum_size = Vector2(WIDTH - 40, 0)
	v.add_child(_status)
	visibility_changed.connect(_on_visibility)


func _exit_tree() -> void:
	if mode == "join":
		Net.stop_discovery()


func set_status(text: String) -> void:
	if _status:
		_status.text = text


func focus_first() -> void:
	if is_instance_valid(_first):
		_first.grab_focus()


# -----------------------------------------------------------------------------
# Host
# -----------------------------------------------------------------------------

## The ways to host, as [kind, opts, button text, explanation].
static func host_options() -> Array:
	var out := []
	for c in Net.transport_choices():
		if not c["available"]:
			continue
		match c["kind"]:
			&"steam":
				out.push_back([&"steam", {"lobby": "friends"}, "Steam: friends can join", "Your Steam friends can join from their friends list, or when you invite them. No addresses, no router settings."])
				out.push_back([&"steam", {"lobby": "invite"}, "Steam: only people I invite", "Nobody can join unless you invite them through Steam."])
				out.push_back([&"steam", {"lobby": "public"}, "Steam: anyone can join", "Your game is listed for every Steam player of this game to join."])
			&"lan":
				out.push_back([&"lan", {}, "Home network", "Anyone on the same home network (the same Wi-Fi or router) sees your game in their Join list."])
			&"direct":
				out.push_back([&"direct", {}, "By address", "Friends type in your address. From outside your home network you will need to forward port %d on your router." % Net.default_port()])
	return out


func _build_host(v: VBoxContainer) -> void:
	v.add_child(UITheme.label("HOW WILL FRIENDS JOIN?", 18, "bold", Pal.UI_INK_SOFT))
	var opts := VBoxContainer.new()
	opts.add_theme_constant_override("separation", 6)
	v.add_child(opts)
	var list := host_options()
	for o in list:
		var b := _toggle(String(o[2]))
		var kind: StringName = o[0]
		var od: Dictionary = o[1]
		var why := String(o[3])
		b.pressed.connect(func(): _pick(kind, od, why))
		b.focus_entered.connect(func(): _pick(kind, od, why))
		opts.add_child(b)
		_choice_btns["%s|%s" % [kind, od.get("lobby", "")]] = b
		if _first == null:
			_first = b
	_explain = UITheme.label("", 17, "regular", Pal.UI_INK)
	_explain.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_explain.custom_minimum_size = Vector2(WIDTH - 40, 48)
	v.add_child(_explain)
	_go = UITheme.button("Continue  ▸", func():
		if _choice != &"":
			host_chosen.emit(_choice, _choice_opts), 22)
	_go.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	v.add_child(_go)
	if not list.is_empty():
		var d: Array = list[0]
		# The home network when Steam can't be used; else the first (Steam).
		_pick(d[0], d[1], String(d[3]))


func _pick(kind: StringName, opts: Dictionary, why: String) -> void:
	_choice = kind
	_choice_opts = opts
	var key := "%s|%s" % [kind, opts.get("lobby", "")]
	for k in _choice_btns:
		(_choice_btns[k] as Button).set_pressed_no_signal(k == key)
	if _explain:
		_explain.text = why


func _toggle(text: String) -> Button:
	var b := Button.new()
	b.toggle_mode = true
	b.text = text
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.add_theme_font_size_override("font_size", 19)
	var on := UITheme.card(Pal.UI_ACCENT, Pal.UI_INK, 10, 3, false)
	b.add_theme_stylebox_override("pressed", on)
	b.add_theme_stylebox_override("hover_pressed", on)
	b.add_theme_color_override("font_pressed_color", Color.WHITE)
	b.add_theme_color_override("font_hover_pressed_color", Color.WHITE)
	# Focus is a ring around the button, so the picked one stays readable.
	var ring := StyleBoxFlat.new()
	ring.draw_center = false
	ring.set_border_width_all(3)
	ring.border_color = Pal.UI_INK
	ring.set_corner_radius_all(10)
	ring.set_expand_margin_all(3)
	b.add_theme_stylebox_override("focus", ring)
	b.focus_entered.connect(func(): Audio.play_ui(&"ui_hover", -6.0))
	return b


# -----------------------------------------------------------------------------
# Join
# -----------------------------------------------------------------------------

func _build_join(v: VBoxContainer) -> void:
	v.add_child(UITheme.label("GAMES YOU CAN JOIN", 18, "bold", Pal.UI_INK_SOFT))
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(WIDTH - 40, LIST_HEIGHT)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(scroll)
	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 6)
	scroll.add_child(_list)
	_looking = UITheme.label("Looking for games…", 18, "regular", Pal.UI_INK_SOFT)
	_looking.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_looking.custom_minimum_size = Vector2(WIDTH - 60, 0)
	_list.add_child(_looking)
	v.add_child(UITheme.label("OR ENTER AN ADDRESS", 18, "bold", Pal.UI_INK_SOFT))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	v.add_child(row)
	_addr = LineEdit.new()
	_addr.text = String(Settings.get_value("last_address"))
	_addr.placeholder_text = "192.168.1.20"
	_addr.custom_minimum_size = Vector2(340, 0)
	_addr.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_addr.text_submitted.connect(func(t: String): address_chosen.emit(t))
	row.add_child(_addr)
	row.add_child(UITheme.button("Connect", func(): address_chosen.emit(_addr.text), 20))
	_first = _addr
	Net.games_changed.connect(_refresh_games)
	_look_started = Time.get_ticks_msec()
	Net.start_discovery()
	_refresh_games()
	var tick := Timer.new()
	tick.wait_time = 1.0
	tick.autostart = true
	tick.timeout.connect(_update_looking)
	add_child(tick)


func _on_visibility() -> void:
	if mode != "join":
		return
	if is_visible_in_tree():
		Net.start_discovery()
		_look_started = Time.get_ticks_msec()
	else:
		Net.stop_discovery()


func _update_looking() -> void:
	if not is_instance_valid(_looking):
		return
	var secs := (Time.get_ticks_msec() - _look_started) / 1000
	if _keys.is_empty():
		_looking.visible = true
		if secs < 4:
			_looking.text = "Looking for games…"
		else:
			var steam_ok: bool = Net.transport_of(&"steam") != null and Net.transport_of(&"steam").available()
			_looking.text = "No games found yet. Ask your friend to host%s, or enter their address below." % (" (on Steam, or on this home network)" if steam_ok else " on this home network")
	else:
		_looking.visible = false


func _refresh_games() -> void:
	if not is_instance_valid(_list):
		return
	var games := Net.found_games()
	var keys := games.map(func(g): return _key(g))
	if keys == _keys:
		# The same games: just bring the words up to date.
		for i in games.size():
			var b := _list.get_child(i + 1) as Button
			if b:
				b.text = _game_text(games[i])
		return
	var had_focus := ""
	var f := get_viewport().gui_get_focus_owner() if get_viewport() else null
	if f and f.get_parent() == _list:
		had_focus = String(f.get_meta(&"key", ""))
	_keys = keys
	for c in _list.get_children():
		if c != _looking:
			c.queue_free()
	var refocus: Control = null
	for g in games:
		var gd: Dictionary = g
		var b := UITheme.button(_game_text(gd), func(): join_chosen.emit(gd), 18)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.set_meta(&"key", _key(gd))
		if not bool(gd.get("joinable", true)):
			b.disabled = true
			b.focus_mode = Control.FOCUS_NONE
		_list.add_child(b)
		if _key(gd) == had_focus:
			refocus = b
	if refocus:
		refocus.grab_focus.call_deferred()
	_update_looking()


static func _key(g: Dictionary) -> String:
	return "%s|%s|%s|%s" % [g.get("kind", ""), g.get("lobby", ""), g.get("address", ""), g.get("port", "")]


## "The Corner Diner · Main Street — 2 of 6 players · Ay · Steam friend"
static func _game_text(g: Dictionary) -> String:
	var parts := []
	parts.push_back(String(g.get("label", "A restaurant")))
	var detail := "%d of %d players" % [int(g.get("players", 0)), int(g.get("max", GameConst.MAX_PLAYERS))]
	if String(g.get("host", "")) != "" and not bool(g.get("friend_game", false)):
		detail += " · hosted by %s" % String(g["host"])
	detail += " · %s" % ("Steam" if String(g.get("kind", "")) == "steam" else "home network")
	if not bool(g.get("joinable", true)):
		detail += " · %s" % String(g.get("why", "can't join"))
	return "%s\n%s" % [parts[0], detail]


# -----------------------------------------------------------------------------
# In game: who is here (the pause menu)
# -----------------------------------------------------------------------------

## A box listing who is playing (`fill_people` refreshes it; the pause menu
## does when it opens). The host sees how friends get in, an invite button
## (Steam) and can remove a player; joiners see who is here and their round
## trip to the host.
static func people_box() -> VBoxContainer:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	box.visible = false
	return box


static func fill_people(box: VBoxContainer) -> void:
	if not is_instance_valid(box):
		return
	for c in box.get_children():
		c.queue_free()
	if not Net.is_online():
		box.visible = false
		return
	box.add_child(UITheme.label("WHO'S HERE", 16, "bold", Pal.UI_INK_SOFT))
	var w := GameWorld.current
	var by_peer := {}
	if w:
		for p in w.players():
			var arr: Array = by_peer.get(p.peer_id, [])
			arr.push_back(p.player_name)
			by_peer[p.peer_id] = arr
	var me := Net.my_id()
	var peers := by_peer.keys()
	peers.sort()
	for peer in peers:
		var names := ", ".join(by_peer[peer])
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		var who := names
		if peer == 1:
			who += " (host)"
		if peer == me:
			who += " — this computer"
		elif Net.is_hosting():
			var ms := Net.rtt_ms(peer)
			if ms > 0.0:
				who += " — %d ms" % roundi(ms)
		elif peer == 1 and Net.rtt_ms() > 0.0:
			who += " — %d ms" % roundi(Net.rtt_ms())
		var l := UITheme.label(who, 17, "regular", Pal.UI_INK)
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		l.clip_text = true
		row.add_child(l)
		if Net.is_hosting() and peer != 1:
			var pid: int = peer
			var kick := UITheme.button("Remove", func(): pass, 15)
			kick.pressed.connect(func():
				if not kick.has_meta(&"armed"):
					kick.set_meta(&"armed", true)
					kick.text = "Sure?"
					return
				Net.kick(pid)
				LobbyPanel.fill_people.call_deferred(box))
			kick.focus_exited.connect(func():
				if is_instance_valid(kick) and kick.has_meta(&"armed"):
					kick.remove_meta(&"armed")
					kick.text = "Remove")
			row.add_child(kick)
		box.add_child(row)
	if Net.is_hosting():
		var how := UITheme.label(Net.reach_text(), 15, "regular", Pal.UI_INK_SOFT)
		how.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		how.custom_minimum_size = Vector2(440, 0)
		box.add_child(how)
		if Net.can_invite():
			box.add_child(UITheme.button("Invite friends (Steam)", func(): Net.invite_friends(), 17))
	box.visible = true
