class_name MachineRegistry
extends Node
## Every placed machine part in the restaurant, ticked here on the host in a
## fixed order (by net id), so nothing scans every fixture each frame. Also
## keeps `epoch`, which goes up whenever fixtures or walls change, so
## machines can cache who their neighbours are; and draws the item hatches
## fitted in walls. Lives at GameWorld/Systems/Machines (world.machines).

## Goes up whenever the grid's fixtures or walls change.
var epoch := 0
var world: GameWorld
var _machines: Array[Machine] = []
var _sorted := true
var _hatch_root: Node3D


func _ready() -> void:
	world = get_parent().get_parent() as GameWorld
	if world == null:
		return
	world.grid.occupancy_changed.connect(_bump)
	world.grid.layout_changed.connect(_on_layout)


func _bump() -> void:
	epoch += 1


func _on_layout() -> void:
	epoch += 1
	_draw_hatches.call_deferred()


func add(m: Machine) -> void:
	if m in _machines:
		return
	_machines.push_back(m)
	_sorted = false
	epoch += 1


func remove(m: Machine) -> void:
	var i := _machines.find(m)
	if i >= 0:
		_machines.remove_at(i)
		epoch += 1


func hatch_root() -> Node3D:
	if world and world.builder and world.builder.has_method(&"hatch_root"): return world.builder.hatch_root()   # hook: V2 (the builder draws hatches)
	return _hatch_root


func all() -> Array[Machine]:
	return _machines


func count() -> int:
	return _machines.size()


func _physics_process(delta: float) -> void:
	if world == null or not Net.is_authority() or get_tree().paused:
		return
	tick(delta)


## One step for every machine. Tests call this directly to run a layout
## faster than real time.
func tick(delta: float) -> void:
	if not _sorted:
		_machines.sort_custom(func(a: Machine, b: Machine) -> bool: return a.fixture.net_id < b.fixture.net_id)
		_sorted = true
	var i := 0
	while i < _machines.size():
		var m := _machines[i]
		if not is_instance_valid(m) or m.fixture == null or not m.fixture.is_inside_tree():
			_machines.remove_at(i)
			continue
		if not m.fixture.lifted:
			m.machine_tick(delta)
			m.lamp_tick(delta)
		i += 1


# -----------------------------------------------------------------------------
# Item hatches
# -----------------------------------------------------------------------------

func _draw_hatches() -> void:
	if world == null or world.grid == null:
		return
	if world.builder and world.builder.has_method(&"hatch_root"): return   # hook: V2 (RestaurantBuilder draws them with their walls)
	if _hatch_root:
		_hatch_root.get_parent().remove_child(_hatch_root)
		_hatch_root.queue_free()
	_hatch_root = Node3D.new()
	_hatch_root.name = "Hatches"
	world.effects_root.add_child(_hatch_root)
	var g := world.grid
	for k in g.hatches:
		var e: Vector4i = k
		var a := Vector2i(e.x, e.y)
		var b := Vector2i(e.z, e.w)
		if g.opening_type(a, b) != "" or not g.wall_between(a, b):
			continue   # knocked through since: the hatch has nothing to sit in
		var m := Models.instance(&"wall_hatch")
		m.position = (GameConst.cell_center(a) + GameConst.cell_center(b)) * 0.5
		# The model's opening faces +Z: turn it when the wall runs along Z.
		m.rotation.y = 0.0 if a.x == b.x else PI * 0.5
		_hatch_root.add_child(m)


# -----------------------------------------------------------------------------
# Build-mode ghost arrows
# -----------------------------------------------------------------------------

## Which arrows a part's ghost shows while it is carried (local space).
const GHOST := {
	&"conveyor": "belt", &"belt_bridge": "bridge", &"splitter": "splitter",
	&"sorter": "sorter", &"grabber": "arm1", &"smart_arm": "arm1",
	&"long_arm": "arm2", &"hopper": "out", &"cold_hopper": "out",
	&"buffer_shelf": "belt", &"auto_chopper": "out",
	# hook: A2 (Machines II parts)
	&"assembler": "belt", &"ticket_assembler": "belt", &"order_valve": "belt", &"plate_dispenser": "out", &"cup_dispenser": "out", &"auto_stirrer": "out", &"scoop_arm": "arm1", &"clockwork_arm": "arm1", &"cellar_chute": "belt", &"pneumatic_tube": "belt", &"overhead_rail": "belt", &"larder_hopper": "out", &"tractor_pad": "out",
}


## Arrows showing which way a machine part moves things, for its build-mode
## ghost; null for anything that isn't a machine part. Arrow meshes carry
## the "keep_mat" meta so the ghost tint leaves them bright.
static func ghost_arrows(fd: FixtureDef) -> Node3D:
	if fd == null or not (GHOST.has(fd.id) or Serving.GHOST.has(fd.id)):   # hook: A3
		return null
	var root := Node3D.new()
	var add := func(from: Vector3, to: Vector3, col: Color) -> void:
		var mi := MeshInstance3D.new()
		var b := MeshBuilder.new()
		ModelsMachines.flat_arrow(b, from, to, 0.2, Color.WHITE)
		mi.mesh = b.commit()
		mi.material_override = Models.mat_unshaded(col, true)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.set_meta(&"keep_mat", true)
		root.add_child(mi)
	var go := Color(0.35, 1.0, 0.55, 0.9)
	var side := Color(1.0, 0.85, 0.35, 0.9)
	var y := 1.25   # floating above the part, so neither it nor the player hides them
	match String(GHOST.get(fd.id, Serving.GHOST.get(fd.id, ""))):   # hook: A3
		"belt":
			add.call(Vector3(0, y, -0.9), Vector3(0, y, 1.0), go)
		"bridge":
			add.call(Vector3(0, y, -0.9), Vector3(0, y, 1.0), go)
			add.call(Vector3(-0.9, y + 0.02, 0.25), Vector3(1.0, y + 0.02, 0.25), side)
			add.call(Vector3(0.9, y + 0.02, -0.25), Vector3(-1.0, y + 0.02, -0.25), side)
		"splitter":
			add.call(Vector3(0, y, -0.9), Vector3(0, y, 1.0), go)
			add.call(Vector3(0, y, 0), Vector3(1.0, y, 0), go)
			add.call(Vector3(0, y, 0), Vector3(-1.0, y, 0), go)
		"sorter":
			add.call(Vector3(0, y, -0.9), Vector3(0, y, 1.0), go)
			add.call(Vector3(0, y + 0.01, 0), Vector3(-1.0, y + 0.01, 0), side)
		"arm1":
			add.call(Vector3(0, y, -1.0), Vector3(0, y, 1.1), go)
		"arm2":
			add.call(Vector3(0, y, -2.0), Vector3(0, y, 2.1), go)
		"out":
			add.call(Vector3(0, y, 0.2), Vector3(0, y, 1.1), go)
	return root
