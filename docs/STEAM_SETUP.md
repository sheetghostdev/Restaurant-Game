# Steam setup

Online play goes through Steam, with the home network (LAN) as the
fallback. The Steam code is in `scripts/networking/transport_steam.gd`. It
switches itself on only when GodotSteam is installed and Steam starts, so
the game runs without it. That code has **never run against real Steam**:
it was written against GodotSteam's documented API and tested only with a
stand-in (`tests/net_transport_test.gd`). This page covers what to install,
how to test it, and what to check.

## 1. What to download

You need two downloads from GodotSteam (godotsteam.com, "Downloads", or the
GodotSteam repositories):

1. **GodotSteam GDExtension.** This is the plugin version, not the
   precompiled editor. It provides the `Steam` singleton. Take the newest
   release that says it supports Godot 4.7, or a Godot 4.x minimum at or
   below 4.7.
2. **GodotSteam MultiplayerPeer GDExtension.** This provides the
   `SteamMultiplayerPeer` class (Steam's relayed connections, so no IP
   addresses or port forwarding). Take the release made for the same
   GodotSteam version as download 1.

   Do not use the unrelated "expressobits steam-multiplayer-peer" plugin.
   Its functions are different (`create_lobby` / `connect_lobby`).

The code also has to parse on Godot 4.3. That only matters for the game's
own scripts. The extensions only need to load in the editor and engine you
ship with (4.7).

## 2. Where the files go

```
res://
  addons/godotsteam/...                    (download 1, as it unpacks)
  addons/godotsteam_multiplayer_peer/...   (download 2, as it unpacks; the
                                            folder name may differ)
  steam_appid.txt                          (development only, see below)
```

* Unzip each download into the project root. The zip already contains its
  `addons/...` folder with a `.gdextension` file and the libraries for each
  platform, including Steam's own `steam_api64.dll` / `libsteam_api.so` /
  `libsteam_api.dylib`.
* Restart the editor. In the script editor's help search, look for the
  `Steam` and `SteamMultiplayerPeer` classes. If both appear, the extensions
  have loaded.
* Do **not** add `Steam` as an autoload. GodotSteam registers the singleton
  itself, and the game finds it with `Engine.has_singleton("Steam")`.

**App id.** For testing, create `steam_appid.txt` in the project root, and
next to an exported game's executable, containing just:

```
480
```

480 is Valve's public test app ("Spacewar"). Both test accounts can use it
without owning anything. When the game has its own app id, put that number
in the file instead, and remove the file from shipped builds (Steam provides
the id when it launches the game). The game calls `steamInitEx()` with no
arguments, so the id comes from this file or from Steam.

**Exporting.** Each export preset must include the GodotSteam libraries.
The `.gdextension` files list them, so they are normally copied
automatically. After exporting, check that `steam_api64.dll` (Windows) or
`libsteam_api.so` (Linux) is next to the executable.

## 3. Testing an invite between two accounts

Steam allows one signed-in account per computer, so you need **two
computers** and **two Steam accounts that are friends**. Both computers need
the same build of the game, with `steam_appid.txt` (480) next to the
executable, and Steam running and signed in.

1. **Computer A (host):** start the game. On the title screen choose **Host
   Online Game**. The lobby screen should now list three Steam choices.
   (If it says "Steam isn't running, so friends can join over your home
   network instead", Steam did not start: see section 5.)
2. Choose **Steam: friends can join**, then **Continue**, then pick or open
   a restaurant.
3. Press Esc to open the pause menu. Under "Who's here" it should say
   "Steam friends can join from your friends list, or press Invite friends",
   and show an **Invite friends (Steam)** button.
4. Press **Invite friends (Steam)**. The Steam overlay opens its invite
   dialog. Invite account B. (The overlay needs the game started by Steam,
   or with the overlay allowed for it. On Linux, add the exported game to
   Steam as a non-Steam game and start it from there.)
5. **Computer B:** accept the invitation in Steam chat.
   * If the game is already running, it leaves whatever it is doing and
     joins. (Steam sends `join_requested`.)
   * If the game is not running, Steam starts it with `+connect_lobby
     <id>`, and it joins straight away.
6. Check: B arrives in A's restaurant, both see two players, and A's pause
   menu lists B.
7. Also try **joining from the friends list.** On B, quit to the title.
   In Steam's friends list, right-click A and choose "Join Game". The game
   should join (`join_requested`, or `join_game_requested` through the rich
   presence `connect` key).
8. Also try **the Join screen.** On B, choose **Join Online Game**. A's
   game should appear in the list (as "restaurant · friend name", with
   "Steam" at the end of its line) within about 5 seconds. Pick it.
9. **Invite only.** Host with **Steam: only people I invite**. B should
   *not* see the game in the Join list or be able to "Join Game" from the
   friends list, but should be able to join through an invite.
10. **Public.** Host with **Steam: anyone can join**. Any account running
    the game should see it in the Join list. (With app 480, other
    developers' Spacewar lobbies are filtered out by the `game` lobby key.)
11. **Rejoin.** While B is in A's game, unplug B's network cable for 15
    seconds. B's title screen should say "Lost the connection to the host."
    and offer **Rejoin**. Pressing it should get B back into the same lobby.

The same steps with **Home network** (both computers on one router) test
the LAN path across machines, which also could not be tested here (see
section 5).

## 4. Every GodotSteam call and signal the game relies on

Check these against the GodotSteam version you install. Names and argument
orders change between GodotSteam versions, and the code calls them by name
(`call`, `connect`), so a mismatch does not fail when the game loads. It
shows up as Steam silently not working, or an error in the log.

**`Steam` singleton: functions**

| Call | Used for | Assumed shape |
|---|---|---|
| `steamInitEx()` | start Steam | returns `{"status": int, "verbal": String}`; status `0` = OK |
| `steamInit()` | fallback when `steamInitEx` is missing | returns `bool`, or a Dictionary with status `1` = OK (older builds) |
| `isSteamRunning()` | double check | `bool` |
| `run_callbacks()` | every frame (callbacks are not embedded) | |
| `getAppID()` | match friends playing this game | `int` |
| `getSteamID()` | own id (never join our own lobby) | `int` |
| `getPersonaName()` | own Steam name | `String` |
| `createLobby(type, max_members)` | host | type: 0 private / 1 friends only / 2 public; max = 6 machines |
| `setLobbyJoinable(lobby, true)` | host | |
| `setLobbyData(lobby, key, value)` | host: `game`=`mise_en_chaos`, `host_id`, `name`, `place`, `host`, `version`, `players`, `max`, `proto`, `open` | values are Strings |
| `getLobbyData(lobby, key)` | read the above | `String` ("" when missing) |
| `getLobbyOwner(lobby)` | joining: the host's Steam id | `int` |
| `joinLobby(lobby)` | join | answer arrives as `lobby_joined` |
| `leaveLobby(lobby)` | leave | |
| `activateGameOverlayInviteDialog(lobby)` | the Invite button | |
| `setRichPresence("connect", "+connect_lobby <id>")`, `setRichPresence("status", ...)` | "Join Game" from the friends list | |
| `clearRichPresence()` | on leaving | |
| `getFriendCount(4)` | friends list (4 = `FRIEND_FLAG_IMMEDIATE`) | `int` |
| `getFriendByIndex(i, 4)` | friends list | `int` Steam id |
| `getFriendGamePlayed(id)` | a friend in this game, in a lobby | Dictionary with `"id"` (app id) and `"lobby"` (lobby id); empty when not playing |
| `getFriendPersonaName(id)` | friend's name | `String` |
| `requestLobbyData(lobby)` | details of a friend's lobby | answer arrives as `lobby_data_update` |
| `addRequestLobbyListStringFilter("game", "mise_en_chaos", 0)` | public lobbies of this game only | 0 = equal |
| `requestLobbyList()` | public lobbies | answer arrives as `lobby_match_list` |

**`Steam` singleton: signals**

| Signal | Assumed arguments | Used for |
|---|---|---|
| `lobby_created` | `(connect: int, lobby_id: int)`; `connect == 1` is OK | the host's lobby is ready |
| `lobby_joined` | `(lobby: int, permissions: int, locked: bool, response: int)`; `response == 1` is success; 2 gone, 3 not allowed, 4 full, 6 blocked, 9 banned, 11 already in a lobby | joining |
| `join_requested` | `(lobby_id: int, friend_id: int)` | an invite accepted / Join Game while running |
| `join_game_requested` | `(user_id: int, connect: String)` | rich-presence join ("+connect_lobby N") |
| `lobby_data_update` | `(success: int, lobby_id: int, member_id: int)`; lobby data when `member_id == lobby_id` | friends' lobby details |
| `lobby_match_list` | `(lobbies: Array)` of lobby ids | public lobbies |

**`SteamMultiplayerPeer` class**

| Call | Used for | Assumed shape |
|---|---|---|
| `ClassDB.instantiate("SteamMultiplayerPeer")` | one per session | a `MultiplayerPeer` |
| `create_host(0)` | hosting, virtual port 0 | returns `OK` |
| `create_client(host_steam_id, 0)` | joining the lobby owner | returns `OK` |

Godot's own multiplayer runs on top of it unchanged: `peer_connected`,
`connected_to_server`, `get_unique_id()`, `disconnect_peer()`, `close()`.

**Command line:** Steam starts the game with `+connect_lobby <id>`. It is
read from `OS.get_cmdline_args()` (not the user arguments after `--`).

## 5. Not tested here

Be clear on what has and hasn't been checked. None of the following could
be run in the development environment:

- [ ] Any of it with real Steam: the extensions loading, `steamInitEx`,
      lobbies, invites, the overlay, joining from the friends list,
      `+connect_lobby` at start-up, public lobby lists, rich presence.
- [ ] `SteamMultiplayerPeer` carrying the game: the handshake, replication,
      kicks, the host closing the game, and a dropped Steam connection
      (rejoin), all of which work over ENet in the tests.
- [ ] Whether `getFriendGamePlayed` really returns the friend's lobby id
      under the key `"lobby"` in the installed GodotSteam version.
- [ ] Whether lobby data written right after `lobby_created` is visible
      to friends straight away. They refresh every 5 seconds.
- [ ] The overlay invite dialog on Linux, Windows and the Steam Deck.
- [ ] LAN discovery between two computers on a real home network. It was
      tested only with two games on one computer, where the answer comes
      back through 127.0.0.1. Broadcasts to 255.255.255.255 and to each
      x.y.z.255 subnet are sent, but routers, Wi-Fi isolation ("guest"
      networks) and firewalls can block them. Allow the game through the
      firewall on UDP ports 24680 (game) and 25680 (discovery).
- [ ] Real latency and packet loss. The 150 ms tests use the built-in
      simulator (`--net-lag=150 --net-jitter=30 --net-loss=2`), which
      delays and drops packets inside the game, not on the network.

If Steam doesn't come on, start the game from a terminal and look for a
line starting `Steam: steamInitEx said`: it shows Steam's own reason.
