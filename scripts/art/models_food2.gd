class_name ModelsFood2
## Food for the cookbook dishes (docs/dev/MENUS.md): soup, toast, waffles,
## ice cream, pies and cakes, shakes, smoothies, parfaits. Same rules as
## ModelsFood: about 0.25 m, resting on y = 0, chunky and saturated; things
## that cook are modelled pale so the cook colour can be multiplied in.

const CRUST := Color("f8ecd2")
const CRUST_DARK := Color("ecd8b0")
const CREAM := Color("fbf3e2")
const VANILLA := Color("f7ead0")
const PINK := Color("f4b8c8")
const CHOC := Color("5a3020")
const STEEL := Color("c9cfd6")


static func build(key: StringName, b: MeshBuilder) -> bool:
	var k := String(key)
	if k.begins_with("apple_pie_cut_"):
		_round_cake(b, int(k.get_slice("_", 3)), true)
		return true
	if k.begins_with("cheesecake_cut_"):
		_round_cake(b, int(k.get_slice("_", 2)), false)
		return true
	match key:
		&"apple": _apple(b)
		&"apple_sliced": _apple_sliced(b)
		&"pie_shell": _pie_shell(b)
		&"pie_shell_fill": _pie_shell_fill(b)
		&"pie_tin": _tin(b, 0.15, 0.045, Color("b8bec6"))
		&"apple_pie": _round_cake(b, 6, true, false)
		&"pie_slice": _slice(b, true)
		&"cake_tin": _tin(b, 0.15, 0.06, Color("aeb5bd"))
		&"cheesecake": _round_cake(b, 6, false, false)
		&"cheesecake_slice": _slice(b, false)
		&"ice_cream_tub": _ice_tub(b)
		&"ice_cream_tub_fill": _ice_tub_fill(b)
		&"ice_cream": _scoop(b)
		&"sundae_bowl": _sundae_bowl(b)
		&"fudge": _jug(b, CHOC, Color("f2e3c4"))
		&"fudge_drizzle": _drizzle(b, CHOC)
		&"melt_puddle": _puddle(b)
		&"ice_cream_mug": _ice_cream_mug(b)
		&"affogato_fill": _affogato_fill(b)
		&"bread_slice": _bread_slice(b)
		&"waffle_batter": _batter_cup(b)
		&"waffle": _waffle(b)
		&"maple_syrup": _jug(b, Color("b8742a"), Color("f6e9c8"))
		&"syrup_pour": _drizzle(b, Color("c07a22"), 0.09)
		&"soup_surface": _surface(b, 0.205, Color("d8482e"), Color("f2efe4"))
		&"soup_bowl": _soup_bowl(b)
		&"soup_in_bowl": _soup_in_bowl(b)
		&"pot_raw": _pot_raw(b, 0.19)
		&"pan_raw": _pan_raw(b)
		&"cocoa_tin": _cocoa_tin(b)
		&"cocoa_surface": _surface(b, 0.125, Color("6e3c26"), Color("c79a74"))
		&"cocoa_fill": _cocoa_fill(b)
		&"shake_fill": _blend_fill(b, PINK)
		&"smoothie_fill": _blend_fill(b, Color("c8507a"))
		&"blend_raw": _blend_raw(b)
		&"shake_glass", &"milkshake": _shake_glass(b)
		&"smoothie_glass", &"smoothie": _smoothie_glass(b)
		&"parfait_glass": _parfait_glass(b)
		&"banana": _banana(b)
		&"berries": _berries_punnet(b)
		&"berry_layer": _layer(b, Color("8a2f6a"), Color("b0386e"), 0.026)
		&"berry_topping": _berry_topping(b)
		&"yogurt_pot": _yogurt_pot(b)
		&"yogurt_layer": _layer(b, Color("fbf8f2"), Color("ffffff"), 0.032)
		&"granola_bag": _granola_bag(b)
		&"granola_layer": _granola_layer(b)
		&"bagel": _bagel(b)
		&"cream_cheese": _cream_cheese(b)
		&"cream_cheese_smear": _smear(b)
		&"biscuits": _biscuits(b)
		_: return ModelsMenu2.build_food(key, b)   # hook: C2 (pizza parlor and bar)
	return true


# -----------------------------------------------------------------------------
# Fruit
# -----------------------------------------------------------------------------

static func _apple(b: MeshBuilder) -> void:
	b.sphere(Vector3(0, 0.08, 0), Vector3(0.09, 0.08, 0.09), Color("d8433a"), 1, Color("e8604a"), 0.03, 7)
	b.sphere(Vector3(0.04, 0.12, 0.03), Vector3(0.03, 0.02, 0.02), Color("f08a6a"))
	b.cyl(Vector3(0, 0.15, 0), 0.008, 0.04, Pal.STEM, 5)
	b.push_at(Vector3(0.02, 0.18, 0), 0.4, Vector3.ONE, 0.0, -0.6)
	b.box(Vector3(0.025, 0, 0), Vector3(0.05, 0.006, 0.025), Color("5c9a3a"), 0.003)
	b.pop()


static func _apple_sliced(b: MeshBuilder) -> void:
	# A fan of crescent wedges: cream flesh, a red skin edge.
	for k in 5:
		b.push_at(Vector3(-0.06 + k * 0.03, 0.0, (k % 2) * 0.02), -0.5 + k * 0.25)
		b.box(Vector3(0, 0.014, 0), Vector3(0.028, 0.028, 0.1), Color("f6ead0"), 0.006)
		b.box(Vector3(0.016, 0.014, 0), Vector3(0.008, 0.03, 0.1), Color("d8433a"), 0.003)
		b.pop()


static func _banana(b: MeshBuilder) -> void:
	for k in 6:
		var t := (k - 2.5) / 2.5
		b.push_at(Vector3(t * 0.1, 0.03 + absf(t) * 0.025, t * t * 0.03), -t * 0.4, Vector3.ONE, 0.0, t * 0.3)
		b.sphere(Vector3.ZERO, Vector3(0.028, 0.026, 0.03), Color("f2d04a"), 1)
		b.pop()
	b.sphere(Vector3(0.13, 0.065, 0.03), Vector3(0.012, 0.012, 0.012), Color("4a3a1c"))
	b.cyl(Vector3(-0.13, 0.06, 0.03), 0.01, 0.03, Color("8a7a2a"), 5)


static func _berry_cluster(b: MeshBuilder, center: Vector3, spread: float, n: int, seed_v: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_v
	for k in n:
		var a := rng.randf() * TAU
		var rr := rng.randf() * spread
		var red := k % 3 == 0
		var col := Color("d83a4a") if red else (Color("3a3a8a") if k % 3 == 1 else Color("6a2a6a"))
		b.sphere(center + Vector3(cos(a) * rr, rng.randf() * 0.012, sin(a) * rr), Vector3.ONE * (0.017 if red else 0.013), col, 0)


static func _berries_punnet(b: MeshBuilder) -> void:
	b.block(Vector3.ZERO, Vector3(0.15, 0.05, 0.11), Color("6a9a4a"), 0.01)
	b.block(Vector3(0, 0.0, 0), Vector3(0.152, 0.02, 0.112), Color("4f7f36"), 0.006)
	_berry_cluster(b, Vector3(0, 0.055, 0), 0.05, 14, 3)


static func _berry_topping(b: MeshBuilder) -> void:
	_berry_cluster(b, Vector3(0, 0.006, 0), 0.035, 7, 9)


# -----------------------------------------------------------------------------
# Pies and cakes
# -----------------------------------------------------------------------------

## A shallow metal tin (untinted under the pie).
static func _tin(b: MeshBuilder, r: float, h: float, col: Color) -> void:
	# Open-topped: a base and a sloping wall, so what's inside shows.
	b.cyl(Vector3.ZERO, r * 0.86, 0.006, col.darkened(0.1), 16)
	for k in 16:
		var a := TAU * k / 16.0
		b.push_at(Vector3(cos(a) * r * 0.93, 0.0, sin(a) * r * 0.93), -a + PI * 0.5, Vector3.ONE, -0.25)
		b.block(Vector3.ZERO, Vector3(r * 0.42, h, 0.006), col)
		b.pop()
	ModelsProps._tube(b, h - 0.006, r + 0.012, 0.008, 0.016, col.lightened(0.15), 16)


## A raw pastry case: a crimped rim round an empty hollow.
static func _pie_shell(b: MeshBuilder) -> void:
	_tin(b, 0.15, 0.045, Color("b8bec6"))
	b.cyl(Vector3(0, 0.006, 0), 0.13, 0.03, Color("f3e2bc"), 16, 0.0, Color("ead4a6"))
	_crimp(b, 0.142, 0.042, Color("f3dfb0"))


static func _pie_shell_fill(b: MeshBuilder) -> void:
	# Apple slices heaped in the shell (scaled up as it fills).
	b.cyl(Vector3(0, 0.03, 0), 0.125, 0.02, Color("f0d890"), 14, 0.0, Color("f6e4a8"))
	for k in 7:
		var a := TAU * k / 7.0
		b.push_at(Vector3(cos(a) * 0.07, 0.05, sin(a) * 0.07), -a)
		b.box(Vector3.ZERO, Vector3(0.05, 0.014, 0.022), Color("f6ead0"), 0.005)
		b.pop()


static func _crimp(b: MeshBuilder, r: float, y: float, col: Color) -> void:
	for k in 20:
		var a := TAU * k / 20.0
		b.sphere(Vector3(cos(a) * r, y, sin(a) * r), Vector3(0.022, 0.015, 0.022), col if k % 2 == 0 else col.darkened(0.06))


## A round pie (lattice top) or cheesecake with `n` of 6 slices left.
## `cut` draws the knife lines; a whole one shows no gaps.
static func _round_cake(b: MeshBuilder, n: int, pie: bool, cut := true) -> void:
	var r := 0.14
	var h := 0.05 if pie else 0.065
	var side := CRUST if pie else Color("fbf2dc")
	var top := Color("cf9450") if pie else Color("fff6e2")
	var fill := Color("f2d890") if pie else Color("fffaf0")
	for k in clampi(n, 0, 6):
		var a0 := TAU * k / 6.0 + (0.035 if cut else 0.0)
		var a1 := TAU * (k + 1) / 6.0 - (0.035 if cut else 0.0)
		_wedge(b, r, h, a0, a1, side, top, fill, 0.012 if pie else 0.0)
		if pie:
			# Lattice strips and a fat crimped rim over each slice.
			var am := (a0 + a1) * 0.5
			for j in 2:
				b.push_at(Vector3(cos(am) * r * (0.4 + j * 0.3), h + 0.018, sin(am) * r * (0.4 + j * 0.3)), -am + PI * 0.5)
				b.box(Vector3.ZERO, Vector3(0.018, 0.012, r * (0.45 + j * 0.25)), Color("fff4dc"), 0.004)
				b.pop()
			for j in 3:
				var aa := lerpf(a0, a1, (j + 0.5) / 3.0)
				b.sphere(Vector3(cos(aa) * (r - 0.01), h + 0.014, sin(aa) * (r - 0.01)), Vector3(0.02, 0.014, 0.02), CRUST_DARK.lightened(0.05 * (j % 2)))
		else:
			# Biscuit base under the cream filling.
			_wedge(b, r, 0.016, a0, a1, Color("d8a060"), Color("d8a060"), Color("c88a48"), 0.0)


## One wedge between angles a0 and a1, from the centre out to `r`.
static func _wedge(b: MeshBuilder, r: float, h: float, a0: float, a1: float, side: Color, top: Color, cut_face: Color, y0: float) -> void:
	var steps := 4
	var pts := PackedVector2Array([Vector2.ZERO])
	for i in steps + 1:
		var a := lerpf(a0, a1, float(i) / steps)
		pts.push_back(Vector2(cos(a), sin(a)) * r)
	# extrude() takes points in the XZ plane (x, z).
	b.extrude(pts, y0, y0 + h, side, top)
	# Cut faces show the filling.
	for a in [a0, a1]:
		b.push_at(Vector3(cos(a) * r * 0.5, y0 + h * 0.5, sin(a) * r * 0.5), -a)
		b.box(Vector3.ZERO, Vector3(r * 0.96, h * 0.7, 0.004), cut_face)
		b.pop()


## A single slice lying on a plate, point toward +X.
static func _slice(b: MeshBuilder, pie: bool) -> void:
	b.push_at(Vector3(-0.06, 0, 0))
	var r := 0.16
	var h := 0.05 if pie else 0.06
	if pie:
		_wedge(b, r, h, -0.4, 0.4, CRUST, CRUST_DARK, Color("f2d890"), 0.0)
		b.push_at(Vector3(r * 0.55, h + 0.004, 0), PI * 0.5)
		b.box(Vector3.ZERO, Vector3(0.016, 0.01, 0.1), Color("f6e6c4"), 0.003)
		b.pop()
		for j in 3:
			var aa := lerpf(-0.4, 0.4, (j + 0.5) / 3.0)
			b.sphere(Vector3(cos(aa) * (r - 0.012), h + 0.004, sin(aa) * (r - 0.012)), Vector3(0.022, 0.016, 0.022), CRUST_DARK)
	else:
		_wedge(b, r, 0.016, -0.4, 0.4, Color("d8a060"), Color("d8a060"), Color("c88a48"), 0.0)
		_wedge(b, r, h - 0.016, -0.4, 0.4, Color("fbf2dc"), Color("fff6e2"), Color("fffaf0"), 0.016)
	b.pop()


# -----------------------------------------------------------------------------
# Ice cream
# -----------------------------------------------------------------------------

static func _ice_tub(b: MeshBuilder) -> void:
	var paper := Color("f2ece0")
	b.cyl(Vector3.ZERO, 0.1, 0.01, paper.darkened(0.05), 14)
	ModelsProps._tube(b, 0.0, 0.11, 0.12, 0.01, paper, 14)
	ModelsProps._tube(b, 0.035, 0.113, 0.04, 0.008, Color("d84a6a"), 14)
	ModelsProps._tube(b, 0.115, 0.118, 0.012, 0.012, paper.darkened(0.05), 14)


static func _ice_tub_fill(b: MeshBuilder) -> void:
	# Vanilla with a pink ripple, sitting just under the rim (it sinks as
	# it is scooped).
	b.cyl(Vector3(0, 0.07, 0), 0.105, 0.04, VANILLA, 14, 0.0, VANILLA.lightened(0.2))
	for k in 3:
		var a := k * 2.1
		b.push_at(Vector3(cos(a) * 0.05, 0.111, sin(a) * 0.05), a)
		b.box(Vector3.ZERO, Vector3(0.06, 0.003, 0.016), PINK, 0.003)
		b.pop()
	b.sphere(Vector3(-0.03, 0.112, 0.02), Vector3(0.04, 0.012, 0.035), VANILLA.lightened(0.1))


## One round scoop with a little ridge where the scoop cut it.
static func _scoop(b: MeshBuilder) -> void:
	b.sphere(Vector3(0, 0.05, 0), Vector3(0.06, 0.052, 0.06), VANILLA, 1, VANILLA.lightened(0.25), 0.06, 4)
	b.cyl(Vector3(0, 0.006, 0), 0.062, 0.014, VANILLA.darkened(0.04), 12, 0.004)
	b.sphere(Vector3(0.02, 0.085, 0.015), Vector3(0.025, 0.012, 0.02), Color("fffaf0"))


static func _sundae_bowl(b: MeshBuilder) -> void:
	# A footed glass coupe.
	var g := Color("d8edf3")
	b.cyl(Vector3.ZERO, 0.05, 0.01, g, 12, 0.003)
	b.cyl(Vector3(0, 0.01, 0), 0.015, 0.025, g.darkened(0.05), 8)
	b.cyl(Vector3(0, 0.035, 0), 0.04, 0.035, g, 14, 0.0, Color(0, 0, 0, 0), 0.085)
	ModelsProps._tube(b, 0.068, 0.087, 0.012, 0.006, g.lightened(0.2), 14)


static func _drizzle(b: MeshBuilder, col: Color, r := 0.055) -> void:
	# Sauce poured over the top, running down the sides.
	b.sphere(Vector3(0, 0.0, 0), Vector3(r, 0.012, r), col, 1, col.lightened(0.15), 0.08, 2)
	for k in 5:
		var a := TAU * k / 5.0 + 0.3
		b.push_at(Vector3(cos(a) * r * 0.85, -0.018, sin(a) * r * 0.85), -a)
		b.box(Vector3.ZERO, Vector3(0.014, 0.04, 0.012), col, 0.005)
		b.pop()


static func _puddle(b: MeshBuilder) -> void:
	b.wavy_disc(Vector3.ZERO, 0.08, 0.004, VANILLA.lightened(0.05), 7, 0.25, 0.0, 3)


static func _ice_cream_mug(b: MeshBuilder) -> void:
	# A scoop sitting in an empty mug, peeking over the rim.
	b.sphere(Vector3(0, -0.02, 0), Vector3(0.055, 0.045, 0.055), VANILLA, 1, VANILLA.lightened(0.25), 0.05, 4)


static func _affogato_fill(b: MeshBuilder) -> void:
	# Espresso round a melting island of vanilla, poking out of the mug.
	b.cyl(Vector3.ZERO, 0.062, 0.006, Color("4a2a1a"), 12, 0.0, Color("6a3a20"))
	b.cyl(Vector3(0.006, 0.004, 0), 0.05, 0.005, Color("c89a6a"), 12)
	b.sphere(Vector3(0.006, 0.02, 0.0), Vector3(0.045, 0.038, 0.045), VANILLA, 1, VANILLA.lightened(0.2), 0.08, 5)
	b.sphere(Vector3(0.0, 0.05, -0.01), Vector3(0.016, 0.008, 0.014), Color("6a3a20"))


## A small jug of sauce or syrup.
static func _jug(b: MeshBuilder, col: Color, label: Color) -> void:
	b.cyl(Vector3.ZERO, 0.04, 0.08, Color("f4f1ea"), 10, 0.006, Color(0, 0, 0, 0), 0.034)
	b.cyl(Vector3(0, 0.02, 0), 0.042, 0.04, label, 10)
	b.cyl(Vector3(0, 0.08, 0), 0.034, 0.006, col, 10)
	b.push_at(Vector3(0.035, 0.075, 0), 0.0, Vector3.ONE, 0.0, -0.5)
	b.box(Vector3.ZERO, Vector3(0.03, 0.01, 0.022), Color("f4f1ea"), 0.004)
	b.pop()
	b.push_at(Vector3(-0.045, 0.045, 0), 0.0, Vector3.ONE, 0.0, 0.0)
	b.box(Vector3.ZERO, Vector3(0.012, 0.05, 0.012), Color("f4f1ea"), 0.004)
	b.pop()
	b.cyl(Vector3(0, 0.025, 0.041), 0.016, 0.003, col, 8, 0.0, Color(0, 0, 0, 0), -1.0, 0.0)


# -----------------------------------------------------------------------------
# Bread, waffles, bagels
# -----------------------------------------------------------------------------

## A slice of sandwich bread: square with a domed top, pale (toast colours it).
static func _bread_slice(b: MeshBuilder) -> void:
	var crumb := Color("fbf4e4")
	var crust := Color("f0dcb4")
	var pts := PackedVector2Array([Vector2(-0.06, 0.055), Vector2(0.06, 0.055), Vector2(0.06, -0.035)])
	for i in 7:
		var a := PI * i / 6.0
		pts.push_back(Vector2(cos(a) * 0.06, -0.035 - sin(a) * 0.03))
	pts.push_back(Vector2(-0.06, -0.035))
	b.extrude(pts, 0.0, 0.022, crust, crumb)


static func _batter_cup(b: MeshBuilder) -> void:
	b.cyl(Vector3.ZERO, 0.045, 0.09, Color("e8e4dc"), 10, 0.006, Color(0, 0, 0, 0), 0.052)
	b.cyl(Vector3(0, 0.08, 0), 0.049, 0.006, Color("f3dca0"), 10)
	b.box(Vector3(0, 0.045, 0.05), Vector3(0.05, 0.03, 0.004), Color("e2a43a"))


## A round waffle with its grid of deep pockets, pale until cooked.
static func _waffle(b: MeshBuilder) -> void:
	var c := Color("fbefd2")
	b.cyl(Vector3.ZERO, 0.11, 0.024, c, 16, 0.006, c.lightened(0.05))
	for i in 5:
		for j in 5:
			var x := (i - 2) * 0.038
			var z := (j - 2) * 0.038
			if Vector2(x, z).length() > 0.09:
				continue
			b.box(Vector3(x, 0.026, z), Vector3(0.024, 0.006, 0.024), c.darkened(0.22))
	for i in 6:
		var x2 := (i - 2.5) * 0.038
		b.box(Vector3(x2, 0.027, 0), Vector3(0.008, 0.008, 0.18 * sqrt(maxf(1.0 - pow(x2 / 0.11, 2.0), 0.0))), c)
		b.box(Vector3(0, 0.027, x2), Vector3(0.18 * sqrt(maxf(1.0 - pow(x2 / 0.11, 2.0), 0.0)), 0.008, 0.008), c)


static func _bagel(b: MeshBuilder) -> void:
	var c := Color("f6e2bc")
	for k in 12:
		var a := TAU * k / 12.0
		b.sphere(Vector3(cos(a) * 0.055, 0.028, sin(a) * 0.055), Vector3(0.04, 0.03, 0.04), c if k % 2 else c.lightened(0.04), 1)
	var rng := RandomNumberGenerator.new()
	rng.seed = 12
	for k in 12:
		var a2 := rng.randf() * TAU
		b.box(Vector3(cos(a2) * 0.055, 0.058, sin(a2) * 0.055), Vector3(0.008, 0.004, 0.005), Color("fdf8ec"))


static func _cream_cheese(b: MeshBuilder) -> void:
	b.cyl(Vector3.ZERO, 0.05, 0.05, Color("f6f1e4"), 12, 0.006)
	b.cyl(Vector3(0, 0.02, 0), 0.052, 0.022, Color("5b8fd6"), 12)
	b.cyl(Vector3(0, 0.05, 0), 0.054, 0.01, Color("e4ecf6"), 12, 0.004)


static func _smear(b: MeshBuilder) -> void:
	# A thick swirl of cream cheese over the top of the bagel ring.
	for k in 12:
		var a := TAU * k / 12.0
		b.sphere(Vector3(cos(a) * 0.055, 0.008, sin(a) * 0.055), Vector3(0.03, 0.016, 0.03), Color("fffdf6"), 1)


static func _biscuits(b: MeshBuilder) -> void:
	b.push_at(Vector3(0, 0.035, 0), 0.0, Vector3.ONE, 0.0, PI * 0.5)
	b.cyl(Vector3(0, -0.09, 0), 0.035, 0.18, Color("c83a3a"), 10, 0.006)
	b.cyl(Vector3(0, -0.095, 0), 0.032, 0.006, Color("d8a060"), 10)
	b.pop()
	b.box(Vector3(0, 0.035, 0.036), Vector3(0.08, 0.03, 0.004), Color("f6e9c8"))


# -----------------------------------------------------------------------------
# Soup, cocoa, blender drinks
# -----------------------------------------------------------------------------

## The surface of something in a pot or pan, with a swirl of cream.
static func _surface(b: MeshBuilder, r: float, col: Color, swirl: Color) -> void:
	b.cyl(Vector3(0, -0.06, 0), r, 0.06, col.darkened(0.1), 16, 0.0, col)
	# A curl of cream and a few bubbles.
	for k in 5:
		var a := k * 0.9
		var rr := r * (0.15 + k * 0.07)
		b.sphere(Vector3(cos(a) * rr, 0.002, sin(a) * rr), Vector3(r * 0.09, 0.004, r * 0.07), swirl)
	for k in 3:
		var a2 := 2.0 + k * 2.1
		b.sphere(Vector3(cos(a2) * r * 0.62, 0.003, sin(a2) * r * 0.62), Vector3(r * 0.05, 0.006, r * 0.05), col.lightened(0.2))


static func _soup_bowl(b: MeshBuilder) -> void:
	var c := Color("f4f1ea")
	b.cyl(Vector3.ZERO, 0.06, 0.015, c.darkened(0.06), 12, 0.004)
	b.cyl(Vector3(0, 0.015, 0), 0.075, 0.05, c, 14, 0.0, Color(0, 0, 0, 0), 0.12)
	ModelsProps._tube(b, 0.062, 0.13, 0.022, 0.014, Color("d24a3c"), 16)


static func _soup_in_bowl(b: MeshBuilder) -> void:
	b.cyl(Vector3(0, 0.064, 0), 0.118, 0.012, Color("d24a2e"), 14, 0.0, Color("e0583a"))
	b.push_at(Vector3(0.0, 0.077, 0.0), 0.5)
	b.box(Vector3.ZERO, Vector3(0.09, 0.004, 0.016), Color("f6efe0"), 0.004)
	b.pop()
	b.sphere(Vector3(-0.03, 0.078, 0.025), Vector3(0.022, 0.006, 0.022), Color("f6efe0"))
	for k in 4:
		var a := k * 1.7
		b.box(Vector3(cos(a) * 0.05, 0.078, sin(a) * 0.05), Vector3(0.014, 0.004, 0.01), Color("3f8f3a"))


static func _pot_raw(b: MeshBuilder, r: float) -> void:
	# Milk with tomatoes bobbing in it, before it heats.
	b.cyl(Vector3(0, -0.05, 0), r, 0.05, Color("f2ece0"), 16)
	for k in 3:
		var a := k * 2.1
		b.sphere(Vector3(cos(a) * r * 0.45, 0.01, sin(a) * r * 0.45), Vector3(0.06, 0.045, 0.06), Pal.TOMATO, 1)


static func _pan_raw(b: MeshBuilder) -> void:
	b.cyl(Vector3(0, -0.04, 0), 0.12, 0.04, Color("f4efe6"), 16)
	b.sphere(Vector3(0.02, 0.002, 0.0), Vector3(0.05, 0.01, 0.04), Color("6a3a24"))


static func _cocoa_tin(b: MeshBuilder) -> void:
	b.cyl(Vector3.ZERO, 0.045, 0.1, Color("6a3a24"), 10, 0.006)
	b.cyl(Vector3(0, 0.03, 0), 0.047, 0.045, Color("e8c88a"), 10)
	b.cyl(Vector3(0, 0.1, 0), 0.047, 0.014, Color("c83a3a"), 10, 0.004)


static func _cocoa_fill(b: MeshBuilder) -> void:
	b.cyl(Vector3.ZERO, 0.062, 0.006, Color("5a2e1c"), 12, 0.0, Color("6e3c26"))
	# Two little marshmallows.
	b.box(Vector3(0.018, 0.01, 0.01), Vector3(0.022, 0.018, 0.022), Color("fbf6ee"), 0.005)
	b.box(Vector3(-0.015, 0.009, -0.012), Vector3(0.02, 0.016, 0.02), Color("f8e6ee"), 0.005)


## A blended drink in the blender jug (sinks as it is poured).
static func _blend_fill(b: MeshBuilder, col: Color) -> void:
	b.cyl(Vector3(0, 0.0, 0), 0.085, 0.22, col.darkened(0.08), 12, 0.0, col.lightened(0.1))
	b.sphere(Vector3(0, 0.222, 0), Vector3(0.07, 0.01, 0.07), col.lightened(0.25))


## Chunks waiting to be blended.
static func _blend_raw(b: MeshBuilder) -> void:
	b.cyl(Vector3(0, 0.0, 0), 0.085, 0.07, Color("f6f2ea"), 12)
	_berry_cluster(b, Vector3(0, 0.08, 0), 0.05, 6, 4)
	b.sphere(Vector3(-0.03, 0.09, 0.02), Vector3(0.04, 0.035, 0.04), VANILLA)
	b.box(Vector3(0.03, 0.09, -0.02), Vector3(0.05, 0.03, 0.03), Color("f2d04a"), 0.008)


## Thick shake in a tall glass with whipped cream, a cherry and a straw.
static func _shake_glass(b: MeshBuilder) -> void:
	var g := Color("d8edf3")
	b.cyl(Vector3.ZERO, 0.05, 0.012, g, 12, 0.004)
	b.cyl(Vector3(0, 0.012, 0), 0.016, 0.03, g.darkened(0.05), 8)
	b.cyl(Vector3(0, 0.042, 0), 0.045, 0.12, PINK, 14, 0.0, PINK.lightened(0.1), 0.068)
	ModelsProps._tube(b, 0.16, 0.07, 0.012, 0.005, g.lightened(0.2), 14)
	for k in 4:
		var a := TAU * k / 4.0
		b.sphere(Vector3(cos(a) * 0.03, 0.18, sin(a) * 0.03), Vector3(0.032, 0.026, 0.032), Color("fffaf2"), 1)
	b.sphere(Vector3(0, 0.205, 0), Vector3(0.028, 0.028, 0.028), Color("fffaf2"), 1)
	b.sphere(Vector3(0.0, 0.24, 0.0), Vector3(0.016, 0.016, 0.016), Color("d81a2a"))
	b.push_at(Vector3(-0.025, 0.14, 0), 0.0, Vector3.ONE, 0.0, 0.25)
	for k in 3:
		b.cyl(Vector3(0, k * 0.045, 0), 0.008, 0.045, Color("2a8acf") if k % 2 == 0 else Color("fafafa"), 6)
	b.pop()


static func _smoothie_glass(b: MeshBuilder) -> void:
	var g := Color("d8edf3")
	var col := Color("c8507a")
	b.cyl(Vector3.ZERO, 0.06, 0.02, g.lightened(0.15), 12, 0.006)
	b.cyl(Vector3(0, 0.02, 0), 0.062, 0.12, col, 12, 0.0, col.lightened(0.15))
	ModelsProps._tube(b, 0.14, 0.066, 0.02, 0.005, g)
	# A strawberry on the rim and a straw.
	b.sphere(Vector3(0.055, 0.16, 0.03), Vector3(0.022, 0.026, 0.022), Color("d83a4a"))
	b.cyl(Vector3(0.055, 0.183, 0.03), 0.012, 0.008, Color("4f8f3a"), 6)
	b.push_at(Vector3(-0.015, 0.06, -0.01), 0.0, Vector3.ONE, 0.0, 0.2)
	b.cyl(Vector3.ZERO, 0.009, 0.16, Color("f2d04a"), 6)
	b.pop()


## A tall clear glass: the parfait's layers show through (DishPlating draws
## each content's "glass" layer inside, bottom up).
static func _parfait_glass(b: MeshBuilder) -> void:
	# Clear sides (only the foot, a rim and a highlight are solid) so the
	# layers show.
	var g := Color("d8edf3")
	b.cyl(Vector3.ZERO, 0.052, 0.014, g, 12, 0.004)
	b.cyl(Vector3(0, 0.014, 0), 0.062, 0.004, g.lightened(0.2), 12)
	ModelsProps._tube(b, 0.14, 0.068, 0.01, 0.004, g.lightened(0.1), 14)
	for k in 3:
		var a := TAU * k / 3.0 + 0.5
		b.box(Vector3(cos(a) * 0.066, 0.078, sin(a) * 0.066), Vector3(0.006, 0.124, 0.006), g.lightened(0.15))


## One layer inside a parfait glass, starting at its foot.
static func _layer(b: MeshBuilder, col: Color, top: Color, h: float) -> void:
	b.cyl(Vector3(0, 0.018, 0), 0.063, h, col, 12, 0.0, top)


static func _granola_layer(b: MeshBuilder) -> void:
	b.cyl(Vector3(0, 0.018, 0), 0.063, 0.018, Color("c8964a"), 12, 0.0, Color("d8a85a"))
	var rng := RandomNumberGenerator.new()
	rng.seed = 21
	for k in 9:
		var a := rng.randf() * TAU
		var rr := rng.randf() * 0.045
		b.box(Vector3(cos(a) * rr, 0.038, sin(a) * rr), Vector3(0.016, 0.01, 0.012), Color("b07a36").lightened(rng.randf() * 0.2), 0.003)


static func _yogurt_pot(b: MeshBuilder) -> void:
	b.cyl(Vector3.ZERO, 0.042, 0.075, Color("fbf8f2"), 10, 0.006, Color(0, 0, 0, 0), 0.048)
	b.cyl(Vector3(0, 0.025, 0), 0.046, 0.03, Color("7ab0e0"), 10)
	b.cyl(Vector3(0, 0.075, 0), 0.05, 0.006, Color("d8dee6"), 10)


static func _granola_bag(b: MeshBuilder) -> void:
	b.block(Vector3.ZERO, Vector3(0.11, 0.14, 0.07), Color("c8a46a"), 0.02)
	b.block(Vector3(0, 0.04, 0.0), Vector3(0.114, 0.05, 0.074), Color("5c8a3a"))
	b.block(Vector3(0, 0.14, 0), Vector3(0.1, 0.02, 0.03), Color("b8945a"), 0.006)
