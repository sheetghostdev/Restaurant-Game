class_name PlaytestBot
extends Node
## One simulated player (docs/dev/BALANCE.md). It drives a real
## PlayerCharacter: it walks by setting the stick (`input_move`) along the
## staff grid path, at the real walking speed, and it acts through the same
## calls a button press makes (`InteractionSystem._perform` on what it can
## reach), holding USE for as long as the work takes. It never moves items
## itself, never teleports and never changes the world directly.
##
## Human limits, by skill (SKILLS): a reaction delay before every press, time
## to read an order, a chance to forget food on the heat, to get an extra
## wrong, and to walk the long way round.

const SKILLS := {
	"expert": {"react": 0.18, "read": 0.7, "forget": 0.0, "mistake": 0.0, "detour": 0.0, "think": 0.2},
	"average": {"react": 0.35, "read": 1.4, "forget": 0.08, "mistake": 0.04, "detour": 0.1, "think": 0.45},
	"novice": {"react": 0.65, "read": 2.6, "forget": 0.2, "mistake": 0.1, "detour": 0.25, "think": 0.9},
}

var crew: Node            ## PlaytestCrew
var w: GameWorld
var p: PlayerCharacter
var idx := 0
var role := "any"
var skill_name := "average"
var skill: Dictionary = {}
var rng := RandomNumberGenerator.new()
var job: Dictionary = {}
var label := "idle"
var gen := 0             ## loop generation (PlaytestCrew._watchdog)
var last_step := 0.0
## Metrics (service time only): seconds with a job, seconds waiting on food
## or a station, and where the waiting happened.
var t_service := 0.0
var t_busy := 0.0
var t_wait := 0.0
var waits := {}
var _waiting_at := ""
var burnt := 0
var binned := 0
var mistakes := 0


func setup(c: Node, world: GameWorld, player: PlayerCharacter, i: int, sk: String, seed_v: int) -> void:
	crew = c
	w = world
	p = player
	idx = i
	skill_name = sk
	skill = SKILLS.get(sk, SKILLS["average"])
	rng.seed = seed_v
	p.input_override = true
	p.set_input(Vector2.ZERO, false, false, false, false)


func dt() -> float:
	return Engine.time_scale / float(Engine.physics_ticks_per_second)


func alive() -> bool:
	return is_instance_valid(p) and is_instance_valid(w) and p.is_inside_tree()


## One physics frame, with the bookkeeping.
func step() -> void:
	last_step = crew.clock
	await get_tree().physics_frame
	if not alive():
		return
	if w.day.phase == GameConst.Phase.SERVICE or w.day.phase == GameConst.Phase.CLOSING:
		var d := dt()
		t_service += d
		if not job.is_empty():
			t_busy += d
		if _waiting_at != "":
			t_wait += d
			waits[_waiting_at] = float(waits.get(_waiting_at, 0.0)) + d


func wait_s(sec: float) -> void:
	var t := 0.0
	while t < sec and alive():
		await step()
		t += dt()


## Waits (in game time) until `cond` holds, up to `max_s`; `at` names the
## station for the bottleneck count.
func wait_until(cond: Callable, max_s: float, at := "") -> bool:
	var t := 0.0
	_waiting_at = at
	while alive() and not cond.call() and t < max_s:
		await step()
		t += dt()
		# Waiting is when a cook looks round the kitchen.
		if not _watching and int(t) != int(t - dt()):
			await _fire_watch()
			_waiting_at = at
	_waiting_at = ""
	return alive() and cond.call()


func jitter(base: float) -> float:
	return maxf(base * rng.randf_range(0.6, 1.4), 0.0)


func react() -> void:
	await wait_s(jitter(float(skill["react"])))


# -----------------------------------------------------------------------------
# Walking
# -----------------------------------------------------------------------------

func _valid(t: Variant) -> bool:
	if t == null or not is_instance_valid(t):
		return false
	var n := t as Node
	return n != null and n.is_inside_tree() and not (n is Fixture and (n as Fixture).lifted)


## The cell to stand on to work at `t`.
## Stand cells that didn't work lately (a wall the grid doesn't know of).
var _bad := {}


func _is_bad(c: Vector2i) -> bool:
	return float(_bad.get(c, -1.0)) > crew.clock


func stand_cell(t: Node3D) -> Vector2i:
	if t is Fixture:
		var f := t as Fixture
		var best_f := Vector2i(-9999, -9999)
		var bdf := INF
		var cands: Array[Vector2i] = [f.front_cell()]
		for d in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN, Vector2i(1, 1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(-1, -1)]:
			cands.push_back(f.cell + d)
		for c in cands:
			if not w.grid.walkable(c) or _is_bad(c) or _heavy_at(c, null):
				continue
			var diag: bool = c.x != f.cell.x and c.y != f.cell.y
			if diag:
				# A corner spot only if nothing walls it off from the fixture.
				if w.grid.line_crosses_wall(GameConst.cell_center(c), f.global_position):
					continue
			elif w.grid.wall_between(f.cell, c):
				continue
			var dd := GameConst.cell_center(c).distance_to(p.global_position) + (0.0 if c == f.front_cell() else 0.6) + (1.5 if diag else 0.0)
			if dd < bdf:
				bdf = dd
				best_f = c
		return best_f
	var c := GameConst.world_to_cell(t.global_position)
	var best := Vector2i(-9999, -9999)
	var bd := INF
	var heavy := t is Item and (t as Item).is_heavy()
	for d in [Vector2i.ZERO, Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, 1), Vector2i(-1, 1), Vector2i(1, -1), Vector2i(-1, -1)]:
		var cc: Vector2i = c + d
		if (d == Vector2i.ZERO and heavy) or _is_bad(cc) or not w.grid.walkable(cc) or w.grid.line_crosses_wall(GameConst.cell_center(cc), t.global_position):
			continue
		if d != Vector2i.ZERO and _heavy_at(cc, t):
			continue
		var diag: bool = d.x != 0 and d.y != 0
		var dd := GameConst.cell_center(cc).distance_to(p.global_position) + (0.0 if d == Vector2i.ZERO else 0.3) + (2.0 if diag else 0.0)
		if dd < bd:
			bd = dd
			best = cc
	return best


## A crate or box lying on that cell (players walk round them).
func _heavy_at(c: Vector2i, except: Node) -> bool:
	for it in w.items_root.get_children():
		if it != except and it is Item and (it as Item).is_loose() and (it as Item).is_heavy() and GameConst.world_to_cell((it as Item).global_position) == c:
			return true
	return false


func face(t: Node3D) -> void:
	var tp: Vector3 = t.target_point() if t.has_method("target_point") else t.global_position
	var to := Vector3(tp.x - p.global_position.x, 0, tp.z - p.global_position.z)
	if to.length() > 0.01:
		p.facing = to.normalized()
		p.rotation.y = atan2(p.facing.x, p.facing.z)


func stop() -> void:
	p.set_input(Vector2.ZERO, false, false, false, false)


func can_reach(t: Node3D, slack := 0.0) -> bool:
	return _valid(t) and w.interaction.can_reach(p, t, slack)


## Near enough to work at `t` without a step: in reach and about one cell
## away (a person turns to the next counter, they don't stretch across two).
func close_enough(t: Node3D) -> bool:
	if not can_reach(t):
		return false
	var tp: Vector3 = t.target_point() if t.has_method("target_point") else t.global_position
	return Vector2(tp.x - p.global_position.x, tp.z - p.global_position.z).length() <= 1.45


## Walks to where `t` can be worked. True if it is in reach on arrival.
func go_to(t: Node3D) -> bool:
	for attempt in 4:
		if not _valid(t):
			stop()
			return false
		var cell := stand_cell(t)
		if cell.x <= -9999 and attempt == 0 and t is Fixture and held() == null and await _clear_access(t as Fixture):
			cell = stand_cell(t)
		if cell.x <= -9999:
			stop()
			return false
		var here := GameConst.world_to_cell(p.global_position)
		if close_enough(t):
			stop()
			face(t)
			return true
		# After a failed try, walk cell by cell (no corner cutting).
		var path := plan_path(cell, t)
		if path.is_empty() and here != cell:
			await wait_s(0.4)
			continue
		if attempt == 0 and rng.randf() < float(skill["detour"]) and path.size() >= 1:
			path = _detour(path, cell)
		if await _follow(path, t):
			break
		if attempt >= 1:
			_bad[cell] = crew.clock + 20.0
	stop()
	await step()
	if _valid(t) and not close_enough(t):
		await _close_in(t)
	if _valid(t):
		face(t)
	var ok := can_reach(t)
	stuck_n = 0 if ok else stuck_n + 1
	if stuck_n >= 3 and held() == null:
		await _unstick()
	return ok


## Boxed in by crates: pick up the nearest one in reach (a carried crate
## doesn't block) and take it out of the way.
var stuck_n := 0


func _unstick() -> void:
	var best: Item = null
	var bd := INF
	for it in w.items_root.get_children():
		if it is Item and (it as Item).is_loose() and (it as Item).is_heavy() and w.interaction.can_reach(p, it):
			var d := (it as Item).global_position.distance_to(p.global_position)
			if d < bd:
				bd = d
				best = it
	if best == null:
		return
	crew.log_line("bot%d boxed in: moving %s" % [idx, best.display_name()])
	stuck_n = 0
	face(best)
	if w.interaction._perform(best, p, GameConst.Verb.GRAB, 0.0):
		await step()
		if held() is CrateItem:
			await crew.stock_held(self)
		if held():
			await crew.dump_held(self)


## Every spot in front of a fixture is taken by crates on the floor (a
## narrow train aisle): carry one of them away, as a person would.
func _clear_access(f: Fixture) -> bool:
	var cells := [f.front_cell()]
	for d in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
		cells.push_back(f.cell + d)
	for it in w.items_root.get_children():
		if not (it is Item and (it as Item).is_loose() and (it as Item).is_heavy()):
			continue
		if not (GameConst.world_to_cell((it as Item).global_position) in cells) or crew.claims.has(it):
			continue
		crew.log_line("bot%d %s is blocked: moving %s" % [idx, f.def_id, (it as Item).display_name()])
		if not await act(it, GameConst.Verb.GRAB):
			return false
		if held() is CrateItem:
			await crew.stock_held(self)
		if held():
			await crew.dump_held(self)
		return true
	return false


## The last step: straight towards it until it is in reach (a crate between
## two others, a table's far side).
func _close_in(t: Node3D) -> void:
	var tt := 0.0
	while tt < 1.2 and _valid(t) and not close_enough(t):
		var to := Vector3(t.global_position.x - p.global_position.x, 0, t.global_position.z - p.global_position.z)
		if to.length() < 0.55:
			break
		p.set_input(Vector2(to.x, to.z).normalized() * 0.5, false, false, false, false)
		await step()
		tt += dt()
	stop()
	await step()


## A path over the floor plan's cells (the same walkable cells and walls
## the staff use) that also steps round crates and boxes standing on the
## floor, which the shared grid doesn't know about. Cell centres, so a
## corner is never cut through a wall. [] if there is no way.
func plan_path(goal: Vector2i, target: Node, start_cell := Vector2i(-99999, 0)) -> Array[Vector3]:
	var out: Array[Vector3] = []
	var g := w.grid
	var start := GameConst.world_to_cell(p.global_position) if start_cell.x == -99999 else start_cell
	if start == goal:
		out.push_back(GameConst.cell_center(goal))
		return out
	var blocked := {}
	for it in w.items_root.get_children():
		if it is Item and it != target and (it as Item).is_loose() and (it as Item).is_heavy():
			blocked[GameConst.world_to_cell((it as Item).global_position)] = true
	blocked.erase(start)
	var came := {start: start}
	var cost := {start: 0.0}
	var heap := PlaytestHeap.new()
	heap.push(0.0, start)
	var dirs := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, 1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(-1, -1)]
	var n := 0
	var done := {}
	while not heap.is_empty() and n < 6000:
		n += 1
		var cur: Vector2i = heap.pop()
		if done.has(cur):
			continue
		done[cur] = true
		if cur == goal:
			break
		for d in dirs:
			var nx: Vector2i = cur + d
			if not g.in_lot(nx) or not g.walkable(nx) or blocked.has(nx):
				continue
			if d.x != 0 and d.y != 0:
				var a := Vector2i(nx.x, cur.y)
				var b := Vector2i(cur.x, nx.y)
				if not g.walkable(a) or not g.walkable(b) or blocked.has(a) or blocked.has(b):
					continue
				if g.wall_between(cur, a) or g.wall_between(a, nx) or g.wall_between(cur, b) or g.wall_between(b, nx):
					continue
			elif g.wall_between(cur, nx):
				continue
			var c2: float = float(cost[cur]) + (1.414 if d.x != 0 and d.y != 0 else 1.0)
			if not cost.has(nx) or c2 < float(cost[nx]):
				cost[nx] = c2
				came[nx] = cur
				heap.push(c2 + Vector2(nx - goal).length(), nx)
	if not came.has(goal):
		return out
	var cells: Array[Vector2i] = []
	var c := goal
	while c != start:
		cells.push_front(c)
		c = came[c]
	for cc in cells:
		out.push_back(GameConst.cell_center(cc))
	return out


## Walking the long way: through a nearby cell off the straight line.
func _detour(path: Array[Vector3], goal: Vector2i) -> Array[Vector3]:
	var here := GameConst.world_to_cell(p.global_position)
	for k in 6:
		var off := Vector2i(rng.randi_range(-3, 3), rng.randi_range(-3, 3))
		var via := here + off
		if off == Vector2i.ZERO or not w.grid.walkable(via) or not w.grid.nav.reachable(here, via):
			continue
		var a := plan_path(via, null)
		var b := plan_path(goal, null, via)
		if a.is_empty() or b.is_empty():
			continue
		return a + b
	return path


func _follow(path: Array[Vector3], t: Node3D) -> bool:
	var i := 0
	var last_pos := p.global_position
	var still := 0.0
	var length := 0.0
	var prev := p.global_position
	for q in path:
		length += prev.distance_to(q)
		prev = q
	var budget := 3.0 + length / (PlayerCharacter.WALK_SPEED * 0.45)
	var spent := 0.0
	while i < path.size():
		if not alive() or not _valid(t):
			return false
		spent += dt()
		if spent > budget:
			crew.log_line("bot%d walk timed out at %s" % [idx, p.global_position])
			stop()
			return false
		var wp := path[i]
		var to := Vector3(wp.x - p.global_position.x, 0, wp.z - p.global_position.z)
		var dist := to.length()
		var final := i == path.size() - 1
		if final and t != p and dist < 0.6 and close_enough(t):
			break
		if dist < (0.14 if final else 0.2):
			i += 1
			continue
		var dir := to / dist
		var mag := clampf(dist / 0.45, 0.3, 1.0) if final else 1.0
		p.set_input(Vector2(dir.x, dir.z) * mag, false, false, false, false)
		await step()
		var moved := Vector2(p.global_position.x - last_pos.x, p.global_position.z - last_pos.z).length()
		last_pos = p.global_position
		if moved < 0.004:
			still += dt()
			if still > 0.5 and t != p and close_enough(t):
				break
			if still > 1.2:
				crew.log_line("bot%d stuck at %s going to %s (path %s, %d of %d)" % [idx, p.global_position, wp, path.slice(0, 4), i, path.size()])
				stop()
				return false
		else:
			still = 0.0
	stop()
	return true


# -----------------------------------------------------------------------------
# Acting (the same calls a button press makes)
# -----------------------------------------------------------------------------

func query(t: Node, verb: int) -> Dictionary:
	if not _valid(t):
		return {}
	return w.interaction._query(t, p, verb)


func ok_query(t: Node, verb: int) -> bool:
	var q := query(t, verb)
	return not q.is_empty() and not q.get("blocked", false)


## Walks to `t` and presses `verb` once; for a hold, keeps working up to
## `hold_max` seconds or until `until` says done. `want` (optional) is the
## start the label must have, so the bot never does something it didn't mean.
func act(t: Node3D, verb: int, want := "", hold_max := 8.0, until := Callable()) -> bool:
	if not _watching:
		await _fire_watch()
	if not await go_to(t):
		crew.log_line("bot%d can't reach %s at %s from %s (stand %s, in reach %s)" % [idx, _name(t) if _valid(t) else "(gone)", t.global_position if _valid(t) else Vector3.ZERO, p.global_position, stand_cell(t) if _valid(t) else Vector2i.ZERO, can_reach(t) if _valid(t) else false])
		return false
	await react()
	if not _valid(t):
		return false
	if not can_reach(t, 0.2):
		if not await go_to(t):
			return false
	var q := query(t, verb)
	if q.is_empty() or q.get("blocked", false) or (want != "" and not String(q.get("label", "")).begins_with(want)):
		crew.log_line("bot%d can't %s %s at %s: %s (holding %s)" % [idx, "GRAB" if verb == GameConst.Verb.GRAB else "USE", want, _name(t), q, held().def_id if held() else &"-"])
		return false
	if q.get("hold", false) and verb == GameConst.Verb.USE:
		var tt := 0.0
		var worked := false
		while tt < hold_max and alive():
			if until.is_valid() and until.call():
				break
			q = query(t, verb)
			if q.is_empty() or q.get("blocked", false) or not q.get("hold", false):
				break
			if not can_reach(t, InteractionSystem.LOCK_SLACK):
				break
			w.interaction._perform(t, p, verb, dt())
			worked = true
			await step()
			tt += dt()
		return worked
	if w.interaction.is_destructive(t, p):
		# The bin wants a deliberate hold.
		await wait_s(InteractionSystem.BIN_HOLD + 0.05)
		if not can_reach(t, 0.2):
			return false
	var done := w.interaction._perform(t, p, verb, 0.0)
	if not done:
		crew.log_line("bot%d %s at %s did nothing: %s" % [idx, "GRAB" if verb == GameConst.Verb.GRAB else "USE", _name(t), q])
	await step()
	return done


## A glance at the heat between presses: food about to catch fire comes off
## and goes in the bin (whatever is in hand is set down for a moment).
var _watching := false


func _fire_watch() -> void:
	var f: Fixture = crew.fire_risk(self)
	if f == null:
		return
	_watching = true
	crew.claim(f, self)
	var spot: Fixture = null
	if held():
		spot = await park()
	if held() == null and await grab(f, "Pick up"):
		burnt += 1
		await bin_held()
	crew.release(f, self)
	if spot:
		await grab(spot, "Pick up")
		crew.release(spot, self)
	_watching = false


func _name(t: Node) -> String:
	if t is Fixture:
		return String((t as Fixture).def_id)
	if t is Item:
		return (t as Item).display_name()
	return String(t.name) if t else "?"


func grab(t: Node3D, want := "") -> bool:
	return await act(t, GameConst.Verb.GRAB, want)


func use(t: Node3D, want := "", hold_max := 8.0, until := Callable()) -> bool:
	return await act(t, GameConst.Verb.USE, want, hold_max, until)


func held() -> Item:
	return p.held() if alive() else null


# -----------------------------------------------------------------------------
# Hands
# -----------------------------------------------------------------------------

## A free worktop to set something down on (claimed for `owner_key`).
func free_counter(near: Vector3, owner_key: Variant = null) -> Fixture:
	var best: Fixture = null
	var bd := INF
	for f in crew.counters():
		var s: ItemSlot = f.primary_slot()
		if s == null or s.item != null or crew.claimed_by_other(f, self):
			continue
		var d := (f as Fixture).global_position.distance_to(near)
		if d < bd:
			bd = d
			best = f
	if best and owner_key != null:
		crew.claim(best, self)
	return best


## Sets down whatever is in hand on a free counter (claimed until released).
## Falls back to the floor. Returns where it went (a Fixture, or null).
func park() -> Fixture:
	var it := held()
	if it == null:
		return null
	for attempt in 3:
		var c := free_counter(p.global_position, true)
		if c == null:
			break
		if await grab(c, "Put down"):
			return c
		crew.release(c, self)
	# Nowhere: on the floor in front (what a person does too).
	stop()
	w.interaction._drop(p)
	await step()
	return null


## Throws away what is in hand (the bin wants a hold).
func bin_held() -> bool:
	var it := held()
	if it == null:
		return true
	for f in crew.bins():
		var q := query(f, GameConst.Verb.GRAB)
		if q.get("blocked", false):
			continue
		if await grab(f):
			binned += 1
			return held() == null or (held() is DishItem and (held() as DishItem).contents.is_empty())
	return false


## Empties the hands somewhere sensible before a new job.
func clear_hands() -> void:
	var it := held()
	if it == null:
		return
	if it is DishItem:
		var d := it as DishItem
		if d.dirty:
			await crew.put_dirty_away(self)
			return
		if d.contents.is_empty():
			await crew.put_clean_away(self)
			if held() == null:
				return
		elif Serving.wanters(w, d).size() > 0:
			await crew.serve_held(self)
			if held() == null:
				return
	if it is FoodItem and (it as FoodItem).spoiled:
		await bin_held()
		return
	if it is CrateItem:
		await crew.stock_held(self)
		if held() == null:
			return
	if it is TrashItem:
		await crew.dump_trash(self)
		return
	if it is ToolItem:
		await crew.return_tool(self)
		return
	var c := await park()
	if c:
		crew.release(c, self)
