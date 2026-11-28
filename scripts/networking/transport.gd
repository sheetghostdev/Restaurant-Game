class_name NetTransport
extends RefCounted
## How machines find and reach each other: one interface, three back ends
## (SteamTransport, LanTransport, DirectTransport). Net owns one of each and
## uses whichever the player picked; everything after the connection (the
## handshake, requests, replication) is the same for all of them.
##
## A back end hands Net a MultiplayerPeer:
##   * hosting: `host(opts)` returns the server peer straight away (or null;
##     `last_error` says why). Net then calls `after_hosted(info)` so the back
##     end can advertise the game (a LAN answer, a Steam lobby).
##   * joining: `join(target)` starts it; the peer arrives with
##     `client_ready(peer)`, at once or later (a Steam lobby has to be
##     entered first), or `failed(reason)` says why not.
## Targets are Dictionaries with at least "kind" (the back end's `kind`) and
## "label" (how to name it to the player); each back end adds its own keys.

## Joining: the connection to the host is ready to use.
signal client_ready(peer: MultiplayerPeer)
## Hosting or joining didn't work, in words for the player.
signal failed(reason: String)
## Discovery: the list of games found changed (`games()`).
signal games_changed
## The player accepted an invitation, or picked "Join game" on a friend,
## outside the game's own menus: Net joins `target`.
signal invite_accepted(target: Dictionary)
## Hosting: how friends reach this game changed (`reach_text()`).
signal reach_changed

var kind: StringName = &""
var last_error := ""
var hosting := false


## Short name shown on the lobby screen.
func title() -> String:
	return String(kind)


func available() -> bool:
	return true


## Why `available()` is false, in plain words ("" when it is available).
func unavailable_reason() -> String:
	return ""


func host(_opts: Dictionary) -> MultiplayerPeer:
	last_error = "This way of playing together isn't available."
	return null


## Hosting: the server is up; start telling people about it. `info` as in
## Net.host_info().
func after_hosted(_info: Dictionary) -> void:
	pass


## Hosting: players, place or name changed.
func update_info(_info: Dictionary) -> void:
	pass


func join(_target: Dictionary) -> Error:
	return ERR_UNAVAILABLE


## The session ended (left, kicked, host gone): stop advertising, leave any
## lobby. The peer itself is closed by Net.
func leave() -> void:
	hosting = false


## Called every frame by Net.
func poll(_delta: float) -> void:
	pass


func start_discovery() -> void:
	pass


func stop_discovery() -> void:
	pass


## Games found: Dictionaries (join targets) with "label", "name" (the
## restaurant), "place", "host" (player name), "players", "max", "version",
## "joinable" and, when not joinable, "why".
func games() -> Array:
	return []


func can_invite() -> bool:
	return false


func invite() -> void:
	pass


## Hosting: one plain sentence on how friends get in.
func reach_text() -> String:
	return ""


## The peer for one more attempt at the last target (rejoining after a drop).
func rejoin_target(target: Dictionary) -> Dictionary:
	return target


# -----------------------------------------------------------------------------
# Shared helpers
# -----------------------------------------------------------------------------

## Whether a found game can be joined from here, and why not.
static func judge(entry: Dictionary, version: String, proto: int) -> Dictionary:
	var e := entry.duplicate()
	e["joinable"] = true
	e.erase("why")
	if int(e.get("proto", proto)) != proto or String(e.get("version", version)) != version:
		e["joinable"] = false
		e["why"] = "Needs version %s (you have %s)" % [String(e.get("version", "?")), version]
	elif int(e.get("players", 0)) >= int(e.get("max", GameConst.MAX_PLAYERS)):
		e["joinable"] = false
		e["why"] = "Full"
	elif not bool(e.get("open", true)):
		e["joinable"] = false
		e["why"] = "Not taking players yet"
	return e


## Text from the network, made safe to show: printable, single line, short.
static func clean(v: Variant, max_len := 32) -> String:
	if not (v is String or v is StringName):
		return ""
	var s := String(v)
	var out := ""
	for i in s.length():
		var c := s.unicode_at(i)
		if c < 32 or (c >= 127 and c < 160) or (c >= 0x200B and c <= 0x200F) or c == 0x2028 or c == 0x2029 or c == 0xFEFF:
			continue
		out += String.chr(c)
		if out.length() >= max_len:
			break
	return out.strip_edges()
