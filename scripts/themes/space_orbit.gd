class_name SpaceOrbit
extends Node3D
## The Orbital Galley's surroundings: space lighting, a starfield and a
## planet turning far below. Supplies come from hydroponic planters and the
## food printer, which are ordinary fixtures.

var world: GameWorld
var _planet: Node3D
var _clouds: Node3D
## Traffic around the station: shuttles crossing below and beyond it.
var _ships: Array = []          ## [node, velocity, x0, x1]
## Hazards (PlaceHazards): amber beacons before a gravity hiccup, the flare
## glowing up over the planet's rim.
var _hz: StringName = &""
var _hz_phase := 0
var _beacons: Array[Node3D] = []
var _beacon_lights: Array[OmniLight3D] = []
var _flare: MeshInstance3D
var _flare_k := 0.0
var _t := 0.0


func _ready() -> void:
	world.lighting.space = true
	world.lighting.place = "space"
	world.lighting.set_hour(world.day.hour if world.day else 8.0, true)
	var c := Vector2(world.grid.lot.get_center())
	add_starfield(self, c)
	_planet = add_planet(self, c)
	_add_ships(c)


## Also used by the title screen's preview.
static func add_starfield(parent: Node3D, c: Vector2) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 2024
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	var quad := BoxMesh.new()
	quad.size = Vector3(0.1, 0.1, 0.1)
	mm.mesh = quad
	mm.instance_count = 700
	for i in mm.instance_count:
		var p := Vector3(c.x + rng.randf_range(-110, 110), rng.randf_range(-70, -14), c.y + rng.randf_range(-90, 110))
		var s := rng.randf_range(0.6, 1.4) if rng.randf() < 0.92 else rng.randf_range(2.0, 2.8)
		mm.set_instance_transform(i, Transform3D(Basis().scaled(Vector3.ONE * s), p))
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	mi.material_override = Models.mat_unshaded(Color("e8ecff"))
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)


static func add_planet(parent: Node3D, c: Vector2) -> Node3D:
	var planet := Node3D.new()
	# Far below and behind the station, so its curve fills the top corner.
	planet.position = Vector3(c.x + 30.0, -78.0, c.y - 48.0)
	planet.scale = Vector3.ONE * 0.7
	parent.add_child(planet)
	var b := MeshBuilder.new()
	b.sphere(Vector3.ZERO, Vector3(48, 48, 48), Color("2d6fb3"), 4, Color(0, 0, 0, 0), 0.0, 1)
	var rng := RandomNumberGenerator.new()
	rng.seed = 9
	for k in 9:
		var dir := Vector3(rng.randf_range(-1, 1), rng.randf_range(0.2, 1), rng.randf_range(-1, 1)).normalized()
		b.sphere(dir * 44.0, Vector3(14, 6, 11) * rng.randf_range(0.6, 1.2), Color("5f9a4c").lerp(Color("c9b27a"), rng.randf() * 0.5), 1, Color(0, 0, 0, 0), 0.15, k)
	var mi := MeshInstance3D.new()
	mi.mesh = b.commit(Models.mat_main())
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	planet.add_child(mi)
	# Atmosphere glow.
	var atm := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 50.5
	sm.height = 101.0
	atm.mesh = sm
	var am := StandardMaterial3D.new()
	am.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	am.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	am.albedo_color = Color(0.55, 0.8, 1.0, 0.18)
	am.cull_mode = BaseMaterial3D.CULL_FRONT
	atm.material_override = am
	atm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	planet.add_child(atm)
	return planet


## Two shuttles on long loops, far enough below the deck never to cross it.
func _add_ships(c: Vector2) -> void:
	var lot := world.grid.lot
	for k in 3:
		var ship := Models.instance(&"cargo_shuttle" if k != 1 else &"shuttle")
		var y := -6.0 - k * 3.5
		var z := float(lot.position.y) - 4.0 + k * 9.0
		var dir := 1.0 if k % 2 == 0 else -1.0
		ship.position = Vector3(c.x + (k - 1) * 18.0, y, z)
		ship.rotation.y = PI * 0.5 if dir > 0.0 else -PI * 0.5
		ship.scale = Vector3.ONE * (1.4 if k != 1 else 0.9)
		add_child(ship)
		_ships.push_back([ship, dir * (3.0 + k * 1.2), float(lot.position.x) - 30.0, float(lot.end.x) + 30.0])


func _process(delta: float) -> void:
	_t += delta
	if _planet:
		_planet.rotation.y += delta * 0.025
	for e in _ships:
		var n: Node3D = e[0]
		n.position.x += float(e[1]) * delta
		n.position.y += sin(_t * 0.7 + n.position.z) * 0.004
		if n.position.x > float(e[3]):
			n.position.x = float(e[2])
		elif n.position.x < float(e[2]):
			n.position.x = float(e[3])
	_animate_hazards(delta)


## The HUD's line under the clock: a countdown while a hazard is coming.
func status_line() -> String:
	return world.disasters.hazards.status_text() if world.disasters and world.disasters.hazards else ""


# -----------------------------------------------------------------------------
# Hazards
# -----------------------------------------------------------------------------

func on_hazard(h: StringName, phase: int, _left: float, _strength: float) -> void:
	_hz = h
	_hz_phase = phase
	var gravity := h == &"gravity_hiccup" and phase != PlaceHazards.Phase.NONE
	if gravity and _beacons.is_empty():
		_add_beacons()
	elif not gravity and not _beacons.is_empty():
		for b in _beacons:
			b.queue_free()
		_beacons.clear()
		_beacon_lights.clear()
	if h == &"solar_flare" and phase != PlaceHazards.Phase.NONE and _flare == null:
		_flare = MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 9.0
		sm.height = 18.0
		_flare.mesh = sm
		_flare.material_override = Models.mat_emissive(Color("ffb347"), 3.0)
		_flare.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var c := Vector2(world.grid.lot.get_center())
		_flare.position = Vector3(c.x - 40.0, -40.0, c.y - 50.0)
		add_child(_flare)


## Amber beacons in every room's back corners, flashing while gravity is out.
func _add_beacons() -> void:
	for r in world.grid.rooms:
		var rect: Rect2i = r["rect"]
		if rect.size.x < 3:
			continue
		for x in [rect.position.x + 0.5, rect.end.x - 0.5]:
			var n := Models.instance(&"warning_beacon")
			n.position = Vector3(x, 2.35, rect.position.y + 0.25)
			add_child(n)
			_beacons.push_back(n)
			var l := OmniLight3D.new()
			l.light_color = Color("ffa53a")
			l.omni_range = 3.5
			l.position = n.position + Vector3(0, 0.2, 0.4)
			add_child(l)
			_beacons.push_back(l)
			_beacon_lights.push_back(l)


func _animate_hazards(delta: float) -> void:
	var pulse := 0.5 + 0.5 * sin(_t * 9.0)
	for l in _beacon_lights:
		l.light_energy = 2.2 * pulse
	if _flare:
		var want := 0.0
		if _hz == &"solar_flare":
			want = 0.45 if _hz_phase == PlaceHazards.Phase.WARNING else (1.0 if _hz_phase == PlaceHazards.Phase.ACTIVE else 0.0)
		_flare_k = move_toward(_flare_k, want, delta * 0.4)
		world.lighting.set_flare(_flare_k)   # its glare floods the station (V2)
		_flare.scale = Vector3.ONE * maxf(_flare_k * (1.0 + 0.06 * sin(_t * 3.0)), 0.001)
		if _flare_k <= 0.0 and want <= 0.0:
			_flare.queue_free()
			_flare = null
			world.lighting.set_flare(0.0)
