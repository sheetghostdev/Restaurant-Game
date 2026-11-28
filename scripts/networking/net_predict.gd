class_name NetPredict
extends RefCounted
## Client side of "actions feel immediate": what this screen shows the moment
## one of its own players presses a button, before the host has answered.
##
## Every press gets feedback at once: a sound, a little squash, the working
## pose. The simple, common moves are also shown straight away by moving the
## real item (never a copy, so nothing can ever be in two places or doubled):
##   * picking up a loose item, or the item sitting on a counter,
##   * putting what you hold on an empty counter,
##   * dropping what you hold on the floor.
## While an item is predicted, positions for it from the host are held back
## (only the newest is kept). The host answers each press it acts on
## (`answered`); then, or after a timeout if it never acts, the item goes
## wherever the host last said it is. If the host did the same thing, that
## is where it already is.

## How long past the round trip to wait for the host before giving up on a
## prediction: the host's own 150 ms press buffer plus a state flush.
const MARGIN_MS := 320

var net: Node
var _items := {}          ## item -> {from, auth (Dictionary or null), seq, player, until, target}
var _sounds: Array = []   ## [name, Vector3, until msec]: predicted sounds the host will echo


func _now() -> int:
	return Time.get_ticks_msec()


func clear() -> void:
	_items.clear()
	_sounds.clear()


func is_predicted(it: Node) -> bool:
	return _items.has(it)


## Replicator: the host says where a predicted item is. Kept until the
## prediction is settled. Returns true if it was held back.
func hold_location(it: Node, loc: Dictionary) -> bool:
	if not _items.has(it):
		return false
	_items[it]["auth"] = loc
	return true


## A sound the host will also send: the echo is skipped (`_s_sfx`).
func take_echo(sname: StringName, pos: Vector3) -> bool:
	var now := _now()
	for i in range(_sounds.size() - 1, -1, -1):
		var s: Array = _sounds[i]
		if int(s[2]) < now:
			_sounds.remove_at(i)
		elif StringName(s[0]) == sname and (s[1] as Vector3).distance_to(pos) < 1.6:
			_sounds.remove_at(i)
			return true
	return false


func _sound(sname: StringName, pos: Vector3, rtt_ms: float, vol := 0.0) -> void:
	Audio.play_at(sname, pos, vol, 1.0, true)
	_sounds.push_back([sname, pos, _now() + int(rtt_ms) + MARGIN_MS + 200])


## A press by local player `p` (verb GameConst.Verb.GRAB / USE, or
## InteractionSystem.VERB_ALT), aimed at what was highlighted. Returns what
## was shown: "" (feedback only) or "pickup" / "putdown" / "drop".
func on_press(w: GameWorld, p: PlayerCharacter, verb: int, seq: int, rtt_ms: float) -> String:
	var sys := w.interaction
	var hint := sys.hint_for(p)
	var t := sys.target_of(p)
	var label := ""
	p.rig.squash(0.35)
	if verb == GameConst.Verb.GRAB:
		label = String(hint.get("grab", ""))
		var shown := _predict_grab(w, p, t, hint, seq, rtt_ms)
		if shown == "" and label != "" and not hint.get("grab_blocked", false):
			Audio.play_at(&"ui_hover", p.global_position, -10.0, 1.2, true)
		elif shown == "" and hint.get("grab_blocked", false):
			Audio.play_at(&"error", p.global_position, -10.0, 1.0, true)
		return shown
	if verb == GameConst.Verb.USE:
		label = String(hint.get("use", ""))
		if label != "" and not hint.get("use_blocked", false):
			# The working pose straight away; the host keeps it going.
			var q: Dictionary = sys._query(t, p, GameConst.Verb.USE) if t else {}
			if q.has("anim"):
				p.play_action(int(q["anim"]), 0.35)
			else:
				p.play_action(CharacterRig.Anim.CHOP if hint.get("use_hold", false) else CharacterRig.Anim.WAVE, 0.25)
			Audio.play_at(&"ui_hover", p.global_position, -12.0, 0.9, true)
		return ""
	# ALT: a toss or a ping. The host makes the item fly; show the swing.
	p.play_action(CharacterRig.Anim.WAVE, 0.2)
	Audio.play_at(&"toss" if p.held() else &"ui_hover", p.global_position, -10.0, 1.15, true)  # hook: W1
	return ""


func _predict_grab(w: GameWorld, p: PlayerCharacter, t: Node, hint: Dictionary, seq: int, rtt_ms: float) -> String:
	if p.carried_fixture or hint.get("grab_blocked", false) or hint.get("grab_danger", false):
		return ""
	var held := p.held()
	if held is PackageItem:
		return ""
	var label := String(hint.get("grab", ""))
	if held == null:
		var it: Item = null
		if t is Item and (t as Item).is_loose() and label.begins_with("Pick up"):
			it = t
		elif t is Fixture:
			var s := (t as Fixture).primary_slot()
			if s and s.item and label == "Pick up %s" % s.item.display_name() and Interact.grab_slot_query(p, s).get("label", "") == label:
				it = s.item
		if it == null or _items.has(it):
			return ""
		_track(it, p, seq, t, rtt_ms)
		p.hold(it)
		_sound(&"drop_heavy" if it.is_heavy() else &"pickup", (t as Node3D).global_position, rtt_ms)
		return "pickup"
	if _items.has(held):
		return ""
	if t is Fixture and label == "Put down":
		var s := (t as Fixture).primary_slot()
		if s == null or not s.can_hold(held) or Interact.grab_slot_query(p, s).get("label", "") != label:
			return ""
		_track(held, p, seq, t, rtt_ms)
		s.put(p.take_held())
		held.bump()
		_sound(&"drop_heavy" if held.is_heavy() else &"putdown", s.global_position, rtt_ms)
		return "putdown"
	if t == null and label == "Drop":
		var spot := w.interaction.find_drop_spot(p.global_position, p.facing_dir(), held.is_heavy())
		if spot == Vector3.INF:
			return ""
		_track(held, p, seq, null, rtt_ms)
		p.take_held()
		held.place_on_floor(spot, p.rotation.y)
		held.bump()
		_sound(&"drop_heavy" if held.is_heavy() else &"putdown", spot, rtt_ms)
		return "drop"
	return ""


func _track(it: Item, p: PlayerCharacter, seq: int, target: Node, rtt_ms: float) -> void:
	_items[it] = {
		"from": it.get_location(),
		"auth": null,
		"seq": seq,
		"player": p.net_id,
		"target": int(target.get("net_id")) if target and target.get("net_id") != null else 0,
		"until": _now() + int(rtt_ms) + MARGIN_MS,
	}


## The host acted on a press of player `net_id` (its sequence number `seq`).
func answered(net_id: int, seq: int) -> void:
	for it in _items.keys():
		var r: Dictionary = _items[it]
		if int(r["player"]) == net_id and int(r["seq"]) <= seq:
			_settle(it)


## Every frame: predictions the host never confirmed in time are settled.
func tick() -> void:
	if _items.is_empty():
		return
	var now := _now()
	for it in _items.keys():
		if not is_instance_valid(it) or now >= int(_items[it]["until"]):
			_settle(it)


## Puts the item where the host last said it is: its old place if the host
## never moved it, else the newest position (which, when the host did the
## same thing, is where it already is).
func _settle(it: Variant) -> void:
	var r: Dictionary = _items.get(it, {})
	_items.erase(it)
	if r.is_empty() or not is_instance_valid(it):
		return
	var item := it as Item
	if item.is_queued_for_deletion() or item.world == null:
		return
	var loc: Dictionary = r["auth"] if r["auth"] != null else r["from"]
	if loc == item.get_location():
		return
	var was_held := item.holder()
	item.set_location(loc)
	if was_held and was_held.has_method("on_item_removed") and item.holder() != was_held:
		was_held.on_item_removed(item)
	var now_held := item.holder()
	if now_held and now_held is PlayerCharacter:
		(now_held as PlayerCharacter).held_changed.emit()
