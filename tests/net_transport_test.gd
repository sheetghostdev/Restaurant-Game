extends Node
## Single-process test of the transport layer (no sockets to other games):
##  * choosing how to play when Steam is absent (as here),
##  * the Steam back end driven by a stand-in for the GodotSteam singleton:
##    lobby created -> hosting and advertised; join requested -> lobby
##    entered -> connection to its owner; invites; friends' games listed,
##  * the wire formats: motion packing, shared-state deltas, interpolation,
##    addresses and LAN answers (including hostile ones).
## Run with either:  tools/dev/gd.sh net net_transport_test
##                   tools/dev/gd.sh test net_transport_test

var checks := 0
var failures := 0
var _log: Array[String] = []


func _ready() -> void:
	if "--net-host" in OS.get_cmdline_user_args():
		print("HOST: nothing to do (single-process test)")
		get_tree().quit()
		return
	await get_tree().process_frame
	t_no_steam()
	await t_fake_steam()
	await t_net_with_fake_steam()
	t_codec()
	t_snapshots()
	t_addresses()
	t_lan_answers()
	print("")
	print("==== %d checks, %d failures ====" % [checks, failures])
	print("CLIENT RESULT: %s (%d checks, %d failures)" % ["PASS" if failures == 0 else "FAIL", checks, failures])
	for l in _log:
		print(l)
	get_tree().quit(1 if failures > 0 else 0)


func check(ok: bool, msg: String) -> void:
	checks += 1
	if ok:
		print("CLIENT: ok   ", msg)
	else:
		failures += 1
		print("CLIENT FAIL: ", msg)
		_log.push_back("FAIL: " + msg)


# -----------------------------------------------------------------------------
# Stand-ins
# -----------------------------------------------------------------------------

## Enough of the GodotSteam singleton for the back end's logic.
class FakeSteam extends Object:
	signal lobby_created(connect: int, lobby_id: int)
	signal lobby_joined(lobby: int, permissions: int, locked: bool, response: int)
	signal join_requested(lobby_id: int, friend_id: int)
	signal lobby_data_update(success: int, lobby_id: int, member_id: int)
	signal lobby_match_list(lobbies: Array)
	signal join_game_requested(user_id: int, connect: String)

	var calls: Array = []
	var data := {}            ## lobby -> {key: value}
	var owners := {}          ## lobby -> steam id
	var presence := {}
	var friends: Array = []   ## [[id, name, game Dictionary]]
	var running := true

	func _log(c: Array) -> void:
		calls.push_back(c)

	func called(name: String) -> Array:
		var out := []
		for c in calls:
			if c[0] == name:
				out.push_back(c)
		return out

	func steamInitEx() -> Dictionary:
		_log(["steamInitEx"])
		return {"status": 0 if running else 2, "verbal": "ok" if running else "no"}

	func isSteamRunning() -> bool:
		return running

	func getAppID() -> int:
		return 480

	func getSteamID() -> int:
		return 1000

	func getPersonaName() -> String:
		return "Me"

	func run_callbacks() -> void:
		pass

	func createLobby(type: int, max_members: int) -> void:
		_log(["createLobby", type, max_members])

	func setLobbyJoinable(lobby: int, on: bool) -> bool:
		_log(["setLobbyJoinable", lobby, on])
		return true

	func setLobbyData(lobby: int, key: String, value: String) -> bool:
		var d: Dictionary = data.get(lobby, {})
		d[key] = value
		data[lobby] = d
		return true

	func getLobbyData(lobby: int, key: String) -> String:
		return String((data.get(lobby, {}) as Dictionary).get(key, ""))

	func leaveLobby(lobby: int) -> void:
		_log(["leaveLobby", lobby])

	func joinLobby(lobby: int) -> void:
		_log(["joinLobby", lobby])

	func getLobbyOwner(lobby: int) -> int:
		return int(owners.get(lobby, 0))

	func activateGameOverlayInviteDialog(lobby: int) -> void:
		_log(["invite", lobby])

	func setRichPresence(key: String, value: String) -> bool:
		presence[key] = value
		return true

	func clearRichPresence() -> void:
		presence.clear()

	func getFriendCount(_flags: int) -> int:
		return friends.size()

	func getFriendByIndex(i: int, _flags: int) -> int:
		return int(friends[i][0])

	func getFriendGamePlayed(id: int) -> Dictionary:
		for f in friends:
			if int(f[0]) == id:
				return f[2]
		return {}

	func getFriendPersonaName(id: int) -> String:
		for f in friends:
			if int(f[0]) == id:
				return String(f[1])
		return ""

	func requestLobbyData(lobby: int) -> bool:
		_log(["requestLobbyData", lobby])
		return true

	func addRequestLobbyListStringFilter(key: String, value: String, cmp: int) -> void:
		_log(["filter", key, value, cmp])

	func requestLobbyList() -> void:
		_log(["requestLobbyList"])


## A connection that pretends to work: what the Steam peer would be.
class FakePeer extends MultiplayerPeerExtension:
	var made: Array = []
	var id := 1

	func create_host(port: int) -> int:
		made = ["host", port]
		id = 1
		return OK

	func create_client(host_id: int, port: int) -> int:
		made = ["client", host_id, port]
		id = 77
		return OK

	func _get_unique_id() -> int:
		return id

	func _get_connection_status() -> MultiplayerPeer.ConnectionStatus:
		return MultiplayerPeer.CONNECTION_CONNECTED

	func _is_server() -> bool:
		return id == 1

	func _poll() -> void:
		pass

	func _get_available_packet_count() -> int:
		return 0

	func _get_max_packet_size() -> int:
		return 1 << 20

	func _put_packet_script(_b: PackedByteArray) -> Error:
		return OK

	func _get_packet_script() -> PackedByteArray:
		return PackedByteArray()

	func _close() -> void:
		pass


var _peers: Array = []


func _factory() -> Object:
	var p := FakePeer.new()
	_peers.push_back(p)
	return p


# -----------------------------------------------------------------------------
# Choosing a transport
# -----------------------------------------------------------------------------

func t_no_steam() -> void:
	print("[no Steam]")
	var st := SteamTransport.new()
	check(not Engine.has_singleton("Steam"), "this machine has no GodotSteam (as expected here)")
	check(not st.available(), "so the Steam back end is off")
	check(st.unavailable_reason() == "Steam isn't running, so friends can join over your home network instead.", "and says why in plain words: %s" % st.unavailable_reason())
	check(st.host({}) == null and st.join({"lobby": 5}) != OK, "hosting or joining through it does nothing")
	var ts := NetTransports.build()
	check(NetTransports.default_kind(ts) == &"lan", "the home network is offered first instead")
	var kinds := NetTransports.choices(ts).map(func(c): return [String(c["kind"]), c["available"]])
	check(kinds == [["steam", false], ["lan", true], ["direct", true]], "the choices, best first (%s)" % [kinds])
	check(NetTransports.fallback_note(ts) != "", "the lobby screen shows the note")
	var opts := LobbyPanel.host_options().map(func(o): return String(o[0]))
	check(not ("steam" in opts) and opts[0] == "lan" and "direct" in opts, "the host screen offers only what works (%s)" % [opts])
	check(SteamTransport.lobby_from_args(PackedStringArray(["--foo", "+connect_lobby", "1234"])) == 1234, "+connect_lobby on the command line is read")
	check(SteamTransport.lobby_from_args(PackedStringArray(["+connect_lobby", "x"])) == 0, "and junk after it is not")
	var not_running := FakeSteam.new()
	not_running.running = false
	var st2 := SteamTransport.new(not_running, _factory)
	check(not st2.available(), "GodotSteam present but Steam not running: off too")
	not_running.free()


# -----------------------------------------------------------------------------
# The Steam back end against a stand-in
# -----------------------------------------------------------------------------

func t_fake_steam() -> void:
	print("[Steam back end, stand-in singleton]")
	var fake := FakeSteam.new()
	var st := SteamTransport.new(fake, _factory)
	check(st.available() and not fake.called("steamInitEx").is_empty(), "Steam starts through steamInitEx")
	check(NetTransports.default_kind({&"steam": st, &"lan": LanTransport.new()}) == &"steam", "with Steam working it is offered first")
	# Hosting: an invite-only lobby.
	var peer := st.host({"lobby": "invite"})
	check(peer != null and (peer as FakePeer).made == ["host", 0], "hosting makes a Steam host connection")
	st.after_hosted({"name": "Fake Diner", "place": "Main Street", "host": "Me", "players": 1, "max": 6, "version": Net.build_version(), "proto": Net.PROTOCOL, "open": true})
	var cl := fake.called("createLobby")
	check(cl.size() == 1 and int(cl[0][1]) == SteamTransport.LOBBY_PRIVATE and int(cl[0][2]) == Net.MAX_CLIENTS + 1, "and an invite-only lobby for %d machines (%s)" % [Net.MAX_CLIENTS + 1, cl])
	check(st.reach_text() == "Setting up your Steam lobby…" and not st.can_invite(), "until Steam answers there's nothing to invite to")
	var reached := [0]
	st.reach_changed.connect(func(): reached[0] += 1)
	fake.lobby_created.emit(SteamTransport.RESULT_OK, 777)
	check(st.lobby_id == 777 and reached[0] == 1, "lobby created -> it is ours")
	check(fake.getLobbyData(777, "game") == SteamTransport.GAME_TAG and fake.getLobbyData(777, "name") == "Fake Diner" and fake.getLobbyData(777, "version") == Net.build_version(), "the lobby carries the game, the restaurant and the version")
	check(String(fake.presence.get("connect", "")) == "+connect_lobby 777", "friends can join from the friends list (rich presence)")
	check(st.can_invite() and "invite" in st.reach_text(), "invites are possible: %s" % st.reach_text())
	st.invite()
	check(fake.called("invite") == [["invite", 777]], "Invite opens the Steam overlay for this lobby")
	st.update_info({"name": "Fake Diner", "players": 3, "max": 6, "version": Net.build_version(), "proto": Net.PROTOCOL, "open": true})
	check(fake.getLobbyData(777, "players") == "3", "the player count is kept up to date")
	st.leave()
	check(fake.called("leaveLobby") == [["leaveLobby", 777]] and fake.presence.is_empty() and st.lobby_id == 0, "leaving leaves the lobby and clears the presence")
	# A lobby Steam couldn't make: hosting goes on, the player is told.
	var st_fail := SteamTransport.new(fake, _factory)
	var why := []
	st_fail.failed.connect(func(r): why.push_back(r))
	st_fail.host({})
	st_fail.after_hosted({})
	fake.lobby_created.emit(2, 0)
	check(not why.is_empty() and "home network" in String(why[0]), "a failed lobby says so: %s" % [why])
	st_fail.leave()
	# Joining: enter the lobby, then connect to its owner.
	var st3 := SteamTransport.new(fake, _factory)
	var ready_peers := []
	var fails := []
	st3.client_ready.connect(func(p): ready_peers.push_back(p))
	st3.failed.connect(func(r): fails.push_back(r))
	fake.owners[555] = 9001
	fake.data[555] = {"version": Net.build_version()}
	check(st3.join({"kind": "steam", "lobby": 555}) == OK and fake.called("joinLobby").back() == ["joinLobby", 555], "join requested -> the lobby is entered")
	fake.lobby_joined.emit(1234, 0, false, 1)
	check(ready_peers.is_empty(), "some other lobby's answer is ignored")
	fake.lobby_joined.emit(555, 0, false, SteamTransport.ENTER_OK)
	check(ready_peers.size() == 1 and (ready_peers[0] as FakePeer).made == ["client", 9001, 0], "lobby joined -> connected to its owner, the host (%s)" % [ready_peers.map(func(p): return p.made)])
	st3.join({"lobby": 556})
	fake.lobby_joined.emit(556, 0, false, 4)
	check(fails.size() == 1 and fails[0] == "That game is full.", "a full lobby is refused in words (%s)" % [fails])
	fake.owners[557] = 9002
	fake.data[557] = {"version": "0.0.1"}
	st3.join({"lobby": 557})
	fake.lobby_joined.emit(557, 0, false, 1)
	check(fails.size() == 2 and "version" in String(fails[1]), "a different version is refused before connecting (%s)" % [fails.back()])
	fake.owners[558] = 1000
	st3.join({"lobby": 558})
	fake.lobby_joined.emit(558, 0, false, 1)
	check(fails.size() == 3, "a lobby we own ourselves is not joined")
	# Invitations from the overlay and the friends list.
	var invites := []
	st3.invite_accepted.connect(func(t): invites.push_back(t))
	fake.friends = [[42, "Ay", {"id": 480, "lobby": 888}], [43, "Bee", {"id": 999, "lobby": 999}], [44, "Cee", {}]]
	fake.join_requested.emit(888, 42)
	check(invites.size() == 1 and int(invites[0]["lobby"]) == 888 and String(invites[0]["kind"]) == "steam" and "Ay" in String(invites[0]["label"]), "an accepted invite asks to join that lobby (%s)" % [invites])
	fake.join_game_requested.emit(42, "+connect_lobby 889")
	check(invites.size() == 2 and int(invites[1]["lobby"]) == 889, "so does Join game on a friend (rich presence)")
	# Friends' games and public lobbies.
	fake.data[888] = {"game": SteamTransport.GAME_TAG, "name": "Ay's Diner", "place": "Main Street", "host": "Ay", "players": "2", "max": "6", "version": Net.build_version(), "proto": str(Net.PROTOCOL), "open": "1"}
	fake.data[1234] = {"game": SteamTransport.GAME_TAG, "name": "Public Bar", "place": "Orbital Galley", "players": "1", "max": "6", "version": Net.build_version(), "proto": str(Net.PROTOCOL)}
	fake.data[1235] = {"game": "something_else", "name": "Not ours"}
	var changed := [0]
	st3.games_changed.connect(func(): changed[0] += 1)
	st3.start_discovery()
	st3.poll(0.1)
	check(fake.called("requestLobbyData") .has(["requestLobbyData", 888]) and not fake.called("requestLobbyData").has(["requestLobbyData", 999]), "only friends playing this game are looked up")
	fake.lobby_data_update.emit(1, 888, 888)
	fake.lobby_match_list.emit([1234, 1235, 888])
	var g := st3.games()
	var labels := g.map(func(e): return String(e["label"]))
	check(changed[0] >= 2 and g.size() == 2, "a friend's game and a public one are listed (%s)" % [labels])
	check(not g.is_empty() and "Ay's Diner" in String(g[0]["label"]) and int(g[0]["players"]) == 2 and bool(g[0]["joinable"]), "the friend's game first, with its details")
	check(labels.size() == 2 and "Public Bar" in String(labels[1]), "and the public one")
	fake.free()


func t_net_with_fake_steam() -> void:
	print("[Net through the Steam back end]")
	var fake := FakeSteam.new()
	var before := Net.transports
	Net.set_transports(NetTransports.build(fake, _factory))
	var opts := LobbyPanel.host_options().map(func(o): return "%s:%s" % [o[0], o[1].get("lobby", "")])
	check(opts.slice(0, 3) == ["steam:friends", "steam:invite", "steam:public"], "with Steam the host screen offers its three kinds of lobby first (%s)" % [opts])
	var err := Net.host_via(&"steam", {"lobby": "friends"})
	check(err == OK and Net.is_hosting() and Net.hosting_kind() == &"steam", "Net hosts through Steam")
	await get_tree().process_frame
	var cl := fake.called("createLobby")
	check(cl.size() == 1 and int(cl[0][1]) == SteamTransport.LOBBY_FRIENDS, "and makes a friends-only lobby")
	fake.lobby_created.emit(SteamTransport.RESULT_OK, 4242)
	check(Net.can_invite() and "friends list" in Net.reach_text(), "then friends can join: %s" % Net.reach_text())
	var invites := []
	var cb := func(t): invites.push_back(t)
	Net.invite_accepted.connect(cb)
	fake.join_requested.emit(31337, 42)
	check(invites.size() == 1 and int(invites[0]["lobby"]) == 31337, "an invite accepted while hosting reaches the game (it leaves and joins)")
	Net.invite_accepted.disconnect(cb)
	Net.leave()
	check(not Net.is_online() and fake.called("leaveLobby").has(["leaveLobby", 4242]), "leaving closes the lobby")
	fake.owners[600] = 9100
	err = Net.join_target({"kind": "steam", "lobby": 600, "label": "Ay's game"})
	check(err == OK and not Net.is_online(), "joining waits for the lobby first")
	fake.lobby_joined.emit(600, 0, false, 1)
	check(Net.is_online() and not Net.is_hosting() and Net.my_id() == 77, "lobby joined -> Net is a client of the lobby's owner")
	Net.leave()
	check(not Net.is_online(), "and can leave again")
	Net.set_transports(before)
	fake.free()


# -----------------------------------------------------------------------------
# Wire formats
# -----------------------------------------------------------------------------

func t_codec() -> void:
	print("[wire formats]")
	var rows := [NetCodec.motion_row(5, [1.234, -7.891, 3.0, 4]), NetCodec.motion_row(70000, [250.0, 0.0, -2.5, -1])]
	var b := NetCodec.pack_motion(123456, rows)
	check(b.size() == 4 + 2 * NetCodec.ROW, "motion: %d bytes for two actors" % b.size())
	var m := NetCodec.unpack_motion(b)
	var r0: Array = m["rows"][0]
	var r1: Array = m["rows"][1]
	check(int(m["t"]) == 123456 and int(r0[0]) == 5 and absf(r0[1] - 1.23) < 0.006 and absf(r0[2] + 7.89) < 0.006 and int(r0[4]) == 4, "round trip to the centimetre (%s)" % [r0])
	check(absf(wrapf(float(r1[3]) + 2.5, -PI, PI)) < 0.001 and int(r1[0]) == 70000 and int(r1[4]) == -1, "turns and big ids survive")
	check(NetCodec.unpack_motion(PackedByteArray([1, 2, 3])).is_empty() and NetCodec.unpack_motion(b.slice(0, b.size() - 1)).is_empty(), "malformed motion decodes to nothing")
	var pb := NetCodec.pack_player(99, Vector3(3.3, 0, -4.4), 1.0, Vector2(0.0, -1.0))
	var pm := NetCodec.unpack_player(pb)
	check(pb.size() == 12 and (pm["pos"] as Vector3).distance_to(Vector3(3.3, 0, -4.4)) < 0.01 and absf((pm["move"] as Vector2).y + 1.0) < 0.01, "a client's position: 12 bytes")
	check(NetCodec.unpack_player(PackedByteArray()).is_empty(), "an empty one is refused")
	var d := NetCodec.dict_delta({"a": 1, "b": [1, 2], "c": 3}, {"a": 1, "b": [1, 3], "d": 4})
	check(d[0] == {"b": [1, 3], "d": 4} and d[1] == ["c"], "shared state: only what changed (%s)" % [d])
	check(NetCodec.dict_delta({"h": 1.0}, {"h": 1.0}) == [{}, []], "nothing when nothing changed")


func t_snapshots() -> void:
	print("[interpolation]")
	var s := NetSnapshots.new()
	s.interval = 0.05
	# Positions every 50 ms (sender clock), arriving 100 ms later with jitter.
	var jit := [0.0, 0.03, 0.0, 0.02, 0.0, 0.03, 0.01]
	for i in 7:
		s.push(1000 + i * 50, Vector3(i * 0.25, 0, 0), 0.0, 10.0 + i * 0.05 + 0.1 + jit[i])
	var a := s.sample(10.0 + 0.3 + 0.1 + 0.03)
	check(not a.is_empty() and (a[0] as Vector3).x > 0.5 and (a[0] as Vector3).x < 1.5, "shows a recent position, a little behind (%.2f m)" % (a[0] as Vector3).x)
	var xs := []
	for k in 6:
		xs.push_back((s.sample(10.2 + k * 0.016)[0] as Vector3).x)
	var even := true
	for k in range(1, xs.size()):
		var step: float = xs[k] - xs[k - 1]
		if step < 0.06 or step > 0.1:
			even = false
	check(even, "and moves evenly between packets, jitter or not (%s)" % [xs])
	var late := s.sample(30.0)
	check((late[0] as Vector3).x <= 1.5 + 0.5 and late[2] == Vector3.ZERO, "when packets stop it waits where it was last seen")


func t_addresses() -> void:
	print("[addresses]")
	check(DirectTransport.parse_address("192.168.1.20", 24680) == {"address": "192.168.1.20", "port": 24680}, "a plain address uses the game's port")
	check(DirectTransport.parse_address(" 10.0.0.5:3000 ", 1) == {"address": "10.0.0.5", "port": 3000}, "address:port")
	check(DirectTransport.parse_address("[::1]:4000", 1) == {"address": "::1", "port": 4000}, "[IPv6]:port")
	check(DirectTransport.parse_address("", 5) == {"address": "127.0.0.1", "port": 5}, "empty means this computer")
	check(DirectTransport.parse_address("1.2.3.4:http", 1).is_empty() and DirectTransport.parse_address("1.2.3.4:99999", 1).is_empty() and DirectTransport.parse_address("a b", 1).is_empty(), "nonsense is refused")
	var asks := LanTransport.ask_addresses()
	check("255.255.255.255" in asks and "127.0.0.1" in asks, "LAN questions go to the whole network and this computer (%s)" % [asks])


func t_lan_answers() -> void:
	print("[LAN answers]")
	var good := LanTransport.ANSWER + JSON.stringify({"token": "t1", "port": 24680, "name": "My\nDiner\u0007", "place": "Main Street", "host": "Ay", "players": 2, "max": 6, "version": Net.build_version(), "proto": Net.PROTOCOL, "open": true})
	var e := LanTransport.parse_answer(good, "192.168.1.7")
	check(e.get("address") == "192.168.1.7" and e.get("port") == 24680 and e.get("name") == "MyDiner" and bool(e.get("joinable")), "a host's answer becomes a joinable game, text cleaned (%s)" % e.get("name"))
	var old := LanTransport.ANSWER + JSON.stringify({"port": 24680, "version": "0.0.1", "proto": Net.PROTOCOL})
	var e2 := LanTransport.parse_answer(old, "192.168.1.8")
	check(not bool(e2.get("joinable", true)) and "0.0.1" in String(e2.get("why", "")), "another version is listed but can't be joined (%s)" % e2.get("why", ""))
	var full := LanTransport.parse_answer(LanTransport.ANSWER + JSON.stringify({"port": 1, "players": 6, "max": 6, "version": Net.build_version(), "proto": Net.PROTOCOL}), "1.1.1.1")
	check(String(full.get("why", "")) == "Full", "a full game says so")
	for bad in ["", "hello", LanTransport.ANSWER + "{", LanTransport.ANSWER + "[1,2]", LanTransport.ANSWER + JSON.stringify({"port": "x"}), LanTransport.ANSWER + JSON.stringify({"port": 70000})]:
		check(LanTransport.parse_answer(bad, "1.2.3.4").is_empty(), "junk is ignored: %s" % bad.left(30).c_escape())
	var long := LanTransport.parse_answer(LanTransport.ANSWER + JSON.stringify({"port": 5, "name": "x".repeat(500), "players": 1e30}), "1.2.3.4")
	check(String(long.get("name", "")).length() <= 32 and int(long.get("players", 0)) <= 99, "and huge values are cut down")
