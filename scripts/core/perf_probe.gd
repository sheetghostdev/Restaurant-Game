class_name PerfProbe
extends RefCounted
## The sampling switch for the performance harness (tools/dev/perf/): named
## timers and counters around the game's per-frame systems. Off in a normal
## game, where a probe costs one static bool test and nothing is stored.
##
##     var t0 := PerfProbe.t0()
##     ... the work ...
##     PerfProbe.add(&"customers", t0)
##
## `count(&"nav.paths")` counts events (path searches, snapshots...). The
## harness turns `on` and reads `frame` (this frame's microseconds per key),
## `totals` and `counts` (since `reset()`). docs/dev/PERFORMANCE.md lists the keys.

static var on := false
## Microseconds (timers) or events (counters) per key since the last `frame_reset()`.
static var frame := {}
## The same since the last `reset()`.
static var totals := {}
## Events per key (from `count`) since the last `reset()`.
static var counts := {}


## A start time for `add`, 0 while sampling is off.
static func t0() -> int:
	return Time.get_ticks_usec() if on else 0


## Adds the time since `start` (from `t0()`) to `key`.
static func add(key: StringName, start: int) -> void:
	if not on:
		return
	var us := Time.get_ticks_usec() - start
	frame[key] = int(frame.get(key, 0)) + us
	totals[key] = int(totals.get(key, 0)) + us


## Counts `n` events of kind `key`.
static func count(key: StringName, n := 1) -> void:
	if not on:
		return
	counts[key] = int(counts.get(key, 0)) + n


static func frame_reset() -> void:
	frame.clear()


static func reset() -> void:
	frame.clear()
	totals.clear()
	counts.clear()
