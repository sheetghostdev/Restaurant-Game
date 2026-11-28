class_name FireFX
extends Node3D
## A kitchen fire you can't miss: tall tongues of flame, embers spitting up,
## a column of smoke rising well above the room and a flickering orange light
## on everything around it. Created by Flammable; `intensity` (0..1) drives
## it. Marks itself for the off-screen arrows (group "fires").
##
## With "reduce flashing" on, the light and the flames move slowly and gently.

var intensity := 0.0
var _flames: Array[MeshInstance3D] = []
var _flame_mats: Array[ShaderMaterial] = []
var _embers: CPUParticles3D
var _smoke: CPUParticles3D
var _light: OmniLight3D
var _glow: MeshInstance3D
var _glow_mat: ShaderMaterial
var _t := 0.0
var _calm := false

static var _flame_shader: Shader
static var _ember_mesh: QuadMesh
static var _smoke_mesh: QuadMesh


func _ready() -> void:
	add_to_group(&"fires")
	_calm = Settings.reduce_flashing()
	var n := WorldLook.particles()
	if _flame_shader == null:
		_flame_shader = load("res://shaders/flame.gdshader")
	# Three tongues: a big one in the middle and two smaller beside it.
	var spots := [[Vector3(0, -0.05, 0.05), Vector2(1.9, 3.3), 0.0], [Vector3(0.36, -0.05, 0.18), Vector2(1.25, 2.2), 3.7], [Vector3(-0.34, -0.05, -0.05), Vector2(1.3, 2.4), 7.1]]
	for s in spots:
		var q := QuadMesh.new()
		var sz: Vector2 = s[1]
		q.size = sz
		q.center_offset = Vector3(0, sz.y * 0.5, 0)
		var m := ShaderMaterial.new()
		m.shader = _flame_shader
		m.set_shader_parameter(&"seed", s[2])
		m.set_shader_parameter(&"flicker_speed", 0.35 if _calm else 1.0)
		var mi := MeshInstance3D.new()
		mi.mesh = q
		mi.material_override = m
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.position = s[0]
		mi.extra_cull_margin = 2.0
		add_child(mi)
		_flames.push_back(mi)
		_flame_mats.push_back(m)
	if _ember_mesh == null:
		var em := StandardMaterial3D.new()
		em.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		em.vertex_color_use_as_albedo = true
		em.albedo_color = Color(3.5, 1.6, 0.5)
		em.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		em.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
		em.albedo_texture = UIArt.soft_dot(32)
		_ember_mesh = QuadMesh.new()
		_ember_mesh.size = Vector2(0.07, 0.07)
		_ember_mesh.material = em
		var sm := StandardMaterial3D.new()
		sm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		sm.vertex_color_use_as_albedo = true
		sm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		sm.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
		sm.albedo_texture = UIArt.soft_dot(64)
		sm.disable_receive_shadows = true
		_smoke_mesh = QuadMesh.new()
		_smoke_mesh.size = Vector2(1.25, 1.25)
		_smoke_mesh.material = sm
	_embers = CPUParticles3D.new()
	_embers.mesh = _ember_mesh
	_embers.amount = maxi(6, int(round(22 * n)))
	_embers.lifetime = 1.3
	_embers.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	_embers.emission_box_extents = Vector3(0.35, 0.1, 0.3)
	_embers.position = Vector3(0, 0.3, 0)
	_embers.direction = Vector3.UP
	_embers.spread = 25.0
	_embers.initial_velocity_min = 1.2
	_embers.initial_velocity_max = 2.6
	_embers.gravity = Vector3(0.1, 0.6, 0)
	_embers.damping_min = 0.5
	_embers.damping_max = 1.2
	_embers.scale_amount_min = 0.5
	_embers.scale_amount_max = 1.2
	var eg := Gradient.new()
	eg.set_color(0, Color(1, 0.9, 0.6, 1))
	eg.set_color(1, Color(1, 0.3, 0.1, 0))
	_embers.color_ramp = eg
	add_child(_embers)
	# The smoke column: big soft puffs that grow as they climb and drift.
	_smoke = CPUParticles3D.new()
	_smoke.mesh = _smoke_mesh
	_smoke.amount = maxi(12, int(round(40 * n)))
	_smoke.lifetime = 4.5
	_smoke.position = Vector3(0, 1.7, -0.1)
	_smoke.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	_smoke.emission_sphere_radius = 0.25
	_smoke.direction = Vector3.UP
	_smoke.spread = 12.0
	_smoke.initial_velocity_min = 0.9
	_smoke.initial_velocity_max = 1.4
	_smoke.gravity = Vector3(0.12, 0.15, 0.05)
	_smoke.damping_min = 0.05
	_smoke.damping_max = 0.15
	_smoke.scale_amount_min = 0.8
	_smoke.scale_amount_max = 1.3
	var curve := Curve.new()
	curve.max_value = 4.0
	curve.add_point(Vector2(0, 0.5))
	curve.add_point(Vector2(0.5, 2.0))
	curve.add_point(Vector2(1, 3.4))
	_smoke.scale_amount_curve = curve
	var sg := Gradient.new()
	sg.set_color(0, Color(0.12, 0.1, 0.09, 0.0))
	sg.add_point(0.12, Color(0.13, 0.11, 0.1, 0.72))
	sg.add_point(0.55, Color(0.25, 0.24, 0.23, 0.5))
	sg.set_color(sg.get_point_count() - 1, Color(0.42, 0.41, 0.4, 0.0))
	_smoke.color_ramp = sg
	add_child(_smoke)
	# A hot glow on the floor around the fire.
	var gq := QuadMesh.new()
	gq.size = Vector2(5.0, 5.0)
	gq.orientation = PlaneMesh.FACE_Y
	_glow_mat = ShaderMaterial.new()
	_glow_mat.shader = load("res://shaders/light_pool.gdshader")
	_glow_mat.set_shader_parameter(&"color", Color("ff7a2a"))
	_glow_mat.set_shader_parameter(&"shape", 1)
	_glow = MeshInstance3D.new()
	_glow.mesh = gq
	_glow.material_override = _glow_mat
	_glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_glow.position = Vector3(0, -0.83, 0.45)
	add_child(_glow)
	_light = OmniLight3D.new()
	_light.light_color = Color("ff8a3a")
	_light.omni_range = 6.5
	_light.omni_attenuation = 1.4
	_light.position = Vector3(0, 0.9, 0.35)
	_light.light_energy = 0.0
	add_child(_light)


func _process(delta: float) -> void:
	_t += delta
	var on := intensity > 0.01
	_embers.emitting = on
	_smoke.emitting = on
	var size := 0.55 + intensity * 0.6
	for i in _flames.size():
		var mi := _flames[i]
		mi.visible = on
		if on:
			var breathe := 1.0 + (0.04 if _calm else 0.09) * sin(_t * (2.3 + i * 0.7) + i)
			mi.scale = Vector3(size, size * breathe, size)
			_flame_mats[i].set_shader_parameter(&"intensity", intensity)
	if on:
		# Firelight: a lively flicker, or a slow gentle swell for players who
		# asked for less flashing.
		var f: float
		if _calm:
			f = 1.0 + 0.08 * sin(_t * 1.3)
		else:
			f = 1.0 + 0.22 * sin(_t * 23.0) + 0.16 * sin(_t * 9.0 + 1.3) + 0.1 * sin(_t * 41.0)
		_light.light_energy = 4.5 * intensity * f
		_light.omni_range = 4.5 + 3.0 * intensity
		_glow_mat.set_shader_parameter(&"level", 0.55 * intensity * f)
	else:
		_light.light_energy = move_toward(_light.light_energy, 0.0, delta * 4.0)
		_glow_mat.set_shader_parameter(&"level", 0.0)


func is_finished() -> bool:
	return intensity <= 0.01 and _light.light_energy <= 0.01
