class_name DioramaCamera
extends Camera3D
## Semi-fixed overhead camera that looks down on the restaurant like a
## miniature model. In play it follows the crew closely enough that people
## and food read, keeps every player in shot, and leans toward the middle of
## the building for context; the overview button frames the whole place. It
## never rotates, and it moves smoothly: small steps inside a dead zone are
## ignored and everything else eases in on a critically damped spring, so it
## never swings or lurches. A gentle tilt-shift blur sells the miniature look.

@export var pitch_deg := 54.0
## Closest the camera comes in normal play (metres from the point it looks at).
@export var min_distance := 12.5
@export var margin := 1.0
## How strongly the framing eases toward the players (0 = always whole
## building, 1 = just the players).
@export var player_focus := 0.45
## However big the place, the default view is never wider than this many
## times what the players alone need (the 59 m train would otherwise shrink
## everyone to a few pixels).
@export var spread_cap := 1.25
## Space kept around the group of players, in metres.
@export var player_pad := 3.6
## The framing ignores the players' movement until the wanted focus has moved
## this far (metres), then follows only the excess.
@export var dead_zone := 0.9
## Seconds the spring takes to settle (roughly) on a new focus / distance.
@export var follow_time := 0.55
@export var zoom_time := 0.9

var building_rect := Rect2(0, 0, 20, 10)
var targets: Array[Node3D] = []
var zoom_bias := 0.0           ## Player controlled (-0.35 .. 0.35)
var overview := false          ## Force the full-building framing.
## Fractions of the screen covered by the HUD at the top and bottom. The
## restaurant is framed in the space between, so nothing hides under it.
var safe_top := 0.0
var safe_bottom := 0.0
var tilt_shift := true:
	set(v):
		if v != tilt_shift:
			tilt_shift = v
			_dof_dirty = true

var _focus := Vector3.ZERO
var _dist := 20.0
var _focus_vel := Vector3.ZERO
var _dist_vel := 0.0
## Where the dead zone is centred (the focus the camera is heading for).
var _goal := Vector3.ZERO
var _goal_dist := 20.0
var _shake := 0.0
var _attrs: CameraAttributesPractical
var _initialized := false
## What the framing was last worked out from. While none of it changes and the
## camera has settled, a frame costs almost nothing.
var _sig := PackedFloat32Array()
var _last_sig := PackedFloat32Array()
var _settled := false
var _dof_dirty := true
var _dof_dist := -1.0


func _ready() -> void:
	fov = 34.0
	near = 0.5
	far = 260.0
	_attrs = CameraAttributesPractical.new()
	attributes = _attrs
	# These never change; only the distances follow the zoom.
	_attrs.dof_blur_far_transition = 10.0
	_attrs.dof_blur_near_transition = 4.0
	_attrs.dof_blur_amount = 0.05
	current = true


## How far the camera is from the point it looks at.
func distance() -> float:
	return _dist


func set_building_rect(r: Rect2) -> void:
	building_rect = r


func snap() -> void:
	_initialized = false
	_settled = false


## `amount` is scaled by the player's shake setting (0 turns shake off).
func add_shake(amount: float) -> void:
	var scale := Settings.shake_scale()
	if scale <= 0.0:
		return
	_shake = maxf(_shake, amount * scale)
	_settled = false


func _aspect() -> float:
	var vp := get_viewport()
	if vp:
		var sz := vp.get_visible_rect().size
		if sz.y > 0:
			return sz.x / sz.y
	return 16.0 / 9.0


## Half the vertical view (as a tangent) left between the HUD's bands.
func _half_v() -> float:
	return tan(deg_to_rad(fov) * 0.5) * clampf(1.0 - safe_top - safe_bottom, 0.4, 1.0)


func _required_distance(r: Rect2) -> float:
	var aspect := _aspect()
	var pitch := deg_to_rad(pitch_deg)
	var half_v := _half_v()
	var d_depth := (r.size.y * sin(pitch) * 0.5) / half_v + r.size.y * cos(pitch) * 0.25
	# The front edge of the rect is closer to the camera than the focus point,
	# so it appears narrower; pad the width requirement to compensate.
	var d_width := (r.size.x * 0.5) / (half_v * aspect) * (1.0 + 0.35 * r.size.y / maxf(r.size.x, 1.0))
	return maxf(d_depth, d_width)


## How far (on the ground, in x and z) from the focus the view reaches at
## distance `d`, a little inside the true edge.
func _view_half(d: float) -> Vector2:
	var half_v := _half_v()
	var pitch := deg_to_rad(pitch_deg)
	return Vector2(d * half_v * _aspect() * 0.86, d * half_v / sin(pitch) * 0.8)


## Everything the framing depends on, in one flat array, filled in place.
func _fill_signature(vehicles: Array[Node]) -> void:
	var live := 0
	for t in targets:
		if is_instance_valid(t):
			live += 1
	_sig.resize(16 + live * 2 + vehicles.size() * 2)
	_sig[0] = building_rect.position.x
	_sig[1] = building_rect.position.y
	_sig[2] = building_rect.size.x
	_sig[3] = building_rect.size.y
	_sig[4] = zoom_bias
	_sig[5] = 1.0 if overview else 0.0
	_sig[6] = safe_top
	_sig[7] = safe_bottom
	_sig[8] = player_focus
	_sig[9] = min_distance
	_sig[10] = margin
	_sig[11] = fov
	_sig[12] = pitch_deg
	var vp := get_viewport()
	var sz := vp.get_visible_rect().size if vp else Vector2.ZERO
	_sig[13] = sz.x
	_sig[14] = sz.y
	_sig[15] = float(live)
	var i := 16
	for t in targets:
		if is_instance_valid(t):
			var p := t.global_position
			_sig[i] = p.x
			_sig[i + 1] = p.z
			i += 2
	for v in vehicles:
		var p := (v as Node3D).global_position
		_sig[i] = p.x
		_sig[i + 1] = p.z
		i += 2


## The framing wanted right now: [focus, distance]. Pure maths on the
## building, the players and the HUD bands (the tests call it directly).
func target_framing(vehicles: Array = []) -> Array:
	var full := building_rect.grow(margin)
	# In the overview, keep arriving delivery vehicles in shot (the truck is a
	# big moment).
	if overview:
		for v in vehicles:
			var vp := (v as Node3D).global_position
			if absf(vp.x - full.get_center().x) < full.size.x * 0.5 + 8.0 and absf(vp.z - full.get_center().y) < full.size.y * 0.5 + 6.0:
				full = full.expand(Vector2(vp.x + 2.6, vp.z)).expand(Vector2(vp.x - 2.6, vp.z))
	var d_full := _required_distance(full)
	var bc := Vector3(full.get_center().x, 0, full.get_center().y)
	var focus := bc
	var dist := d_full
	var live: Array[Node3D] = []
	for t in targets:
		if is_instance_valid(t):
			live.push_back(t)
	if not live.is_empty() and not overview:
		var pr := Rect2(Vector2(live[0].global_position.x, live[0].global_position.z), Vector2.ZERO)
		for t in live:
			pr = pr.expand(Vector2(t.global_position.x, t.global_position.z))
		var core := pr
		pr = pr.grow(player_pad)
		var d_players := maxf(_required_distance(pr), min_distance)
		dist = lerpf(d_full, d_players, player_focus)
		dist = clampf(dist, d_players, maxf(d_players, minf(d_full, d_players * spread_cap)))
		dist = maxf(dist * (1.0 + zoom_bias), maxf(min_distance * 0.7, _required_distance(core.grow(1.2))))
		# Centre on the players, then lean toward the middle of the building
		# by half of whatever slack the view has around them, so they all
		# stay in shot.
		var pc := Vector3(pr.get_center().x, 0, pr.get_center().y)
		var slack := _view_half(dist) - core.size * 0.5 - Vector2(1.2, 1.2)
		slack = slack.max(Vector2.ZERO)
		var lean := bc - pc
		focus = pc + Vector3(clampf(lean.x, -slack.x, slack.x), 0, clampf(lean.z, -slack.y, slack.y)) * 0.5
	else:
		dist *= 1.0 + (zoom_bias if not overview else 0.0)
	return [focus, maxf(dist, min_distance * 0.5)]


func _process(delta: float) -> void:
	var vehicles := get_tree().get_nodes_in_group(&"vehicles")
	_fill_signature(vehicles)
	# Nothing moved and the camera has come to rest: nothing to do this frame.
	if _settled and _shake <= 0.0 and _sig == _last_sig:
		return
	_last_sig = _sig.duplicate()
	var want := target_framing(vehicles)
	var target_focus: Vector3 = want[0]
	var target_dist: float = want[1]
	if not _initialized:
		_goal = target_focus
		_goal_dist = target_dist
		_focus = target_focus
		_dist = target_dist
		_focus_vel = Vector3.ZERO
		_dist_vel = 0.0
		_initialized = true
	else:
		# Dead zone: small wanders don't move the camera at all; beyond it the
		# goal is dragged along by the excess only.
		var off := target_focus - _goal
		var dz := dead_zone if not overview else 0.0
		if off.length() > dz:
			_goal += off.normalized() * (off.length() - dz)
		if absf(target_dist - _goal_dist) > dz * 0.8 or overview:
			_goal_dist = target_dist - signf(target_dist - _goal_dist) * (0.0 if overview else dz * 0.8)
		_focus = _damp_v(_focus, _goal, delta, follow_time)
		_dist = _damp_f(_dist, _goal_dist, delta, zoom_time)
	_place(delta)
	var resting := _focus_vel.length() < 0.01 and absf(_dist_vel) < 0.01 and _focus.distance_to(_goal) < 0.01 and absf(_dist - _goal_dist) < 0.01
	_settled = _shake <= 0.0 and resting


## Puts the camera where the focus and distance say (plus any shake).
func _place(delta: float) -> void:
	var pitch := deg_to_rad(pitch_deg)
	var offset := Vector3(0, sin(pitch), cos(pitch)) * _dist
	# Aim a little north of the focus so it sits in the middle of the free
	# area rather than the middle of the screen.
	var shift := (safe_top - safe_bottom) * 0.5
	var aim := _focus - Vector3(0, 0, shift * 2.0 * _dist * tan(deg_to_rad(fov) * 0.5) / sin(pitch))
	var shake_off := Vector3.ZERO
	if _shake > 0.0:
		_shake = maxf(_shake - delta * 2.5, 0.0)
		shake_off = Vector3(randf_range(-1, 1), randf_range(-1, 1), 0) * _shake * 0.12
	global_position = aim + offset + shake_off
	look_at(aim + shake_off, Vector3.UP)
	_update_dof()


## Jumps straight to the wanted framing (tests, and loading a restaurant).
func frame_now() -> void:
	var want := target_framing(get_tree().get_nodes_in_group(&"vehicles") if is_inside_tree() else [])
	_goal = want[0]
	_goal_dist = want[1]
	_focus = _goal
	_dist = _goal_dist
	_focus_vel = Vector3.ZERO
	_dist_vel = 0.0
	_initialized = true
	_place(0.0)


## Critically damped spring (no overshoot, no sudden starts).
func _damp_v(cur: Vector3, goal: Vector3, dt: float, t: float) -> Vector3:
	var w := 2.0 / maxf(t, 0.01)
	var x := w * dt
	var e := 1.0 / (1.0 + x + 0.48 * x * x + 0.235 * x * x * x)
	var change := cur - goal
	var tmp := (_focus_vel + change * w) * dt
	_focus_vel = (_focus_vel - tmp * w) * e
	var out := goal + (change + tmp) * e
	if (goal - cur).dot(out - goal) > 0.0:
		out = goal
		_focus_vel = Vector3.ZERO
	return out


func _damp_f(cur: float, goal: float, dt: float, t: float) -> float:
	var w := 2.0 / maxf(t, 0.01)
	var x := w * dt
	var e := 1.0 / (1.0 + x + 0.48 * x * x + 0.235 * x * x * x)
	var change := cur - goal
	var tmp := (_dist_vel + change * w) * dt
	_dist_vel = (_dist_vel - tmp * w) * e
	var out := goal + (change + tmp) * e
	if (goal - cur) * (out - goal) > 0.0:
		out = goal
		_dist_vel = 0.0
	return out


func _update_dof() -> void:
	if _attrs == null or (not _dof_dirty and is_equal_approx(_dist, _dof_dist)):
		return
	_dof_dirty = false
	_dof_dist = _dist
	_attrs.dof_blur_far_enabled = tilt_shift
	_attrs.dof_blur_near_enabled = tilt_shift
	_attrs.dof_blur_far_distance = _dist + 9.0
	_attrs.dof_blur_near_distance = maxf(_dist - 9.0, 1.0)


func focus_point() -> Vector3:
	return _focus


## Projects a world position to screen (for UI anchoring).
func screen_pos(p: Vector3) -> Vector2:
	return unproject_position(p)


## The part of the screen not covered by the HUD bands, in pixels.
func safe_rect() -> Rect2:
	var sz := get_viewport().get_visible_rect().size if get_viewport() else Vector2(1600, 900)
	return Rect2(0, sz.y * safe_top, sz.x, sz.y * (1.0 - safe_top - safe_bottom))


## True if world point `p` is on screen, clear of the HUD bands.
func sees(p: Vector3, inset := 0.0) -> bool:
	if is_position_behind(p):
		return false
	return safe_rect().grow(-inset).has_point(unproject_position(p))
