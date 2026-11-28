class_name StatusBoard
extends Machine
## The table board: one tile per table, so the kitchen can see at a glance
## who is waiting for what. A coloured stripe names the table (the tickets'
## colours), the tile says what it needs:
##   amber (blinking)  ready to order          teal   ordering on its pad
##   cream + dots      waiting for that many dishes, bar = patience left
##   green             eating                  brown  dirty: clear the table
##   pale blue         reading the menu        grey   paying / free
## It rings when a table is ready to order and nobody is with it. It moves
## nothing; it only reads the dining room (on the host) and shows it on every
## screen. Package A3.

const COLS := 5
const ROWS := 2
const EVERY := 0.5

enum Tile { FREE, READING, ORDER, PAD, WAITING, EATING, PAYING, DIRTY }

const TILE_COLORS := [Color("5a6068"), Color("9cc9ef"), Color("ffb23d"), Color("41c2b5"),
	Color("f3ead6"), Color("62cf7a"), Color("b9bec4"), Color("a0703f")]
const TILE_WORDS := ["free", "reading the menu", "ready to order", "ordering on the pad",
	"waiting", "eating", "paying", "needs clearing"]

## [[table number, Tile, patience 0..10, dishes waiting], ...] on every peer.
var board: Array = []
var _t := 0.0
var _rang := {}
var _tiles: Array = []      ## [{bg, stripe, bar, dots: Array}]
var _shown := "~"
var _blink := 0.0


func _ready() -> void:
	super._ready()
	takes_input = false
	_build_tiles.call_deferred()


func carries() -> bool:
	return false


func output_cells() -> Array[Vector2i]:
	return []


func machine_tick(delta: float) -> void:
	_t -= delta
	if _t > 0.0:
		return
	_t = EVERY
	if not check_working():
		return
	var w := world()
	if w == null or w.customers == null:
		return
	var out := []
	var ready := []
	var pads := []
	var waiting := []
	var dirty := 0
	for c in w.customers.clusters():
		var tables: Array = c["tables"]
		if tables.is_empty() or c["seats"].is_empty():
			continue
		var st := (tables[0] as Fixture).get_component("SeatingTable") as SeatingTable
		var g := w.customers.group_at_table(tables[0])
		var tile := Tile.FREE
		var pat := 10
		var n := 0
		if g:
			pat = clampi(roundi(g.patience * 10.0), 0, 10)
			match g.state:
				CustomerGroup.State.SEATING, CustomerGroup.State.BROWSING:
					tile = Tile.READING
				CustomerGroup.State.READY:
					tile = Tile.PAD if g.has_pad() else Tile.ORDER
				CustomerGroup.State.WAITING_FOOD, CustomerGroup.State.EATING:
					for m in g.members:
						for o in m.orders:
							if not o.get("served", false):
								n += 1
					tile = Tile.WAITING if n > 0 else Tile.EATING
				_:
					tile = Tile.PAYING
		else:
			for tf in tables:
				var s2 := (tf as Fixture).get_component("SeatingTable") as SeatingTable
				if s2 and (s2.messy or s2.has_items()):
					tile = Tile.DIRTY
		var name := SeatingTable.name_of(st.number)
		if tile == Tile.ORDER:
			ready.push_back(name)
			if not _rang.has(st.number):
				_rang[st.number] = true
				Audio.play_at(&"order_ready", fixture.global_position, -4.0)
		else:
			_rang.erase(st.number)
		if tile == Tile.PAD:
			pads.push_back(name)
		if tile == Tile.WAITING:
			waiting.push_back("%s %d" % [name, n])
		if tile == Tile.DIRTY:
			dirty += 1
		out.push_back([st.number, tile, pat, n])
		if out.size() >= COLS * ROWS:
			break
	if out != board:
		board = out
		fixture.mark_dirty()
	var bits := []
	if not ready.is_empty():
		bits.push_back("Ready to order: %s" % ", ".join(ready))
	if not pads.is_empty():
		bits.push_back("Ordering on a pad: %s" % ", ".join(pads))
	if not waiting.is_empty():
		bits.push_back("Waiting for food: %s" % ", ".join(waiting))
	if dirty > 0:
		bits.push_back("%d to clear" % dirty)
	if bits.is_empty():
		set_status(Lamp.OFF if out.is_empty() else Lamp.GO, "All tables happy" if not out.is_empty() else "No tables")
	else:
		set_status(Lamp.WAIT if not ready.is_empty() else Lamp.GO, " · ".join(bits), true)


# -----------------------------------------------------------------------------
# Look
# -----------------------------------------------------------------------------

## The tile spots on the board face (built once; coloured by _paint).
func _build_tiles() -> void:
	if fixture == null or not _tiles.is_empty():
		return
	var face := Node3D.new()
	face.position = Vector3(0, 1.36, 0.075)
	face.rotation.x = -0.42
	fixture.add_child(face)
	for i in COLS * ROWS:
		var col := i % COLS
		var row := i / COLS
		var p := Vector3(-0.36 + col * 0.18, 0.12 - row * 0.25, 0)
		var bg := Models.instance(&"board_tile") as MeshInstance3D
		bg.position = p
		face.add_child(bg)
		var stripe := Models.instance(&"board_stripe") as MeshInstance3D
		stripe.position = p + Vector3(0, 0.082, 0.012)
		face.add_child(stripe)
		var bar := Models.instance(&"board_bar") as MeshInstance3D
		bar.position = p + Vector3(-0.07, -0.095, 0.012)
		face.add_child(bar)
		var dots := []
		for k in 4:
			var d := Models.instance(&"board_dot") as MeshInstance3D
			d.position = p + Vector3(-0.045 + (k % 2) * 0.09, 0.02 - (k / 2) * 0.07, 0.012)
			face.add_child(d)
			dots.push_back(d)
		_tiles.push_back({"bg": bg, "stripe": stripe, "bar": bar, "dots": dots})
	_shown = "~"


func _process(delta: float) -> void:
	if _tiles.is_empty() or not fixture.is_inside_tree():
		return
	_blink += delta
	var on := fmod(_blink, 1.0) < 0.6 or Settings.reduce_flashing()
	var key := "%s|%s" % [board, on]
	if key == _shown:
		return
	_shown = key
	for i in _tiles.size():
		var tl: Dictionary = _tiles[i]
		var e: Array = board[i] if i < board.size() else []
		var bg: MeshInstance3D = tl["bg"]
		var stripe: MeshInstance3D = tl["stripe"]
		var bar: MeshInstance3D = tl["bar"]
		bg.visible = not e.is_empty()
		stripe.visible = not e.is_empty()
		bar.visible = not e.is_empty() and int(e[1]) in [Tile.ORDER, Tile.PAD, Tile.WAITING]
		for d in tl["dots"]:
			(d as Node3D).visible = false
		if e.is_empty():
			continue
		var tile := int(e[1])
		var c: Color = TILE_COLORS[tile]
		if tile == Tile.ORDER and not on:
			c = c.darkened(0.45)
		_mult(bg, c)
		_mult(stripe, SeatingTable.color_of(int(e[0])))
		var pat := float(e[2]) / 10.0
		bar.scale = Vector3(maxf(pat, 0.05), 1, 1)
		_mult(bar, Color("ff4b3a").lerp(Color("5fe08a"), pat))
		if tile == Tile.WAITING:
			for k in mini(int(e[3]), 4):
				(tl["dots"][k] as Node3D).visible = true


func _mult(mi: MeshInstance3D, c: Color) -> void:
	mi.set_instance_shader_parameter(&"mult", Vector3(c.r, c.g, c.b))


## "Red: ready to order"-style words for one table (tests, hints).
func words_for(number: int) -> String:
	for e in board:
		if int(e[0]) == number:
			return TILE_WORDS[int(e[1])]
	return ""


func get_state() -> Dictionary:
	var d := super.get_state()
	if not board.is_empty():
		d["b"] = board
	return d


func set_state(d: Dictionary) -> void:
	super.set_state(d)
	board = d.get("b", [])
