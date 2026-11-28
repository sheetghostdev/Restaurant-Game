class_name CharacterMoves
extends RefCounted
## Connects people to their rig: what kind of thing a hand holds (each has
## its own carrying pose), the players' one-off moves (toss, catch, ping)
## and players' cosmetics, which every screen must see.
##
## Cosmetics travel with the player's replicated state ("cos"). The machine
## that owns a player reads them from its own profile; an online client sends
## its picks to the host with the "set_cosmetics" request.

const REQUEST := "set_cosmetics"


## Which carrying pose fits what is held.
static func held_kind(it: Node, fixture: Node = null) -> StringName:
	if fixture != null:
		return &"fixture"
	if it == null:
		return &""
	if it is DishItem:
		return &"plate" if (it as DishItem).is_single() else &"stack"
	if it is CrateItem:
		return &"crate"
	if it is ToolItem:
		return &"mop" if (it as Item).def_id == &"mop" else &"tool"
	if it is Item and (it as Item).is_heavy():
		return &"heavy"
	return &"light"


## Called once per player when it enters the game: animations for tosses,
## catches and pings, and cosmetics (sent to the host from a client).
static func watch(p: PlayerCharacter) -> void:
	register_requests()
	var w: GameWorld = p.world if p.world else GameWorld.current
	if w and w.interaction and not w.interaction.has_meta(&"v1_moves"):
		w.interaction.set_meta(&"v1_moves", true)
		w.interaction.acted.connect(func(pl: Node, target: Node, verb: int, label: String): on_acted(pl, target, verb, label))
	if Profile and not Profile.has_meta(&"v1_moves"):
		Profile.set_meta(&"v1_moves", true)
		Profile.changed.connect(func(): CharacterMoves._profile_changed())
	send_mine(p)


static func on_acted(pl: Node, target: Node, verb: int, label: String) -> void:
	var p := pl as PlayerCharacter
	if p == null or verb != InteractionSystem.VERB_ALT:
		return
	if label == "Ping":
		p.play_action(CharacterRig.Anim.PING, 0.45)
	elif label != "Rotate":
		p.play_action(CharacterRig.Anim.TOSS, 0.4)
		if target is PlayerCharacter:
			(target as PlayerCharacter).play_action(CharacterRig.Anim.CATCH, 0.35)


static func _profile_changed() -> void:
	var w := GameWorld.current
	if w == null:
		return
	for p in w.players():
		var pc := p as PlayerCharacter
		if pc.peer_id == Net.my_id():
			pc._build_look()
			send_mine(pc)
			pc.mark_dirty()


# -----------------------------------------------------------------------------
# Cosmetics
# -----------------------------------------------------------------------------

## A player's picks {"hat", "apron", "badge"} ("" = never picked: the classic
## look). Players on this machine read the profile; others use what the host
## replicated.
static func cosmetics_of(p: PlayerCharacter) -> Dictionary:
	if p.peer_id == Net.my_id():
		return local_picks(local_slot(p))
	return p.get_meta(&"cos", {})


## This machine's profile picks for local player `slot`.
static func local_picks(slot: int) -> Dictionary:
	var out := {}
	if Profile == null:
		return out
	var raw: Dictionary = (Profile.data.get("choices", {}) as Dictionary).get(str(slot), {})
	for k in Profile.KINDS:
		if raw.has(k):
			out[k] = String(Profile.choice(slot, k))
	return out


## Which of this machine's players `p` is (0 = the first one here).
static func local_slot(p: PlayerCharacter) -> int:
	var w: GameWorld = p.world if p.world else GameWorld.current
	if w == null:
		return p.player_index
	var mine := []
	for q in w.players():
		if (q as PlayerCharacter).peer_id == p.peer_id:
			mine.push_back((q as PlayerCharacter).player_index)
	mine.sort()
	var i := mine.find(p.player_index)
	return i if i >= 0 else p.player_index


## From a replicated state: the picks of a player owned by another machine.
static func read_state(p: PlayerCharacter, d: Dictionary) -> void:
	if d.has("cos") and d["cos"] is Dictionary and p.peer_id != Net.my_id():
		p.set_meta(&"cos", clean(d["cos"]))


## Only known cosmetics of the right kind get through.
static func clean(d: Dictionary) -> Dictionary:
	var out := {}
	for k in Profile.KINDS:
		var id := StringName(String(d.get(k, "")))
		if id != &"" and Profile.COSMETICS.has(id) and String(Profile.COSMETICS[id]["kind"]) == k:
			out[k] = String(id)
	return out


static func register_requests() -> void:
	if Net.has_request(REQUEST):
		return
	Net.register_request(REQUEST, func(args: Array, from_peer: int): CharacterMoves._on_set_cosmetics(args, from_peer), {"args": [TYPE_INT, TYPE_STRING, TYPE_STRING, TYPE_STRING]})


## Host: a client's player shows its owner's picks to everyone.
static func _on_set_cosmetics(args: Array, from_peer: int) -> void:
	var w := GameWorld.current
	if w == null:
		return
	var p := w.get_entity(int(args[0])) as PlayerCharacter
	if p == null or p.peer_id != from_peer:
		return
	p.set_meta(&"cos", clean({"hat": args[1], "apron": args[2], "badge": args[3]}))
	p._build_look()
	p.mark_dirty()


## An online client tells the host what its own players wear.
static func send_mine(p: PlayerCharacter) -> void:
	if Net.is_authority() or p.peer_id != Net.my_id() or p.net_id == 0:
		return
	var c := cosmetics_of(p)
	Net.request(REQUEST, [p.net_id, String(c.get("hat", "")), String(c.get("apron", "")), String(c.get("badge", ""))])
