class_name CharacterRig
extends Node3D
## Procedural person: big head, big hands, chunky shoes, bold colour blocks,
## animated in code. The whole body is ONE skinned mesh on a small skeleton
## (one draw call, one shadow caster); face shapes and hand props live on
## their own bones and are switched by scaling them to nothing.
##
## The camera looks down from far away, so everything that matters is said
## with the whole body: posture, arms, a raised hand, a bounce. Faces change
## too (mouth, brows, joy eyes, blush, sweat, a red anger mark on top of the
## head) for the close-ups.
##
## Characters far from the camera animate at 30 Hz with a bevel-free body;
## off-screen ones at 6 Hz.
##
## Appearance keys: see CharacterLooks. The animation inputs are `anim`,
## `speed` (0..1.4, over 1.1 is a dash), `carrying`/`heavy`/`held_kind`,
## `mood` (1 happy .. 0 angry), `seated`, `look_yaw` and `delight`.

enum Anim { IDLE, WALK, SIT, EAT, CHOP, SCRUB, REPAIR, WIPE, SPRAY, COOK, WAVE, UPSET, CHEER, THINK,
	DRINK, READ, TALK, IMPATIENT, PAY, TOSS, CATCH, PING, MOP, PHONE }

const B = preload("res://scripts/art/character_parts.gd")
const BASE_SCALE := 1.22
## Kept for older callers: the hip height of an adult.
const HIP_Y := 0.37
## World height of a chair or bench seat.
const SEAT_Y := 0.49
## Farther than this from the camera (or than 1.35 × the overhead camera's
## own distance, if more) counts as far away.
const FAR_DIST := 48.0
## Seconds between poses: on screen near, on screen far, off screen.
const TIER_INTERVAL := [0.0, 1.0 / 30.0, 1.0 / 6.0]
const WORK_ANIMS := [Anim.CHOP, Anim.SCRUB, Anim.REPAIR, Anim.WIPE, Anim.SPRAY, Anim.COOK, Anim.MOP]
## Bones whose rotation the pose sets every update, and the mouth shapes
## (consts, so the update allocates no arrays: package Q1).
const POSED := [B.TORSO, B.HEAD, B.ARM_L, B.ARM_R, B.FORE_L, B.FORE_R, B.THIGH_L, B.THIGH_R, B.SHIN_L, B.SHIN_R, B.SKIRT, B.P_BALLOON]
const MOUTHS := [B.M_SMILE, B.M_FLAT, B.M_FROWN, B.M_OPEN]
const PROP_BONES := [B.P_MENU, B.P_FORK, B.P_CUP, B.P_CARD, B.P_PHONE, B.P_PAPER, B.P_KNIFE, B.P_SPATULA, B.P_BRUSH, B.P_WRENCH, B.P_PAD, B.P_CLOTH, B.P_CASE, B.P_FINGER, B.P_BALLOON]

var appearance := {}
var anim := Anim.IDLE
var speed := 0.0            ## 0..1 normalised locomotion speed (above 1.1: dashing)
var carrying := false
var heavy := false
## What is held: &"" (guess from carrying/heavy), &"light", &"plate", &"stack",
## &"crate", &"heavy", &"fixture", &"mop", &"tool".
var held_kind: StringName = &""
var dashing := false
var mood := 1.0             ## 1 happy .. 0 angry
var seated := false
var look_yaw := 0.0         ## extra head turn (chatting, looking around)
var delight := false        ## leaving happy: a bounce in the step
## Tests: force a level of detail (0 near, 1 far, 2 off screen); -1 = auto.
var force_tier := -1

var look := {}
var _skel: Skeleton3D
var _mesh: MeshInstance3D
var _low_mesh: Mesh
var _full_mesh: Mesh
var _bd := {}
var _scale := 1.0
var _tier := 0
var _vis_t := 0.0
var _acc := 0.0
var _evals := 0
var _t := 0.0
var _phase := 0.0
var _anim_t := 0.0
var _last_anim := -1
var _squash := 0.0
var _rot: Array[Vector3] = []
var _tgt: Array[Vector3] = []
var _hip := Vector3.ZERO
var _hip_tgt := Vector3.ZERO
var _shown := {}
var _spd_prev := 0.0
var _stop_lean := 0.0
var _blink := 2.0
var _fidget := -1
var _fidget_t := 0.0
var _fidget_next := 3.0
var _rng := RandomNumberGenerator.new()
var _seed := 0
## What the look says, read once per build instead of every update (Q1).
var _l_kid := false
var _l_tired := false
var _l_guest := true
var _l_blush := false
var _l_carry: StringName = &""
var _l_player := false
var _low_shown := false       ## the far-away body is on (far, or Low graphics)
var _l_props: Array = []      ## prop bones this look carries (others never show)
var _posed := {}              ## bone -> last rotation written (unchanged ones are not rewritten)
var _face_last := Vector4(INF, INF, INF, INF)   ## eye_y, tilt, brow y, joy as last written
var _props_sig: Array = []    ## what decided the props last time
var _face_toggles := -1       ## mouth, blush, sweat, fume as last shown


func build(app: Dictionary) -> void:
	appearance = app
	for c in get_children():
		remove_child(c)
		c.queue_free()
	look = CharacterLooks.resolve(app)
	_bd = look["build"]
	_read_look()
	_seed = CharacterLooks.seed_of(app) % 100000
	_rng.seed = _seed
	_t = _rng.randf() * 10.0
	_fidget_next = _rng.randf_range(1.0, 5.0)
	_skel = Skeleton3D.new()
	_skel.name = "Skeleton"
	for i in B.BONE_COUNT:
		_skel.add_bone(B.BONE_NAMES[i])
	for i in B.BONE_COUNT:
		_skel.set_bone_parent(i, B.parent(i))
		_skel.set_bone_rest(i, Transform3D(Basis.IDENTITY, B.rest(i, _bd)))
	_skel.reset_bone_poses()
	add_child(_skel)
	_mesh = MeshInstance3D.new()
	_mesh.name = "Body"
	_full_mesh = B.assemble(look["parts"], look["palette"], look["key"])
	_low_mesh = null
	_mesh.mesh = _full_mesh
	_mesh.skin = B.skin()
	_skel.add_child(_mesh)
	_mesh.skeleton = NodePath("..")
	_rot.resize(B.BONE_COUNT)
	_tgt.resize(B.BONE_COUNT)
	for i in B.BONE_COUNT:
		_rot[i] = Vector3.ZERO
		_tgt[i] = Vector3.ZERO
	_hip = B.rest(B.HIPS, _bd)
	_hip_tgt = _hip
	_shown.clear()
	_posed.clear()
	_face_last = Vector4(INF, INF, INF, INF)
	_props_sig = []
	_face_toggles = -1
	for bone in B.TOGGLES:
		_show(bone, false)
	_scale = float(app.get("scale", 1.0)) * BASE_SCALE
	if look["build_name"] == &"kid":
		_scale = maxf(_scale, 0.8 * BASE_SCALE)
	scale = Vector3.ONE * _scale
	_acc = 1.0
	_animate(0.0)


func _read_look() -> void:
	_l_kid = look.get("build_name", &"") == &"kid"
	_l_tired = look.get("posture", &"normal") == &"tired"
	_l_guest = look.get("role", &"guest") == &"guest"
	_l_blush = bool(look.get("blush", false))
	_l_carry = look.get("carry", &"")
	_l_player = look.get("role", &"guest") == &"player"
	_low_shown = false
	_l_props = []
	var props: Array = look.get("props", [])
	for bone in PROP_BONES:
		if bone in props:
			_l_props.push_back(bone)


## The body mesh (tests, highlights).
func body() -> MeshInstance3D:
	return _mesh


func skeleton() -> Skeleton3D:
	return _skel


## Is a face shape or prop bone showing right now?
func is_shown(bone: int) -> bool:
	return bool(_shown.get(bone, false))


func lod_tier() -> int:
	return _tier


## How many times the pose has been worked out (tests).
func pose_count() -> int:
	return _evals


## Total height above the floor of the top of the head (for bubbles).
func head_top() -> float:
	if _bd.is_empty():
		return 1.5
	return (float(_bd["hip"]) + B.neck_y(_bd) + B.HEAD_H + 0.05) * _scale


func squash(amount := 1.0) -> void:
	_squash = maxf(_squash, amount)


# -----------------------------------------------------------------------------
# Update
# -----------------------------------------------------------------------------

func _process(delta: float) -> void:
	if _skel == null:
		return
	_vis_t -= delta
	if _vis_t <= 0.0:
		_vis_t = 0.25 + _rng.randf() * 0.05
		_update_tier()
	_acc += delta
	if _acc < TIER_INTERVAL[_tier]:
		return
	var dt := minf(_acc, 0.25)
	_acc = 0.0
	_animate(dt)


func _update_tier() -> void:
	var t := 0
	if force_tier >= 0:
		t = force_tier
	elif is_inside_tree():
		var cam := get_viewport().get_camera_3d()
		if cam:
			var p := global_position + Vector3(0, 0.8, 0)
			if not cam.is_position_in_frustum(p) and not cam.is_position_in_frustum(global_position) and not cam.is_position_in_frustum(p + Vector3(0, 1.2, 0)):
				t = 2
			elif cam.global_position.distance_to(p) > maxf(FAR_DIST, float(cam.call("distance")) * 1.35 if cam.has_method("distance") else 0.0):
				t = 1
	# Low graphics: guests and staff wear their far-away body everywhere
	# (players keep the full one): about half the people's triangles (Q1).
	var low := _tier == 1 or (t == 0 and not _l_player and WorldLook.tier() == 0)
	if t != _tier or low != _low_shown:
		_tier = t
		_low_shown = low
		if low and _low_mesh == null:
			var lo := CharacterLooks.resolve(appearance, true)
			_low_mesh = B.assemble(lo["parts"], lo["palette"], lo["key"])
		if _mesh:
			_mesh.mesh = _low_mesh if low else _full_mesh
			_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if _tier == 2 else GeometryInstance3D.SHADOW_CASTING_SETTING_ON


func _show(bone: int, on: bool) -> void:
	if _shown.has(bone) and bool(_shown[bone]) == on:
		return
	_shown[bone] = on
	if on:
		_skel.set_bone_pose_position(bone, B.rest(bone, _bd))
		_skel.set_bone_pose_scale(bone, Vector3.ONE)
	else:
		# Collapsed and tucked inside the body.
		_skel.set_bone_pose_position(bone, B.rest(bone, _bd) * 0.5)
		_skel.set_bone_pose_scale(bone, Vector3.ONE * 0.001)


## Arm pose: `pitch` < 0 swings forward/up, `out` > 0 away from the body,
## `twist` turns the arm, `elbow` < 0 bends the forearm forward.
func _arm(side: int, pitch: float, out: float, elbow: float, twist := 0.0) -> void:
	var a := B.ARM_L if side < 0 else B.ARM_R
	var f := B.FORE_L if side < 0 else B.FORE_R
	_tgt[a] = Vector3(pitch, twist * side, out * side)
	_tgt[f] = Vector3(elbow, 0, 0)


func _animate(dt: float) -> void:
	_evals += 1
	_t += dt
	var a := anim
	if a != _last_anim:
		_last_anim = a
		_anim_t = 0.0
	else:
		_anim_t += dt
	for i in B.BONE_COUNT:
		_tgt[i] = Vector3.ZERO
	var spd := clampf(speed, 0.0, 1.6)
	var moving := spd > 0.05
	var dash := dashing or spd > 1.15
	var kid := _l_kid
	var tired := _l_tired
	var guest := _l_guest
	var hk := held_kind
	if hk == &"" and carrying:
		hk = &"heavy" if heavy else &"light"
	if not carrying and hk in [&"light", &"plate", &"stack", &"crate", &"heavy", &"fixture"]:
		hk = &""
	var sit := (seated or bool(appearance.get("seated", false))) and not moving
	if a == Anim.SIT and not moving:
		sit = true
	var hip_rest := float(_bd["hip"])
	var hip_y := hip_rest
	var hip_x := 0.0
	var hip_z := 0.0
	# --- Locomotion -----------------------------------------------------------
	var step_rate := 5.5 + 7.0 * spd
	if hk in [&"heavy", &"fixture", &"crate"]:
		step_rate *= 0.8
	if kid:
		step_rate *= 1.2
	_phase += dt * step_rate
	var amp := clampf(spd * 1.4, 0.0, 1.0) * (1.15 if dash else 1.0)
	var sw := sin(_phase)
	var accel := (spd - _spd_prev) / maxf(dt, 0.001)
	_spd_prev = spd
	_stop_lean = lerpf(_stop_lean, clampf(-accel * 0.03, 0.0, 0.25), clampf(dt * 10.0, 0.0, 1.0))
	var torso := Vector3(spd * 0.12 + _stop_lean, sw * 0.12 * amp, -cos(_phase) * 0.03 * amp)
	var head := Vector3(0, -torso.y * 0.6, 0)
	if moving:
		_tgt[B.THIGH_L] = Vector3(sw * 0.75 * amp, 0, 0)
		_tgt[B.THIGH_R] = Vector3(-sw * 0.75 * amp, 0, 0)
		_tgt[B.SHIN_L] = Vector3(maxf(0.0, cos(_phase)) * 1.0 * amp, 0, 0)
		_tgt[B.SHIN_R] = Vector3(maxf(0.0, -cos(_phase)) * 1.0 * amp, 0, 0)
		hip_y += (0.5 - absf(sw)) * 0.06 * amp
		hip_x = sw * 0.012 * amp
		_arm(-1, -sw * 0.8 * amp, 0.08, -0.35 - 0.3 * amp)
		_arm(1, sw * 0.8 * amp, 0.08, -0.35 - 0.3 * amp)
		_tgt[B.SKIRT] = Vector3(0.1 * spd, 0, 0)
		if dash:
			torso.x = 0.42
			_arm(-1, 0.95, 0.35, -0.25)
			_arm(1, 0.95, 0.35, -0.25)
			head.x = -0.25
		elif delight:
			hip_y += absf(sin(_phase)) * 0.05
			_arm(-1, -sw * 1.1, 0.25, -0.8)
			_arm(1, sw * 1.1, 0.25, -0.8)
		if tired:
			torso.x += 0.12
			head.x += 0.25
	else:
		# Breathing, a slow weight shift and arms hanging relaxed.
		hip_x = sin(_t * 0.7 + _seed) * 0.012
		hip_y += sin(_t * 2.2) * 0.004
		torso.x = sin(_t * 2.2) * 0.012 + (0.08 if tired else 0.0)
		head.x = 0.18 if tired else 0.0
		_arm(-1, 0.02, 0.1, -0.15)
		_arm(1, 0.02, 0.1, -0.15)
		if kid and not sit:
			hip_y += absf(sin(_t * 5.0)) * 0.015
	if sit:
		hip_y = SEAT_Y / _scale + 0.075
		hip_x = 0.0
		hip_z = -0.02
		torso = Vector3(-0.04, 0, 0)
		_tgt[B.THIGH_L] = Vector3(-1.5, 0, -0.06)
		_tgt[B.THIGH_R] = Vector3(-1.5, 0, 0.06)
		_tgt[B.SHIN_L] = Vector3(1.5, 0, 0)
		_tgt[B.SHIN_R] = Vector3(1.5, 0, 0)
		_tgt[B.SKIRT] = Vector3(-1.3, 0, 0)
		if kid:
			_tgt[B.SHIN_L] = Vector3(1.4 + sin(_t * 4.0) * 0.45, 0, 0)
			_tgt[B.SHIN_R] = Vector3(1.4 - sin(_t * 4.0) * 0.45, 0, 0)
		_arm(-1, -0.75, -0.1, -0.55)
		_arm(1, -0.75, -0.1, -0.55)
	# --- Holding things --------------------------------------------------------
	if hk != &"" and a in [Anim.IDLE, Anim.WALK, Anim.SIT]:
		var lean_back := 0.0
		match hk:
			&"light":
				_arm(1, -1.2, -0.3, -0.45)
			&"plate":
				_arm(1, -1.25, -0.42, -0.7)
				_arm(-1, -0.15 - sw * 0.3 * amp, 0.35, -0.5)
			&"stack":
				_arm(-1, -1.25, -0.32, -0.45)
				_arm(1, -1.25, -0.32, -0.45)
				lean_back = 0.07
			&"crate":
				_arm(-1, -1.15, -0.05, -0.75)
				_arm(1, -1.15, -0.05, -0.75)
				lean_back = 0.12
				torso.z += sin(_phase) * 0.06 * amp
			&"heavy", &"fixture":
				_arm(-1, -0.95, 0.12, -0.55)
				_arm(1, -0.95, 0.12, -0.55)
				lean_back = 0.16 if hk == &"heavy" else 0.22
				hip_y -= 0.03
				_tgt[B.SHIN_L].x += 0.25
				_tgt[B.SHIN_R].x += 0.25
				_tgt[B.THIGH_L].x -= 0.12
				_tgt[B.THIGH_R].x -= 0.12
				torso.z += sin(_phase) * 0.05 * amp
			&"mop":
				_arm(1, -0.95, -0.3, -0.5)
				_arm(-1, -0.65, -0.35, -0.95)
			&"tool":
				_arm(-1, -1.2, -0.3, -0.3)
				_arm(1, -1.2, -0.3, -0.3)
		torso.x -= lean_back
		head.x += lean_back * 0.5
	# --- Actions ---------------------------------------------------------------
	var u := _anim_t
	var face_override := &""
	match a:
		Anim.CHOP:
			_arm(-1, -1.05, -0.3, -0.8)
			_arm(1, -0.8, -0.18, -0.55 - absf(sin(_t * 13.0)) * 1.0)
			torso.x = 0.2
			head.x = 0.38
			hip_y += absf(sin(_t * 13.0)) * 0.006
		Anim.SCRUB:
			var s := _t * 11.0
			_arm(-1, -1.0 + sin(s) * 0.15, -0.22 + cos(s) * 0.12, -0.7)
			_arm(1, -1.0 - sin(s) * 0.15, -0.22 - cos(s) * 0.12, -0.7)
			torso.x = 0.25
			torso.z = sin(s) * 0.05
			head.x = 0.35
		Anim.COOK:
			var flip := pow(maxf(0.0, sin(_t * 6.0)), 4.0)
			_arm(1, -1.05, -0.15, -0.9 - flip * 1.1)
			_arm(-1, 0.3, 0.6, -1.3)
			torso.x = 0.1
			head.x = 0.3
		Anim.REPAIR:
			hip_y -= 0.12
			_tgt[B.THIGH_L] = Vector3(-1.0, 0, -0.15)
			_tgt[B.THIGH_R] = Vector3(-1.0, 0, 0.15)
			_tgt[B.SHIN_L] = Vector3(1.6, 0, 0)
			_tgt[B.SHIN_R] = Vector3(1.6, 0, 0)
			torso.x = 0.35
			head.x = 0.2
			_arm(1, -1.2, -0.1, -0.4)
			_tgt[B.FORE_R].y = sin(_t * 9.0) * 0.8
			_arm(-1, -1.0, -0.1, -0.3)
		Anim.WIPE, Anim.MOP:
			if a == Anim.MOP or hk == &"mop":
				var m := sin(_t * 5.0)
				torso.y = m * 0.35
				torso.x = 0.12
				_arm(1, -0.85, -0.3, -0.55)
				_arm(-1, -0.6, -0.35, -0.95)
			else:
				_arm(1, -1.1, sin(_t * 7.0) * 0.35 - 0.1, -0.3 + cos(_t * 7.0) * 0.2)
				_arm(-1, -0.9, -0.05, -0.2)
				torso.x = 0.3
				head.x = 0.3
		Anim.SPRAY:
			_arm(-1, -1.35, -0.25, -0.15)
			_arm(1, -1.35, -0.25, -0.15)
			torso.x = -0.08 + sin(_t * 40.0) * 0.015
			_tgt[B.THIGH_L] = Vector3(-0.25, 0, -0.12)
			_tgt[B.THIGH_R] = Vector3(0.2, 0, 0.12)
			face_override = &"effort"
		Anim.THINK:
			if guest and _l_carry != &"pad":
				_arm(1, -0.6, -0.35, -2.1)
				head.z = 0.15
				head.x = -0.15
			else:
				_arm(-1, -0.9, -0.25, -1.0)
				_arm(1, -0.8, -0.35, -1.2 + sin(_t * 12.0) * 0.12)
				head.x = 0.3
		Anim.WAVE:
			var fast := mood < 0.4
			var w := _t * (14.0 if fast else 9.0)
			_arm(1, -2.9 + sin(w) * 0.12, 0.2 + sin(w) * 0.25, -0.3 + sin(w) * 0.4)
			if fast:
				_arm(-1, -2.7 - sin(w) * 0.12, 0.25 - sin(w) * 0.25, -0.3)
				hip_y += absf(sin(w)) * 0.02
			head.x = -0.15
			if sit:
				hip_y += 0.02
		Anim.UPSET:
			if moving:
				# Storming out: a stamping walk, fists pumping, head down.
				_arm(-1, -sw * 1.2, 0.35, -1.4)
				_arm(1, sw * 1.2, 0.35, -1.4)
				torso.x = 0.3
				head.x = 0.25
				hip_y += absf(sw) * 0.03
			else:
				_arm(-1, -1.9, 0.55, -1.4 + sin(_t * 16.0) * 0.15)
				_arm(1, -1.9, 0.55, -1.4 - sin(_t * 16.0) * 0.15)
				if not sit:
					_tgt[B.THIGH_R] = Vector3(-0.5 * maxf(0.0, sin(_t * 8.0)), 0, 0)
		Anim.CHEER:
			_arm(-1, -2.7, 0.5 + sin(_t * 10.0) * 0.1, 0.0)
			_arm(1, -2.7, 0.5 - sin(_t * 10.0) * 0.1, 0.0)
			hip_y += absf(sin(_t * 7.0)) * (0.02 if sit else 0.07)
			head.x = -0.2
		Anim.EAT, Anim.DRINK:
			var cyc := fmod(_t + _seed * 0.01, 2.0) / 2.0
			var drinking := a == Anim.DRINK or int((_t + _seed * 0.01) / 2.0) % 4 == 3
			var lift := smoothstep(0.15, 0.45, cyc) * (1.0 - smoothstep(0.7, 0.95, cyc))
			_arm(-1, -0.8, -0.1, -0.6)
			if drinking:
				_arm(1, -0.8 - lift * 0.35, -0.25 - lift * 0.1, -0.6 - lift * 1.3)
				head.x = -lift * 0.2
			else:
				_arm(1, -0.75 - lift * 0.35, -0.2 - lift * 0.15, -0.6 - lift * 1.5)
				head.x = 0.2 - lift * 0.25
			face_override = &"open" if lift > 0.8 else (&"chew" if not drinking else &"")
		Anim.READ:
			_arm(-1, -0.95, -0.32, -1.05)
			_arm(1, -0.95, -0.32, -1.05)
			head.x = 0.22
			head.y = sin(_t * 0.9 + _seed) * 0.22
		Anim.TALK:
			_arm(1, -0.7 + sin(_t * 3.0) * 0.2, -0.1, -1.0 + sin(_t * 5.3) * 0.4)
			head.x = sin(_t * 4.0) * 0.08
			face_override = &"talk" if fmod(_t + _seed, 3.5) < 2.0 else &""
		Anim.IMPATIENT:
			# Arms crossed, tapping a foot, glancing at a watch.
			var watch := fmod(_t + _seed * 0.1, 5.0) > 4.0
			if watch:
				_arm(-1, -1.3, -0.45, -1.5)
				head.x = 0.3
				head.y = 0.35
			else:
				_arm(-1, -0.5, -0.55, -1.75, 0.0)
				head.z = 0.12
				head.y = sin(_t * 1.3) * 0.35
			_arm(1, -0.6, -0.6, -1.65, 0.0)
			torso.z += sin(_t * 1.6) * 0.03
			if sit:
				torso.x = -0.12
			else:
				var tap := maxf(0.0, sin(_t * 9.0))
				_tgt[B.THIGH_R] = Vector3(-0.08 - 0.12 * tap, 0, 0.05)
				_tgt[B.SHIN_R] = Vector3(0.15 * tap, 0, 0)
		Anim.PAY:
			_arm(1, -1.35, -0.1, -0.2)
			face_override = &"smile"
		Anim.TOSS:
			var k := clampf(u / 0.35, 0.0, 1.0)
			if k < 0.35:
				_arm(1, 0.6, 0.15, -0.6)
				torso.y = 0.3
			else:
				_arm(1, -2.2, 0.1, 0.0)
				torso.y = -0.25
				torso.x = 0.15
		Anim.CATCH:
			var k2 := clampf(u / 0.3, 0.0, 1.0)
			_arm(-1, -1.5, 0.3 - k2 * 0.6, -0.6 * k2)
			_arm(1, -1.5, 0.3 - k2 * 0.6, -0.6 * k2)
			face_override = &"open"
		Anim.PING:
			_arm(1, -1.6, -0.05, 0.0)
			_arm(-1, 0.3, 0.55, -1.3)
			hip_y += absf(sin(minf(u * 8.0, PI))) * 0.05
			head.x = -0.1
			face_override = &"open" if u < 0.4 else &""
		Anim.PHONE:
			_arm(1, -0.7, -0.35, -1.6 + sin(_t * 9.0) * 0.06)
			head.x = 0.4
	# --- Idle fidgets: nobody is ever a statue ---------------------------------
	var idle := a in [Anim.IDLE, Anim.SIT] and not moving and hk == &""
	_fidget_next -= dt
	if idle and _fidget < 0 and _fidget_next <= 0.0:
		_fidget = _rng.randi_range(0, 5)
		_fidget_t = 0.0
	if _fidget >= 0:
		_fidget_t += dt
		var dur := 1.8
		if not idle or _fidget_t >= dur:
			_fidget = -1
			_fidget_next = _rng.randf_range(2.5, 7.0) * (0.5 if kid else 1.0)
		else:
			var fw := smoothstep(0.0, 0.3, _fidget_t) * (1.0 - smoothstep(dur - 0.3, dur, _fidget_t))
			match _fidget:
				0, 1:
					head.y = lerpf(head.y, 0.7 if _fidget == 0 else -0.7, fw)
				2:
					_tgt[B.ARM_R] = _tgt[B.ARM_R].lerp(Vector3(-2.6, 0, 0.3), fw)
					_tgt[B.FORE_R] = _tgt[B.FORE_R].lerp(Vector3(-1.4, 0, 0), fw)
					head.z = lerpf(head.z, -0.15, fw)
				3:
					if not sit:
						_tgt[B.ARM_L] = _tgt[B.ARM_L].lerp(Vector3(-2.8, 0, -0.35), fw)
						_tgt[B.ARM_R] = _tgt[B.ARM_R].lerp(Vector3(-2.8, 0, 0.35), fw)
						torso.x = lerpf(torso.x, -0.12, fw)
					else:
						torso.x = lerpf(torso.x, -0.15, fw)
				4:
					hip_x = lerpf(hip_x, 0.03, fw)
					torso.z = lerpf(torso.z, -0.08, fw)
					head.z = lerpf(head.z, 0.1, fw)
				5:
					if not sit:
						_tgt[B.ARM_L] = _tgt[B.ARM_L].lerp(Vector3(0.35, 0, -0.5), fw)
						_tgt[B.FORE_L] = _tgt[B.FORE_L].lerp(Vector3(-1.4, 0, 0), fw)
						_tgt[B.ARM_R] = _tgt[B.ARM_R].lerp(Vector3(0.35, 0, 0.5), fw)
						_tgt[B.FORE_R] = _tgt[B.FORE_R].lerp(Vector3(-1.4, 0, 0), fw)
					else:
						head.y = lerpf(head.y, 0.5, fw)
	head.y += look_yaw
	# --- Carried props ----------------------------------------------------------
	var carry := _l_carry
	var free_hands := a in [Anim.IDLE, Anim.WALK, Anim.SIT, Anim.TALK, Anim.IMPATIENT, Anim.WAVE, Anim.CHEER, Anim.UPSET, Anim.THINK]
	if carry == &"balloon":
		_tgt[B.P_BALLOON] = Vector3(sin(_t * 1.3 + _seed) * 0.12 + spd * 0.35, 0, sin(_t * 0.9) * 0.15)
		if free_hands and not sit:
			_arm(-1, -0.35, 0.25, -0.5)
	elif carry == &"paper" and sit and a in [Anim.SIT, Anim.TALK, Anim.IMPATIENT]:
		_arm(-1, -0.95, -0.32, -1.05)
		_arm(1, -0.95, -0.32, -1.05)
		head.x = 0.2
	elif carry == &"case" and free_hands and not sit:
		_tgt[B.ARM_L] = Vector3(_tgt[B.ARM_L].x * 0.4, 0, -0.05)
		_tgt[B.FORE_L] = Vector3(-0.05, 0, 0)
	# --- Apply ------------------------------------------------------------------
	_tgt[B.TORSO] = torso
	_tgt[B.HEAD] = head
	_hip_tgt = Vector3(hip_x, hip_y, hip_z)
	var k := 1.0 if dt <= 0.0 else clampf(dt * 16.0, 0.0, 1.0)
	_hip = _hip.lerp(_hip_tgt, 1.0 if dt <= 0.0 else clampf(dt * 20.0, 0.0, 1.0))
	_skel.set_bone_pose_position(B.HIPS, _hip)
	for i in POSED:
		var r: Vector3 = _rot[i].lerp(_tgt[i], k)
		_rot[i] = r
		# A bone already at this rotation is not written again (the same
		# pose, without the engine call: Q1).
		if _posed.get(i) != r:
			_posed[i] = r
			_skel.set_bone_pose_rotation(i, Quaternion.from_euler(r))
	_props(a, hk, carry, sit, moving)
	_face(dt, a, hk, moving, face_override)
	# Squash and stretch
	if _squash > 0.0:
		_squash = maxf(_squash - dt * 5.0, 0.0)
		var s := sin(_squash * PI) * 0.1
		scale = Vector3(1.0 + s, 1.0 - s, 1.0 + s) * _scale
	elif dash:
		scale = Vector3(0.95, 1.07, 0.95) * _scale
	elif not is_equal_approx(scale.y, _scale):
		scale = Vector3.ONE * _scale


func _props(a: int, hk: StringName, carry: StringName, sit: bool, moving: bool) -> void:
	# Only the props this look carries can show (the rest stay hidden from
	# the build): no dictionary per update (Q1).
	if _l_props.is_empty():
		return
	var cyc := int((_t + _seed * 0.01) / 2.0) % 4 == 3
	# What shows depends only on these: unchanged since the last update,
	# nothing to do.
	var sig := [a, hk, carry, sit, cyc]
	if sig == _props_sig:
		return
	_props_sig = sig
	for bone in _l_props:
		_show(bone, _want_prop(bone, a, hk, carry, sit, cyc))


func _want_prop(bone: int, a: int, hk: StringName, carry: StringName, sit: bool, cyc: bool) -> bool:
	match bone:
		B.P_MENU: return a == Anim.READ
		B.P_FORK: return a == Anim.EAT and not cyc
		B.P_CUP: return a == Anim.DRINK or (a == Anim.EAT and cyc)
		B.P_CARD: return a == Anim.PAY
		B.P_PHONE: return a == Anim.PHONE
		B.P_PAPER: return carry == &"paper" and sit and a in [Anim.SIT, Anim.TALK, Anim.IMPATIENT]
		B.P_KNIFE: return a == Anim.CHOP
		B.P_SPATULA: return a == Anim.COOK
		B.P_BRUSH: return a == Anim.SCRUB
		B.P_WRENCH: return a == Anim.REPAIR
		B.P_PAD: return a == Anim.THINK or (carry == &"pad" and a in [Anim.SIT, Anim.IDLE, Anim.TALK, Anim.WALK, Anim.IMPATIENT])
		B.P_CLOTH: return a == Anim.WIPE and hk != &"mop"
		B.P_CASE: return carry == &"case" and not sit
		B.P_FINGER: return carry == &"finger" and not (a in [Anim.EAT, Anim.DRINK, Anim.READ, Anim.PAY, Anim.PHONE])
		B.P_BALLOON: return carry == &"balloon"
	return false


## Faces: mood picks the mouth and brows; actions can override. Joy eyes,
## blush, sweat and the anger mark come and go with them.
func _face(dt: float, a: int, hk: StringName, moving: bool, over: StringName) -> void:
	var m := clampf(mood, 0.0, 1.0)
	var mouth := B.M_SMILE if m > 0.66 else (B.M_FLAT if m > 0.36 else B.M_FROWN)
	var joy := false
	var blush := _l_blush
	var sweat := m < 0.45 and m > 0.15
	var fume := m < 0.2
	var anger := clampf(1.0 - m * 2.2, 0.0, 1.0)
	var worry := 0.0
	if a in WORK_ANIMS:
		mouth = B.M_FLAT
		anger = maxf(anger, 0.25)
	if hk in [&"heavy", &"fixture"]:
		mouth = B.M_FLAT
		sweat = true
	if dashing or speed > 1.15:
		mouth = B.M_OPEN
	if _l_tired:
		sweat = true
		worry = 0.6
		if mouth == B.M_SMILE:
			mouth = B.M_FLAT
	match a:
		Anim.CHEER:
			mouth = B.M_OPEN
			joy = true
			blush = true
			anger = 0.0
		Anim.UPSET:
			mouth = B.M_OPEN if fmod(_t, 0.8) < 0.5 else B.M_FROWN
			fume = true
			anger = 1.0
		Anim.IMPATIENT:
			worry = 0.0 if anger > 0.3 else 0.5
	if delight:
		joy = moving or fmod(_t, 2.0) < 1.2
		mouth = B.M_SMILE if not joy else B.M_OPEN
		blush = true
	match over:
		&"open":
			mouth = B.M_OPEN
		&"chew":
			mouth = B.M_SMILE if fmod(_t * 3.0, 1.0) < 0.5 and m > 0.5 else B.M_FLAT
			joy = m > 0.85 and fmod(_t, 4.0) < 1.2
		&"talk":
			mouth = B.M_OPEN if fmod(_t * 6.0, 1.0) < 0.5 else (B.M_SMILE if m > 0.5 else B.M_FLAT)
		&"smile":
			mouth = B.M_SMILE
		&"effort":
			mouth = B.M_FLAT
			sweat = true
	var toggles := mouth | (int(blush) << 8) | (int(sweat) << 9) | (int(fume) << 10)
	if toggles != _face_toggles:
		_face_toggles = toggles
		for mb in MOUTHS:
			_show(mb, mb == mouth)
		_show(B.BLUSH, blush)
		_show(B.SWEAT, sweat)
		_show(B.FUME, fume)
	# Blinks (joy eyes replace the eyes).
	_blink -= dt
	var eye_y := 1.0
	if _blink < 0.0:
		eye_y = 0.12
		if _blink < -0.12:
			_blink = _rng.randf_range(1.8, 4.5)
	if _l_tired:
		eye_y *= 0.55
	_show(B.EYES_JOY, joy)
	# Brows: anger pulls the inner ends down, worry lifts them.
	var tilt := anger * 0.5 - worry * 0.35
	var by := -anger * 0.018 + worry * 0.012 + (0.02 if joy or mouth == B.M_OPEN else 0.0)
	# Eyes and brows are written only when they change (most updates they
	# don't: Q1).
	var face := Vector4(eye_y, tilt, by, 1.0 if joy else 0.0)
	if face != _face_last:
		_face_last = face
		if joy:
			_skel.set_bone_pose_scale(B.EYES, Vector3.ONE * 0.001)
		else:
			_skel.set_bone_pose_scale(B.EYES, Vector3(1.0, eye_y, 1.0))
		_skel.set_bone_pose_rotation(B.BROW_L, Quaternion.from_euler(Vector3(0, 0, -tilt)))
		_skel.set_bone_pose_rotation(B.BROW_R, Quaternion.from_euler(Vector3(0, 0, tilt)))
		_skel.set_bone_pose_position(B.BROW_L, B.rest(B.BROW_L, _bd) + Vector3(0, by, 0))
		_skel.set_bone_pose_position(B.BROW_R, B.rest(B.BROW_R, _bd) + Vector3(0, by, 0))
	if is_shown(B.FUME):
		_skel.set_bone_pose_scale(B.FUME, Vector3.ONE * (1.0 + absf(sin(_t * 6.0)) * 0.25))


## Older callers: a generic everyday person.
static func random_appearance(rng: RandomNumberGenerator) -> Dictionary:
	var styles := [&"short", &"long", &"bun", &"spiky", &"pony", &"curly", &"none"]
	return {
		"skin": Pal.pick(Pal.SKIN_TONES, rng),
		"hair": Pal.pick(Pal.HAIR_COLORS, rng),
		"hair_style": Pal.pick(styles, rng),
		"shirt": Pal.pick(Pal.CLOTH_COLORS, rng),
		"pants": Pal.pick(Pal.CLOTH_COLORS, rng).darkened(0.35),
		"shoes": Pal.pick([Pal.RUBBER, Pal.WALNUT, Color("e8e2d6"), Pal.CHARCOAL], rng),
		"glasses": rng.randf() < 0.18,
		"mustache": rng.randf() < 0.1,
	}
