class_name PlaceHazards
extends Node
## Each place's own problems (spec 5.4): Main Street's traffic jams and power
## dips, the train's tunnels and rough track, the station's gravity hiccups
## and solar flares.
##
## Every hazard runs the same way: a warning (at least LEAD seconds: a big
## notice on everyone's screen, a countdown under the clock and something to
## see in the world), then the hazard itself, then the all-clear. Nobody's
## character is ever moved or stopped. How hard it bites is one stat per
## hazard (1.0 = all of it, 0 = none), lowered by that place's upgrade.
##
## The host decides; everyone else follows the "hazard" shared channel. The
## EventManager rolls them each day like its other events.

enum Phase { NONE, WARNING, ACTIVE }

## Warning time before a hazard bites (the spec asks for at least five).
const LEAD := 6.0
## Things a solar flare shuts down.
const FLARE_DEFS: Array[StringName] = [&"hydro_planter", &"food_printer"]
## How far loose things drift in a gravity hiccup (metres, at full strength).
const DRIFT := 2.2
## Dish stacks this tall rattle loose on rough track (raised by the counter).
const ROUGH_STACK := 3
const JAM_DELAY := 40.0

## id -> place theme, the stat that softens it, how long it lasts (s), and
## what everyone is told.
const DEFS := {
	&"traffic_jam": {"place": "street", "stat": &"truck_delay", "time": JAM_DELAY,
		"warn": "Traffic is backing up on Main Street: deliveries will be late!",
		"start": "Traffic jam! The truck is stuck for %d seconds", "soft": "Traffic jam, but your driver takes the back alley",
		"end": "The traffic's moving again"},
	&"power_dip": {"place": "street", "stat": &"power_dip", "time": 12.0,
		"warn": "The street lights are flickering: power dip in %d seconds!",
		"start": "Power dip! Machines are off for a moment", "soft": "Power dip! The backup generator kicks in",
		"end": "Power's steady again"},
	&"tunnel": {"place": "train", "stat": &"tunnel_dark", "time": 10.0,
		"warn": "Tunnel ahead in %d seconds: lights out!",
		"start": "In the tunnel! Chopping and washing are slower in the dark", "soft": "In the tunnel: the battery lamps keep the galley lit",
		"end": "Out of the tunnel"},
	&"rough_track": {"place": "train", "stat": &"track_rough", "time": 10.0,
		"warn": "Rough track in %d seconds: put tall stacks down!",
		"start": "Rough track! Tall stacks are rattling loose", "soft": "Rough track: the sprung bogies soak it up",
		"end": "Smooth running again"},
	&"gravity_hiccup": {"place": "space", "stat": &"gravity_drift", "time": 8.0,
		"warn": "Gravity hiccup in %d seconds: pick up what's on the floor!",
		"start": "Gravity's off! Loose things are drifting", "soft": "Gravity hiccup: the magnetic floor holds everything down",
		"end": "Gravity's back"},
	&"solar_flare": {"place": "space", "stat": &"flare_pause", "time": 16.0,
		"warn": "Solar flare in %d seconds: planters and printer will shut down!",
		"start": "Solar flare! Planters and the printer are shut down", "soft": "Solar flare: the shielding keeps the planters going",
		"end": "The flare has passed"},
}

var world: GameWorld
var id: StringName = &""
var phase := Phase.NONE
var left := 0.0              ## Seconds left in the current phase.
var strength := 1.0          ## 1 = the whole problem, 0 = prevented.
var jam_delay := 0.0         ## Seconds the last traffic jam held deliveries up.
var _queued: Array = []      ## [[id, seconds it may still wait]]
var _wobble := {}            ## player -> how close their stack is to toppling
var _drift: Array = []       ## [item, from, to]
var _sync := 0.0
var _overlay: ColorRect
var _bob := 0.0


func _ready() -> void:
	Replicator.register_channel(&"hazard", apply_shared)


func _place() -> String:
	return world.location.theme if world and world.location else ""


func _def(h: StringName) -> Dictionary:
	return DEFS.get(h, {})


## True if `h` is one of this place's own problems.
func belongs_here(h: StringName) -> bool:
	return DEFS.has(h) and String(_def(h)["place"]) == _place()


func _train_moving() -> bool:
	var tl := world.theme_node as TrainLine
	return tl != null and tl.state == TrainLine.State.MOVING


## Whether `h` can start right now (a tunnel needs the train to be moving).
func can_run(h: StringName) -> bool:
	if not belongs_here(h) or phase != Phase.NONE:
		return false
	if h == &"tunnel" or h == &"rough_track":
		return _train_moving()
	return true


## Host: starts the warning for `h` now, or as soon as it can happen (the
## next stretch between stations). False if it doesn't belong here.
func start(h: StringName) -> bool:
	if not Net.is_authority() or not belongs_here(h):
		return false
	if can_run(h):
		_begin(h)
	else:
		_queued.push_back([h, 90.0])
	return true


func is_busy() -> bool:
	return phase != Phase.NONE


# -----------------------------------------------------------------------------
# Host: running a hazard
# -----------------------------------------------------------------------------

func _begin(h: StringName) -> void:
	id = h
	phase = Phase.WARNING
	left = LEAD + (1.0 if h == &"solar_flare" else 0.0)
	var d := _def(h)
	strength = clampf(world.stats.mul(d["stat"]), 0.0, 1.0)
	var text: String = d["warn"]
	if text.contains("%d"):
		text = text % int(ceil(left))
	Events.notify(text, &"big", Pal.UI_WARN)
	Audio.play_ui(&"alarm_loop" if String(h) in ["solar_flare", "power_dip"] else &"truck_horn" if String(h) == "traffic_jam" else &"timer_ring")  # hook: W1
	_hold_deliveries()
	_publish()


## While a jam is building up, nothing gets through before it bites (the
## morning truck is ordered just after the warning goes out).
func _hold_deliveries() -> void:
	if id != &"traffic_jam":
		return
	for e in world.deliveries.pending:
		e["at"] = maxf(float(e["at"]), world.deliveries._clock + left + 0.5)


func _activate() -> void:
	phase = Phase.ACTIVE
	var d := _def(id)
	var time: float = d["time"]
	left = time
	match id:
		&"traffic_jam":
			jam_delay = JAM_DELAY * strength
			for e in world.deliveries.pending:
				e["at"] = float(e["at"]) + jam_delay
			left = maxf(jam_delay, 4.0)
		&"power_dip", &"solar_flare":
			left = maxf(time * strength, 3.0)
		&"tunnel":
			world.stats.set_source(&"hazard:tunnel", {&"chop_speed": {"mul": 1.0 - 0.45 * strength}, &"wash_speed": {"mul": 1.0 - 0.45 * strength}})
		&"rough_track":
			_wobble.clear()
		&"gravity_hiccup":
			_start_drift()
	var soft := strength <= 0.001
	var text: String = d["soft"] if soft else d["start"]
	if text.contains("%d"):
		text = text % int(round(jam_delay))
	Events.notify(text, &"big", Pal.UI_GOOD if soft else Pal.UI_BAD)
	Audio.play_ui(&"repair_done" if soft else &"train_rumble_loop" if String(id) in ["tunnel", "rough_track"] else &"station_hum_loop" if String(id) in ["gravity_hiccup", "solar_flare", "power_dip"] else &"truck_horn" if String(id) == "traffic_jam" else &"breakdown")  # hook: W1
	if not soft:
		world.camera.add_shake(0.25)
	_publish()


func _finish() -> void:
	match id:
		&"tunnel":
			world.stats.clear_source(&"hazard:tunnel")
		&"gravity_hiccup":
			_land_drift()
	Events.notify(String(_def(id)["end"]), &"info")
	id = &""
	phase = Phase.NONE
	left = 0.0
	_publish()


func _physics_process(delta: float) -> void:
	if world == null or world.day == null:
		return
	if phase != Phase.NONE:
		left -= delta
	if not Net.is_authority():
		return
	match phase:
		Phase.WARNING:
			_hold_deliveries()
			if left <= 0.0:
				_activate()
		Phase.ACTIVE:
			if id == &"rough_track":
				_rattle(delta)
			elif id == &"gravity_hiccup":
				_float_drift()
			if left <= 0.0:
				_finish()
		Phase.NONE:
			for i in range(_queued.size() - 1, -1, -1):
				_queued[i][1] = float(_queued[i][1]) - delta
				if float(_queued[i][1]) <= 0.0:
					_queued.remove_at(i)
			if not _queued.is_empty() and can_run(_queued[0][0]):
				_begin(_queued.pop_front()[0])
	_sync -= delta
	if _sync <= 0.0 and phase != Phase.NONE:
		_sync = 1.0
		_publish()


## Rough track: anyone carrying a tall stack feels it rattle; long enough
## and it falls (the same topple as running with it). Never moves anyone.
func _rattle(delta: float) -> void:
	if strength <= 0.001:
		return
	var tall := ROUGH_STACK + int(round((1.0 - strength) * 3.0))
	for p in world.players():
		var pile := (p as PlayerCharacter).held() as DishItem
		if pile == null or pile.count() < tall:
			_wobble.erase(p)
			continue
		var w: float = _wobble.get(p, 0.0) + delta * strength * float(pile.count() - tall + 1)
		if w >= 2.0:
			_wobble.erase(p)
			world.disasters.topple_dishes(p, pile)
		else:
			_wobble[p] = w


## Gravity hiccup: every loose thing on the floor lifts and drifts a little
## way, landing where it may be in the way.
func _start_drift() -> void:
	_drift.clear()
	if strength <= 0.001:
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([world.day.day, int(world.day.elapsed)])
	for it in world.loose_items():
		var item := it as Item
		if item == null or not item.is_loose():
			continue
		var from := item.global_position
		var to := from
		for k in 8:
			var a := rng.randf() * TAU
			var dist := DRIFT * strength * rng.randf_range(0.6, 1.0)
			var cand := from + Vector3(cos(a), 0, sin(a)) * dist
			var c := GameConst.world_to_cell(cand)
			if world.grid.is_inside(c) and world.grid.walkable(c) and not world.grid.line_crosses_wall(from, cand):
				to = Vector3(cand.x, 0.0, cand.z)
				break
		_drift.push_back([item, from, to])


func _float_drift() -> void:
	var dur: float = _def(&"gravity_hiccup")["time"]
	var k := clampf(1.0 - left / dur, 0.0, 1.0)
	_bob += 1.0
	for e in _drift:
		var item: Item = e[0]
		if not is_instance_valid(item) or not item.is_loose():
			continue
		var p: Vector3 = (e[1] as Vector3).lerp(e[2], k)
		item.position = Vector3(p.x, 0.55 * sin(k * PI) + 0.05 * sin(_bob * 0.2), p.z)
		item.rotation.y += 0.02
		if int(_bob) % 10 == 0:
			item.mark_dirty()


func _land_drift() -> void:
	for e in _drift:
		var item: Item = e[0]
		if not is_instance_valid(item) or not item.is_loose():
			continue
		var to: Vector3 = e[2]
		item.place_on_floor(to, item.rotation.y)
	_drift.clear()


# -----------------------------------------------------------------------------
# Rules other systems ask about
# -----------------------------------------------------------------------------

## True while a hazard has this fixture stopped (a power dip stops anything
## powered; a solar flare stops the planters and the printer).
func halts(f: Fixture) -> bool:
	if phase != Phase.ACTIVE or strength <= 0.001:
		return false
	match id:
		&"power_dip":
			return f.def != null and f.def.powered
		&"solar_flare":
			return f.def_id in FLARE_DEFS
	return false


## One line for the HUD under the clock ("" when all is quiet).
func status_text() -> String:
	if phase == Phase.NONE:
		return ""
	var s := maxi(0, int(ceil(left)))
	var n: String = Content.events[id].display_name if Content.events.has(id) else String(id)
	if phase == Phase.WARNING:
		return "%s in %d s!" % [n, s]
	return "%s · %d s" % [n, s]


# -----------------------------------------------------------------------------
# Shared state and what everyone sees
# -----------------------------------------------------------------------------

func _publish() -> void:
	world.replicator.publish(&"hazard", {"id": String(id), "p": phase, "l": snappedf(left, 0.1), "s": snappedf(strength, 0.01)})
	_show()


func apply_shared(d: Dictionary) -> void:
	id = StringName(String(d.get("id", "")))
	phase = int(d.get("p", 0)) as Phase
	left = float(d.get("l", 0.0))
	strength = float(d.get("s", 1.0))
	_show()


## Presentation on every peer: lights, the dark, and the place's own scenery
## (the theme node gets `on_hazard(id, phase, left, strength)`).
func _show() -> void:
	if world == null:
		return
	var active := phase == Phase.ACTIVE
	var b := world.builder
	if b:
		b.set_dark(0.85 * strength if active and id == &"tunnel" else 0.0)
		if id == &"power_dip" and active and strength > 0.001:
			b.power_dim = 1.0
		elif not world.disasters.power_out:
			b.power_dim = 0.0
	_set_overlay(0.55 * strength if active and id == &"tunnel" else 0.0)
	var tn := world.theme_node
	if tn and tn.has_method("on_hazard"):
		tn.on_hazard(id, phase, left, strength)


## In a tunnel the daylight goes out (LightingRig) and the lamps carry the
## cars; this adds the tunnel's closeness: the edges of the screen fall away
## into the dark (the middle stays clear).
func _set_overlay(alpha: float) -> void:
	if alpha <= 0.0:
		if _overlay:
			_overlay.get_parent().queue_free()
			_overlay = null
		return
	if _overlay == null:
		var layer := CanvasLayer.new()
		layer.layer = 0
		add_child(layer)
		_overlay = ColorRect.new()
		_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
		var sm := ShaderMaterial.new()
		sm.shader = load("res://shaders/vignette.gdshader")
		_overlay.material = sm
		layer.add_child(_overlay)
	_overlay.color = Color(0.01, 0.01, 0.03, alpha)
