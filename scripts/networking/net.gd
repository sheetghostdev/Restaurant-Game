extends Node
## Autoload "Net": multiplayer session management and RPC endpoints.
##
## Model: the host is authoritative for all gameplay. Clients move their own
## player locally (for responsiveness) and send position + button state; the
## server runs every interaction and replicates the results. Offline play uses
## Godot's OfflineMultiplayerPeer, where this peer is the authority, so the
## same code path runs in single player, local co-op and online games.
##
## Safety: a client is only "ready" once its hello (version, protocol, content
## and name) has been accepted. Until then it gets no broadcasts and its
## requests are ignored. Every UI request goes through a registry that checks
## the sender, the phase and the argument types before the handler runs
## (`register_request`; the built-in ones live in NetRequests).

signal hosted
signal joined                       ## client: connection established (hello sent)
signal join_failed(reason: String)  ## client: the session ended before we had a world
signal disconnected(reason: String) ## client: the session ended after we had a world
signal peer_connected(id: int)
signal peer_disconnected(id: int)
signal peer_ready(id: int)          ## host: a peer passed the handshake
signal world_init_received(meta: Dictionary, layout: Dictionary)
signal world_reinit_received(meta: Dictionary, layout: Dictionary)
## Client: the host answered `request_extra_player(device)`. `player` is the
## new PlayerCharacter, or null when the host said no (the game is full).
signal extra_player_ready(tag: int, player: Node)
## Client: the host corrected the position of one of our players.
signal position_corrected(net_id: int)
## The games found by `start_discovery()` changed.
signal games_changed
## The player accepted an invitation (Steam overlay, friends list): join it.
signal invite_accepted(target: Dictionary)
## Hosting: how friends reach this game changed (a Steam lobby is ready).
signal reach_changed
## Client: one of our players pressed a button; `shown` is what the screen
## showed straight away ("" feedback only, "pickup", "putdown", "drop").
signal press_feedback(player: Node, verb: int, shown: String)
## Client: the host acted on a press of our player `net_id`.
signal press_answered(net_id: int, seq: int, verb: int, target_id: int, label: String)

const DEFAULT_PORT := 24680
const MAX_CLIENTS := 5
## Bump whenever an RPC signature or a replicated record changes shape.
const PROTOCOL := 3
const NAME_MAX := 16
const NAME_HARD_MAX := 64           ## longer than this is not a typo: refuse
const CONNECT_TIMEOUT := 12.0       ## client: seconds to get a world after join()
const HELLO_TIMEOUT := 10.0         ## host: seconds a new peer has to say hello
const PEER_TIMEOUT_MS := 10000      ## ENet: drop a peer silent for this long
const KICK_DELAY := 0.5             ## host: seconds between "bye" and disconnect
const LINGER := 0.35                ## host: seconds to flush "bye" before closing
const REQ_RATE := 30.0              ## requests per second per peer...
const REQ_BURST := 60.0             ## ...with this burst allowance
const STRING_MAX := 128             ## longest string argument a request takes
const WARN_EVERY_MS := 5000
## Client: after a press, a change of highlight is still sent for this long.
const WATCH_MS := 220
const PING_EVERY := 1.0

## Movement sanity, applied by the host to clients' reported positions. The
## controls package tunes these when walking, sprinting or dashing change:
## a reported position may move at most `move_speed_limit` m/s on average,
## with up to `move_burst` metres saved up for dashes and network hitches.
## Both come from the player's own constants (and the player_speed stat) plus
## a 25% margin, so a real dash is never rubber-banded but a teleport is.
const MOVE_MARGIN := 1.25
var move_speed_limit: float:
	get: return PlayerCharacter.WALK_SPEED * _speed_stat() * MOVE_MARGIN
## A dash plus half a second of walking, for hitches.
var move_burst: float:
	get: return (PlayerCharacter.DASH_SPEED * PlayerCharacter.DASH_TIME + PlayerCharacter.WALK_SPEED * 0.5) * _speed_stat() * MOVE_MARGIN
## Host: how far a client's own idea of its position may be from what the
## host accepted before the host snaps it back.
var snap_distance := 2.5
## Metres outside the lot a player may stand before being put back.
var bounds_margin := 2.0

var online := false
var player_name := "Chef"
## Input device for this machine's player when joining someone else's game.
var local_device := 0
## Tests only: pretend to be another build in the hello.
var version_override := ""
## Tests only: stop sending our players' positions (the host keeps the last).
var hold_motion := false
## Development and tests: a worse network on purpose (see NetSimPeer).
## Set from `--net-lag=MS --net-jitter=MS --net-loss=PERCENT`, or directly
## before hosting or joining. `sim_measure` wraps the peer even with no lag,
## to count bytes.
var sim_lag := 0.0
var sim_jitter := 0.0
var sim_loss := 0.0
var sim_measure := false
## With `sim_measure`: broadcast kind -> bytes sent to each peer (roughly).
var traffic := {}

var _motion_t := {}            ## net_id -> seconds since the last motion send
var _motion_last := {}         ## net_id -> [last packed position, repeats]
var _last_buttons := {}
var _peer_names := {}          ## host: ready peer -> name
var _peer_extra := {}          ## host: ready peer -> {tag of an extra player: its net_id}
var _pending := {}             ## host: connected, no hello yet: peer -> msec
var _kicking := {}             ## host: peer -> true while being removed
var _budget := {}              ## host: peer -> [tokens, msec]
var _moves := {}               ## host: net_id -> {pos, t, budget, hold}
var _requests := {}            ## action -> {handler, args, extra, host_only, phases}
var _warned := {}              ## key -> [msec, suppressed]
var _req_from := 0             ## sender of the request being handled (0: none)
var _builtin: NetRequests
var _content_hash := ""
var _linger_peer: MultiplayerPeer
var _linger_until := 0
# Client session
var _is_client := false        ## this machine joined someone else's game
var _joining := false
var _join_started := 0
var _join_address := ""
var _got_world := false
var _bye_reason := ""
var _bye_kind := ""            ## "closed", "kicked", "rejected" from the host's goodbye
var _rejoin_offer := false
var _extra_tag := 0
var _extra_device := {}        ## tag -> device asked for
var _extra_waiting := {}       ## tag -> [net_id, msec]
var _awaiting_peer := false    ## joining: the transport hasn't given us a connection yet
var _departed := {}            ## host: player name -> colour slot, for someone coming back
var _join_target := {}
var _info_sent := {}           ## host: what the transport last advertised
var _info_check := 0
## kind -> NetTransport (Steam, LAN, direct). See NetTransports.
var transports := {}
## The back end of the current session (null offline).
var transport: NetTransport
## The last game joined (for "Rejoin").
var last_target := {}
## Why the last host_via / join_target failed, in words for the player.
var host_error := ""
var join_error := ""
var _button_queue := {}        ## host: net_id -> [[bits, claim, seq], ...] not applied yet
var _press_seq := {}           ## host: net_id -> sequence number of the latest press applied
var _rtt := {}                 ## peer -> round trip in ms
var _ping_timer: Timer
## Client: what this screen shows before the host answers a press.
var predict := NetPredict.new()


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected)
	multiplayer.connection_failed.connect(_on_failed)
	multiplayer.server_disconnected.connect(_on_server_gone)
	Events.alert.connect(_on_alert)
	Events.world_closed.connect(func(): _moves.clear())
	_builtin = NetRequests.new()
	_builtin.register_all(self)
	_parse_sim_args()
	predict.net = self
	set_transports(NetTransports.build())
	Events.world_ready.connect(func(w: GameWorld):
		if not w.interaction.acted.is_connected(_on_acted):
			w.interaction.acted.connect(_on_acted))
	_ping_timer = Timer.new()
	_ping_timer.wait_time = PING_EVERY
	_ping_timer.autostart = true
	_ping_timer.timeout.connect(_ping_tick)
	add_child(_ping_timer)


func _parse_sim_args() -> void:
	for a in OS.get_cmdline_user_args():
		for pair in [["--net-lag=", "sim_lag"], ["--net-jitter=", "sim_jitter"], ["--net-loss=", "sim_loss"]]:
			if a.begins_with(pair[0]) and a.substr(String(pair[0]).length()).is_valid_float():
				set(pair[1], maxf(float(a.substr(String(pair[0]).length())), 0.0))
	if "--net-measure" in OS.get_cmdline_user_args():
		sim_measure = true


## The peer actually used: `p` itself, or `p` behind a NetSimPeer when a
## worse network (or byte counting) was asked for.
func _wrap(p: MultiplayerPeer) -> MultiplayerPeer:
	if sim_lag <= 0.0 and sim_jitter <= 0.0 and sim_loss <= 0.0 and not sim_measure:
		return p
	return NetSimPeer.wrap(p, sim_lag, sim_jitter, sim_loss)


## The active NetSimPeer (null when the network isn't simulated).
func sim() -> NetSimPeer:
	return multiplayer.multiplayer_peer as NetSimPeer


## The ENet peer under any wrapper (null on other transports).
func _enet() -> ENetMultiplayerPeer:
	var p := multiplayer.multiplayer_peer
	if p is NetSimPeer:
		p = (p as NetSimPeer).inner
	return p as ENetMultiplayerPeer


func _exit_tree() -> void:
	Replicator.clear_channels()


func is_authority() -> bool:
	return multiplayer.multiplayer_peer == null or multiplayer.is_server()


func is_online() -> bool:
	return online


## True while this machine hosts an online game.
func is_hosting() -> bool:
	return online and not _is_client


func my_id() -> int:
	if multiplayer.multiplayer_peer == null:
		return 1
	return multiplayer.get_unique_id()


## Developer tools (the debug panel and the `debug` request) only exist in
## debug builds or when the game is started with `--dev`.
static func dev_tools_enabled() -> bool:
	return OS.is_debug_build() or "--dev" in OS.get_cmdline_user_args() or "--dev" in OS.get_cmdline_args()


## The port to host on and join: `MISE_PORT` from the environment (the dev
## helper gives every working copy its own), else DEFAULT_PORT.
static func default_port() -> int:
	var env := OS.get_environment("MISE_PORT")
	if env.is_valid_int() and int(env) > 0 and int(env) < 65536:
		return int(env)
	return DEFAULT_PORT


# -----------------------------------------------------------------------------
# Transports: how machines find and reach each other (see NetTransport)
# -----------------------------------------------------------------------------

## The back end for `kind` (&"steam", &"lan", &"direct"), or null.
func transport_of(kind: StringName) -> NetTransport:
	return transports.get(kind)


## The ways to host or join, best first: [{kind, title, available, why}].
func transport_choices() -> Array:
	return NetTransports.choices(transports)


## Tests: replace the back ends (e.g. with a stand-in for Steam).
func set_transports(ts: Dictionary) -> void:
	for t in transports.values():
		(t as NetTransport).stop_discovery()
	transports = ts
	for k in transports:
		_hook_transport(transports[k])


func _hook_transport(t: NetTransport) -> void:
	if not t.client_ready.is_connected(_on_transport_ready):
		t.client_ready.connect(_on_transport_ready)
		t.failed.connect(_on_transport_failed)
		t.games_changed.connect(func(): games_changed.emit())
		t.invite_accepted.connect(func(target: Dictionary): invite_accepted.emit(target))
		t.reach_changed.connect(func(): reach_changed.emit())
	if t is LanTransport:
		(t as LanTransport).info_source = host_info


## What a hosting game tells people looking for one.
func host_info() -> Dictionary:
	var w := GameWorld.current
	var ok := w != null and is_instance_valid(w) and w.location != null
	return {
		"name": w.restaurant_name if ok else "",
		"place": w.location.display_name if ok else "",
		"host": sanitize_name(player_name),
		"players": w.players().size() if ok else 1,
		"max": GameConst.MAX_PLAYERS,
		"version": build_version(),
		"proto": PROTOCOL,
		"open": ok,
	}


## Hosts on the home network (LAN, found by other games there; the address
## works too). Kept for older callers: see `host_via`.
func host(port := -1) -> Error:
	return host_via(&"lan", {"port": port})


## Hosts a game that friends reach through `kind`. `opts`: "port" (LAN,
## direct), "lobby": "friends" / "invite" / "public" (Steam). On failure
## `host_error` says why, in words for the player.
func host_via(kind: StringName, opts := {}) -> Error:
	var tr := transport_of(kind)
	if tr == null or not tr.available():
		host_error = tr.unavailable_reason() if tr else "That way of playing together isn't available."
		return ERR_UNAVAILABLE
	_finish_linger()
	_stop_transport()
	var p := tr.host(opts)
	if p == null:
		host_error = tr.last_error
		return ERR_CANT_CREATE
	# Clients talk to the host only; never pass their packets on to others.
	# (Godot only lets this change while no peer is active.)
	if multiplayer is SceneMultiplayer:
		multiplayer.multiplayer_peer = null
		(multiplayer as SceneMultiplayer).server_relay = false
	multiplayer.multiplayer_peer = _wrap(p)
	online = true
	_reset_session()
	transport = tr
	host_error = ""
	_info_sent = {}
	hosted.emit()
	# Advertise once the restaurant exists (it is opened right after this).
	_after_hosted.call_deferred(tr)
	return OK


func _after_hosted(tr: NetTransport) -> void:
	if transport == tr and is_hosting():
		_info_sent = host_info()
		tr.after_hosted(_info_sent)


## Joins by address ("192.168.1.20", "192.168.1.20:24680"). See `join_target`.
func join(address: String, port := -1) -> Error:
	var t := DirectTransport.parse_address(address, port if port > 0 else default_port())
	if t.is_empty():
		join_error = "\"%s\" doesn't look like an address. It should look like 192.168.1.20 or 192.168.1.20:%d." % [address.left(40), default_port()]
		return ERR_INVALID_PARAMETER
	t["kind"] = "direct"
	t["label"] = String(t["address"])
	return join_target(t)


## Joins a game: a target from `found_games()` (LAN, Steam), an invitation,
## or {"kind": "direct", "address", "port"}. The world arrives with
## `world_init_received`; failure with `join_failed(reason)` (or an Error
## here, with `join_error`).
func join_target(target: Dictionary) -> Error:
	var tr := transport_of(StringName(String(target.get("kind", "direct"))))
	if tr == null or not tr.available():
		join_error = tr.unavailable_reason() if tr else "That way of playing together isn't available."
		return ERR_UNAVAILABLE
	_finish_linger()
	if online:
		leave()
	_reset_session()
	_rejoin_offer = false
	_is_client = true
	_joining = true
	_join_started = Time.get_ticks_msec()
	_join_address = String(target.get("label", target.get("address", "the host")))
	_join_target = target.duplicate()
	transport = tr
	_awaiting_peer = true
	var err := tr.join(target)
	if err != OK:
		_awaiting_peer = false
		_is_client = false
		_joining = false
		transport = null
		join_error = tr.last_error if tr.last_error != "" else "Could not connect to %s." % _join_address
		return err
	return OK


## A transport has the connection for the game we are joining.
func _on_transport_ready(peer: MultiplayerPeer) -> void:
	if not _awaiting_peer:
		peer.close()
		return
	_awaiting_peer = false
	multiplayer.multiplayer_peer = _wrap(peer)
	online = true


func _on_transport_failed(reason: String) -> void:
	if _awaiting_peer:
		_rejoin_offer = not last_target.is_empty() and _join_target == last_target
		_awaiting_peer = false
		_is_client = false
		_joining = false
		_stop_transport()
		join_failed.emit(reason)
	elif is_hosting():
		Events.notify(reason, &"warning")
	elif _is_client and online:
		_end_client(reason)


func _stop_transport() -> void:
	if transport:
		transport.leave()
		transport = null


## True right after a session ended in a way "Rejoin" can fix (the
## connection dropped, or getting back in failed).
func offer_rejoin() -> bool:
	return _rejoin_offer and can_rejoin()


## The last game this machine got into (for "Rejoin"); {} if none.
func can_rejoin() -> bool:
	return not last_target.is_empty()


func rejoin_label() -> String:
	return String(last_target.get("label", ""))


func rejoin() -> Error:
	if last_target.is_empty():
		join_error = "There's no game to go back to."
		return ERR_DOES_NOT_EXIST
	var tr := transport_of(StringName(String(last_target.get("kind", "direct"))))
	return join_target(tr.rejoin_target(last_target) if tr else last_target)


## Look for games to join (home network, Steam friends): `found_games()`,
## signal `games_changed`.
func start_discovery() -> void:
	for t in transports.values():
		(t as NetTransport).start_discovery()


func stop_discovery() -> void:
	for t in transports.values():
		(t as NetTransport).stop_discovery()


func found_games() -> Array:
	return NetTransports.all_games(transports)


## Hosting: how friends get in, in one sentence ("" when not hosting).
func reach_text() -> String:
	return transport.reach_text() if transport and is_hosting() else ""


func hosting_kind() -> StringName:
	return transport.kind if transport and is_hosting() else &""


func can_invite() -> bool:
	return transport != null and is_hosting() and transport.can_invite()


## Steam: opens the overlay's invite dialog for this game.
func invite_friends() -> void:
	if can_invite():
		transport.invite()


## Tests and "Leave": drop the connection at once, as a crash or a cable
## pulled would (no goodbye is sent).
func drop_connection() -> void:
	var p := multiplayer.multiplayer_peer
	if not online or p == null or p is OfflineMultiplayerPeer:
		return
	if _is_client:
		_end_client("Lost the connection to the host.")
	else:
		leave()


## Ends the session. A host tells everyone first ("The host closed the
## game") and keeps the connection alive a moment so the message gets out.
func leave() -> void:
	_awaiting_peer = false
	_stop_transport()
	var p := multiplayer.multiplayer_peer
	if p and online and not (p is OfflineMultiplayerPeer):
		if is_hosting() and not _peer_names.is_empty():
			for id in _peer_names:
				_s_bye.rpc_id(id, "closed", "The host closed the game.")
			_finish_linger()
			_linger_peer = p
			_linger_until = Time.get_ticks_msec() + int(LINGER * 1000.0)
		else:
			p.close()
	elif p:
		p.close()
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	online = false
	_reset_session()


## Host: removes a connected player from the game, telling them why.
func kick(peer: int, reason := "The host removed you from the game.") -> bool:
	if not is_hosting() or not (peer in multiplayer.get_peers()):
		return false
	var pname := peer_name(peer)
	_remove_peer_players(peer)
	_reject(peer, reason, "kicked")
	Events.notify("%s was removed from the game" % (pname if pname != "" else "A player"), &"info")
	return true


## Host: the peers that passed the handshake.
func ready_peers() -> Array:
	return _peer_names.keys()


func peer_name(peer: int) -> String:
	return String(_peer_names.get(peer, ""))


func _reset_session() -> void:
	_last_buttons.clear()
	_motion_t.clear()
	_motion_last.clear()
	_peer_names.clear()
	_peer_extra.clear()
	_pending.clear()
	_kicking.clear()
	_budget.clear()
	_moves.clear()
	_is_client = false
	_joining = false
	_got_world = false
	_bye_reason = ""
	_bye_kind = ""
	_departed.clear()
	_extra_waiting.clear()
	_button_queue.clear()
	_press_seq.clear()
	_rtt.clear()
	predict.clear()


func _finish_linger() -> void:
	if _linger_peer:
		_linger_peer.close()
		_linger_peer = null


func _process(delta: float) -> void:
	_req_from = 0
	var now := Time.get_ticks_msec()
	for t in transports.values():
		(t as NetTransport).poll(delta)
	if _linger_peer:
		_linger_peer.poll()
		if now >= _linger_until:
			_finish_linger()
	if _awaiting_peer and now - _join_started > int(CONNECT_TIMEOUT * 1000.0):
		_on_transport_failed("Couldn't get into %s in time. The host may have closed the game." % _join_address)
		return
	if not online:
		return
	if is_hosting() and transport and now >= _info_check:
		_info_check = now + 1000
		var info := host_info()
		if info != _info_sent:
			_info_sent = info
			transport.update_info(info)
	if _joining and not _got_world and now - _join_started > int(CONNECT_TIMEOUT * 1000.0):
		var connected := multiplayer.multiplayer_peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED
		_end_client("The host didn't answer. They may be on a different version of the game." if connected
			else "Could not reach a game at %s. Check the address and that the host is hosting." % _join_address)
		return
	if is_hosting():
		for id in _pending.keys():
			if now - int(_pending[id]) > int(HELLO_TIMEOUT * 1000.0):
				_pending.erase(id)
				_reject(id, "The host didn't hear from your game in time.")
	elif not _extra_waiting.is_empty():
		_check_extra_waiting(now)


# -----------------------------------------------------------------------------
# Connection events
# -----------------------------------------------------------------------------

func _on_peer_connected(id: int) -> void:
	if multiplayer.is_server():
		_pending[id] = Time.get_ticks_msec()
		_set_peer_timeout(id)
	peer_connected.emit(id)


func _set_peer_timeout(id: int) -> void:
	var ep := _enet()
	if ep == null:
		return
	var pp := ep.get_peer(id)
	if pp:
		pp.set_timeout(32, mini(5000, PEER_TIMEOUT_MS), PEER_TIMEOUT_MS)


func _on_peer_disconnected(id: int) -> void:
	var pname := String(_peer_names.get(id, ""))
	var was_ready := _peer_names.has(id)
	_peer_names.erase(id)
	_peer_extra.erase(id)
	_pending.erase(id)
	_kicking.erase(id)
	_budget.erase(id)
	peer_disconnected.emit(id)
	if is_authority():
		var n := _remove_peer_players(id)
		if was_ready or n > 0:
			Events.notify("%s left" % pname if pname != "" else "A player left", &"info")


## Host: takes every player of `peer` out of the world (dropping what they
## hold). Returns how many there were.
func _remove_peer_players(peer: int) -> int:
	var w := GameWorld.current
	if w == null:
		return 0
	var n := 0
	for p in w.players():
		if p.peer_id == peer:
			_remove_player(w, p)
			n += 1
	return n


func _remove_player(w: GameWorld, p: PlayerCharacter) -> void:
	if p.carried_fixture:
		w.build.drop_carried(p)
	if p.held():
		# Put down where it can be picked up again (fairness rule 5).
		if w.interaction:
			w.interaction.put_down_safely(p)
		if p.held():
			var it: Item = p.take_held()
			it.place_on_floor(p.global_position)
	_moves.erase(p.net_id)
	_button_queue.erase(p.net_id)
	if p.player_name != "":
		_departed[p.player_name] = p.player_index
	w.despawn(p)


func _on_connected() -> void:
	_set_peer_timeout(1)
	joined.emit()
	_c_hello.rpc_id(1, hello_info())


func _on_failed() -> void:
	_end_client("Could not reach a game at %s. Check the address and that the host is hosting." % _join_address)


func _on_server_gone() -> void:
	_end_client(_bye_reason if _bye_reason != "" else "Lost the connection to the host.")


## Client: the session is over, for `reason` (shown to the player).
func _end_client(reason: String) -> void:
	# (The peer may already be inactive here: don't ask it anything.)
	if not online or not _is_client:
		return
	var had_world := _got_world
	# "Rejoin" makes sense after a drop, or when getting back in failed;
	# not after being removed, refused or the host closing the game.
	_rejoin_offer = not last_target.is_empty() and _bye_kind == "" and (had_world or _join_target == last_target)
	_stop_transport()
	var p := multiplayer.multiplayer_peer
	if p:
		p.close()
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	online = false
	_reset_session()
	if had_world:
		disconnected.emit(reason)
	else:
		join_failed.emit(reason)


## Host: tells `id` why it can't stay, then disconnects it shortly after (so
## the message arrives first). Its requests are ignored from now on.
func _reject(id: int, reason: String, kind := "rejected") -> void:
	_pending.erase(id)
	_peer_names.erase(id)
	_peer_extra.erase(id)
	_kicking[id] = true
	_s_bye.rpc_id(id, kind, reason)
	var mp := multiplayer.multiplayer_peer
	get_tree().create_timer(KICK_DELAY).timeout.connect(func():
		if multiplayer.multiplayer_peer == mp and _kicking.has(id) and id in multiplayer.get_peers():
			mp.disconnect_peer(id))


## Server -> client: why the session ends ("closed", "kicked", "rejected").
@rpc("authority", "reliable")
func _s_bye(kind: String, reason: String) -> void:
	_bye_reason = reason
	_bye_kind = kind
	if kind != "closed":
		_end_client.call_deferred(reason)


# -----------------------------------------------------------------------------
# Handshake
# -----------------------------------------------------------------------------

func build_version() -> String:
	if version_override != "":
		return version_override
	return String(ProjectSettings.get_setting("application/config/version", "0"))


## A fingerprint of every content id this game has loaded: two games with
## different items, recipes or places must not play together.
func content_hash() -> String:
	if _content_hash == "":
		var parts := PackedStringArray()
		for dict_name in ["items", "supplies", "recipes", "fixtures", "archetypes", "expansions", "room_types", "staff", "upgrades", "events", "formats", "locations"]:
			var d = Content.get(dict_name)
			if not (d is Dictionary):
				continue
			var ids := PackedStringArray()
			for k in d:
				ids.push_back(String(k))
			ids.sort()
			parts.push_back("%s:%s" % [dict_name, ",".join(ids)])
		_content_hash = "|".join(parts).md5_text()
	return _content_hash


func hello_info() -> Dictionary:
	return {"v": build_version(), "proto": PROTOCOL, "content": content_hash(), "name": sanitize_name(player_name)}


## Player names: printable characters only, single spaces, at most 16.
static func sanitize_name(raw: Variant) -> String:
	if not (raw is String or raw is StringName):
		return ""
	var s := String(raw)
	var out := ""
	var space := false
	for i in s.length():
		var c := s.unicode_at(i)
		if c < 32 or (c >= 127 and c < 160) or c == 0x2028 or c == 0x2029 or (c >= 0x200B and c <= 0x200F) or c == 0xFEFF:
			continue
		if c == 32:
			space = out != ""
			continue
		if space:
			out += " "
			space = false
		out += String.chr(c)
		if out.length() >= NAME_MAX:
			break
	return out.left(NAME_MAX).strip_edges()


## Why a hello can't be accepted, in words for the joining player ("" = ok).
## `mine` is this host's own hello_info(); `players` how many play now.
static func hello_problem(info: Dictionary, mine: Dictionary, players: int) -> String:
	var proto = info.get("proto")
	if not (proto is int) or int(proto) != int(mine["proto"]):
		return "The host's game speaks a different network version (%s, yours %s). Both players need the same version of the game." % [mine["proto"], proto if proto is int else "?"]
	var v = info.get("v")
	if not (v is String) or String(v) != String(mine["v"]):
		return "The host is on version %s, you are on %s. Both players need the same version." % [mine["v"], String(v) if v is String else "?"]
	var c = info.get("content")
	if not (c is String) or String(c) != String(mine["content"]):
		return "Your game's content doesn't match the host's. Make sure both games are fully updated."
	var n = info.get("name")
	if not (n is String) or String(n).length() > NAME_HARD_MAX:
		return "Your player name isn't valid. Pick a shorter name and try again."
	if players >= GameConst.MAX_PLAYERS:
		return "The game is full (%d players)." % GameConst.MAX_PLAYERS
	return ""


@rpc("any_peer", "reliable")
func _c_hello(info: Dictionary) -> void:
	if not multiplayer.is_server():
		return
	var id := multiplayer.get_remote_sender_id()
	if _peer_names.has(id) or _kicking.has(id):
		_warn("hello%d" % id, "Net: ignored a second hello from peer %d" % id)
		return
	var w := GameWorld.current
	var why := hello_problem(info, hello_info(), w.players().size() if w else 0)
	if why == "" and w == null:
		why = "The host isn't ready yet. Try again in a moment."
	if why != "":
		print("Net: refused peer %d: %s" % [id, why])
		_reject(id, why)
		return
	var pname := sanitize_name(info.get("name", ""))
	if pname == "":
		pname = "Chef"
	_pending.erase(id)
	_peer_names[id] = pname
	_peer_extra[id] = {}
	_s_world_init.rpc_id(id, w.client_init_meta(), w.grid.save_layout())
	_builtin.refresh_shared(w)
	w.replicator.send_snapshot(id)
	w.add_remote_player(id, pname, int(_departed.get(pname, -1)))
	peer_ready.emit(id)
	Events.notify("%s joined!" % pname, &"info")


# -----------------------------------------------------------------------------
# More than one player on a joining machine
# -----------------------------------------------------------------------------

## Client: asks the host for one more player on this machine, to be played
## with `device`. Answered by `extra_player_ready(tag, player)`. Returns the
## tag (0 when this machine is the host: use GameWorld.add_local_player).
func request_extra_player(device := -1) -> int:
	if is_authority() or not online:
		return 0
	_extra_tag += 1
	_extra_device[_extra_tag] = device
	_c_extra_player.rpc_id(1, _extra_tag)
	return _extra_tag


## Client: gives one of this machine's extra players back (the host has it
## leave safely: what it holds is put down, never lost).
func release_player(net_id: int) -> void:
	if is_authority():
		var w := GameWorld.current
		var p := w.get_entity(net_id) as PlayerCharacter if w else null
		if p and _peer_count(w, p.peer_id) > 1:
			_forget_extra(p.peer_id, net_id)
			_moves.erase(net_id)
			p.leave_game()
		return
	_c_release_player.rpc_id(1, net_id)


func _forget_extra(peer: int, net_id: int) -> void:
	var tags: Dictionary = _peer_extra.get(peer, {})
	for tag in tags.keys():
		if int(tags[tag]) == net_id:
			tags.erase(tag)


## Client: which device a newly arrived player of ours plays with: the one
## that asked for it (an extra couch player), else this machine's first
## player's (the device used on the title screen, a gamepad included).
func device_for_new_player(net_id: int) -> int:
	for tag in _extra_waiting:
		if int(_extra_waiting[tag][0]) == net_id:
			var dev := int(_extra_device.get(tag, -1))
			if dev >= 0:
				Inputs.claim_online(dev)
				return dev
	var d := Inputs.assign_remote_device(local_device)
	if Inputs.p1_device == d:
		local_device = d   # the next restaurant of a tour keeps it
	return d


func _peer_count(w: GameWorld, peer: int) -> int:
	var n := 0
	for p in w.players():
		if p.peer_id == peer:
			n += 1
	return n


@rpc("any_peer", "reliable")
func _c_extra_player(tag: int) -> void:
	if not multiplayer.is_server():
		return
	var id := multiplayer.get_remote_sender_id()
	var w := GameWorld.current
	if not _peer_names.has(id) or w == null:
		return
	var p: PlayerCharacter = null
	if w.players().size() < GameConst.MAX_PLAYERS and not (_peer_extra[id] as Dictionary).has(tag):
		p = w.add_remote_player(id, "")
	if p == null:
		notify_peer(id, "The game is full (%d players)." % GameConst.MAX_PLAYERS, &"error")
		_s_extra_player.rpc_id(id, tag, 0)
		return
	(_peer_extra[id] as Dictionary)[tag] = p.net_id
	_s_extra_player.rpc_id(id, tag, p.net_id)
	Events.notify("%s joined!" % p.player_name, &"info")


@rpc("any_peer", "reliable")
func _c_release_player(net_id: int) -> void:
	if not multiplayer.is_server():
		return
	var id := multiplayer.get_remote_sender_id()
	var w := GameWorld.current
	var p := _owned_player(net_id)
	if w == null or p == null or _peer_count(w, id) <= 1:
		return
	_forget_extra(id, net_id)
	_moves.erase(net_id)
	_button_queue.erase(net_id)
	p.leave_game()


@rpc("authority", "reliable")
func _s_extra_player(tag: int, net_id: int) -> void:
	if net_id == 0:
		# Refused (the game is full): the device is free to ask again later.
		Inputs.cancel_online_join(int(_extra_device.get(tag, -1)))
		_extra_device.erase(tag)
		extra_player_ready.emit(tag, null)
		return
	# The spawn itself arrives with the next replication flush.
	_extra_waiting[tag] = [net_id, Time.get_ticks_msec()]
	_check_extra_waiting(Time.get_ticks_msec())


func _check_extra_waiting(now: int) -> void:
	var w := GameWorld.current
	for tag in _extra_waiting.keys():
		var e: Array = _extra_waiting[tag]
		var p := w.get_entity(int(e[0])) as PlayerCharacter if w else null
		if p:
			_extra_waiting.erase(tag)
			var dev := int(_extra_device.get(tag, -1))
			if dev >= 0:
				p.device = dev
			extra_player_ready.emit(tag, p)
		elif now - int(e[1]) > 5000:
			_extra_waiting.erase(tag)
			Inputs.cancel_online_join(int(_extra_device.get(tag, -1)))
			extra_player_ready.emit(tag, null)


# -----------------------------------------------------------------------------
# Client -> server: movement and buttons
# -----------------------------------------------------------------------------

## Called every physics frame for local players on a client: 30 times a
## second, 12 bytes (NetCodec.pack_player), and nothing while standing still
## (after a couple of repeats, in case one is lost).
func send_player_state(p: Node) -> void:
	if hold_motion:
		return
	var t: float = _motion_t.get(p.net_id, 1.0) + get_physics_process_delta_time()
	if t >= 1.0 / 30.0:
		t = 0.0
		var b := NetCodec.pack_player(NetCodec.now_ms(), p.global_position, p.rotation.y, p.input_move)
		var key := b.slice(4)
		var last: Array = _motion_last.get(p.net_id, [])
		if last.is_empty() or last[0] != key:
			_motion_last[p.net_id] = [key, 0]
			_c_motion.rpc_id(1, p.net_id, b)
		elif int(last[1]) < 2:
			last[1] = int(last[1]) + 1
			_c_motion.rpc_id(1, p.net_id, b)
	_motion_t[p.net_id] = t


## Called every physics frame for local players on a client, before this
## frame's press edges are used up. Sends the buttons when they change, with
## what the player has highlighted (`claim`: the net_id, -1 for nothing, 0
## for something without one). While a button is held, or just after a
## press, a change of highlight is sent too: a press made a moment before
## its target comes into reach (fairness rule 2) then lands on it.
## Each press also gets immediate feedback here (NetPredict).
func send_buttons(p: Node) -> void:
	var w := GameWorld.current
	var pc := p as PlayerCharacter
	if w == null or pc == null:
		return
	var now := Time.get_ticks_msec()
	var bits := NetCodec.button_bits(pc.in_grab, pc.in_use, pc.in_alt, pc.in_sprint)
	var st: Dictionary = _last_buttons.get(pc.net_id, {})
	if st.is_empty():
		st = {"bits": 0, "claim": 0, "seq": 0, "watch": 0}
		_last_buttons[pc.net_id] = st
	var claim := _claim_of(w, pc)
	var edge: bool = pc.grab_pressed or pc.use_pressed or pc.alt_pressed
	if edge:
		st["seq"] = int(st["seq"]) + 1
		st["watch"] = now + WATCH_MS
	var watching: bool = (bits & 7) != 0 or now < int(st["watch"])
	if edge or bits != int(st["bits"]) or (watching and claim != int(st["claim"])):
		st["bits"] = bits
		st["claim"] = claim
		_c_buttons.rpc_id(1, pc.net_id, bits, claim, int(st["seq"]))
	if edge:
		var verb := GameConst.Verb.GRAB if pc.grab_pressed else (GameConst.Verb.USE if pc.use_pressed else InteractionSystem.VERB_ALT)
		var shown := predict.on_press(w, pc, verb, int(st["seq"]), rtt_ms())
		press_feedback.emit(pc, verb, shown)


## What a local player has highlighted right now, as sent with a press.
func _claim_of(w: GameWorld, p: PlayerCharacter) -> int:
	var t := w.interaction.target_of(p)
	if t == null:
		return -1
	var id = t.get("net_id")
	return int(id) if id != null and int(id) > 0 else 0


func _owned_player(net_id: int) -> PlayerCharacter:
	var w := GameWorld.current
	if w == null:
		return null
	var sender := multiplayer.get_remote_sender_id()
	if not _peer_names.has(sender):
		return null
	var p := w.get_entity(net_id) as PlayerCharacter
	if p == null or p.peer_id != sender:
		return null
	return p


@rpc("any_peer", "unreliable_ordered")
func _c_motion(net_id: int, data: PackedByteArray) -> void:
	var p := _owned_player(net_id)
	if p == null:
		return
	var m := NetCodec.unpack_player(data)
	if m.is_empty():
		_warn("badmove%d" % p.peer_id, "Net: dropped a malformed position from peer %d" % p.peer_id)
		return
	p.push_net_motion(int(m["t"]), vet_motion(p, m["pos"]), m["yaw"])
	p.input_move = m["move"]


func _speed_stat() -> float:
	var w := GameWorld.current
	return maxf(w.stats.mul(&"player_speed"), 1.0) if w and w.stats else 1.0


## Host: how far a client's player may really have moved. Movement is paid
## from a budget that refills at `move_speed_limit` and holds `move_burst`;
## anything beyond is clamped, positions outside the lot are put back, and
## when the client's own idea is clearly off it is snapped to the host's.
func vet_motion(p: PlayerCharacter, want: Vector3) -> Vector3:
	var now := Time.get_ticks_msec()
	var m: Dictionary = _moves.get(p.net_id, {})
	if m.is_empty():
		m = {"pos": p.global_position, "t": now, "budget": move_burst, "hold": 0}
		_moves[p.net_id] = m
	var dt := float(now - int(m["t"])) / 1000.0
	m["t"] = now
	var budget := minf(float(m["budget"]) + dt * move_speed_limit, move_burst)
	var from: Vector3 = m["pos"]
	var step := want - from
	var d := step.length()
	var ok := want
	if d > budget:
		ok = from + step * (budget / d)
		budget = 0.0
	else:
		budget -= d
	var w := GameWorld.current
	if w and w.grid:
		var r := Rect2(Vector2(w.grid.lot.position), Vector2(w.grid.lot.size)).grow(bounds_margin)
		ok = Vector3(clampf(ok.x, r.position.x, r.end.x), 0.0, clampf(ok.z, r.position.y, r.end.y))
	m["pos"] = ok
	m["budget"] = budget
	if online and now >= int(m["hold"]) and want.distance_to(ok) > snap_distance:
		# Give the client a moment to apply it before judging again.
		m["hold"] = now + 400
		_s_snap.rpc_id(p.peer_id, p.net_id, ok.x, ok.z)
	return ok


@rpc("authority", "reliable")
func _s_snap(net_id: int, x: float, z: float) -> void:
	var w := GameWorld.current
	var p := w.get_entity(net_id) as PlayerCharacter if w else null
	if p and p.is_local():
		p.global_position = Vector3(x, 0.0, z)
		p.velocity = Vector3.ZERO
		position_corrected.emit(net_id)


## Buttons from a client, applied one message per physics frame in the order
## they were sent (as the client's own frames were), so a press and a quick
## change of highlight right after it never merge into one.
@rpc("any_peer", "reliable")
func _c_buttons(net_id: int, bits: int, claim: int, seq: int) -> void:
	var p := _owned_player(net_id)
	if p == null:
		return
	var q: Array = _button_queue.get(net_id, [])
	if q.size() >= 32:
		q.pop_front()   # a flood: keep the newest
	q.push_back([bits, claim, seq])
	_button_queue[net_id] = q


func _apply_buttons() -> void:
	var w := GameWorld.current
	for net_id in _button_queue.keys():
		var q: Array = _button_queue[net_id]
		var p := w.get_entity(net_id) as PlayerCharacter if w else null
		if p == null or q.is_empty():
			_button_queue.erase(net_id)
			continue
		var m: Array = q.pop_front()
		var bits := int(m[0])
		p.press_target_id = int(m[1])
		_press_seq[net_id] = int(m[2])
		p.set_input(p.input_move, bits & 1 != 0, bits & 2 != 0, bits & 4 != 0, bits & 8 != 0)
		if q.is_empty():
			_button_queue.erase(net_id)


func _physics_process(_delta: float) -> void:
	if not online:
		return
	if is_hosting():
		if not _button_queue.is_empty():
			_apply_buttons()
	elif _is_client:
		predict.tick()


## Host: the interaction system acted for a player. A client's own player
## hears back at once (after the state it changed), so its screen can settle
## what it showed when the button was pressed.
func _on_acted(player: Node, target: Node, verb: int, label: String) -> void:
	if not is_hosting():
		return
	var p := player as PlayerCharacter
	if p == null or p.peer_id == 1 or not _peer_names.has(p.peer_id):
		return
	var w := GameWorld.current
	if w and w.replicator:
		w.replicator.flush_now()
	var tid = target.get("net_id") if target and is_instance_valid(target) else 0
	_s_acted.rpc_id(p.peer_id, p.net_id, int(_press_seq.get(p.net_id, 0)), verb, int(tid) if tid != null else 0, label.left(STRING_MAX))


@rpc("authority", "reliable")
func _s_acted(net_id: int, seq: int, verb: int, target_id: int, label: String) -> void:
	predict.answered(net_id, seq)
	press_answered.emit(net_id, seq, verb, target_id, label)


# Round trip time ------------------------------------------------------------

func _ping_tick() -> void:
	if not online or multiplayer.multiplayer_peer == null:
		return
	if is_hosting():
		for id in _peer_names:
			_ping.rpc_id(id, Time.get_ticks_msec())
	elif _got_world:
		_ping.rpc_id(1, Time.get_ticks_msec())


@rpc("any_peer", "reliable")
func _ping(t: int) -> void:
	var from := multiplayer.get_remote_sender_id()
	if is_hosting() and not _peer_names.has(from):
		return
	_pong.rpc_id(from, t)


@rpc("any_peer", "reliable")
func _pong(t: int) -> void:
	var from := multiplayer.get_remote_sender_id()
	var ms := float(Time.get_ticks_msec() - t)
	if ms < 0.0 or ms > 30000.0:
		return
	var old: float = _rtt.get(from, -1.0)
	_rtt[from] = ms if old < 0.0 else lerpf(old, ms, 0.3)


## Round trip to `peer` in milliseconds (to the host by default; 0 = unknown).
func rtt_ms(peer := 1) -> float:
	return maxf(float(_rtt.get(peer, 0.0)), 0.0)


# -----------------------------------------------------------------------------
# Requests (UI actions): registry and validation
# -----------------------------------------------------------------------------

## Registers a UI action. `handler(args: Array, from_peer: int)` runs on the
## host only, after these checks (`opts`):
##   "args":      Array of TYPE_* the arguments must match, in order (exact
##                arity; ints are accepted for TYPE_FLOAT, StringNames for
##                TYPE_STRING; strings longer than STRING_MAX are refused)
##   "extra":     how many further plain values (numbers, strings, bools) may follow
##   "host_only": only the hosting player may send it
##   "phases":    the GameConst.Phase values it is allowed in
## Clamp every number in the handler. Registering again replaces the action.
func register_request(action: String, handler: Callable, opts := {}) -> void:
	_requests[action] = {
		"handler": handler,
		"args": opts.get("args", []),
		"extra": int(opts.get("extra", 0)),
		"host_only": bool(opts.get("host_only", false)),
		"phases": opts.get("phases", []),
	}


func has_request(action: String) -> bool:
	return _requests.has(action)


## UI actions (catalog purchases, supply orders, results continue...).
func request(action: String, args: Array = []) -> void:
	if is_authority():
		_dispatch(action, args, my_id())
	else:
		_c_request.rpc_id(1, action, args)


@rpc("any_peer", "reliable")
func _c_request(action: String, args: Array) -> void:
	if not multiplayer.is_server():
		return
	var from := multiplayer.get_remote_sender_id()
	if not _peer_names.has(from):
		_warn("early%d" % from, "Net: ignored a request from peer %d before its hello" % from)
		return
	if not _take_budget(from):
		_warn("flood%d" % from, "Net: peer %d is sending too many requests" % from)
		return
	_dispatch(action, args, from)


func _take_budget(peer: int) -> bool:
	var now := Time.get_ticks_msec()
	var b: Array = _budget.get(peer, [REQ_BURST, now])
	var tokens := minf(float(b[0]) + float(now - int(b[1])) / 1000.0 * REQ_RATE, REQ_BURST)
	if tokens < 1.0:
		_budget[peer] = [tokens, now]
		return false
	_budget[peer] = [tokens - 1.0, now]
	return true


## Checks and runs a request. Returns true if the handler ran.
func _dispatch(action: String, args: Array, from: int) -> bool:
	var r: Dictionary = _requests.get(action, {})
	if r.is_empty():
		_warn("unknown%d" % from, "Net: unknown request '%s' from peer %d" % [action.left(32), from])
		return false
	if r["host_only"] and from != 1:
		_warn("host_only%d" % from, "Net: '%s' from peer %d is for the host only" % [action, from])
		notify_peer(from, "Only the host can do that.", &"error")
		return false
	var phases: Array = r["phases"]
	if not phases.is_empty():
		var w := GameWorld.current
		if w == null or w.day == null or not (w.day.phase in phases):
			_warn("phase%d" % from, "Net: '%s' from peer %d isn't allowed right now" % [action, from])
			return false
	var conv = check_args(args, r["args"], r["extra"])
	if conv == null:
		_warn("args%d" % from, "Net: bad arguments for '%s' from peer %d" % [action, from])
		return false
	var h: Callable = r["handler"]
	if not h.is_valid():
		_warn("dead" + action, "Net: the handler for '%s' is gone" % action)
		return false
	_req_from = from
	h.call(conv, from)
	_req_from = 0
	return true


## Validates request arguments against a type list; returns them converted
## (StringName -> String, int -> float where a float is wanted), or null.
static func check_args(args: Variant, spec: Array, extra := 0) -> Variant:
	if not (args is Array):
		return null
	var a: Array = args
	if a.size() < spec.size() or a.size() > spec.size() + extra:
		return null
	var out := []
	for i in a.size():
		var v = a[i]
		var want: int = int(spec[i]) if i < spec.size() else -1
		var t := typeof(v)
		if want == -1:
			# An extra value: anything plain.
			if t == TYPE_FLOAT and not is_finite(v):
				return null
			if t == TYPE_STRING_NAME:
				v = String(v)
				t = TYPE_STRING
			if t == TYPE_STRING and String(v).length() > STRING_MAX:
				return null
			if not (t in [TYPE_INT, TYPE_FLOAT, TYPE_STRING, TYPE_BOOL]):
				return null
			out.push_back(v)
			continue
		match want:
			TYPE_INT:
				if t != TYPE_INT:
					return null
			TYPE_FLOAT:
				if t == TYPE_INT:
					v = float(v)
				elif t != TYPE_FLOAT or not is_finite(v):
					return null
			TYPE_STRING:
				if t == TYPE_STRING_NAME:
					v = String(v)
				elif t != TYPE_STRING:
					return null
				if String(v).length() > STRING_MAX:
					return null
			TYPE_BOOL:
				if t != TYPE_BOOL:
					return null
			_:
				if t != want:
					return null
		out.push_back(v)
	return out


## The peer whose request is being handled right now (0 outside requests).
func request_sender() -> int:
	return _req_from


## A toast for one peer only (errors caused by that player's own action).
func notify_peer(peer: int, text: String, kind: StringName = &"error", color := Color(0, 0, 0, 0)) -> void:
	if peer == my_id() or peer <= 0:
		Events.toast.emit(text, kind, color)
	elif is_hosting() and _peer_names.has(peer):
		_s_toast.rpc_id(peer, text, String(kind), color)


## Called by Events.notify: an error raised while handling one player's
## request goes to that player only. True when it has been delivered.
func route_toast(text: String, kind: StringName, color: Color) -> bool:
	if _req_from == 0 or kind != &"error":
		return false
	notify_peer(_req_from, text, kind, color)
	return true


## One warning per key every few seconds, never a flood of them.
func _warn(key: String, msg: String) -> void:
	var now := Time.get_ticks_msec()
	var e: Array = _warned.get(key, [-WARN_EVERY_MS, 0])
	if now - int(e[0]) < WARN_EVERY_MS:
		e[1] = int(e[1]) + 1
		_warned[key] = e
		return
	push_warning(msg + (" (and %d more like it)" % int(e[1]) if int(e[1]) > 0 else ""))
	_warned[key] = [now, 0]


# -----------------------------------------------------------------------------
# Server -> clients
# -----------------------------------------------------------------------------

## Sends an RPC of this node to every peer that passed the handshake.
func send_all(method: StringName, args: Array) -> void:
	if not is_hosting():
		return
	if sim_measure:
		# Development: roughly what each kind of broadcast costs (bytes per peer).
		var k := String(method) + (":" + String(args[0]) if method in [&"_s_shared", &"_s_shared_delta"] else "")
		traffic[k] = int(traffic.get(k, 0)) + var_to_bytes(args).size()
	for id in _peer_names:
		callv(&"rpc_id", [id, method] + args)


## Opens the catalog on the screen of whoever `actor` is (optionally on a
## given tab, e.g. "menu" from the menu board).
func open_catalog_for(actor: Node, tab := "") -> void:
	if not (actor is PlayerCharacter):
		return
	var p := actor as PlayerCharacter
	if p.is_local():
		Events.catalog_requested.emit(p, tab)
	elif online:
		_s_open_catalog.rpc_id(p.peer_id, p.net_id, tab)


@rpc("authority", "reliable")
func _s_open_catalog(net_id: int, tab: String) -> void:
	var w := GameWorld.current
	if w:
		var p := w.get_entity(net_id)
		if p:
			Events.catalog_requested.emit(p, tab)


@rpc("authority", "reliable")
func _s_world_init(meta: Dictionary, layout: Dictionary) -> void:
	_got_world = true
	_joining = false
	if not _join_target.is_empty():
		last_target = _join_target.duplicate()
	world_init_received.emit(meta, layout)


## Host: the restaurant was replaced (the next Franchise Tour leg). Everyone
## connected gets the new one and their players back.
func reinit_peers() -> void:
	var w := GameWorld.current
	if w == null or not multiplayer.is_server():
		return
	_moves.clear()
	_builtin.refresh_shared(w)
	for id in _peer_names:
		_s_world_reinit.rpc_id(id, w.client_init_meta(), w.grid.save_layout())
		w.replicator.send_snapshot(id)
		w.add_remote_player(id, _peer_names[id])
		var tags: Dictionary = _peer_extra.get(id, {})
		for tag in tags.keys():
			var p := w.add_remote_player(id, "")
			if p:
				tags[tag] = p.net_id
			else:
				tags.erase(tag)
			_s_extra_player.rpc_id(id, int(tag), p.net_id if p else 0)


@rpc("authority", "reliable")
func _s_world_reinit(meta: Dictionary, layout: Dictionary) -> void:
	world_reinit_received.emit(meta, layout)


func relay_fx(method: StringName, args: Array) -> void:
	send_all(&"_s_fx", [String(method), args])


@rpc("authority", "unreliable")
func _s_fx(method: String, args: Array) -> void:
	var w := GameWorld.current
	if w and w.fx and w.fx.has_method(method):
		var a := args.duplicate()
		a.push_back(true)
		w.fx.callv(method, a)


func relay_sfx(name: StringName, pos: Vector3, vol: float, pitch: float) -> void:
	send_all(&"_s_sfx", [String(name), pos, vol, pitch])


@rpc("authority", "unreliable")
func _s_sfx(name: String, pos: Vector3, vol: float, pitch: float) -> void:
	if predict.take_echo(StringName(name), pos):
		return   # already played when our own press was shown
	Audio.play_at(StringName(name), pos, vol, pitch, true)


@rpc("authority", "reliable")
func _s_toast(text: String, kind: String, color: Color) -> void:
	Events.toast.emit(text, StringName(kind), color)


func relay_toast(text: String, kind: StringName, color: Color) -> void:
	if online and is_authority():
		send_all(&"_s_toast", [text, String(kind), color])


## Host: alerts (low stock...) are raised by host-only code; keep the set
## that is showing in a shared channel so every screen (and late joiners)
## shows the same ones.
func _on_alert(id: StringName, text: String, active: bool) -> void:
	if not (online and is_authority()):
		return
	var w := GameWorld.current
	if w == null or w.replicator == null:
		return
	var cur: Dictionary = (w.replicator.shared.get(&"alerts", {}) as Dictionary).duplicate()
	var k := String(id)
	if active:
		if cur.get(k) == text:
			return
		cur[k] = text
	else:
		if not cur.has(k):
			return
		cur.erase(k)
	w.replicator.publish(&"alerts", cur)


# Replication channels (called by Replicator) -------------------------------------

@rpc("authority", "reliable")
func _s_spawn(records: Array) -> void:
	var w := GameWorld.current
	if w:
		w.replicator.apply_spawns(records)


@rpc("authority", "reliable")
func _s_despawn(ids: Array) -> void:
	var w := GameWorld.current
	if w:
		w.replicator.apply_despawns(ids)


@rpc("authority", "reliable")
func _s_state(batch: Array) -> void:
	var w := GameWorld.current
	if w:
		w.replicator.apply_states(batch)


@rpc("authority", "unreliable_ordered")
func _s_motion(batch: PackedByteArray) -> void:
	var w := GameWorld.current
	if w:
		w.replicator.apply_motion_packed(batch)


@rpc("authority", "reliable")
func _s_shared(key: String, data: Dictionary) -> void:
	var w := GameWorld.current
	if w:
		w.replicator.apply_shared(StringName(key), data)


## Only the keys of a shared channel that changed since the last send.
@rpc("authority", "reliable")
func _s_shared_delta(key: String, changed: Dictionary, removed: Array) -> void:
	var w := GameWorld.current
	if w:
		w.replicator.apply_shared_delta(StringName(key), changed, removed)
