class_name CharacterSamples
extends RefCounted
## Sample people for the model gallery, screenshots and tests: every guest
## type (as the customer manager rolls them), staff, players, aliens, in any
## pose. Keys: guest:<type>[:n], kid:family[:n], alien:<type>[:n],
## staff:<id>, player:<i>[:hat_x+apron_y+badge_z], then optional @ANIM and
## ~sit, ~carry=<kind>, ~mood=<0..1>, ~dash, ~delight.

const GUEST_TYPES := [&"regular_folks", &"family", &"work_crew", &"business", &"date", &"tourists",
	&"traveler", &"regular", &"critic", &"commuter", &"student", &"sports_fans", &"night_owls"]
const STAFF := [&"dish_hand", &"busser", &"stocker", &"waiter"]


## The basic look the customer manager rolls for a guest of type `id`.
static func guest_base(id: StringName, n: int, kid := false, alien := false) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = 1000 + n * 7919 + hash(String(id)) % 1000
	var a: CustomerArchetype = Content.archetype(id) if Content.has_method("archetype") else null
	var app := CharacterRig.random_appearance(rng)
	if a and not a.outfit_colors.is_empty():
		app["shirt"] = a.outfit_colors[rng.randi_range(0, a.outfit_colors.size() - 1)]
	var acc: StringName = a.accessory if a else &""
	match acc:
		&"hard_hat":
			app["hat"] = &"hard_hat"
			app["hat_color"] = Color("f2c230") if rng.randf() < 0.7 else Color("f28c28")
		&"camera":
			if rng.randf() < 0.6:
				app["hat"] = &"sun_hat"
				app["hat_color"] = Color("e9d9a6")
		&"beret":
			app["hat"] = &"beret"
		&"bandana":
			if rng.randf() < 0.5:
				app["hat"] = &"bandana"
		&"scarf":
			if rng.randf() < 0.4:
				app["hat"] = &"beanie"
	if kid:
		app["scale"] = 0.74
	if alien:
		app["skin"] = CharacterLooks.ALIEN_SKINS[n % CharacterLooks.ALIEN_SKINS.size()]
		if n % 2 == 0:
			app["hat"] = &"antennae"
			app["hat_color"] = app["skin"]
	return app


## The full appearance for a sample key (without the pose suffixes).
static func appearance(key: String) -> Dictionary:
	var bits := key.get_slice("@", 0).get_slice("~", 0).split(":")
	var kind := bits[0]
	var id := StringName(bits[1]) if bits.size() > 1 else &""
	var n := int(bits[2]) if bits.size() > 2 and bits[2].is_valid_int() else 0
	match kind:
		"guest", "kid", "alien":
			return CharacterLooks.dress_guest(id, guest_base(id, n, kind == "kid", kind == "alien"))
		"staff":
			var sd: StaffDef = Content.staff.get(id)
			return CharacterLooks.staff(sd.role if sd else id, sd.uniform if sd else Color.GRAY, 31 + n)
		"player":
			var cos := {}
			if bits.size() > 2:
				for c in bits[2].split("+", false):
					var s := String(c)
					cos[s.get_slice("_", 0)] = s
			return CharacterLooks.player(int(String(id)), cos)
	return CharacterRig.random_appearance(RandomNumberGenerator.new())


## A posed rig for a sample key.
static func make(key: String) -> CharacterRig:
	var rig := CharacterRig.new()
	rig.build(appearance(key))
	pose(rig, key)
	return rig


static func pose(rig: CharacterRig, key: String) -> void:
	if "@" in key:
		var an := key.get_slice("@", 1).get_slice("~", 0)
		if CharacterRig.Anim.has(an):
			rig.anim = CharacterRig.Anim[an]
	for opt in key.split("~").slice(1):
		var o := String(opt)
		if o == "sit":
			rig.seated = true
			if rig.anim == CharacterRig.Anim.IDLE:
				rig.anim = CharacterRig.Anim.SIT
		elif o == "dash":
			rig.speed = 1.4
			rig.dashing = true
		elif o == "walk":
			rig.speed = 0.8
		elif o == "delight":
			rig.delight = true
		elif o.begins_with("carry="):
			rig.carrying = true
			rig.held_kind = StringName(o.substr(6))
			rig.heavy = rig.held_kind in [&"crate", &"heavy", &"fixture"]
		elif o.begins_with("mood="):
			rig.mood = float(o.substr(5))
