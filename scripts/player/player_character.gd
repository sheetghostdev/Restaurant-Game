class_name PlayerCharacter
extends CharacterBody3D
## A player-controlled restaurant worker.
##
## Movement is tuned to be snappy without being twitchy: full speed in under
## a tenth of a second, a short stop (about 20 cm), sideways momentum bled off
## quickly when you change direction, and one walking speed in every
## direction. Extra speed comes from a short dash on its own button. There is
## deliberately no hold-to-run: with one speed, every approach to a counter
## stops in the same place, which is what makes targeting predictable.
##
## Sliding: pushing diagonally into a counter or wall keeps full speed along
## it, and a blocked step that a few centimetres to either side would clear
## (a door frame, a counter corner) is nudged round instead of stopping dead.
## Players never collide with each other; a soft separation pushes the one
## who is moving, never the one working at a counter.
##
## Implements the Entity interface (net_id, get_state, ...) and the Actor
## interface used by the interaction system (held/hold/take_held/hand).

signal held_changed

const WALK_SPEED := 4.9
## There is no sustained run: kept for older callers.
const SPRINT_SPEED := WALK_SPEED
const ACCEL := 60.0           ## 0 → full speed in about 0.08 s
const BRAKE := 70.0           ## full speed → standstill in 0.07 s (17 cm)
const TURN_DECEL := 95.0      ## sideways speed lost per second when changing direction
const FACE_RATE := 24.0       ## how fast the body turns to the facing (visual)
const FACE_MIN := 0.3         ## stick tilt needed to change which way you face
const DASH_SPEED := 12.0
const DASH_TIME := 0.14       ## → about 1.7 m
const DASH_COOLDOWN := 0.45   ## after a dash ends
const DASH_BUFFER := 0.12     ## a dash pressed this early in the cooldown still happens
const HEAVY_FACTOR := 0.8
const FIXTURE_FACTOR := 0.72
const SEPARATION_RADIUS := 0.62
const CORNER_NUDGE := [0.06, 0.12, 0.18, 0.24]
const NUDGE_SPEED := 3.0

var net_id := 0
var def_id: StringName = &"player"
var world: GameWorld
var player_index := 0
var peer_id := 1
var device := -1
var player_name := "Chef"

# Input state. Local devices fill these each frame; remote players get them
# from the network. Edge flags are consumed by the InteractionSystem (and the
# dash edge by movement).
var input_move := Vector2.ZERO
var in_grab := false
var in_use := false
var in_alt := false
var in_dash := false
## The dash button (it used to be sprint): net.gd sends it under this name.
var in_sprint: bool:
	get:
		return in_dash
	set(v):
		in_dash = v
var grab_pressed := false
var use_pressed := false
var alt_pressed := false
var dash_pressed := false
var grab_released := false
var grab_hold_time := 0.0
## When true, local devices are ignored and input comes from set_input()
## (tests, bots, attract mode).
var input_override := false
## Network seam for client-side prediction: the net_id of the target the
## owner had highlighted when they last pressed a button (0 = none). Clients
## set it locally on every press; the host uses it when it is still in reach.
var press_target_id := 0

## Which way the player means to face: snaps to the stick or keys at once and
## drives targeting. The body turns towards it a little later (rotation.y).
var facing := Vector3(0, 0, 1)
var carried_fixture: Fixture
var action_anim := -1
var _action_timer := 0.0
var _step_dist := 0.0
var _remote_target := Vector3.ZERO
var _remote_yaw := 0.0
var _has_remote := false
var _snaps := NetSnapshots.new()  ## network: positions of a player moved by another machine
var _remote_vel := Vector3.ZERO
var _prev_mag := 0.0
var _dash_t := 0.0
var _dash_cd := 0.0
var _dash_buf := 0.0
var _dash_dir := Vector3.ZERO
var _wall_normal := Vector3.ZERO
var _contact := Vector3.ZERO
var _remote_fast := 0.0
var _fresh := true            ## first local read since joining / changing device

@onready var rig: CharacterRig = $Rig
@onready var hand: ItemSlot = $Hand
@onready var ring: MeshInstance3D = $Ring
@onready var tag: Label3D = $NameTag


func get_kind() -> StringName:
	return &"player"


func _ready() -> void:
	add_to_group(&"actors")
	add_to_group(&"players")
	hand.owner_entity = self
	hand.index = 0
	_build_look()
	CharacterMoves.watch(self)   # hook: V1


func _build_look() -> void:
	rig.build(CharacterLooks.player(player_index, CharacterMoves.cosmetics_of(self)))   # hook: V1
	var col := actor_color()
	ring.mesh = Models.mesh(&"ring")
	ring.material_override = Models.mat_unshaded(Color(col.r, col.g, col.b, 0.85), true)
	tag.text = player_name
	tag.modulate = col
	tag.font = load("res://art/fonts/Rubik-Bold.ttf")


## The classic look for a player slot (cosmetics are added in _build_look).
static func appearance_for(index: int) -> Dictionary:
	return CharacterLooks.player(index)   # hook: V1


# -----------------------------------------------------------------------------
# Actor interface
# -----------------------------------------------------------------------------

func held() -> Item:
	return hand.item


func hold(it: Item) -> void:
	if it == null:
		return
	if hand.item and hand.item != it:
		push_warning("Player already holding something")
		return
	hand.put(it)
	rig.squash(0.6)
	held_changed.emit()


func take_held() -> Item:
	var it := hand.take()
	held_changed.emit()
	return it


func on_item_removed(_it: Item) -> void:
	held_changed.emit()


func slot(i: int) -> ItemSlot:
	return hand if i == 0 else null


func actor_color() -> Color:
	return Pal.player_color(player_index)


func facing_dir() -> Vector3:
	return facing


func is_player() -> bool:
	return true


func play_action(anim: int, duration := 0.3) -> void:
	action_anim = anim
	_action_timer = duration


func is_local() -> bool:
	return device >= 0 and peer_id == Net.my_id()


func display_name() -> String:
	return player_name


func is_dashing() -> bool:
	return _dash_t > 0.0


## Seconds until the next dash is allowed (0 = ready).
func dash_cooldown() -> float:
	return _dash_cd + maxf(_dash_t, 0.0)


## Rebinds this player to another device; whatever is held down on it right
## now is ignored until released.
func set_device(dev: int) -> void:
	device = dev
	_fresh = true


## Standing still or working: other players walk round you, not through you.
func is_anchored() -> bool:
	return in_use or input_move.length() < 0.1


## Leaves the game safely: whatever is in hand is put down (never lost), a
## carried fixture is set down, and the device is free to join again.
func leave_game() -> void:
	if world == null:
		return
	if not Net.is_authority():
		# Online client: the host owns players (F2: Net.release_player).
		Inputs.release(device)
		if Net.has_method("release_player"):
			Net.call("release_player", net_id)
		return
	if carried_fixture:
		world.build.drop_carried(self)
	if held():
		world.interaction.put_down_safely(self)
	Inputs.release(device)
	Events.player_left.emit(self)
	Events.notify("%s left the kitchen" % player_name, &"info")
	world.despawn(self)


# -----------------------------------------------------------------------------
# Update
# -----------------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	if is_local():
		_read_local_input()
		# An online client too slow for the engine's step cap moves its own
		# player in real time, like the host's guests and food (GameClock).
		_move(delta if Net.is_authority() else delta * GameClock.catchup())
		if not Net.is_authority():
			Net.send_player_state(self)
	elif _has_remote:
		# Remote player: played back from a small interpolation buffer, so
		# uneven packets still give even movement.
		var before := global_position
		var s := _snaps.sample()
		if s.is_empty():
			global_position = global_position.lerp(_remote_target, clampf(delta * 14.0, 0, 1))
			rotation.y = lerp_angle(rotation.y, _remote_yaw, clampf(delta * 14.0, 0, 1))
			_remote_vel = (_remote_target - global_position) * 10.0
		else:
			global_position = s[0]
			rotation.y = float(s[1])
			_remote_vel = s[2]
		facing = Vector3(sin(rotation.y), 0, cos(rotation.y))
		_remote_dash_fx(before, delta)
	position.y = 0.0
	_update_anim(delta)


func _read_local_input() -> void:
	if input_override:
		return
	if world and world.input_blocked(self):
		set_input(Vector2.ZERO, false, false, false, false)
		return
	var s := Inputs.read(device)
	if _fresh:
		# The press that made us join (or took over player one) is not also
		# a GRAB: buttons already down count only once let go.
		_fresh = false
		in_grab = s["grab"]
		in_use = s["use"]
		in_alt = s["alt"]
		in_dash = s["dash"]
	set_input(s["move"], s["grab"], s["use"], s["alt"], s["dash"])


## Applies an input snapshot and computes press/release edges. The fifth
## button is the dash (it was sprint before 1.0; same position, so old
## callers keep working).
func set_input(move: Vector2, grab: bool, use: bool, alt: bool, dash: bool) -> void:
	input_move = move.limit_length(1.0)
	if grab and not in_grab:
		grab_pressed = true
	if not grab and in_grab:
		grab_released = true
	if use and not in_use:
		use_pressed = true
	if alt and not in_alt:
		alt_pressed = true
	if dash and not in_dash:
		dash_pressed = true
	in_grab = grab
	in_use = use
	in_alt = alt
	in_dash = dash


func _speed_factor() -> float:
	if carried_fixture:
		return FIXTURE_FACTOR
	if held() and held().is_heavy():
		return HEAVY_FACTOR
	return 1.0


## The player_speed stat (upgrades, today's story); 1.0 without a world.
func _speed_stat() -> float:
	return world.stats.mul(&"player_speed") if world != null and world.stats != null else 1.0


func _move(delta: float) -> void:
	var mv := input_move
	var mag := mv.length()
	_update_facing(mv, mag)
	var stat := _speed_stat()
	var speed := WALK_SPEED * _speed_factor() * stat
	var _pt := PerfProbe.t0()
	var slippery := world != null and world.disasters != null and world.disasters.is_slippery(global_position)
	PerfProbe.add(&"player.slippery", _pt)
	var horiz := Vector3(velocity.x, 0, velocity.z)
	_contact = Vector3.ZERO
	# --- Dash: on its own button, short, with a brief cooldown ---
	_dash_cd = maxf(_dash_cd - delta, 0.0)
	_dash_buf = maxf(_dash_buf - delta, 0.0)
	if dash_pressed:
		dash_pressed = false
		_dash_buf = DASH_BUFFER
	if _dash_buf > 0.0 and _dash_t <= 0.0 and _dash_cd <= 0.0 and carried_fixture == null:
		_dash_buf = 0.0
		_start_dash(mv, mag)
	if _dash_t > 0.0:
		_dash_t -= delta
		horiz = _dash_dir * DASH_SPEED * stat * (0.75 if _speed_factor() < 1.0 else 1.0)
		if _dash_t <= 0.0:
			# Leave the dash at walking pace, so it never overshoots a counter.
			horiz = _dash_dir * speed * (1.0 if mag > 0.3 else 0.35)
			_dash_cd = DASH_COOLDOWN
	else:
		horiz = _steer(horiz, mv, mag, speed, delta, slippery)
	_pt = PerfProbe.t0()
	velocity = horiz + _separation() + _contact
	PerfProbe.add(&"player.separation", _pt)
	var start := global_position
	var pd := get_physics_process_delta_time()
	if pd > 0.0 and delta > pd * 1.0001:
		velocity *= delta / pd   # a catch-up step (GameClock): the same move, longer
	_pt = PerfProbe.t0()
	move_and_slide()
	PerfProbe.add(&"player.move_and_slide", _pt)
	_record_wall()
	if mag > 0.5 or _dash_t > 0.0:
		_pt = PerfProbe.t0()
		_corner_assist(start, horiz, delta)
		PerfProbe.add(&"player.corner_assist", _pt)
	# Keep our own intent as momentum (not what the wall left of it), so
	# sliding off a corner carries on at full speed.
	velocity = horiz
	# Footsteps
	var moved := Vector2(global_position.x - start.x, global_position.z - start.z).length()
	_step_dist += moved
	if _step_dist > 0.6:
		_step_dist = 0.0
		Audio.play_at(&"footstep_%d" % randi_range(1, 3), global_position, -14.0, randf_range(0.9, 1.1))


## Facing follows the stick/keys immediately (it decides what you target).
## Letting go of a stick makes it spring back through the centre: that dip is
## ignored, so releasing never turns you away from the counter you face.
func _update_facing(mv: Vector2, mag: float) -> void:
	var releasing := mag < _prev_mag * 0.75 and mag < 0.85
	if mag >= FACE_MIN and not releasing:
		facing = Vector3(mv.x, 0, mv.y).normalized()
	_prev_mag = mag
	var want := atan2(facing.x, facing.z)
	rotation.y = lerp_angle(rotation.y, want, clampf(FACE_RATE * get_physics_process_delta_time(), 0.0, 1.0))


func _steer(horiz: Vector3, mv: Vector2, mag: float, speed: float, delta: float, slippery: bool) -> Vector3:
	var accel := ACCEL
	var brake := BRAKE
	var turn := TURN_DECEL
	_contact = Vector3.ZERO
	if slippery:
		accel *= 0.22
		brake *= 0.08
		turn *= 0.1
	if mag < 0.01:
		return horiz.move_toward(Vector3.ZERO, brake * delta)
	var dir := Vector3(mv.x, 0, mv.y) / mag
	var target_speed := speed * mag
	# Pushing diagonally into a wall or counter: glide along it at full pace
	# instead of crawling at the sideways share of the stick. A light push
	# into the wall keeps the contact (and so the glide) from frame to frame.
	if _wall_normal != Vector3.ZERO and dir.dot(_wall_normal) < -0.05:
		var tangent := dir - _wall_normal * dir.dot(_wall_normal)
		var share := tangent.length()
		if share >= 0.2:
			target_speed *= clampf(0.3 + (share - 0.2) / 0.3 * 0.7, 0.3, 1.0)
			dir = tangent / share
			_contact = -_wall_normal * 0.4
	var along := horiz.dot(dir)
	var side := horiz - dir * along
	side = side.move_toward(Vector3.ZERO, turn * delta)
	if along > target_speed:
		along = move_toward(along, target_speed, brake * delta)
	else:
		along = move_toward(along, target_speed, (accel if along >= 0.0 else brake + accel) * delta)
	return dir * along + side


func _start_dash(mv: Vector2, mag: float) -> void:
	_dash_dir = Vector3(mv.x, 0, mv.y) / mag if mag > 0.2 else facing
	_dash_dir.y = 0.0
	_dash_dir = _dash_dir.normalized()
	facing = _dash_dir
	_dash_t = DASH_TIME
	rig.squash(0.5)
	Audio.play_at(&"dash", global_position, -6.0, randf_range(1.05, 1.2), true)  # hook: W1
	Inputs.rumble(device, 0.35, 0.0, 0.08)
	if world and world.fx:
		world.fx.dust(global_position, true)


func _record_wall() -> void:
	_wall_normal = Vector3.ZERO
	var best := 0.0
	var dir := Vector3(input_move.x, 0, input_move.y)
	for i in get_slide_collision_count():
		var n := get_slide_collision(i).get_normal()
		n.y = 0.0
		if n.length() < 0.5:
			continue
		n = n.normalized()
		var d := -n.dot(dir)
		if d > best:
			best = d
			_wall_normal = n


## A step mostly blocked (door frame, counter corner) that a small sideways
## shift would clear gets that shift, a little per frame.
func _corner_assist(start: Vector3, wanted: Vector3, delta: float) -> void:
	var want_len := wanted.length() * delta
	if want_len < 0.01:
		return
	var dir := wanted / wanted.length()
	var moved := (global_position - start).dot(dir)
	if moved > want_len * 0.5:
		return
	var side := Vector3(-dir.z, 0, dir.x)
	var probe := dir * maxf(want_len, 0.06)
	# A sideways sweep that is blocked stays blocked for every longer shift
	# the same way (the longer sweep passes through the same contact), so
	# that side is not tested again: the same answer for fewer physics
	# queries (Q1).
	var blocked_l := false
	var blocked_r := false
	for k in CORNER_NUDGE:
		for s in [1.0, -1.0]:
			if (blocked_l if s > 0.0 else blocked_r):
				continue
			var off: Vector3 = side * s * k
			if test_move(global_transform, off):
				if s > 0.0:
					blocked_l = true
				else:
					blocked_r = true
				continue
			var from := global_transform.translated(off)
			if test_move(from, probe):
				continue
			move_and_collide(off.normalized() * minf(k, NUDGE_SPEED * delta) + dir * minf(want_len, 0.04))
			return


## Everyone in the "actors" group, looked up once per physics step for all
## players instead of once per player (Q1).
static var _actors: Array = []
static var _actors_step := -1


func _actors_now() -> Array:
	var f := Engine.get_physics_frames()
	if f != _actors_step:
		_actors_step = f
		_actors = get_tree().get_nodes_in_group(&"actors")
	return _actors


func _separation() -> Vector3:
	var push := Vector3.ZERO
	var anchored := is_anchored()
	for a in _actors_now():
		if not is_instance_valid(a):
			continue
		if a == self:
			continue
		var n := a as Node3D
		var d := global_position - n.global_position
		d.y = 0
		var dist := d.length()
		if dist < SEPARATION_RADIUS and dist > 0.001:
			var strength := 7.0 if a is PlayerCharacter else 4.0
			# Whoever is moving gives way; someone working at a counter is
			# never shoved off it.
			var other_anchored: bool = a is PlayerCharacter and (a as PlayerCharacter).is_anchored()
			if anchored and not other_anchored:
				strength *= 0.12
			elif other_anchored and not anchored:
				strength *= 1.5
			push += d / dist * (SEPARATION_RADIUS - dist) * strength
	return push


## Players seen over the network dash too: same puff and whoosh on every screen.
func _remote_dash_fx(before: Vector3, delta: float) -> void:
	_remote_fast = maxf(_remote_fast - delta, 0.0)
	if delta <= 0.0:
		return
	var v := Vector2(global_position.x - before.x, global_position.z - before.z).length() / delta
	if v > WALK_SPEED * 1.45 and _remote_fast <= 0.0:
		_remote_fast = DASH_COOLDOWN
		Audio.play_at(&"dash", global_position, -8.0, 1.1, true)  # hook: W1
		if world and world.fx:
			world.fx.dust(global_position, true)


func _update_anim(delta: float) -> void:
	var hv := Vector3(velocity.x, 0, velocity.z)
	if not is_local() and _has_remote:
		hv = Vector3(_remote_vel.x, 0, _remote_vel.z)
	rig.speed = clampf(hv.length() / WALK_SPEED, 0.0, 1.4)
	rig.carrying = held() != null or carried_fixture != null
	rig.heavy = carried_fixture != null or (held() != null and held().is_heavy())
	rig.held_kind = CharacterMoves.held_kind(held(), carried_fixture)   # hook: V1
	rig.dashing = _dash_t > 0.0 or _remote_fast > DASH_COOLDOWN - 0.15   # hook: V1
	if _action_timer > 0.0:
		_action_timer -= delta
		rig.anim = action_anim
	else:
		rig.anim = CharacterRig.Anim.WALK if rig.speed > 0.05 else CharacterRig.Anim.IDLE
	if carried_fixture:
		carried_fixture.position = Vector3(0, 0.55 + sin(Time.get_ticks_msec() * 0.006) * 0.02, 0.62)


# -----------------------------------------------------------------------------
# Network / persistence
# -----------------------------------------------------------------------------

func apply_remote_motion(pos: Vector3, yaw: float) -> void:
	_remote_target = pos
	_remote_yaw = yaw
	if not _has_remote:
		global_position = pos
		rotation.y = yaw
	_has_remote = true


## Network: a position of this player from another machine, stamped with
## that machine's clock (milliseconds). Played back by `_snaps`.
func push_net_motion(t_ms: int, pos: Vector3, yaw: float, anim := -1) -> void:
	if is_local():
		return
	_remote_target = pos
	_remote_yaw = yaw
	if not _has_remote:
		global_position = pos
		rotation.y = yaw
	_has_remote = true
	_snaps.interval = 1.0 / (30.0 if Net.is_authority() else Replicator.MOTION_HZ)
	_snaps.push(t_ms, pos, yaw)
	if anim >= 0:
		play_action(anim, 0.15)


## The newest position known for this player (the host judges presses from
## it, not from the slightly older one being shown).
func net_position() -> Vector3:
	return _remote_target if _has_remote and not is_local() else global_position


func get_motion() -> Array:
	return [snappedf(global_position.x, 0.01), snappedf(global_position.z, 0.01), snappedf(rotation.y, 0.01), action_anim if _action_timer > 0.0 else -1]


func apply_motion(m: Array) -> void:
	if is_local():
		return
	apply_remote_motion(Vector3(m[0], 0, m[1]), m[2])
	if m.size() > 3 and int(m[3]) >= 0:
		play_action(int(m[3]), 0.15)


func get_state() -> Dictionary:
	var d := {"i": player_index, "peer": peer_id, "n": player_name}
	# The input device only matters on the machine that owns the player.
	if peer_id == Net.my_id():
		d["dev"] = device
	d["cos"] = CharacterMoves.cosmetics_of(self)   # hook: V1
	return d


func set_state(d: Dictionary) -> void:
	player_index = d.get("i", player_index)
	peer_id = d.get("peer", peer_id)
	player_name = d.get("n", player_name)
	CharacterMoves.read_state(self, d)   # hook: V1
	if peer_id == Net.my_id():
		if d.has("dev"):
			device = d["dev"]
		elif device < 0:
			# Online: our first player uses this machine's device; extra
			# couch players get the device that asked to join.
			device = Net.device_for_new_player(net_id)
	else:
		device = -1
	if is_node_ready():
		_build_look()


func get_location() -> Dictionary:
	return {"pos": [global_position.x, 0.0, global_position.z], "yaw": rotation.y}


func set_location(d: Dictionary) -> void:
	if d.has("pos"):
		var p: Array = d["pos"]
		global_position = Vector3(p[0], 0, p[2])
	rotation.y = d.get("yaw", 0.0)
	facing = Vector3(sin(rotation.y), 0, cos(rotation.y))


func mark_dirty() -> void:
	if world and world.replicator:
		world.replicator.mark_dirty(self)


func server_tick(_delta: float) -> void:
	pass
