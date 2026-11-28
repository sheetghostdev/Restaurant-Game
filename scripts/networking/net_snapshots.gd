class_name NetSnapshots
extends RefCounted
## A small interpolation buffer for something moved by another machine.
##
## Positions arrive stamped with the sender's clock. The buffer learns the
## gap between that clock and ours (the smallest seen, so jitter only ever
## makes packets look late, never early) and shows the actor where it was a
## short, fixed while ago: long enough that there is nearly always a newer
## position to glide towards, short enough not to feel behind. Played back
## like that, movement is even however unevenly the packets arrive.

const KEEP := 12
## Never show something further back than this (seconds).
const MAX_DELAY := 0.35
## Keep going in the same direction this long when packets stop coming.
const MAX_EXTRAPOLATE := 0.12

var delay := 0.1               ## seconds behind the newest known position
var _snaps: Array = []         ## [sender time (s), Vector3, yaw], oldest first
var _offset := INF             ## our clock minus theirs (s), smallest seen
var _jitter := 0.0
var _last_t := -INF
var interval := 0.05           ## expected seconds between positions


func clear() -> void:
	_snaps.clear()
	_offset = INF
	_last_t = -INF


func is_empty() -> bool:
	return _snaps.is_empty()


## `sender_ms` is the sender's clock in milliseconds (wraps at 2^32).
func push(sender_ms: int, pos: Vector3, yaw: float, local_s := -1.0) -> void:
	var now := local_s if local_s >= 0.0 else Time.get_ticks_msec() / 1000.0
	var t := float(sender_ms) / 1000.0
	if not _snaps.is_empty() and t < _last_t - 1000.0:
		# The sender's clock wrapped (every 49 days) or it restarted.
		clear()
	if t <= _last_t:
		return   # out of order or a repeat
	var off := now - t
	if off < _offset:
		_offset = off
	else:
		# Let the estimate creep back up slowly, in case clocks drift apart.
		_offset += 0.0002
	_jitter = lerpf(_jitter, off - _offset, 0.1)
	delay = clampf(interval * 1.5 + _jitter * 2.0, 0.04, MAX_DELAY)
	if not _snaps.is_empty() and t - _last_t > interval * 2.5:
		# It stood still (nothing was sent): it left from where it was just
		# one step ago, not slowly all the way since the last packet.
		var last: Array = _snaps[_snaps.size() - 1]
		_snaps.push_back([t - interval, last[1], last[2]])
	_last_t = t
	_snaps.push_back([t, pos, yaw])
	if _snaps.size() > KEEP:
		_snaps.pop_front()


## [position, yaw, velocity] to show now, or [] when nothing is known yet.
func sample(local_s := -1.0) -> Array:
	if _snaps.is_empty():
		return []
	var now := local_s if local_s >= 0.0 else Time.get_ticks_msec() / 1000.0
	var at := now - _offset - delay
	var first: Array = _snaps[0]
	if at <= float(first[0]):
		return [first[1], first[2], Vector3.ZERO]
	for i in range(_snaps.size() - 1):
		var a: Array = _snaps[i]
		var b: Array = _snaps[i + 1]
		if at <= float(b[0]):
			var span := float(b[0]) - float(a[0])
			var k := clampf((at - float(a[0])) / span, 0.0, 1.0) if span > 0.0 else 1.0
			var pa: Vector3 = a[1]
			var pb: Vector3 = b[1]
			var vel := (pb - pa) / span if span > 0.0 else Vector3.ZERO
			return [pa.lerp(pb, k), lerp_angle(float(a[2]), float(b[2]), k), vel]
	# Past the newest: carry on briefly, then wait where it was last seen.
	var last: Array = _snaps[_snaps.size() - 1]
	var vel := Vector3.ZERO
	if _snaps.size() >= 2:
		var prev: Array = _snaps[_snaps.size() - 2]
		var span := float(last[0]) - float(prev[0])
		if span > 0.0 and span < 0.5:
			vel = ((last[1] as Vector3) - (prev[1] as Vector3)) / span
	var over := minf(at - float(last[0]), MAX_EXTRAPOLATE)
	if at - float(last[0]) > MAX_EXTRAPOLATE * 3.0:
		vel = Vector3.ZERO
		over = 0.0
	return [(last[1] as Vector3) + vel * over, last[2], vel if over > 0.0 and over < MAX_EXTRAPOLATE else Vector3.ZERO]


## True once the actor has been still at its newest position for a while
## (nothing left to play back).
func settled(local_s := -1.0) -> bool:
	if _snaps.is_empty():
		return true
	var now := local_s if local_s >= 0.0 else Time.get_ticks_msec() / 1000.0
	return now - _offset - delay > _last_t + 0.5
