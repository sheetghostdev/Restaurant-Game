extends Node
## Autoload "Inputs": per-device input for local co-op, bindings, glyphs,
## joining and leaving, rumble.
##
## Godot's InputMap merges every device into one set of actions, which doesn't
## work for several people on one machine. Instead each local player is bound
## to an input *device*: keyboard scheme A (left hand: WASD), keyboard scheme B
## (right hand: arrows) or a gamepad. Devices are polled directly and expose a
## uniform state (`read`). Polling, not events, so a key released while a menu
## swallowed the event can never stay stuck down.
##
## Device ids: 0 = keyboard A, 1 = keyboard B, 100+n = gamepad n.
##
## Bindings: every action of every scheme can be rebound and is stored through
## Settings ("input_bindings"); a null read means "use the defaults". All
## gamepads share one scheme. A gamepad binding is a JOY_BUTTON_* index, or
## PAD_LT / PAD_RT for the analogue triggers.

signal device_join_requested(device: int)
signal device_leave_requested(device: int)
## Bindings or input options changed (glyphs redraw on this).
signal bindings_changed
## A controller was told to vibrate (for tests and anything that wants to
## echo it on screen).
signal rumbled(device: int, weak: float, strong: float)

const KB_A := 0
const KB_B := 1
const PAD_BASE := 100
const PAD_LT := 100 + JOY_AXIS_TRIGGER_LEFT
const PAD_RT := 100 + JOY_AXIS_TRIGGER_RIGHT

## Holding "back" this long leaves the game (any player but player one).
const LEAVE_HOLD := 1.0
## A shorter press of "back" is a tap: it toggles the overview camera.
const BACK_TAP := 0.35
const DEFAULT_DEADZONE := 0.2
## Stick response: past the deadzone, tilt is raised to this power (fine
## control near the centre), and anything past OUTER is full speed.
const STICK_CURVE := 1.35
const STICK_OUTER := 0.92

## Game actions each scheme binds, in the order the controls screen lists them.
const GAME_ACTIONS := ["up", "down", "left", "right", "grab", "use", "alt", "dash", "back"]
const PAD_ACTIONS := ["grab", "use", "alt", "dash", "back", "pause", "recipe_book"]
const KB_A_ACTIONS := ["up", "down", "left", "right", "grab", "use", "alt", "dash", "back", "pause", "recipe_book", "zoom_in", "zoom_out"]
const KB_B_ACTIONS := ["up", "down", "left", "right", "grab", "use", "alt", "dash", "back"]
## Shared menu actions (InputMap), fed from keyboard A's and the gamepad's rows.
const UI_ACTIONS := ["pause", "recipe_book", "zoom_in", "zoom_out"]

const ACTION_NAMES := {
	"up": "Move up", "down": "Move down", "left": "Move left", "right": "Move right",
	"grab": "Grab / put down", "use": "Use / work", "alt": "Toss / ping / rotate",
	"dash": "Dash", "back": "Overview (hold: leave)", "pause": "Pause",
	"recipe_book": "Recipe book", "zoom_in": "Zoom in", "zoom_out": "Zoom out",
}

## Physical keys, so they work on any layout. Keyboard A and B share no key:
## two people on one keyboard never trigger each other's actions.
const DEFAULTS := {
	"kb_a": {
		"up": [KEY_W], "down": [KEY_S], "left": [KEY_A], "right": [KEY_D],
		"grab": [KEY_SPACE], "use": [KEY_E, KEY_F], "alt": [KEY_Q], "dash": [KEY_SHIFT],
		"back": [KEY_TAB], "pause": [KEY_ESCAPE], "recipe_book": [KEY_R],
		"zoom_in": [KEY_EQUAL, KEY_KP_ADD], "zoom_out": [KEY_MINUS, KEY_KP_SUBTRACT],
	},
	"kb_b": {
		"up": [KEY_UP], "down": [KEY_DOWN], "left": [KEY_LEFT], "right": [KEY_RIGHT],
		"grab": [KEY_ENTER, KEY_KP_ENTER, KEY_KP_0], "use": [KEY_SLASH, KEY_KP_1],
		"alt": [KEY_PERIOD, KEY_KP_2], "dash": [KEY_SEMICOLON, KEY_KP_3],
		"back": [KEY_BACKSPACE],
	},
	"pad": {
		"grab": [JOY_BUTTON_A], "use": [JOY_BUTTON_X, PAD_RT], "alt": [JOY_BUTTON_Y],
		"dash": [JOY_BUTTON_B, JOY_BUTTON_RIGHT_SHOULDER], "back": [JOY_BUTTON_BACK],
		"pause": [JOY_BUTTON_START], "recipe_book": [JOY_BUTTON_RIGHT_STICK],
	},
}

## Short names for keys whose engine name is long or unclear.
const KEY_NAMES := {
	KEY_SPACE: "Space", KEY_ENTER: "Enter", KEY_KP_ENTER: "Num Enter", KEY_SHIFT: "Shift",
	KEY_CTRL: "Ctrl", KEY_ALT: "Alt", KEY_TAB: "Tab", KEY_BACKSPACE: "Bksp",
	KEY_ESCAPE: "Esc", KEY_UP: "Up", KEY_DOWN: "Down", KEY_LEFT: "Left", KEY_RIGHT: "Right",
	KEY_SLASH: "/", KEY_PERIOD: ".", KEY_COMMA: ",", KEY_SEMICOLON: ";", KEY_APOSTROPHE: "'",
	KEY_MINUS: "-", KEY_EQUAL: "=", KEY_BRACKETLEFT: "[", KEY_BRACKETRIGHT: "]",
	KEY_BACKSLASH: "\\", KEY_QUOTELEFT: "`", KEY_DELETE: "Del", KEY_INSERT: "Ins",
	KEY_HOME: "Home", KEY_END: "End", KEY_PAGEUP: "PgUp", KEY_PAGEDOWN: "PgDn",
	KEY_CAPSLOCK: "Caps", KEY_KP_ADD: "Num +", KEY_KP_SUBTRACT: "Num -",
	KEY_KP_MULTIPLY: "Num *", KEY_KP_DIVIDE: "Num /", KEY_KP_PERIOD: "Num .",
}

## Labels by pad family. Godot names buttons by position: JOY_BUTTON_A is
## always the bottom face button (Cross on PlayStation, B on Nintendo).
const PAD_LABELS := {
	&"xbox": {
		JOY_BUTTON_A: "A", JOY_BUTTON_B: "B", JOY_BUTTON_X: "X", JOY_BUTTON_Y: "Y",
		JOY_BUTTON_LEFT_SHOULDER: "LB", JOY_BUTTON_RIGHT_SHOULDER: "RB", PAD_LT: "LT", PAD_RT: "RT",
		JOY_BUTTON_BACK: "View", JOY_BUTTON_START: "Menu", JOY_BUTTON_GUIDE: "Guide",
		JOY_BUTTON_LEFT_STICK: "LS", JOY_BUTTON_RIGHT_STICK: "RS",
	},
	&"playstation": {
		JOY_BUTTON_A: "Cross", JOY_BUTTON_B: "Circle", JOY_BUTTON_X: "Square", JOY_BUTTON_Y: "Triangle",
		JOY_BUTTON_LEFT_SHOULDER: "L1", JOY_BUTTON_RIGHT_SHOULDER: "R1", PAD_LT: "L2", PAD_RT: "R2",
		JOY_BUTTON_BACK: "Create", JOY_BUTTON_START: "Options", JOY_BUTTON_GUIDE: "PS",
		JOY_BUTTON_LEFT_STICK: "L3", JOY_BUTTON_RIGHT_STICK: "R3", JOY_BUTTON_TOUCHPAD: "Touchpad",
	},
	&"nintendo": {
		JOY_BUTTON_A: "B", JOY_BUTTON_B: "A", JOY_BUTTON_X: "Y", JOY_BUTTON_Y: "X",
		JOY_BUTTON_LEFT_SHOULDER: "L", JOY_BUTTON_RIGHT_SHOULDER: "R", PAD_LT: "ZL", PAD_RT: "ZR",
		JOY_BUTTON_BACK: "−", JOY_BUTTON_START: "+", JOY_BUTTON_GUIDE: "Home",
		JOY_BUTTON_LEFT_STICK: "LS", JOY_BUTTON_RIGHT_STICK: "RS", JOY_BUTTON_MISC1: "Capture",
	},
}
const DPAD_NAMES := {
	JOY_BUTTON_DPAD_UP: "D-pad up", JOY_BUTTON_DPAD_DOWN: "D-pad down",
	JOY_BUTTON_DPAD_LEFT: "D-pad left", JOY_BUTTON_DPAD_RIGHT: "D-pad right",
}

## When only one keyboard player exists, they move with WASD or the arrows.
var solo_keyboard := true
## The device playing as player one (-1 before the first game).
var p1_device := -1
## False when player one was given a device nobody chose (started from the
## command line, or their controller was unplugged): the first device to press
## a button then becomes player one.
var p1_confirmed := false
## True while the controls screen waits for a key: no joining or leaving.
var capturing := false

var _claimed := {}            ## device -> player slot
var _bindings := {}           ## scheme -> action -> Array[int]
var _menu_device := -1        ## last device pressed on the title screen
var _back_held := {}          ## device -> seconds "back" has been held
var _back_left := {}          ## device -> true once a hold made it leave (until release)
var _pad_styles := {}         ## pad index -> StringName
var _pending_joins: Array[int] = []   ## online: devices waiting for the host to give them a player
var _had_focus := false
var _overview_release := false
var _notice: CanvasLayer
var _notice_label: Label
var _notice_text := ""
var _burn_scan := 0.0
var _burn_stage := {}         ## Cooker -> last stage index seen


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	# Taps are forgotten after everyone has read this physics step (Q1).
	process_physics_priority = 100000
	load_bindings()
	_setup_ui_actions()
	Input.joy_connection_changed.connect(_on_joy_connection_changed)
	Events.order_served.connect(_on_order_served)
	Events.customer_left.connect(_on_customer_left)


func _setup_ui_actions() -> void:
	for action in ["pause", "debug_toggle", "overview_toggle", "recipe_book", "zoom_in", "zoom_out", "quick_save"]:
		if not InputMap.has_action(action):
			InputMap.add_action(action)
	var fixed := {"debug_toggle": [KEY_F1], "quick_save": [KEY_F5]}
	for action in fixed:
		InputMap.action_erase_events(action)
		for code in fixed[action]:
			var k := InputEventKey.new()
			k.physical_keycode = code
			InputMap.action_add_event(action, k)
	# The overview has no events of its own: a tap of "back" presses it, so a
	# hold of the same button can mean "leave" without flicking the camera.
	InputMap.action_erase_events("overview_toggle")
	_apply_ui_bindings()
	# Menus: WASD moves the selection too (arrows and gamepads already do).
	for pair in [["ui_up", KEY_W], ["ui_down", KEY_S], ["ui_left", KEY_A], ["ui_right", KEY_D]]:
		var wk := InputEventKey.new()
		wk.physical_keycode = pair[1]
		InputMap.action_add_event(pair[0], wk)


## The shared menu actions follow keyboard A's and the gamepad's bindings.
func _apply_ui_bindings() -> void:
	for action in UI_ACTIONS:
		if not InputMap.has_action(action):
			InputMap.add_action(action)
		InputMap.action_erase_events(action)
		for code in binding_codes(KB_A, action):
			var k := InputEventKey.new()
			k.physical_keycode = code
			InputMap.action_add_event(action, k)
		for code in binding_codes(PAD_BASE, action):
			if code >= 100:
				var jm := InputEventJoypadMotion.new()
				jm.device = -1
				jm.axis = code - 100
				jm.axis_value = 1.0
				InputMap.action_add_event(action, jm)
			else:
				var jb := InputEventJoypadButton.new()
				jb.button_index = code
				jb.device = -1
				InputMap.action_add_event(action, jb)
	for pair in [["zoom_in", MOUSE_BUTTON_WHEEL_UP], ["zoom_out", MOUSE_BUTTON_WHEEL_DOWN]]:
		var mb := InputEventMouseButton.new()
		mb.button_index = pair[1]
		InputMap.action_add_event(pair[0], mb)


# -----------------------------------------------------------------------------
# Bindings and options
# -----------------------------------------------------------------------------

static func scheme_of(device: int) -> String:
	if device == KB_B:
		return "kb_b"
	if device >= PAD_BASE:
		return "pad"
	return "kb_a"


static func scheme_actions(scheme: String) -> Array:
	match scheme:
		"kb_b": return KB_B_ACTIONS
		"pad": return PAD_ACTIONS
	return KB_A_ACTIONS


func load_bindings() -> void:
	_bindings = DEFAULTS.duplicate(true)
	var saved = Settings.get_value("input_bindings")
	if saved is Dictionary:
		for scheme in _bindings:
			var s = saved.get(scheme)
			if not (s is Dictionary):
				continue
			for action in _bindings[scheme]:
				var codes = s.get(action)
				if codes is Array and not codes.is_empty():
					var clean: Array = []
					for c in codes:
						if (c is int or c is float) and int(c) >= 0:
							clean.push_back(int(c))
					if not clean.is_empty():
						_bindings[scheme][action] = clean


func save_bindings() -> void:
	Settings.set_value("input_bindings", _bindings.duplicate(true))
	_apply_ui_bindings()
	bindings_changed.emit()


func binding_codes(device: int, action: String) -> Array:
	var s: Dictionary = _bindings.get(scheme_of(device), {})
	return s.get(action, [])


func scheme_codes(scheme: String, action: String) -> Array:
	return (_bindings.get(scheme, {}) as Dictionary).get(action, [])


## Binds `code` (alone) to an action. Within a scheme a code does one thing:
## whatever had it gives it up (and takes this action's old key if that left
## it with none). Returns {"swapped": action or "", "warning": text or ""}.
func set_binding(scheme: String, action: String, code: int) -> Dictionary:
	var out := {"swapped": "", "warning": ""}
	var s: Dictionary = _bindings.get(scheme, {})
	if not s.has(action):
		return out
	var old: Array = s[action].duplicate()
	for other in s:
		if other == action:
			continue
		var codes: Array = s[other]
		if code in codes:
			codes.erase(code)
			if codes.is_empty():
				var give := -1
				for c in old:
					if c != code:
						give = c
						break
				if give >= 0:
					codes.push_back(give)
			out["swapped"] = other
	s[action] = [code]
	if scheme != "pad":
		var other_scheme := "kb_b" if scheme == "kb_a" else "kb_a"
		for a in _bindings[other_scheme]:
			if code in _bindings[other_scheme][a]:
				out["warning"] = "%s is also %s on the %s keyboard: both players would trigger it." % [code_label(scheme, code), String(ACTION_NAMES.get(a, a)).to_lower(), "right-hand" if other_scheme == "kb_b" else "left-hand"]
	save_bindings()
	return out


## Every place a code is bound in a scheme family ("pad" or both keyboards).
func conflicts(scheme: String, code: int) -> Array:
	var out := []
	var family := ["pad"] if scheme == "pad" else ["kb_a", "kb_b"]
	for sc in family:
		for a in _bindings[sc]:
			if code in _bindings[sc][a]:
				out.push_back([sc, a])
	return out


func reset_bindings(scheme := "") -> void:
	if scheme == "":
		_bindings = DEFAULTS.duplicate(true)
	else:
		_bindings[scheme] = (DEFAULTS[scheme] as Dictionary).duplicate(true)
	save_bindings()


func _setting(key: String, fallback: Variant) -> Variant:
	var v = Settings.get_value(key)
	return fallback if v == null else v


func deadzone() -> float:
	return clampf(float(_setting("input_deadzone", DEFAULT_DEADZONE)), 0.05, 0.6)


func vibration_on() -> bool:
	return bool(_setting("input_vibration", true))


## Toggle mode: one tap starts a long action (chopping, washing) and it keeps
## going until it's done, you tap again or you walk away.
func toggle_hold() -> bool:
	return bool(_setting("input_toggle_hold", false))


func set_option(key: String, value: Variant) -> void:
	Settings.set_value(key, value)
	bindings_changed.emit()


# -----------------------------------------------------------------------------
# Polling
# -----------------------------------------------------------------------------

func _down(device: int, action: String) -> bool:
	var codes := binding_codes(device, action)
	var taps := _taps_phys if Engine.is_in_physics_frame() else _taps_proc
	if device < PAD_BASE:
		for k in codes:
			if Input.is_physical_key_pressed(k) or (not taps.is_empty() and taps.has(k)):
				return true
		return false
	var pad := device - PAD_BASE
	for c in codes:
		if c >= 100:
			if Input.get_joy_axis(pad, c - 100) > 0.5:
				return true
		elif Input.is_joy_button_pressed(pad, c) or (not taps.is_empty() and taps.has(Vector2i(pad, c))):
			return true
	return false


# -----------------------------------------------------------------------------
# Taps shorter than a frame (Q1)
# -----------------------------------------------------------------------------
# Buttons are read as "is it down now?", once per physics step. On a slow
# machine one frame can be longer than a quick tap: the key goes down and up
# between two reads and the press was lost. Every press seen as an event
# counts as down for the next physics step (and the next frame's _process
# readers) even if it was already let go.

## Keys (physical keycode) and pad buttons (Vector2i(pad, button)) pressed
## since the last physics step / the last frame.
var _taps_phys := {}
var _taps_proc := {}


func _note_tap(event: InputEvent) -> void:
	var key: Variant = null
	if event is InputEventKey:
		key = (event as InputEventKey).physical_keycode
	elif event is InputEventJoypadButton:
		key = Vector2i(event.device, (event as InputEventJoypadButton).button_index)
	if key != null:
		_taps_phys[key] = true
		_taps_proc[key] = true


func _physics_process(_delta: float) -> void:
	if not _taps_phys.is_empty():
		_taps_phys.clear()


func _kb_dir(device: int) -> Vector2:
	return Vector2(float(_down(device, "right")) - float(_down(device, "left")),
		float(_down(device, "down")) - float(_down(device, "up")))


func _kb_move(device: int) -> Vector2:
	var v := _kb_dir(device)
	if solo_keyboard:
		v += _kb_dir(KB_B if device == KB_A else KB_A)
	# Diagonals are normalised: the same speed in every direction.
	return Vector2(clampf(v.x, -1, 1), clampf(v.y, -1, 1)).limit_length(1.0)


## Radial deadzone with a response curve: the same in every direction, fine
## control near the centre, full speed before the stick hits the rim.
static func shape_stick(raw: Vector2, dz: float) -> Vector2:
	var m := raw.length()
	if m <= dz:
		return Vector2.ZERO
	var k := clampf((m - dz) / maxf(STICK_OUTER - dz, 0.05), 0.0, 1.0)
	return raw / m * pow(k, STICK_CURVE)


## Returns the current raw state for a device.
func read(device: int) -> Dictionary:
	var mv := Vector2.ZERO
	if device < PAD_BASE:
		mv = _kb_move(device)
	else:
		var pad := device - PAD_BASE
		mv = shape_stick(Vector2(Input.get_joy_axis(pad, JOY_AXIS_LEFT_X), Input.get_joy_axis(pad, JOY_AXIS_LEFT_Y)), deadzone())
		var dp := Vector2(
			float(Input.is_joy_button_pressed(pad, JOY_BUTTON_DPAD_RIGHT)) - float(Input.is_joy_button_pressed(pad, JOY_BUTTON_DPAD_LEFT)),
			float(Input.is_joy_button_pressed(pad, JOY_BUTTON_DPAD_DOWN)) - float(Input.is_joy_button_pressed(pad, JOY_BUTTON_DPAD_UP)))
		if dp != Vector2.ZERO:
			mv = dp.normalized()
	var dash := _down(device, "dash")
	return {
		"move": mv, "grab": _down(device, "grab"), "use": _down(device, "use"),
		"alt": _down(device, "alt"), "dash": dash, "sprint": dash, "back": _down(device, "back"),
	}


# -----------------------------------------------------------------------------
# Devices: player one, joining, leaving
# -----------------------------------------------------------------------------

func claim(device: int, slot: int) -> void:
	_claimed[device] = slot
	if slot == 0:
		p1_device = device
	_update_solo()


func release(device: int) -> void:
	_claimed.erase(device)
	_back_held.erase(device)
	_update_solo()


func release_all() -> void:
	_claimed.clear()
	_back_held.clear()
	_back_left.clear()
	_pending_joins.clear()
	solo_keyboard = true


func _update_solo() -> void:
	solo_keyboard = not (_claimed.has(KB_A) and _claimed.has(KB_B))


func is_claimed(device: int) -> bool:
	return _claimed.has(device)


## The device for a new game's player one: whatever was pressed on the title
## screen, else the device player one had (the next Tour leg), else keyboard A
## unconfirmed (the first device to press a button then takes over).
func take_primary_device() -> int:
	var d := KB_A
	var confirmed := false
	if _menu_device >= 0:
		d = _menu_device
		confirmed = true
	elif p1_device >= 0:
		d = p1_device
		confirmed = p1_confirmed
	_menu_device = -1
	p1_confirmed = confirmed
	return d


## Which scheme a key belongs to (for joining with the right-hand keys).
func _key_device(code: int) -> int:
	for a in _bindings["kb_b"]:
		if code in _bindings["kb_b"][a]:
			return KB_B
	return KB_A


func _device_of(event: InputEvent) -> int:
	if event is InputEventKey:
		return _key_device((event as InputEventKey).physical_keycode)
	if event is InputEventJoypadButton:
		return PAD_BASE + event.device
	if event is InputEventJoypadMotion and absf((event as InputEventJoypadMotion).axis_value) > 0.6:
		var ax: int = (event as InputEventJoypadMotion).axis
		if ax == JOY_AXIS_TRIGGER_LEFT or ax == JOY_AXIS_TRIGGER_RIGHT:
			return PAD_BASE + event.device
	return -1


func _event_code(event: InputEvent) -> int:
	if event is InputEventKey:
		return (event as InputEventKey).physical_keycode
	if event is InputEventJoypadButton:
		return (event as InputEventJoypadButton).button_index
	if event is InputEventJoypadMotion:
		return 100 + (event as InputEventJoypadMotion).axis
	return -1


func _input(event: InputEvent) -> void:
	if capturing or not event.is_pressed() or event.is_echo():
		return
	_note_tap(event)
	var dev := _device_of(event)
	if dev < 0:
		return
	var w := GameWorld.current
	if w == null or not is_instance_valid(w):
		# Title screen: whoever presses last before starting is player one.
		_menu_device = KB_A if dev < PAD_BASE else dev
		return
	var code := _event_code(event)
	if not p1_confirmed and _try_take_over(w, dev):
		return
	if _claimed.has(dev):
		return
	if code in binding_codes(dev, "grab"):
		device_join_requested.emit(dev)


## Player one has a device nobody chose: the first device to press a button
## gets it (no join). Returns true if the press was used up.
func _try_take_over(w: GameWorld, dev: int) -> bool:
	var p1: PlayerCharacter = null
	for p in w.players():
		if p.is_local() and p.device == p1_device and not p.input_override:
			p1 = p
	if p1 == null:
		return false
	if dev == p1_device or (dev < PAD_BASE and p1_device < PAD_BASE):
		p1_confirmed = true
		return false
	if _claimed.has(dev):
		return false
	release(p1_device)
	p1.set_device(dev)
	claim(dev, 0)
	p1_confirmed = true
	_hide_notice()
	Events.notify("%s now plays with %s" % [p1.player_name, device_name(dev).to_lower()], &"info")
	return true


func _process(delta: float) -> void:
	if _overview_release:
		_overview_release = false
		Input.action_release("overview_toggle")
	if _notice and _notice.visible and not get_tree().paused:
		_hide_notice()
	var w := GameWorld.current
	if w == null or not is_instance_valid(w) or get_tree().paused:
		_taps_proc.clear()
		return
	_poll_back(w, delta)
	_scan_burns(w, delta)
	_taps_proc.clear()


## "back": a tap toggles the overview camera; holding it leaves the game (for
## everyone but player one, whose leaving would end the session).
func _poll_back(w: GameWorld, delta: float) -> void:
	for dev in _claimed.keys():
		var p := _player_for(w, dev)
		if p == null or p.input_override or capturing or (w.input_blocked(p)):
			_back_held.erase(dev)
			continue
		var down := _down(dev, "back")
		var t: float = _back_held.get(dev, -1.0)
		if down:
			if t < 0.0:
				t = 0.0
			t += delta
			_back_held[dev] = t
			if t >= LEAVE_HOLD and not _back_left.get(dev, false) and dev != p1_device:
				_back_left[dev] = true
				_back_held.erase(dev)
				device_leave_requested.emit(dev)
				p.leave_game()
		else:
			if t >= 0.0 and t < BACK_TAP and not _back_left.get(dev, false):
				Input.action_press("overview_toggle")
				_overview_release = true
			_back_held.erase(dev)
			_back_left.erase(dev)


## 0..1 progress of a "hold to leave" for the device's player (for the HUD).
func leave_progress(device: int) -> float:
	var t: float = _back_held.get(device, -1.0)
	if t <= BACK_TAP or device == p1_device:
		return 0.0
	return clampf((t - BACK_TAP) / (LEAVE_HOLD - BACK_TAP), 0.0, 1.0)


func _player_for(w: GameWorld, dev: int) -> PlayerCharacter:
	for p in w.players():
		if p.is_local() and p.device == dev:
			return p
	return null


## Online client: ask the host for another player for this device. The host
## side is `Net.request_extra_player()`; the new player is bound to the device
## when it arrives (PlayerCharacter.set_state → assign_remote_device).
func request_online_join(device: int) -> void:
	if device in _pending_joins or _claimed.has(device):
		return
	_pending_joins.push_back(device)
	if Net.request_extra_player(device) == 0:
		_pending_joins.erase(device)


## Online client: the host said no (the game is full) or never answered:
## the device isn't waiting any more and may ask again.
func cancel_online_join(device: int) -> void:
	_pending_joins.erase(device)


## Online client: an extra couch player of ours arrived for `device`.
func claim_online(device: int) -> void:
	_pending_joins.erase(device)
	claim(device, _claimed.size())


func pending_online_joins() -> Array:
	return _pending_joins.duplicate()


## Online client: which local device a newly arrived player of ours uses.
## Our first player gets the device used on the title screen (or `fallback`,
## Net.local_device); later ones the devices that pressed to join.
func assign_remote_device(fallback: int) -> int:
	var d := fallback
	var first := _claimed.is_empty()
	if first:
		if _menu_device >= 0:
			d = take_primary_device()
	elif not _pending_joins.is_empty():
		d = _pending_joins.pop_front()
	claim(d, 0 if first else _claimed.size())
	return d


func device_name(device: int) -> String:
	if device == KB_A:
		return "Keyboard (left hand)"
	if device == KB_B:
		return "Keyboard (right hand)"
	var n := Input.get_joy_name(device - PAD_BASE)
	return "Controller %d" % (device - PAD_BASE + 1) + (" (%s)" % n if n != "" else "")


# -----------------------------------------------------------------------------
# Pausing: lost focus, unplugged controller
# -----------------------------------------------------------------------------

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_IN:
		_had_focus = true
	elif what == NOTIFICATION_APPLICATION_FOCUS_OUT and _had_focus:
		auto_pause("Paused while the game was in the background.")


func _on_joy_connection_changed(pad: int, connected: bool) -> void:
	_pad_styles.erase(pad)
	bindings_changed.emit()
	var dev := PAD_BASE + pad
	var w := GameWorld.current
	if w == null or not is_instance_valid(w) or not _claimed.has(dev):
		return
	var p := _player_for(w, dev)
	var who: String = p.player_name if p else "A player"
	if connected:
		Events.notify("%s's controller is back" % who, &"info")
		return
	if dev == p1_device:
		# Anyone can pick player one up again with any device.
		p1_confirmed = false
		auto_pause("%s's controller was disconnected. Reconnect it, or press a button on another controller or the keyboard to take over." % who)
	else:
		Events.notify("%s's controller was disconnected" % who, &"warning")


## Opens the pause menu (offline only) with a reason on top of it.
func auto_pause(reason: String) -> void:
	var w := GameWorld.current
	if w == null or not is_instance_valid(w) or w.hud == null or Net.is_online():
		return
	if not w.hud.pause_menu.visible:
		w.hud.pause_menu.open()
	_show_notice(reason)


func _show_notice(text: String) -> void:
	_notice_text = text
	if _notice == null:
		_notice = CanvasLayer.new()
		_notice.layer = 90
		_notice.process_mode = Node.PROCESS_MODE_ALWAYS
		add_child(_notice)
		var card := UITheme.panel(Color("fdf0d2"))
		card.set_anchors_preset(Control.PRESET_CENTER_TOP)
		card.position = Vector2(-330, 40)
		card.custom_minimum_size = Vector2(660, 0)
		card.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_notice.add_child(card)
		_notice_label = UITheme.label("", 20, "bold")
		_notice_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_notice_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		card.add_child(_notice_label)
	_notice_label.text = text
	_notice.visible = true


func _hide_notice() -> void:
	if _notice:
		_notice.visible = false
	_notice_text = ""


func notice_text() -> String:
	return _notice_text if _notice and _notice.visible else ""


# -----------------------------------------------------------------------------
# Rumble
# -----------------------------------------------------------------------------

func rumble(device: int, weak: float, strong: float, duration: float) -> void:
	if device < PAD_BASE or not vibration_on():
		return
	Input.start_joy_vibration(device - PAD_BASE, clampf(weak, 0, 1), clampf(strong, 0, 1), duration)
	rumbled.emit(device, weak, strong)


func _rumble_near(pos: Vector3, radius: float, weak: float, strong: float, duration: float) -> void:
	var w := GameWorld.current
	if w == null or not is_instance_valid(w):
		return
	for p in w.players():
		if p.is_local() and p.device >= PAD_BASE and (radius <= 0.0 or p.global_position.distance_to(pos) <= radius):
			rumble(p.device, weak, strong, duration)


func _on_order_served(_recipe: StringName, _q: float, pos: Vector3) -> void:
	_rumble_near(pos, 2.5, 0.35, 0.15, 0.12)


func _on_customer_left(happy: bool, _pos: Vector3) -> void:
	if not happy:
		_rumble_near(Vector3.ZERO, 0.0, 0.2, 0.6, 0.35)


## Food starting to burn: a strong buzz for pad players nearby. Looks only
## at cookers, four times a second, and only when someone has a gamepad.
func _scan_burns(w: GameWorld, delta: float) -> void:
	_burn_scan -= delta
	if _burn_scan > 0.0:
		return
	_burn_scan = 0.25
	var any_pad := false
	for d in _claimed:
		any_pad = any_pad or d >= PAD_BASE
	if not any_pad or not vibration_on() or w.grid == null:
		return
	for f in w.grid.all_fixtures():
		var ck := (f as Fixture).get_component("Cooker") as Cooker
		if ck == null:
			continue
		var k := ck.cooking()
		if k.is_empty():
			_burn_stage.erase(ck)
			continue
		var prof: CookProfile = k["profile"]
		var st := prof.stage_index(Cooker.cook_of(k))
		var last: int = _burn_stage.get(ck, st)
		_burn_stage[ck] = st
		if st != last and st > prof.perfect_stage and prof.stage_quality[st] < 0.5:
			_rumble_near(f.global_position, 6.0, 0.1, 0.55, 0.25)


# -----------------------------------------------------------------------------
# Prompts
# -----------------------------------------------------------------------------

## Pad family from its name: &"xbox" (also the default), &"playstation" or
## &"nintendo".
static func style_from_name(pad_name: String) -> StringName:
	var n := pad_name.to_lower()
	for k in ["playstation", "dualshock", "dualsense", "ps3", "ps4", "ps5", "sony"]:
		if k in n:
			return &"playstation"
	for k in ["nintendo", "switch", "joy-con", "joycon", "pro controller"]:
		if k in n:
			return &"nintendo"
	return &"xbox"


func pad_style(device: int) -> StringName:
	if device < PAD_BASE:
		return &""
	var pad := device - PAD_BASE
	if not _pad_styles.has(pad):
		_pad_styles[pad] = style_from_name(Input.get_joy_name(pad))
	return _pad_styles[pad]


## Text for one binding code. `style` is a pad family (ignored for keys).
func code_label(scheme: String, code: int, style: StringName = &"xbox") -> String:
	if scheme != "pad":
		if KEY_NAMES.has(code):
			return KEY_NAMES[code]
		if code >= KEY_KP_0 and code <= KEY_KP_9:
			return "Num %d" % (code - KEY_KP_0)
		var shown := code
		if DisplayServer.get_name() != "headless" and code < 128:
			# Letters follow the player's layout (Z on a French keyboard).
			var kc := DisplayServer.keyboard_get_keycode_from_physical(code)
			if kc != KEY_NONE:
				shown = kc
		return OS.get_keycode_string(shown)
	if DPAD_NAMES.has(code):
		return DPAD_NAMES[code]
	var labels: Dictionary = PAD_LABELS.get(style if style != &"" else &"xbox", PAD_LABELS[&"xbox"])
	return labels.get(code, "Button %d" % code)


## The prompt for an action on a device: the real current binding (the first
## one if there are several), e.g. "Space", "Enter", "A", "Cross", "B".
func glyph(device: int, action: String) -> String:
	if device < 0:
		device = KB_A
	if action == "move":
		return "WASD" if device == KB_A else ("Arrows" if device == KB_B else "Left stick")
	var codes := binding_codes(device, action)
	if codes.is_empty():
		return "?"
	return code_label(scheme_of(device), codes[0], pad_style(device))


## A drawn prompt (keycap or coloured pad button) for an action on a device.
func glyph_control(device: int, action: String, height := 26.0) -> Control:
	return InputGlyph.make(device, action, height)


## Kept for older callers: the GRAB / USE / ALT prompt text.
func grab_hint(device: int) -> String:
	return glyph(device, "grab")


func use_hint(device: int) -> String:
	return glyph(device, "use")


func alt_hint(device: int) -> String:
	return glyph(device, "alt")


## The HUD's bottom-right line: recipe book, and how to join or leave.
func hud_hint_line(player_count: int, authority: bool) -> String:
	var p1 := p1_device if p1_device >= 0 else KB_A
	var hints := ["%s: recipe book" % glyph(p1, "recipe_book")]
	if player_count < GameConst.MAX_PLAYERS and (authority or Net.has_method("request_extra_player")):
		if is_claimed(KB_A) and not is_claimed(KB_B):
			hints.push_back("%s: 2nd keyboard player" % glyph(KB_B, "grab"))
		elif is_claimed(KB_B) and not is_claimed(KB_A):
			hints.push_back("%s: keyboard player" % glyph(KB_A, "grab"))
		var pad := PAD_BASE
		for jp in Input.get_connected_joypads():
			if not is_claimed(PAD_BASE + jp):
				pad = PAD_BASE + jp
				break
		hints.push_back("Controller %s: join" % glyph(pad, "grab"))
	# (How to leave is on each joined player's own card.)
	return "  ·  ".join(hints)
