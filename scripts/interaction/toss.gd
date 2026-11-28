class_name Toss
## ALT with something in hand: toss it forward, with gentle aim assist.
##
## In order of preference, within about 4 m in the arc you face and never
## through a wall: a teammate's empty hands, a free surface (a counter, a
## shelf, a cutting board), else the floor a couple of metres ahead. Never
## into the bin, never onto a customer's table, onto a hot cooker only when
## aimed squarely at it. The item always ends up somewhere it can be picked
## up again. Resolved on the host at once; every screen draws the flight.

const RANGE := 4.2
const HEAVY_RANGE := 2.2
const ARC_PLAYER := 45.0       ## degrees either side of facing
const ARC_SURFACE := 32.0
const HOT_AIM := 10.0          ## a grill or fryer only when this squarely aimed
const FLOOR_STEPS := [2.4, 2.1, 1.8, 1.5, 1.2, 0.9]


## Where a toss would go right now: {kind: "hands"|"slot"|"floor", target,
## slot, pos, label}, or {} if there is nowhere at all.
static func plan(sys: InteractionSystem, p: PlayerCharacter) -> Dictionary:
	var it := p.held()
	if it == null:
		return {}
	var w := sys.world
	var pos := p.global_position
	var fwd := p.facing_dir()
	fwd.y = 0.0
	fwd = fwd.normalized() if fwd.length() > 0.01 else Vector3(0, 0, 1)
	var rng := HEAVY_RANGE if it.is_heavy() else RANGE
	var best := {}
	var best_score := INF
	# A teammate's empty hands.
	for m in w.players():
		var mate := m as PlayerCharacter
		if mate == p or mate.held() != null or mate.carried_fixture != null or not it.can_pick_up(mate):
			continue
		var to := mate.global_position - pos
		to.y = 0.0
		var d := to.length()
		if d < 0.4 or d > rng:
			continue
		var ang := rad_to_deg(fwd.angle_to(to / d))
		if ang > ARC_PLAYER or w.grid.line_crosses_wall(pos, mate.global_position):
			continue
		var s := ang / ARC_PLAYER + d / rng * 0.5 - 0.35
		if s < best_score:
			best_score = s
			best = {"kind": "hands", "target": mate, "label": "Toss to %s" % mate.player_name}
	# A free surface.
	var c := GameConst.world_to_cell(pos)
	var r := int(ceil(rng))
	var seen := {}
	for dx in range(-r, r + 1):
		for dz in range(-r, r + 1):
			var f := w.grid.fixture_at(c + Vector2i(dx, dz))
			if f == null or f.lifted or seen.has(f):
				continue
			seen[f] = true
			var sl := f.primary_slot()
			if sl == null or not sl.can_hold(it) or not _surface(f):
				continue
			var q := f.interact_query(p, GameConst.Verb.GRAB)
			if String(q.get("label", "")) != "Put down" or q.get("blocked", false):
				continue
			var to := f.global_position - pos
			to.y = 0.0
			var d := to.length()
			if d < 0.3 or d > rng + 0.3:
				continue
			var ang := rad_to_deg(fwd.angle_to(to / d))
			var hot := f.get_component("Cooker") != null
			if ang > (HOT_AIM if hot else ARC_SURFACE):
				continue
			if w.grid.line_crosses_wall(pos, sys._reach_point(f, pos)):
				continue
			var s := ang / ARC_SURFACE + d / rng * 0.5 + (0.4 if hot else 0.0)
			if s < best_score:
				best_score = s
				best = {"kind": "slot", "target": f, "slot": sl, "label": "Toss onto %s" % f.display_name().to_lower()}
	if not best.is_empty():
		return best
	# The floor ahead (the furthest free spot in range), never through a wall.
	var heavy := it.is_heavy()
	for d in FLOOR_STEPS:
		var spot: Vector3 = pos + fwd * minf(d, rng)
		if sys.spot_free(pos, spot, heavy) and _landing_ok(w, pos, spot):
			return {"kind": "floor", "target": null, "pos": sys._settle(spot, heavy), "label": "Toss"}
	var near := sys.find_drop_spot(pos, fwd, heavy)
	if near != Vector3.INF:
		return {"kind": "floor", "target": null, "pos": near, "label": "Toss"}
	return {}


## Tosses land on work surfaces, not in bins or on guests' tables.
static func _surface(f: Fixture) -> bool:
	for comp in ["TrashBin", "SeatingTable", "Chair", "Terminal", "OpenSign", "MenuBoard"]:
		if f.get_component(comp) != null:
			return false
	return true


## Not onto a platform the train will leave behind (unless you're on it).
static func _landing_ok(w: GameWorld, from: Vector3, spot: Vector3) -> bool:
	var rt := w.grid.room_type_at(GameConst.world_to_cell(spot))
	if rt and rt.floor_style == "none":
		var here := w.grid.room_type_at(GameConst.world_to_cell(from))
		return here != null and here.floor_style == "none"
	return true


## Is the plan the hint showed still possible?
static func still_valid(sys: InteractionSystem, p: PlayerCharacter, pl: Dictionary) -> bool:
	var it := p.held()
	if pl.is_empty() or it == null:
		return false
	var w := sys.world
	var pos := p.global_position
	match String(pl.get("kind", "")):
		"hands":
			var mate := pl["target"] as PlayerCharacter
			return is_instance_valid(mate) and mate.held() == null and mate.carried_fixture == null \
				and mate.global_position.distance_to(pos) <= (HEAVY_RANGE if it.is_heavy() else RANGE) + 0.5 \
				and not w.grid.line_crosses_wall(pos, mate.global_position)
		"slot":
			var f := pl["target"] as Fixture
			var sl := pl["slot"] as ItemSlot
			return is_instance_valid(f) and not f.lifted and sl.can_hold(it) \
				and not w.grid.line_crosses_wall(pos, sys._reach_point(f, pos))
		"floor":
			return sys.spot_free(pos, pl["pos"], it.is_heavy())
	return false


static func perform(sys: InteractionSystem, p: PlayerCharacter, pl: Dictionary) -> bool:
	var it := p.held()
	if it == null or pl.is_empty():
		Audio.play_at(&"error", p.global_position, -8.0)
		return false
	var from := it.global_position
	match String(pl["kind"]):
		"hands":
			var mate := pl["target"] as PlayerCharacter
			p.take_held()
			mate.hold(it)
			Audio.play_at(&"catch", mate.global_position)  # hook: W1
		"slot":
			var sl := pl["slot"] as ItemSlot
			p.take_held()
			sl.put(it)
			it.bump()
			(pl["target"] as Fixture).bump()
			Audio.play_at(&"putdown", sl.global_position)
		_:
			p.take_held()
			it.place_on_floor(pl["pos"], p.rotation.y)
			it.bump()
			Audio.play_at(&"drop_heavy" if it.is_heavy() else &"putdown", pl["pos"])
	it.mark_dirty()
	it.start_toss(from)
	Audio.play_at(&"toss", p.global_position, -8.0, 1.25)  # hook: W1
	p.rig.squash(0.4)
	return true
