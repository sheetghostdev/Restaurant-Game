class_name InteractionSystem
extends Node
## Resolves what each player is targeting and turns button presses into
## interactions, under rules meant to make the controls feel fair:
##
## 1. A press acts on the target that was highlighted when it was made (the
##    one drawn last frame), never on something picked a moment later.
## 2. A GRAB or USE press that can't do anything yet waits up to 150 ms for a
##    target to become valid (walking up to a counter), then falls back.
## 3. Targeting is stable: the one you face wins, and the current target keeps
##    a margin, so standing between two counters never flickers.
## 4. Nothing is reachable through a wall.
## 5. Putting something down never destroys it: the floor drop searches out
##    to the nearest free spot.
## 6. The bin needs a deliberate hold (and says what it will throw away); a
##    buffered press or a toss never goes in it.
## 7. Hold-to-work locks onto its station while the button is held, so a bump
##    doesn't move the work elsewhere; the progress itself lives on the
##    station or the item and is never reset by letting go.
##
## Runs for every player on the authority. On clients it only computes targets
## for local players (for highlights and hints) and forwards button edges to
## the server.

## Something happened: `verb` is GameConst.Verb.GRAB / USE, or VERB_ALT.
signal acted(player: Node, target: Node, verb: int, label: String)

const VERB_ALT := 2
const REACH := 1.5
const PROBE := 0.72
const LIFT_TIME := 0.4
const BUFFER_TIME := 0.15
## The current target keeps this much of a scoring margin (metres of probe
## distance): about 6 degrees of turning between two counters side by side.
const STICKY := 0.18
## A hold-USE lock survives being pushed this far past normal reach.
const LOCK_SLACK := 0.45
## Below this speed a player counts as standing still: a press with nothing
## valid to do falls back at once rather than waiting for the buffer.
const STILL_SPEED := 0.35
const BIN_HOLD := 0.35
const PING_COOLDOWN := 0.35
## Toggle mode: the second press that confirms the bin must come in this window.
const CONFIRM_MIN := 0.2
const CONFIRM_MAX := 1.5
## Network seam: how far past reach a client's highlighted target may be
## (the host sees the client a few frames late).
const CLAIM_SLACK := 0.6

var world: GameWorld
var _targets := {}        ## player -> Node: the highlighted target (what presses act on)
var _hints := {}          ## player -> Dictionary
var _highlighted := {}    ## Node -> Color
var _use_target := {}     ## player -> Node (locked hold-USE target)
var _use_latched := {}    ## player -> Node (toggle mode: working without holding)
var _lift_started := {}   ## player -> bool
var _press_took := {}     ## player -> {item, slot}: what this GRAB press picked up off a fixture
var _last_pos := {}       ## player -> position last physics frame (stack wobble)
var _pending := {}        ## player -> {verb -> seconds waiting}
var _bin := {}            ## player -> {target, t}: a bin hold in progress
var _confirm := {}        ## player -> {target, at}: toggle-mode bin confirmation
var _toss := {}           ## player -> Dictionary: the toss plan shown in the hint
var _ping_t := {}         ## player -> game time of the last ping
var _nudge := {}          ## player -> game time of the last "hold to throw away" reminder
var _clock := 0.0         ## game seconds (physics), so windows don't depend on frame rate

## Chance per second of a tall dirty pile toppling while walking, times the
## square of how many dishes it holds over DishItem.SAFE_STACK.
const TOPPLE_RATE := 0.006
## Its own dice, so tests can seed them (`rng.seed = n`) and never flake.
var rng := RandomNumberGenerator.new()


func _ready() -> void:
	world = owner as GameWorld if owner is GameWorld else get_parent().get_parent() as GameWorld


func target_of(p: Node) -> Node:
	var t = _targets.get(p)
	return t if is_instance_valid(t) else null


func hint_for(p: Node) -> Dictionary:
	var h: Dictionary = _hints.get(p, {})
	var t = h.get("target")
	if t != null and (not is_instance_valid(t) or not (t as Node).is_inside_tree()):
		# Gone since the last physics frame (despawned): don't hand it out.
		h = h.duplicate()
		h.erase("target")
	return h


## Network seam: the id of the target `p` has highlighted right now (clients
## send this with a press so the host acts on the same thing).
func hinted_target_id(p: Node) -> int:
	var t := target_of(p)
	return int(t.get("net_id")) if t and t.get("net_id") != null else 0


func _physics_process(delta: float) -> void:
	if world == null or world.grid == null:
		return
	_clock += delta
	var auth := Net.is_authority()
	var wanted := {}
	for p in world.players():
		if not auth and not p.is_local():
			continue
		if not auth:
			# Prediction seam: remember what the press was aimed at.
			if p.grab_pressed or p.use_pressed or p.alt_pressed:
				p.press_target_id = hinted_target_id(p)
			Net.send_buttons(p)
		else:
			_process_actions(p, delta)
			_check_stack(p, delta)
		var t := find_target(p)
		_targets[p] = t
		if p.is_local():
			# Only this screen shows hints; a remote player's toss is
			# planned when they press (their own screen shows theirs).
			_toss[p] = Toss.plan(self, p) if p.held() and p.carried_fixture == null else {}
			_hints[p] = _build_hint(p, t)
		p.grab_pressed = false
		p.use_pressed = false
		p.alt_pressed = false
		p.grab_released = false
		if p.is_local() and t:
			wanted[t] = p.actor_color()
	for p in _targets.keys():
		if not is_instance_valid(p):
			_forget(p)
	_update_highlights(wanted)


func _forget(p: Variant) -> void:
	for d in [_targets, _hints, _use_target, _use_latched, _lift_started, _press_took, _last_pos, _pending, _bin, _confirm, _toss, _ping_t, _nudge]:
		d.erase(p)


# -----------------------------------------------------------------------------
# Targeting
# -----------------------------------------------------------------------------

func find_target(p: Node) -> Node:
	# Working: stay on the station (rule 7), however you get bumped.
	var lock: Node = _use_target.get(p)
	if lock and is_instance_valid(lock) and (p.in_use or _use_latched.has(p)) and can_reach(p, lock, LOCK_SLACK):
		return lock
	var b: Dictionary = _bin.get(p, {})
	if not b.is_empty() and is_instance_valid(b["target"]) and can_reach(p, b["target"], 0.2):
		return b["target"]
	var pos: Vector3 = p.global_position
	var fwd: Vector3 = p.facing_dir()
	var held: Item = p.held()
	var prev := target_of(p)
	var best: Node = null
	var best_score := INF
	for cand in _candidates(p, pos):
		var score := _score(p, cand, pos, fwd, held)
		if score == INF:
			continue
		if cand == prev:
			score -= STICKY
		if score < best_score:
			best_score = score
			best = cand
	return best


## Lower is better; INF = out of reach, behind you or through a wall.
func _score(p: Node, cand: Node, pos: Vector3, fwd: Vector3, held: Item) -> float:
	var tp: Vector3 = _target_point(cand)
	var to := Vector3(tp.x - pos.x, 0, tp.z - pos.z)
	var dist := to.length()
	if dist > REACH + (0.35 if cand is Fixture else 0.0):
		return INF
	if dist > 0.25 and fwd.dot(to / dist) < -0.05:
		return INF
	# No reaching through walls to whatever is on the other side.
	if world.grid.line_crosses_wall(pos, _reach_point(cand, pos)):
		return INF
	var probe := pos + fwd * PROBE
	var score := Vector2(tp.x - probe.x, tp.z - probe.z).length()
	var g := _query(cand, p, GameConst.Verb.GRAB)
	var u := _query(cand, p, GameConst.Verb.USE)
	if g.is_empty() and u.is_empty():
		score += 0.9
	elif held and not g.is_empty():
		if is_destructive(cand, p):
			# The bin only wins when it is plainly the thing you face.
			score += 0.3
		else:
			score -= 0.25
	if cand is Item:
		score -= 0.12   # small things on the floor are easy to miss
	return score


## Can `p` act on `t` from where they stand (reach, not behind, no wall)?
func can_reach(p: Node, t: Node, slack := 0.0) -> bool:
	if t == null or not is_instance_valid(t) or not t.is_inside_tree():
		return false
	if t is Fixture and (t as Fixture).lifted:
		return false
	if t is Item and not (t as Item).is_loose():
		return false   # picked up (or put away) since: never snatch it from a hand
	var pos: Vector3 = p.global_position
	var tp: Vector3 = _target_point(t)
	var to := Vector3(tp.x - pos.x, 0, tp.z - pos.z)
	if to.length() > REACH + (0.35 if t is Fixture else 0.0) + slack:
		return false
	return not world.grid.line_crosses_wall(pos, _reach_point(t, pos))


func _candidates(p: Node, pos: Vector3) -> Array:
	var out := []
	var c := GameConst.world_to_cell(pos)
	for dx in range(-2, 3):
		for dz in range(-2, 3):
			var f := world.grid.fixture_at(c + Vector2i(dx, dz))
			if f and not f.lifted and not out.has(f):
				out.push_back(f)
	for it in world.items_root.get_children():
		if it is Item and (it as Item).global_position.distance_squared_to(pos) < 4.0:
			out.push_back(it)
	for n in get_tree().get_nodes_in_group(&"interactables"):
		if n is Node3D and (n as Node3D).global_position.distance_squared_to(pos) < 6.0:
			out.push_back(n)
	return out


## Walking with a tall dirty pile: the higher it is, the likelier it falls.
func _check_stack(p: PlayerCharacter, delta: float) -> void:
	var last: Vector3 = _last_pos.get(p, p.global_position)
	_last_pos[p] = p.global_position
	var pile := p.held() as DishItem
	if pile == null or pile.topple_risk() <= 0.0 or delta <= 0.0:
		return
	var speed := Vector2(p.global_position.x - last.x, p.global_position.z - last.z).length() / delta
	if speed < 0.6:
		return
	var over := pile.count() - DishItem.SAFE_STACK
	var rate := TOPPLE_RATE * over * over * (2.0 if speed > PlayerCharacter.WALK_SPEED + 0.5 else 1.0)
	if rng.randf() < rate * delta:
		world.disasters.topple_dishes(p, pile)


## The point of a candidate the player's hand has to reach: for a fixture the
## middle of the side facing the player, so a counter set against a wall is
## still reachable from its own room.
func _reach_point(n: Node, from: Vector3) -> Vector3:
	var tp := _target_point(n)
	if n is Fixture:
		var to := Vector3(from.x - tp.x, 0, from.z - tp.z)
		if to.length() > 0.001:
			tp += to.normalized() * 0.4
	return tp


func _target_point(n: Node) -> Vector3:
	if n.has_method("target_point"):
		return n.target_point()
	return (n as Node3D).global_position


func _query(t: Node, p: Node, verb: int) -> Dictionary:
	if t == null or not is_instance_valid(t):
		return {}
	if t is Item:
		if verb == GameConst.Verb.GRAB:
			return Interact.grab_item_query(p, t)
		return (t as Item).use_query(p)
	if t.has_method("interact_query"):
		return t.interact_query(p, verb)
	return {}


## Would GRAB on `t` destroy something of value that `p` holds (the bin)?
func is_destructive(t: Node, p: Node) -> bool:
	if not (t is Fixture) or (t as Fixture).get_component("TrashBin") == null:
		return false
	var it: Item = p.held()
	if it == null or it is TrashItem:
		return false
	if it is CrateItem:
		return (it as CrateItem).count > 0 and not it.spoiled
	if it is DishItem:
		return not (it as DishItem).contents.is_empty()
	if it is FoodItem:
		return not it.spoiled
	return true


# -----------------------------------------------------------------------------
# Actions (authority)
# -----------------------------------------------------------------------------

## The target a press acts on: what the player saw highlighted. For a remote
## player that is the id their client sent with the press, if it still makes
## sense from here; otherwise what the host had highlighted for them.
func _press_target(p: PlayerCharacter) -> Node:
	if not p.is_local() and p.press_target_id != 0:
		if p.press_target_id < 0:   # hook: N2 (the client had nothing highlighted)
			return null
		var c := world.get_entity(p.press_target_id)
		if c and can_reach(p, c, CLAIM_SLACK):
			return c
	var t := target_of(p)
	if t and not can_reach(p, t, 0.3):
		return null
	return t


func _still(p: PlayerCharacter) -> bool:
	return p.input_move.length() < 0.1 and Vector2(p.velocity.x, p.velocity.z).length() < STILL_SPEED


func _process_actions(p: PlayerCharacter, delta: float) -> void:
	var t := _press_target(p)
	var held := p.held()
	var calm := world.is_calm()
	var pend: Dictionary = _pending.get(p, {})
	_pending[p] = pend
	# --- Carrying a fixture (build mode) ---
	if p.carried_fixture:
		if p.alt_pressed:
			world.build.rotate_carried(p)
			acted.emit(p, p.carried_fixture, VERB_ALT, "Rotate")
		if p.grab_pressed:
			pend[GameConst.Verb.GRAB] = 0.0
		if pend.has(GameConst.Verb.GRAB):
			var f := p.carried_fixture
			if world.build.can_place_at(world.build.placement_cell(p), f.def, f):
				world.build.try_place_carried(p)
				pend.erase(GameConst.Verb.GRAB)
				acted.emit(p, f, GameConst.Verb.GRAB, "Place")
			elif _expired(p, pend, GameConst.Verb.GRAB, delta):
				world.build.try_place_carried(p)   # can't: says so
		pend.erase(GameConst.Verb.USE)
		return
	# --- GRAB ---
	if p.in_grab:
		p.grab_hold_time += delta
	if p.grab_pressed:
		p.grab_hold_time = 0.0
		_lift_started[p] = false
		_press_took.erase(p)
		_bin.erase(p)
		_use_latched.erase(p)
		pend[GameConst.Verb.GRAB] = 0.0
	if pend.has(GameConst.Verb.GRAB):
		var buffered: bool = pend[GameConst.Verb.GRAB] > 0.0
		if _try_grab(p, t, held, calm, buffered):
			pend.erase(GameConst.Verb.GRAB)
		elif _expired(p, pend, GameConst.Verb.GRAB, delta):
			_grab_fallback(p, t, held)
	_update_bin(p, delta)
	held = p.held()
	if p.in_grab and calm and not _lift_started.get(p, false) and p.grab_hold_time >= LIFT_TIME and t is Fixture and not _bin.has(p):
		# Holding GRAB moves the furniture, along with whatever is on it: if
		# the press picked something up off it, that goes back first.
		var took: Dictionary = _press_took.get(p, {})
		if held == null or (not took.is_empty() and took["item"] == held and took["fixture"] == t):
			_lift_started[p] = true
			if held:
				var slot: ItemSlot = took["slot"]
				if slot.can_hold(held):
					slot.put(p.take_held())
			if p.held() == null:
				world.build.try_lift(p, t)
	if not p.in_grab:
		p.grab_hold_time = 0.0
	# --- USE ---
	held = p.held()
	if held is ToolItem and p.in_use:
		world.disasters.use_tool(p, held, delta)
		pend.erase(GameConst.Verb.USE)
	else:
		_process_use(p, t, pend, delta)
	# --- ALT: toss what you hold, or ping ---
	if p.alt_pressed:
		if p.held():
			var plan: Dictionary = _toss.get(p, {})
			if not Toss.still_valid(self, p, plan):
				plan = Toss.plan(self, p)
			if Toss.perform(self, p, plan):
				acted.emit(p, plan.get("target"), VERB_ALT, String(plan.get("label", "Toss")))
		else:
			_ping(p, t)


## Standing still nothing new will come into reach, so the fallback needn't
## wait the whole buffer: just one fresh highlight (one frame).
func _expired(p: PlayerCharacter, pend: Dictionary, verb: int, delta: float) -> bool:
	var age := float(pend[verb])
	pend[verb] = age + delta
	if pend[verb] > BUFFER_TIME or (age > 0.0 and _still(p)):
		pend.erase(verb)
		return true
	return false


## Returns true when the press did something (or deliberately started a hold).
func _try_grab(p: PlayerCharacter, t: Node, held: Item, calm: bool, buffered: bool) -> bool:
	if held is PackageItem and calm and world.build.try_unpack(p):
		acted.emit(p, null, GameConst.Verb.GRAB, "Unpack")
		return true
	if t == null:
		return false
	var gq := _query(t, p, GameConst.Verb.GRAB)
	if gq.get("blocked", false):
		return false
	if not gq.is_empty():
		if is_destructive(t, p):
			# Rule 6: never from a buffered press, and only on purpose.
			if buffered:
				return false
			_start_bin(p, t)
			return true
		var from := _slot_map(t)
		if _perform(t, p, GameConst.Verb.GRAB, 0.0):
			acted.emit(p, t, GameConst.Verb.GRAB, String(gq.get("label", "")))
		if held == null and p.held() and from.has(p.held()):
			_press_took[p] = {"item": p.held(), "slot": from[p.held()], "fixture": t}
		return true
	if held == null and calm and t is Fixture and (t as Fixture).can_lift():
		# Prep or evening, empty hands, nothing to take: pick it straight up.
		_lift_started[p] = true
		if world.build.try_lift(p, t):
			acted.emit(p, t, GameConst.Verb.GRAB, "Move")
		return true
	return false


## Nothing valid came along in time: explain, or put the item on the floor.
func _grab_fallback(p: PlayerCharacter, t: Node, held: Item) -> void:
	if held == null:
		return
	if t and _query(t, p, GameConst.Verb.GRAB).get("blocked", false):
		# The hint already explains why ("Dishwasher is full"): refuse.
		_refuse(p, t)
	elif t and is_destructive(t, p):
		_remind_hold(p, t)
	elif t is Fixture and _facing_directly(p, t):
		# Facing a station that refuses the item: give feedback instead of
		# dumping it on the floor by accident.
		_refuse(p, t)
	elif _drop(p):
		acted.emit(p, null, GameConst.Verb.GRAB, "Drop")


func _start_bin(p: PlayerCharacter, t: Node) -> void:
	if Inputs.toggle_hold():
		# Toggle mode: a second press confirms (no holding needed).
		var c: Dictionary = _confirm.get(p, {})
		var now := _clock
		if not c.is_empty() and c["target"] == t and now - float(c["at"]) >= CONFIRM_MIN and now - float(c["at"]) <= CONFIRM_MAX:
			_confirm.erase(p)
			_throw_away(p, t)
		else:
			_confirm[p] = {"target": t, "at": now}
			_remind_hold(p, t)
		return
	_bin[p] = {"target": t, "t": 0.0}


func _update_bin(p: PlayerCharacter, delta: float) -> void:
	var b: Dictionary = _bin.get(p, {})
	if b.is_empty():
		return
	var t: Node = b["target"]
	if not is_instance_valid(t) or not is_destructive(t, p) or not can_reach(p, t, 0.2):
		_bin.erase(p)
		return
	if not p.in_grab:
		_bin.erase(p)
		if float(b["t"]) < BIN_HOLD:
			_remind_hold(p, t)
		return
	b["t"] = float(b["t"]) + delta
	if b["t"] >= BIN_HOLD:
		_bin.erase(p)
		_throw_away(p, t)


func _throw_away(p: PlayerCharacter, t: Node) -> void:
	var label := String(_query(t, p, GameConst.Verb.GRAB).get("label", "Throw away"))
	if _perform(t, p, GameConst.Verb.GRAB, 0.0):
		acted.emit(p, t, GameConst.Verb.GRAB, label)


## A tap on the bin does nothing but say how to really throw it away.
func _remind_hold(p: PlayerCharacter, t: Node) -> void:
	_nudge[p] = _clock
	if t is Fixture:
		(t as Fixture).bump()
	Audio.play_at(&"ui_hover", (t as Node3D).global_position, -4.0)


func _process_use(p: PlayerCharacter, t: Node, pend: Dictionary, delta: float) -> void:
	var toggle := Inputs.toggle_hold()
	if p.use_pressed:
		var latched: Node = _use_latched.get(p)
		if latched and is_instance_valid(latched) and (t == latched or t == null):
			# Toggle mode: a second tap stops the work (the progress stays).
			_use_latched.erase(p)
			_use_target.erase(p)
			pend.erase(GameConst.Verb.USE)
			return
		pend[GameConst.Verb.USE] = 0.0
	if _use_latched.has(p) and p.input_move.length() > 0.5:
		_use_latched.erase(p)    # walked away: stop working
	if pend.has(GameConst.Verb.USE):
		if _try_use(p, t, toggle, delta):
			pend.erase(GameConst.Verb.USE)
			return
		var tap := not p.in_use
		if _expired(p, pend, GameConst.Verb.USE, delta) and tap:
			if t and _query(t, p, GameConst.Verb.USE).get("blocked", false):
				_refuse(p, t)
			else:
				Audio.play_at(&"error", p.global_position, -8.0)
		return
	var working: bool = p.in_use or _use_latched.has(p)
	if not working:
		_use_target.erase(p)
		return
	var lock: Node = _use_target.get(p)
	if lock and is_instance_valid(lock) and can_reach(p, lock, LOCK_SLACK):
		if not _work(p, lock, delta):
			_use_target.erase(p)
			_use_latched.erase(p)
	elif p.in_use and t:
		# Holding USE while arriving at a station starts the work there.
		var q := _query(t, p, GameConst.Verb.USE)
		if q.get("hold", false) and not q.get("blocked", false):
			_use_target[p] = t
			_work(p, t, delta)
	else:
		_use_target.erase(p)
		_use_latched.erase(p)


func _try_use(p: PlayerCharacter, t: Node, toggle: bool, delta: float) -> bool:
	if t == null:
		return false
	var q := _query(t, p, GameConst.Verb.USE)
	if q.is_empty() or q.get("blocked", false):
		return false
	if q.get("hold", false):
		_use_target[p] = t
		if toggle:
			_use_latched[p] = t
		_work(p, t, delta)
		acted.emit(p, t, GameConst.Verb.USE, String(q.get("label", "")))
		return true
	if _perform(t, p, GameConst.Verb.USE, 0.0):
		acted.emit(p, t, GameConst.Verb.USE, String(q.get("label", "")))
	if q.has("anim"):
		p.play_action(q["anim"], 0.35)
	return true


## One frame of hold-to-work. False when there is no more work to do there.
func _work(p: PlayerCharacter, t: Node, delta: float) -> bool:
	var q := _query(t, p, GameConst.Verb.USE)
	if q.is_empty() or q.get("blocked", false) or not q.get("hold", false):
		return false
	_perform(t, p, GameConst.Verb.USE, delta)
	if q.has("anim"):
		p.play_action(q["anim"], 0.2)
	return true


func _ping(p: PlayerCharacter, t: Node) -> void:
	if _clock - float(_ping_t.get(p, -100.0)) < PING_COOLDOWN:
		return
	_ping_t[p] = _clock
	var at: Vector3 = _target_point(t) if t else p.global_position + p.facing_dir() * 1.2
	var label := String(t.display_name()) if t and t.has_method("display_name") else ""
	world.fx.ping(at, p.actor_color(), label)
	acted.emit(p, t, VERB_ALT, "Ping")


## item -> slot for everything sitting on a fixture.
func _slot_map(t: Node) -> Dictionary:
	var out := {}
	if t is Fixture:
		for sl in (t as Fixture).slots:
			if sl.item:
				out[sl.item] = sl
	return out


func _perform(t: Node, p: Node, verb: int, delta: float) -> bool:
	if t is Item:
		if verb == GameConst.Verb.GRAB:
			return Interact.grab_item_perform(p, t)
		return (t as Item).use_perform(p, delta)
	if t.has_method("interact_perform"):
		return t.interact_perform(p, verb, delta)
	return false


func _facing_directly(p: Node, t: Node3D) -> bool:
	var to: Vector3 = t.global_position - (p as Node3D).global_position
	to.y = 0
	return to.length() < 1.15 and p.facing_dir().dot(to.normalized()) > 0.6


## Feedback for an action the target won't take right now.
func _refuse(p: PlayerCharacter, t: Node) -> void:
	Audio.play_at(&"error", p.global_position, -8.0)
	if t is Fixture:
		(t as Fixture).bump()


## Drops the held item in front of the player, or as near as there's room.
func _drop(p: PlayerCharacter) -> bool:
	var it := p.held()
	if it == null:
		return false
	var spot := find_drop_spot(p.global_position, p.facing_dir(), it.is_heavy())
	if spot == Vector3.INF:
		Audio.play_at(&"error", p.global_position, -8.0)
		return false
	p.take_held()
	it.place_on_floor(spot, p.rotation.y)
	it.bump()
	it.mark_dirty()
	Audio.play_at(&"drop_heavy" if it.is_heavy() else &"putdown", spot)
	return true


## Puts whatever `p` holds down somewhere it can be picked up again: the floor
## nearby, else a free surface, else at their feet. Used when a player leaves.
func put_down_safely(p: PlayerCharacter) -> void:
	var it := p.held()
	if it == null:
		return
	if _drop(p):
		return
	var spot := find_floor_spot(p.global_position, p.global_position, it.is_heavy(), 6.0)
	p.take_held()
	if spot == Vector3.INF:
		var s := _free_slot_near(p.global_position, it)
		if s:
			s.put(it)
			it.mark_dirty()
			return
		spot = p.global_position
	it.place_on_floor(spot, p.rotation.y)
	it.mark_dirty()


func _free_slot_near(pos: Vector3, it: Item) -> ItemSlot:
	var best: ItemSlot = null
	var bd := INF
	var c := GameConst.world_to_cell(pos)
	for dx in range(-3, 4):
		for dz in range(-3, 4):
			var f := world.grid.fixture_at(c + Vector2i(dx, dz))
			if f == null or f.lifted or f.get_component("TrashBin"):
				continue
			for s in f.slots:
				if s.can_hold(it) and s.global_position.distance_to(pos) < bd:
					bd = s.global_position.distance_to(pos)
					best = s
	return best


## Nearest free floor spot in front of the player, searching outwards so a
## crowded floor never refuses (or loses) a put-down. INF if truly nowhere.
func find_drop_spot(pos: Vector3, fwd: Vector3, heavy: bool) -> Vector3:
	var tries := [fwd * 0.75, fwd * 0.75 + fwd.cross(Vector3.UP) * 0.45, fwd * 0.75 - fwd.cross(Vector3.UP) * 0.45, fwd * 0.4]
	if not heavy:
		tries.push_back(Vector3.ZERO)
	for off in tries:
		if spot_free(pos, pos + off, heavy):
			return _settle(pos + off, heavy)
	return find_floor_spot(pos, pos + fwd * 0.75, heavy, 2.6)


## Rings of candidate spots around `near`, nearest first, that `from` can
## reach without crossing a wall.
func find_floor_spot(from: Vector3, near: Vector3, heavy: bool, radius: float) -> Vector3:
	var step := 0.3
	var r := step
	while r <= radius + 0.001:
		var n := maxi(6, int(TAU * r / step))
		for i in n:
			var a := TAU * float(i) / n
			var q := near + Vector3(cos(a), 0, sin(a)) * r
			if spot_free(from, q, heavy):
				return _settle(q, heavy)
		r += step
	return Vector3.INF


func _settle(spot: Vector3, heavy: bool) -> Vector3:
	if heavy:
		var c := GameConst.world_to_cell(spot)
		return Vector3(clampf(spot.x, c.x + 0.32, c.x + 0.68), 0, clampf(spot.z, c.y + 0.27, c.y + 0.73))
	return Vector3(spot.x, 0, spot.z)


## Can an item be put on the floor at `spot` by someone standing at `from`?
func spot_free(from: Vector3, spot: Vector3, heavy: bool) -> bool:
	var c := GameConst.world_to_cell(spot)
	if not world.grid.walkable(c) or not world.grid.in_lot(c):
		return false
	var pc := GameConst.world_to_cell(from)
	if c != pc and world.grid.line_crosses_wall(from, spot):
		return false
	var s := _settle(spot, heavy)
	if heavy:
		# Never drop a solid box on top of whoever is standing there.
		if s.distance_to(Vector3(from.x, 0, from.z)) < 0.62:
			return false
		for a in get_tree().get_nodes_in_group(&"players"):
			var ap := (a as Node3D).global_position
			if Vector2(ap.x - s.x, ap.z - s.z).length() < 0.55:
				return false
	for other in world.items_root.get_children():
		if other is Item and (other as Item).global_position.distance_to(s) < (0.55 if heavy else 0.28):
			return false
	return true


# -----------------------------------------------------------------------------
# Hints & highlights (local)
# -----------------------------------------------------------------------------

## What GRAB / USE / ALT will do right now. Keys: target, name, status,
## grab / use / alt (labels), grab_hold / use_hold (needs holding),
## grab_danger (destroys something), progress, lift, lift_progress,
## toss_target, idle (nothing to do: show dash and ping).
func _build_hint(p: Node, t: Node) -> Dictionary:
	var h := {"target": t}
	if p.carried_fixture:
		h["grab"] = "Place"
		h["alt"] = "Rotate"
		var why := Serving.placement_refusal(world, world.build.placement_cell(p), p.carried_fixture.def, p.carried_fixture)   # hook: A3
		if why != "":   # hook: A3
			h["grab"] = why   # hook: A3
			h["grab_blocked"] = true   # hook: A3
		return h
	var held: Item = p.held()
	if held is ToolItem:
		h["use"] = "Spray" if held.def_id == &"extinguisher" else "Mop"
		h["use_hold"] = true
	if t:
		var g := _query(t, p, GameConst.Verb.GRAB)
		var u := _query(t, p, GameConst.Verb.USE)
		if not g.is_empty() and g.get("label", "") != "":
			h["grab"] = g.get("label", "")
			if g.get("blocked", false):
				h["grab_blocked"] = true
			elif is_destructive(t, p):
				h["grab"] = "%s %s" % [g.get("label", "Throw away"), held.display_name()] if held and not (held is DishItem) else g.get("label", "")
				h["grab_hold"] = not Inputs.toggle_hold()
				h["grab_twice"] = Inputs.toggle_hold()
				h["grab_danger"] = true
				var b: Dictionary = _bin.get(p, {})
				if not b.is_empty() and b["target"] == t:
					h["lift_progress"] = clampf(float(b["t"]) / BIN_HOLD, 0.0, 1.0)
				if _clock - float(_nudge.get(p, -100.0)) < 1.2:
					h["reminder"] = true
		if not u.is_empty() and not h.has("use"):
			h["use"] = u.get("label", "")
			if u.get("blocked", false):
				h["use_blocked"] = true
			if u.get("hold", false):
				h["use_hold"] = true
			if u.has("progress"):
				h["progress"] = u["progress"]
		h["name"] = t.display_name() if t.has_method("display_name") else ""
		if t.has_method("status_text"):
			h["status"] = t.status_text()
		if t is Fixture and world.is_calm() and held == null and (t as Fixture).can_lift():
			if g.is_empty():
				h["grab"] = "Move"   # nothing to take: one press picks it up
			else:
				h["lift"] = true
				if p.in_grab and p.grab_hold_time > 0.05:
					h["lift_progress"] = clampf(p.grab_hold_time / LIFT_TIME, 0.0, 1.0)
		elif t is Fixture and world.is_calm() and not _press_took.get(p, {}).is_empty() and p.in_grab and _press_took[p]["fixture"] == t:
			h["lift_progress"] = clampf(p.grab_hold_time / LIFT_TIME, 0.0, 1.0)
	if held and not h.has("grab"):
		h["grab"] = "Drop"
	if held is PackageItem and world.is_calm():
		h["grab"] = "Unpack here"
		var pwhy := Serving.placement_refusal(world, world.build.placement_cell(p), (held as PackageItem).fixture_def())   # hook: A3
		if pwhy != "":   # hook: A3
			h["grab"] = pwhy   # hook: A3
	if held:
		var plan: Dictionary = _toss.get(p, {})
		h["alt"] = String(plan.get("label", "Toss"))
		if plan.get("target") != null:
			h["toss_target"] = plan["target"]
	else:
		h["alt"] = "Ping"
	if not h.has("grab") and not h.has("use"):
		h["idle"] = true
	return h


func _update_highlights(wanted: Dictionary) -> void:
	for n in _highlighted.keys():
		if not is_instance_valid(n):
			_highlighted.erase(n)
			continue
		if not wanted.has(n) or wanted[n] != _highlighted[n]:
			_set_overlay(n, null)
			_highlighted.erase(n)
	for n in wanted:
		if not _highlighted.has(n):
			_set_overlay(n, Models.mat_highlight(wanted[n]))
			_highlighted[n] = wanted[n]


func _set_overlay(root: Node, mat: Material) -> void:
	if root is GeometryInstance3D and not (root is Label3D):
		(root as GeometryInstance3D).material_overlay = mat
	for c in root.get_children():
		if c is PlayerCharacter:
			continue
		_set_overlay(c, mat)
