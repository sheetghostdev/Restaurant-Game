class_name ModelsMenuKit
## The cookbook's appliances (docs/dev/MENUS.md): soup pot, milk pan,
## blender, ice cream freezer, dessert stand, toaster and waffle iron. Each is
## a 1 x 1 m counter-height station (ModelsKitchen conventions: working face
## toward +Z, worktop at 0.8 m) with a big, readable silhouette on top.

const H := ModelsKitchen.H
const STEEL := Color("c9cfd6")
const CHROME := Color("dfe4ea")


static func build(key: StringName, b: MeshBuilder) -> bool:
	match key:
		&"soup_pot": _soup_pot(b)
		&"milk_pan": _milk_pan(b)
		&"blender": _blender(b)
		&"blender_lid": _blender_lid(b)
		&"ice_cream_freezer": _freezer(b)
		&"dessert_stand": _dessert_stand(b)
		&"toaster": _toaster(b)
		&"toaster_lever": _toaster_lever(b)
		&"waffle_iron": _waffle_iron(b)
		&"waffle_iron_body": _waffle_iron_body(b)
		_: return false
	return true


static func _hob(b: MeshBuilder, pos: Vector3, r: float) -> void:
	b.cyl(pos, r, 0.025, Pal.CHARCOAL, 14, 0.006)
	for k in 6:
		var a := TAU * k / 6.0
		b.push_at(pos + Vector3(cos(a) * r * 0.6, 0.025, sin(a) * r * 0.6), -a)
		b.box(Vector3.ZERO, Vector3(r * 0.7, 0.012, 0.02), Color("3a3d42"))
		b.pop()


## A deep steel stockpot on a gas ring, ladle hooked on the rim.
static func _soup_pot(b: MeshBuilder) -> void:
	ModelsKitchen.steel_cabinet(b, 2)
	ModelsKitchen.worktop(b, Pal.STEEL.darkened(0.1))
	var c := Vector3(0.08, H, -0.1)
	_hob(b, c, 0.27)
	var steel := Color("d2d7dc")
	b.cyl(c + Vector3(0, 0.025, 0), 0.24, 0.02, steel.darkened(0.2), 16)
	b.push_at(c)
	ModelsProps._tube(b, 0.045, 0.245, 0.23, 0.02, steel, 18)
	ModelsProps._tube(b, 0.27, 0.255, 0.02, 0.03, steel.lightened(0.1), 18)
	b.pop()
	# Inside wall shade and handles
	for s in [-1.0, 1.0]:
		b.box(c + Vector3(s * 0.27, 0.22, 0), Vector3(0.05, 0.03, 0.1), Pal.CHARCOAL, 0.01)
	# A ladle resting against the rim
	b.push_at(c + Vector3(-0.16, 0.3, 0.12), 0.6, Vector3.ONE, 0.0, -0.9)
	b.box(Vector3(0, 0.1, 0), Vector3(0.02, 0.26, 0.012), steel.darkened(0.1), 0.004)
	b.pop()
	# Red knob for the flame
	ModelsKitchen.knob(b, Vector3(-0.36, H - 0.14, 0.48), Pal.FIRE_RED, 0.05)


## A small saucepan on a hob, long handle out to the side.
static func _milk_pan(b: MeshBuilder) -> void:
	ModelsKitchen.cabinet(b)
	ModelsKitchen.worktop(b, Pal.BUTCHER)
	var c := Vector3(0.1, H, -0.05)
	_hob(b, c, 0.18)
	var copper := Color("d8875a")
	b.cyl(c + Vector3(0, 0.025, 0), 0.15, 0.012, copper.darkened(0.2), 14)
	b.push_at(c)
	ModelsProps._tube(b, 0.037, 0.155, 0.1, 0.014, copper, 16)
	ModelsProps._tube(b, 0.137, 0.16, 0.014, 0.02, copper.lightened(0.1), 16)
	b.pop()
	b.push_at(c + Vector3(-0.27, 0.12, 0.02), 0.0, Vector3.ONE, 0.0, 0.12)
	b.box(Vector3.ZERO, Vector3(0.24, 0.03, 0.045), Pal.WALNUT, 0.012)
	b.pop()
	# A whisk on the counter
	b.push_at(Vector3(-0.3, H + 0.02, 0.25), 0.8, Vector3.ONE, PI * 0.5)
	b.cyl(Vector3(0, -0.08, 0), 0.012, 0.1, Pal.WALNUT, 6)
	b.sphere(Vector3(0, 0.06, 0), Vector3(0.035, 0.07, 0.035), Color("e6ebee"), 0)
	b.pop()
	ModelsKitchen.knob(b, Vector3(0.36, H - 0.14, 0.48), Pal.FIRE_RED, 0.045)


## A tall blender: chunky base with a dial, an open-sided jug frame so you
## can see what's in it. The lid is a separate, rattling node.
static func _blender(b: MeshBuilder) -> void:
	ModelsKitchen.cabinet(b)
	ModelsKitchen.worktop(b, Pal.BUTCHER)
	var c := Vector3(0.1, H, -0.1)
	var body := Color("e0443a")
	b.block(c, Vector3(0.24, 0.13, 0.22), body, 0.03)
	b.block(c + Vector3(0, 0.13, 0), Vector3(0.2, 0.03, 0.2), Pal.CHARCOAL, 0.01)
	ModelsKitchen.knob(b, c + Vector3(0, 0.065, 0.11), Color("f2e6d0"), 0.04)
	# Jug: a clear-ish frame (corner posts and rims), so the contents show.
	var g := Color("cfe7ef")
	b.cyl(c + Vector3(0, 0.16, 0), 0.1, 0.02, g.darkened(0.1), 12)
	for k in 6:
		var a := TAU * k / 6.0 + 0.26
		b.box(c + Vector3(cos(a) * 0.1, 0.3, sin(a) * 0.1), Vector3(0.014, 0.28, 0.014), g)
	b.push_at(c)
	ModelsProps._tube(b, 0.43, 0.105, 0.025, 0.012, g.lightened(0.1), 12)
	b.pop()
	# Handle
	b.box(c + Vector3(0.14, 0.3, 0), Vector3(0.03, 0.2, 0.04), Pal.CHARCOAL, 0.01)


static func _blender_lid(b: MeshBuilder) -> void:
	b.cyl(Vector3.ZERO, 0.11, 0.03, Pal.CHARCOAL, 12, 0.008)
	b.cyl(Vector3(0, 0.03, 0), 0.035, 0.03, Color("3d4147"), 8, 0.006)


## A white chest freezer with a sliding glass top, frosty inside.
static func _freezer(b: MeshBuilder) -> void:
	var white := Color("f2f4f6")
	b.block(Vector3(0, 0, -0.03), Vector3(0.86, 0.09, 0.78), Pal.RUBBER, 0.01)
	b.block(Vector3(0, 0.08, 0), Vector3(0.96, H - 0.08, 0.9), white, 0.04)
	b.block(Vector3(0, H - 0.06, 0), Vector3(0.98, 0.06, 0.92), Color("8fc3e0"), 0.02)
	# Frosty well with a glass lid slid back
	b.block(Vector3(0.05, H - 0.02, -0.08), Vector3(0.62, 0.03, 0.56), Color("dff1fb"))
	b.box(Vector3(0.05, H + 0.02, -0.32), Vector3(0.66, 0.02, 0.2), Color("bfe3f2"), 0.006)
	# Badge and a big chrome handle
	b.box(Vector3(0, H - 0.2, 0.455), Vector3(0.3, 0.12, 0.02), Color("4aa0d8"), 0.02)
	b.box(Vector3(0, H - 0.2, 0.47), Vector3(0.16, 0.04, 0.012), white)
	b.box(Vector3(0, H - 0.08, 0.48), Vector3(0.42, 0.04, 0.04), CHROME, 0.015)
	# A scoop in a cup of water
	b.cyl(Vector3(-0.36, H - 0.02, 0.22), 0.045, 0.08, CHROME, 10, 0.006)
	b.push_at(Vector3(-0.36, H + 0.1, 0.22), 0.4, Vector3.ONE, 0.0, 0.3)
	b.box(Vector3.ZERO, Vector3(0.02, 0.14, 0.02), Pal.CHARCOAL, 0.006)
	b.sphere(Vector3(0, 0.08, 0), Vector3(0.03, 0.025, 0.03), CHROME)
	b.pop()


## A wooden counter with a pedestal cake stand, a domed cover lifted off to
## the side and a long cake knife.
static func _dessert_stand(b: MeshBuilder) -> void:
	ModelsKitchen.cabinet(b, Color("f0d8dc"), Color("f6e6e8"), 2)
	ModelsKitchen.worktop(b, Pal.BUTCHER)
	var c := Vector3(0.1, H, -0.05)
	var china := Color("fbf8f2")
	b.cyl(c, 0.08, 0.015, china.darkened(0.05), 12, 0.004)
	b.cyl(c + Vector3(0, 0.015, 0), 0.025, 0.09, china, 10)
	b.cyl(c + Vector3(0, 0.105, 0), 0.22, 0.018, china, 18, 0.006, Color("f6efe4"))
	b.cyl(c + Vector3(0, 0.12, 0), 0.215, 0.005, Color("e8a0b0"), 18)
	# The dome, set down at the back
	var g := Color("d8edf3")
	b.push_at(Vector3(-0.28, H, -0.3))
	ModelsProps._tube(b, 0.0, 0.14, 0.16, 0.008, g, 14)
	b.pop()
	b.sphere(Vector3(-0.28, H + 0.16, -0.3), Vector3(0.14, 0.07, 0.14), g.lightened(0.1))
	b.sphere(Vector3(-0.28, H + 0.24, -0.3), Vector3(0.025, 0.025, 0.025), Pal.WALNUT)
	# Cake knife
	b.push_at(Vector3(-0.22, H + 0.01, 0.25), 0.3)
	b.box(Vector3(0.08, 0, 0), Vector3(0.22, 0.006, 0.045), CHROME, 0.003)
	b.box(Vector3(-0.08, 0.004, 0), Vector3(0.12, 0.022, 0.03), Pal.WALNUT, 0.008)
	b.pop()


## A fat chrome two-slot toaster on the counter; the lever moves.
static func _toaster(b: MeshBuilder) -> void:
	ModelsKitchen.cabinet(b)
	ModelsKitchen.worktop(b, Pal.BUTCHER)
	var c := Vector3(0.05, H, -0.05)
	b.block(c, Vector3(0.36, 0.22, 0.24), CHROME, 0.05)
	b.block(c, Vector3(0.38, 0.03, 0.26), Pal.CHARCOAL, 0.01)
	b.box(c + Vector3(0, 0.12, 0.122), Vector3(0.2, 0.05, 0.01), Color("e0443a"), 0.01)
	# The two slots on top
	for z in [-0.045, 0.045]:
		b.box(c + Vector3(0, 0.222, z), Vector3(0.26, 0.004, 0.035), Pal.CHARCOAL)
	# Lever track and dial
	b.box(c + Vector3(0.185, 0.12, 0), Vector3(0.01, 0.14, 0.03), Pal.CHARCOAL)
	ModelsKitchen.knob(b, c + Vector3(-0.12, 0.08, 0.122), Pal.CHARCOAL, 0.025)


static func _toaster_lever(b: MeshBuilder) -> void:
	b.box(Vector3(0, 0, 0), Vector3(0.05, 0.025, 0.04), Pal.CHARCOAL, 0.008)


## The waffle iron's stand on the counter; the round iron (the body node)
## spins on it when flipped.
static func _waffle_iron(b: MeshBuilder) -> void:
	ModelsKitchen.steel_cabinet(b, 2)
	ModelsKitchen.worktop(b, Pal.STEEL.darkened(0.1))
	var c := Vector3(0.05, H, 0.0)
	b.block(c + Vector3(0, 0, -0.05), Vector3(0.44, 0.05, 0.3), Pal.CHARCOAL, 0.02)
	for s in [-1.0, 1.0]:
		b.block(c + Vector3(s * 0.2, 0.05, -0.05), Vector3(0.04, 0.12, 0.06), Pal.CHARCOAL, 0.01)
	b.box(c + Vector3(0, 0.03, 0.105), Vector3(0.06, 0.02, 0.01), Color("5ad06a"))


## The round iron: dark lower plate with a grid, the upper plate hinged open
## behind it, and handles on both sides.
static func _waffle_iron_body(b: MeshBuilder) -> void:
	var iron := Color("3d4147")
	b.cyl(Vector3(0, -0.03, 0), 0.17, 0.03, iron, 18, 0.008)
	b.cyl(Vector3(0, 0.0, 0), 0.15, 0.006, iron.darkened(0.2), 18)
	for s in [-1.0, 1.0]:
		b.box(Vector3(s * 0.2, -0.015, 0), Vector3(0.08, 0.025, 0.04), Pal.WALNUT, 0.01)
	# Open lid, standing up behind
	b.push_at(Vector3(0, 0.0, -0.17), 0.0, Vector3.ONE, -1.2)
	b.cyl(Vector3(0, 0, 0.17), 0.17, 0.03, iron, 18, 0.008)
	b.pop()
