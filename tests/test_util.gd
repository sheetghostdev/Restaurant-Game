extends RefCounted
## Helpers shared by the test suites: waiting in simulated time, and layout
## queries for the tests that need a particular bit of floor ("the kitchen",
## "a free block of floor in the storeroom", "the wall between two rooms",
## "the doorway between two rooms"). The layout queries read the LIVE grid, so
## a new floor plan moves the tests with it instead of breaking them.
## Use: const TU := preload("res://tests/test_util.gd")
##
## =============================================================================
## THE TIMING RULE (read this before you write an `await` in a test)
## =============================================================================
## Never wait on the wall clock or on a scene-tree timer ("after 6 seconds the
## fries are cooked"). Wait on the CONDITION, counted in SIMULATED seconds:
##
##     var ok := await TU.until(get_tree(), func(): return fries.cook > 0.4, 20.0, "the fries to cook")
##     check(ok, "fryer cooks over time (%.2f)" % fries.cook)
##
## and when a test really needs "this much game time passes" (holding a button,
## "does nothing change in 2 s"), use `await TU.sim(get_tree(), 2.0)`.
## Never `await get_tree().create_timer(x).timeout` and never a loop that adds
## to a counter per timer wait.
##
## Why (measured with Godot 4.7.2, headless, Engine.time_scale = 4):
##
## * Physics is fixed-step: `physics_ticks_per_second` (60) steps per REAL
##   second. `Engine.time_scale` does not add steps, it makes every step
##   longer: with time_scale 4 each `_physics_process(delta)` gets delta = 1/15 s
##   (4/60), on a machine that keeps up. `await get_tree().physics_frame`
##   therefore advances the game by `step()` = time_scale / 60 game seconds.
## * Scene-tree timers (`create_timer`) and `_process(delta)` run once per
##   RENDERED frame, with delta = that frame's real time * time_scale.
## * Godot runs at most `Engine.max_physics_steps_per_frame` (default 8) physics
##   steps in one frame. 8 steps are 8/60 = 0.13 s of real time (0.53 game s at
##   4x). A frame that takes longer (a busy machine, other people's test runs on
##   the same four cores, or just a heavy step: this world's steps are not
##   free) leaves a debt that is paid back in later frames. Over 10+ seconds
##   timers, `_process` and `_physics_process` agree (probe: 48.6 / 48.6 / 48.6
##   game s on a quiet machine, 42.2 / 42.2 / 42.7 with 150 ms frames), but over
##   anything shorter than a few seconds they do NOT: how many physics steps
##   fit in a 0.7 s timer swung between 6 and 64 in the probes (10-11 is the
##   quiet-machine answer), and in test_runner a 0.7 s hold of the GRAB button
##   got only 6 steps (0.4 s of hold: not yet enough for the game to lift the
##   counter, which it does on the step after) instead of 10-11, and the test
##   let go. The game was right: the test measured the hold with the wrong clock.
## * So "after `await wait(7.0)` on a timer the truck has come / the patty is
##   cooked / the guest has sat down" holds on a quiet machine and is a coin
##   flip on a busy one. Physics things (the player holding a button, the day
##   clock, hazards, deliveries, orders) and `_process` things (cookers,
##   customers walking) each follow their own clock, and the timer follows
##   neither. That was every flake in test_runner and places_test.
##
## The helpers below count `physics_frame`s (the clock the player, the day and
## the hazards use) and test the condition on every frame, so they return the
## moment it holds: a quiet machine never pays the timeout, so make it generous
## (3-5x what the thing needs) and a failure then says "waited 20 s of game
## time for ..." instead of leaving you to guess. Things the game does in
## `_process` follow their own clock, which is not the physics one over short
## spans: wait for their RESULT (`until`), never for a number of frames.
##
## Do not capture, in the condition, an object the game may free (a dish that
## breaks, a guest who leaves, a despawned crate): once it is freed the lambda
## prints "Lambda capture ... was freed" and sees null. Ask about the thing
## from something that stays (`p.held() == null`, a lookup by id), and say what
## you waited for in terms of the player or the world. Also: dice in the game
## (a stack of plates that breaks 60% of the time each) make "it happened to
## this object" checks luck-dependent; seed them or check the outcome you mean.
##
## `Engine.max_physics_steps_per_frame` is deliberately NOT raised: at 64 the
## probes had physics running 14% ahead of `_process` instead of in step, and
## nothing here depends on it. `TU.fast_time()` is the one place that sets the
## suite's game speed.

## Game seconds that one physics frame advances (delta given to _physics_process).
static func step() -> float:
	return Engine.time_scale / float(Engine.physics_ticks_per_second)


## How many game seconds the last `until` waited (for messages like "(3.4 s)").
static var last_wait := 0.0


## 4x game speed for suites that play a whole day. Call `slow_time()` before quitting.
static func fast_time(scale := 4.0) -> void:
	Engine.time_scale = scale


static func slow_time() -> void:
	Engine.time_scale = 1.0


## Lets exactly `seconds` of game time pass (rounded up to whole physics frames).
static func sim(tree: SceneTree, seconds: float) -> void:
	var n := ceili(seconds / step() - 0.001)
	for i in maxi(n, 1):
		await tree.physics_frame


## Waits until `cond.call()` is true, at most `max_sim_seconds` of game time
## (counted in physics frames). Returns whether it became true. On a timeout it
## prints a clear line ("waited 20 s of game time for the fries to be served"),
## so pass the result straight to `check`:
##     check(await TU.until(tree, func(): return g.state == X, 40.0, "the guest to sit"), "guest sat down")
## `what` is a noun phrase: "the fries to cook", "the truck to arrive".
static func until(tree: SceneTree, cond: Callable, max_sim_seconds: float, what := "the condition") -> bool:
	var n := ceili(max_sim_seconds / step())
	last_wait = 0.0
	for i in n:
		if cond.call():
			return true
		await tree.physics_frame
		last_wait += step()
	if cond.call():
		return true
	print("  (timeout: waited %.0f s of game time for %s)" % [max_sim_seconds, what])
	return false


## The rectangle (in cells) of the room whose layout id is `id`; an empty
## Rect2i if the place has no such room.
static func room_rect(g: RestaurantGrid, id: StringName) -> Rect2i:
	var i := g.room_by_id(id)
	return g.rooms[i]["rect"] if i >= 0 else Rect2i()


## The layout id of the room a world position is in ("" outside every room).
static func room_id_at(g: RestaurantGrid, pos: Vector3) -> String:
	return String(g.room_at(GameConst.world_to_cell(pos)).get("id", ""))


## A cell of building floor with nothing standing on it.
static func is_free(g: RestaurantGrid, c: Vector2i) -> bool:
	return g.is_building(c) and g.walkable(c) and g.fixture_at(c) == null


## The first block of free floor `size` cells big (x, z) inside the room `id`
## (scanning along x, then z), or an empty Rect2i. `edge_margin` keeps the
## block that many cells away from the room's own edge.
static func free_block(g: RestaurantGrid, id: StringName, size: Vector2i, edge_margin := 0) -> Rect2i:
	var r := room_rect(g, id)
	var ri := g.room_by_id(id)
	if ri < 0:
		return Rect2i()
	for z in range(r.position.y + edge_margin, r.end.y - size.y - edge_margin + 1):
		for x in range(r.position.x + edge_margin, r.end.x - size.x - edge_margin + 1):
			var ok := true
			for dz in size.y:
				for dx in size.x:
					var c := Vector2i(x + dx, z + dz)
					if g.room_index(c) != ri or not is_free(g, c):
						ok = false
			if ok:
				return Rect2i(x, z, size.x, size.y)
	return Rect2i()


## The first block of free floor of that size in any of the rooms listed.
static func free_block_in(g: RestaurantGrid, ids: Array, size: Vector2i) -> Rect2i:
	for id in ids:
		var b := free_block(g, id, size)
		if b.size != Vector2i.ZERO:
			return b
	return Rect2i()


const SIDES: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]


## Every pair [cell in room a, cell in room b] of neighbours with a plain wall
## between them (no doorway, hatch or not): the places a wall is shared.
static func wall_pairs(g: RestaurantGrid, a: StringName, b: StringName) -> Array:
	var out := []
	var ra := room_rect(g, a)
	for x in range(ra.position.x, ra.end.x):
		for z in range(ra.position.y, ra.end.y):
			var ca := Vector2i(x, z)
			if g.room_at(ca).get("id", &"") != a:
				continue
			for d in SIDES:
				var cb: Vector2i = ca + d
				if g.room_at(cb).get("id", &"") == b and g.opening_type(ca, cb) == "" and g.wall_between(ca, cb):
					out.push_back([ca, cb])
	return out


## Every doorway [cell in room a, cell in room b] between two rooms.
static func doorways(g: RestaurantGrid, a: StringName, b: StringName) -> Array:
	var out := []
	var ra := room_rect(g, a)
	for x in range(ra.position.x, ra.end.x):
		for z in range(ra.position.y, ra.end.y):
			var ca := Vector2i(x, z)
			if g.room_at(ca).get("id", &"") != a:
				continue
			for d in SIDES:
				var cb: Vector2i = ca + d
				if g.room_at(cb).get("id", &"") == b and g.opening_type(ca, cb) != "":
					out.push_back([ca, cb])
	return out


## The world point in the middle of the edge between two neighbouring cells.
static func edge_mid(a: Vector2i, b: Vector2i) -> Vector3:
	return (GameConst.cell_center(a) + GameConst.cell_center(b)) * 0.5


## Wall edges [inside cell, outside cell] along the room's boundary where the
## outside is not another room: the plain outer wall.
static func outer_wall_pairs(g: RestaurantGrid, id: StringName) -> Array:
	var out := []
	var r := room_rect(g, id)
	for x in range(r.position.x, r.end.x):
		for z in range(r.position.y, r.end.y):
			var ca := Vector2i(x, z)
			if g.room_at(ca).get("id", &"") != id:
				continue
			for d in SIDES:
				var cb: Vector2i = ca + d
				if g.room_index(cb) < 0 and g.opening_type(ca, cb) == "" and g.wall_between(ca, cb):
					out.push_back([ca, cb])
	return out


## The longest straight run of cells along row `z` (x from..to inclusive) that
## are all blocking fixtures with free floor in front of them (towards -z), as
## [first x, last x]; [] if none. This is "the counter row" the player can
## slide along.
static func counter_run(g: RestaurantGrid, id: StringName, z: int) -> Array:
	var r := room_rect(g, id)
	var best := []
	var start := -1
	for x in range(r.position.x, r.end.x + 1):
		var c := Vector2i(x, z)
		var f := g.fixture_at(c) if x < r.end.x else null
		var ok := f != null and f.def.blocks_movement and is_free(g, c + Vector2i(0, -1))
		if ok and start < 0:
			start = x
		elif not ok and start >= 0:
			if best.is_empty() or (x - 1 - start) > (best[1] - best[0]):
				best = [start, x - 1]
			start = -1
	return best
