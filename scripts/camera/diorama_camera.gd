class_name DioramaCamera
extends Camera3D
## Semi-fixed overhead camera that looks down on the restaurant like a
## miniature model. It frames the whole building, eases in slightly when the
## players are clustered, and never rotates during play, so players never have
## to fight it. A gentle tilt-shift blur sells the miniature look.

@export var pitch_deg := 54.0
@export var min_distance := 16.0
@export var margin := 1.0
## How strongly the framing eases toward the players (0 = always whole building).
@export var player_focus := 0.28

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
	far = 200.0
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


func _required_distance(r: Rect2) -> float:
	var vfov := deg_to_rad(fov)
	var aspect := 16.0 / 9.0
	var vp := get_viewport()
	if vp:
		var sz := vp.get_visible_rect().size
		if sz.y > 0:
			aspect = sz.x / sz.y
	var pitch := deg_to_rad(pitch_deg)
	var half_v := tan(vfov * 0.5) * clampf(1.0 - safe_top - safe_bottom, 0.4, 1.0)
	var d_depth := (r.size.y * sin(pitch) * 0.5) / half_v + r.size.y * cos(pitch) * 0.25
	# The front edge of the rect is closer to the camera than the focus point,
	# so it appears narrower; pad the width requirement to compensate.
	var d_width := (r.size.x * 0.5) / (half_v * aspect) * (1.0 + 0.35 * r.size.y / maxf(r.size.x, 1.0))
	return maxf(d_depth, d_width)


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


func _process(delta: float) -> void:
	var vehicles := get_tree().get_nodes_in_group(&"vehicles")
	_fill_signature(vehicles)
	# Nothing moved and the camera has come to rest: nothing to do this frame.
	if _settled and _shake <= 0.0 and _sig == _last_sig:
		return
	_last_sig = _sig.duplicate()
	var full := building_rect.grow(margin)
	# Keep arriving delivery vehicles in shot (the truck is a big moment).
	for v in vehicles:
		var vp := (v as Node3D).global_position
		if absf(vp.x - full.get_center().x) < full.size.x * 0.5 + 8.0 and absf(vp.z - full.get_center().y) < full.size.y * 0.5 + 6.0:
			full = full.expand(Vector2(vp.x + 2.6, vp.z)).expand(Vector2(vp.x - 2.6, vp.z))
	var d_full := _required_distance(full)
	var target_focus := Vector3(full.get_center().x, 0, full.get_center().y)
	var target_dist := d_full
	var live: Array[Node3D] = []
	for t in targets:
		if is_instance_valid(t):
			live.push_back(t)
	if not live.is_empty() and not overview:
		var pr := Rect2(Vector2(live[0].global_position.x, live[0].global_position.z), Vector2.ZERO)
		for t in live:
			pr = pr.expand(Vector2(t.global_position.x, t.global_position.z))
		pr = pr.grow(4.2)
		var d_players := maxf(_required_distance(pr), min_distance)
		# Stay mostly zoomed out: ease only partway toward the players.
		target_dist = clampf(lerpf(d_full, d_players, player_focus), min_distance, d_full)
		var t_amt := 1.0 - (target_dist * (1.0 + zoom_bias) - min_distance) / maxf(d_full - min_distance, 0.001)
		var pc := Vector3(pr.get_center().x, 0, pr.get_center().y)
		# Zoomed in, follow the players more closely so they stay in shot.
		var follow := 0.5 + 0.45 * clampf(-zoom_bias / 0.35, 0.0, 1.0)
		target_focus = target_focus.lerp(pc, clampf(t_amt * 1.6, 0.0, follow))
	target_dist *= 1.0 + zoom_bias
	target_dist = maxf(target_dist, min_distance * 0.5)
	# Keep the focus inside the building framing.
	target_focus.x = clampf(target_focus.x, full.position.x + 3.0, full.end.x - 3.0) if full.size.x > 6.0 else full.get_center().x
	target_focus.z = clampf(target_focus.z, full.position.y + 2.0, full.end.y - 2.0) if full.size.y > 4.0 else full.get_center().y
	if not _initialized:
		_focus = target_focus
		_dist = target_dist
		_initialized = true
	else:
		_focus = _focus.lerp(target_focus, clampf(delta * 2.2, 0, 1))
		_dist = lerpf(_dist, target_dist, clampf(delta * 1.8, 0, 1))
		if _focus.distance_squared_to(target_focus) < 1e-6 and absf(_dist - target_dist) < 1e-3:
			_focus = target_focus
			_dist = target_dist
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
	_settled = _shake <= 0.0 and _focus.is_equal_approx(target_focus) and is_equal_approx(_dist, target_dist)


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
