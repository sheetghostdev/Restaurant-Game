class_name SteamTransport
extends NetTransport
## Online play through Steam: lobbies, invitations through the Steam overlay,
## joining a friend from the friends list or from an invite, and launching
## with `+connect_lobby <id>`. The connection itself is Steam's own
## (relayed, no addresses, no port forwarding).
##
## Written against GodotSteam (the `Steam` singleton) and its MultiplayerPeer
## extension (the `SteamMultiplayerPeer` class). Neither is named in typed
## code: the game must run without them. The back end switches itself on
## only when the singleton exists and Steam starts (`steamInitEx`, or
## `steamInit` on older builds). Every GodotSteam function and signal used
## here is listed in docs/STEAM_SETUP.md, so they can be checked against
## the GodotSteam version shipped.
##
## Tests pass a stand-in for the singleton (`steam`) and for the peer
## (`make_peer`).

## Lobby kinds (Steamworks ELobbyType).
const LOBBY_PRIVATE := 0          ## invite only
const LOBBY_FRIENDS := 1
const LOBBY_PUBLIC := 2
const FRIEND_FLAG_IMMEDIATE := 4  ## Steamworks EFriendFlags: regular friends
const RESULT_OK := 1              ## Steamworks EResult k_EResultOK
const ENTER_OK := 1               ## EChatRoomEnterResponse: success
const GAME_TAG := "mise_en_chaos"
const LIST_EVERY := 5.0
const VIRTUAL_PORT := 0

## The GodotSteam singleton (or a test stand-in); null when absent.
var steam: Object
## () -> Object: a new SteamMultiplayerPeer (tests replace it).
var make_peer: Callable
var app_id := 0
var my_id := 0
var my_name := ""
var lobby_id := 0
var lobby_type := LOBBY_FRIENDS
var embedded_callbacks := false

var _ok := false
var _why := ""
var _pending_join := 0            ## lobby we asked to enter
var _pending_label := ""
var _creating := false
var _info := {}
var _friends := {}                ## lobby id -> entry (friends' games)
var _public := {}                 ## lobby id -> entry (public lobbies)
var _list_t := 0.0
var discovering := false


func _init(steam_override: Object = null, peer_factory := Callable()) -> void:
	kind = &"steam"
	make_peer = peer_factory if peer_factory.is_valid() else _new_steam_peer
	steam = steam_override
	if steam == null and Engine.has_singleton("Steam"):
		steam = Engine.get_singleton("Steam")
	_start()


func title() -> String:
	return "Steam"


func available() -> bool:
	return _ok


func unavailable_reason() -> String:
	return "" if _ok else _why


## Starts Steam (once) and listens to its callbacks.
func _start() -> void:
	if steam == null:
		_why = "Steam isn't running, so friends can join over your home network instead."
		return
	if not ClassDB.class_exists("SteamMultiplayerPeer") and not make_peer_is_custom():
		_why = "This copy of the game can't use Steam's connections, so friends can join over your home network instead."
		return
	var ok := false
	if steam.has_method("steamInitEx"):
		var r = steam.call("steamInitEx")
		# 0 is STEAM_API_INIT_RESULT_OK.
		ok = r is Dictionary and int((r as Dictionary).get("status", -1)) == 0
		if not ok and r is Dictionary:
			print("Steam: steamInitEx said %s" % [r])
	elif steam.has_method("steamInit"):
		var r2 = steam.call("steamInit")
		ok = (r2 is bool and r2) or (r2 is Dictionary and int((r2 as Dictionary).get("status", 0)) == 1)
	if ok and steam.has_method("isSteamRunning"):
		ok = bool(steam.call("isSteamRunning"))
	if not ok:
		_why = "Steam isn't running, so friends can join over your home network instead."
		return
	_ok = true
	app_id = int(steam.call("getAppID")) if steam.has_method("getAppID") else 0
	my_id = int(steam.call("getSteamID")) if steam.has_method("getSteamID") else 0
	my_name = String(steam.call("getPersonaName")) if steam.has_method("getPersonaName") else ""
	for pair in [["lobby_created", _on_lobby_created], ["lobby_joined", _on_lobby_joined],
			["join_requested", _on_join_requested], ["lobby_data_update", _on_lobby_data],
			["lobby_match_list", _on_lobby_list], ["join_game_requested", _on_rich_join]]:
		if steam.has_signal(pair[0]) and not steam.is_connected(pair[0], pair[1]):
			steam.connect(pair[0], pair[1])


func make_peer_is_custom() -> bool:
	return make_peer.is_valid() and make_peer.get_method() != &"_new_steam_peer"


func _new_steam_peer() -> Object:
	if not ClassDB.class_exists("SteamMultiplayerPeer"):
		return null
	return ClassDB.instantiate("SteamMultiplayerPeer")


func poll(delta: float) -> void:
	if not _ok:
		return
	if not embedded_callbacks and steam.has_method("run_callbacks"):
		steam.call("run_callbacks")
	if discovering:
		_list_t -= delta
		if _list_t <= 0.0:
			_list_t = LIST_EVERY
			refresh_games()


# -----------------------------------------------------------------------------
# Hosting
# -----------------------------------------------------------------------------

## opts: "lobby": "friends" (default), "invite" or "public".
func host(opts: Dictionary) -> MultiplayerPeer:
	if not _ok:
		last_error = _why
		return null
	match String(opts.get("lobby", "friends")):
		"invite": lobby_type = LOBBY_PRIVATE
		"public": lobby_type = LOBBY_PUBLIC
		_: lobby_type = LOBBY_FRIENDS
	var p = make_peer.call()
	if p == null:
		last_error = "Steam's connections aren't available in this copy of the game."
		return null
	var err = p.call("create_host", VIRTUAL_PORT)
	if not (err is int) or int(err) != OK:
		last_error = "Steam wouldn't start hosting (error %s). Try again, or host over your home network." % [err]
		return null
	hosting = true
	return p as MultiplayerPeer


func after_hosted(info: Dictionary) -> void:
	_info = info.duplicate()
	if lobby_id != 0 or _creating:
		return
	_creating = true
	steam.call("createLobby", lobby_type, Net.MAX_CLIENTS + 1)


func _on_lobby_created(result: int, new_lobby: int) -> void:
	_creating = false
	if not hosting:
		# We stopped hosting before Steam answered.
		if result == RESULT_OK and new_lobby != 0:
			steam.call("leaveLobby", new_lobby)
		return
	if result != RESULT_OK or new_lobby == 0:
		failed.emit("Steam couldn't make a lobby (error %d), so friends can't see this game on Steam. They can still join over your home network." % result)
		return
	lobby_id = new_lobby
	steam.call("setLobbyJoinable", lobby_id, true)
	steam.call("setLobbyData", lobby_id, "game", GAME_TAG)
	steam.call("setLobbyData", lobby_id, "host_id", str(my_id))
	_write_lobby_data()
	# Friends can then "Join game" from the friends list.
	if steam.has_method("setRichPresence"):
		steam.call("setRichPresence", "connect", "+connect_lobby %d" % lobby_id)
		steam.call("setRichPresence", "status", "Running %s" % String(_info.get("name", "a restaurant")))
	reach_changed.emit()


func _write_lobby_data() -> void:
	if lobby_id == 0:
		return
	for k in ["name", "place", "host", "version"]:
		steam.call("setLobbyData", lobby_id, k, String(_info.get(k, "")))
	for k in ["players", "max", "proto"]:
		steam.call("setLobbyData", lobby_id, k, str(int(_info.get(k, 0))))
	steam.call("setLobbyData", lobby_id, "open", "1" if bool(_info.get("open", true)) else "0")


func update_info(info: Dictionary) -> void:
	_info = info.duplicate()
	if hosting:
		_write_lobby_data()


func can_invite() -> bool:
	return _ok and hosting and lobby_id != 0


func invite() -> void:
	if can_invite():
		steam.call("activateGameOverlayInviteDialog", lobby_id)


func reach_text() -> String:
	if lobby_id == 0:
		return "Setting up your Steam lobby…"
	match lobby_type:
		LOBBY_PRIVATE:
			return "Only friends you invite can join: press Invite friends."
		LOBBY_PUBLIC:
			return "Anyone on Steam can find and join this game; friends can also join from your friends list."
	return "Steam friends can join from your friends list, or press Invite friends."


func leave() -> void:
	super.leave()
	_creating = false
	_pending_join = 0
	if _ok and lobby_id != 0:
		steam.call("leaveLobby", lobby_id)
	lobby_id = 0
	if _ok and steam.has_method("clearRichPresence"):
		steam.call("clearRichPresence")


# -----------------------------------------------------------------------------
# Joining
# -----------------------------------------------------------------------------

## target: {"lobby": id}. The lobby is entered first; its owner is the host.
func join(target: Dictionary) -> Error:
	if not _ok:
		last_error = _why
		return ERR_UNAVAILABLE
	var id := int(target.get("lobby", 0))
	if id == 0:
		last_error = "That Steam game can't be found any more."
		return ERR_INVALID_PARAMETER
	_pending_join = id
	_pending_label = String(target.get("label", ""))
	steam.call("joinLobby", id)
	return OK


func _on_lobby_joined(joined_lobby: int, _permissions: int, _locked: bool, response: int) -> void:
	if joined_lobby != _pending_join:
		return   # our own new lobby (the host enters it too), or an old request
	_pending_join = 0
	if response != ENTER_OK:
		failed.emit(_enter_problem(response))
		return
	var owner := int(steam.call("getLobbyOwner", joined_lobby))
	if owner == 0 or owner == my_id:
		steam.call("leaveLobby", joined_lobby)
		failed.emit("That game has no host any more.")
		return
	var v := String(steam.call("getLobbyData", joined_lobby, "version"))
	if v != "" and v != Net.build_version():
		steam.call("leaveLobby", joined_lobby)
		failed.emit("The host is on version %s, you are on %s. Both players need the same version." % [v, Net.build_version()])
		return
	var p = make_peer.call()
	if p == null:
		steam.call("leaveLobby", joined_lobby)
		failed.emit("Steam's connections aren't available in this copy of the game.")
		return
	var err = p.call("create_client", owner, VIRTUAL_PORT)
	if not (err is int) or int(err) != OK:
		steam.call("leaveLobby", joined_lobby)
		failed.emit("Steam couldn't connect to the host (error %s)." % [err])
		return
	lobby_id = joined_lobby
	client_ready.emit(p as MultiplayerPeer)


## EChatRoomEnterResponse in words.
static func _enter_problem(response: int) -> String:
	match response:
		2: return "That game doesn't exist any more."
		3: return "You aren't allowed into that game. Ask the host for an invite."
		4: return "That game is full."
		6: return "The host has blocked you on Steam."
		9: return "Steam says you're banned from that game."
		11: return "Steam says you're in a lobby already."
	return "Steam couldn't get you into that game (%d). Try again in a moment." % response


## An invite accepted in the Steam overlay, or "Join game" on a friend,
## while the game runs.
func _on_join_requested(requested_lobby: int, friend_id: int) -> void:
	if requested_lobby == 0:
		return
	var who := String(steam.call("getFriendPersonaName", friend_id)) if steam.has_method("getFriendPersonaName") else ""
	invite_accepted.emit({"kind": "steam", "lobby": requested_lobby, "label": "%s's game" % who if who != "" else "a Steam game"})


## "Join game" through rich presence ("+connect_lobby <id>").
func _on_rich_join(_friend_id: int, connect: String) -> void:
	var id := lobby_from_args(connect.split(" ", false))
	if id != 0:
		invite_accepted.emit({"kind": "steam", "lobby": id, "label": "a Steam game"})


## `+connect_lobby <id>` in a command line (Steam starts the game like that).
static func lobby_from_args(args: PackedStringArray) -> int:
	for i in args.size():
		if args[i] == "+connect_lobby" and i + 1 < args.size() and args[i + 1].is_valid_int():
			return int(args[i + 1])
		if args[i].begins_with("+connect_lobby=") and args[i].substr(15).is_valid_int():
			return int(args[i].substr(15))
	return 0


# -----------------------------------------------------------------------------
# Finding games: friends' lobbies and public ones
# -----------------------------------------------------------------------------

func start_discovery() -> void:
	if not _ok:
		return
	discovering = true
	_list_t = 0.0


func stop_discovery() -> void:
	discovering = false


func refresh_games() -> void:
	if not _ok:
		return
	var seen := {}
	var n := int(steam.call("getFriendCount", FRIEND_FLAG_IMMEDIATE))
	for i in mini(n, 500):
		var fid := int(steam.call("getFriendByIndex", i, FRIEND_FLAG_IMMEDIATE))
		var gp = steam.call("getFriendGamePlayed", fid)
		if not (gp is Dictionary) or (gp as Dictionary).is_empty():
			continue
		if app_id != 0 and int(gp.get("id", 0)) != app_id:
			continue
		var lob := int(gp.get("lobby", 0))
		if lob == 0:
			continue
		seen[lob] = true
		var e: Dictionary = _friends.get(lob, {})
		e["friend"] = clean(steam.call("getFriendPersonaName", fid), Net.NAME_MAX)
		_friends[lob] = e
		steam.call("requestLobbyData", lob)
	for lob in _friends.keys():
		if not seen.has(lob):
			_friends.erase(lob)
	if steam.has_method("requestLobbyList"):
		if steam.has_method("addRequestLobbyListStringFilter"):
			steam.call("addRequestLobbyListStringFilter", "game", GAME_TAG, 0)   # 0: equal
		steam.call("requestLobbyList")
	games_changed.emit()


func _on_lobby_data(success: int, lob: int, member: int) -> void:
	if not success or lob != member:
		return   # a member's data, not the lobby's
	if _friends.has(lob):
		_friends[lob].merge(_read_lobby(lob), true)
		games_changed.emit()


func _on_lobby_list(lobbies: Array) -> void:
	_public.clear()
	for l in lobbies:
		var lob := int(l)
		if lob != 0 and lob != lobby_id:
			_public[lob] = _read_lobby(lob)
	games_changed.emit()


func _read_lobby(lob: int) -> Dictionary:
	var g := func(k: String) -> String: return String(steam.call("getLobbyData", lob, k))
	var e := {
		"kind": "steam", "lobby": lob,
		"name": clean(g.call("name")), "place": clean(g.call("place")),
		"host": clean(g.call("host"), Net.NAME_MAX), "version": clean(g.call("version"), 24),
		"players": int(g.call("players")) if String(g.call("players")).is_valid_int() else 0,
		"max": int(g.call("max")) if String(g.call("max")).is_valid_int() else GameConst.MAX_PLAYERS,
		"proto": int(g.call("proto")) if String(g.call("proto")).is_valid_int() else Net.PROTOCOL,
		"open": g.call("open") != "0",
		"tag": g.call("game"),
	}
	return e


func games() -> Array:
	var out := []
	for lob in _friends:
		var e: Dictionary = (_friends[lob] as Dictionary).duplicate()
		e["kind"] = "steam"
		e["lobby"] = lob
		var who := String(e.get("friend", ""))
		e["label"] = "%s%s" % [String(e.get("name", "")) if String(e.get("name", "")) != "" else "%s's game" % who, (" · " + who) if who != "" and String(e.get("name", "")) != "" else ""]
		e["friend_game"] = true
		out.push_back(judge(e, Net.build_version(), Net.PROTOCOL))
	for lob in _public:
		if _friends.has(lob):
			continue
		var e2: Dictionary = (_public[lob] as Dictionary).duplicate()
		if String(e2.get("tag", "")) != GAME_TAG:
			continue
		e2["label"] = "%s%s" % [String(e2.get("name", "A restaurant")), (" · " + String(e2["place"])) if String(e2.get("place", "")) != "" else ""]
		out.push_back(judge(e2, Net.build_version(), Net.PROTOCOL))
	return out
