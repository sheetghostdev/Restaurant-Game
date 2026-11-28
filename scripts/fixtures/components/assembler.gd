class_name Assembler
extends Machine
## Builds one chosen dish, again and again. Set it like a filter: USE while
## holding a finished example copies that exact dish (the recipe and the same
## extras); USE with empty hands clears it. Belts and arms bring it a clean
## plate (or cup) and the ingredients, from behind or the sides; it refuses
## anything else with a plain reason, lays the food on in the right order and
## puts the finished dish out of its front. A picture above it shows what it
## is making and, below that, what it is still waiting for.
##
## Rules (MakingRules, docs/dev/MACHINES.md "Making"): nothing raw, burnt or
## spoiled goes on a dish; layered dishes go on in their order; a pizza is
## built raw and handed on to an oven line; a latte is built up to its pour
## and handed on to the coffee machine; a dish that needs a station's portion
## first (a slice of pie) must arrive with it on.
##
## Slots: 0 out (the finished dish), 1 the dish being built, 2.. the tray
## where ingredients wait their turn.

const OUT := 0
const WORK := 1
const TRAY := 2

## Seconds to lay one thing on the dish.
@export var place_time := 0.6:
	get: return place_time / (stat_mul(&"arm_speed") * stat_mul(&"assembler_speed"))   # hook: U1
## Where the picture of the dish floats (local space).
@export var sign_pos := Vector3(0, 1.38, -0.3)

## The order code it makes (MakingRules.code_of), "" when not set.
var job := ""
var t := 0.0
var _sign: Node3D
var _shown_sign := "~"
var _shown_missing := "~"
var _look_t := 0.0


func _ready() -> void:
	super._ready()
	takes_input = true


func out_slot() -> ItemSlot:
	return fixture.slot(OUT)


func work_slot() -> ItemSlot:
	return fixture.slot(WORK)


func dish() -> DishItem:
	var s := work_slot()
	return s.item as DishItem if s and s.item is DishItem else null


func tray() -> Array[ItemSlot]:
	var out: Array[ItemSlot] = []
	for i in range(TRAY, fixture.slots.size()):
		out.push_back(fixture.slots[i])
	return out


func _free_tray() -> ItemSlot:
	for s in tray():
		if s.item == null:
			return s
	return null


## The code the dish in progress is being built for (TicketAssembler: the
## ticket it has claimed).
func current_code() -> String:
	return job


## Codes whose needs it takes ingredients for: its own job twice (the dish
## it is building and the next one, so one line carrying two kinds of thing
## never jams waiting for the other); a ticket assembler adds the other
## tickets waiting.
func intake_codes() -> Array:
	return [job, job] if job != "" else []


# -----------------------------------------------------------------------------
# What it still needs
# -----------------------------------------------------------------------------

## Ids waiting on the tray (a batch counts as its portion).
func staged_ids() -> Array[StringName]:
	var out: Array[StringName] = []
	for s in tray():
		if s.item is FoodItem:
			var f := s.item as FoodItem
			out.push_back(f.def.portion_item if MakingRules.serves_portions(f.def) else f.def_id)
	return out


## How many more of `id` it would take now, across the codes it works for.
func wanted(id: StringName) -> int:
	var codes := intake_codes()
	if codes.is_empty():
		return 0
	var total := 0
	# Food that melts is only taken for the dish being built: it would melt
	# waiting on the tray for the next one.
	var d := Content.item(id)
	if d and d.melt_seconds > 0.0:
		codes = codes.slice(0, 1)
		# ...and only once the rest of that dish is here: a scoop taken while
		# the fudge was still on its way melted on the tray (hook: X1).
		if dish() == null or codes[0] != current_code():
			return 0
		for left in MakingRules.minus(remaining(), staged_ids()):
			var ld := Content.item(left)
			if ld == null or ld.melt_seconds <= 0.0:
				return 0
	for k in codes.size():
		var n := MakingRules.count_in(MakingRules.needs(codes[k]), id)
		if k == 0 and dish():
			n -= MakingRules.count_in(dish().content_ids(), id)
		total += maxi(n, 0)
	return total - MakingRules.count_in(staged_ids(), id)


## What the dish in progress still lacks that the assembler adds itself.
func remaining() -> Array[StringName]:
	var code := current_code()
	var out: Array[StringName] = []
	if code == "":
		return out
	var have: Array = dish().content_ids() if dish() else []
	for id in MakingRules.minus(MakingRules.needs(code), have):
		if MakingRules.station_kind(id) == "":
			out.push_back(id)
	return out


## What it is waiting for: the container (if none yet) and the ingredients
## not on the dish or the tray. Kind keys for the picture and the words.
func missing() -> Array[String]:
	var out: Array[String] = []
	var code := current_code()
	var r := MakingRules.recipe_of(code)
	if r == null:
		return out
	if dish() == null:
		out.push_back(r.container)
	var before := []
	for id in MakingRules.needs(code):
		if MakingRules.station_kind(id) == "before" and (dish() == null or not dish().content_ids().has(id)):
			before.push_back(id)
	if not before.is_empty() and dish() == null:
		out[0] = "%s:%s" % [r.container, before[0]]
	for id in MakingRules.minus(remaining(), staged_ids()):
		out.push_back(_key_for(id))
	return out


## The kind key a filter would show for `id` at its right stage.
static func _key_for(id: StringName) -> String:
	var d := Content.item(id)
	if d and d.cook_profile and not MakingRules.cooked_on_dish(d):
		return "%s@%d" % [id, d.cook_profile.perfect_stage]
	return String(id)


static func _words(key: String) -> String:
	if key.begins_with("plate:") or key.begins_with("mug:"):
		var parts := key.split(":")
		var cup := "a plate" if parts[0] == "plate" else "a %s" % DishPlating.cup_word().to_lower()
		return "%s with %s on" % [cup, Automation.with_article(parts[1])]
	if key == "mug":
		return "a clean %s" % DishPlating.cup_word().to_lower()
	if key == "plate":
		return "a clean plate"
	var n := Automation.with_article(key)
	for w in ["a chopped ", "a sliced "]:
		if n.begins_with(w):
			return n.substr(2)
	return n


# -----------------------------------------------------------------------------
# Taking things
# -----------------------------------------------------------------------------

## Why it won't take `it` from `from` ("" when it will). Reads after "The
## assembler in front ...".
func intake_refusal(it: Item, from := Automation.NO_CELL) -> String:
	if it == null:
		return "is full"
	if from != Automation.NO_CELL and side_of(from) == fixture.front_dir():
		return "only takes things from behind and the sides"
	if intake_codes().is_empty():
		return idle_refusal()
	if it is CrateItem:
		return "doesn't open crates (put a hopper in front of it)"
	if it is DishItem:
		return _dish_refusal(it as DishItem)
	if it is FoodItem:
		return _food_refusal(it as FoodItem)
	return "only takes dishes and food"


func idle_refusal() -> String:
	return "isn't set yet (USE while holding a finished dish)"


func _dish_refusal(d: DishItem) -> String:
	if d.dirty:
		return "won't take dirty dishes"
	if not d.is_single():
		return "takes one dish at a time"
	if work_slot().item != null:
		return "already has a dish to fill"
	var code := code_for_dish(d)
	if code == "":
		if d.contents.is_empty():
			var want := _containers()
			if want.is_empty():
				return "needs a dish with something on it already"
			return "needs %s" % ("a plate" if want.has("plate") else "a %s" % DishPlating.cup_word().to_lower())
		return "won't take that: it isn't on its way to %s" % _goal_words()
	return ""


## Containers it would start a dish in right now.
func _containers() -> Array:
	var out := []
	for c in intake_codes():
		var r := MakingRules.recipe_of(c)
		if r and not _needs_before(c) and not out.has(r.container):
			out.push_back(r.container)
	return out


func _needs_before(code: String) -> bool:
	for id in MakingRules.needs(code):
		if MakingRules.station_kind(id) == "before":
			return true
	return false


## The code a dish handed to it would be built for, or "" if it doesn't fit.
func code_for_dish(d: DishItem) -> String:
	for c in intake_codes():
		if _dish_fits(d, c):
			return c
	return ""


func _dish_fits(d: DishItem, code: String) -> bool:
	var r := MakingRules.recipe_of(code)
	if r == null or RecipeManager.container_of(d) != r.container:
		return false
	var have := d.content_ids()
	var n := MakingRules.needs(code)
	if not MakingRules.within(have, n):
		return false
	if r.layered and not r.is_partial(have):
		return false
	for c in d.contents:
		if c.get("sd", false):
			return false
	# A dish that needs a station's portion first must bring it.
	for id in n:
		if MakingRules.station_kind(id) == "before" and not have.has(id):
			return false
	# Nothing the drink machine pours may be in before the rest.
	for id in have:
		if MakingRules.station_kind(id) == "after":
			return false
	return true


func _goal_words() -> String:
	var codes := []
	for k in intake_codes():
		if not codes.has(k):
			codes.push_back(k)
	if codes.size() == 1:
		return "a " + MakingRules.job_name(codes[0]).to_lower()
	return "any dish on the tickets"


func _food_refusal(f: FoodItem) -> String:
	var bad := MakingRules.plate_refusal(f)
	if bad != "":
		return bad
	var name := f.def.display_name.to_lower()
	if f.def.portions > 0:
		if not MakingRules.serves_portions(f.def):
			return "can't use a whole %s" % name
		var pid := f.def.portion_item
		if wanted(pid) <= 0:
			return "doesn't need %s" % name
		if not MakingRules.batch_ready(f):
			return "won't take %s until it's baked" % name
		return "" if _free_tray() else "has no room on its tray"
	match MakingRules.station_kind(f.def_id):
		"after":
			return "can't add %s: a drink machine pours it" % name
		"before":
			return "can't add %s: it is served onto the dish at its station" % name
	if wanted(f.def_id) <= 0:
		for c in intake_codes():
			if MakingRules.needs(c).has(f.def_id):
				# Say what it is waiting for instead, so a belt stuck behind
				# this shows the real problem (hook: X1).
				var m := missing()
				if not m.is_empty() and _key_for(f.def_id) != m[0]:
					return "already has enough %s and is waiting for %s" % [name, _words(m[0])]
				return "already has enough %s" % name
		return "doesn't need %s" % Automation.with_article(Automation.kind_key(f))
	if _free_tray() == null:
		return "has no room on its tray"
	return ""


func machine_insert(it: Item, from: Vector2i) -> bool:
	if intake_refusal(it, from) != "":
		return false
	if it is DishItem:
		work_slot().put(it)
		on_dish_in(it as DishItem)
	else:
		_free_tray().put(it)
	it.mark_dirty()
	t = 0.0
	fixture.mark_dirty()
	return true


## A dish just arrived (TicketAssembler picks its ticket here).
func on_dish_in(_d: DishItem) -> void:
	pass


func refuse_reason(it: Item, from: Vector2i) -> String:
	var r := intake_refusal(it, from)
	return r if r != "" else "is full"


func has_room(from: Vector2i) -> bool:
	if from != Automation.NO_CELL and side_of(from) == fixture.front_dir():
		return false
	if intake_codes().is_empty():
		return false
	return work_slot().item == null or _free_tray() != null


## Would it take something of this kind right now? (Dispensers and the scoop
## arm ask, so they only hand over what is wanted.) `key` is a kind key:
## "plate", "mug", "ice_cream", "patty@2".
func wants(key: String) -> bool:
	if intake_codes().is_empty():
		return false
	if key == "plate" or key == "mug":
		return work_slot().item == null and _containers().has(key)
	var at := key.find("@")
	var id := StringName(key if at < 0 else key.substr(0, at))
	return wanted(id) > 0 and _free_tray() != null and MakingRules.station_kind(id) == ""


func machine_extract(_to: Vector2i) -> Item:
	var s := out_slot()
	if s.item == null:
		return null
	fixture.mark_dirty()
	return s.take()


func machine_peek() -> String:
	var s := out_slot()
	return Automation.kind_key(s.item) if s.item else ""


func output_cells() -> Array[Vector2i]:
	return [fixture.front_cell()]


# -----------------------------------------------------------------------------
# Working
# -----------------------------------------------------------------------------

func machine_tick(delta: float) -> void:
	if not check_working():
		return
	refresh_job(delta)
	var out := out_slot()
	if out.item:
		var held := true
		if neighbour(fixture.front_dir()) == null:
			set_status(Lamp.WAIT, "Done: take %s" % out.item.display_name().to_lower())
		else:
			var what := out.item.display_name().to_lower()
			if pass_slot(out, fixture.front_dir()):
				set_status(Lamp.GO, "Handed on %s" % what)
				fixture.mark_dirty()
				held = false
		if held:
			# The finished dish waits in the out spot; meanwhile the next one
			# is built (taking its plate and food) and waits on the work spot
			# (hook: X1). The lamp keeps saying why the first can't leave.
			var l0 := asked
			var w0 := why
			_build(delta)
			if asked != Lamp.STOP or l0 == Lamp.STOP:
				set_status(l0, w0)
			return
	_build(delta)


## One step of putting the dish on the work spot together.
func _build(delta: float) -> void:
	var code := current_code()
	if code == "":
		set_status(Lamp.IDLE, idle_text())
		return
	for s in tray():
		if s.item and s.item.spoiled:
			set_status(Lamp.STOP, "%s went off: take it out (GRAB)" % s.item.def.display_name)
			return
	var d := dish()
	if d == null:
		set_status(Lamp.WAIT, _waiting_text())
		return
	var left := remaining()
	if left.is_empty():
		_finish(d, code)
		return
	var s2 := _next_from_tray(d, code)
	if s2 == null:
		t = 0.0
		set_status(Lamp.WAIT, _waiting_text())
		return
	t += delta
	if t < place_time:
		set_status(Lamp.GO, "Building %s" % MakingRules.job_name(code).to_lower())
		return
	t = 0.0
	var it := s2.item
	if it is FoodItem and MakingRules.serves_portions((it as FoodItem).def):
		(it as FoodItem).give_portion(d)
	else:
		d.receive(it)
	Audio.play_at(&"putdown", fixture.global_position, -10.0, 1.2)
	d.mark_dirty()
	fixture.mark_dirty()
	set_status(Lamp.GO, "Building %s" % MakingRules.job_name(code).to_lower())
	if remaining().is_empty():
		_finish(d, code)


## Subclasses: keep the job up to date (TicketAssembler reads tickets).
func refresh_job(_delta: float) -> void:
	pass


func idle_text() -> String:
	return "Not set: USE while holding a finished dish"


## The tray slot holding what goes on next, or null.
func _next_from_tray(d: DishItem, code: String) -> ItemSlot:
	var r := MakingRules.recipe_of(code)
	var left := remaining()
	if left.is_empty() or r == null:
		return null
	var want: Array[StringName] = []
	if r.layered:
		var nxt := r.next_layer(d.content_ids())
		if nxt != &"":
			want.push_back(nxt)
	else:
		# Anything that melts goes on last, just before the dish leaves.
		var firm: Array[StringName] = []
		for id in left:
			var def := Content.item(id)
			if def == null or def.melt_seconds <= 0.0:
				firm.push_back(id)
		want = firm if not firm.is_empty() else left
	for s in tray():
		if s.item is FoodItem:
			var f := s.item as FoodItem
			var id := f.def.portion_item if MakingRules.serves_portions(f.def) else f.def_id
			if want.has(id) and MakingRules.plate_refusal(f) == "":
				return s
	return null


func _finish(d: DishItem, code: String) -> void:
	if out_slot().item != null:
		set_status(Lamp.WAIT, "Done: waiting to hand the last one on")
		return
	out_slot().put(work_slot().take())
	d.mark_dirty()
	t = 0.0
	Audio.play_at(&"ding", fixture.global_position, -6.0)
	var w := world()
	if w and w.fx:
		w.fx.sparkle(fixture.global_position + Vector3(0, 1.0, 0), Color("ffe08a"))
	on_built(d, code)
	var after := []
	for id in MakingRules.minus(MakingRules.needs(code), d.content_ids()):
		if MakingRules.station_kind(id) == "after":
			after.push_back(Content.display_name(id).to_lower())
	if after.is_empty():
		set_status(Lamp.GO, "Made %s" % MakingRules.job_name(code).to_lower())
	else:
		set_status(Lamp.GO, "Built it: the %s goes in at the drink machine" % " and ".join(after))
	fixture.mark_dirty()
	if neighbour(fixture.front_dir()):
		pass_slot(out_slot(), fixture.front_dir())


## Subclasses: a dish for `code` just went to the out spot.
func on_built(_d: DishItem, _code: String) -> void:
	pass


func _waiting_text() -> String:
	var m := missing()
	if m.is_empty():
		return "Waiting"
	var words := []
	for k in mini(m.size(), 3):
		words.push_back(_words(m[k]))
	if m.size() > 3:
		words.push_back("%d more" % (m.size() - 3))
	return "Waiting for %s" % ", ".join(words)


# -----------------------------------------------------------------------------
# Players
# -----------------------------------------------------------------------------

func set_job(code: String) -> void:
	job = code
	t = 0.0
	why = ""
	if fixture:
		fixture.mark_dirty()


func query(actor: Node, verb: int) -> Dictionary:
	var held: Item = actor.held()
	if verb == GameConst.Verb.USE:
		return _use_query(held)
	if verb != GameConst.Verb.GRAB:
		return {}
	if held:
		var r := intake_refusal(held)
		if r == "":
			return {"label": "Put in %s" % held.display_name().to_lower()}
		return {"label": "It " + r, "blocked": true}
	var it := _takeable()
	if it:
		return {"label": "Take %s" % it.display_name().to_lower()}
	return {}


func _use_query(held: Item) -> Dictionary:
	if held is DishItem:
		var code := MakingRules.example_code(held as DishItem)
		if code == "":
			return {"label": "Show it a finished dish", "blocked": true}
		if code == job:
			return {"label": "Already making %s" % MakingRules.job_name(code).to_lower(), "blocked": true}
		return {"label": "Make %s" % MakingRules.job_name(code).to_lower()}
	if held:
		return {"label": "Hold a finished dish to set it", "blocked": true}
	if job != "":
		return {"label": "Stop making %s" % MakingRules.job_name(job).to_lower()}
	return {}


func perform(actor: Node, verb: int, _delta: float) -> bool:
	var held: Item = actor.held()
	if verb == GameConst.Verb.USE:
		if not Net.is_authority():
			return false
		if held is DishItem:
			var code := MakingRules.example_code(held as DishItem)
			if code == "" or code == job:
				return false
			set_job(code)
		elif held == null and job != "":
			set_job("")
		else:
			return false
		Audio.play_at(&"ui_click", fixture.global_position)
		return true
	if verb != GameConst.Verb.GRAB:
		return false
	if held:
		if intake_refusal(held) != "":
			return false
		var it: Item = actor.take_held()
		if not machine_insert(it, Automation.NO_CELL):
			actor.hold(it)
			return false
		Audio.play_at(&"putdown", fixture.global_position)
		return true
	var got := _takeable()
	if got == null:
		return false
	actor.hold(got)
	got.mark_dirty()
	fixture.mark_dirty()
	Audio.play_at(&"pickup", fixture.global_position)
	return true


## What empty hands take: the finished dish, then a spoiled or unwanted
## thing off the tray, then the dish being built, then the newest tray item.
func _takeable() -> Item:
	if out_slot().item:
		return out_slot().item
	for s in tray():
		if s.item and (s.item.spoiled or (s.item is FoodItem and _unwanted(s.item as FoodItem))):
			return s.item
	if work_slot().item:
		return work_slot().item
	var ts := tray()
	for i in range(ts.size() - 1, -1, -1):
		if ts[i].item:
			return ts[i].item
	return null


func _unwanted(f: FoodItem) -> bool:
	var id := f.def.portion_item if MakingRules.serves_portions(f.def) else f.def_id
	for c in intake_codes():
		if MakingRules.needs(c).has(id):
			return false
	return true


func status_text() -> String:
	if why == "":
		return ""
	if job == "":
		return why
	return "Makes %s · %s" % [MakingRules.job_name(job).to_lower(), why]


# -----------------------------------------------------------------------------
# Look: the picture of the dish and what it waits for
# -----------------------------------------------------------------------------

func _process(delta: float) -> void:
	if fixture == null or not is_inside_tree():
		return
	# The picture only changes when the job or the dish does: look four
	# times a second, not every frame.
	_look_t -= delta
	if _look_t > 0.0:
		return
	_look_t = 0.25
	var code := current_code()
	var m: Array[String] = []
	if code != "":
		m = missing()
	var mkey := ",".join(m.slice(0, 3))
	if code == _shown_sign and mkey == _shown_missing:
		return
	_shown_sign = code
	_shown_missing = mkey
	_build_sign(code, m)


func _build_sign(code: String, m: Array) -> void:
	if _sign:
		_sign.queue_free()
		_sign = null
	_sign = Node3D.new()
	_sign.position = sign_pos
	fixture.add_child(_sign)
	_sign.add_child(Models.instance(&"assembler_sign"))
	var r := MakingRules.recipe_of(code)
	if r == null:
		_sign.add_child(Models.instance(&"filter_any"))
		return
	var pic := DishPlating.make_order_model(r, RecipeManager.parse_code(code)["extras"])
	pic.position = Vector3(0, 0.05, 0)
	pic.scale = Vector3.ONE * 0.8
	_sign.add_child(pic)
	DishPlating.apply_colors.call_deferred(pic)
	# What it still waits for: small pictures on an amber shelf below.
	var n := mini(m.size(), 3)
	for k in n:
		var info := _picture_of(m[k])
		if info.is_empty():
			continue
		var x := (k - (n - 1) * 0.5) * 0.2
		var cup := Models.instance(&"assembler_wait")
		cup.position = Vector3(x, -0.24, 0.12)
		_sign.add_child(cup)
		var pm := Models.instance(info["model"])
		pm.position = Vector3(x, -0.21, 0.12)
		pm.scale = Vector3.ONE * float(info["scale"]) * 0.55
		_sign.add_child(pm)
		if info.has("color"):
			_tint.call_deferred(pm, info["color"])


func _picture_of(key: String) -> Dictionary:
	if key.begins_with("plate:") or key.begins_with("mug:"):
		key = key.split(":")[0]
	if key == "mug":
		return {"model": DishPlating.vessel_key([]), "scale": 0.9}
	return Automation.kind_model(key)


static func _tint(n: Node3D, col: Color) -> void:
	if not is_instance_valid(n) or not n.is_inside_tree():
		return
	for mi in Item._mesh_instances(n):
		mi.set_instance_shader_parameter(&"mult", Vector3(col.r, col.g, col.b))


# -----------------------------------------------------------------------------
# State
# -----------------------------------------------------------------------------

func get_state() -> Dictionary:
	var d := super.get_state()
	if job != "":
		d["j"] = job
	return d


func set_state(d: Dictionary) -> void:
	super.set_state(d)
	job = String(d.get("j", ""))
