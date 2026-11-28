class_name NetTransports
extends RefCounted
## The three ways to play together, and which to offer first. Kept apart
## from Net so the choice can be tested with a stand-in for Steam.

const ORDER := [&"steam", &"lan", &"direct"]


## kind -> NetTransport. `steam_override`: a stand-in for the GodotSteam
## singleton (tests); `peer_factory` makes its peers.
static func build(steam_override: Object = null, peer_factory := Callable()) -> Dictionary:
	return {
		&"steam": SteamTransport.new(steam_override, peer_factory),
		&"lan": LanTransport.new(),
		&"direct": DirectTransport.new(),
	}


## The ways to host or join, best first: [{kind, title, available, why}].
static func choices(ts: Dictionary) -> Array:
	var out := []
	for k in ORDER:
		var t: NetTransport = ts.get(k)
		if t == null:
			continue
		out.push_back({"kind": k, "title": t.title(), "available": t.available(), "why": t.unavailable_reason()})
	return out


## What the lobby screen offers first: Steam when it works, else the home
## network.
static func default_kind(ts: Dictionary) -> StringName:
	for k in ORDER:
		var t: NetTransport = ts.get(k)
		if t and t.available():
			return k
	return &"direct"


## The one-line note the lobby shows when Steam can't be used ("" if it can).
static func fallback_note(ts: Dictionary) -> String:
	var s: NetTransport = ts.get(&"steam")
	if s == null or s.available():
		return ""
	return s.unavailable_reason()


## Every game found by every back end that looks, Steam friends first.
static func all_games(ts: Dictionary) -> Array:
	var out := []
	for k in ORDER:
		var t: NetTransport = ts.get(k)
		if t:
			out.append_array(t.games())
	return out
