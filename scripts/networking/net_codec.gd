class_name NetCodec
extends RefCounted
## Compact wire formats for the high-rate messages (motion), byte-packed and
## quantised: positions to the centimetre (±327 m), turns to 1/65536 of a
## circle, stick tilt to 1/127. Anything malformed decodes to empty, never
## to garbage.
##
## Host -> clients, every moving actor that changed (`pack_motion`):
##   u32 host msec | rows of: u32 id, s16 x cm, s16 z cm, u16 yaw, u8 anim (255: none)
## Client -> host, one player (`pack_player`):
##   u32 client msec | s16 x cm | s16 z cm | u16 yaw | s8 move x | s8 move y

const ROW := 11
const PLAYER := 12
const NO_ANIM := 255
const POS_LIMIT := 327.0


static func q_pos(v: float) -> int:
	return clampi(roundi(clampf(v, -POS_LIMIT, POS_LIMIT) * 100.0), -32767, 32767)


static func q_yaw(v: float) -> int:
	return int(roundi(wrapf(v, 0.0, TAU) / TAU * 65536.0)) & 0xFFFF


static func dq_yaw(q: int) -> float:
	return wrapf(float(q) / 65536.0 * TAU, -PI, PI)


static func now_ms() -> int:
	return Time.get_ticks_msec() & 0xFFFFFFFF


## One actor's row, quantised (also what "did it move?" is judged by).
static func motion_row(id: int, m: Array) -> PackedInt32Array:
	var anim := NO_ANIM
	if m.size() > 3 and int(m[3]) >= 0 and int(m[3]) < NO_ANIM:
		anim = int(m[3])
	return PackedInt32Array([id, q_pos(float(m[0])), q_pos(float(m[1])), q_yaw(float(m[2])), anim])


static func pack_motion(t_ms: int, rows: Array) -> PackedByteArray:
	var b := PackedByteArray()
	b.resize(4 + rows.size() * ROW)
	b.encode_u32(0, t_ms & 0xFFFFFFFF)
	var o := 4
	for r in rows:
		var row: PackedInt32Array = r
		b.encode_u32(o, row[0] & 0xFFFFFFFF)
		b.encode_s16(o + 4, row[1])
		b.encode_s16(o + 6, row[2])
		b.encode_u16(o + 8, row[3])
		b.encode_u8(o + 10, row[4])
		o += ROW
	return b


## {"t": host msec, "rows": [[id, x, z, yaw, anim (-1 none)], ...]}, or {}.
static func unpack_motion(b: PackedByteArray) -> Dictionary:
	if b.size() < 4 or (b.size() - 4) % ROW != 0:
		return {}
	var rows := []
	var o := 4
	while o < b.size():
		var anim := b.decode_u8(o + 10)
		rows.push_back([b.decode_u32(o), b.decode_s16(o + 4) / 100.0, b.decode_s16(o + 6) / 100.0, dq_yaw(b.decode_u16(o + 8)), -1 if anim == NO_ANIM else anim])
		o += ROW
	return {"t": b.decode_u32(0), "rows": rows}


static func pack_player(t_ms: int, pos: Vector3, yaw: float, move: Vector2) -> PackedByteArray:
	var b := PackedByteArray()
	b.resize(PLAYER)
	b.encode_u32(0, t_ms & 0xFFFFFFFF)
	b.encode_s16(4, q_pos(pos.x))
	b.encode_s16(6, q_pos(pos.z))
	b.encode_u16(8, q_yaw(yaw))
	b.encode_s8(10, clampi(roundi(clampf(move.x, -1.0, 1.0) * 127.0), -127, 127))
	b.encode_s8(11, clampi(roundi(clampf(move.y, -1.0, 1.0) * 127.0), -127, 127))
	return b


## {"t", "pos", "yaw", "move"}, or {} when the packet is malformed.
static func unpack_player(b: PackedByteArray) -> Dictionary:
	if b.size() != PLAYER:
		return {}
	return {
		"t": b.decode_u32(0),
		"pos": Vector3(b.decode_s16(4) / 100.0, 0.0, b.decode_s16(6) / 100.0),
		"yaw": dq_yaw(b.decode_u16(8)),
		"move": Vector2(b.decode_s8(10) / 127.0, b.decode_s8(11) / 127.0).limit_length(1.0),
	}


## Button state as bits (grab, use, alt, dash).
static func button_bits(grab: bool, use: bool, alt: bool, dash: bool) -> int:
	return int(grab) | (int(use) << 1) | (int(alt) << 2) | (int(dash) << 3)


## The top-level keys of `now` that differ from `before`, and the keys gone.
static func dict_delta(before: Dictionary, now: Dictionary) -> Array:
	var changed := {}
	var removed := []
	for k in now:
		if not before.has(k) or before[k] != now[k]:
			changed[k] = now[k]
	for k in before:
		if not now.has(k):
			removed.push_back(k)
	return [changed, removed]
