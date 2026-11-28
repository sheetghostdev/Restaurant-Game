class_name Machine
extends FixtureComponent
## Base for every machine part (belts, arms, hoppers, splitters...). It gives
## each part the same few things, so they behave as one family:
##   * a tick from the world's MachineRegistry (machine_tick), not from the
##     every-entity loop, and cached neighbours (refreshed when the layout
##     changes),
##   * a status lamp on the model and a plain-words reason (status_text):
##     green working, blue standing by (nothing wrong), amber waiting longer
##     than it should, red stopped. Each state also has its own shape (ball,
##     flat disc, cone, diamond) so colour is never the only clue,
##   * an optional filter: USE holding an item copies its kind, USE with
##     empty hands clears it, and a small picture of it floats on the part.
## Rules for all machines: docs/dev/MACHINES.md.

## IDLE ("standing by") was added last so saved lamps keep their numbers.
enum Lamp { OFF, GO, WAIT, STOP, IDLE }

const LAMP_COLORS := [Color("4a4f55"), Color("5fe08a"), Color("ffc23d"), Color("ff4b3a"), Color("5ab4ff")]
const LAMP_ENERGY := [0.0, 2.2, 2.2, 2.2, 1.3]

## Where the lamp sits on the model (local space).
@export var lamp_pos := Vector3(0.34, 0.8, -0.34)
## Show and use a filter (smart arm, sorter).
@export var uses_filter := false
@export var filter_pos := Vector3(0, 1.05, 0)

## How long a part may wait for something (Lamp.WAIT) before its lamp turns
## amber. Until then it shows calm blue: on a healthy line most parts are
## waiting for the next ticket, and that is not trouble.
@export var late_after := 20.0

## True if this machine handles items handed to it (machine_insert) and
## taken from it (machine_extract) itself, instead of the generic slot rules.
var takes_input := false
## The lamp as shown (and replicated, saved).
var lamp := Lamp.OFF
## What the part last asked for: WAIT shows IDLE until `late_after` passes.
var asked := Lamp.OFF
var why := ""
var _late_t := 0.0
## Kind key (Automation.kind_key) this machine is limited to; "" = anything.
var filter := ""

var _cache := {}
var _epoch := -1
var _lamp_mi: MeshInstance3D
var _bulb_mesh: Mesh
var _filter_vis: Node3D
var _filter_model: Node3D
var _filter_tint := Color.WHITE
var _filter_spoiled := false
var _shown_filter := "~"


func _ready() -> void:
	_build_lamp.call_deferred()


func _build_lamp() -> void:
	if fixture == null or _lamp_mi:
		return
	var housing := Models.instance(&"machine_lamp")
	housing.position = lamp_pos
	fixture.add_child(housing)
	_lamp_mi = Models.instance(&"machine_lamp_bulb") as MeshInstance3D
	_lamp_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	housing.add_child(_lamp_mi)
	_show_lamp()
	_show_filter()
	if Settings and not Settings.changed.is_connected(_on_setting):
		Settings.changed.connect(_on_setting)


func _on_setting(key: String) -> void:
	if key == "colorblind_assist":
		_show_lamp()


func _show_lamp() -> void:
	if _lamp_mi == null:
		return
	var l := clampi(lamp, 0, LAMP_COLORS.size() - 1)
	_lamp_mi.material_override = Models.mat_emissive(LAMP_COLORS[l], LAMP_ENERGY[l])
	# A shape per state, so the lamp reads without colour: ball (working),
	# flat disc (standing by), cone (waiting too long), diamond (stopped).
	# Bigger with Settings.colorblind_assist().
	var big := Settings.colorblind_assist() if Settings else false
	if _bulb_mesh == null:
		_bulb_mesh = _lamp_mi.mesh
	_lamp_mi.mesh = _bulb_mesh if l == Lamp.GO or l == Lamp.OFF else lamp_shape(l)
	_lamp_mi.rotation = Vector3(0, PI * 0.25 if l == Lamp.STOP else 0.0, 0)
	_lamp_mi.scale = Vector3.ONE * (1.45 if big else 1.0)
	_lamp_mi.position = Vector3(0, 0.03 if big and l != Lamp.IDLE else 0.0, 0)
	LampSign.update(_lamp_mi, lamp)   # hook: V3 (a "!" sign over a stopped machine)


static var _shapes := {}


## The bulb's shape for a lamp state (built once).
static func lamp_shape(l: int) -> Mesh:
	if _shapes.has(l):
		return _shapes[l]
	var m: Mesh = null
	match l:
		Lamp.IDLE:
			var c := CylinderMesh.new()
			c.top_radius = 0.085
			c.bottom_radius = 0.085
			c.height = 0.035
			c.radial_segments = 16
			c.rings = 1
			m = _shifted(c, 0.14)
		Lamp.WAIT:
			var c2 := CylinderMesh.new()
			c2.top_radius = 0.0
			c2.bottom_radius = 0.085
			c2.height = 0.15
			c2.radial_segments = 12
			c2.rings = 1
			m = _shifted(c2, 0.19)
		_:
			var b := BoxMesh.new()
			b.size = Vector3(0.11, 0.11, 0.11)
			m = _shifted(b, 0.18)
	_shapes[l] = m
	return m


## A primitive mesh raised to `y` (the bulb sits on top of its housing).
static func _shifted(pm: PrimitiveMesh, y: float) -> Mesh:
	var st := SurfaceTool.new()
	st.create_from(pm, 0)
	var am := st.commit()
	var out := ArrayMesh.new()
	var arrays := am.surface_get_arrays(0)
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	for i in verts.size():
		verts[i].y += y
	arrays[Mesh.ARRAY_VERTEX] = verts
	out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return out


func registry() -> MachineRegistry:
	var w := world()
	return w.machines if w else null


func on_placed() -> void:
	var r := registry()
	if r:
		r.add(self)


func on_lifted() -> void:
	var r := registry()
	if r:
		r.remove(self)
	set_status(Lamp.OFF, "")
	_late_t = 0.0


func _exit_tree() -> void:
	var r := registry()
	if r:
		r.remove(self)


## Machines tick from the registry (MachineRegistry), not from here.
func server_tick(_delta: float) -> void:
	pass


## One simulation step on the host. Override.
func machine_tick(_delta: float) -> void:
	pass


# -----------------------------------------------------------------------------
# Status
# -----------------------------------------------------------------------------

## `l` is what the part is doing. Lamp.WAIT ("waiting for something that
## should come") shows calm blue (IDLE) until it has lasted `late_after`
## seconds, then amber; `alert` shows amber at once (a hopper running low).
## Lamp.IDLE is standing by on purpose (no ticket needs it, nothing to carry).
func set_status(l: int, text: String, alert := false) -> void:
	if l != Lamp.WAIT:
		_late_t = 0.0
	elif alert:
		_late_t = maxf(_late_t, late_after)
	asked = l
	var shown := l
	if l == Lamp.WAIT and _late_t < late_after:
		shown = Lamp.IDLE
	if shown == lamp and text == why:
		return
	lamp = shown
	why = text
	_show_lamp()
	if fixture and Net.is_authority():
		fixture.mark_dirty()


## From the registry after each tick: a wait that has gone on too long
## turns amber even if the part doesn't say anything new.
func lamp_tick(delta: float) -> void:
	if asked != Lamp.WAIT:
		return
	_late_t += delta
	if lamp == Lamp.IDLE and _late_t >= late_after:
		lamp = Lamp.WAIT
		_show_lamp()
		if fixture and Net.is_authority():
			fixture.mark_dirty()


## Standing by or working: nothing anyone needs to look at.
func is_calm() -> bool:
	return lamp == Lamp.GO or lamp == Lamp.IDLE


## Checks the things every machine needs (power, not broken). Returns false
## (and shows why) when it can't run.
func check_working() -> bool:
	if fixture.is_working():
		return true
	var w := world()
	if fixture.def and fixture.def.powered and w and w.disasters and w.disasters.power_out:
		set_status(Lamp.STOP, "No power")
	else:
		set_status(Lamp.STOP, "Stopped: needs fixing")
	return false


func status_text() -> String:
	if why == "":
		return ""
	if uses_filter:
		return "%s · Takes only %s" % [why, Automation.kind_name(filter).to_lower()] if filter != "" else "%s · Takes anything" % why
	return why


# -----------------------------------------------------------------------------
# Neighbours (cached until the layout changes)
# -----------------------------------------------------------------------------

## World direction for a local one: local (0, 1) is the front, (0, -1) the
## back, (1, 0) the machine's left and (-1, 0) its right (seen from behind).
func world_dir(local: Vector2i) -> Vector2i:
	var f := fixture.front_dir()
	var left := Vector2i(f.y, -f.x)
	return f * local.y + left * local.x


## {"f": Fixture or null, "wall": bool} for the fixture `steps` cells away
## in world direction `d`.
func look(d: Vector2i, steps := 1) -> Dictionary:
	var r := registry()
	var ep := r.epoch if r else -2
	if ep != _epoch:
		_cache.clear()
		_epoch = ep
	var key := Vector3i(d.x, d.y, steps)
	var hit: Dictionary = _cache.get(key, {})
	if hit.is_empty() or (hit["f"] != null and not is_instance_valid(hit["f"])):
		hit = Automation.reach(world(), fixture.cell, d, steps)
		_cache[key] = hit
	return hit


func neighbour(d: Vector2i, steps := 1) -> Fixture:
	var f = look(d, steps)["f"]
	if f != null and (not is_instance_valid(f) or (f as Fixture).lifted):
		return null
	return f


## "Nothing in front of me" / "A wall is in the way" for an empty spot.
func missing_text(d: Vector2i, steps := 1, where := "in front of") -> String:
	if look(d, steps)["wall"]:
		return "A wall is in the way (fit an item hatch)"
	return "Nothing %s me" % where


## Hands `it` to the fixture in world direction `d`. On success the item is
## gone from this machine; on failure it is detached and the caller must
## put it back. Shows red with the reason on failure.
func hand_to(d: Vector2i, it: Item, steps := 1, where := "in front") -> bool:
	var target := neighbour(d, steps)
	if target == null:
		set_status(Lamp.STOP, missing_text(d, steps, where + " of" if where == "in front" else where))
		return false
	var from := fixture.cell + d * (steps - 1)
	if Automation.try_insert(target, it, from):
		return true
	var why_not := Automation.refusal(target, it, where, from)
	# Queued behind a machine that is itself fine (a valve holding on
	# purpose, a belt waiting its turn): that is waiting, not a jam. Only the
	# part that is really stuck shows red (hook: X1). Queued behind a part
	# that is working or standing by is calm blue: only the part that is
	# really late or stuck changes colour (A4).
	var lamp_now := Lamp.STOP
	if why_not.ends_with(" is full"):
		for c in target.components:
			if c is Machine and (c as Machine).lamp != Lamp.STOP and (c as Machine).lamp != Lamp.OFF:
				lamp_now = Lamp.IDLE
	elif Automation.machine_of(target) == null and (why_not.ends_with(" already has a tub in") or why_not.ends_with(" still has plenty in it")):
		lamp_now = Lamp.IDLE   # a refill waits until the station has room for it
	elif why_not.ends_with("has no open ticket that needs it"):
		lamp_now = Lamp.IDLE   # a ticket assembler with nothing to make: standing by (A4)
	set_status(lamp_now, why_not)
	return false


## Detaches the item in `s`, offers it to direction `d`, and puts it back
## if refused. Returns true if it went.
func pass_slot(s: ItemSlot, d: Vector2i, steps := 1, where := "in front") -> bool:
	var it := s.item
	if it == null:
		return false
	it.detach()
	if hand_to(d, it, steps, where):
		Audio.play_at(&"putdown", fixture.global_position + Vector3(d.x, 0, d.y) * 0.5, -12.0)
		return true
	if is_instance_valid(it) and not it.is_queued_for_deletion() and it.slot == null:
		s.put(it)
	return false


# -----------------------------------------------------------------------------
# Taking items (override in machines with takes_input)
# -----------------------------------------------------------------------------

func machine_insert(_it: Item, _from: Vector2i) -> bool:
	return false


func machine_extract(_to: Vector2i) -> Item:
	return null


func machine_peek() -> String:
	return ""


func has_room(_from: Vector2i) -> bool:
	return false


## True for line parts that are happy to be handed things (belts, hoppers,
## splitters...); false for arms, which fetch for themselves.
func carries() -> bool:
	return takes_input


## Why machine_insert would refuse `it` (after "The belt in front ..."):
## "is full", "doesn't take things from the front".
func refuse_reason(_it: Item, _from: Vector2i) -> String:
	return "is full"


## The world direction `from` lies in, or ZERO if it isn't next to us.
func side_of(from: Vector2i) -> Vector2i:
	if from == Automation.NO_CELL:
		return Vector2i.ZERO
	var d := from - fixture.cell
	if absi(d.x) + absi(d.y) != 1:
		return Vector2i.ZERO
	return d


## Cells this machine hands items into (for neighbours drawing corners).
func output_cells() -> Array[Vector2i]:
	return [fixture.front_cell()]


# -----------------------------------------------------------------------------
# Filter
# -----------------------------------------------------------------------------

func passes(key: String) -> bool:
	return filter == "" or key == filter


func query(actor: Node, verb: int) -> Dictionary:
	if not uses_filter or verb != GameConst.Verb.USE:
		return {}
	var held: Item = actor.held()
	if held:
		var k := Automation.kind_key(held)
		if k == filter:
			return {"label": "Already set to %s" % Automation.kind_name(k).to_lower(), "blocked": true}
		return {"label": "Only take %s" % Automation.kind_name(k).to_lower()}
	if filter != "":
		return {"label": "Clear filter"}
	return {}


func perform(actor: Node, verb: int, _delta: float) -> bool:
	if not uses_filter or verb != GameConst.Verb.USE:
		return false
	var held: Item = actor.held()
	var k := Automation.kind_key(held) if held else ""
	if k == filter:
		return false
	set_filter(k)
	Audio.play_at(&"ui_click", fixture.global_position)
	return true


func set_filter(k: String) -> void:
	filter = k
	why = ""   # recomputed on the next tick
	_show_filter()
	if fixture:
		fixture.mark_dirty()


func _show_filter() -> void:
	if not uses_filter or fixture == null or _shown_filter == filter:
		return
	_shown_filter = filter
	if _filter_vis:
		_filter_vis.queue_free()
		_filter_vis = null
	_filter_vis = Node3D.new()
	_filter_vis.position = filter_pos
	fixture.add_child(_filter_vis)
	var sign_mi := Models.instance(&"filter_sign")
	_filter_vis.add_child(sign_mi)
	if filter == "":
		_filter_vis.add_child(Models.instance(&"filter_any"))
		return
	var info := Automation.kind_model(filter)
	if info.is_empty():
		return
	var m := Models.instance(info["model"])
	m.position = Vector3(0, 0.1, 0)
	m.scale = Vector3.ONE * float(info["scale"])
	_filter_vis.add_child(m)
	if info.has("color") or filter.ends_with("~spoiled"):
		_filter_model = m
		_filter_tint = info.get("color", Color.WHITE)
		_filter_spoiled = filter.ends_with("~spoiled")
		_tint_filter.call_deferred()


## Colours the filter picture (cook stage, spoiled) once it is in the tree.
func _tint_filter() -> void:
	if not is_instance_valid(_filter_model) or not _filter_model.is_inside_tree():
		return
	var col := _filter_tint
	for mi in Item._mesh_instances(_filter_model):
		mi.set_instance_shader_parameter(&"mult", Vector3(col.r, col.g, col.b))
		mi.set_instance_shader_parameter(&"tint", Color(Pal.SPOILED.r, Pal.SPOILED.g, Pal.SPOILED.b, 0.6 if _filter_spoiled else 0.0))


# -----------------------------------------------------------------------------
# State
# -----------------------------------------------------------------------------

func get_state() -> Dictionary:
	var d := {}
	if lamp != Lamp.OFF:
		d["l"] = lamp
	if why != "":
		d["w"] = why
	if filter != "":
		d["f"] = filter
	return d


func set_state(d: Dictionary) -> void:
	var l := int(d.get("l", Lamp.OFF))
	var t := String(d.get("w", ""))
	if l != lamp or t != why:
		lamp = l
		asked = l
		why = t
		_show_lamp()
	var f := String(d.get("f", ""))
	if f != filter:
		filter = f
		_show_filter()
