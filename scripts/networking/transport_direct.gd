class_name DirectTransport
extends NetTransport
## Plain ENet to an address and port: the last resort ("enter an address"),
## and the connection under LAN play. Hosting this way tells nobody: friends
## need this machine's address, and from outside the home network the host
## must forward the port.

const PORT_MIN := 1024

var port := 0


func _init() -> void:
	kind = &"direct"


func title() -> String:
	return "Address"


func host(opts: Dictionary) -> MultiplayerPeer:
	port = int(opts.get("port", 0))
	if port <= 0:
		port = Net.default_port()
	var p := ENetMultiplayerPeer.new()
	var err := p.create_server(port, Net.MAX_CLIENTS)
	if err != OK:
		last_error = "Could not host: port %d is in use. Is another game already hosting on this computer?" % port
		return null
	hosting = true
	return p


## "1.2.3.4", "1.2.3.4:24680", "[::1]:24680", "host.name" -> {address, port};
## {} when it can't be an address.
static func parse_address(text: String, default_port: int) -> Dictionary:
	var a := text.strip_edges()
	var pt := default_port
	if a.begins_with("["):
		var close := a.find("]")
		if close < 0:
			return {}
		var rest := a.substr(close + 1)
		a = a.substr(1, close - 1)
		if rest.begins_with(":"):
			if not rest.substr(1).is_valid_int():
				return {}
			pt = int(rest.substr(1))
	elif a.count(":") == 1:
		var parts := a.split(":")
		if not parts[1].is_valid_int():
			return {}
		a = parts[0]
		pt = int(parts[1])
	if a == "":
		a = "127.0.0.1"
	if pt <= 0 or pt > 65535 or a.length() > 253 or " " in a:
		return {}
	return {"address": a, "port": pt}


func join(target: Dictionary) -> Error:
	var addr := String(target.get("address", "127.0.0.1"))
	var p_ := int(target.get("port", Net.default_port()))
	var p := ENetMultiplayerPeer.new()
	var err := p.create_client(addr, p_)
	if err != OK:
		last_error = "Could not connect to %s." % addr
		return err
	client_ready.emit(p)
	return OK


func reach_text() -> String:
	var ips := local_addresses()
	var where := ", ".join(ips.map(func(ip): return "%s:%d" % [ip, port])) if not ips.is_empty() else "this computer's address, port %d" % port
	return "Friends join with the address %s. From outside your home network you may need to forward port %d on your router." % [where, port]


## This machine's IPv4 addresses on local networks (no loopback).
static func local_addresses() -> Array:
	var out := []
	for ip in IP.get_local_addresses():
		var s := String(ip)
		if s.count(".") != 3 or s.begins_with("127.") or s.begins_with("169.254."):
			continue
		out.push_back(s)
	out.sort()
	return out
