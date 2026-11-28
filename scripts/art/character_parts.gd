class_name CharacterParts
extends RefCounted
## Geometry for people. Every body part, hairstyle, hat, outfit piece, face
## shape and hand prop is built once per *shape* and shared by everyone:
## colours are written as slot codes (skin, shirt, hat...) and swapped for a
## person's real colours when their body is assembled. A whole person is one
## skinned mesh (one draw call), its parts riding on skeleton bones; face
## shapes and props are switched by scaling their bones to nothing.

# --- Bones ---------------------------------------------------------------------
enum {
	ROOT, HIPS, TORSO, HEAD, ARM_L, ARM_R, FORE_L, FORE_R, THIGH_L, THIGH_R,
	SHIN_L, SHIN_R, SKIRT, BROW_L, BROW_R, EYES, EYES_JOY, M_SMILE, M_FLAT,
	M_FROWN, M_OPEN, BLUSH, SWEAT, FUME, P_MENU, P_FORK, P_CUP, P_CARD,
	P_PHONE, P_PAPER, P_KNIFE, P_SPATULA, P_BRUSH, P_WRENCH, P_PAD, P_CLOTH,
	P_CASE, P_FINGER, P_BALLOON, BONE_COUNT,
}
const BONE_NAMES := [
	"root", "hips", "torso", "head", "arm_l", "arm_r", "fore_l", "fore_r", "thigh_l", "thigh_r",
	"shin_l", "shin_r", "skirt", "brow_l", "brow_r", "eyes", "eyes_joy", "m_smile", "m_flat",
	"m_frown", "m_open", "blush", "sweat", "fume", "p_menu", "p_fork", "p_cup", "p_card",
	"p_phone", "p_paper", "p_knife", "p_spatula", "p_brush", "p_wrench", "p_pad", "p_cloth",
	"p_case", "p_finger", "p_balloon",
]
## Bones that are switched on and off (face shapes and props).
const TOGGLES := [EYES_JOY, M_SMILE, M_FLAT, M_FROWN, M_OPEN, BLUSH, SWEAT, FUME,
	P_MENU, P_FORK, P_CUP, P_CARD, P_PHONE, P_PAPER, P_KNIFE, P_SPATULA, P_BRUSH,
	P_WRENCH, P_PAD, P_CLOTH, P_CASE, P_FINGER, P_BALLOON]
## Props each kind of person carries (others have no geometry at all).
const GUEST_PROPS := [P_MENU, P_FORK, P_CUP, P_CARD, P_PHONE, P_PAPER, P_PAD, P_CASE, P_FINGER, P_BALLOON]
const WORK_PROPS := [P_KNIFE, P_SPATULA, P_BRUSH, P_WRENCH, P_PAD, P_CLOTH]

# --- Colour slots ----------------------------------------------------------------
enum { SKIN, HAIR, SHIRT, SHIRT2, PANTS, SHOES, APRON, HAT, HAT2, ACCENT, ACC2, EYE, HANDS, BADGE, SLOT_COUNT }
const LIT_BASE := 32

## Proportions by build (unscaled metres). hip = hip height = leg length.
const BUILDS := {
	&"regular": {"hip": 0.37, "thigh": 0.17, "chest": 0.34, "w": 0.40, "d": 0.27, "sh": 0.255, "leg": 0.095, "up": 0.17, "low": 0.22, "limb": 1.0},
	&"broad": {"hip": 0.37, "thigh": 0.17, "chest": 0.35, "w": 0.48, "d": 0.31, "sh": 0.295, "leg": 0.11, "up": 0.17, "low": 0.22, "limb": 1.15},
	&"slim": {"hip": 0.41, "thigh": 0.20, "chest": 0.36, "w": 0.36, "d": 0.24, "sh": 0.235, "leg": 0.085, "up": 0.18, "low": 0.23, "limb": 0.92},
	&"round": {"hip": 0.35, "thigh": 0.15, "chest": 0.35, "w": 0.46, "d": 0.33, "sh": 0.275, "leg": 0.105, "up": 0.16, "low": 0.21, "limb": 1.08},
	&"kid": {"hip": 0.27, "thigh": 0.12, "chest": 0.27, "w": 0.34, "d": 0.23, "sh": 0.215, "leg": 0.08, "up": 0.13, "low": 0.17, "limb": 0.9},
}
const HEAD_W := 0.44
const HEAD_H := 0.40
const HEAD_D := 0.40
const FACE_Z := 0.2

static var _lits: Array[Color] = []
static var _lit_index := {}
static var _parts := {}
static var _meshes := {}
static var _mesh_order: Array[String] = []
static var _skin: Skin
static var _material: ShaderMaterial
const MESH_CACHE := 96


## A builder that can drop the bevels (the cheap far-away version).
class CharBuilder extends MeshBuilder:
	var low := false

	func box(c: Vector3, s: Vector3, col: Color, bevel := 0.0, top := Color(0, 0, 0, 0)) -> void:
		super.box(c, s, col, 0.0 if low else bevel, top)

	func sphere(c: Vector3, radius: Vector3, col: Color, detail := 1, top := Color(0, 0, 0, 0), wobble := 0.0, seed_value := 0) -> void:
		super.sphere(c, radius, col, 0 if low else detail, top, wobble, seed_value)


## Colour slot `slot`, darkened (<0) or lightened (>0) by `shade`.
static func S(slot: int, shade := 0.0) -> Color:
	return Color8(slot, clampi(128 + int(round(shade * 127.0)), 0, 255), 0)


## A fixed colour (eyes, metal, props).
static func L(col: Color) -> Color:
	var key := col.to_html(false)
	var i: int = _lit_index.get(key, -1)
	if i < 0:
		i = _lits.size()
		_lits.push_back(col)
		_lit_index[key] = i
	return Color8(LIT_BASE + i, 128, 0)


static func build_of(name: StringName) -> Dictionary:
	return BUILDS.get(name, BUILDS[&"regular"])


static func neck_y(bd: Dictionary) -> float:
	return 0.06 + float(bd["chest"])


## Where each bone sits, relative to its parent (no rotation: parts are built
## in their bone's own space).
static func rest(bone: int, bd: Dictionary) -> Vector3:
	var hip: float = bd["hip"]
	var ny := neck_y(bd)
	var sh: float = bd["sh"]
	match bone:
		HIPS: return Vector3(0, hip, 0)
		TORSO: return Vector3.ZERO
		HEAD: return Vector3(0, ny + 0.005, 0)
		ARM_L: return Vector3(-sh, ny - 0.065, 0)
		ARM_R: return Vector3(sh, ny - 0.065, 0)
		FORE_L, FORE_R: return Vector3(0, -float(bd["up"]), 0)
		THIGH_L: return Vector3(-float(bd["leg"]), 0, 0)
		THIGH_R: return Vector3(float(bd["leg"]), 0, 0)
		SHIN_L, SHIN_R: return Vector3(0, -float(bd["thigh"]), 0)
		SKIRT: return Vector3(0, 0.0, 0)
		BROW_L: return Vector3(-0.095, 0.295, FACE_Z + 0.006)
		BROW_R: return Vector3(0.095, 0.295, FACE_Z + 0.006)
		EYES, EYES_JOY: return Vector3(0, 0.205, FACE_Z)
		M_SMILE, M_FLAT, M_FROWN, M_OPEN: return Vector3(0, 0.105, FACE_Z)
		BLUSH: return Vector3(0, 0.14, FACE_Z)
		SWEAT: return Vector3(0.235, 0.3, 0.08)
		FUME: return Vector3(0.15, 0.43, 0.06)
		P_BALLOON: return Vector3(-sh - 0.06, 0.02, 0.05)
	if bone >= P_MENU:
		return Vector3(0, -float(bd["low"]) + 0.03, 0.02)
	return Vector3.ZERO


static func parent(bone: int) -> int:
	match bone:
		ROOT: return -1
		HIPS: return ROOT
		TORSO, THIGH_L, THIGH_R, SKIRT, P_BALLOON: return HIPS
		HEAD, ARM_L, ARM_R: return TORSO
		FORE_L: return ARM_L
		FORE_R: return ARM_R
		SHIN_L: return THIGH_L
		SHIN_R: return THIGH_R
		P_PAD, P_CASE: return FORE_L
	if bone >= BROW_L and bone <= FUME:
		return HEAD
	return FORE_R


## People's material: the game's model shader plus a thin ink outline.
static func material() -> ShaderMaterial:
	if _material == null:
		_material = Models.mat_main().duplicate() as ShaderMaterial
		var outline := ShaderMaterial.new()
		outline.shader = load("res://shaders/character_outline.gdshader")
		_material.next_pass = outline
	return _material


## One shared skin: vertices are stored in their bone's space, so every bind
## is the identity.
static func skin() -> Skin:
	if _skin == null:
		_skin = Skin.new()
		for i in BONE_COUNT:
			_skin.add_bind(i, Transform3D.IDENTITY)
	return _skin


# -----------------------------------------------------------------------------
# Assembly
# -----------------------------------------------------------------------------

## A shared part: {v, n, c (slot codes; alpha = baked shade), b, w}.
static func part(key: String, bone: int, low: bool, fn: Callable) -> Dictionary:
	var k := "%s#%d%s" % [key, bone, "L" if low else ""]
	if _parts.has(k):
		return _parts[k]
	var b := CharBuilder.new()
	b.low = low
	b.ao_strength = 0.1
	b.contact_shade = 0.0
	fn.call(b)
	var rec := {"v": b._verts, "n": b._norms, "c": b._bake_colors() if not b._verts.is_empty() else PackedColorArray()}
	var n: int = b._verts.size()
	var bones := PackedInt32Array()
	bones.resize(n * 4)
	bones.fill(0)
	var w := PackedFloat32Array()
	w.resize(n * 4)
	w.fill(0.0)
	for i in n:
		bones[i * 4] = bone
		w[i * 4] = 1.0
	rec["b"] = bones
	rec["w"] = w
	_parts[k] = rec
	return rec


## Joins parts into one skinned mesh in the given colours.
static func assemble(parts: Array, palette: Array, key := "") -> ArrayMesh:
	if key != "" and _meshes.has(key):
		return _meshes[key]
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var c := PackedColorArray()
	var bo := PackedInt32Array()
	var we := PackedFloat32Array()
	for p in parts:
		v.append_array(p["v"])
		n.append_array(p["n"])
		c.append_array(p["c"])
		bo.append_array(p["b"])
		we.append_array(p["w"])
	_decode(c, palette)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = v
	arrays[Mesh.ARRAY_NORMAL] = n
	arrays[Mesh.ARRAY_COLOR] = c
	arrays[Mesh.ARRAY_BONES] = bo
	arrays[Mesh.ARRAY_WEIGHTS] = we
	var mesh := ArrayMesh.new()
	if not v.is_empty():
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		mesh.surface_set_material(0, material())
	mesh.custom_aabb = AABB(Vector3(-0.9, -0.2, -0.9), Vector3(1.8, 2.6, 1.8))
	if key != "":
		_meshes[key] = mesh
		_mesh_order.push_back(key)
		if _mesh_order.size() > MESH_CACHE:
			_meshes.erase(_mesh_order.pop_front())
	return mesh


## Slot codes → real colours (the alpha keeps the baked shading).
static func _decode(c: PackedColorArray, palette: Array) -> void:
	var memo := {}
	var last := -1
	var col := Color.WHITE
	for i in c.size():
		var e := c[i]
		var key := int(e.r * 255.0 + 0.5) * 256 + int(e.g * 255.0 + 0.5)
		if key != last:
			last = key
			if memo.has(key):
				col = memo[key]
			else:
				col = _resolve(key, palette)
				memo[key] = col
		c[i] = Color(col.r, col.g, col.b, e.a)


static func _resolve(key: int, palette: Array) -> Color:
	var slot := key >> 8
	var shade := float((key & 255) - 128) / 127.0
	var base: Color
	if slot >= LIT_BASE:
		base = _lits[slot - LIT_BASE] if slot - LIT_BASE < _lits.size() else Color.MAGENTA
	else:
		base = palette[slot] if slot < palette.size() else Color.MAGENTA
	if shade < -0.001:
		return base.darkened(-shade)
	if shade > 0.001:
		return base.lightened(shade)
	return base


static func clear_cache() -> void:
	_parts.clear()
	_meshes.clear()
	_mesh_order.clear()


# -----------------------------------------------------------------------------
# Body
# -----------------------------------------------------------------------------

static func torso(b: MeshBuilder, bd: Dictionary, outfit: StringName) -> void:
	var w: float = bd["w"]
	var d: float = bd["d"]
	var ch: float = bd["chest"]
	var top := 0.06 + ch
	b.box(Vector3(0, 0.03, 0), Vector3(w - 0.02, 0.12, d - 0.01), S(PANTS), 0.035)
	b.box(Vector3(0, 0.06 + ch * 0.5, 0), Vector3(w, ch, d), S(SHIRT), 0.075)
	if is_equal_approx(w, 0.46) or float(bd["d"]) > 0.32:
		# A comfortable belly.
		b.box(Vector3(0, 0.16, d * 0.42), Vector3(w * 0.78, 0.2, 0.1), S(SHIRT), 0.045)
	b.box(Vector3(0, top + 0.012, 0), Vector3(0.14, 0.05, 0.13), S(SKIN, -0.05), 0.02)
	var fz := d * 0.5
	match outfit:
		&"polo":
			for s in [-1.0, 1.0]:
				b.push_at(Vector3(s * 0.05, top - 0.015, fz - 0.01), 0.0, Vector3.ONE, 0.0, s * 0.5)
				b.box(Vector3.ZERO, Vector3(0.09, 0.03, 0.05), S(SHIRT2), 0.01)
				b.pop()
			b.box(Vector3(0, top - 0.07, fz + 0.002), Vector3(0.025, 0.07, 0.01), S(SHIRT, -0.15), 0.004)
		&"suit":
			b.box(Vector3(0, top - 0.09, fz), Vector3(0.13, 0.17, 0.02), S(SHIRT2), 0.01)
			for s in [-1.0, 1.0]:
				b.push_at(Vector3(s * 0.065, top - 0.1, fz + 0.008), 0.0, Vector3.ONE, 0.0, s * 0.35)
				b.box(Vector3.ZERO, Vector3(0.045, 0.2, 0.02), S(SHIRT, -0.18), 0.008)
				b.pop()
			b.box(Vector3(0, 0.03, 0), Vector3(w + 0.012, 0.13, d + 0.012), S(SHIRT), 0.035)
			for y in [0.1, 0.17]:
				b.box(Vector3(0.0, y, fz + 0.01), Vector3(0.022, 0.022, 0.01), S(SHIRT, -0.4))
		&"hoodie":
			b.box(Vector3(0, top + 0.01, -fz + 0.05), Vector3(w * 0.72, 0.1, 0.13), S(SHIRT, -0.12), 0.04)
			b.box(Vector3(0, 0.13, fz + 0.004), Vector3(w * 0.6, 0.1, 0.02), S(SHIRT, -0.08), 0.015)
			for s in [-1.0, 1.0]:
				b.box(Vector3(s * 0.035, top - 0.07, fz + 0.012), Vector3(0.015, 0.09, 0.012), L(Color("f2ede2")))
		&"jersey":
			# Two-tone shoulders read from above; a band and a number.
			b.box(Vector3(0, top - 0.03, 0), Vector3(w + 0.006, 0.07, d + 0.006), S(SHIRT2), 0.03)
			b.box(Vector3(0, 0.12, 0), Vector3(w + 0.006, 0.04, d + 0.006), S(SHIRT2), 0.012)
			_number(b, Vector3(0, 0.22, -fz - 0.006), S(SHIRT2), true)
			_number(b, Vector3(0, 0.24, fz + 0.006), S(SHIRT2), false)
		&"hivis":
			b.box(Vector3(0, 0.06 + ch * 0.47, 0), Vector3(w + 0.03, ch * 0.86, d + 0.03), S(SHIRT2), 0.05)
			for y in [0.12, 0.24]:
				b.box(Vector3(0, y, 0), Vector3(w + 0.04, 0.03, d + 0.04), L(Color("e8eef0")), 0.008)
			for s in [-1.0, 1.0]:
				b.box(Vector3(s * w * 0.3, top - 0.005, 0), Vector3(0.09, 0.03, d + 0.03), S(SHIRT2), 0.01)
		&"dress", &"hawaiian", &"tee", &"chef":
			b.box(Vector3(0, top - 0.02, fz - 0.03), Vector3(0.13, 0.04, 0.06), S(SKIN, -0.03), 0.01)
			if outfit == &"hawaiian":
				var rng := RandomNumberGenerator.new()
				rng.seed = 11
				for k in 9:
					var side := 1.0 if k % 2 == 0 else -1.0
					var p := Vector3(rng.randf_range(-w * 0.38, w * 0.38), rng.randf_range(0.12, top - 0.06), side * (fz + 0.004))
					b.box(p, Vector3(0.06, 0.06, 0.012), S(SHIRT2), 0.012)
			if outfit == &"chef":
				for s in [-1.0, 1.0]:
					for y in [0.14, 0.22, 0.3]:
						b.box(Vector3(s * 0.07, y, fz + 0.006), Vector3(0.026, 0.026, 0.012), S(SHIRT2), 0.006)
			if outfit == &"dress":
				b.box(Vector3(0, 0.07, 0), Vector3(w + 0.01, 0.05, d + 0.01), S(SHIRT2), 0.015)
		&"turtleneck":
			b.box(Vector3(0, top + 0.03, 0), Vector3(0.18, 0.08, 0.17), S(SHIRT, -0.05), 0.03)
		&"cardigan":
			b.box(Vector3(0, 0.06 + ch * 0.5, fz - 0.006), Vector3(0.1, ch - 0.02, 0.02), S(SHIRT2), 0.008)
			for y in [0.12, 0.2, 0.28]:
				b.box(Vector3(0.065, y, fz + 0.004), Vector3(0.022, 0.022, 0.01), S(SHIRT, -0.35))
		&"jacket":
			b.box(Vector3(0, 0.06 + ch * 0.5, fz - 0.004), Vector3(0.12, ch - 0.02, 0.02), S(SHIRT2), 0.008)
			for s in [-1.0, 1.0]:
				b.box(Vector3(s * 0.09, top - 0.015, fz - 0.02), Vector3(0.1, 0.05, 0.07), S(SHIRT, 0.08), 0.015)
			b.box(Vector3(0.05, 0.16, fz + 0.004), Vector3(0.012, 0.18, 0.01), L(Color("c3cacd")))
		&"coat":
			b.box(Vector3(0, top - 0.005, 0), Vector3(w * 0.62, 0.07, d * 0.9), S(SHIRT, 0.06), 0.03)
			b.box(Vector3(0, 0.07, 0), Vector3(w + 0.012, 0.035, d + 0.012), S(SHIRT, -0.25), 0.01)
			for y in [0.15, 0.24]:
				for s in [-1.0, 1.0]:
					b.box(Vector3(s * 0.05, y, fz + 0.006), Vector3(0.022, 0.022, 0.01), S(SHIRT, -0.45))
		&"waistcoat":
			b.box(Vector3(0, 0.06 + ch * 0.46, 0), Vector3(w + 0.02, ch * 0.84, d + 0.02), S(SHIRT2), 0.06)
			b.box(Vector3(0, top - 0.06, fz + 0.008), Vector3(0.1, 0.12, 0.012), S(SHIRT), 0.01)
			for y in [0.12, 0.19]:
				b.box(Vector3(0.0, y, fz + 0.016), Vector3(0.02, 0.02, 0.008), L(Color("d9b34a")))
		&"overalls":
			b.box(Vector3(0, 0.15, fz + 0.004), Vector3(w * 0.66, 0.2, 0.02), S(PANTS), 0.012)
			b.box(Vector3(0, 0.18, fz + 0.014), Vector3(0.1, 0.07, 0.012), S(PANTS, -0.12), 0.006)
			for s in [-1.0, 1.0]:
				b.box(Vector3(s * w * 0.24, top - 0.1, fz + 0.002), Vector3(0.05, 0.2, 0.02), S(PANTS), 0.008)
				b.box(Vector3(s * w * 0.24, top - 0.005, 0), Vector3(0.05, 0.025, d + 0.02), S(PANTS), 0.008)
				b.box(Vector3(s * w * 0.24, top - 0.17, fz + 0.014), Vector3(0.03, 0.03, 0.01), L(Color("d9b34a")))
		&"spacesuit":
			b.box(Vector3(0, top - 0.005, 0), Vector3(w * 0.7, 0.05, d * 0.9), S(SHIRT2), 0.02)
			b.box(Vector3(0, 0.2, fz + 0.004), Vector3(0.12, 0.09, 0.012), S(SHIRT2), 0.012)


## A big chunky "1" to "9" on a jersey (seeded by `back`).
static func _number(b: MeshBuilder, at: Vector3, col: Color, back: bool) -> void:
	var s := 0.75 if not back else 1.0
	b.box(at + Vector3(0, 0, 0), Vector3(0.035, 0.13, 0.01) * s, col, 0.004)
	b.box(at + Vector3(-0.03, 0.045, 0) * s, Vector3(0.04, 0.03, 0.01) * s, col, 0.004)
	b.box(at + Vector3(0, -0.06, 0) * s, Vector3(0.09, 0.025, 0.01) * s, col, 0.004)


## Hangs from the hips: apron and dress skirts, coat tails. Swings when
## walking and lies on the lap when sitting.
static func skirt(b: MeshBuilder, bd: Dictionary, kind: StringName) -> void:
	var w: float = bd["w"]
	var d: float = bd["d"]
	var fz := d * 0.5
	match kind:
		&"dress":
			b.cyl(Vector3(0, -0.2, 0), w * 0.68, 0.22, S(SHIRT), 8, 0.02, Color(0, 0, 0, 0), w * 0.52, PI / 8.0)
		&"coat":
			b.box(Vector3(0, -0.06, -0.01), Vector3(w + 0.03, 0.26, d + 0.02), S(SHIRT), 0.035)
			b.box(Vector3(0, -0.06, fz + 0.012), Vector3(0.012, 0.26, 0.01), S(SHIRT, -0.3))
		&"apron", &"apron_long", &"bistro":
			var len := 0.2 if kind == &"apron" else 0.3
			var y0 := 0.08 if kind != &"bistro" else 0.06
			b.box(Vector3(0, y0 - len * 0.5, fz + 0.02), Vector3(w * 0.9, len, 0.025), S(APRON), 0.012)
			b.box(Vector3(0, y0 - len * 0.45, fz + 0.036), Vector3(w * 0.36, len * 0.32, 0.012), S(APRON, -0.1), 0.006)


## An apron's bib, strap and ties (the lower part is a skirt).
static func apron_top(b: MeshBuilder, bd: Dictionary, style: StringName) -> void:
	var w: float = bd["w"]
	var d: float = bd["d"]
	var ch: float = bd["chest"]
	var fz := d * 0.5
	var top := 0.06 + ch
	var bib_h := ch - 0.05
	b.box(Vector3(0, 0.07, 0), Vector3(w + 0.02, 0.04, d + 0.02), S(APRON, -0.12), 0.012)
	if style != &"bistro":
		b.box(Vector3(0, 0.08 + bib_h * 0.5, fz + 0.012), Vector3(w * 0.62, bib_h, 0.022), S(APRON), 0.012)
		for s in [-1.0, 1.0]:
			b.box(Vector3(s * 0.085, top - 0.012, 0.0), Vector3(0.03, 0.025, d + 0.02), S(APRON, -0.1), 0.006)
		b.box(Vector3(0, 0.2, fz + 0.026), Vector3(w * 0.26, 0.07, 0.01), S(APRON, -0.1), 0.006)
	b.box(Vector3(0, 0.07, -fz - 0.02), Vector3(0.08, 0.06, 0.03), S(APRON, -0.12), 0.012)
	match style:
		&"striped":
			for k in 5:
				var x := (k - 2) * w * 0.12
				b.box(Vector3(x, 0.08 + bib_h * 0.5, fz + 0.025), Vector3(0.022, bib_h, 0.008), S(ACC2))
		&"gingham":
			for i in 3:
				for j in 3:
					if (i + j) % 2 == 0:
						b.box(Vector3((i - 1) * w * 0.18, 0.12 + j * bib_h * 0.3, fz + 0.025), Vector3(w * 0.15, bib_h * 0.25, 0.008), S(ACC2))
		&"denim":
			b.box(Vector3(0, 0.08 + bib_h * 0.5, fz + 0.025), Vector3(w * 0.5, 0.008, 0.008), S(APRON, 0.35))
			b.box(Vector3(0, 0.08 + bib_h - 0.02, fz + 0.025), Vector3(w * 0.5, 0.008, 0.008), S(APRON, 0.35))


static func upper_arm(b: MeshBuilder, bd: Dictionary, sleeve: StringName) -> void:
	var t: float = bd["limb"]
	var up: float = bd["up"]
	var col := S(SKIN) if sleeve == &"bare" else S(SHIRT)
	b.box(Vector3(0, -up * 0.5 + 0.01, 0), Vector3(0.125 * t, up + 0.03, 0.13 * t), col, 0.035)
	if sleeve == &"stripe":
		b.box(Vector3(0, -up * 0.5 + 0.01, 0), Vector3(0.131 * t, 0.035, 0.136 * t), S(SHIRT2), 0.008)
	elif sleeve == &"short":
		b.box(Vector3(0, -up + 0.03, 0), Vector3(0.112 * t, 0.06, 0.118 * t), S(SKIN), 0.02)


static func forearm(b: MeshBuilder, bd: Dictionary, sleeve: StringName, glove: StringName) -> void:
	var t: float = bd["limb"]
	var low: float = bd["low"]
	var col := S(SHIRT) if sleeve in [&"long", &"stripe"] else S(SKIN)
	b.box(Vector3(0, -low * 0.32, 0), Vector3(0.112 * t, low * 0.62, 0.118 * t), col, 0.03)
	if sleeve in [&"long", &"stripe"]:
		b.box(Vector3(0, -low * 0.6, 0), Vector3(0.118 * t, 0.03, 0.124 * t), S(SHIRT, -0.12), 0.01)
	var hand := S(HANDS)
	if glove == &"rubber":
		b.box(Vector3(0, -low * 0.55, 0), Vector3(0.13 * t, 0.09, 0.135 * t), hand, 0.025)
	elif glove == &"work":
		b.box(Vector3(0, -low * 0.62, 0), Vector3(0.13 * t, 0.05, 0.135 * t), hand.darkened(0.0), 0.015)
	# Big mitten hands: they carry the gestures at a distance.
	b.box(Vector3(0, -low + 0.03, 0.012), Vector3(0.15 * t, 0.13, 0.15 * t), hand, 0.045)
	b.box(Vector3(0, -low + 0.055, 0.075 * t), Vector3(0.05, 0.06, 0.05), hand, 0.018)


static func thigh(b: MeshBuilder, bd: Dictionary, legwear: StringName) -> void:
	var t: float = bd["limb"]
	var th: float = bd["thigh"]
	var col := S(SKIN) if legwear == &"bare" else S(PANTS)
	b.box(Vector3(0, -th * 0.5 + 0.02, 0), Vector3(0.155 * t, th + 0.04, 0.17 * t), col, 0.035)


static func shin(b: MeshBuilder, bd: Dictionary, legwear: StringName, shoe: StringName) -> void:
	var t: float = bd["limb"]
	var sl: float = float(bd["hip"]) - float(bd["thigh"])
	var col := S(SKIN) if legwear in [&"shorts", &"bare"] else S(PANTS)
	b.box(Vector3(0, -sl * 0.36, 0), Vector3(0.145 * t, sl * 0.72, 0.155 * t), col, 0.03)
	if legwear == &"shorts":
		b.box(Vector3(0, -sl * 0.05, 0), Vector3(0.152 * t, 0.06, 0.162 * t), S(PANTS), 0.015)
	var sh := S(SHOES)
	match shoe:
		&"boot":
			b.box(Vector3(0, -sl + 0.07, 0.01), Vector3(0.17 * t, 0.12, 0.2), sh, 0.03)
			b.box(Vector3(0, -sl + 0.04, 0.04), Vector3(0.18 * t, 0.08, 0.27), sh, 0.03)
		&"sneaker":
			b.box(Vector3(0, -sl + 0.045, 0.04), Vector3(0.17 * t, 0.085, 0.27), sh, 0.035)
			b.box(Vector3(0, -sl + 0.008, 0.04), Vector3(0.18 * t, 0.02, 0.28), L(Color("f2ede2")), 0.006)
		_:
			b.box(Vector3(0, -sl + 0.04, 0.035), Vector3(0.165 * t, 0.08, 0.26), sh, 0.035)
			b.box(Vector3(0, -sl + 0.006, 0.035), Vector3(0.175 * t, 0.014, 0.27), S(SHOES, -0.35), 0.004)


# -----------------------------------------------------------------------------
# Head
# -----------------------------------------------------------------------------

static func head(b: MeshBuilder, shape: StringName) -> void:
	var cy := HEAD_H * 0.5 + 0.02
	if shape == &"alien":
		b.box(Vector3(0, cy - 0.02, 0), Vector3(HEAD_W * 0.92, HEAD_H * 0.9, HEAD_D * 0.95), S(SKIN), 0.1)
		b.sphere(Vector3(0, cy + 0.1, -0.01), Vector3(0.21, 0.13, 0.19), S(SKIN), 1)
		for s in [-1.0, 1.0]:
			b.push_at(Vector3(s * 0.215, cy, -0.02), 0.0, Vector3.ONE, 0.0, s * -0.5)
			b.box(Vector3.ZERO, Vector3(0.05, 0.14, 0.12), S(SKIN, -0.12), 0.02)
			b.pop()
		return
	b.box(Vector3(0, cy, 0), Vector3(HEAD_W, HEAD_H, HEAD_D), S(SKIN), 0.095)
	for s in [-1.0, 1.0]:
		b.box(Vector3(s * (HEAD_W * 0.5 + 0.012), cy - 0.02, -0.01), Vector3(0.05, 0.1, 0.08), S(SKIN, -0.06), 0.02)
	b.box(Vector3(0, 0.155, FACE_Z + 0.012), Vector3(0.07, 0.065, 0.05), S(SKIN, -0.07), 0.02)


## The top of a hairdo: a rounded cap with a dome, a shine and a fringe, so
## that from above it reads as hair and not as a hat.
static func _hair_cap(b: MeshBuilder, col: Color, top: float, fringe: StringName) -> void:
	b.box(Vector3(0, top - 0.025, -0.012), Vector3(HEAD_W + 0.03, 0.08, HEAD_D + 0.02), col, 0.05)
	b.sphere(Vector3(0, top + 0.01, -0.03), Vector3(0.215, 0.07, 0.195), col, 1)
	b.push_at(Vector3(-0.07, top + 0.06, -0.02), 0.35)
	b.box(Vector3.ZERO, Vector3(0.05, 0.02, 0.16), S(HAIR, 0.22), 0.008)
	b.pop()
	match fringe:
		&"bangs":
			for k in 3:
				b.push_at(Vector3(-0.12 + k * 0.12, top - 0.06, 0.195), 0.0, Vector3.ONE, 0.0, 0.25 - k * 0.25)
				b.box(Vector3.ZERO, Vector3(0.13, 0.08, 0.05), col, 0.02)
				b.pop()
		&"swept":
			b.push_at(Vector3(0.05, top - 0.03, 0.19), 0.0, Vector3.ONE, 0.0, -0.3)
			b.box(Vector3.ZERO, Vector3(0.32, 0.07, 0.06), col, 0.025)
			b.pop()
		&"tuft":
			b.push_at(Vector3(0.06, top + 0.04, 0.15), 0.0, Vector3.ONE, 0.5, 0.0)
			b.box(Vector3.ZERO, Vector3(0.14, 0.05, 0.12), col, 0.02)
			b.pop()


static func _hair_back(b: MeshBuilder, col: Color, top: float, depth := 0.2, sides := 0.12) -> void:
	b.box(Vector3(0, top - 0.04 - depth * 0.5, -0.18), Vector3(HEAD_W + 0.025, depth, 0.08), col, 0.035)
	b.sphere(Vector3(0, top - 0.06 - depth * 0.3, -0.19), Vector3(0.2, depth * 0.55, 0.06), col, 1)
	for sd in [-1.0, 1.0]:
		b.box(Vector3(sd * 0.226, top - 0.04 - sides * 0.5, -0.01), Vector3(0.03, sides, 0.3), col, 0.012)


static func hair(b: MeshBuilder, style: StringName, capped: bool) -> void:
	var top := HEAD_H + 0.02
	var col := S(HAIR)
	match style:
		&"short":
			if not capped:
				_hair_cap(b, col, top, &"tuft")
			_hair_back(b, col, top)
		&"buzz":
			b.box(Vector3(0, top - 0.03, -0.01), Vector3(HEAD_W + 0.012, 0.06, HEAD_D + 0.012), col, 0.035)
		&"slick":
			if not capped:
				_hair_cap(b, col, top, &"")
				for k in 3:
					b.box(Vector3(-0.08 + k * 0.08, top + 0.045, 0.0), Vector3(0.015, 0.012, 0.3), S(HAIR, 0.25))
			_hair_back(b, col, top, 0.18)
		&"long":
			if not capped:
				_hair_cap(b, col, top, &"swept")
			b.box(Vector3(0, top - 0.24, -0.17), Vector3(HEAD_W + 0.05, 0.44, 0.1), col, 0.04)
			for sd in [-1.0, 1.0]:
				b.box(Vector3(sd * 0.236, top - 0.21, 0.02), Vector3(0.05, 0.36, 0.3), col, 0.02)
		&"bob":
			if not capped:
				_hair_cap(b, col, top, &"bangs")
			b.box(Vector3(0, top - 0.16, -0.12), Vector3(HEAD_W + 0.06, 0.26, 0.2), col, 0.05)
			for sd in [-1.0, 1.0]:
				b.box(Vector3(sd * 0.24, top - 0.15, 0.06), Vector3(0.05, 0.26, 0.2), col, 0.02)
		&"bun":
			if not capped:
				_hair_cap(b, col, top, &"swept")
				b.sphere(Vector3(0, top + 0.1, -0.1), Vector3(0.11, 0.1, 0.11), col, 1)
			_hair_back(b, col, top, 0.15)
		&"spiky":
			if not capped:
				for k in 5:
					b.push_at(Vector3(-0.16 + k * 0.08, top + 0.0, 0.03 - absf(k - 2) * 0.02), 0.0, Vector3.ONE, 0.25, (k - 2) * 0.22)
					b.cyl(Vector3.ZERO, 0.075, 0.17, col, 4, 0.0, Color(0, 0, 0, 0), 0.008)
					b.pop()
				b.box(Vector3(0, top - 0.03, -0.02), Vector3(HEAD_W + 0.02, 0.07, HEAD_D + 0.01), col, 0.03)
			_hair_back(b, col, top)
		&"mohawk":
			b.box(Vector3(0, top - 0.03, -0.01), Vector3(HEAD_W + 0.01, 0.05, HEAD_D + 0.01), S(HAIR, -0.35), 0.03)
			if not capped:
				for k in 4:
					b.box(Vector3(0, top + 0.07, 0.15 - k * 0.1), Vector3(0.07, 0.16 - absf(k - 1.5) * 0.02, 0.09), col, 0.02)
		&"pony":
			if not capped:
				_hair_cap(b, col, top, &"swept")
			b.box(Vector3(0, top - 0.05, -0.23), Vector3(0.11, 0.12, 0.1), col, 0.03)
			b.box(Vector3(0, top - 0.21, -0.26), Vector3(0.09, 0.26, 0.08), col, 0.03)
			_hair_back(b, col, top, 0.14)
		&"pigtails":
			if not capped:
				_hair_cap(b, col, top, &"bangs")
			for sd in [-1.0, 1.0]:
				b.sphere(Vector3(sd * 0.27, top - 0.12, -0.04), Vector3(0.085, 0.13, 0.085), col, 1)
			_hair_back(b, col, top, 0.12)
		&"curly", &"afro":
			var big := 1.35 if style == &"afro" else 1.0
			if not capped:
				for k in 8:
					var a := TAU * k / 8.0
					b.sphere(Vector3(cos(a) * 0.17 * big, top - 0.0, sin(a) * 0.16 * big - 0.03), Vector3(0.09, 0.08, 0.09) * big, col, 0)
				b.sphere(Vector3(0, top + 0.05 * big, -0.03), Vector3(0.15, 0.08, 0.13) * big, col, 1)
			b.box(Vector3(0, top - 0.13, -0.17), Vector3(HEAD_W + 0.04, 0.22, 0.1), col, 0.04)
		&"bald", &"none":
			pass
		_:
			if not capped:
				_hair_cap(b, col, top, &"")
			_hair_back(b, col, top)


static func face_extra(b: MeshBuilder, kind: StringName) -> void:
	var col := S(HAIR)
	match kind:
		&"mustache":
			b.box(Vector3(-0.045, 0.135, FACE_Z + 0.035), Vector3(0.09, 0.04, 0.03), col, 0.012)
			b.box(Vector3(0.045, 0.135, FACE_Z + 0.035), Vector3(0.09, 0.04, 0.03), col, 0.012)
		&"beard":
			b.box(Vector3(0, 0.07, FACE_Z - 0.03), Vector3(HEAD_W - 0.02, 0.12, 0.1), col, 0.035)
			for s in [-1.0, 1.0]:
				b.box(Vector3(s * 0.2, 0.14, 0.07), Vector3(0.05, 0.14, 0.2), col, 0.015)
		&"glasses":
			for s in [-1.0, 1.0]:
				b.box(Vector3(s * 0.095, 0.205, FACE_Z + 0.02), Vector3(0.13, 0.11, 0.015), L(Color("2e2622")), 0.01)
				b.box(Vector3(s * 0.095, 0.205, FACE_Z + 0.03), Vector3(0.095, 0.075, 0.006), L(Color("cfe8ee")))
				b.box(Vector3(s * 0.222, 0.22, FACE_Z - 0.08), Vector3(0.015, 0.02, 0.2), L(Color("2e2622")))
		&"sunglasses":
			b.box(Vector3(0, 0.21, FACE_Z + 0.022), Vector3(0.36, 0.085, 0.02), L(Color("1d1b1f")), 0.012)
			b.box(Vector3(0.09, 0.225, FACE_Z + 0.034), Vector3(0.05, 0.015, 0.004), L(Color("8a95a8")))
			for s in [-1.0, 1.0]:
				b.box(Vector3(s * 0.222, 0.22, FACE_Z - 0.08), Vector3(0.015, 0.02, 0.2), L(Color("1d1b1f")))
		&"headphones":
			b.cyl(Vector3(0, HEAD_H + 0.0, 0), 0.245, 0.04, S(ACCENT), 10, 0.01, Color(0, 0, 0, 0), -1.0)
			for s in [-1.0, 1.0]:
				b.box(Vector3(s * 0.25, 0.2, 0.0), Vector3(0.07, 0.14, 0.13), S(ACCENT), 0.03)
				b.box(Vector3(s * 0.25, 0.32, 0.0), Vector3(0.04, 0.16, 0.04), S(ACCENT, -0.2), 0.01)
			b.box(Vector3(0, HEAD_H + 0.06, 0.0), Vector3(0.5, 0.04, 0.05), S(ACCENT, -0.2), 0.015)
		&"facepaint":
			for s in [-1.0, 1.0]:
				b.box(Vector3(s * 0.13, 0.13, FACE_Z + 0.004), Vector3(0.07, 0.04, 0.006), S(SHIRT2))
				b.box(Vector3(s * 0.13, 0.17, FACE_Z + 0.004), Vector3(0.07, 0.04, 0.006), S(SHIRT))


## Hats sit on top of the head (y = 0 is the crown). HAT is the hat, HAT2
## its band (a player's colour, or a trim).
static func hat(b: MeshBuilder, kind: StringName) -> void:
	var y0 := HEAD_H + 0.02
	var c := S(HAT)
	var c2 := S(HAT2)
	var white := L(Color("f8f6f0"))
	match kind:
		&"toque", &"chef":
			b.cyl(Vector3(0, y0 - 0.06, 0), 0.235, 0.09, c2, 8, 0.02)
			b.cyl(Vector3(0, y0 + 0.02, 0), 0.21, 0.12, c, 8, 0.02, Color(0, 0, 0, 0), 0.25)
			b.sphere(Vector3(0, y0 + 0.18, 0), Vector3(0.26, 0.12, 0.245), c, 1)
		&"tall_toque":
			b.cyl(Vector3(0, y0 - 0.06, 0), 0.235, 0.09, c2, 8, 0.02)
			b.cyl(Vector3(0, y0 + 0.02, 0), 0.21, 0.32, c, 8, 0.02, Color(0, 0, 0, 0), 0.25)
			b.sphere(Vector3(0, y0 + 0.36, 0), Vector3(0.27, 0.11, 0.25), c, 1)
		&"cap", &"cap_back":
			var z := 1.0 if kind == &"cap" else -1.0
			b.cyl(Vector3(0, y0 - 0.075, -0.005), 0.245, 0.1, c, 10, 0.03, Color(0, 0, 0, 0), 0.235, PI / 10.0)
			b.sphere(Vector3(0, y0 + 0.02, -0.005), Vector3(0.235, 0.09, 0.23), c, 1)
			b.box(Vector3(0, y0 - 0.06, z * 0.27), Vector3(0.32, 0.03, 0.2), c2, 0.012)
			b.box(Vector3(0, y0 + 0.105, -0.005), Vector3(0.06, 0.03, 0.06), c2, 0.01)
		&"paper":
			b.box(Vector3(0, y0 - 0.005, 0), Vector3(0.2, 0.1, HEAD_D + 0.06), c, 0.01)
			b.push_at(Vector3(0, y0 + 0.05, 0))
			b.extrude(PackedVector2Array([Vector2(-0.1, -0.24), Vector2(0.1, -0.24), Vector2(0.02, 0.24), Vector2(-0.02, 0.24)]), 0.0, 0.06, c)
			b.pop()
			b.box(Vector3(0, y0 - 0.03, 0), Vector3(0.21, 0.025, HEAD_D + 0.07), c2, 0.006)
		&"bandana":
			b.box(Vector3(0, y0 - 0.045, -0.01), Vector3(HEAD_W + 0.035, 0.08, HEAD_D + 0.03), c, 0.04)
			b.sphere(Vector3(0, y0 - 0.01, -0.02), Vector3(0.225, 0.05, 0.21), c, 1)
			b.push_at(Vector3(0.05, y0 - 0.08, -0.24), 0.0, Vector3.ONE, 0.4, 0.3)
			b.box(Vector3.ZERO, Vector3(0.1, 0.12, 0.04), c, 0.02)
			b.pop()
			for k in 5:
				b.box(Vector3(-0.14 + k * 0.07, y0 + 0.035, -0.02 + (k % 2) * 0.08), Vector3(0.03, 0.008, 0.03), c2)
		&"beanie", &"propeller":
			b.sphere(Vector3(0, y0 - 0.03, -0.01), Vector3(0.255, 0.16, 0.245), c, 1)
			b.cyl(Vector3(0, y0 - 0.1, -0.01), 0.255, 0.07, c2, 10, 0.02, Color(0, 0, 0, 0), -1.0, PI / 10.0)
			if kind == &"beanie":
				b.sphere(Vector3(0, y0 + 0.13, -0.01), Vector3(0.07, 0.06, 0.07), c2, 0)
			else:
				b.box(Vector3(0, y0 + 0.15, 0), Vector3(0.02, 0.08, 0.02), L(Color("3d4147")))
				b.box(Vector3(0, y0 + 0.195, 0), Vector3(0.44, 0.018, 0.07), L(Color("e8412f")), 0.006)
				b.box(Vector3(0, y0 + 0.2, 0), Vector3(0.07, 0.018, 0.44), L(Color("3e8fe8")), 0.006)
		&"beret":
			b.push_at(Vector3(0.03, y0 - 0.03, -0.01), 0.0, Vector3.ONE, 0.0, -0.12)
			b.cyl(Vector3.ZERO, 0.27, 0.08, c, 10, 0.035, Color(0, 0, 0, 0), 0.25)
			b.box(Vector3(0, 0.1, 0), Vector3(0.025, 0.04, 0.025), c)
			b.pop()
		&"captain":
			b.cyl(Vector3(0, y0 - 0.04, 0), 0.23, 0.08, c, 10, 0.01)
			b.cyl(Vector3(0, y0 + 0.04, -0.01), 0.27, 0.07, white, 10, 0.02)
			b.box(Vector3(0, y0 - 0.03, 0.25), Vector3(0.3, 0.025, 0.14), L(Color("2e2622")), 0.01)
			b.box(Vector3(0, y0 + 0.01, 0.235), Vector3(0.08, 0.06, 0.02), L(Color("f2b630")), 0.01)
			b.box(Vector3(0, y0 - 0.005, 0.0), Vector3(0.47, 0.022, 0.47), c2, 0.006)
		&"crown":
			b.cyl(Vector3(0, y0 - 0.04, 0), 0.22, 0.1, c, 8, 0.01)
			for k in 8:
				var a := TAU * k / 8.0
				b.push_at(Vector3(cos(a) * 0.2, y0 + 0.06, sin(a) * 0.2), -a)
				b.cyl(Vector3.ZERO, 0.05, 0.1, c, 4, 0.0, Color(0, 0, 0, 0), 0.005)
				b.pop()
			b.box(Vector3(0, y0 + 0.0, 0.22), Vector3(0.05, 0.05, 0.03), L(Color("d24a3c")), 0.012)
		&"hard_hat":
			b.cyl(Vector3(0, y0 - 0.06, 0), 0.31, 0.035, c, 10, 0.01)
			b.cyl(Vector3(0, y0 - 0.04, 0), 0.24, 0.16, c, 10, 0.05, Color(0, 0, 0, 0), 0.16)
			b.box(Vector3(0, y0 + 0.12, 0), Vector3(0.05, 0.03, 0.34), S(HAT, 0.2), 0.01)
		&"sun_hat":
			b.cyl(Vector3(0, y0 - 0.04, 0), 0.42, 0.025, c, 12, 0.008)
			b.cyl(Vector3(0, y0 - 0.02, 0), 0.24, 0.14, c, 12, 0.04)
			b.cyl(Vector3(0, y0 - 0.0, 0), 0.245, 0.04, c2, 12)
		&"bucket":
			b.cyl(Vector3(0, y0 - 0.06, 0), 0.33, 0.06, c, 10, 0.01, Color(0, 0, 0, 0), 0.26)
			b.cyl(Vector3(0, y0 - 0.02, 0), 0.24, 0.13, c, 10, 0.04, Color(0, 0, 0, 0), 0.21)
		&"flat_cap":
			b.box(Vector3(0, y0 - 0.03, -0.02), Vector3(HEAD_W + 0.04, 0.09, HEAD_D + 0.02), c, 0.045)
			b.push_at(Vector3(0, y0 - 0.04, 0.2), 0.0, Vector3.ONE, 0.25)
			b.box(Vector3.ZERO, Vector3(0.38, 0.05, 0.16), c, 0.02)
			b.pop()
		&"bow":
			b.box(Vector3(0.12, y0 + 0.01, 0.0), Vector3(0.11, 0.09, 0.07), c, 0.025)
			b.box(Vector3(0.24, y0 + 0.01, 0.0), Vector3(0.11, 0.09, 0.07), c, 0.025)
			b.box(Vector3(0.18, y0 + 0.01, 0.0), Vector3(0.05, 0.06, 0.08), S(HAT, -0.2), 0.015)
		&"headband":
			b.box(Vector3(0, y0 - 0.08, -0.005), Vector3(HEAD_W + 0.03, 0.06, HEAD_D + 0.03), c, 0.02)
		&"antennae":
			for x in [-0.11, 0.11]:
				b.push_at(Vector3(x, y0 - 0.02, 0.0), 0.0, Vector3.ONE, 0.0, -signf(x) * 0.25)
				b.box(Vector3(0, 0.12, 0.0), Vector3(0.03, 0.24, 0.03), S(HAT, -0.2))
				b.sphere(Vector3(0, 0.25, 0.0), Vector3(0.06, 0.06, 0.06), S(HAT, 0.3), 0)
				b.pop()
		&"top_hat":
			b.cyl(Vector3(0, y0 - 0.04, 0), 0.3, 0.025, c, 10, 0.008)
			b.cyl(Vector3(0, y0 - 0.02, 0), 0.2, 0.26, c, 10, 0.02)
			b.cyl(Vector3(0, y0 + 0.0, 0), 0.205, 0.05, c2, 10)


# -----------------------------------------------------------------------------
# Torso extras (bags, ties, badges...)
# -----------------------------------------------------------------------------

static func extra(b: MeshBuilder, bd: Dictionary, kind: StringName) -> void:
	var w: float = bd["w"]
	var d: float = bd["d"]
	var ch: float = bd["chest"]
	var fz := d * 0.5
	var top := 0.06 + ch
	match kind:
		&"tie":
			b.box(Vector3(0, top - 0.13, fz + 0.016), Vector3(0.06, 0.2, 0.015), S(ACCENT), 0.008)
			b.box(Vector3(0, top - 0.025, fz + 0.016), Vector3(0.07, 0.05, 0.02), S(ACCENT, -0.1), 0.01)
		&"bowtie":
			for s in [-1.0, 1.0]:
				b.box(Vector3(s * 0.045, top - 0.03, fz + 0.016), Vector3(0.075, 0.055, 0.03), S(ACCENT), 0.012)
			b.box(Vector3(0, top - 0.03, fz + 0.025), Vector3(0.03, 0.035, 0.03), S(ACCENT, -0.2), 0.008)
		&"scarf":
			b.box(Vector3(0, top + 0.0, 0), Vector3(0.24, 0.08, 0.2), S(ACCENT), 0.035)
			b.box(Vector3(0.07, top - 0.12, fz + 0.02), Vector3(0.08, 0.2, 0.03), S(ACCENT), 0.012)
			b.box(Vector3(0.07, top - 0.2, fz + 0.021), Vector3(0.082, 0.025, 0.032), S(ACC2), 0.006)
		&"backpack":
			b.box(Vector3(0, top - 0.17, -fz - 0.08), Vector3(w * 0.8, 0.3, 0.15), S(ACC2), 0.05)
			b.box(Vector3(0, top - 0.23, -fz - 0.165), Vector3(w * 0.5, 0.14, 0.04), S(ACC2, -0.12), 0.02)
			for s in [-1.0, 1.0]:
				b.box(Vector3(s * w * 0.28, top - 0.01, 0), Vector3(0.045, 0.025, d + 0.02), S(ACC2, -0.2), 0.008)
		&"bedroll":
			b.box(Vector3(0, top - 0.17, -fz - 0.1), Vector3(w * 0.9, 0.38, 0.19), S(ACC2), 0.05)
			for s in [-1.0, 1.0]:
				b.box(Vector3(s * w * 0.28, top - 0.01, 0), Vector3(0.045, 0.025, d + 0.02), S(ACC2, -0.2), 0.008)
			b.push_at(Vector3(-w * 0.62, top + 0.06, -fz - 0.1), 0.0, Vector3.ONE, 0.0, -PI * 0.5)
			b.cyl(Vector3.ZERO, 0.075, w * 1.24, S(ACCENT), 8, 0.02)
			b.pop()
			b.box(Vector3(0, top + 0.06, -fz - 0.1), Vector3(0.03, 0.16, 0.16), S(ACC2, -0.3))
		&"camera":
			b.box(Vector3(0, top - 0.2, fz + 0.05), Vector3(0.16, 0.1, 0.07), L(Color("2e2622")), 0.015)
			b.cyl(Vector3(0, top - 0.2, fz + 0.08), 0.035, 0.05, L(Color("858e93")), 8)
			b.push_at(Vector3(0, top - 0.2, fz + 0.085), 0.0, Vector3.ONE, PI * 0.5)
			b.cyl(Vector3.ZERO, 0.035, 0.04, L(Color("858e93")), 8)
			b.pop()
			b.box(Vector3(0, top - 0.06, fz + 0.012), Vector3(0.2, 0.02, 0.01), L(Color("2e2622")))
		&"satchel":
			b.box(Vector3(w * 0.55, 0.06, 0.02), Vector3(0.08, 0.2, 0.24), S(ACC2), 0.03)
			b.push_at(Vector3(0, top - 0.12, fz + 0.012), 0.0, Vector3.ONE, 0.0, 0.75)
			b.box(Vector3.ZERO, Vector3(0.035, ch * 1.2, 0.01), S(ACC2, -0.2))
			b.pop()
		&"lanyard":
			b.box(Vector3(0, top - 0.19, fz + 0.016), Vector3(0.09, 0.11, 0.012), L(Color("f6eedf")), 0.008)
			b.box(Vector3(0, top - 0.165, fz + 0.022), Vector3(0.07, 0.03, 0.006), S(ACCENT))
			for s in [-1.0, 1.0]:
				b.box(Vector3(s * 0.04, top - 0.07, fz + 0.012), Vector3(0.012, 0.15, 0.008), S(ACCENT))
		&"towel":
			b.box(Vector3(-w * 0.3, top + 0.005, 0), Vector3(0.12, 0.03, d + 0.04), L(Color("f4f1ea")), 0.01)
			b.box(Vector3(-w * 0.3, top - 0.1, fz + 0.02), Vector3(0.12, 0.2, 0.02), L(Color("f4f1ea")), 0.008)
			b.box(Vector3(-w * 0.3, top - 0.12, fz + 0.032), Vector3(0.122, 0.03, 0.008), S(ACCENT))
		&"toolbelt":
			b.box(Vector3(0, 0.04, 0), Vector3(w + 0.04, 0.05, d + 0.04), L(Color("6b4a35")), 0.012)
			for s in [-1.0, 1.0]:
				b.box(Vector3(s * w * 0.42, -0.02, fz * 0.4), Vector3(0.08, 0.11, 0.1), L(Color("8a5a3f")), 0.02)
			b.box(Vector3(w * 0.42, 0.06, fz * 0.4), Vector3(0.02, 0.1, 0.02), L(Color("c3cacd")))
		&"backbrace":
			b.box(Vector3(0, 0.1, 0), Vector3(w + 0.03, 0.09, d + 0.03), L(Color("2c2e33")), 0.02)
			for s in [-1.0, 1.0]:
				b.box(Vector3(s * 0.09, top - 0.1, -fz - 0.01), Vector3(0.04, 0.2, 0.012), L(Color("2c2e33")))
		&"badge_disc", &"badge_star", &"badge_heart", &"badge_square":
			var at := Vector3(-w * 0.2, top - 0.07, fz + 0.03)
			b.box(at + Vector3(0, 0, -0.004), Vector3(0.085, 0.085, 0.01), L(Color("2e2622")), 0.01)
			match kind:
				&"badge_star":
					for k in 5:
						var a := TAU * k / 5.0
						b.push_at(at, 0.0, Vector3.ONE, 0.0, a)
						b.box(Vector3(0, 0.022, 0.004), Vector3(0.028, 0.05, 0.012), S(BADGE), 0.004)
						b.pop()
				&"badge_heart":
					for s in [-1.0, 1.0]:
						b.box(at + Vector3(s * 0.017, 0.01, 0.004), Vector3(0.036, 0.034, 0.012), S(BADGE), 0.008)
					b.push_at(at + Vector3(0, -0.012, 0.004), 0.0, Vector3.ONE, 0.0, PI * 0.25)
					b.box(Vector3.ZERO, Vector3(0.04, 0.04, 0.012), S(BADGE), 0.004)
					b.pop()
				&"badge_square":
					b.box(at + Vector3(0, 0, 0.004), Vector3(0.062, 0.062, 0.012), S(BADGE), 0.006)
					b.box(at + Vector3(0, 0.02, 0.011), Vector3(0.062, 0.016, 0.004), L(Color("d24a3c")))
				_:
					b.cyl(at + Vector3(0, 0, 0.0), 0.034, 0.012, S(BADGE), 8)


# -----------------------------------------------------------------------------
# Face shapes (each on its own bone; built around the bone)
# -----------------------------------------------------------------------------

static func face(b: MeshBuilder, bone: int, eye_style: StringName) -> void:
	var ink := L(Color("2a221d"))
	var mouth := L(Color("5a2a22"))
	match bone:
		BROW_L, BROW_R:
			b.box(Vector3.ZERO, Vector3(0.11, 0.032, 0.014), S(HAIR, -0.2), 0.006)
		EYES:
			var eye := S(EYE)
			match eye_style:
				&"one":
					b.box(Vector3(0, 0.01, 0.0), Vector3(0.17, 0.13, 0.012), L(Color("fbf7ea")), 0.03)
					b.box(Vector3(0, 0.005, 0.008), Vector3(0.08, 0.09, 0.01), eye, 0.02)
					b.box(Vector3(-0.02, 0.03, 0.014), Vector3(0.025, 0.025, 0.006), L(Color.WHITE))
				&"three":
					for p in [Vector3(-0.11, -0.01, 0), Vector3(0.11, -0.01, 0), Vector3(0, 0.07, 0)]:
						b.box(p, Vector3(0.06, 0.08, 0.012), eye, 0.014)
						b.box(p + Vector3(-0.012, 0.018, 0.007), Vector3(0.018, 0.018, 0.005), L(Color.WHITE))
				_:
					for s in [-1.0, 1.0]:
						b.box(Vector3(s * 0.095, 0, 0), Vector3(0.068, 0.1, 0.012), eye, 0.016)
						b.box(Vector3(s * 0.095 - 0.014, 0.022, 0.007), Vector3(0.022, 0.024, 0.005), L(Color.WHITE))
		EYES_JOY:
			# Closed, upturned eyes: "^ ^".
			for s in [-1.0, 1.0]:
				for t in [-1.0, 1.0]:
					b.push_at(Vector3(s * 0.095 + t * 0.022, 0.0, 0.008), 0.0, Vector3.ONE, 0.0, -t * 0.7)
					b.box(Vector3.ZERO, Vector3(0.055, 0.022, 0.012), ink, 0.005)
					b.pop()
		M_SMILE:
			b.box(Vector3(0, -0.012, 0.004), Vector3(0.11, 0.028, 0.012), mouth, 0.008)
			for s in [-1.0, 1.0]:
				b.box(Vector3(s * 0.062, 0.006, 0.004), Vector3(0.03, 0.03, 0.012), mouth, 0.008)
		M_FLAT:
			b.box(Vector3(0, 0, 0.004), Vector3(0.1, 0.024, 0.012), mouth, 0.008)
		M_FROWN:
			b.box(Vector3(0, 0.012, 0.004), Vector3(0.11, 0.028, 0.012), mouth, 0.008)
			for s in [-1.0, 1.0]:
				b.box(Vector3(s * 0.062, -0.008, 0.004), Vector3(0.03, 0.03, 0.012), mouth, 0.008)
		M_OPEN:
			b.box(Vector3(0, -0.01, 0.004), Vector3(0.1, 0.085, 0.012), mouth, 0.02)
			b.box(Vector3(0, -0.035, 0.009), Vector3(0.06, 0.03, 0.006), L(Color("e0787a")), 0.008)
		BLUSH:
			for s in [-1.0, 1.0]:
				b.box(Vector3(s * 0.15, 0, 0.002), Vector3(0.075, 0.04, 0.01), L(Color("f08a8a")), 0.012)
		SWEAT:
			b.sphere(Vector3(0, -0.02, 0), Vector3(0.035, 0.045, 0.03), L(Color("8fd0f0")), 1)
			b.push_at(Vector3(0, 0.025, 0), 0.0, Vector3.ONE, 0.0, PI * 0.25)
			b.box(Vector3.ZERO, Vector3(0.035, 0.035, 0.03), L(Color("8fd0f0")))
			b.pop()
		FUME:
			# The comic "cross" of a throbbing temple, on top where the camera sees it.
			for k in 4:
				b.push_at(Vector3.ZERO, k * PI * 0.5)
				b.box(Vector3(0.035, 0.0, 0.0), Vector3(0.05, 0.03, 0.025), L(Color("e8412f")), 0.006)
				b.pop()


# -----------------------------------------------------------------------------
# Props (in the hand; the bone sits in the palm)
# -----------------------------------------------------------------------------

static func prop(b: MeshBuilder, bone: int) -> void:
	var steel := L(Color("c3cacd"))
	var dark := L(Color("2e2622"))
	match bone:
		P_MENU:
			# An open menu held up to read: a big bright card.
			for s in [-1.0, 1.0]:
				b.push_at(Vector3(-0.1 + s * 0.11, 0.03, 0.06), s * 0.35)
				b.box(Vector3.ZERO, Vector3(0.21, 0.28, 0.014), L(Color("b5492e")), 0.008)
				b.box(Vector3(0, 0, 0.009 * -1.0), Vector3(0.18, 0.25, 0.006), L(Color("f6eedf")))
				b.pop()
		P_FORK:
			b.box(Vector3(0, 0.02, 0.06), Vector3(0.02, 0.012, 0.14), steel)
			b.box(Vector3(0, 0.02, 0.14), Vector3(0.04, 0.012, 0.04), steel)
		P_CUP:
			b.cyl(Vector3(0, -0.02, 0.07), 0.05, 0.1, L(Color("2f8f88")), 8, 0.01, L(Color("4a2c1d")))
		P_CARD:
			b.box(Vector3(0, 0.0, 0.1), Vector3(0.14, 0.012, 0.09), L(Color("6fb36a")), 0.005)
			b.box(Vector3(0, 0.008, 0.1), Vector3(0.05, 0.006, 0.05), L(Color("3e7c3a")))
		P_PHONE:
			b.box(Vector3(0, 0.0, 0.06), Vector3(0.075, 0.13, 0.018), dark, 0.008)
			b.box(Vector3(0, 0.0, 0.07), Vector3(0.06, 0.11, 0.004), L(Color("9fd8ff")))
		P_PAPER:
			b.push_at(Vector3(-0.12, 0.05, 0.08))
			b.box(Vector3.ZERO, Vector3(0.36, 0.26, 0.01), L(Color("ebe6da")), 0.004)
			for k in 4:
				b.box(Vector3(-0.08 + (k % 2) * 0.16, 0.07 - (k / 2) * 0.09, 0.007), Vector3(0.13, 0.05, 0.004), L(Color("9a958a")))
			b.box(Vector3(0, 0.11, 0.007), Vector3(0.3, 0.025, 0.004), dark)
			b.pop()
		P_KNIFE:
			b.box(Vector3(0, 0.0, 0.04), Vector3(0.025, 0.03, 0.08), dark, 0.006)
			b.box(Vector3(0, -0.005, 0.15), Vector3(0.012, 0.05, 0.16), steel, 0.004)
		P_SPATULA:
			b.box(Vector3(0, 0.0, 0.08), Vector3(0.02, 0.02, 0.16), dark)
			b.box(Vector3(0, -0.02, 0.19), Vector3(0.09, 0.008, 0.09), steel, 0.004)
		P_BRUSH:
			b.box(Vector3(0, 0.0, 0.06), Vector3(0.08, 0.04, 0.13), L(Color("e9b23a")), 0.012)
			b.box(Vector3(0, -0.03, 0.06), Vector3(0.07, 0.025, 0.12), L(Color("f2ede2")))
		P_WRENCH:
			b.box(Vector3(0, 0.0, 0.08), Vector3(0.03, 0.02, 0.18), steel, 0.004)
			b.box(Vector3(0, 0.0, 0.18), Vector3(0.07, 0.022, 0.05), steel, 0.006)
		P_PAD:
			b.box(Vector3(0.02, 0.02, 0.05), Vector3(0.12, 0.015, 0.16), L(Color("fbf7ea")), 0.004)
			b.box(Vector3(0.02, 0.03, -0.02), Vector3(0.12, 0.02, 0.03), L(Color("d24a3c")))
		P_CLOTH:
			b.box(Vector3(0, -0.03, 0.04), Vector3(0.16, 0.025, 0.14), L(Color("7fb3e6")), 0.012)
		P_CASE:
			b.box(Vector3(0, -0.12, 0.0), Vector3(0.09, 0.22, 0.3), L(Color("5a3b22")), 0.02)
			b.box(Vector3(0, -0.005, 0.0), Vector3(0.03, 0.03, 0.1), dark, 0.008)
		P_FINGER:
			# The big foam "number one" hand.
			b.box(Vector3(0, 0.02, 0.0), Vector3(0.1, 0.12, 0.13), S(ACCENT), 0.03)
			b.box(Vector3(0, 0.2, 0.02), Vector3(0.07, 0.26, 0.07), S(ACCENT), 0.025)
			b.box(Vector3(0, 0.03, 0.08), Vector3(0.06, 0.06, 0.04), S(ACCENT, -0.1), 0.015)
		P_BALLOON:
			b.box(Vector3(0, 0.45, 0), Vector3(0.008, 0.9, 0.008), L(Color("f4f1ea")))
			b.box(Vector3(0, 0.95, 0), Vector3(0.008, 0.5, 0.008), L(Color("f4f1ea")))
			b.sphere(Vector3(0, 1.45, 0), Vector3(0.2, 0.24, 0.2), S(ACC2), 1)
			b.cyl(Vector3(0, 1.19, 0), 0.03, 0.04, S(ACC2, -0.2), 5, 0.0, Color(0, 0, 0, 0), 0.0)
