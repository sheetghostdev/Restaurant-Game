class_name CharacterLooks
extends RefCounted
## Who looks like what. Turns an appearance dictionary into the parts and
## colours of one person, and dresses guests by type, staff by job and
## players by colour and cosmetics.
##
## Every type is designed to read from the gameplay camera, which looks down
## at 54°: what shows is the top of the head (hats, hair), the shoulders and
## anything big carried (backpacks, balloons, foam fingers), so each type has
## a distinct shape up there and its own colour family.
##
## Appearance keys (all optional; older keys still work):
##   skin, hair, hair_style, shirt, shirt2, pants, shoes, apron (Color),
##   apron_style, hat, hat_color, hat2, accessory, extras (Array), carry,
##   glasses, sunglasses, mustache, beard, headphones, facepaint, outfit,
##   build, sleeve, legwear, shoe, accent, acc2, hands, glove, eye,
##   eye_style, head, badge, badge_color, role, posture, blush, scale

const ALIEN_SKINS := [Color("8fd17f"), Color("7fb3e6"), Color("b28fd6"), Color("6fd3c0"), Color("e79ac7")]
const LONG_SLEEVES := [&"suit", &"coat", &"hoodie", &"turtleneck", &"cardigan", &"jacket", &"spacesuit", &"chef", &"waistcoat"]
## Hats that cover the crown (the hair's top tufts are left off under them).
const CAPPING := [&"toque", &"chef", &"tall_toque", &"cap", &"cap_back", &"paper", &"bandana", &"beanie", &"propeller",
	&"beret", &"captain", &"crown", &"hard_hat", &"sun_hat", &"bucket", &"flat_cap", &"top_hat"]
const CARRY_PROPS := {&"case": CharacterParts.P_CASE, &"finger": CharacterParts.P_FINGER, &"balloon": CharacterParts.P_BALLOON,
	&"paper": CharacterParts.P_PAPER, &"phone": CharacterParts.P_PHONE, &"pad": CharacterParts.P_PAD}

## Cosmetic id -> how it is drawn.
const HAT_SHAPES := {&"hat_none": &"none", &"hat_cap": &"cap", &"hat_bandana": &"bandana", &"hat_beret": &"beret",
	&"hat_toque": &"toque", &"hat_paper": &"paper", &"hat_tall": &"tall_toque", &"hat_captain": &"captain",
	&"hat_crown": &"crown", &"hat_beanie": &"beanie", &"hat_propeller": &"propeller"}
const APRON_STYLES := {&"apron_striped": &"striped", &"apron_denim": &"denim", &"apron_gingham": &"gingham"}
const BADGE_SHAPES := {&"badge_bronze": &"badge_disc", &"badge_silver": &"badge_disc", &"badge_gold": &"badge_disc",
	&"badge_star": &"badge_star", &"badge_calendar": &"badge_square", &"badge_heart": &"badge_heart"}
## Before a player picks a hat, they wear the classic one for their slot.
const CLASSIC_HATS := [&"toque", &"cap", &"bandana", &"beanie", &"toque", &"cap"]
const PLAYER_STYLES := [&"short", &"bun", &"spiky", &"long", &"pony", &"curly"]


# -----------------------------------------------------------------------------
# Resolving an appearance into parts
# -----------------------------------------------------------------------------

## {build (Dictionary), build_name, palette, parts (Array), key, props, carry,
##  role, posture, blush, eye_style, alien}
static func resolve(app: Dictionary, low := false) -> Dictionary:
	var P := CharacterParts
	var scale := float(app.get("scale", 1.0))
	var build_name: StringName = app.get("build", &"kid" if scale < 0.9 else &"regular")
	var bd := P.build_of(build_name)
	var skin: Color = app.get("skin", Pal.SKIN_TONES[1])
	var hair: Color = app.get("hair", Pal.HAIR_COLORS[0])
	var shirt: Color = app.get("shirt", Pal.CREAM)
	var acc = app.get("accessory", &"")
	var extras: Array = (app.get("extras", []) as Array).duplicate()
	var outfit: StringName = app.get("outfit", &"tee")
	if acc == &"vest" and not app.has("outfit"):
		outfit = &"hivis"
	if acc in [&"tie", &"bowtie", &"camera", &"backpack", &"scarf", &"satchel", &"towel", &"lanyard"] and not extras.has(acc):
		extras.push_back(acc)
	var carry: StringName = app.get("carry", &"pad" if acc == &"notebook" else &"")
	var hat: StringName = app.get("hat", &"none")
	if hat == &"chef":
		hat = &"toque"
	var hat_col: Color = app.get("hat_color", Pal.CREAM)
	var alien: bool = hat == &"antennae" or not _is_human_skin(skin)
	var head_shape: StringName = app.get("head", &"human")
	var eye_style: StringName = app.get("eye_style", &"two")
	var sleeve: StringName = app.get("sleeve", &"long" if outfit in LONG_SLEEVES else &"short")
	if outfit == &"jersey" and not app.has("sleeve"):
		sleeve = &"stripe"
	var legwear: StringName = app.get("legwear", &"pants")
	var shoe: StringName = app.get("shoe", &"shoe")
	var glove: StringName = app.get("glove", &"none")
	var apron = app.get("apron")
	var apron_style: StringName = app.get("apron_style", &"plain")
	var skirt: StringName = &""
	if outfit == &"dress":
		skirt = &"dress"
	elif outfit == &"coat":
		skirt = &"coat"
	if apron is Color:
		skirt = &"apron_long" if apron_style == &"long" else (&"bistro" if apron_style == &"bistro" else &"apron")
	var role: StringName = app.get("role", &"guest")
	var palette := []
	palette.resize(P.SLOT_COUNT)
	palette[P.SKIN] = skin
	palette[P.HAIR] = hair
	palette[P.SHIRT] = shirt
	palette[P.SHIRT2] = app.get("shirt2", shirt.lightened(0.55))
	palette[P.PANTS] = app.get("pants", Pal.CHARCOAL)
	palette[P.SHOES] = app.get("shoes", Pal.RUBBER)
	palette[P.APRON] = apron if apron is Color else Pal.CREAM
	palette[P.HAT] = hat_col
	palette[P.HAT2] = app.get("hat2", hat_col.darkened(0.25))
	palette[P.ACCENT] = app.get("accent", Color("b5492e") if acc == &"tie" else Pal.DINER_RED)
	palette[P.ACC2] = app.get("acc2", Color("6a9a9a"))
	palette[P.EYE] = app.get("eye", Color("2a221d"))
	palette[P.HANDS] = app.get("hands", skin)
	palette[P.BADGE] = app.get("badge_color", Color("f2b630"))
	var parts := []
	var keyparts := PackedStringArray()
	var add := func(key: String, bone: int, fn: Callable) -> void:
		parts.push_back(P.part(key, bone, low, fn))
		keyparts.push_back("%s@%d" % [key, bone])
	var bn := String(build_name)
	add.call("thigh|%s|%s" % [bn, legwear], P.THIGH_L, func(b): P.thigh(b, bd, legwear))
	add.call("thigh|%s|%s" % [bn, legwear], P.THIGH_R, func(b): P.thigh(b, bd, legwear))
	add.call("shin|%s|%s|%s" % [bn, legwear, shoe], P.SHIN_L, func(b): P.shin(b, bd, legwear, shoe))
	add.call("shin|%s|%s|%s" % [bn, legwear, shoe], P.SHIN_R, func(b): P.shin(b, bd, legwear, shoe))
	add.call("torso|%s|%s" % [bn, outfit], P.TORSO, func(b): P.torso(b, bd, outfit))
	if apron is Color:
		add.call("apron|%s|%s" % [bn, apron_style], P.TORSO, func(b): P.apron_top(b, bd, apron_style))
	if skirt != &"":
		add.call("skirt|%s|%s" % [bn, skirt], P.SKIRT, func(b): P.skirt(b, bd, skirt))
	var badge: StringName = app.get("badge", &"")
	if badge != &"":
		extras.push_back(badge)
	for e in extras:
		var ek: StringName = e
		add.call("extra|%s|%s" % [bn, ek], P.TORSO, func(b): P.extra(b, bd, ek))
	add.call("arm|%s|%s" % [bn, sleeve], P.ARM_L, func(b): P.upper_arm(b, bd, sleeve))
	add.call("arm|%s|%s" % [bn, sleeve], P.ARM_R, func(b): P.upper_arm(b, bd, sleeve))
	add.call("fore|%s|%s|%s" % [bn, sleeve, glove], P.FORE_L, func(b): P.forearm(b, bd, sleeve, glove))
	add.call("fore|%s|%s|%s" % [bn, sleeve, glove], P.FORE_R, func(b): P.forearm(b, bd, sleeve, glove))
	add.call("head|%s" % head_shape, P.HEAD, func(b): P.head(b, head_shape))
	var style: StringName = app.get("hair_style", &"short")
	var capped := hat in CAPPING
	if head_shape != &"alien" or style in [&"mohawk", &"spiky"]:
		add.call("hair|%s|%s" % [style, capped], P.HEAD, func(b): P.hair(b, style, capped))
	if hat != &"none" and hat != &"":
		add.call("hat|%s" % hat, P.HEAD, func(b): P.hat(b, hat))
	for f in [&"mustache", &"beard", &"glasses", &"sunglasses", &"headphones", &"facepaint"]:
		if app.get(String(f), false):
			var fk: StringName = f
			add.call("face|%s" % fk, P.HEAD, func(b): P.face_extra(b, fk))
	for bone in [P.BROW_L, P.BROW_R, P.EYES, P.EYES_JOY, P.M_SMILE, P.M_FLAT, P.M_FROWN, P.M_OPEN, P.BLUSH, P.SWEAT, P.FUME]:
		var fb: int = bone
		var es := eye_style if fb == P.EYES else &""
		add.call("feat|%s" % es, fb, func(b): P.face(b, fb, es))
	var props: Array = P.GUEST_PROPS if role == &"guest" else P.WORK_PROPS
	if role == &"guest":
		props = props.filter(func(pb): return not (pb in [P.P_CASE, P.P_FINGER, P.P_BALLOON, P.P_PAD]) or CARRY_PROPS.get(carry, -1) == pb)
	for pb in props:
		var pbb: int = pb
		add.call("prop", pbb, func(b): P.prop(b, pbb))
	var pal_key := PackedStringArray()
	for c in palette:
		pal_key.push_back((c as Color).to_html(false))
	return {
		"build": bd, "build_name": build_name, "palette": palette, "parts": parts,
		"key": "|".join(keyparts) + "#" + ",".join(pal_key) + ("L" if low else ""),
		"props": props, "carry": carry, "role": role, "posture": app.get("posture", &"normal"),
		"blush": bool(app.get("blush", false)), "eye_style": eye_style, "alien": alien,
		"hat": hat, "outfit": outfit, "extras": extras,
	}


static func _is_human_skin(c: Color) -> bool:
	for s in Pal.SKIN_TONES:
		if (s as Color).is_equal_approx(c):
			return true
	return false


## A stable number from an appearance, so every screen dresses a guest the
## same way.
static func seed_of(app: Dictionary) -> int:
	var keys := app.keys()
	keys.sort()
	var s := ""
	for k in keys:
		var v = app[k]
		s += "%s=%s;" % [k, v.to_html() if v is Color else str(v)]
	return absi(hash(s))


# -----------------------------------------------------------------------------
# Guests
# -----------------------------------------------------------------------------

## Dresses a guest of type `type_id` from the basic appearance the customer
## manager rolled (skin, hair, shirt...). Deterministic: the same input
## gives the same person.
static func dress_guest(type_id: StringName, base: Dictionary) -> Dictionary:
	var app := base.duplicate()
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_of(base) + hash(String(type_id))
	var kid := float(app.get("scale", 1.0)) < 0.9
	app["role"] = &"guest"
	var pick := func(arr: Array): return arr[rng.randi_range(0, arr.size() - 1)]
	app["build"] = &"kid" if kid else pick.call([&"regular", &"regular", &"slim", &"round"])
	app["pants"] = pick.call([Color("3f5a7a"), Color("4a4f57"), Color("8a7a5a"), Color("2f3a4a")])
	app["shoe"] = pick.call([&"shoe", &"sneaker"])
	if not kid and _is_human_skin(app.get("skin", Pal.SKIN_TONES[0])):
		# Mostly dark, brown, blond and red hair; grey and white now and then.
		app["hair"] = pick.call([Pal.HAIR_COLORS[0], Pal.HAIR_COLORS[0], Pal.HAIR_COLORS[1], Pal.HAIR_COLORS[1],
			Pal.HAIR_COLORS[2], Pal.HAIR_COLORS[3], Pal.HAIR_COLORS[4], Pal.HAIR_COLORS[5]])
	elif kid:
		app["hair"] = pick.call([Pal.HAIR_COLORS[0], Pal.HAIR_COLORS[1], Pal.HAIR_COLORS[2], Pal.HAIR_COLORS[3], Pal.HAIR_COLORS[4]])
	match type_id:
		&"family":
			if kid:
				app["outfit"] = &"tee"
				app["shirt"] = pick.call([Color("f2c230"), Color("3e8fe8"), Color("e8553e"), Color("35b87e"), Color("f06eaa")])
				app["legwear"] = &"shorts"
				app["shoe"] = &"sneaker"
				app["hair_style"] = pick.call([&"pigtails", &"short", &"curly", &"spiky"])
				var h: float = rng.randf()
				app["hat"] = &"propeller" if h < 0.35 else (&"cap" if h < 0.6 else &"none")
				app["hat_color"] = pick.call([Color("e8553e"), Color("3e8fe8"), Color("f2c230")])
				if rng.randf() < 0.6:
					app["carry"] = &"balloon"
					app["acc2"] = pick.call([Color("e8412f"), Color("f2c230"), Color("3e8fe8"), Color("f06eaa"), Color("35b87e")])
			else:
				app["outfit"] = pick.call([&"polo", &"tee", &"cardigan"])
				app["shirt"] = pick.call([Color("8fb8d8"), Color("e8a27a"), Color("a8c88a"), Color("d8a8c8"), Color("e8d08a")])
				app["shirt2"] = Color("f6eedf")
				app["build"] = pick.call([&"regular", &"round"])
				if rng.randf() < 0.4:
					app["extras"] = [&"satchel"]
					app["acc2"] = Color("8a5a3f")
		&"work_crew":
			app["build"] = &"broad"
			app["outfit"] = &"hivis"
			app["shirt2"] = Color("f2c230") if rng.randf() < 0.6 else Color("f28c28")
			app["shirt"] = pick.call([Color("4f6d8f"), Color("5f5f6e"), Color("7a5a4a")])
			app["pants"] = pick.call([Color("3f4f5f"), Color("4a4f57"), Color("5a4a3a")])
			app["shoe"] = &"boot"
			app["shoes"] = Color("6b4a35")
			app["hat"] = &"hard_hat"
			app["hat_color"] = base.get("hat_color", app["shirt2"])
			if rng.randf() < 0.5:
				app["extras"] = [&"toolbelt"]
			app["mustache"] = rng.randf() < 0.3
			app["beard"] = not app["mustache"] and rng.randf() < 0.3
			app["hair_style"] = pick.call([&"buzz", &"short", &"short"])
		&"business":
			app["build"] = pick.call([&"slim", &"regular"])
			app["outfit"] = &"suit"
			app["shirt"] = pick.call([Color("2f3a4f"), Color("3d4147"), Color("4a4f57"), Color("2b2f3a")])
			app["shirt2"] = pick.call([Color("f4f1ea"), Color("dce8f2")])
			app["pants"] = (app["shirt"] as Color).darkened(0.1)
			app["accent"] = pick.call([Color("b5492e"), Color("3d7fd1"), Color("d9b34a"), Color("7a3a5a")])
			app["extras"] = [&"tie"]
			app["hair_style"] = pick.call([&"slick", &"bob", &"bun", &"buzz"])
			app["carry"] = &"case"
			app["shoes"] = Color("2b2119")
			app["glasses"] = rng.randf() < 0.3
			app["hat"] = &"none"
		&"date":
			var dress := rng.randf() < 0.5
			app["build"] = &"slim" if dress else &"regular"
			app["blush"] = true
			if dress:
				app["outfit"] = &"dress"
				app["shirt"] = pick.call([Color("c8324a"), Color("e86a8a"), Color("8a2a5a"), Color("b02a3a")])
				app["shirt2"] = Color("f6eedf")
				app["hair_style"] = pick.call([&"long", &"bob", &"bun"])
				app["legwear"] = &"bare"
				if rng.randf() < 0.5:
					app["hat"] = &"bow"
					app["hat_color"] = Pal.DINER_RED
				else:
					app["hat"] = &"none"
			else:
				app["outfit"] = &"suit"
				app["shirt"] = pick.call([Color("6a2a3a"), Color("2f3a4f"), Color("4a2a4a")])
				app["shirt2"] = Color("f4f1ea")
				app["accent"] = Pal.DINER_RED
				app["extras"] = [&"bowtie"]
				app["hair_style"] = pick.call([&"slick", &"short", &"curly"])
				app["hat"] = &"none"
			app["shoes"] = Color("2b2119")
		&"tourists":
			app["outfit"] = &"hawaiian"
			app["shirt"] = pick.call([Color("f28c28"), Color("2fb5a8"), Color("f2c230"), Color("e8553e"), Color("3e8fe8")])
			app["shirt2"] = pick.call([Color("fbf7ea"), Color("f06eaa"), Color("8fd17f")])
			app["legwear"] = &"shorts"
			app["pants"] = pick.call([Color("d6c49a"), Color("e0d6c2"), Color("7a8f5a")])
			app["shoe"] = &"sneaker"
			app["extras"] = [&"camera"]
			if rng.randf() < 0.5:
				(app["extras"] as Array).push_back(&"lanyard")
			app["hat"] = base.get("hat", &"none") if base.get("hat", &"none") != &"none" else &"bucket"
			app["hat_color"] = pick.call([Color("e9d9a6"), Color("f4f1ea"), Color("d6c49a")])
			app["hat2"] = pick.call([Pal.DINER_RED, Color("3d7fd1")])
			app["sunglasses"] = rng.randf() < 0.45
			app["glasses"] = false
		&"traveler":
			app["outfit"] = pick.call([&"jacket", &"hoodie"])
			app["shirt"] = pick.call([Color("6a6a4a"), Color("7a5a3a"), Color("4a5a5a"), Color("5a4a5a")])
			app["shirt2"] = Color("a8a08a")
			app["extras"] = [&"bedroll"]
			app["acc2"] = pick.call([Color("d2602e"), Color("c8322a"), Color("3f7a4a"), Color("d9a63a")])
			app["accent"] = pick.call([Color("5a7a4a"), Color("8a5a3a"), Color("4a6a8a")])
			app["shoe"] = &"boot"
			app["shoes"] = Color("6b4a35")
			app["posture"] = &"tired"
			app["hat"] = &"bucket" if rng.randf() < 0.4 else &"none"
			app["hat_color"] = Color("8a8a6a")
			app["beard"] = rng.randf() < 0.35
			app["hair_style"] = pick.call([&"curly", &"long", &"short", &"bun"])
		&"regular":
			app["build"] = &"round"
			app["outfit"] = &"cardigan"
			app["shirt"] = Color("c99a3a")
			app["shirt2"] = Color("f4f1ea")
			app["pants"] = Color("5a4a3a")
			app["hair"] = Color("b8b4ac")
			app["hair_style"] = &"short"
			app["hat"] = &"flat_cap"
			app["hat_color"] = Color("6b5d52")
			app["mustache"] = true
			app["glasses"] = true
			app["extras"] = [&"bowtie"]
			app["accent"] = Color("2f7f7a")
			app["carry"] = &"paper"
		&"critic":
			app["build"] = &"slim"
			app["outfit"] = &"turtleneck"
			app["shirt"] = Color("26232a")
			app["pants"] = Color("26232a")
			app["shoes"] = Color("1d1b1f")
			app["hat"] = &"beret"
			app["hat_color"] = Color("1d1b1f")
			app["glasses"] = true
			app["extras"] = [&"scarf"]
			app["accent"] = Color("c8322a")
			app["acc2"] = Color("26232a")
			app["carry"] = &"pad"
			app["hair_style"] = pick.call([&"slick", &"bob", &"buzz"])
		&"commuter":
			app["build"] = pick.call([&"slim", &"regular"])
			app["outfit"] = &"coat"
			app["shirt"] = pick.call([Color("2f3a4f"), Color("b08a5a"), Color("4a4f57"), Color("6a4a3a")])
			app["shirt2"] = Color("dcd4c4")
			app["extras"] = [&"scarf"]
			app["accent"] = pick.call([Color("c8322a"), Color("d9a63a"), Color("3d7fd1"), Color("8a5a7a")])
			app["acc2"] = (app["accent"] as Color).lightened(0.4)
			app["carry"] = &"phone"
			app["headphones"] = rng.randf() < 0.3
			if base.get("hat", &"none") == &"beanie":
				app["hat"] = &"beanie"
				app["hat_color"] = app["accent"]
			else:
				app["hat"] = &"none"
			app["shoes"] = Color("2b2119")
		&"student":
			app["outfit"] = &"hoodie"
			app["shirt"] = pick.call([Color("8a5ac8"), Color("2fa88a"), Color("e8a23a"), Color("3d7fd1"), Color("c84a6a")])
			app["extras"] = [&"backpack"]
			app["acc2"] = pick.call([Color("3a3a4a"), Color("c8322a"), Color("2f7f7a"), Color("e8b23a")])
			app["shoe"] = &"sneaker"
			app["headphones"] = rng.randf() < 0.5
			app["accent"] = pick.call([Color("f2ede2"), Color("2e2622"), Color("e8412f")])
			app["glasses"] = rng.randf() < 0.5
			var h2: float = rng.randf()
			app["hat"] = &"beanie" if h2 < 0.3 else (&"cap_back" if h2 < 0.5 else &"none")
			app["hat_color"] = pick.call([Color("3d7fd1"), Color("2e2622"), Color("e8a23a")])
			app["carry"] = &"phone" if rng.randf() < 0.35 else &""
		&"sports_fans":
			var team: Color = base.get("shirt", Color("d9483b"))
			var other := Color("f4f1ea") if rng.randf() < 0.6 else Color("f2c230")
			app["build"] = pick.call([&"broad", &"round", &"regular"])
			app["outfit"] = &"jersey"
			app["shirt"] = team
			app["shirt2"] = other
			app["hat"] = &"cap" if rng.randf() < 0.6 else &"none"
			app["hat_color"] = team
			app["hat2"] = other
			app["facepaint"] = rng.randf() < 0.4
			app["accent"] = other if rng.randf() < 0.5 else Color("f2c230")
			app["acc2"] = team
			app["legwear"] = &"shorts" if rng.randf() < 0.4 else &"pants"
			app["shoe"] = &"sneaker"
			if rng.randf() < 0.55:
				app["carry"] = &"finger"
			elif rng.randf() < 0.5:
				app["extras"] = [&"scarf"]
				app["accent"] = team
				app["acc2"] = other
		&"night_owls":
			app["outfit"] = &"jacket"
			app["shirt"] = pick.call([Color("2b2629"), Color("3a2a2a"), Color("2a2f3a"), Color("4a3a2a")])
			app["shirt2"] = pick.call([Color("8a8a8a"), Color("c84a6a"), Color("6a9a9a"), Color("d8d0c0")])
			app["pants"] = Color("2b2629")
			app["shoe"] = &"boot"
			app["shoes"] = Color("1d1b1f")
			app["hair_style"] = pick.call([&"mohawk", &"spiky", &"long", &"slick"])
			app["hair"] = pick.call([Color("2b2119"), Color("c84a8a"), Color("4a8ad8"), Color("e8e2d6"), Color("2b2119")])
			app["sunglasses"] = rng.randf() < 0.35
			if base.get("hat", &"none") == &"bandana":
				app["hat"] = &"bandana"
				app["hat_color"] = pick.call([Color("2e2622"), Color("8a2a2a")])
				app["hat2"] = Color("f4f1ea")
			else:
				app["hat"] = &"none"
		&"inspector":
			# The health inspector: a navy suit, a cap and a clipboard.
			app["build"] = &"slim"
			app["outfit"] = &"suit"
			app["shirt"] = base.get("shirt", Color("2e3a4f"))
			app["shirt2"] = Color("f4f1ea")
			app["accent"] = Color("2f7f7a")
			app["extras"] = [&"tie", &"lanyard"]
			app["carry"] = &"pad"
			app["shoes"] = Color("1d1b1f")
		_:
			# Townsfolk: everyday clothes in friendly colours.
			app["outfit"] = pick.call([&"tee", &"polo", &"cardigan", &"hoodie", &"tee"])
			app["shirt"] = base.get("shirt", pick.call(Pal.CLOTH_COLORS))
			app["shirt2"] = pick.call([Color("f6eedf"), Color("e0d6c2"), (app["shirt"] as Color).darkened(0.3)])
			var h3: float = rng.randf()
			if not base.has("hat") or base.get("hat") == &"none":
				app["hat"] = &"flat_cap" if h3 < 0.1 else (&"cap" if h3 < 0.2 else (&"bucket" if h3 < 0.25 else &"none"))
				app["hat_color"] = pick.call([Color("6b5d52"), Color("3d7fd1"), Color("7a8f5a")])
			if rng.randf() < 0.2:
				app["extras"] = [&"satchel"]
				app["acc2"] = Color("8a5a3f")
	if app.get("hair_style", &"") == &"none" and not kid and rng.randf() < 0.7:
		app["hair_style"] = &"bald"
	_alienise(app, rng)
	return app


## Guests from other planets: a different head, eyes and, often, antennae.
static func _alienise(app: Dictionary, rng: RandomNumberGenerator) -> void:
	var skin: Color = app.get("skin", Pal.SKIN_TONES[0])
	if app.get("hat", &"") != &"antennae" and _is_human_skin(skin):
		return
	app["head"] = &"alien" if rng.randf() < 0.7 else &"human"
	app["eye_style"] = [&"one", &"three", &"two"][rng.randi_range(0, 2)]
	app["eye"] = Color("1d2a3a") if rng.randf() < 0.5 else Color("3a1d4a")
	app["hands"] = skin
	if app["head"] == &"alien" and app.get("hat", &"none") in [&"none", &"antennae"]:
		app["hair_style"] = &"none"
	app["glasses"] = false
	app["mustache"] = false
	app["beard"] = false


# -----------------------------------------------------------------------------
# Staff
# -----------------------------------------------------------------------------

## Uniforms that say the job: dish hand (long rubber apron, yellow gloves),
## busser (polo, cap, towel on the shoulder), stocker (overalls, gloves,
## back brace) and waiter (waistcoat, bow tie, long bistro apron, notepad).
static func staff(role: StringName, uniform: Color, seed_value: int) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var app := CharacterRig.random_appearance(rng)
	app["role"] = &"staff"
	app["glasses"] = false
	app["mustache"] = rng.randf() < 0.15
	app["build"] = [&"regular", &"regular", &"slim", &"round"][rng.randi_range(0, 3)]
	app["pants"] = Color("3d4147")
	app["shoes"] = Pal.RUBBER
	match role:
		&"dishwasher", &"dish_hand":
			app["outfit"] = &"tee"
			app["shirt"] = Color("dfe4e6")
			app["apron"] = uniform
			app["apron_style"] = &"long"
			app["glove"] = &"rubber"
			app["hands"] = Color("f2c230")
			app["hat"] = &"bandana"
			app["hat_color"] = uniform.darkened(0.2)
			app["hat2"] = Color("f4f1ea")
			app["shoe"] = &"boot"
		&"busser":
			app["outfit"] = &"polo"
			app["shirt"] = uniform
			app["shirt2"] = Color("f4f1ea")
			app["pants"] = Color("6b5d52")
			app["extras"] = [&"towel"]
			app["accent"] = uniform.darkened(0.3)
			app["hat"] = &"cap"
			app["hat_color"] = uniform.darkened(0.15)
			app["hat2"] = Color("f4f1ea")
			app["shoe"] = &"sneaker"
		&"stocker":
			app["outfit"] = &"overalls"
			app["shirt"] = Color("c8584a") if rng.randf() < 0.5 else Color("e0d6c2")
			app["pants"] = uniform
			app["glove"] = &"work"
			app["hands"] = Color("b08a5a")
			app["extras"] = [&"backbrace"]
			app["hat"] = &"cap_back"
			app["hat_color"] = uniform.darkened(0.2)
			app["hat2"] = uniform.lightened(0.3)
			app["shoe"] = &"boot"
			app["shoes"] = Color("6b4a35")
			app["build"] = &"broad"
		_:
			app["outfit"] = &"waistcoat"
			app["shirt"] = Color("f4f1ea")
			app["shirt2"] = uniform
			app["apron"] = Color("2b2629")
			app["apron_style"] = &"bistro"
			app["extras"] = [&"bowtie"]
			app["accent"] = Color("1d1b1f")
			app["hair_style"] = [&"slick", &"bun", &"slick", &"pony"][rng.randi_range(0, 3)]
			app["hat"] = &"none"
			app["shoes"] = Color("1d1b1f")
	return app


# -----------------------------------------------------------------------------
# Players
# -----------------------------------------------------------------------------

## A player's look: shirt and shoes in their colour, plus their cosmetics
## {"hat": id, "apron": id, "badge": id}; an empty or missing pick means
## the classic look for that slot (a hat in their colour, white apron).
static func player(index: int, cos := {}) -> Dictionary:
	var col := Pal.player_color(index)
	var app := {
		"role": &"player",
		"skin": Pal.SKIN_TONES[(index * 2 + 1) % Pal.SKIN_TONES.size()],
		"hair": Pal.HAIR_COLORS[(index * 3) % 5],
		"hair_style": PLAYER_STYLES[posmod(index, PLAYER_STYLES.size())],
		"outfit": &"chef",
		"shirt": col,
		"shirt2": Color("f4f1ea"),
		"pants": Color("3d4147"),
		"shoes": col.darkened(0.3),
		"shoe": &"sneaker",
		"apron": Color("f4f1ea"),
		"glasses": index == 3,
		"mustache": index == 4,
		"team": col,
	}
	var hat_id := StringName(String(cos.get("hat", "")))
	if HAT_SHAPES.has(hat_id):
		app["hat"] = HAT_SHAPES[hat_id]
		app["hat_color"] = _cos_color(hat_id, col)
		app["hat2"] = col
		if hat_id == &"hat_beanie" or hat_id == &"hat_bandana":
			app["hat_color"] = col
			app["hat2"] = _cos_color(hat_id, col.darkened(0.3))
	else:
		var classic: StringName = CLASSIC_HATS[posmod(index, CLASSIC_HATS.size())]
		app["hat"] = classic
		app["hat_color"] = Color("f8f6f0") if classic == &"toque" else col
		app["hat2"] = col if classic == &"toque" else Color("f8f6f0")
	var apron_id := StringName(String(cos.get("apron", "")))
	if String(apron_id).begins_with("apron_"):
		app["apron"] = _cos_color(apron_id, Color("f4f1ea"))
		app["apron_style"] = APRON_STYLES.get(apron_id, &"plain")
		if apron_id == &"apron_striped":
			app["acc2"] = Color("3d4f7a")
		elif apron_id == &"apron_gingham":
			app["acc2"] = Color("f4f1ea")
	var badge_id := StringName(String(cos.get("badge", "")))
	if BADGE_SHAPES.has(badge_id):
		app["badge"] = BADGE_SHAPES[badge_id]
		app["badge_color"] = _cos_color(badge_id, Color("f2b630"))
	return app


static func _has_profile() -> bool:
	var loop := Engine.get_main_loop() as SceneTree
	return loop != null and loop.root.has_node("Profile")


static func _cos_color(id: StringName, fallback: Color) -> Color:
	if not _has_profile():
		return fallback
	var d: Dictionary = Profile.cosmetic_def(id)
	return Color(String(d["color"])) if d.has("color") else fallback

