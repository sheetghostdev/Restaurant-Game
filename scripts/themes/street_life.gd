class_name StreetLife
extends Node3D
## Main Street's surroundings: people strolling along both pavements, and the
## street's own problems made visible: cars backing up in a traffic jam, and
## the street lights and the power pole flickering before a power dip.
## Purely local presentation (every peer runs its own); the hazards
## themselves are PlaceHazards.

const WALKERS := 6

var world: GameWorld
var _walkers: Array = []        ## [rig, speed, lane z, x0, x1]
var _jam: Array[Node3D] = []
var _jam_state := 0             ## 0 none, 1 rolling in, 2 stuck, 3 driving off
var _jam_t := 0.0
var _honk_t := 0.0
var _flicker := false
var _spark_t := 0.0
var _hazard: StringName = &""
var _hazard_phase := 0
var _pole := Vector3(26.4, 0, 9.6)
var _rng := RandomNumberGenerator.new()
var _lane := 13.6
var _x0 := -14.0
var _x1 := 38.0


func _ready() -> void:
	_rng.seed = 4242
	world.lighting.place = "street"
	var lot := world.grid.lot
	# The pavements run on into the town (Surroundings): so do the walkers.
	_x0 = lot.position.x - 22.0
	_x1 = lot.end.x + 22.0
	for p in world.layout_data().get("props", []):
		if String(p.get("m", "")) == "utility_pole":
			_pole = Vector3(float(p["p"][0]), 0, float(p["p"][1]))
	for g in world.layout_data().get("ground", []):
		if String(g["type"]) == "road" and int(g["rect"][2]) > int(g["rect"][3]):
			_lane = float(g["rect"][1]) + float(g["rect"][3]) * 0.5 - 0.9
	_spawn_walkers()


# -----------------------------------------------------------------------------
# People out for a walk
# -----------------------------------------------------------------------------

func _spawn_walkers() -> void:
	var lanes := [10.25, 10.25, 10.25, 16.0, 16.0, 16.0]
	for i in WALKERS:
		var rig := CharacterRig.new()
		add_child(rig)
		var app := CharacterRig.random_appearance(_rng)
		if _rng.randf() < 0.4:
			app["accessory"] = [&"backpack", &"notebook", &"camera"][_rng.randi_range(0, 2)]
		rig.build(app)
		rig.anim = CharacterRig.Anim.WALK
		var dir := 1.0 if i % 2 == 0 else -1.0
		var z: float = lanes[i] + _rng.randf_range(-0.2, 0.2)
		rig.position = Vector3(_rng.randf_range(_x0, _x1), 0.0, z)
		rig.rotation.y = PI * 0.5 if dir > 0.0 else -PI * 0.5
		rig.speed = 0.45
		_walkers.push_back([rig, dir * _rng.randf_range(0.9, 1.3), z])


func _walk(delta: float) -> void:
	for w in _walkers:
		var rig: Node3D = w[0]
		var v: float = w[1]
		rig.position.x += v * delta
		# Off one end, back on at the other (a different person, as far as
		# anyone can tell from up here).
		if v > 0.0 and rig.position.x > _x1 + 1.0:
			rig.position.x = _x0 - 1.0
		elif v < 0.0 and rig.position.x < _x0 - 1.0:
			rig.position.x = _x1 + 1.0
		# Keep clear of the restaurant's queue at the door.
		var queue := world.grid.street_point("queue", Vector2i(5, 9))
		rig.position.z = float(w[2]) + (0.45 if absf(rig.position.x - queue.x - 3.0) < 4.0 and float(w[2]) < 12.0 else 0.0)


# -----------------------------------------------------------------------------
# Hazards
# -----------------------------------------------------------------------------

## PlaceHazards tells every peer what is happening.
func on_hazard(h: StringName, phase: int, _left: float, strength: float) -> void:
	_hazard = h
	_hazard_phase = phase
	if h == &"traffic_jam" and phase != PlaceHazards.Phase.NONE:
		if _jam.is_empty():
			_start_jam(strength)
	elif not _jam.is_empty() and _jam_state != 3:
		_jam_state = 3
		_jam_t = 0.0
		Audio.play_at(&"truck_horn", Vector3(10, 0, _lane), -6.0, 1.3)
	_flicker = h == &"power_dip" and phase == PlaceHazards.Phase.WARNING


## A queue of cars rolls in along the near lane and stops nose to tail.
func _start_jam(strength: float) -> void:
	var n := 4 + int(round(5.0 * maxf(strength, 0.2)))
	var cols := [Color("c96f5a"), Color("4f6d8f"), Color("e3b23c"), Color("6a9a9a"), Color("8c5a7a"), Color("e8e2d6")]
	for i in n:
		var car := Node3D.new()
		var mi := MeshInstance3D.new()
		mi.mesh = _car_mesh(cols[(i * 5 + 2) % cols.size()])
		car.add_child(mi)
		car.rotation.y = -PI * 0.5   # heading west, nose to tail
		car.set_meta(&"stop", _x0 + 4.0 + i * 4.4)
		car.position = Vector3(_x1 + 6.0 + i * 4.4, -0.02, _lane)
		add_child(car)
		_jam.push_back(car)
	_jam_state = 1
	_jam_t = 0.0
	_honk_t = 1.5


func _car_mesh(col: Color) -> ArrayMesh:
	var b := MeshBuilder.new()
	b.block(Vector3(0, 0.25, 0), Vector3(1.6, 0.55, 3.2), col, 0.15)
	b.block(Vector3(0, 0.78, -0.15), Vector3(1.4, 0.48, 1.7), col.lightened(0.06), 0.14)
	b.box(Vector3(0, 1.02, -0.15), Vector3(1.42, 0.28, 1.5), Pal.WINDOW_GLASS.darkened(0.3), 0.08)
	b.box(Vector3(0, 0.45, -1.62), Vector3(1.3, 0.14, 0.04), Color("ff5a3c"))   # brake lights
	for x in [-0.72, 0.72]:
		for z in [-1.05, 1.05]:
			b.push_at(Vector3(x, 0.3, z), 0.0, Vector3.ONE, 0.0, PI / 2.0)
			b.cyl(Vector3(0, -0.1, 0), 0.3, 0.2, Pal.RUBBER, 8, 0.04)
			b.pop()
	return b.commit(Models.mat_main())


func _update_jam(delta: float) -> void:
	if _jam.is_empty():
		return
	_jam_t += delta
	match _jam_state:
		1, 2:
			var all_stopped := true
			for car in _jam:
				var target: float = car.get_meta(&"stop")
				car.position.x = move_toward(car.position.x, target, delta * 9.0)
				if absf(car.position.x - target) > 0.01:
					all_stopped = false
			if all_stopped:
				_jam_state = 2
			_honk_t -= delta
			if _honk_t <= 0.0:
				_honk_t = _rng.randf_range(1.6, 3.5)
				var c: Node3D = _jam[_rng.randi_range(0, _jam.size() - 1)]
				Audio.play_at(&"truck_horn", c.global_position, -10.0, _rng.randf_range(1.5, 2.0))
		3:
			for car in _jam:
				car.position.x -= delta * minf(2.0 + _jam_t * 4.0, 10.0)
			if _jam_t > 12.0:
				for car in _jam:
					car.queue_free()
				_jam.clear()
				_jam_state = 0


func _update_flicker(delta: float) -> void:
	if not _flicker:
		return
	for l in get_tree().get_nodes_in_group(&"street_lights"):
		(l as OmniLight3D).light_energy = 1.4 if _rng.randf() < 0.5 else 0.0
	_spark_t -= delta
	if _spark_t <= 0.0 and world.fx:
		_spark_t = _rng.randf_range(0.3, 0.7)
		world.fx.sparks(_pole + Vector3(0, 4.3, 0.2), true)


func _process(delta: float) -> void:
	if world == null:
		return
	_walk(delta)
	_update_jam(delta)
	_update_flicker(delta)


## The HUD's line under the clock: a countdown while a hazard is coming.
func status_line() -> String:
	return world.disasters.hazards.status_text() if world.disasters and world.disasters.hazards else ""
