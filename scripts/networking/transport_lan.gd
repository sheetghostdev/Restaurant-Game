class_name LanTransport
extends DirectTransport
## Games on the same home network, found without typing anything.
##
## The connection is plain ENet (as DirectTransport). Finding games: a
## joining game asks "is anyone hosting?" by UDP broadcast on the discovery
## port, about once a second, to the whole local network and to this
## computer itself; every hosting game listening on that port answers the
## asker directly with its restaurant, place, players and version. Only a
## host binds the discovery port, so any number of games on one computer can
## look at once. The discovery port is the game port + 1000 (with the dev
## helper's MISE_PORT each working copy gets its own pair).
##
## Packets are tiny, checked for a magic word and a size limit, and their
## text is cleaned before it is shown.

const ASK := "MISE?1"
const ANSWER := "MISE!1"
const MAX_PACKET := 1024
const ASK_EVERY := 1.0
## A game not heard from for this long is taken off the list.
const FORGET_AFTER := 4.0
const ANSWERS_PER_SECOND := 30

var info_source: Callable          ## () -> Dictionary: Net.host_info()
var _listen: PacketPeerUDP         ## host: answers questions
var _ask: PacketPeerUDP            ## joiner: asks and hears answers
var _ask_t := 0.0
var _found := {}                   ## token -> entry
var _token := ""
var _answers := [0, 0]             ## [count this second, second]
var discovering := false


func _init() -> void:
	kind = &"lan"


func title() -> String:
	return "Home network"


static func discovery_port() -> int:
	return Net.default_port() + 1000


func host(opts: Dictionary) -> MultiplayerPeer:
	var p := super.host(opts)
	return p


func after_hosted(_info: Dictionary) -> void:
	_token = "%x%x" % [randi(), Time.get_ticks_usec()]
	_listen = PacketPeerUDP.new()
	var err := _listen.bind(discovery_port())
	if err != OK:
		_listen = null
		push_warning("LAN: can't listen on port %d (%s): this game won't show up in other games' lists" % [discovery_port(), error_string(err)])


func leave() -> void:
	super.leave()
	if _listen:
		_listen.close()
		_listen = null


func reach_text() -> String:
	if _listen == null:
		return "Friends on your home network can join with your address: %s" % _addresses_text()
	return "Friends on your home network will see this game in their Join list. (Address, if they need it: %s)" % _addresses_text()


func _addresses_text() -> String:
	var ips := local_addresses()
	return ", ".join(ips.map(func(ip): return "%s:%d" % [ip, port])) if not ips.is_empty() else "port %d" % port


func poll(delta: float) -> void:
	if _listen:
		_answer_questions()
	if discovering:
		_ask_t -= delta
		if _ask_t <= 0.0:
			_ask_t = ASK_EVERY
			_send_question()
			_forget_old()
		_read_answers()


# Host ----------------------------------------------------------------------

func _answer_questions() -> void:
	var guard := 0
	while _listen.get_available_packet_count() > 0 and guard < 64:
		guard += 1
		var pkt := _listen.get_packet()
		var ip := _listen.get_packet_ip()
		var from := _listen.get_packet_port()
		if pkt.size() > MAX_PACKET or pkt.get_string_from_utf8() != ASK or ip == "" or from <= 0:
			continue
		var sec := Time.get_ticks_msec() / 1000
		if int(_answers[1]) != sec:
			_answers = [0, sec]
		if int(_answers[0]) >= ANSWERS_PER_SECOND:
			continue
		_answers[0] = int(_answers[0]) + 1
		var info: Dictionary = info_source.call() if info_source.is_valid() else {}
		info["token"] = _token
		info["port"] = port
		_listen.set_dest_address(ip, from)
		_listen.put_packet((ANSWER + JSON.stringify(info)).to_utf8_buffer())


# Joiner --------------------------------------------------------------------

func start_discovery() -> void:
	if discovering:
		return
	_ask = PacketPeerUDP.new()
	var err := _ask.bind(0)
	if err != OK:
		_ask = null
		last_error = "Can't look for games on this network."
		return
	_ask.set_broadcast_enabled(true)
	discovering = true
	_ask_t = 0.0


func stop_discovery() -> void:
	discovering = false
	if _ask:
		_ask.close()
		_ask = null
	if not _found.is_empty():
		_found.clear()
		games_changed.emit()


## Where to ask: everyone on the local network, each local subnet (most home
## networks are /24) and this computer.
static func ask_addresses() -> Array:
	var out := ["255.255.255.255", "127.0.0.1"]
	for ip in local_addresses():
		var parts: PackedStringArray = String(ip).split(".")
		var b := "%s.%s.%s.255" % [parts[0], parts[1], parts[2]]
		if not b in out:
			out.push_back(b)
	return out


func _send_question() -> void:
	if _ask == null:
		return
	var pkt := ASK.to_utf8_buffer()
	for a in ask_addresses():
		_ask.set_dest_address(a, discovery_port())
		_ask.put_packet(pkt)


func _read_answers() -> void:
	if _ask == null:
		return
	var changed := false
	var guard := 0
	while _ask.get_available_packet_count() > 0 and guard < 64:
		guard += 1
		var pkt := _ask.get_packet()
		var ip := _ask.get_packet_ip()
		if pkt.size() > MAX_PACKET or ip == "":
			continue
		var e := parse_answer(pkt.get_string_from_utf8(), ip)
		if e.is_empty():
			continue
		var tok := String(e["token"])
		var old: Dictionary = _found.get(tok, {})
		# The same game heard twice (on this computer and over the network):
		# this computer's own address is the surest way in.
		if not old.is_empty() and String(old["address"]).begins_with("127.") and not ip.begins_with("127."):
			e["address"] = old["address"]
		e["seen"] = Time.get_ticks_msec()
		var same := not old.is_empty() and _same(old, e)
		_found[tok] = e
		if not same:
			changed = true
	if changed:
		games_changed.emit()


func _same(a: Dictionary, b: Dictionary) -> bool:
	for k in ["address", "port", "name", "place", "host", "players", "joinable", "why"]:
		if a.get(k) != b.get(k):
			return false
	return true


## A host's answer as a join target, or {} if it isn't one.
static func parse_answer(text: String, ip: String) -> Dictionary:
	if not text.begins_with(ANSWER):
		return {}
	var j := JSON.new()
	if j.parse(text.substr(ANSWER.length())) != OK:
		return {}
	var d = j.data
	if not (d is Dictionary):
		return {}
	var port_v = d.get("port")
	if not (port_v is float or port_v is int) or int(port_v) <= 0 or int(port_v) > 65535:
		return {}
	var e := {
		"kind": "lan",
		"address": ip,
		"port": int(port_v),
		"token": clean(d.get("token", ip), 40),
		"name": clean(d.get("name", "")),
		"place": clean(d.get("place", "")),
		"host": clean(d.get("host", ""), Net.NAME_MAX),
		"players": clampi(int(d.get("players", 0)) if (d.get("players") is float or d.get("players") is int) else 0, 0, 99),
		"max": clampi(int(d.get("max", GameConst.MAX_PLAYERS)) if (d.get("max") is float or d.get("max") is int) else GameConst.MAX_PLAYERS, 1, 99),
		"version": clean(d.get("version", ""), 24),
		"proto": int(d.get("proto", 0)) if (d.get("proto") is float or d.get("proto") is int) else 0,
		"open": bool(d.get("open", true)) if d.get("open") is bool else true,
	}
	e["label"] = "%s%s" % [e["name"] if e["name"] != "" else "A restaurant", (" · " + String(e["place"])) if e["place"] != "" else ""]
	return judge(e, Net.build_version(), Net.PROTOCOL)


func _forget_old() -> void:
	var now := Time.get_ticks_msec()
	var gone := false
	for tok in _found.keys():
		if now - int(_found[tok]["seen"]) > int(FORGET_AFTER * 1000.0):
			_found.erase(tok)
			gone = true
	if gone:
		games_changed.emit()


func games() -> Array:
	var out := _found.values()
	out.sort_custom(func(a, b): return String(a["label"]) < String(b["label"]))
	return out
