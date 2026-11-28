class_name ModelsMachines
## Machine parts: belts, arms, splitters, hoppers, the bridge, the buffer
## shelf, wall hatches and the bits every machine shares (status lamp, filter
## sign). One family look: charcoal steel frames, mustard safety yellow,
## hazard stripes, a teal accent on the "clever" parts, and painted arrows
## that always show which way things move. Local +Z is the output side.

const FRAME := Color("4a5057")
const FRAME_DARK := Color("33373d")
const YELLOW := Color("e8b434")
const BELT := Color("2b2d32")
const ARROW := Color("f4d35e")
const CLEVER := Color("2f8f88")
const COLD := Color("bfe3ef")
const TOP := 0.72        ## belt surface height (items sit here)


static func build(key: StringName, b: MeshBuilder) -> bool:
	match key:
		&"belt": _belt(b)
		&"belt_curve_l": _belt_curve(b, 1.0)
		&"belt_curve_r": _belt_curve(b, -1.0)
		&"belt_cleat": b.box(Vector3(0, 0.012, 0), Vector3(0.78, 0.024, 0.05), Color("3b3e44"))
		&"belt_bridge": _bridge(b)
		&"splitter": _splitter(b, false)
		&"sorter": _splitter(b, true)
		&"splitter_pointer": _pointer(b, ARROW)
		&"sorter_pointer": _pointer(b, Color("8ff0b0"))
		&"arm_base": _arm_base(b, YELLOW, false)
		&"smart_arm_base": _arm_base(b, CLEVER, true)
		&"long_arm_base": _long_arm_base(b)
		&"arm": _arm(b, 0.6, YELLOW)
		&"smart_arm": _arm(b, 0.6, CLEVER)
		&"long_arm": _arm(b, 1.2, YELLOW)
		&"hopper": _hopper(b, false)
		&"cold_hopper": _hopper(b, true)
		&"hopper_gauge": b.block(Vector3.ZERO, Vector3(0.07, 0.3, 0.02), Color.WHITE)
		&"buffer_shelf": _buffer(b)
		&"machine_lamp": _lamp(b)
		&"machine_lamp_bulb": b.sphere(Vector3(0, 0.17, 0), Vector3(0.07, 0.06, 0.07), Color.WHITE, 1)
		&"filter_sign": _filter_sign(b)
		&"filter_any": _filter_any(b)
		&"wall_hatch": _hatch(b)
		&"chopper_out": _chopper_out(b)
		# Whole parts, for catalog icons and build-mode ghosts.
		&"part_conveyor": _belt(b); _lamp_at(b, Vector3(0.43, 0.58, -0.43))
		&"part_grabber": _arm_base(b, YELLOW, false); b.push_at(Vector3(0, 0.62, 0), PI * 0.75); _arm(b, 0.6, YELLOW); b.pop()
		&"part_smart_arm": _arm_base(b, CLEVER, true); b.push_at(Vector3(0, 0.62, 0), PI * 0.75); _arm(b, 0.6, CLEVER); b.pop(); _filter_sign_at(b, Vector3(0, 1.0, 0))
		&"part_long_arm": _long_arm_base(b); b.push_at(Vector3(0, 0.98, 0), PI * 0.75); _arm(b, 1.2, YELLOW); b.pop()
		&"part_splitter": _splitter(b, false); b.push_at(Vector3(0, TOP + 0.02, 0)); _pointer(b, ARROW); b.pop()
		&"part_sorter": _splitter(b, true); b.push_at(Vector3(0, TOP + 0.02, 0)); _pointer(b, Color("8ff0b0")); b.pop(); _filter_sign_at(b, Vector3(0, 1.22, -0.28))
		&"part_belt_bridge": _bridge(b)
		&"part_hopper": _hopper(b, false)
		&"part_cold_hopper": _hopper(b, true)
		&"part_buffer_shelf": _buffer(b)
		_: return build_serving(key, b)   # hook: A3 (serving and returning parts, at the end of the file)
	return true


# -----------------------------------------------------------------------------
# Shared pieces
# -----------------------------------------------------------------------------

## A flat arrow lying on the XZ plane from `from` to `to` (tip at `to`).
static func flat_arrow(b: MeshBuilder, from: Vector3, to: Vector3, width: float, col: Color) -> void:
	var d := to - from
	d.y = 0.0
	var len := d.length()
	if len < 0.01:
		return
	var f := d / len
	var side := Vector3(f.z, 0, -f.x)
	var head := minf(width * 1.6, len * 0.5)
	var neck := to - f * head
	var hw := width * 0.5
	var y := Vector3(0, from.y, 0)
	var p0 := Vector3(from.x, 0, from.z)
	var pn := Vector3(neck.x, 0, neck.z)
	var pt := Vector3(to.x, 0, to.z)
	b.face(PackedVector3Array([p0 + side * hw + y, pn + side * hw + y, pn - side * hw + y, p0 - side * hw + y]), col, Vector3.UP)
	b.face(PackedVector3Array([pn + side * width * 1.2 + y, pt + y, pn - side * width * 1.2 + y]), col, Vector3.UP)


## A chevron (>) painted flat at height y, pointing along +Z.
static func chevron(b: MeshBuilder, c: Vector3, w: float, col: Color) -> void:
	var t := w * 0.32
	var h := w * 0.55
	for s in [-1.0, 1.0]:
		var outer := Vector3(s * w * 0.5, 0, -h * 0.5)
		var tip := Vector3(0, 0, h * 0.5)
		b.face(PackedVector3Array([c + outer, c + tip, c + tip - Vector3(0, 0, t), c + outer - Vector3(0, 0, t)]), col, Vector3.UP)


## Diagonal hazard stripes on a vertical face (facing +Z) of size w × h.
static func hazard(b: MeshBuilder, c: Vector3, w: float, h: float, n := 4) -> void:
	b.box(c, Vector3(w, h, 0.012), FRAME_DARK)
	var step := w / n
	for k in n:
		var x := -w * 0.5 + step * (k + 0.5)
		b.push_at(c + Vector3(x, 0, 0.008), 0.0, Vector3.ONE, 0.0, 0.6)
		b.box(Vector3.ZERO, Vector3(step * 0.45, h * 1.35, 0.008), YELLOW)
		b.pop()


## The status lamp's post and cup (the bulb is a separate mesh so it can
## change colour): tall enough to show over what the machine carries.
static func _lamp(b: MeshBuilder) -> void:
	b.cyl(Vector3.ZERO, 0.03, 0.12, FRAME_DARK, 6, 0.008)
	b.cyl(Vector3(0, 0.1, 0), 0.08, 0.04, FRAME_DARK, 8, 0.008)


static func _lamp_at(b: MeshBuilder, p: Vector3) -> void:
	b.push_at(p)
	_lamp(b)
	b.sphere(Vector3(0, 0.17, 0), Vector3(0.07, 0.06, 0.07), Color("5fe08a"), 1)
	b.pop()


static func _filter_sign(b: MeshBuilder) -> void:
	# A little tray on a stalk the filter's item sits on, ringed in teal.
	b.cyl(Vector3(0, -0.12, 0), 0.018, 0.12, FRAME_DARK, 6)
	b.cyl(Vector3(0, 0, 0), 0.17, 0.035, CLEVER, 10, 0.01)
	b.cyl(Vector3(0, 0.03, 0), 0.14, 0.012, Color("f6eedf"), 10)


static func _filter_sign_at(b: MeshBuilder, p: Vector3) -> void:
	b.push_at(p)
	_filter_sign(b)
	b.pop()


## "Anything": four grey dots on the empty tray.
static func _filter_any(b: MeshBuilder) -> void:
	for k in 4:
		var a := TAU * k / 4.0 + PI / 4.0
		b.cyl(Vector3(cos(a) * 0.06, 0.04, sin(a) * 0.06), 0.022, 0.02, Color("9aa1a8"), 6)


static func _legs(b: MeshBuilder, x: float, z: float, h: float, col := FRAME) -> void:
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			b.block(Vector3(sx * x, 0, sz * z), Vector3(0.07, h, 0.07), col, 0.012)
			b.block(Vector3(sx * x, 0, sz * z), Vector3(0.1, 0.03, 0.1), FRAME_DARK, 0.008)


# -----------------------------------------------------------------------------
# Belts
# -----------------------------------------------------------------------------

static func _belt_frame(b: MeshBuilder) -> void:
	_legs(b, 0.36, 0.38, TOP - 0.1)
	b.block(Vector3(0, 0.14, 0), Vector3(0.74, 0.03, 0.82), FRAME)


static func _belt(b: MeshBuilder) -> void:
	_belt_frame(b)
	# Side rails with painted arrows on top.
	for x in [-0.45, 0.45]:
		b.block(Vector3(x, TOP - 0.16, 0), Vector3(0.09, 0.2, 1.0), YELLOW, 0.02)
		for k in 3:
			chevron(b, Vector3(x, TOP + 0.042, -0.32 + k * 0.32), 0.07, FRAME_DARK)
	b.block(Vector3(0, TOP - 0.07, 0), Vector3(0.81, 0.07, 1.0), BELT)
	# Rollers at both ends.
	for z in [-0.48, 0.48]:
		b.push_at(Vector3(0, TOP - 0.035, z), 0.0, Vector3.ONE, 0.0, PI / 2.0)
		b.cyl(Vector3(0, -0.41, 0), 0.04, 0.82, Color("5d636a"), 8)
		b.pop()
	# Big arrows painted on the belt between the cleats.
	for z in [-0.2, 0.2]:
		chevron(b, Vector3(0, TOP + 0.002, z), 0.4, ARROW)
	# Output end cap: a yellow lip with a dark arrow.
	b.box(Vector3(0, TOP - 0.16, 0.505), Vector3(0.72, 0.1, 0.02), FRAME_DARK)


## A corner: fed from the machine's left (sgn 1, local +X) or right (sgn −1),
## turning out of the front. The belt runs on a quarter circle around the
## corner between the entry side and the front.
static func _belt_curve(b: MeshBuilder, sgn: float) -> void:
	_belt_frame(b)
	# A steel deck under the bend so the piece still fills its square.
	b.block(Vector3(0, TOP - 0.2, 0), Vector3(0.92, 0.12, 1.0), FRAME, 0.02)
	var c := Vector3(0.5 * sgn, 0, 0.5)   # centre of the bend
	var segs := 8
	var r_in := 0.09
	var r_out := 0.91
	for i in segs:
		var t0 := float(i) / segs
		var t1 := float(i + 1) / segs
		var p := func(t: float, r: float, y: float) -> Vector3:
			# t = 0 at the entry side, 1 at the front.
			var ang := t * PI * 0.5
			var dir := Vector3(-sgn * sin(ang), 0, -cos(ang))
			return c + dir * r + Vector3(0, y, 0)
		var y := TOP
		# Belt surface
		b.face(PackedVector3Array([p.call(t0, r_in + 0.02, y), p.call(t0, r_out - 0.02, y), p.call(t1, r_out - 0.02, y), p.call(t1, r_in + 0.02, y)]), BELT, Vector3.UP)
		b.face(PackedVector3Array([p.call(t0, r_out - 0.02, y), p.call(t1, r_out - 0.02, y), p.call(t1, r_out - 0.02, y - 0.07), p.call(t0, r_out - 0.02, y - 0.07)]), BELT, (p.call((t0 + t1) * 0.5, 1.0, 0) - c))
		# Rails, inner and outer
		for rr in [[r_in - 0.03, r_in + 0.05], [r_out - 0.04, r_out + 0.05]]:
			var lo: float = rr[0]
			var hi: float = rr[1]
			var yt := y + 0.04
			var yb := y - 0.2
			b.face(PackedVector3Array([p.call(t0, lo, yt), p.call(t0, hi, yt), p.call(t1, hi, yt), p.call(t1, lo, yt)]), YELLOW, Vector3.UP)
			b.face(PackedVector3Array([p.call(t0, hi, yt), p.call(t1, hi, yt), p.call(t1, hi, yb), p.call(t0, hi, yb)]), YELLOW, (p.call((t0 + t1) * 0.5, 1.0, 0) - c))
			b.face(PackedVector3Array([p.call(t0, lo, yt), p.call(t1, lo, yt), p.call(t1, lo, yb), p.call(t0, lo, yb)]), YELLOW.darkened(0.1), -(p.call((t0 + t1) * 0.5, 1.0, 0) - c))
	# Arrows along the bend.
	for t in [0.25, 0.75]:
		var ang: float = t * PI * 0.5
		var pos := c + Vector3(-sgn * sin(ang), 0, -cos(ang)) * 0.5 + Vector3(0, TOP + 0.003, 0)
		var tangent := Vector3(-sgn * cos(ang), 0, sin(ang))
		b.push_at(pos, atan2(tangent.x, tangent.z))
		chevron(b, Vector3.ZERO, 0.34, ARROW)
		b.pop()


static func _bridge(b: MeshBuilder) -> void:
	_belt(b)
	# Posts and a raised cross belt along X at 1.12.
	var hy := 1.12
	for x in [-0.36, 0.36]:
		for z in [-0.43, 0.43]:
			b.block(Vector3(x, TOP - 0.06, z), Vector3(0.07, hy - TOP + 0.02, 0.07), FRAME, 0.01)
	b.block(Vector3(0, hy - 0.06, 0), Vector3(1.0, 0.06, 0.5), BELT)
	for z in [-0.29, 0.29]:
		b.block(Vector3(0, hy - 0.12, z), Vector3(1.0, 0.16, 0.08), CLEVER, 0.02)
	# Double arrows on the high lane (it runs either way across).
	for x in [-0.25, 0.25]:
		b.push_at(Vector3(x, hy + 0.002, 0), PI * 0.5 if x > 0 else -PI * 0.5)
		chevron(b, Vector3.ZERO, 0.3, Color("bff3ef"))
		b.pop()
	hazard(b, Vector3(0, hy - 0.04, 0.335), 0.9, 0.06, 6)


# -----------------------------------------------------------------------------
# Splitter and sorter
# -----------------------------------------------------------------------------

static func _splitter(b: MeshBuilder, sorting: bool) -> void:
	_legs(b, 0.36, 0.36, TOP - 0.1)
	var body := CLEVER if sorting else YELLOW
	# Octagonal turntable deck on a box.
	b.block(Vector3(0, TOP - 0.2, 0), Vector3(0.9, 0.16, 0.9), body, 0.03)
	b.cyl(Vector3(0, TOP - 0.05, 0), 0.44, 0.05, BELT, 8, 0.01, Color(0, 0, 0, 0), -1.0, PI / 8.0)
	# Input mouth at the back.
	b.block(Vector3(0, TOP - 0.2, -0.47), Vector3(0.6, 0.24, 0.06), FRAME_DARK, 0.01)
	# Output mouths: front, left, right with painted arrows.
	for d in [Vector3(0, 0, 1), Vector3(1, 0, 0), Vector3(-1, 0, 0)]:
		var at: Vector3 = d * 0.47
		var w := Vector3(0.5, 0.08, 0.06) if d.x == 0.0 else Vector3(0.06, 0.08, 0.5)
		b.block(at + Vector3(0, TOP - 0.06, 0), w, FRAME_DARK, 0.01)
		var tip: Vector3 = d * 0.47
		var from: Vector3 = d * 0.3
		var col := ARROW if not sorting or d.z > 0.0 else Color("dfe4e8")
		if sorting and d.x > 0.0:
			continue   # sorters only turn off to the right (left as a fallback)
		flat_arrow(b, from + Vector3(0, TOP - 0.11, 0) + d * 0.0, tip + Vector3(0, TOP - 0.11, 0) + d * 0.04, 0.08, col)
	if sorting:
		# A sensor arch over the deck.
		for x in [-0.4, 0.4]:
			b.block(Vector3(x, TOP - 0.05, -0.28), Vector3(0.06, 0.42, 0.06), FRAME, 0.01)
		b.block(Vector3(0, TOP + 0.35, -0.28), Vector3(0.86, 0.07, 0.08), FRAME_DARK, 0.015)
		b.box(Vector3(0, TOP + 0.33, -0.235), Vector3(0.3, 0.03, 0.01), Color("8ff0b0"))


## The turntable arrow: points along +Z (turned toward the next output).
static func _pointer(b: MeshBuilder, col: Color) -> void:
	b.cyl(Vector3.ZERO, 0.07, 0.03, FRAME_DARK, 8)
	flat_arrow(b, Vector3(0, 0.032, -0.05), Vector3(0, 0.032, 0.36), 0.12, col)


# -----------------------------------------------------------------------------
# Arms
# -----------------------------------------------------------------------------

static func _arm_base(b: MeshBuilder, col: Color, smart: bool) -> void:
	b.block(Vector3(0, 0, 0), Vector3(0.7, 0.08, 0.7), FRAME_DARK, 0.02)
	# Painted arrow on the plate: back to front.
	flat_arrow(b, Vector3(0, 0.082, -0.32), Vector3(0, 0.082, 0.33), 0.09, ARROW)
	b.cyl(Vector3(0, 0.08, 0), 0.25, 0.46, col, 8, 0.03)
	b.cyl(Vector3(0, 0.54, 0), 0.19, 0.08, FRAME_DARK, 8, 0.02)
	for k in 4:
		var a := TAU * k / 4.0 + PI / 4.0
		b.box(Vector3(cos(a) * 0.26, 0.24, sin(a) * 0.26), Vector3(0.06, 0.2, 0.06), FRAME_DARK)
	if smart:
		# A sensor eye looking at what it picks up.
		b.box(Vector3(0, 0.36, -0.25), Vector3(0.16, 0.1, 0.05), FRAME_DARK, 0.01)
		b.box(Vector3(0, 0.36, -0.277), Vector3(0.08, 0.05, 0.01), Color("8ff0b0"))


static func _long_arm_base(b: MeshBuilder) -> void:
	b.block(Vector3(0, 0, 0), Vector3(0.8, 0.08, 0.8), FRAME_DARK, 0.02)
	flat_arrow(b, Vector3(0, 0.082, -0.36), Vector3(0, 0.082, 0.38), 0.09, ARROW)
	b.cyl(Vector3(0, 0.08, 0), 0.2, 0.84, YELLOW, 8, 0.03)
	hazard(b, Vector3(0, 0.3, 0.205), 0.26, 0.16, 3)
	b.cyl(Vector3(0, 0.9, 0), 0.17, 0.08, FRAME_DARK, 8, 0.02)
	# Counterweight feet.
	for x in [-0.3, 0.3]:
		b.block(Vector3(x, 0.08, 0), Vector3(0.14, 0.12, 0.6), FRAME, 0.02)


## Pivot at the origin; the arm reaches `length` toward -Z (the pick-up side
## at yaw 0) and ends in a gripper.
static func _arm(b: MeshBuilder, length: float, col: Color) -> void:
	b.cyl(Vector3.ZERO, 0.1, 0.12, FRAME, 8, 0.02)
	b.box(Vector3(0, 0.08, -length * 0.5), Vector3(0.1, 0.08, length), col, 0.025)
	if length > 0.8:
		# Truss bracing under a long boom.
		for k in 3:
			var z := -0.2 - k * (length - 0.3) / 3.0
			b.box(Vector3(0, 0.02, z), Vector3(0.06, 0.05, 0.05), FRAME_DARK)
		b.box(Vector3(0, -0.01, -length * 0.5), Vector3(0.04, 0.03, length * 0.9), FRAME, 0.008)
	b.box(Vector3(0, 0.04, -length), Vector3(0.16, 0.08, 0.1), FRAME_DARK, 0.02)
	for x in [-0.06, 0.06]:
		b.box(Vector3(x, -0.02, -length - 0.02), Vector3(0.03, 0.1, 0.06), Color("c3cacd"), 0.008)


# -----------------------------------------------------------------------------
# Feeding and holding
# -----------------------------------------------------------------------------

static func _hopper(b: MeshBuilder, cold: bool) -> void:
	var body := COLD if cold else YELLOW
	var trim := Color("e9f6fb") if cold else FRAME_DARK
	_legs(b, 0.38, 0.36, 0.5)
	# Shelf for empty crates between the legs.
	b.block(Vector3(0, 0.08, 0), Vector3(0.82, 0.03, 0.78), FRAME)
	# The bin: an open box the crate sits in, walls slanting toward the chute.
	var y0 := 0.5
	b.block(Vector3(0, y0, 0), Vector3(0.9, 0.08, 0.84), FRAME_DARK, 0.015)
	for x in [-0.43, 0.43]:
		b.block(Vector3(x, y0 + 0.08, -0.02), Vector3(0.05, 0.28, 0.8), body, 0.015)
	b.block(Vector3(0, y0 + 0.08, -0.4), Vector3(0.9, 0.28, 0.05), body, 0.015)
	b.block(Vector3(0, y0 + 0.08, 0.27), Vector3(0.9, 0.18, 0.05), body, 0.015)
	# Rim round the open top.
	for x in [-0.45, 0.45]:
		b.block(Vector3(x, y0 + 0.36, -0.02), Vector3(0.06, 0.04, 0.86), trim, 0.01)
	for z in [-0.43, 0.27]:
		b.block(Vector3(0, y0 + 0.36 - (0.1 if z > 0.0 else 0.0), z), Vector3(0.94, 0.04, 0.06), trim, 0.01)
	# Funnel floor sloping down to the chute.
	b.block(Vector3(0, y0 + 0.07, -0.04), Vector3(0.8, 0.03, 0.66), FRAME)
	# Chute out of the front where one unit waits.
	b.block(Vector3(0, 0.62, 0.38), Vector3(0.46, 0.04, 0.22), FRAME, 0.01)
	for x in [-0.23, 0.23]:
		b.block(Vector3(x, 0.62, 0.38), Vector3(0.03, 0.1, 0.22), body.darkened(0.1), 0.005)
	flat_arrow(b, Vector3(0, 0.665, 0.29), Vector3(0, 0.665, 0.5), 0.07, ARROW if not cold else Color("2f8f88"))
	# Gauge window on the front face (the level bar is a separate node).
	b.box(Vector3(-0.3, y0 + 0.2, 0.30), Vector3(0.12, 0.24, 0.012), Color("1f2226"))
	if cold:
		# Frosted lid edge and a snowflake badge.
		for k in 3:
			var a := PI * k / 3.0
			b.push_at(Vector3(0.28, y0 + 0.18, 0.3), 0.0, Vector3.ONE, 0.0, a)
			b.box(Vector3.ZERO, Vector3(0.12, 0.02, 0.01), Color("2f8f88"))
			b.pop()
	else:
		hazard(b, Vector3(0.24, y0 + 0.18, 0.302), 0.26, 0.1, 3)


static func _buffer(b: MeshBuilder) -> void:
	_legs(b, 0.38, 0.38, TOP - 0.1)
	b.block(Vector3(0, TOP - 0.12, 0), Vector3(0.92, 0.1, 0.92), YELLOW, 0.025)
	b.block(Vector3(0, TOP - 0.03, 0), Vector3(0.86, 0.03, 0.86), Color("5d636a"))
	# Four numbered spots: 1 (next out) at the front left.
	var spots := [Vector2(-0.2, 0.2), Vector2(0.2, 0.2), Vector2(-0.2, -0.2), Vector2(0.2, -0.2)]
	for i in spots.size():
		var s: Vector2 = spots[i]
		b.block(Vector3(s.x, TOP, s.y), Vector3(0.34, 0.006, 0.34), BELT)
		for k in i + 1:
			b.box(Vector3(s.x - 0.12 + k * 0.05, TOP + 0.008, s.y + 0.13), Vector3(0.025, 0.004, 0.025), ARROW)
	# Low fence on the back and sides; open at the front with an arrow.
	b.block(Vector3(0, TOP, -0.44), Vector3(0.9, 0.08, 0.04), FRAME_DARK, 0.01)
	for x in [-0.44, 0.44]:
		b.block(Vector3(x, TOP, 0), Vector3(0.04, 0.08, 0.9), FRAME_DARK, 0.01)
	b.block(Vector3(0, TOP, 0), Vector3(0.03, 0.04, 0.8), FRAME_DARK)
	b.block(Vector3(0, TOP, 0), Vector3(0.8, 0.04, 0.03), FRAME_DARK)
	flat_arrow(b, Vector3(0, TOP - 0.07, 0.4), Vector3(0, TOP - 0.07, 0.52), 0.1, FRAME_DARK)
	hazard(b, Vector3(0, TOP - 0.07, 0.462), 0.8, 0.07, 6)


static func _chopper_out(b: MeshBuilder) -> void:
	flat_arrow(b, Vector3(0, 0, -0.05), Vector3(0, 0, 0.16), 0.08, ARROW)


# -----------------------------------------------------------------------------
# Wall hatch
# -----------------------------------------------------------------------------

## A small framed hole through a wall at belt height, with rubber flaps. The
## wall runs along X; the hole goes through along Z.
static func _hatch(b: MeshBuilder) -> void:
	var w := 0.62
	var h := 0.42
	var y := TOP - 0.06
	var depth := 0.5   # a short tunnel standing well proud of both faces
	# Dark tunnel through the wall (slightly thicker than the wall).
	b.block(Vector3(0, y, 0), Vector3(w, h, 0.212), Color("15171a"))
	# Steel tunnel sides, a yellow hood on top and a lip below, both sides.
	for s in [-1.0, 1.0]:
		b.block(Vector3(s * (w * 0.5 + 0.04), y - 0.04, 0), Vector3(0.08, h + 0.08, depth), FRAME, 0.015)
	b.block(Vector3(0, y + h, 0), Vector3(w + 0.16, 0.09, depth + 0.04), YELLOW, 0.02)
	b.block(Vector3(0, y - 0.05, 0), Vector3(w + 0.16, 0.05, depth + 0.04), FRAME_DARK, 0.01)
	for s in [-1.0, 1.0]:
		# Rubber flaps at each mouth, and an arrow both ways on the hood.
		for k in 5:
			var x := -w * 0.5 + w * (k + 0.5) / 5.0
			b.box(Vector3(x, y + h * 0.55, s * (depth * 0.5 - 0.02)), Vector3(w / 5.0 - 0.012, h * 0.85, 0.012), Color("3a3d43"))
		hazard(b, Vector3(0, y + h + 0.045, s * (depth * 0.5 + 0.027)), w + 0.12, 0.07, 6)
		flat_arrow(b, Vector3(0, y + h + 0.092, 0), Vector3(0, y + h + 0.092, s * (depth * 0.5 + 0.01)), 0.1, FRAME_DARK)


# =============================================================================
# Serving and returning (package A3, Machines III): the dining belt, the
# heated pass, the dish drop, the table board and the order pad. The same
# steel frames, lamps and painted arrows as the kitchen parts, with a warm
# terracotta trim (and wood skirts in the dining room) for the serving side.
# =============================================================================

const SERVE := Color("d9724a")
const SERVE_DARK := Color("a8523a")
const SKIRT := Color("8a5a3c")
const HEAT := Color("ffb45a")


static func build_serving(key: StringName, b: MeshBuilder) -> bool:
	match key:
		&"dining_belt": _dining_belt(b)
		&"dining_belt_curve_l": _dining_curve(b, 1.0)
		&"dining_belt_curve_r": _dining_curve(b, -1.0)
		&"dining_cleat": b.box(Vector3(0, 0.01, 0), Vector3(0.7, 0.02, 0.045), Color("e9dfcf"))
		&"heated_pass": _heated_pass(b)
		&"heat_lamp_glow": b.box(Vector3.ZERO, Vector3(0.78, 0.02, 0.12), Color.WHITE)
		&"dish_drop": _dish_drop(b)
		&"status_board": _status_board(b)
		&"board_tile": b.box(Vector3.ZERO, Vector3(0.16, 0.22, 0.02), Color.WHITE, 0.006)
		&"board_stripe": b.box(Vector3.ZERO, Vector3(0.15, 0.04, 0.008), Color.WHITE)
		&"board_bar": b.box(Vector3(0.07, 0, 0), Vector3(0.14, 0.022, 0.008), Color.WHITE)
		&"board_dot": b.box(Vector3.ZERO, Vector3(0.05, 0.05, 0.008), FRAME_DARK, 0.004)
		&"order_pad": _order_pad(b)
		&"order_pad_screen": _pad_screen(b, Color.WHITE)
		&"part_dining_belt": _dining_belt(b); _lamp_at(b, Vector3(0.43, 0.58, -0.43))
		&"part_heated_pass": _heated_pass(b); _lamp_at(b, Vector3(0.44, 1.5, -0.2))
		&"part_dish_drop": _dish_drop(b); _lamp_at(b, Vector3(0.4, 0.72, -0.4))
		&"part_status_board": _status_board(b); _board_preview(b)
		&"part_order_pad": _order_pad(b); _pad_screen(b, Color("5fd0c8"))
		_: return false
	return true


## A belt for the dining room: the kitchen belt's frame and arrows behind a
## wooden skirt, with terracotta rails and cream slats a plate rides on.
static func _dining_belt(b: MeshBuilder) -> void:
	_dining_skirt(b)
	for x in [-0.45, 0.45]:
		b.block(Vector3(x, TOP - 0.16, 0), Vector3(0.09, 0.2, 1.0), SERVE, 0.02)
		for k in 3:
			chevron(b, Vector3(x, TOP + 0.042, -0.32 + k * 0.32), 0.07, Color("f6eedf"))
	b.block(Vector3(0, TOP - 0.07, 0), Vector3(0.81, 0.07, 1.0), BELT)
	for z in [-0.48, 0.48]:
		b.push_at(Vector3(0, TOP - 0.035, z), 0.0, Vector3.ONE, 0.0, PI / 2.0)
		b.cyl(Vector3(0, -0.41, 0), 0.04, 0.82, Color("5d636a"), 8)
		b.pop()
	for z in [-0.2, 0.2]:
		chevron(b, Vector3(0, TOP + 0.002, z), 0.4, ARROW)
	b.box(Vector3(0, TOP - 0.16, 0.505), Vector3(0.72, 0.1, 0.02), FRAME_DARK)


## Wooden side panels down to the floor (no bare legs in the dining room)
## with a dark kick plate, over the usual steel frame.
static func _dining_skirt(b: MeshBuilder) -> void:
	_legs(b, 0.36, 0.38, TOP - 0.1)
	b.block(Vector3(0, 0.14, 0), Vector3(0.74, 0.03, 0.82), FRAME)
	for x in [-0.43, 0.43]:
		b.block(Vector3(x, 0.0, 0), Vector3(0.05, 0.08, 0.98), FRAME_DARK, 0.01)
		b.block(Vector3(x, 0.08, 0), Vector3(0.045, TOP - 0.34, 0.96), SKIRT, 0.01)
		for z in [-0.3, 0.0, 0.3]:
			b.box(Vector3(x * 1.06, 0.3, z), Vector3(0.008, 0.2, 0.22), SKIRT.lightened(0.15))


static func _dining_curve(b: MeshBuilder, sgn: float) -> void:
	_dining_skirt(b)
	b.block(Vector3(0, TOP - 0.2, 0), Vector3(0.92, 0.12, 1.0), FRAME, 0.02)
	var c := Vector3(0.5 * sgn, 0, 0.5)
	var segs := 8
	var r_in := 0.09
	var r_out := 0.91
	for i in segs:
		var t0 := float(i) / segs
		var t1 := float(i + 1) / segs
		var p := func(t: float, r: float, y: float) -> Vector3:
			var ang := t * PI * 0.5
			var dir := Vector3(-sgn * sin(ang), 0, -cos(ang))
			return c + dir * r + Vector3(0, y, 0)
		var y := TOP
		b.face(PackedVector3Array([p.call(t0, r_in + 0.02, y), p.call(t0, r_out - 0.02, y), p.call(t1, r_out - 0.02, y), p.call(t1, r_in + 0.02, y)]), BELT, Vector3.UP)
		for rr in [[r_in - 0.03, r_in + 0.05], [r_out - 0.04, r_out + 0.05]]:
			var lo: float = rr[0]
			var hi: float = rr[1]
			var yt := y + 0.04
			var yb := y - 0.2
			b.face(PackedVector3Array([p.call(t0, lo, yt), p.call(t0, hi, yt), p.call(t1, hi, yt), p.call(t1, lo, yt)]), SERVE, Vector3.UP)
			b.face(PackedVector3Array([p.call(t0, hi, yt), p.call(t1, hi, yt), p.call(t1, hi, yb), p.call(t0, hi, yb)]), SERVE, (p.call((t0 + t1) * 0.5, 1.0, 0) - c))
			b.face(PackedVector3Array([p.call(t0, lo, yt), p.call(t1, lo, yt), p.call(t1, lo, yb), p.call(t0, lo, yb)]), SERVE_DARK, -(p.call((t0 + t1) * 0.5, 1.0, 0) - c))
	for t in [0.25, 0.75]:
		var ang: float = t * PI * 0.5
		var pos := c + Vector3(-sgn * sin(ang), 0, -cos(ang)) * 0.5 + Vector3(0, TOP + 0.003, 0)
		var tangent := Vector3(-sgn * cos(ang), 0, sin(ang))
		b.push_at(pos, atan2(tangent.x, tangent.z))
		chevron(b, Vector3.ZERO, 0.34, ARROW)
		b.pop()


## The pass: a steel shelf with four dish spots (one chilled, pale blue)
## under a gantry of heat lamps; arrows on the back edge show it takes
## dishes from behind, and the open front is where they are picked up.
static func _heated_pass(b: MeshBuilder) -> void:
	_legs(b, 0.38, 0.38, 0.72)
	b.block(Vector3(0, 0.14, 0), Vector3(0.8, 0.03, 0.8), FRAME)
	b.block(Vector3(0, 0.7, 0), Vector3(0.94, 0.08, 0.94), SERVE, 0.025)
	b.block(Vector3(0, 0.78, 0), Vector3(0.88, 0.025, 0.88), Pal.STEEL)
	var spots := [Vector2(-0.2, 0.2), Vector2(0.2, 0.2), Vector2(-0.2, -0.2), Vector2(0.2, -0.2)]
	for i in spots.size():
		var s: Vector2 = spots[i]
		b.block(Vector3(s.x, 0.805, s.y), Vector3(0.34, 0.006, 0.34), COLD if i == 3 else Pal.STEEL_DARK)
	# Back lip with arrows pointing in; open front with a hazard edge.
	b.block(Vector3(0, 0.8, -0.45), Vector3(0.92, 0.07, 0.04), FRAME_DARK, 0.01)
	for x in [-0.25, 0.25]:
		flat_arrow(b, Vector3(x, 0.873, -0.5), Vector3(x, 0.873, -0.38), 0.07, ARROW)
	hazard(b, Vector3(0, 0.735, 0.472), 0.86, 0.06, 6)
	# The gantry: two posts at the back and a hood with two lamp bars.
	for x in [-0.44, 0.44]:
		b.block(Vector3(x, 0.8, -0.4), Vector3(0.06, 0.62, 0.06), FRAME, 0.01)
	b.box(Vector3(0, 1.46, -0.33), Vector3(0.98, 0.08, 0.3), FRAME_DARK, 0.02)
	b.box(Vector3(0, 1.51, -0.33), Vector3(0.9, 0.03, 0.24), SERVE, 0.01)
	b.box(Vector3(0, 1.415, -0.33), Vector3(0.84, 0.03, 0.2), Color("3a3d43"))


## A grey bus tub on a yellow stand with a chute out of the front.
static func _dish_drop(b: MeshBuilder) -> void:
	_legs(b, 0.36, 0.34, 0.5)
	b.block(Vector3(0, 0.08, 0), Vector3(0.78, 0.03, 0.74), FRAME)
	b.block(Vector3(0, 0.48, 0), Vector3(0.9, 0.08, 0.86), YELLOW, 0.02)
	var tub := Color("7d858c")
	b.block(Vector3(0, 0.56, -0.05), Vector3(0.74, 0.04, 0.62), tub.darkened(0.2))
	for x in [-0.37, 0.37]:
		b.block(Vector3(x, 0.56, -0.05), Vector3(0.04, 0.22, 0.64), tub, 0.012)
	b.block(Vector3(0, 0.56, -0.36), Vector3(0.78, 0.22, 0.04), tub, 0.012)
	b.block(Vector3(0, 0.56, 0.26), Vector3(0.78, 0.14, 0.04), tub, 0.012)
	# Chute and arrow out of the front.
	b.block(Vector3(0, 0.6, 0.38), Vector3(0.46, 0.04, 0.22), FRAME, 0.01)
	for x in [-0.23, 0.23]:
		b.block(Vector3(x, 0.6, 0.38), Vector3(0.03, 0.1, 0.22), YELLOW.darkened(0.1), 0.005)
	flat_arrow(b, Vector3(0, 0.645, 0.29), Vector3(0, 0.645, 0.5), 0.07, ARROW)
	hazard(b, Vector3(0, 0.52, 0.432), 0.8, 0.07, 6)
	# A dirty-plate badge on the side.
	b.push_at(Vector3(0.455, 0.36, 0), PI * 0.5)
	b.cyl(Vector3.ZERO, 0.09, 0.012, Color("f6eedf"), 10)
	b.cyl(Vector3(0, 0.012, 0), 0.05, 0.004, Color("8a7a5a"), 10)
	b.pop()


## The table board: a dark panel on two posts, tilted toward the room, under
## a terracotta header. The tiles are separate meshes the board colours.
static func _status_board(b: MeshBuilder) -> void:
	for x in [-0.44, 0.44]:
		b.block(Vector3(x, 0, -0.05), Vector3(0.07, 1.62, 0.07), FRAME, 0.015)
		b.block(Vector3(x, 0, -0.05), Vector3(0.16, 0.04, 0.3), FRAME_DARK, 0.01)
	b.push_at(Vector3(0, 1.36, 0.0), 0.0, Vector3.ONE, -0.42)
	b.box(Vector3(0, 0, 0), Vector3(0.98, 0.62, 0.08), FRAME_DARK, 0.02)
	b.box(Vector3(0, 0, 0.045), Vector3(0.92, 0.56, 0.01), Color("23272c"))
	b.box(Vector3(0, 0.34, 0.0), Vector3(1.0, 0.1, 0.1), SERVE, 0.02)
	for k in 5:
		b.box(Vector3(-0.36 + k * 0.18, 0.34, 0.052), Vector3(0.05, 0.03, 0.005), Color("f6eedf"))
	b.pop()


## Board tiles drawn into the catalog icon.
static func _board_preview(b: MeshBuilder) -> void:
	b.push_at(Vector3(0, 1.36, 0.075), 0.0, Vector3.ONE, -0.42)
	var cols := [Color("ffb23d"), Color("f3ead6"), Color("62cf7a"), Color("a0703f"), Color("41c2b5")]
	for row in 2:
		for col in 5:
			var c: Color = cols[(col + row * 2) % cols.size()]
			b.box(Vector3(-0.36 + col * 0.18, 0.12 - row * 0.25, 0), Vector3(0.16, 0.22, 0.02), c, 0.006)
	b.pop()


## A little order tablet on a weighted stand, for the corner of a table.
static func _order_pad(b: MeshBuilder) -> void:
	b.cyl(Vector3.ZERO, 0.07, 0.018, FRAME_DARK, 10, 0.004)
	b.cyl(Vector3(0, 0.018, 0), 0.014, 0.08, FRAME, 6)
	b.push_at(Vector3(0, 0.0, 0), 0.0, Vector3.ONE, -0.35)
	b.box(Vector3(0, 0.155, 0.0), Vector3(0.19, 0.14, 0.02), Color("2b2d32"), 0.008)
	b.box(Vector3(0, 0.235, 0.0), Vector3(0.19, 0.02, 0.022), SERVE, 0.004)
	b.pop()


static func _pad_screen(b: MeshBuilder, col: Color) -> void:
	b.push_at(Vector3.ZERO, 0.0, Vector3.ONE, -0.35)
	b.box(Vector3(0, 0.15, 0.012), Vector3(0.15, 0.1, 0.008), col)
	b.pop()
