extends Node
## Headless test of people (package V1): every guest type, staff job and
## player builds with the parts that tell them apart; every animation can be
## entered and left; every cosmetic draws; guests are varied but the same on
## every screen; one mesh per person; off-screen people animate less often;
## bubbles carry patience by shape as well as colour.
## Run: godot --headless --path . res://tests/characters_test.tscn

var A: Dictionary = CharacterRig.Anim
const P = preload("res://scripts/art/character_parts.gd")

var failures := 0
var checks := 0
var _log: Array[String] = []


func _ready() -> void:
	Profile.use_path("user://characters_test_profile.json")
	t_guests()
	t_staff_and_players()
	t_animations()
	t_cosmetics()
	t_variety()
	t_budget()
	t_rates()
	t_customer_moods()
	t_player_moves()
	t_bubbles()
	print("")
	print("==== %d checks, %d failures ====" % [checks, failures])
	for l in _log:
		print(l)
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://characters_test_profile.json"))
	get_tree().quit(1 if failures > 0 else 0)


func check(cond: bool, msg: String) -> void:
	checks += 1
	if cond:
		print("  ok   ", msg)
	else:
		failures += 1
		print("  FAIL ", msg)
		_log.push_back("FAIL: " + msg)


func rig_for(key: String) -> CharacterRig:
	var r := CharacterSamples.make(key)
	add_child(r)
	return r


## What a guest type must show to read as itself.
const SIGNS := {
	&"work_crew": {"hat": &"hard_hat", "outfit": &"hivis"},
	&"business": {"outfit": &"suit", "extra": &"tie", "carry": &"case"},
	&"tourists": {"outfit": &"hawaiian", "extra": &"camera"},
	&"traveler": {"extra": &"bedroll", "posture": &"tired"},
	&"regular": {"hat": &"flat_cap", "outfit": &"cardigan", "carry": &"paper"},
	&"critic": {"hat": &"beret", "outfit": &"turtleneck", "carry": &"pad"},
	&"commuter": {"outfit": &"coat", "extra": &"scarf"},
	&"student": {"outfit": &"hoodie", "extra": &"backpack"},
	&"sports_fans": {"outfit": &"jersey"},
	&"night_owls": {"outfit": &"jacket"},
	&"date": {"blush": true},
}


func t_guests() -> void:
	print("-- guests")
	var sigs := {}
	for id in CharacterSamples.GUEST_TYPES:
		for n in 3:
			var r := rig_for("guest:%s:%d" % [id, n])
			check(r.body() != null and r.body().mesh != null and r.body().mesh.get_surface_count() == 1, "%s #%d builds one body" % [id, n])
			var want: Dictionary = SIGNS.get(id, {})
			var lk := r.look
			for k in want:
				var ok := false
				match k:
					"extra":
						ok = (lk["extras"] as Array).has(want[k])
					_:
						ok = lk.get(k) == want[k]
				check(ok, "%s #%d shows its %s (%s)" % [id, n, k, want[k]])
			if n == 0:
				sigs[id] = "%s/%s/%s/%s" % [lk["outfit"], lk["hat"], ",".join(lk["extras"]), lk["carry"]]
			r.queue_free()
	var distinct := {}
	for id in SIGNS:
		distinct[sigs[id]] = true
	check(distinct.size() == SIGNS.size(), "the typed guests all look different (%d shapes for %d types)" % [distinct.size(), SIGNS.size()])
	for a in Content.archetypes.values():
		var app := CharacterLooks.dress_guest((a as CustomerArchetype).id, CharacterSamples.guest_base((a as CustomerArchetype).id, 1))
		var r2 := CharacterRig.new()
		r2.build(app)
		check(r2.body().mesh.get_surface_count() == 1, "archetype %s dresses and builds" % (a as CustomerArchetype).id)
		r2.free()
	var kid := rig_for("kid:family:0")
	check(kid.look["build_name"] == &"kid", "children get a child's build")
	check(kid.head_top() < rig_for("guest:family:0").head_top() * 0.8, "children are clearly smaller")
	var balloons := 0
	for n in 8:
		var k2 := CharacterLooks.dress_guest(&"family", CharacterSamples.guest_base(&"family", n, true))
		if k2.get("carry", &"") == &"balloon":
			balloons += 1
	check(balloons > 0 and balloons < 8, "some children carry balloons (%d of 8)" % balloons)
	var aliens := 0
	for n in 6:
		var al := rig_for("alien:regular_folks:%d" % n)
		if al.look["alien"]:
			aliens += 1
		al.queue_free()
	check(aliens == 6, "guests from other planets read as aliens")
	var heads := {}
	for n in 6:
		heads[CharacterLooks.dress_guest(&"student", CharacterSamples.guest_base(&"student", n, false, true)).get("head", &"human")] = true
	check(heads.has(&"alien"), "aliens get their own head shape")


func t_staff_and_players() -> void:
	print("-- staff and players")
	var want := {
		&"dish_hand": ["glove", &"rubber"], &"busser": ["extras", &"towel"],
		&"stocker": ["outfit", &"overalls"], &"waiter": ["outfit", &"waistcoat"],
	}
	for id in CharacterSamples.STAFF:
		var app := CharacterSamples.appearance("staff:%s" % id)
		var r := rig_for("staff:%s" % id)
		check(r.body().mesh.get_surface_count() == 1, "staff %s builds" % id)
		var w: Array = want[id]
		var v = app.get(w[0])
		check((v as Array).has(w[1]) if v is Array else v == w[1], "staff %s wears their uniform (%s)" % [id, w[1]])
		check(r.look["role"] == &"staff" and P.P_KNIFE in r.look["props"], "staff %s has work tools" % id)
		r.queue_free()
	var cols := {}
	for i in 6:
		var r2 := rig_for("player:%d" % i)
		cols[(r2.look["palette"][P.SHIRT] as Color).to_html()] = true
		check(r2.look["role"] == &"player" and r2.look["hat"] != &"none", "player %d builds with a hat" % i)
		r2.queue_free()
	check(cols.size() == 6, "six players, six shirt colours")


func _pose_of(r: CharacterRig) -> Array:
	var out := []
	for b in [P.HIPS, P.TORSO, P.HEAD, P.ARM_L, P.ARM_R, P.FORE_L, P.FORE_R, P.THIGH_L, P.THIGH_R, P.SHIN_L, P.SHIN_R]:
		out.push_back(r.skeleton().get_bone_pose(b))
	return out


func _finite(arr: Array) -> bool:
	for t in arr:
		var x := t as Transform3D
		if not (x.origin.is_finite() and x.basis.x.is_finite() and x.basis.y.is_finite() and x.basis.z.is_finite()):
			return false
	return true


func t_animations() -> void:
	print("-- animations")
	for key in ["guest:family", "staff:waiter", "player:0", "kid:family:1"]:
		var r := rig_for(key)
		for i in 20:
			r._animate(0.05)
		var idle := _pose_of(r)
		for an in A.keys():
			r.anim = A[an]
			r.speed = 0.0
			for i in 12:
				r._animate(0.05)
			var pose := _pose_of(r)
			var moved := pose != idle
			check(_finite(pose) and (moved or an == "IDLE" or an == "WALK"), "%s: %s can be entered" % [key, an])
			r.anim = A.IDLE
			for i in 40:
				r._animate(0.05)
		check(_finite(_pose_of(r)), "%s: and left again" % key)
		r.queue_free()
	var w := rig_for("guest:regular_folks")
	w.anim = A.WALK
	w.speed = 0.8
	for i in 10:
		w._animate(0.05)
	var a1 := w.skeleton().get_bone_pose_rotation(P.THIGH_L)
	for i in 4:
		w._animate(0.05)
	check(not a1.is_equal_approx(w.skeleton().get_bone_pose_rotation(P.THIGH_L)), "walking swings the legs")
	# Seated: hips at the seat, legs forward.
	var s := rig_for("guest:business~sit")
	for i in 30:
		s._animate(0.05)
	var hip_world: float = s.skeleton().get_bone_pose_position(P.HIPS).y * s.scale.y
	check(absf(hip_world - (CharacterRig.SEAT_Y + 0.075 * s.scale.y)) < 0.02, "seated hips rest on the chair (%.2f m)" % hip_world)
	# Faces follow mood.
	var f := rig_for("guest:regular_folks:5")
	f.mood = 1.0
	f._animate(0.05)
	check(f.is_shown(P.M_SMILE) and not f.is_shown(P.M_FROWN), "happy guests smile")
	f.mood = 0.1
	f._animate(0.05)
	check(f.is_shown(P.M_FROWN) and f.is_shown(P.FUME), "furious guests frown, with an anger mark")
	f.anim = A.CHEER
	f._animate(0.05)
	check(f.is_shown(P.EYES_JOY) and f.is_shown(P.M_OPEN), "delighted guests beam")
	# Props come out for the work and go away after.
	var c := rig_for("player:1")
	c.anim = A.CHOP
	c._animate(0.05)
	check(c.is_shown(P.P_KNIFE), "chopping shows a knife")
	c.anim = A.IDLE
	c._animate(0.05)
	check(not c.is_shown(P.P_KNIFE), "and puts it away")
	var g := rig_for("guest:date")
	g.anim = A.READ
	g.seated = true
	g._animate(0.05)
	check(g.is_shown(P.P_MENU), "reading shows a menu")
	# Different loads, different poses.
	var poses := {}
	for hk in [&"light", &"plate", &"stack", &"crate", &"heavy", &"fixture"]:
		var h := rig_for("player:2~carry=%s" % hk)
		for i in 20:
			h._animate(0.05)
		poses[str(h.skeleton().get_bone_pose_rotation(P.ARM_R)) + str(h.skeleton().get_bone_pose_rotation(P.TORSO))] = true
		h.queue_free()
	check(poses.size() == 6, "six kinds of load, six carrying poses (%d)" % poses.size())


func t_cosmetics() -> void:
	print("-- cosmetics")
	check(Profile.COSMETICS.size() >= 27, "the profile has at least 27 cosmetics (%d)" % Profile.COSMETICS.size())
	var base := CharacterLooks.resolve(CharacterLooks.player(0, {}))
	for id in Profile.COSMETICS:
		var kind := String(Profile.COSMETICS[id]["kind"])
		var app := CharacterLooks.player(0, {kind: String(id)})
		var r := CharacterRig.new()
		r.build(app)
		var lk := r.look
		var ok := r.body().mesh.get_surface_count() == 1
		match kind:
			"hat":
				ok = ok and lk["hat"] == CharacterLooks.HAT_SHAPES.get(id, &"?")
			"apron":
				ok = ok and (lk["palette"][P.APRON] as Color).is_equal_approx(Color(String(Profile.COSMETICS[id]["color"])))
			"badge":
				ok = ok and ((id == &"badge_none") == not (lk["extras"] as Array).has(CharacterLooks.BADGE_SHAPES.get(id, &"-")))
		check(ok, "cosmetic %s is drawn" % id)
		if id != &"badge_none" and id != &"apron_white":
			check(lk["key"] != base["key"], "cosmetic %s changes the look" % id)
		r.free()
	# Picks come from the profile, and travel to other screens.
	for id in [&"hat_crown", &"apron_gold", &"badge_star"]:
		Profile.unlock_cosmetic(id)
	Profile.set_choice(0, "hat", &"hat_crown")
	Profile.set_choice(0, "apron", &"apron_gold")
	check(CharacterMoves.local_picks(0) == {"hat": "hat_crown", "apron": "apron_gold"}, "a player's picks are read from the profile")
	check(CharacterMoves.local_picks(1).is_empty(), "a player who never picked keeps the classic look")
	var pc: PlayerCharacter = preload("res://scenes/player/player.tscn").instantiate()
	add_child(pc)
	check(pc.rig.look["hat"] == &"crown", "the local player wears the crown")
	check(pc.get_state().get("cos", {}).get("hat", "") == "hat_crown", "picks travel in the player's state")
	var other: PlayerCharacter = preload("res://scenes/player/player.tscn").instantiate()
	other.peer_id = 99
	add_child(other)
	other.set_state({"i": 2, "peer": 99, "n": "Remote", "cos": {"hat": "hat_captain", "badge": "nonsense"}})
	check(other.rig.look["hat"] == &"captain", "another player's picks show here")
	check(not CharacterMoves.cosmetics_of(other).has("badge"), "unknown cosmetics are ignored")
	pc.queue_free()
	other.queue_free()


func t_variety() -> void:
	print("-- variety")
	for id in [&"regular_folks", &"tourists", &"sports_fans"]:
		var a := CharacterLooks.dress_guest(id, CharacterSamples.guest_base(id, 3))
		var b := CharacterLooks.dress_guest(id, CharacterSamples.guest_base(id, 3))
		check(str(a) == str(b), "%s: the same guest dresses the same way every time" % id)
		var looks := {}
		for n in 8:
			looks[CharacterLooks.resolve(CharacterLooks.dress_guest(id, CharacterSamples.guest_base(id, n)))["key"]] = true
		check(looks.size() >= 6, "%s: eight guests, %d different looks" % [id, looks.size()])
	var r1 := CharacterRig.new()
	r1.build(CharacterSamples.appearance("guest:student:4"))
	var r2 := CharacterRig.new()
	r2.build(CharacterSamples.appearance("guest:student:4"))
	check(r1.body().mesh == r2.body().mesh, "identical people share one mesh")
	r1.free()
	r2.free()


func _count_meshes(n: Node) -> int:
	var c := 1 if n is MeshInstance3D else 0
	for ch in n.get_children():
		c += _count_meshes(ch)
	return c


func t_budget() -> void:
	print("-- budget")
	for key in ["guest:tourists", "kid:family:2", "staff:stocker", "player:4:hat_crown+apron_striped+badge_heart", "alien:student:1"]:
		var r := rig_for(key)
		check(_count_meshes(r) == 1, "%s is one mesh instance (was 10)" % key)
		var verts := (r.body().mesh as ArrayMesh).surface_get_array_len(0)
		check(verts < 16000, "%s stays light (%d vertices)" % [key, verts])
		r.queue_free()


func t_rates() -> void:
	print("-- animation rate")
	var near := rig_for("guest:commuter")
	var far := rig_for("guest:commuter:1")
	var off := rig_for("guest:commuter:2")
	near.force_tier = 0
	far.force_tier = 1
	off.force_tier = 2
	for r in [near, far, off]:
		r._update_tier()
		r._evals = 0
	for i in 60:
		for r in [near, far, off]:
			r._process(1.0 / 60.0)
	check(near.pose_count() == 60, "on-screen people pose every frame (%d)" % near.pose_count())
	check(far.pose_count() >= 25 and far.pose_count() <= 31, "far people pose at 30 Hz (%d)" % far.pose_count())
	check(off.pose_count() >= 5 and off.pose_count() <= 7, "off-screen people pose at 6 Hz (%d)" % off.pose_count())
	check((far.body().mesh as ArrayMesh).surface_get_array_len(0) < (near.body().mesh as ArrayMesh).surface_get_array_len(0), "far people use a simpler body")
	# Without forcing: a camera looking away means off screen.
	var cam := Camera3D.new()
	add_child(cam)
	cam.position = Vector3(0, 5, 10)
	cam.look_at(Vector3(0, 5, 30))
	cam.current = true
	var auto := rig_for("guest:critic")
	auto._update_tier()
	check(auto.lod_tier() == 2, "a person behind the camera is off screen")
	cam.look_at(Vector3(0, 0.8, 0))
	auto._update_tier()
	check(auto.lod_tier() == 0, "and on screen when the camera turns to them")
	cam.queue_free()


func t_customer_moods() -> void:
	print("-- guests' bodies")
	var c := Customer.new()
	c.archetype = Content.archetype(&"family")
	add_child(c)
	c.setup_look(CharacterSamples.guest_base(&"family", 0))
	c.seated = true
	c.anim = A.SIT
	c.bubble = "r:burger"
	c.mood = 0.3
	check(c._visual_anim(false) == A.IMPATIENT, "a guest kept waiting crosses their arms")
	c.anim = A.THINK
	check(c._visual_anim(false) == A.READ, "a seated guest choosing reads the menu")
	c.bubble = "pay"
	c.anim = A.SIT
	c.mood = 0.9
	check(c._visual_anim(false) == A.PAY, "paying holds out the money")
	c.bubble = "angry"
	check(c._visual_anim(true) == A.UPSET, "an angry guest storms out")
	c.bubble = "happy"
	c._process(0.016)
	check(c.rig.delight, "a delighted guest leaves with a bounce")
	check(c.appearance.get("outfit") == null, "the replicated look stays the basic one")
	c.queue_free()


func t_player_moves() -> void:
	print("-- player moves")
	check(CharacterMoves.held_kind(null) == &"", "empty hands")
	var pc: PlayerCharacter = preload("res://scenes/player/player.tscn").instantiate()
	pc.input_override = true
	add_child(pc)
	var mate: PlayerCharacter = preload("res://scenes/player/player.tscn").instantiate()
	mate.input_override = true
	add_child(mate)
	CharacterMoves.on_acted(pc, null, InteractionSystem.VERB_ALT, "Ping")
	check(pc.action_anim == A.PING, "a ping points")
	CharacterMoves.on_acted(pc, mate, InteractionSystem.VERB_ALT, "Toss")
	check(pc.action_anim == A.TOSS and mate.action_anim == A.CATCH, "a toss throws, and the mate catches")
	pc.queue_free()
	mate.queue_free()


func t_bubbles() -> void:
	print("-- bubbles")
	for code in ["think", "order", "angry", "pay", "happy", "wait", "r:burger"]:
		var b := ThoughtBubble.make(code)
		add_child(b)
		check(b.get_child_count() >= 3, "bubble %s builds" % code)
		b.queue_free()
	var o := ThoughtBubble.make("order")
	add_child(o)
	check(o._dial != null, "waiting bubbles carry a patience dial")
	var full: Texture2D = o._dial.texture
	o.set_patience(0.1)
	check(o._dial.texture != full and o.is_low() and o._alert.visible, "low patience empties the dial and raises a \"!\"")
	o.queue_free()
	check(ThoughtBubble._dial_tex(2, true) != ThoughtBubble._dial_tex(2, false), "colour-blind assist draws the dial differently")
	check(not ThoughtBubble.has_dial("think") and not ThoughtBubble.has_dial("angry"), "only waits have a dial")
	Settings.autosave = false
	Settings.set_value("reduce_flashing", true)
	var calm := ThoughtBubble.make("order")
	add_child(calm)
	calm.set_patience(0.05)
	calm._process(0.1)
	calm._process(0.1)
	check(calm._spr.position.x == 0.0, "with reduced flashing a low bubble keeps still")
	Settings.set_value("reduce_flashing", false)
	calm.queue_free()
