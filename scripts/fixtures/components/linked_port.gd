class_name LinkedPort
extends Machine
## One end of a link that sends things between two far-apart points, through
## walls and over everything in between: the station's pneumatic tubes and
## Main Street's cellar chute. Each end has a coloured band (USE with empty
## hands changes it); a thing handed to an end, from behind or a side, goes
## to the nearest other end of the same part with the same band and comes out
## of that end's front. Ends work both ways. The link is built into the walls
## and floor, so it is the one way besides a hatch that things cross a wall.

## Plain-word colours of the bands, in the order USE goes through them.
const BANDS := ["red", "blue", "green", "yellow"]
const BAND_COLORS := [Color("e0503a"), Color("3a7be0"), Color("4cbf5a"), Color("f0c43a")]

## Only crates (and sacks and cartons) go down it: the cellar chute.
@export var crates_only := false
## Seconds a trip takes, plus a little per cell of distance.
@export var travel_base := 0.6
@export var travel_per_cell := 0.04
@export var band_path: NodePath
@export var band_prefix := "port_band_"
@export var word := "tube"

var channel := 0
var t := 0.0
var _band: ProceduralModel
var _shown := -1
var _seen := 0
var _seen_t := 0.0


func _ready() -> void:
	super._ready()
	takes_input = true
	if not band_path.is_empty():
		_band = get_node_or_null(band_path) as ProceduralModel


func in_slot() -> ItemSlot:
	return fixture.slot(0)


func out_slot() -> ItemSlot:
	return fixture.slot(1)


## The nearest other end of the same part on the same band.
func partner() -> LinkedPort:
	var r := registry()
	if r == null:
		return null
	var best: LinkedPort = null
	var best_d := 1 << 30
	for m in r.all():
		if m == self or not (m is LinkedPort) or not is_instance_valid(m) or m.fixture == null or m.fixture.lifted:
			continue
		var p := m as LinkedPort
		if p.fixture.def_id != fixture.def_id or p.channel != channel:
			continue
		var d := absi(p.fixture.cell.x - fixture.cell.x) + absi(p.fixture.cell.y - fixture.cell.y)
		if d < best_d or (d == best_d and best and p.fixture.net_id < best.fixture.net_id):
			best = p
			best_d = d
	return best


func travel_to(p: LinkedPort) -> float:
	var d := absi(p.fixture.cell.x - fixture.cell.x) + absi(p.fixture.cell.y - fixture.cell.y)
	return travel_base + travel_per_cell * d


func machine_tick(delta: float) -> void:
	if not check_working():
		return
	var out := out_slot()
	if out.item:
		var fd := fixture.front_dir()
		if neighbour(fd) == null:
			set_status(Lamp.WAIT, "Arrived: %s (nothing in front to hand it to)" % out.item.display_name().to_lower())
		elif pass_slot(out, fd):
			set_status(Lamp.GO, "Handed on what came through")
			fixture.mark_dirty()
	var s := in_slot()
	if s.item == null:
		t = 0.0
		if out.item == null:
			set_status(Lamp.WAIT, "Waiting for something to send (%s band)" % BANDS[channel])
		return
	var p := partner()
	if p == null:
		t = 0.0
		set_status(Lamp.STOP, "No other %s on the %s band: USE to change band" % [word, BANDS[channel]])
		return
	t += delta
	var what := Automation.kind_name(Automation.kind_key(s.item)).to_lower()
	if t < travel_to(p):
		set_status(Lamp.GO, "Sending %s" % what)
		return
	if p.out_slot().item != null:
		set_status(Lamp.WAIT, "The other end is still full")
		return
	var it := s.take()
	p.out_slot().put(it)
	it.mark_dirty()
	t = 0.0
	Audio.play_at(&"whoosh", p.fixture.global_position, -6.0)
	Audio.play_at(&"whoosh", fixture.global_position, -8.0)
	p.fixture.mark_dirty()
	fixture.mark_dirty()
	set_status(Lamp.GO, "Sent %s" % what)


func _refusal(it: Item, from: Vector2i) -> String:
	if from != Automation.NO_CELL and side_of(from) == fixture.front_dir():
		return "only takes things from behind or the side"
	if it == null:
		return "is full"
	if crates_only and not (it is CrateItem):
		return "only takes crates, sacks and cartons"
	if not crates_only and (it is CrateItem or it.is_heavy()):
		return "is too narrow for %s" % it.display_name().to_lower()
	if in_slot().item != null:
		return "is busy sending"
	return ""


func machine_insert(it: Item, from: Vector2i) -> bool:
	if _refusal(it, from) != "":
		return false
	in_slot().put(it)
	it.mark_dirty()
	t = 0.0
	fixture.mark_dirty()
	return true


func refuse_reason(it: Item, from: Vector2i) -> String:
	var r := _refusal(it, from)
	return r if r != "" else "is full"


func has_room(from: Vector2i) -> bool:
	return in_slot().item == null and (from == Automation.NO_CELL or side_of(from) != fixture.front_dir())


## Arms take what has arrived.
func machine_extract(_to: Vector2i) -> Item:
	var s := out_slot()
	if s.item == null:
		return null
	fixture.mark_dirty()
	return s.take()


func machine_peek() -> String:
	return Automation.kind_key(out_slot().item) if out_slot().item else ""


func query(actor: Node, verb: int) -> Dictionary:
	var held: Item = actor.held()
	if verb == GameConst.Verb.USE and held == null:
		return {"label": "Change band: %s to %s" % [BANDS[channel], BANDS[(channel + 1) % BANDS.size()]]}
	if verb == GameConst.Verb.GRAB:
		if held:
			var r := _refusal(held, Automation.NO_CELL)
			return {"label": "Send %s" % held.display_name().to_lower()} if r == "" else {"label": "It " + r, "blocked": true}
		if out_slot().item:
			return {"label": "Take %s" % out_slot().item.display_name().to_lower()}
	return {}


func perform(actor: Node, verb: int, _delta: float) -> bool:
	var held: Item = actor.held()
	if verb == GameConst.Verb.USE and held == null:
		set_channel((channel + 1) % BANDS.size())
		Audio.play_at(&"ui_click", fixture.global_position)
		return true
	if verb != GameConst.Verb.GRAB:
		return false
	if held:
		if _refusal(held, Automation.NO_CELL) != "":
			return false
		machine_insert(actor.take_held(), Automation.NO_CELL)
		Audio.play_at(&"putdown", fixture.global_position)
		return true
	if out_slot().item:
		actor.hold(out_slot().take())
		Audio.play_at(&"pickup", fixture.global_position)
		fixture.mark_dirty()
		return true
	return false


func set_channel(c: int) -> void:
	channel = posmod(c, BANDS.size())
	why = ""
	if fixture:
		fixture.mark_dirty()


func status_text() -> String:
	var base := "%s band" % BANDS[channel].capitalize()
	return "%s · %s" % [base, why] if why != "" else base


func _process(_delta: float) -> void:
	if fixture == null:
		return
	if _band and _shown != channel:
		_shown = channel
		_band.model_key = StringName("%s%d" % [band_prefix, channel])
	# Inside the tube while it travels: only seen as it goes in. Timed here
	# on every screen (`t` only runs on the host, so clients saw everything
	# sitting in the tube: hook: X1).
	var s := in_slot()
	if s:
		var id := s.item.get_instance_id() if s.item else 0
		if id != _seen:
			_seen = id
			_seen_t = 0.0
		elif s.item:
			_seen_t += _delta
		s.visible = s.item == null or _seen_t < 0.2


func get_state() -> Dictionary:
	var d := super.get_state()
	if channel != 0:
		d["ch"] = channel
	return d


func set_state(d: Dictionary) -> void:
	super.set_state(d)
	channel = int(d.get("ch", 0))
