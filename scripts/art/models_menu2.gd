class_name ModelsMenu2
## Food, drink glasses and appliances for the Pizza Parlor and Bar & Grill
## cookbooks (package C2, docs/dev/MENUS.md, "Pizza Parlor and Bar"). Same rules
## as ModelsFood2: food is about 0.25 m, rests on y = 0, chunky and saturated;
## anything that cooks is modelled pale so the cook colour can be multiplied in.
## Appliances are 1 x 1 m, working face toward +Z, worktop at ModelsKitchen.H.

const H := ModelsKitchen.H
const STEEL := Color("c9cfd6")
const GLASS := Color("d8edf3")
const ICE := Color("d4f0ff")


## Appliances (the catalog and the kitchen). Foods and glasses are built by
## build_food, which ModelsFood2 falls through to, so they get the food
## material like every other dish.
static func build(key: StringName, b: MeshBuilder) -> bool:
	match key:
		&"pasta_pot": _pasta_pot(b)
		&"pasta_basket": _pasta_basket(b)
		&"dough_board": _dough_board(b)
		&"rolling_pin": _rolling_pin(b)
		&"batter_station": _batter_station(b)
		&"batter_whisk": _batter_whisk(b)
		&"cocktail_shaker": _cocktail_shaker(b)
		&"shaker_tin": _shaker_tin(b)
		&"shaker_raw": _shaker_raw(b)
		&"chiller": _chiller(b)
		&"broiler": _broiler(b)
		&"broiler_glow": _broiler_glow(b)
		&"ale_tap": _ale_tap(b)
		_: return false
	return true


## Foods, drinks and their glasses.
static func build_food(key: StringName, b: MeshBuilder) -> bool:
	var k := String(key)
	if k.begins_with("pizza_cut_"):
		_pizza(b, int(k.get_slice("_", 2)), true)
		return true
	if k.begins_with("brownie_cut_"):
		_brownie_pieces(b, int(k.get_slice("_", 2)))
		return true
	match key:
		# --- Pizza Parlor food
		&"ciabatta_slice": _ciabatta_slice(b, Vector3.ZERO, 0.0)
		&"ciabatta_pair": _ciabatta_pair(b)
		&"garlic_butter": _garlic_butter(b)
		&"garlic_spread": _garlic_spread(b)
		&"roma_tomato": _roma(b)
		&"tomato_diced": _tomato_cubes(b, Vector3.ZERO, 0.06, 13, 4)
		&"tomato_pile": _tomato_pile(b)
		&"basil_bunch": _basil_bunch(b)
		&"basil_leaves": _basil_leaves(b)
		&"spaghetti_nest": _spaghetti_nest(b)
		&"pasta_sauce": _pasta_sauce(b)
		&"cheese_sprinkle": _cheese_sprinkle(b)
		&"calzone_base": _calzone_base(b)
		&"calzone_base_fill": _calzone_base_fill(b)
		&"calzone_open": _calzone_open(b)
		&"calzone": _calzone(b)
		&"pizza_pan": _pizza_pan(b)
		&"pizza_tray": _pizza_tray(b)
		&"pizza_tray_fill": _pizza_tray_fill(b)
		&"pizza_pie": _pizza(b, 6, false)
		&"pizza_slice": _pizza_slice(b)
		&"gelato_tub_fill": _tub_fill(b, Color("b8d8a0"), Color("e8f4d8"), Color("6f9a4a"))
		&"gelato_scoop": _scoop(b, Color("b8d8a0"), Color("6f9a4a"))
		&"gelato_cup": _gelato_cup(b)
		&"ladyfingers": _ladyfingers(b)
		&"mascarpone_tub": _mascarpone_tub(b)
		&"cocoa_shaker": _cocoa_shaker(b)
		&"tira_sponge": _tira_sponge(b)
		&"tira_cream": _tira_cream(b)
		&"tira_cocoa": _tira_cocoa(b)
		&"lemon": _lemon(b)
		&"sugar_bag": _sugar_bag(b)
		&"lemonade_fill": _shaker_fill(b, Color("f8e04a"), 5)
		&"lemonade_glass": _lemonade_glass(b)
		# --- Bar drinks and food
		&"ale_keg": _ale_keg(b)
		&"ale_fill": _ale_fill(b)
		&"ale_stein": _ale_stein(b, 4)
		&"ale_stein_3": _ale_stein(b, 3)
		&"ale_stein_2": _ale_stein(b, 2)
		&"ale_stein_1": _ale_stein(b, 1)
		&"rum_bottle": _rum_bottle(b)
		&"lime": _lime(b)
		&"mint_sprig": _mint_sprig(b, Vector3.ZERO, 0.0)
		&"orange": _orange(b)
		&"cherries": _cherries(b)
		&"fizz_fill": _shaker_fill(b, Color("a8e6a0"), 3)
		&"sunset_fill": _shaker_fill(b, Color("f08a3a"), 4)
		&"fizz_glass": _fizz_glass(b)
		&"sunset_glass": _sunset_glass(b)
		&"chips_pile": _chips(b, 7, 0.08)
		&"nacho_chips": _chips(b, 15, 0.13)
		&"cheese_shreds": _shreds(b, 0.075, 26, 1)
		&"nacho_cheese_layer": _shreds(b, 0.12, 36, 2)
		&"jalapeno": _jalapeno(b)
		&"jalapeno_sliced": _jalapeno_rings(b, 3, 0.05)
		&"jalapeno_rings": _jalapeno_rings(b, 6, 0.1)
		&"onion": _onion(b)
		&"onion_sliced": _onion_sliced(b)
		&"onion_rings": _onion_rings(b)
		&"sausage": _sausage(b)
		&"corn_dog": _corn_dog(b)
		&"vanilla_tub_fill": _tub_fill(b, Color("f3dca0"), Color("fff0c8"), Color("6a4a2a"))
		&"vanilla_scoop": _scoop(b, Color("f3dca0"), Color("6a4a2a"))
		&"fried_scoop": _fried_scoop(b)
		&"brownie_tin": _brownie_tin(b)
		&"brownie_tray": _brownie_pieces(b, 6, true)
		&"brownie_slice": _brownie_slice(b)
		_: return false
	return true


# -----------------------------------------------------------------------------
# Little helpers
# -----------------------------------------------------------------------------

static func _rng(s: int) -> RandomNumberGenerator:
	var r := RandomNumberGenerator.new()
	r.seed = s
	return r


## A ring of `n` fat blobs: onion rings, a nest of pasta.
static func _ring(b: MeshBuilder, c: Vector3, rr: float, tube: float, col: Color, n := 12, squash := 1.0) -> void:
	for k in n:
		var a := TAU * k / n
		b.sphere(c + Vector3(cos(a) * rr, 0, sin(a) * rr), Vector3(tube, tube * squash, tube), col if k % 2 == 0 else col.darkened(0.04), 1)


## A pile of little cubes.
static func _tomato_cubes(b: MeshBuilder, c: Vector3, spread: float, n: int, seed_v: int) -> void:
	var rng := _rng(seed_v)
	for k in n:
		var a := rng.randf() * TAU
		var rr := rng.randf() * spread
		var col := Color("d9382c").lightened(rng.randf() * 0.12)
		b.push_at(c + Vector3(cos(a) * rr, 0.011 + (k / 6) * 0.016, sin(a) * rr), rng.randf() * TAU)
		b.box(Vector3.ZERO, Vector3(0.026, 0.02, 0.026), col, 0.004)
		b.pop()


## A tall straight tumbler: walls, a foot, a highlight.
static func _tumbler(b: MeshBuilder, r: float, h: float, liquid_h: float, liquid: Color, top: Color) -> void:
	b.cyl(Vector3.ZERO, r - 0.004, 0.018, GLASS.lightened(0.15), 12, 0.005)
	b.cyl(Vector3(0, 0.018, 0), r - 0.002, liquid_h, liquid, 12, 0.0, top)
	ModelsProps._tube(b, 0.018 + liquid_h, r, h - 0.018 - liquid_h, 0.005, GLASS)
	b.box(Vector3(-r * 0.35, 0.018 + liquid_h * 0.5, r + 0.001), Vector3(0.01, liquid_h * 0.7, 0.004), liquid.lightened(0.25))


static func _ice_cubes(b: MeshBuilder, y: float, n: int, spread: float) -> void:
	for k in n:
		var a := TAU * k / maxi(n, 1) + 0.4
		b.push_at(Vector3(cos(a) * spread, y, sin(a) * spread), a, Vector3.ONE, 0.25, 0.15)
		b.box(Vector3.ZERO, Vector3(0.03, 0.028, 0.03), ICE, 0.004)
		b.pop()


static func _wheel(b: MeshBuilder, at: Vector3, yaw: float, r: float, rind: Color, flesh: Color) -> void:
	b.push_at(at, yaw, Vector3.ONE, PI * 0.5)
	b.cyl(Vector3(0, -0.006, 0), r, 0.012, rind, 10, 0.0, flesh)
	b.cyl(Vector3(0, -0.004, 0), r * 0.82, 0.012, flesh, 10, 0.0, flesh.lightened(0.15))
	b.pop()


static func _straw(b: MeshBuilder, at: Vector3, h: float, tilt: float, a: Color, c: Color) -> void:
	b.push_at(at, 0.0, Vector3.ONE, 0.0, tilt)
	for k in int(h / 0.04):
		b.cyl(Vector3(0, k * 0.04, 0), 0.008, 0.04, a if k % 2 == 0 else c, 6)
	b.pop()


# -----------------------------------------------------------------------------
# Garlic bread and bruschetta
# -----------------------------------------------------------------------------

## One broad, flat slice of rustic bread (pale: toasting colours it).
static func _ciabatta_slice(b: MeshBuilder, at: Vector3, yaw: float) -> void:
	var crust := Color("f2dcae")
	var crumb := Color("fbf2dc")
	b.push_at(at, yaw)
	b.sphere(Vector3(0, 0.017, 0), Vector3(0.112, 0.019, 0.074), crust, 1, Color(0, 0, 0, 0), 0.05, 3)
	b.sphere(Vector3(0, 0.027, 0), Vector3(0.097, 0.009, 0.06), crumb, 1)
	for hole in [Vector2(-0.05, 0.012), Vector2(0.02, -0.022), Vector2(0.06, 0.02), Vector2(-0.015, 0.03), Vector2(0.03, 0.012)]:
		b.sphere(Vector3(hole.x, 0.035, hole.y), Vector3(0.009, 0.003, 0.007), crust.darkened(0.1))
	b.pop()


static func _ciabatta_pair(b: MeshBuilder) -> void:
	_ciabatta_slice(b, Vector3(-0.055, 0.0, 0.035), 0.12)
	_ciabatta_slice(b, Vector3(0.055, 0.02, -0.035), -0.18)


static func _garlic_butter(b: MeshBuilder) -> void:
	b.cyl(Vector3.ZERO, 0.046, 0.045, Color("f4f1ea"), 10, 0.006, Color(0, 0, 0, 0), 0.052)
	b.cyl(Vector3(0, 0.042, 0), 0.05, 0.012, Color("f6e27a"), 10, 0.004, Color("fff0a0"))
	for k in 5:
		var a := k * 1.3
		b.box(Vector3(cos(a) * 0.026, 0.056, sin(a) * 0.026), Vector3(0.012, 0.005, 0.008), Color("3f8f3a"))
	b.box(Vector3(0, 0.025, 0.05), Vector3(0.05, 0.02, 0.004), Color("5aa83a"))


## Melted garlic butter over both slices of the pair.
static func _garlic_spread(b: MeshBuilder) -> void:
	for p in [Vector3(-0.055, 0.0, 0.035), Vector3(0.055, 0.02, -0.035)]:
		b.sphere(p + Vector3(0, 0.006, 0), Vector3(0.082, 0.005, 0.05), Color("fbe88a"), 1, Color("fff4b0"))
		for k in 6:
			var a: float = k * 1.1 + p.x * 20.0
			b.box(p + Vector3(cos(a) * 0.04, 0.012, sin(a) * 0.026), Vector3(0.014, 0.004, 0.008), Color("3f9a3a"))


static func _roma(b: MeshBuilder) -> void:
	b.sphere(Vector3(0, 0.05, 0), Vector3(0.045, 0.05, 0.07), Color("d9382c"), 1, Color("ee5a48"), 0.02, 3)
	b.sphere(Vector3(0.015, 0.075, 0.03), Vector3(0.014, 0.01, 0.02), Color("f58a78"))
	b.cyl(Vector3(0, 0.095, -0.01), 0.022, 0.012, Color("3f8f3a"), 5)


## The plated diced tomato: a heap on each slice.
static func _tomato_pile(b: MeshBuilder) -> void:
	_tomato_cubes(b, Vector3(-0.055, 0.0, 0.035), 0.04, 8, 7)
	_tomato_cubes(b, Vector3(0.055, 0.02, -0.035), 0.04, 8, 9)


static func _leaf(b: MeshBuilder, at: Vector3, yaw: float, size: float, tilt := 0.0) -> void:
	b.push_at(at, yaw, Vector3.ONE, tilt)
	b.sphere(Vector3.ZERO, Vector3(size * 0.55, size * 0.1, size), Color("3f9a3a"), 1, Color("5cb84a"), 0.08, 2)
	b.box(Vector3(0, size * 0.1, 0), Vector3(size * 0.06, size * 0.03, size * 1.5), Color("2f7a2c"))
	b.pop()


static func _basil_bunch(b: MeshBuilder) -> void:
	for k in 5:
		var a := TAU * k / 5.0
		_leaf(b, Vector3(cos(a) * 0.035, 0.05 + (k % 2) * 0.02, sin(a) * 0.035), -a + PI * 0.5, 0.05, 0.5)
	b.cyl(Vector3(0, 0.0, 0), 0.012, 0.05, Color("6aa83a"), 6)
	b.cyl(Vector3(0, 0.02, 0), 0.016, 0.012, Color("e8c060"), 6)


static func _basil_leaves(b: MeshBuilder) -> void:
	_leaf(b, Vector3(0.05, 0.05, -0.03), 0.4, 0.04)
	_leaf(b, Vector3(0.075, 0.05, -0.01), -0.7, 0.036)
	_leaf(b, Vector3(-0.055, 0.03, 0.04), 1.2, 0.036)


# -----------------------------------------------------------------------------
# Spaghetti
# -----------------------------------------------------------------------------

## A nest of pasta (pale: boiling colours it): loops of long strands piled up.
static func _spaghetti_nest(b: MeshBuilder) -> void:
	var col := Color("f2e0a0")
	for ring_i in 4:
		var rr := 0.03 + ring_i * 0.026
		var n := 9 + ring_i * 3
		for k in n:
			var a := TAU * k / n + ring_i * 0.5
			var y := 0.016 + (3 - ring_i) * 0.006 + (k % 3) * 0.01
			b.push_at(Vector3(cos(a) * rr, y, sin(a) * rr), -a + PI * 0.5 + (k % 2) * 0.35)
			b.box(Vector3.ZERO, Vector3(0.062 + ring_i * 0.008, 0.015, 0.017), col if k % 3 else col.darkened(0.05), 0.005)
			b.pop()
	b.sphere(Vector3(0, 0.042, 0), Vector3(0.05, 0.022, 0.05), col.lightened(0.04), 1, Color(0, 0, 0, 0), 0.1, 2)


static func _pasta_sauce(b: MeshBuilder) -> void:
	b.sphere(Vector3(0, 0.012, 0), Vector3(0.062, 0.024, 0.062), Color("d6382c"), 2, Color("ea5a44"), 0.06, 4)
	for k in 4:
		var a := k * 1.6 + 0.5
		b.sphere(Vector3(cos(a) * 0.05, 0.004, sin(a) * 0.05), Vector3(0.02, 0.01, 0.015), Color("d6382c"))
	b.box(Vector3(0.012, 0.03, -0.01), Vector3(0.018, 0.004, 0.01), Color("3f9a3a"))


static func _cheese_sprinkle(b: MeshBuilder) -> void:
	var rng := _rng(5)
	for k in 14:
		var a := rng.randf() * TAU
		var rr := rng.randf() * 0.06
		b.box(Vector3(cos(a) * rr, 0.012 + rng.randf() * 0.012, sin(a) * rr), Vector3(0.016, 0.005, 0.006), Color("fff0b8"))


# -----------------------------------------------------------------------------
# Calzone and pizza by the slice
# -----------------------------------------------------------------------------

static func _calzone_base(b: MeshBuilder) -> void:
	b.cyl(Vector3.ZERO, 0.135, 0.016, Color("f6efd8"), 14, 0.006)
	b.cyl(Vector3(0, 0.016, 0), 0.135, 0.004, Color("fbf6e6"), 14, 0.003, Color(0, 0, 0, 0), 0.12)


## The toppings, drawn flat on half of the round (scaled up as they go on).
static func _calzone_base_fill(b: MeshBuilder) -> void:
	var rng := _rng(21)
	for k in 14:
		var rr := rng.randf() * 0.09
		var a := rng.randf() * PI - PI * 0.5
		b.box(Vector3(cos(a) * rr - 0.01, 0.026, sin(a) * rr), Vector3(0.026, 0.008, 0.01), Color("ffe58a"), 0.002)
	for k in 4:
		var a2 := k * 1.4 - 2.2
		b.cyl(Vector3(cos(a2) * 0.06 - 0.02, 0.026, sin(a2) * 0.06), 0.022, 0.008, Color("c0453a"), 8)


## A round with the filling on one half, ready to fold over.
static func _calzone_open(b: MeshBuilder) -> void:
	_calzone_base(b)
	_calzone_base_fill(b)
	b.sphere(Vector3(-0.04, 0.03, 0), Vector3(0.06, 0.016, 0.1), Color("ffe58a"), 1, Color(0, 0, 0, 0), 0.1, 3)


## The folded half-moon with a crimped edge (pale: baking colours it).
static func _calzone(b: MeshBuilder) -> void:
	var col := Color("f8e8bc")
	var pts := PackedVector2Array()
	for i in 17:
		var a := PI * i / 16.0
		pts.push_back(Vector2(cos(a) * 0.14, -sin(a) * 0.1))
	b.extrude(pts, 0.0, 0.03, col, col.lightened(0.04))
	b.sphere(Vector3(0, 0.035, -0.04), Vector3(0.1, 0.02, 0.05), col.lightened(0.03), 1, Color(0, 0, 0, 0), 0.04, 5)
	for i in 15:
		var a2 := PI * (i + 0.5) / 15.0
		b.sphere(Vector3(cos(a2) * 0.142, 0.018, -sin(a2) * 0.102), Vector3(0.013, 0.014, 0.013), col.darkened(0.06))
	for k in 4:
		b.sphere(Vector3(-0.0 + (k - 1.5) * 0.045, 0.012, 0.0), Vector3(0.016, 0.012, 0.01), col.darkened(0.06))
	for k in 3:
		b.box(Vector3(-0.04 + k * 0.04, 0.056, -0.05), Vector3(0.026, 0.004, 0.006), col.darkened(0.2))


static func _pizza_pan(b: MeshBuilder) -> void:
	var steel := Color("b8bec6")
	b.cyl(Vector3.ZERO, 0.19, 0.008, steel.darkened(0.1), 16, 0.003)
	ModelsProps._tube(b, 0.0, 0.2, 0.028, 0.012, steel, 16)
	ModelsProps._tube(b, 0.026, 0.205, 0.008, 0.016, steel.lightened(0.15), 16)
	b.box(Vector3(0.21, 0.02, 0), Vector3(0.05, 0.012, 0.03), Pal.CHARCOAL, 0.004)


## A raw base lying in its pan.
static func _pizza_tray(b: MeshBuilder) -> void:
	_pizza_pan(b)
	b.cyl(Vector3(0, 0.008, 0), 0.17, 0.014, Color("f6efd8"), 16, 0.005)
	b.cyl(Vector3(0, 0.022, 0), 0.17, 0.004, Color("fbf6e6"), 16, 0.003, Color(0, 0, 0, 0), 0.152)


## Sauce, cheese and pepperoni going on (it rises as it fills).
static func _pizza_tray_fill(b: MeshBuilder) -> void:
	b.cyl(Vector3(0, 0.024, 0), 0.15, 0.006, Color("e84a3a"), 16)
	_cheese_patches(b, 0.03, 0.13, 10, 11)
	for k in 7:
		var a := TAU * k / 7.0 + 0.3
		var rr := 0.095 if k > 0 else 0.0
		b.cyl(Vector3(cos(a) * rr, 0.036, sin(a) * rr), 0.027, 0.006, Color("c0453a"), 9)


static func _cheese_patches(b: MeshBuilder, y: float, spread: float, n: int, seed_v: int) -> void:
	var rng := _rng(seed_v)
	for k in n:
		var a := rng.randf() * TAU
		var rr := rng.randf_range(0.0, spread)
		b.cyl(Vector3(cos(a) * rr, y, sin(a) * rr), rng.randf_range(0.035, 0.055), 0.004 + k * 0.0004, Color("fff0b0"), 7)


## The whole pizza, or `n` of its six wedges (cut: gaps show the knife lines).
## Pale and neutral like the plated pizza: the bake colour multiplies in.
static func _pizza(b: MeshBuilder, n: int, cut: bool) -> void:
	var r := 0.16
	for k in clampi(n, 0, 6):
		var a0 := TAU * k / 6.0 + (0.05 if cut else 0.0)
		var a1 := TAU * (k + 1) / 6.0 - (0.05 if cut else 0.0)
		ModelsFood2._wedge(b, r, 0.03, a0, a1, Color("f6e4b8"), Color("f6805a"), Color("f2dca8"), 0.0)
		var am := (a0 + a1) * 0.5
		b.push_at(Vector3(cos(am) * r * 0.55, 0.03, sin(am) * r * 0.55), -am)
		b.cyl(Vector3.ZERO, 0.052, 0.004, Color("fff0b0"), 7)
		b.cyl(Vector3(-0.03, 0.0, 0.028), 0.036, 0.005, Color("fff0b0"), 7)
		b.cyl(Vector3(0.0, 0.004, -0.008), 0.026, 0.006, Color("e2715e"), 9)
		b.cyl(Vector3(-0.06, 0.004, 0.04), 0.022, 0.006, Color("e2715e"), 9)
		b.pop()
		for j in 3:
			var aa := lerpf(a0, a1, (j + 0.5) / 3.0)
			b.sphere(Vector3(cos(aa) * (r - 0.006), 0.026, sin(aa) * (r - 0.006)), Vector3(0.018, 0.014, 0.018), Color("f6e4b8").darkened(0.04 * (j % 2)))


static func _pizza_slice(b: MeshBuilder) -> void:
	b.push_at(Vector3(-0.06, 0, 0), 0.0, Vector3.ONE * 1.25)
	var r := 0.17
	ModelsFood2._wedge(b, r, 0.03, -0.4, 0.4, Color("f6e4b8"), Color("f6805a"), Color("f2dca8"), 0.0)
	b.cyl(Vector3(r * 0.55, 0.03, 0.0), 0.05, 0.004, Color("fff0b0"), 7)
	b.cyl(Vector3(r * 0.4, 0.03, 0.045), 0.034, 0.005, Color("fff0b0"), 7)
	b.cyl(Vector3(r * 0.62, 0.034, -0.01), 0.027, 0.006, Color("e2715e"), 9)
	b.cyl(Vector3(r * 0.38, 0.034, 0.045), 0.022, 0.006, Color("e2715e"), 9)
	for j in 3:
		var aa := lerpf(-0.4, 0.4, (j + 0.5) / 3.0)
		b.sphere(Vector3(cos(aa) * (r - 0.006), 0.026, sin(aa) * (r - 0.006)), Vector3(0.019, 0.015, 0.019), Color("f6e4b8").darkened(0.04 * (j % 2)))
	b.pop()


# -----------------------------------------------------------------------------
# Ice cream tubs and scoops (gelato, vanilla)
# -----------------------------------------------------------------------------

static func _tub_fill(b: MeshBuilder, col: Color, top: Color, fleck: Color) -> void:
	b.cyl(Vector3(0, 0.07, 0), 0.105, 0.04, col, 14, 0.0, top)
	for k in 5:
		var a := k * 1.3
		b.box(Vector3(cos(a) * 0.05, 0.112, sin(a) * 0.05), Vector3(0.014, 0.003, 0.01), fleck)
	b.sphere(Vector3(-0.03, 0.112, 0.02), Vector3(0.04, 0.012, 0.035), top)


static func _scoop(b: MeshBuilder, col: Color, fleck: Color) -> void:
	b.sphere(Vector3(0, 0.05, 0), Vector3(0.06, 0.052, 0.06), col, 1, col.lightened(0.25), 0.06, 4)
	b.cyl(Vector3(0, 0.006, 0), 0.062, 0.014, col.darkened(0.04), 12, 0.004)
	b.sphere(Vector3(0.02, 0.085, 0.015), Vector3(0.025, 0.012, 0.02), col.lightened(0.3))
	for k in 5:
		var a := k * 1.7 + 0.3
		b.box(Vector3(cos(a) * 0.045, 0.045 + (k % 3) * 0.012, sin(a) * 0.045), Vector3(0.01, 0.006, 0.008), fleck)


## A wide tulip cup for a scoop of gelato.
static func _gelato_cup(b: MeshBuilder) -> void:
	var white := Color("f6f3ec")
	b.cyl(Vector3.ZERO, 0.055, 0.008, white.darkened(0.08), 12, 0.003)
	b.cyl(Vector3(0, 0.008, 0), 0.022, 0.024, white, 8)
	b.cyl(Vector3(0, 0.032, 0), 0.045, 0.05, Color("e8708a"), 12, 0.003, Color(0, 0, 0, 0), 0.098)
	ModelsProps._tube(b, 0.07, 0.1, 0.014, 0.01, white, 14)
	b.box(Vector3(0.0, 0.052, 0.082), Vector3(0.1, 0.012, 0.004), Color("fbe8ee"))


# -----------------------------------------------------------------------------
# Tiramisu
# -----------------------------------------------------------------------------

static func _ladyfingers(b: MeshBuilder) -> void:
	var col := Color("e6c27a")
	for k in 4:
		b.push_at(Vector3(0, 0.02 + (k / 2) * 0.034, -0.03 + (k % 2) * 0.06), 0.0)
		b.box(Vector3.ZERO, Vector3(0.15, 0.03, 0.05), col, 0.012, Color("f2dca4"))
		b.pop()
	b.box(Vector3(0, 0.07, 0.0), Vector3(0.16, 0.006, 0.014), Color("f4f1ea"))


static func _mascarpone_tub(b: MeshBuilder) -> void:
	b.cyl(Vector3.ZERO, 0.046, 0.06, Color("fbf8f2"), 10, 0.006, Color(0, 0, 0, 0), 0.052)
	b.cyl(Vector3(0, 0.0, 0), 0.047, 0.026, Color("c8a050"), 10)
	b.cyl(Vector3(0, 0.06, 0), 0.052, 0.01, Color("e8d9b0"), 10, 0.004)
	b.cyl(Vector3(0, 0.07, 0), 0.036, 0.006, Color("fff6e0"), 10)


static func _cocoa_shaker(b: MeshBuilder) -> void:
	b.cyl(Vector3.ZERO, 0.042, 0.1, Color("6a3a24"), 10, 0.006)
	b.cyl(Vector3(0, 0.03, 0), 0.044, 0.04, Color("e8c88a"), 10)
	b.cyl(Vector3(0, 0.1, 0), 0.046, 0.016, STEEL, 10, 0.004)
	for k in 4:
		b.box(Vector3(cos(k * 1.57) * 0.02, 0.118, sin(k * 1.57) * 0.02), Vector3(0.008, 0.003, 0.008), Pal.CHARCOAL)


## The sponge layer of a tiramisu: a block of soaked fingers.
static func _tira_sponge(b: MeshBuilder) -> void:
	b.block(Vector3.ZERO, Vector3(0.25, 0.04, 0.17), Color("c89a58"), 0.01, Color("d8ac68"))
	for k in 5:
		b.box(Vector3(-0.1 + k * 0.05, 0.04, 0.0), Vector3(0.006, 0.003, 0.16), Color("a87a40"))
		b.box(Vector3(-0.1 + k * 0.05, 0.02, 0.086), Vector3(0.004, 0.034, 0.003), Color("a87a40"))


static func _tira_cream(b: MeshBuilder) -> void:
	b.block(Vector3.ZERO, Vector3(0.25, 0.05, 0.17), Color("fff6e0"), 0.014, Color("fffaf0"))
	b.box(Vector3(0.0, 0.025, 0.086), Vector3(0.23, 0.004, 0.006), Color("e8d4a8"))


static func _tira_cocoa(b: MeshBuilder) -> void:
	b.block(Vector3(0, -0.002, 0), Vector3(0.245, 0.01, 0.165), Color("6a3a24"), 0.004, Color("7a4630"))
	var rng := _rng(8)
	for k in 8:
		b.box(Vector3(rng.randf_range(-0.1, 0.1), 0.01, rng.randf_range(-0.065, 0.065)), Vector3(0.016, 0.003, 0.012), Color("9a6a48"))


# -----------------------------------------------------------------------------
# Lemons, sugar, and the shaken drinks
# -----------------------------------------------------------------------------

static func _lemon(b: MeshBuilder) -> void:
	b.sphere(Vector3(0, 0.045, 0), Vector3(0.062, 0.046, 0.046), Color("f2d83a"), 1, Color("fff07a"), 0.02, 2)
	b.sphere(Vector3(0.062, 0.045, 0), Vector3(0.014, 0.014, 0.014), Color("e8c42a"))
	b.sphere(Vector3(-0.062, 0.045, 0), Vector3(0.012, 0.012, 0.012), Color("e8c42a"))
	_leaf(b, Vector3(-0.03, 0.09, 0.0), 0.5, 0.024)


static func _lime(b: MeshBuilder) -> void:
	b.sphere(Vector3(0, 0.045, 0), Vector3(0.055, 0.045, 0.048), Color("5aa83a"), 1, Color("7ac85a"), 0.02, 4)
	b.sphere(Vector3(0.055, 0.045, 0), Vector3(0.012, 0.012, 0.012), Color("4a9030"))
	_leaf(b, Vector3(-0.025, 0.088, 0.0), -0.5, 0.022)


static func _orange(b: MeshBuilder) -> void:
	b.sphere(Vector3(0, 0.06, 0), Vector3(0.062, 0.06, 0.062), Color("f28a1c"), 1, Color("ffa83a"), 0.03, 6)
	b.cyl(Vector3(0, 0.115, 0), 0.01, 0.01, Color("3f8f3a"), 5)
	_leaf(b, Vector3(0.025, 0.118, 0.0), 0.5, 0.022)


static func _cherries(b: MeshBuilder) -> void:
	for k in 3:
		var p := Vector3(-0.04 + k * 0.04, 0.025, (k % 2) * 0.03 - 0.01)
		b.sphere(p, Vector3(0.026, 0.026, 0.026), Color("b3162a"), 1, Color("e0384a"), 0.02, k)
		b.push_at(p + Vector3(0, 0.024, 0), 0.0, Vector3.ONE, 0.0, 0.4 - k * 0.3)
		b.cyl(Vector3.ZERO, 0.003, 0.07, Color("5a7a2a"), 4)
		b.pop()


static func _mint_sprig(b: MeshBuilder, at: Vector3, yaw: float) -> void:
	b.push_at(at, yaw)
	b.cyl(Vector3.ZERO, 0.006, 0.07, Color("5aa83a"), 5)
	for k in 5:
		var a := k * 2.2
		_leaf(b, Vector3(cos(a) * 0.022, 0.03 + k * 0.012, sin(a) * 0.022), -a, 0.026, 0.3)
	b.pop()


static func _sugar_bag(b: MeshBuilder) -> void:
	var paper := Color("f7f3ea")
	b.block(Vector3.ZERO, Vector3(0.12, 0.14, 0.08), paper, 0.02)
	b.block(Vector3(0, 0.05, 0), Vector3(0.124, 0.04, 0.084), Color("d8434a"))
	b.push_at(Vector3(0, 0.14, 0), 0.0, Vector3.ONE, 0.2)
	b.block(Vector3.ZERO, Vector3(0.12, 0.03, 0.05), paper.darkened(0.04), 0.01)
	b.pop()


static func _rum_bottle(b: MeshBuilder) -> void:
	var glass := Color("b88a3a")
	b.cyl(Vector3.ZERO, 0.04, 0.13, glass, 10, 0.008)
	b.cyl(Vector3(0, 0.13, 0), 0.04, 0.03, glass, 10, 0.0, Color(0, 0, 0, 0), 0.018)
	b.cyl(Vector3(0, 0.16, 0), 0.018, 0.05, glass, 8)
	b.cyl(Vector3(0, 0.21, 0), 0.02, 0.018, Color("8a2a2a"), 8)
	b.cyl(Vector3(0, 0.04, 0), 0.041, 0.06, Color("f2e6c8"), 10)
	b.box(Vector3(0, 0.07, 0.042), Vector3(0.04, 0.02, 0.004), Color("8a2a2a"))
	b.sphere(Vector3(0.02, 0.1, 0.02), Vector3(0.006, 0.02, 0.004), glass.lightened(0.3))


## Ice and liquid inside the shaker's glass, with a few cubes bobbing on top.
static func _shaker_fill(b: MeshBuilder, col: Color, ice: int) -> void:
	b.cyl(Vector3.ZERO, 0.078, 0.15, col, 12, 0.0, col.lightened(0.12))
	for k in ice:
		var a := TAU * k / maxf(ice, 1) + 0.6
		b.push_at(Vector3(cos(a) * 0.04, 0.15, sin(a) * 0.04), a, Vector3.ONE, 0.3, 0.2)
		b.box(Vector3.ZERO, Vector3(0.034, 0.03, 0.034), ICE, 0.004)
		b.pop()
	b.box(Vector3(-0.05, 0.07, 0.078), Vector3(0.012, 0.09, 0.004), col.lightened(0.35))


static func _lemonade_glass(b: MeshBuilder) -> void:
	_tumbler(b, 0.066, 0.145, 0.115, Color("f8dc3a"), Color("fff08a"))
	_ice_cubes(b, 0.126, 3, 0.03)
	_wheel(b, Vector3(0.06, 0.15, 0.03), 0.6, 0.032, Color("f2d83a"), Color("fff29a"))
	_straw(b, Vector3(-0.02, 0.03, -0.01), 0.17, 0.18, Color("f4f1ea"), Color("e8412f"))


## A tall, narrow highball: pale green, bubbly, mint on top and a lime wheel.
static func _fizz_glass(b: MeshBuilder) -> void:
	var r := 0.052
	b.cyl(Vector3.ZERO, r - 0.004, 0.02, GLASS.lightened(0.15), 12, 0.005)
	b.cyl(Vector3(0, 0.02, 0), r - 0.002, 0.15, Color("8fe08a"), 12, 0.0, Color("d4f8c8"))
	ModelsProps._tube(b, 0.17, r, 0.03, 0.005, GLASS)
	var rng := _rng(14)
	for k in 9:
		b.sphere(Vector3(rng.randf_range(-0.035, 0.035), 0.04 + rng.randf() * 0.12, rng.randf_range(-0.035, 0.035)), Vector3(0.006, 0.006, 0.006), Color("f4fff0"), 0)
	_ice_cubes(b, 0.17, 3, 0.022)
	_wheel(b, Vector3(0.05, 0.195, 0.015), 0.5, 0.03, Color("5aa83a"), Color("c8f09a"))
	_mint_sprig(b, Vector3(-0.012, 0.17, -0.005), 0.4)
	_straw(b, Vector3(0.018, 0.03, 0.012), 0.2, -0.12, Color("2a2a2c"), Color("2a2a2c"))


## A curvy hurricane glass: red at the bottom, orange, then yellow, with an
## orange slice, a cherry and a little umbrella.
static func _sunset_glass(b: MeshBuilder) -> void:
	b.cyl(Vector3.ZERO, 0.04, 0.01, GLASS.lightened(0.15), 12, 0.004)
	b.cyl(Vector3(0, 0.01, 0), 0.013, 0.03, GLASS, 8)
	b.cyl(Vector3(0, 0.04, 0), 0.05, 0.04, Color("d8302a"), 12, 0.0, Color(0, 0, 0, 0), 0.062)
	b.cyl(Vector3(0, 0.08, 0), 0.062, 0.04, Color("f06a2a"), 12, 0.0, Color(0, 0, 0, 0), 0.066)
	b.cyl(Vector3(0, 0.12, 0), 0.066, 0.045, Color("f8b83a"), 12, 0.0, Color("ffd870"), 0.056)
	ModelsProps._tube(b, 0.165, 0.058, 0.025, 0.004, GLASS, 12)
	b.box(Vector3(-0.026, 0.1, 0.06), Vector3(0.01, 0.07, 0.004), Color("fff0c0"))
	_wheel(b, Vector3(0.055, 0.17, 0.02), 0.4, 0.034, Color("f28a1c"), Color("ffc060"))
	# Cherry on a pick
	b.push_at(Vector3(-0.02, 0.17, -0.01), 0.0, Vector3.ONE, 0.0, -0.35)
	b.cyl(Vector3(0, 0, 0), 0.003, 0.07, Color("c9a24a"), 4)
	b.sphere(Vector3(0, 0.075, 0), Vector3(0.016, 0.016, 0.016), Color("b3162a"), 1, Color("e0384a"))
	b.pop()
	# Paper umbrella
	b.push_at(Vector3(0.0, 0.17, -0.03), 0.0, Vector3.ONE, 0.0, 0.5)
	b.cyl(Vector3.ZERO, 0.0025, 0.08, Color("e8d4a8"), 4)
	b.cyl(Vector3(0, 0.06, 0), 0.038, 0.016, Color("f06aa0"), 8, 0.0, Color(0, 0, 0, 0), 0.0)
	b.pop()
	_straw(b, Vector3(0.012, 0.04, 0.01), 0.17, 0.2, Color("f4f1ea"), Color("3d7fd1"))


# -----------------------------------------------------------------------------
# Ale
# -----------------------------------------------------------------------------

static func _ale_keg(b: MeshBuilder) -> void:
	var wood := Color("8a5a3a")
	b.cyl(Vector3.ZERO, 0.08, 0.04, wood, 12, 0.006, Color(0, 0, 0, 0), 0.092)
	b.cyl(Vector3(0, 0.04, 0), 0.092, 0.14, wood.lightened(0.04), 12, 0.0, Color(0, 0, 0, 0), 0.092)
	b.cyl(Vector3(0, 0.18, 0), 0.092, 0.04, wood, 12, 0.006, Color(0, 0, 0, 0), 0.08)
	for y in [0.03, 0.09, 0.15, 0.2]:
		b.cyl(Vector3(0, y, 0), 0.096 if y > 0.05 and y < 0.18 else 0.088, 0.016, Color("8a8f96"), 12)
	b.cyl(Vector3(0, 0.22, 0), 0.026, 0.02, Color("3d4147"), 6)
	b.box(Vector3(0, 0.1, 0.094), Vector3(0.07, 0.07, 0.006), Color("f2e3c4"))
	b.box(Vector3(0, 0.1, 0.098), Vector3(0.04, 0.03, 0.004), Color("5a2e1a"))


static func _ale_fill(b: MeshBuilder) -> void:
	b.cyl(Vector3.ZERO, 0.062, 0.006, Color("4a2414"), 10)
	b.cyl(Vector3(0, 0.006, 0), 0.066, 0.012, Color("e8cfa0"), 10, 0.004)


## A dark ale in a squat stein with a handle and a creamy tan head.
static func _ale_stein(b: MeshBuilder, quarters := 4) -> void:
	var glass := Color("6a4a30")
	var r := 0.066
	var full_h := 0.14
	var h := full_h * quarters / 4.0
	b.cyl(Vector3.ZERO, r, 0.018, Color("8a8f96"), 12, 0.005)
	b.cyl(Vector3(0, 0.018, 0), r - 0.002, h, Color("3a1c0e"), 12, 0.0, Color("5a2e1a") if quarters < 4 else Color(0, 0, 0, 0))
	ModelsProps._tube(b, 0.018, r + 0.004, full_h + 0.012, 0.008, glass, 12)
	if quarters == 4:
		b.cyl(Vector3(0, 0.018 + h, 0), r - 0.002, 0.03, Color("e8cfa0"), 12, 0.01, Color("f6e4be"))
	else:
		ModelsProps._tube(b, 0.018 + h, r - 0.002, 0.01, 0.012, Color("e8cfa0"))
	# Handle
	b.box(Vector3(r + 0.03, 0.08, 0), Vector3(0.03, 0.1, 0.03), glass, 0.01)
	b.box(Vector3(r + 0.012, 0.125, 0), Vector3(0.04, 0.025, 0.03), glass, 0.008)
	b.box(Vector3(r + 0.012, 0.04, 0), Vector3(0.04, 0.025, 0.03), glass, 0.008)
	b.box(Vector3(-0.02, 0.018 + h * 0.5, r + 0.003), Vector3(0.012, h * 0.6, 0.004), Color("a8744a"))


# -----------------------------------------------------------------------------
# Nachos, onion rings, corn dogs
# -----------------------------------------------------------------------------

static func _chips(b: MeshBuilder, n: int, spread: float) -> void:
	var rng := _rng(31)
	for k in n:
		var a := rng.randf() * TAU
		var rr := rng.randf() * spread
		b.push_at(Vector3(cos(a) * rr, 0.012 + (k % 3) * 0.016, sin(a) * rr), rng.randf() * TAU, Vector3.ONE, rng.randf_range(-0.35, 0.35), rng.randf_range(-0.3, 0.3))
		var tri := PackedVector2Array([Vector2(-0.04, -0.03), Vector2(0.045, 0.0), Vector2(-0.04, 0.032)])
		b.extrude(tri, 0.0, 0.007, Color("d8a03c").lightened(rng.randf() * 0.12), Color("e8b84c"))
		b.pop()


## Grated cheese (pale: heat colours it).
static func _shreds(b: MeshBuilder, spread: float, n: int, seed_v: int) -> void:
	var rng := _rng(seed_v)
	if spread > 0.1:
		# Plated: gooey blobs between the shreds, so melting reads as a cover.
		for k in 7:
			var ba := rng.randf() * TAU
			var br := rng.randf_range(0.0, spread * 0.8)
			b.wavy_disc(Vector3(cos(ba) * br, 0.012, sin(ba) * br), rng.randf_range(0.03, 0.05), 0.008, Color("fff3c8"), 6, 0.3, 0.0, k)
	for k in n:
		var a := rng.randf() * TAU
		var rr := sqrt(rng.randf()) * spread
		b.push_at(Vector3(cos(a) * rr, 0.004 + rng.randf() * 0.016, sin(a) * rr), rng.randf() * TAU)
		b.box(Vector3.ZERO, Vector3(0.036, 0.006, 0.01), Color("fff3c8"), 0.002)
		b.pop()


static func _jalapeno(b: MeshBuilder) -> void:
	b.push_at(Vector3(0, 0.035, 0), 0.0, Vector3.ONE, 0.0, 0.15)
	b.sphere(Vector3.ZERO, Vector3(0.1, 0.034, 0.034), Color("3f9a3a"), 1, Color("5cb84a"), 0.02, 2)
	b.sphere(Vector3(0.092, 0.0, 0.0), Vector3(0.022, 0.016, 0.016), Color("2f7a2c"))
	b.cyl(Vector3(-0.095, -0.012, 0), 0.016, 0.026, Color("2f6a2a"), 5)
	b.pop()


static func _jalapeno_rings(b: MeshBuilder, n: int, spread: float) -> void:
	var rng := _rng(12)
	for k in n:
		var a := rng.randf() * TAU
		var rr := sqrt(rng.randf()) * spread * (1.0 if n > 3 else 0.6)
		b.push_at(Vector3(cos(a) * rr, 0.012 + (k % 3) * 0.008, sin(a) * rr), a, Vector3.ONE, rng.randf_range(-0.3, 0.3), rng.randf_range(-0.3, 0.3))
		ModelsProps._tube(b, 0.0, 0.026, 0.01, 0.008, Color("3f9a3a") if k % 2 == 0 else Color("5cb84a"), 8)
		b.pop()


static func _onion(b: MeshBuilder) -> void:
	b.sphere(Vector3(0, 0.055, 0), Vector3(0.062, 0.055, 0.062), Color("e0b878"), 1, Color("f0d298"), 0.03, 7)
	b.cyl(Vector3(0, 0.1, 0), 0.016, 0.04, Color("e8d4a8"), 5, 0.004, Color(0, 0, 0, 0), 0.004)
	b.box(Vector3(0.03, 0.055, 0.045), Vector3(0.006, 0.07, 0.004), Color("c89858"))
	b.cyl(Vector3(0, -0.002, 0), 0.016, 0.01, Color("f4efe0"), 6)


## Sliced raw rings: a few rings stacked (pale, so they read as raw).
static func _onion_sliced(b: MeshBuilder) -> void:
	for k in 3:
		var rr := 0.07 - k * 0.018
		ModelsProps._tube(b, k * 0.018, rr, 0.02, 0.012, Color("f4e6c8").darkened(0.03 * k), 10)
	ModelsProps._tube(b, 0.0, 0.07, 0.012, 0.01, Color("e8c88a"), 10)


## Battered onion rings (pale so the fryer colours them).
static func _onion_rings(b: MeshBuilder) -> void:
	var col := Color("f6e8c4")
	_batter_ring(b, Vector3(-0.035, 0.0, 0.03), 0.055, col)
	_batter_ring(b, Vector3(0.05, 0.0, -0.02), 0.052, col.darkened(0.03))
	_batter_ring(b, Vector3(0.0, 0.026, 0.0), 0.05, col.lightened(0.02))


## One fat ring: a short wide tube with batter nubbles on top.
static func _batter_ring(b: MeshBuilder, c: Vector3, r: float, col: Color) -> void:
	b.push_at(c)
	ModelsProps._tube(b, 0.0, r, 0.026, 0.016, col, 12)
	ModelsProps._tube(b, 0.012, r + 0.004, 0.012, 0.012, col.darkened(0.04), 12)
	for k in 8:
		var a := TAU * k / 8.0 + 0.2
		b.sphere(Vector3(cos(a) * (r - 0.008), 0.028, sin(a) * (r - 0.008)), Vector3(0.011, 0.008, 0.011), col.lightened(0.03), 0)
	b.pop()


static func _sausage(b: MeshBuilder) -> void:
	b.push_at(Vector3(0, 0.032, 0), 0.0, Vector3.ONE, 0.0, 0.0)
	b.sphere(Vector3.ZERO, Vector3(0.1, 0.03, 0.03), Color("d8705a"), 1, Color("ec8a72"), 0.03, 3)
	b.sphere(Vector3(0.09, -0.002, 0), Vector3(0.02, 0.026, 0.026), Color("c85a46"))
	b.sphere(Vector3(-0.09, -0.002, 0), Vector3(0.02, 0.026, 0.026), Color("c85a46"))
	b.pop()


## A battered sausage on a wooden stick (pale: the fryer colours it).
static func _corn_dog(b: MeshBuilder) -> void:
	var col := Color("f6e2b0")
	b.push_at(Vector3(0, 0.036, 0), 0.0)
	b.sphere(Vector3(0.0, 0.0, 0.0), Vector3(0.1, 0.036, 0.036), col, 1, col.lightened(0.04), 0.05, 3)
	b.sphere(Vector3(0.09, 0.0, 0.0), Vector3(0.026, 0.03, 0.03), col.darkened(0.03))
	b.sphere(Vector3(-0.09, 0.0, 0.0), Vector3(0.026, 0.03, 0.03), col.darkened(0.03))
	b.box(Vector3(-0.14, 0.0, 0.0), Vector3(0.1, 0.012, 0.014), Color("d8b078"), 0.004)
	var rng := _rng(3)
	for k in 8:
		b.sphere(Vector3(rng.randf_range(-0.08, 0.08), 0.03, rng.randf_range(-0.02, 0.02)), Vector3(0.01, 0.006, 0.01), col.darkened(0.08), 0)
	b.pop()


## A crisp ball: a nubbly crust (pale: the fryer colours it).
static func _fried_scoop(b: MeshBuilder) -> void:
	var col := Color("f6e2b0")
	b.sphere(Vector3(0, 0.055, 0), Vector3(0.062, 0.058, 0.062), col, 1, col.lightened(0.05), 0.12, 6)
	var rng := _rng(17)
	for k in 14:
		var a := rng.randf() * TAU
		var e := rng.randf_range(-0.2, 1.1)
		b.sphere(Vector3(cos(a) * cos(e) * 0.06, 0.055 + sin(e) * 0.056, sin(a) * cos(e) * 0.06), Vector3(0.014, 0.012, 0.014), col.darkened(0.05), 0)
	b.cyl(Vector3(0, 0.0, 0), 0.05, 0.016, col.darkened(0.04), 10, 0.004)
	# Cream and a cherry on top (these stay their own colours)
	b.sphere(Vector3(0, 0.112, 0), Vector3(0.026, 0.016, 0.026), Color("fffaf0"), 1)
	b.sphere(Vector3(0.004, 0.13, 0), Vector3(0.015, 0.015, 0.015), Color("b3162a"), 1, Color("e0384a"))


# -----------------------------------------------------------------------------
# Brownies
# -----------------------------------------------------------------------------

static func _brownie_tin(b: MeshBuilder) -> void:
	var steel := Color("aeb5bd")
	b.block(Vector3.ZERO, Vector3(0.3, 0.008, 0.3), steel.darkened(0.1), 0.003)
	for s in [-1.0, 1.0]:
		b.box(Vector3(s * 0.146, 0.026, 0), Vector3(0.012, 0.052, 0.3), steel, 0.004)
		b.box(Vector3(0, 0.026, s * 0.146), Vector3(0.3, 0.052, 0.012), steel, 0.004)
	b.box(Vector3(0.0, 0.052, 0.15), Vector3(0.3, 0.008, 0.02), steel.lightened(0.12), 0.003)


## The whole tray (cut: six squares with gaps, `n` of them left; raw: smooth).
## Pale chocolate: baking darkens it.
static func _brownie_pieces(b: MeshBuilder, n: int, whole := false) -> void:
	var col := Color("c9a07f")
	if whole:
		b.block(Vector3(0, 0.006, 0), Vector3(0.274, 0.044, 0.274), col, 0.01, col.lightened(0.08))
		for k in 6:
			b.sphere(Vector3(-0.09 + (k % 3) * 0.09, 0.052, -0.05 + (k / 3) * 0.1), Vector3(0.02, 0.004, 0.015), col.lightened(0.18), 0)
		return
	for k in clampi(n, 0, 6):
		var x := -0.093 + (k % 3) * 0.093
		var z := -0.0455 + (k / 3) * 0.091
		b.block(Vector3(x, 0.006, z), Vector3(0.086, 0.046, 0.086), col, 0.008, col.lightened(0.08))
		b.box(Vector3(x - 0.012, 0.054, z - 0.01), Vector3(0.03, 0.003, 0.02), col.lightened(0.2))


static func _brownie_slice(b: MeshBuilder) -> void:
	var col := Color("c9a07f")
	b.push_at(Vector3(0, 0, 0), 0.25)
	b.block(Vector3.ZERO, Vector3(0.115, 0.05, 0.1), col, 0.01, col.lightened(0.08))
	b.box(Vector3(-0.02, 0.052, -0.015), Vector3(0.04, 0.003, 0.025), col.lightened(0.2))
	b.box(Vector3(0.0, 0.025, 0.051), Vector3(0.1, 0.004, 0.002), col.darkened(0.12))
	b.pop()


# -----------------------------------------------------------------------------
# Appliances
# -----------------------------------------------------------------------------

## Steel cabinet with a big burner and a deep stockpot of boiling water; two
## baskets (separate parts) hold the pasta.
static func _pasta_pot(b: MeshBuilder) -> void:
	ModelsKitchen.steel_cabinet(b, 2)
	ModelsKitchen.worktop(b, Pal.STEEL.darkened(0.1))
	var c := Vector3(0, H, -0.12)
	ModelsMenuKit._hob(b, c, 0.34)
	var steel := Color("d2d7dc")
	b.push_at(c)
	b.cyl(Vector3(0, 0.03, 0), 0.3, 0.02, steel.darkened(0.2), 20)
	ModelsProps._tube(b, 0.04, 0.315, 0.3, 0.022, steel, 20)
	ModelsProps._tube(b, 0.32, 0.33, 0.02, 0.03, steel.lightened(0.12), 20)
	b.cyl(Vector3(0, 0.22, 0), 0.292, 0.012, Color("8fd0e8"), 20, 0.0, Color("b8e6f4"))
	for k in 6:
		var a := k * 1.1 + 0.4
		b.sphere(Vector3(cos(a) * 0.2, 0.236, sin(a) * 0.2), Vector3(0.026, 0.008, 0.026), Color("f2fbff"), 0)
	b.pop()
	for s in [-1.0, 1.0]:
		b.box(c + Vector3(s * 0.335, 0.28, 0), Vector3(0.06, 0.03, 0.1), Pal.CHARCOAL, 0.01)
	ModelsKitchen.knob(b, Vector3(-0.36, H - 0.14, 0.48), Pal.FIRE_RED, 0.05)
	ModelsKitchen.knob(b, Vector3(-0.22, H - 0.14, 0.48), Pal.STEEL, 0.045)


static func _pasta_basket(b: MeshBuilder) -> void:
	var wire := Color("9aa2ab")
	ModelsProps._tube(b, 0.0, 0.105, 0.012, 0.008, wire, 12)
	ModelsProps._tube(b, 0.038, 0.105, 0.012, 0.008, wire, 12)
	for k in 6:
		var a := TAU * k / 6.0
		b.box(Vector3(cos(a) * 0.1, 0.02, sin(a) * 0.1), Vector3(0.008, 0.045, 0.008), wire)
	b.cyl(Vector3(0, -0.006, 0), 0.1, 0.008, wire, 12)
	# The handle: a loop standing up from the rim
	b.box(Vector3(0.0, 0.1, -0.1), Vector3(0.008, 0.12, 0.008), Pal.CHARCOAL)
	b.box(Vector3(0.0, 0.1, 0.1), Vector3(0.008, 0.12, 0.008), Pal.CHARCOAL)
	b.box(Vector3(0.0, 0.16, 0.0), Vector3(0.012, 0.012, 0.2), Pal.CHARCOAL, 0.004)
	b.box(Vector3(0.0, 0.17, 0.0), Vector3(0.03, 0.02, 0.1), Pal.WALNUT, 0.008)


## A wooden counter with a big floury board, rolling pin and a pile of flour.
static func _dough_board(b: MeshBuilder) -> void:
	ModelsKitchen.cabinet(b, Color("e6d2b0"), Color("efe0c4"), 2)
	ModelsKitchen.worktop(b, Pal.BUTCHER)
	b.block(Vector3(0.08, H, -0.12), Vector3(0.66, 0.045, 0.5), Pal.OAK_LIGHT, 0.014)
	b.block(Vector3(0.08, H + 0.045, -0.12), Vector3(0.62, 0.004, 0.46), Pal.OAK_LIGHT.lightened(0.06))
	# Flour dusting
	var rng := _rng(10)
	for k in 12:
		b.sphere(Vector3(0.08 + rng.randf_range(-0.28, 0.28), H + 0.05, -0.12 + rng.randf_range(-0.2, 0.2)), Vector3(rng.randf_range(0.02, 0.05), 0.003, rng.randf_range(0.015, 0.035)), Color("fffdf6"), 0)
	# A tub of flour with a scoop, back left
	b.cyl(Vector3(-0.36, H, -0.3), 0.07, 0.1, Color("f4efe3"), 10, 0.006)
	b.cyl(Vector3(-0.36, H + 0.1, -0.3), 0.072, 0.008, Color("4f7fc4"), 10)
	b.sphere(Vector3(-0.36, H + 0.104, -0.3), Vector3(0.06, 0.012, 0.06), Color("fffdf6"))
	# Pizza wheel in a holder, right side
	b.block(Vector3(0.42, H, 0.1), Vector3(0.04, 0.12, 0.2), Pal.WALNUT, 0.01)


static func _rolling_pin(b: MeshBuilder) -> void:
	b.push_at(Vector3.ZERO, 0.0, Vector3.ONE, 0.0, PI * 0.5)
	b.cyl(Vector3(0, -0.12, 0), 0.032, 0.24, Pal.OAK_LIGHT, 10, 0.006)
	b.cyl(Vector3(0, -0.18, 0), 0.012, 0.06, Pal.WALNUT, 8)
	b.cyl(Vector3(0, 0.12, 0), 0.012, 0.06, Pal.WALNUT, 8)
	b.pop()


## A steel prep counter with a big bowl of batter and a tray of crumbs.
static func _batter_station(b: MeshBuilder) -> void:
	ModelsKitchen.steel_cabinet(b, 2)
	ModelsKitchen.worktop(b, Pal.STEEL.darkened(0.1))
	var steel := Color("d2d7dc")
	var c := Vector3(-0.08, H, -0.12)
	b.cyl(c, 0.2, 0.02, steel.darkened(0.15), 16)
	b.push_at(c)
	ModelsProps._tube(b, 0.02, 0.2, 0.1, 0.018, steel, 16)
	ModelsProps._tube(b, 0.1, 0.212, 0.016, 0.026, steel.lightened(0.12), 16)
	b.cyl(Vector3(0, 0.02, 0), 0.19, 0.07, Color("f4e2a8"), 16, 0.0, Color("fff0c0"))
	b.pop()
	for k in 4:
		var a := k * 1.7 + 0.5
		b.sphere(c + Vector3(cos(a) * 0.12, 0.094, sin(a) * 0.12), Vector3(0.02, 0.006, 0.02), Color("fffaea"), 0)
	# Tray of golden crumbs
	var t := Vector3(0.27, H, -0.26)
	b.block(t, Vector3(0.3, 0.04, 0.22), steel, 0.01)
	b.block(t + Vector3(0, 0.03, 0), Vector3(0.26, 0.016, 0.18), Color("d89a48"), 0.006, Color("e8b060"))
	# Ladle on the side, shaker for flour
	b.cyl(Vector3(0.38, H, 0.15), 0.035, 0.09, Color("f4efe3"), 8, 0.004)
	b.cyl(Vector3(0.38, H + 0.09, 0.15), 0.037, 0.012, Color("4f7fc4"), 8)
	ModelsKitchen.knob(b, Vector3(0.3, H - 0.14, 0.48), Color("e6a23a"), 0.045)


static func _batter_whisk(b: MeshBuilder) -> void:
	b.cyl(Vector3.ZERO, 0.012, 0.22, Pal.WALNUT, 6, 0.003)
	b.push_at(Vector3(0, -0.06, 0))
	for k in 4:
		b.push_at(Vector3.ZERO, k * PI / 4.0)
		b.box(Vector3(0, 0.0, 0), Vector3(0.002, 0.14, 0.07), Color("e6ebee"))
		b.pop()
	b.pop()


## A dark wood bar with a glass mixing tumbler, a rack of bottles and a board
## of cut fruit. The shaker's tin is a separate, rattling part.
static func _cocktail_shaker(b: MeshBuilder) -> void:
	var wood := Color("5e3d2a")
	ModelsKitchen.cabinet(b, wood, wood.lightened(0.08), 2)
	ModelsKitchen.worktop(b, Color("3e2a1e"))
	var c := Vector3(0.1, H, -0.1)
	# The mixing glass: foot, clear walls, rim
	b.cyl(c, 0.075, 0.016, GLASS.lightened(0.1), 12, 0.004)
	b.push_at(c)
	ModelsProps._tube(b, 0.016, 0.092, 0.2, 0.006, GLASS, 12)
	ModelsProps._tube(b, 0.21, 0.098, 0.012, 0.01, GLASS.lightened(0.2), 12)
	b.pop()
	b.box(c + Vector3(-0.04, 0.12, 0.092), Vector3(0.012, 0.12, 0.004), Color("ffffff"))
	# Bottles along the back
	var bottle_cols := [Color("b88a3a"), Color("5a9a5a"), Color("c8d8e8"), Color("a8402a")]
	for k in 4:
		var x := -0.38 + k * 0.1
		var col: Color = bottle_cols[k]
		b.cyl(Vector3(x, H, -0.38), 0.03, 0.12, col, 8, 0.005)
		b.cyl(Vector3(x, H + 0.12, -0.38), 0.03, 0.025, col, 8, 0.0, Color(0, 0, 0, 0), 0.014)
		b.cyl(Vector3(x, H + 0.145, -0.38), 0.014, 0.05, col, 6)
		b.cyl(Vector3(x, H + 0.195, -0.38), 0.016, 0.012, Pal.CHARCOAL, 6)
	# A small board of fruit: lime wheel and orange slice
	b.block(Vector3(-0.28, H, 0.12), Vector3(0.22, 0.02, 0.2), Pal.OAK_LIGHT, 0.006)
	_wheel(b, Vector3(-0.32, H + 0.034, 0.12), 0.3, 0.04, Color("5aa83a"), Color("c8f09a"))
	_wheel(b, Vector3(-0.24, H + 0.034, 0.14), -0.4, 0.04, Color("f28a1c"), Color("ffc060"))


## The steel tin: an upside-down cup that caps the glass (centred on its base).
static func _shaker_tin(b: MeshBuilder) -> void:
	var steel := Color("d2d7dc")
	b.cyl(Vector3(0, 0.0, 0), 0.07, 0.17, steel, 12, 0.006, Color(0, 0, 0, 0), 0.092)
	b.cyl(Vector3(0, 0.17, 0), 0.07, 0.014, steel.lightened(0.1), 12, 0.004)
	b.cyl(Vector3(0, 0.184, 0), 0.026, 0.026, steel.darkened(0.1), 8, 0.004)
	b.box(Vector3(-0.045, 0.09, 0.07), Vector3(0.012, 0.1, 0.004), Color("ffffff"))


## Ice and fruit waiting in the glass before it is shaken.
static func _shaker_raw(b: MeshBuilder) -> void:
	_ice_cubes(b, 0.03, 4, 0.04)
	b.sphere(Vector3(0.0, 0.03, 0.0), Vector3(0.05, 0.03, 0.05), Color("d8f0c8"))
	b.cyl(Vector3.ZERO, 0.075, 0.03, Color("eaf6fc"), 12)


## A chilled well on a steel counter: frosty low walls, a tall frosted back
## panel with a light bar, so the plate set inside shows from above.
static func _chiller(b: MeshBuilder) -> void:
	ModelsKitchen.steel_cabinet(b, 2)
	ModelsKitchen.worktop(b, Pal.STEEL.darkened(0.12))
	var frame := Color("a8d4ea")
	# Floor of the well, low side walls and a front lip
	b.block(Vector3(0, H, -0.02), Vector3(0.88, 0.014, 0.84), Color("e8f6fc"), 0.004)
	for s in [-1.0, 1.0]:
		b.block(Vector3(s * 0.45, H, -0.02), Vector3(0.05, 0.16, 0.88), frame, 0.01)
	b.block(Vector3(0, H, 0.43), Vector3(0.96, 0.07, 0.05), frame.lightened(0.1), 0.01)
	# Tall frosted back panel with a light bar on top
	b.block(Vector3(0, H, -0.45), Vector3(0.96, 0.4, 0.06), frame, 0.012)
	b.block(Vector3(0, H + 0.4, -0.43), Vector3(0.98, 0.05, 0.12), frame.lightened(0.18), 0.012)
	b.box(Vector3(0, H + 0.375, -0.37), Vector3(0.6, 0.012, 0.03), Color("f4fcff"))
	# Frost patches on the back panel and a snowflake badge on the cabinet
	for k in 5:
		b.sphere(Vector3(-0.3 + k * 0.15, H + 0.1 + (k % 2) * 0.1, -0.41), Vector3(0.06, 0.04, 0.008), Color("f4fcff"), 0)
	b.box(Vector3(0.3, H - 0.2, 0.47), Vector3(0.16, 0.12, 0.02), Color("4aa0d8"), 0.02)
	b.box(Vector3(0.3, H - 0.2, 0.482), Vector3(0.1, 0.014, 0.01), Color("ffffff"))
	b.box(Vector3(0.3, H - 0.2, 0.482), Vector3(0.014, 0.08, 0.01), Color("ffffff"))
	ModelsKitchen.knob(b, Vector3(-0.3, H - 0.18, 0.48), Color("4aa0d8"), 0.045)


## A steel counter with a hot salamander hood mounted at the back and a rack
## below it. The element's glow is a separate part.
static func _broiler(b: MeshBuilder) -> void:
	ModelsKitchen.steel_cabinet(b, 2)
	ModelsKitchen.worktop(b, Pal.STEEL.darkened(0.1))
	var steel := Color("c9cfd6")
	# Rack
	b.block(Vector3(0, H, 0.06), Vector3(0.56, 0.012, 0.5), Pal.CHARCOAL, 0.003)
	for k in 7:
		b.box(Vector3(-0.24 + k * 0.08, H + 0.016, 0.06), Vector3(0.012, 0.012, 0.5), Color("5a5e66"))
	# Back wall and the hood
	b.block(Vector3(0, H, -0.46), Vector3(0.94, 0.5, 0.06), steel.darkened(0.05), 0.01)
	b.block(Vector3(0, H + 0.4, -0.44), Vector3(0.94, 0.18, 0.44), steel, 0.02)
	b.block(Vector3(0, H + 0.4, -0.22), Vector3(0.96, 0.04, 0.04), Pal.CHARCOAL, 0.01)
	for x in [-0.4, 0.4]:
		b.block(Vector3(x, H, -0.44), Vector3(0.05, 0.4, 0.05), steel.darkened(0.12), 0.01)
	b.box(Vector3(0.0, H + 0.5, -0.215), Vector3(0.5, 0.05, 0.012), Color("e8412f"), 0.006)
	b.cyl(Vector3(0.3, H + 0.58, -0.36), 0.04, 0.2, Pal.STEEL_DARK, 8)
	ModelsKitchen.knob(b, Vector3(-0.36, H - 0.14, 0.48), Pal.FIRE_RED, 0.05)
	ModelsKitchen.knob(b, Vector3(-0.2, H - 0.14, 0.48), Pal.STEEL, 0.045)


static func _broiler_glow(b: MeshBuilder) -> void:
	for k in 6:
		b.box(Vector3(-0.25 + k * 0.1, H + 0.395, -0.22), Vector3(0.05, 0.012, 0.36), Color("ff8a3d"))


## A dark wood and copper bar with two tall wooden tap handles, a copper
## T-tower and a barrel badge.
static func _ale_tap(b: MeshBuilder) -> void:
	var wood := Color("4a2c1c")
	var copper := Color("c8804a")
	b.block(Vector3(0, 0, -0.03), Vector3(0.86, 0.09, 0.78), Pal.RUBBER, 0.01)
	b.block(Vector3(0, 0.08, -0.4), Vector3(0.94, H - ModelsKitchen.TOP_T - 0.08, 0.08), wood, 0.02)
	for x in [-0.43, 0.43]:
		b.block(Vector3(x, 0.08, 0.0), Vector3(0.08, H - ModelsKitchen.TOP_T - 0.08, 0.88), wood, 0.02)
	b.block(Vector3(0, 0.08, 0.0), Vector3(0.94, 0.06, 0.88), wood.darkened(0.2), 0.01)
	# The keg inside, a wooden barrel
	b.cyl(Vector3(0, 0.14, -0.05), 0.24, 0.1, Color("8a5a3a"), 12, 0.02, Color(0, 0, 0, 0), 0.27)
	b.cyl(Vector3(0, 0.24, -0.05), 0.27, 0.22, Color("9a6a44"), 12, 0.0, Color(0, 0, 0, 0), 0.27)
	b.cyl(Vector3(0, 0.46, -0.05), 0.27, 0.1, Color("8a5a3a"), 12, 0.02, Color(0, 0, 0, 0), 0.24)
	for y in [0.2, 0.34, 0.5]:
		b.cyl(Vector3(0, y, -0.05), 0.285, 0.03, copper.darkened(0.2), 12)
	# Copper foot rail
	b.push_at(Vector3(-0.45, 0.16, 0.5), 0.0, Vector3.ONE, 0.0, -PI / 2.0)
	b.cyl(Vector3.ZERO, 0.025, 0.9, copper, 8)
	b.pop()
	ModelsKitchen.worktop(b, Color("2e1c12"))
	# Copper T-tower
	b.cyl(Vector3(0, H, -0.2), 0.055, 0.34, copper, 10)
	b.push_at(Vector3(-0.2, H + 0.38, -0.2), 0.0, Vector3.ONE, 0.0, -PI / 2.0)
	b.cyl(Vector3.ZERO, 0.045, 0.4, copper, 10, 0.01)
	b.pop()
	b.cyl(Vector3(0, H + 0.32, -0.142), 0.06, 0.012, Color("f2e3c4"), 12)
	for k in 2:
		var x := -0.1 + k * 0.2
		b.cyl(Vector3(x, H + 0.3, -0.16), 0.016, 0.08, Pal.STEEL_DARK, 6)
		b.box(Vector3(x, H + 0.5, -0.18), Vector3(0.05, 0.22, 0.05), Color("6a3a22"), 0.016)
		b.box(Vector3(x, H + 0.62, -0.18), Vector3(0.062, 0.03, 0.062), Color("d8a24a"), 0.01)
	# Drip tray
	b.block(Vector3(0, H, 0.17), Vector3(0.6, 0.04, 0.3), Pal.STEEL_DARK, 0.012)
	for k in 4:
		b.box(Vector3(0, H + 0.044, 0.07 + k * 0.065), Vector3(0.56, 0.008, 0.02), Pal.CHARCOAL)
