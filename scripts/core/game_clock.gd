class_name GameClock
extends RefCounted
## The game's one clock, and the rule that keeps it fair on a slow machine
## (package Q1; docs/dev/PERFORMANCE.md, "One clock").
##
## Every gameplay timer (the day, guests' patience, cooking, machines,
## spoiling, holds) and the players' movement advance in _physics_process by
## the physics step, so they always agree with each other. Godot runs at most
## `Engine.max_physics_steps_per_frame` (8) steps per rendered frame and, when
## a frame is longer than that, drops the rest of the time for physics AND
## for _process alike (measured: tools/dev/perf/clock_probe). So:
##   * down to 7.5 frames a second nothing changes: the game runs in real time;
##   * below that the whole game slows down together (guests, food and
##     players alike): nobody is cheated, it is just slow motion;
##   * a long hitch (alt-tab, a disk stall) costs at most 8 steps of game
##     time (0.13 s): it can never burn food or cost a guest.
## The one place that would still be unfair is an online client below 7.5
## frames a second: its own player moves on its own (slowed) clock while the
## host's guests and food run at full speed. `catchup()` is what that
## player's movement multiplies its step by to keep up, at most MAX_FRAME of
## real time per frame.

## A frame longer than this counts no further for a client's catch-up (s).
const MAX_FRAME := 0.25

## Off: no catch-up (the harness measures the difference: --no-catchup).
static var enabled := true
static var _frame := -1
static var _last_us := 0
static var _frame_s := 0.0


## Real seconds the frame now running took to come round (measured at its
## first physics step), clamped to MAX_FRAME.
static func frame_seconds() -> float:
	var f := Engine.get_process_frames()
	if f != _frame:
		_frame = f
		var now := Time.get_ticks_usec()
		_frame_s = minf(float(now - _last_us) / 1e6, MAX_FRAME) if _last_us > 0 else 0.0
		_last_us = now
	return _frame_s


## How much longer than one step each physics step of this frame must count
## for an online client's own player to move in real time: 1.0 unless this
## frame is longer than the engine's step cap.
static func catchup() -> float:
	var cap := float(Engine.max_physics_steps_per_frame) / float(Engine.physics_ticks_per_second)
	var fs := frame_seconds()
	if fs <= cap or not enabled:
		return 1.0
	return fs / cap
