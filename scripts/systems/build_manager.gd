class_name BuildManager
extends Node
## Build mode: lifting, carrying, rotating and placing fixtures; unpacking
## purchased equipment; buying expansions, upgrades and staff; and knocking
## doorways through walls. Construction only happens in calm phases.

const KNOCK_COST := 60.0
const BRICK_COST := 30.0
const HATCH_COST := 25.0      ## An item hatch in a wall. # hook: A1
const DEAL_COUNT := 3
const DEAL_MULT := 0.65     ## supplier deals: 35% off
const REP_CALL_PRICE := 20.0

var world: GameWorld
var upgrades := {}          ## upgrade id -> level owned
var blueprints: Array[StringName] = []   ## plans owned (the Workshop)
## Supplier deals: each day the supplier puts a few pieces of equipment on
## sale (seeded by the day, so everyone sees the same). Calling the rep
## swaps them for others, for a fee that goes up with every call that day.
## The rest of the catalog is always there at full price.
var deals: Array[StringName] = []
var rep_calls := 0
## The day whose saved deals a load restored; the next roll for it is skipped.
var _keep_deals_day := -1
var _ghosts := {}           ## player -> Node3D
var _wall_handles: Array[WallHandle] = []

## Upgrades or plans were bought (or arrived from the host).
signal purchases_changed


func _ready() -> void:
	world = get_parent().get_parent() as GameWorld
	Events.phase_changed.connect(_on_phase)


## Upgrade levels and owned plans. Stats are not saved: they are rebuilt
## from these on load.
func save_data() -> Dictionary:
	var u := {}
	for k in upgrades:
		u[String(k)] = upgrades[k]
	var b := []
	for k in blueprints:
		b.push_back(String(k))
	var dl := []
	for x in deals:
		dl.push_back(String(x))
	var day_no: int = world.day.day if world and world.day else 0
	return {"upgrades": u, "blueprints": b, "deals": dl, "rep_calls": rep_calls, "deals_day": day_no}


## Accepts {} and saves from before levels and plans existed
## ({"upgrades": {"more_plates": 2}} is two purchases of More Plates). A
## save without plans keeps the plans for any machine already in the
## restaurant. Unknown ids are skipped with a warning.
func load_data(d: Dictionary) -> void:
	upgrades.clear()
	var u = d.get("upgrades", {})
	if u is Dictionary:
		for k in u:
			var ud := Content.upgrade(StringName(k))
			if ud == null:
				ud = _upgrade_granting(String(k))   # saved by effect name ("extra_plates")
			if ud == null:
				push_warning("Save: unknown upgrade %s skipped" % k)
				continue
			var lvl := maxi(int(u[k]), 0)
			if not ud.unlimited():
				lvl = mini(lvl, ud.max_level)
			if lvl > 0:
				upgrades[ud.id] = lvl
	blueprints.clear()
	if d.has("blueprints"):
		for x in d["blueprints"]:
			if Content.blueprint(StringName(x)) == null:
				push_warning("Save: unknown blueprint %s skipped" % x)
			elif not blueprints.has(StringName(x)):
				blueprints.push_back(StringName(x))
	else:
		_grant_plans_for_owned_parts()
	# Today's supplier deals and the rep's fee (old saves have neither).
	_keep_deals_day = -1
	if d.has("deals") and d["deals"] is Array:
		deals.clear()
		for x in d["deals"]:
			if Content.fixture(StringName(x)) != null:
				deals.push_back(StringName(x))
		rep_calls = maxi(int(d.get("rep_calls", 0)), 0)
		_keep_deals_day = int(d.get("deals_day", -1))
	_refresh_stats()
	_publish_purchases()
	purchases_changed.emit()


func _upgrade_granting(grant: String) -> UpgradeDef:
	for u in Content.sorted_values(Content.upgrades):
		var g := (u as UpgradeDef).all_grants()
		if g.has(grant) or g.has(StringName(grant)):
			return u
	return null


## Old saves: keep the plans for any machine the restaurant already has.
func _grant_plans_for_owned_parts() -> void:
	if world == null or world.grid == null:
		return
	for b in Content.sorted_values(Content.blueprints):
		var bp := b as BlueprintDef
		for fid in bp.unlocks:
			if not world.grid.fixtures_of(fid).is_empty():
				_own_plans(bp.id)
				break


func _own_plans(id: StringName) -> void:
	var bp := Content.blueprint(id)
	if bp == null or blueprints.has(id):
		return
	blueprints.push_back(id)
	for r in bp.requires:
		_own_plans(r)


func upgrade_level(id: StringName) -> int:
	return int(upgrades.get(id, 0))


func has_upgrade(id: StringName) -> bool:
	return upgrade_level(id) > 0


func has_blueprint(id: StringName) -> bool:
	return blueprints.has(id)


# -----------------------------------------------------------------------------
# Lifting & placing fixtures
# -----------------------------------------------------------------------------

func placement_cell(p: Node3D) -> Vector2i:
	var fwd: Vector3 = p.facing_dir()
	var c := GameConst.world_to_cell(p.global_position + fwd * 0.95)
	var pc := GameConst.world_to_cell(p.global_position)
	if c == pc:
		c = GameConst.world_to_cell(p.global_position + fwd * 1.4)
	return c


func _cell_clear_of_items(c: Vector2i) -> bool:
	for it in world.items_root.get_children():
		if it is Item and GameConst.world_to_cell((it as Item).global_position) == c:
			return false
	for a in get_tree().get_nodes_in_group(&"actors"):
		if GameConst.world_to_cell((a as Node3D).global_position) == c:
			return false
	return true


func can_place_at(c: Vector2i, def: FixtureDef, ignore: Fixture = null) -> bool:
	return world.grid.can_place(c, def, ignore) and _cell_clear_of_items(c) and Serving.placement_refusal(world, c, def, ignore) == ""   # hook: A3 (keep a way to every table)


func try_lift(p: PlayerCharacter, f: Fixture) -> bool:
	if not world.is_calm() or p.carried_fixture or p.held() or not f.can_lift():
		return false
	world.grid.vacate(f)
	f.set_lifted(true)
	f.get_parent().remove_child(f)
	p.add_child(f)
	f.position = Vector3(0, 0.55, 0.62)
	f.rotation = Vector3(0, f.rot * PI * 0.5 - p.rotation.y, 0)
	f.scale = Vector3.ONE * 0.75
	f.carrier_id = p.net_id
	p.carried_fixture = f
	Audio.play_at(&"build_lift", f.global_position)
	f.mark_dirty()
	world.customers.mark_tables_dirty()
	return true


func rotate_carried(p: PlayerCharacter) -> void:
	var f := p.carried_fixture
	if f == null:
		return
	f.rot = (f.rot + 1) % 4
	# The carried model faces its landing direction (clients do the same in
	# Fixture.set_location).
	var holder := f.get_parent() as Node3D
	if holder:
		f.rotation = Vector3(0, f.rot * PI * 0.5 - holder.rotation.y, 0)
	Audio.play_at(&"ui_click", f.global_position)
	f.mark_dirty()


func try_place_carried(p: PlayerCharacter) -> bool:
	var f := p.carried_fixture
	if f == null:
		return false
	var c := placement_cell(p)
	if not can_place_at(c, f.def, f):
		Audio.play_at(&"error", p.global_position)
		var why := Serving.placement_refusal(world, c, f.def, f)   # hook: A3
		if why != "":   # hook: A3
			Net.notify_peer(p.peer_id, why, &"error")   # hook: A3
		return false
	_put_down(p, f, c)
	return true


func _put_down(p: PlayerCharacter, f: Fixture, c: Vector2i) -> void:
	p.carried_fixture = null
	p.remove_child(f)
	world.fixtures_root.add_child(f)
	f.scale = Vector3.ONE
	f.carrier_id = 0
	f.place_at(c, f.rot)
	f.set_lifted(false)
	world.grid.occupy(f)
	f.bump()
	Audio.play_at(&"build_place", f.global_position)
	world.fx.dust(f.global_position)
	f.mark_dirty()
	world.customers.mark_tables_dirty()
	Events.build_changed.emit()


## Phase changes force anything being carried back onto the grid.
func drop_all_carried() -> void:
	for p in world.players():
		drop_carried(p)


## Force-places whatever `p` is carrying at the nearest free cell.
func drop_carried(p: PlayerCharacter) -> void:
	var f: Fixture = p.carried_fixture
	if f == null:
		return
	_put_down(p, f, nearest_free(f.cell, f.def, f))


func nearest_free(start: Vector2i, def: FixtureDef, f: Fixture) -> Vector2i:
	if can_place_at(start, def, f):
		return start
	for r in range(1, 12):
		for dx in range(-r, r + 1):
			for dz in range(-r, r + 1):
				if maxi(absi(dx), absi(dz)) != r:
					continue
				var c := start + Vector2i(dx, dz)
				if can_place_at(c, def, f):
					return c
	return start


func try_unpack(p: PlayerCharacter) -> bool:
	var pkg := p.held() as PackageItem
	if pkg == null or not world.is_calm():
		return false
	var fd := pkg.fixture_def()
	if fd == null:
		return false
	var c := placement_cell(p)
	if not can_place_at(c, fd):
		return false
	var rot := GameConst.rot_from_dir(-_snap_dir(p.facing_dir()))
	world.despawn(pkg)
	var f := world.spawn_fixture(fd.id, c, rot)
	if f:
		f.bump()
		_init_new_fixture(f)
	Audio.play_at(&"construct", GameConst.cell_center(c))
	world.fx.dust(GameConst.cell_center(c))
	world.fx.sparkle(GameConst.cell_center(c) + Vector3(0, 0.8, 0), Color("ffe08a"))
	Events.build_changed.emit()
	return true


func _init_new_fixture(f: Fixture) -> void:
	# New racks come with a starter set of dishware.
	var rack := f.get_component("DishRack") as DishRack
	if rack and rack.count == 0:
		rack.count = 4
		f.mark_dirty()


func _snap_dir(v: Vector3) -> Vector2i:
	if absf(v.x) > absf(v.z):
		return Vector2i(int(signf(v.x)), 0)
	return Vector2i(0, int(signf(v.z)))


# -----------------------------------------------------------------------------
# Purchases
# -----------------------------------------------------------------------------

## What a piece of equipment costs today (supplier deals, and sales from
## the Morning Paper).
func price_of(fd: FixtureDef) -> float:
	var m := world.day.equip_mult() * Stats.mul_of(world, &"equip_price")   # hook: U1 (Trade Account)
	if fd.id in deals:
		m *= DEAL_MULT
	return roundf(fd.price * m)


## How many pieces of equipment are on special (Supplier Hotline adds more).
func deal_count() -> int:
	return DEAL_COUNT + int(Stats.add_of(world, &"deal_slots"))


func is_deal(id: StringName) -> bool:
	return id in deals


## The supplier's name depends on where we are.
func supplier_name() -> String:
	match world.location.theme if world.location else "street":
		"train": return "Depot Outfitters"
		"space": return "Orbital Fit-Out Co."
	return "Dot's Restaurant Supply"


## Authority: today's deals. `new_day` resets the rep's call fee.
func roll_deals(new_day := true) -> void:
	# Right after a load the day manager rolls once more: keep what was saved
	# for this same day instead of re-rolling and resetting the fee.
	if new_day and _keep_deals_day >= 0 and world.day.day == _keep_deals_day:
		_keep_deals_day = -1
		_publish_deals()
		return
	_keep_deals_day = -1
	if new_day:
		rep_calls = 0
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([world.day.day, rep_calls, String(world.format.id), String(world.location.id) if world.location else "", Career.seed_of(world)])   # hook: P1 (the run's seed, not the name)
	var theme := world.location.theme if world.location else "street"
	var pool := []
	for fd in Content.sorted_values(Content.fixtures):
		if fd.purchasable and fd.price > 0.0 and (fd.only_theme == "" or fd.only_theme == theme) \
				and fd.unlock_day <= world.day.day and fd.unlock_reputation <= stars_best() \
				and fixture_unlocked(fd) and _useful_here(fd):
			pool.push_back(fd)
	for i in range(pool.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp = pool[i]
		pool[i] = pool[j]
		pool[j] = tmp
	var old := deals.duplicate()
	var picked: Array[StringName] = []
	var cats := {}
	# Different kinds of equipment where possible, and fresh ones after a call.
	for pass_i in 3:
		for fd in pool:
			if picked.size() >= deal_count() or fd.id in picked:
				continue
			if pass_i < 2 and fd.id in old:
				continue
			if pass_i < 1 and cats.has(fd.category):
				continue
			picked.push_back(fd.id)
			cats[fd.category] = true
	deals = picked
	_publish_deals()


## No pizza ovens on special at a diner: cooking gear is only a deal where
## the menu needs it (its upgraded versions included).
func _useful_here(fd: FixtureDef) -> bool:
	if fd.category != "appliance":
		return true
	var base := String(fd.id)
	for pre in ["safety_", "turbo_", "rapid_"]:
		base = base.trim_prefix(pre)
	if base in ["sink", "dishwasher", "food_printer", "hydro_planter"]:
		return true
	return StringName(base) in world.format.stations


func rep_call_price() -> float:
	return REP_CALL_PRICE * (rep_calls + 1)


## Authority: phone the supplier's rep for different deals.
func call_rep() -> bool:
	if not world.economy.spend(rep_call_price(), "Supplier rep"):
		return false
	rep_calls += 1
	roll_deals(false)
	Audio.play_ui(&"ui_confirm")
	Events.notify("%s: new deals on the catalog" % supplier_name(), &"info")
	return true


func _publish_deals() -> void:
	if world.replicator:
		world.replicator.publish(&"deals", {"ids": deals.map(func(x): return String(x)), "calls": rep_calls})


func apply_shared_deals(d: Dictionary) -> void:
	deals.clear()
	for x in d.get("ids", []):
		deals.push_back(StringName(x))
	rep_calls = int(d.get("calls", 0))


## False for a machine whose plans haven't been bought in the Workshop.
func fixture_unlocked(fd: FixtureDef) -> bool:
	return fd.blueprint == &"" or Content.blueprint(fd.blueprint) == null or has_blueprint(fd.blueprint)


func buy_fixture(def_id: StringName) -> bool:
	var fd := Content.fixture(def_id)
	if fd == null or not fd.purchasable:
		return false
	if fd.only_theme != "" and world.location and fd.only_theme != world.location.theme:
		return false
	if not fixture_unlocked(fd):
		Events.notify("%s needs the %s plans first (see the Workshop)" % [fd.display_name, Content.blueprint(fd.blueprint).display_name], &"error")
		return false
	if not world.economy.spend(price_of(fd), fd.display_name):
		return false
	world.deliveries.order_package(def_id)
	var where := "on the loading dock"
	if not world.grid.delivery_zone.is_empty():
		var rt := world.grid.room_type_at(world.grid.delivery_zone[0])
		if rt and not rt.outdoor:
			where = "in the %s" % rt.display_name.to_lower()
	Events.notify("%s ordered — it'll be %s" % [fd.display_name, where], &"info")
	return true


# -----------------------------------------------------------------------------
# Upgrades
# -----------------------------------------------------------------------------

func _theme() -> String:
	return world.location.theme if world and world.location else "street"


## The best rating this restaurant has ever reached: what every star gate
## (upgrades, plans, expansions) compares with, so one bad day never
## re-locks anything you could already buy.
func stars_best() -> float:
	if world.career:
		return world.career.stars_reached()
	return world.economy.reputation


## Whether this place sells it at all (some are for one place only).
func upgrade_offered(u: UpgradeDef) -> bool:
	return u.only_theme == "" or u.only_theme == _theme()


## What the next level costs.
func upgrade_price(u: UpgradeDef) -> float:
	return u.price_for(upgrade_level(u.id) + 1)


## Why the next level can't be bought yet, in a few words ("" if it can,
## money aside).
func upgrade_lock_reason(u: UpgradeDef) -> String:
	if u.is_maxed(upgrade_level(u.id)):
		return "Fully upgraded"
	if u.unlock_day > world.day.day:
		return "From day %d" % u.unlock_day
	if u.unlock_stars > stars_best() + 0.001:
		return "Needs %s" % stars_text(u.unlock_stars)
	if u.requires != &"" and upgrade_level(u.requires) < u.requires_level:
		var r := Content.upgrade(u.requires)
		var rn := r.display_name if r else String(u.requires)
		return "Needs %s%s" % [rn, " level %d" % u.requires_level if r and r.max_level != 1 else ""]
	if u.requires_blueprint != &"" and not has_blueprint(u.requires_blueprint):
		var b := Content.blueprint(u.requires_blueprint)
		return "Needs the %s plans" % (b.display_name if b else String(u.requires_blueprint))
	return ""


static func stars_text(stars: float) -> String:
	return ("%d★" % roundi(stars)) if is_equal_approx(stars, roundf(stars)) else ("%.1f★" % stars)


## Authority: buys the next level of an upgrade.
func buy_upgrade(id: StringName) -> bool:
	var u := Content.upgrade(id)
	if u == null or not upgrade_offered(u):
		return false
	var why := upgrade_lock_reason(u)
	if why != "":
		Events.notify("%s: %s" % [u.display_name, why], &"error")
		return false
	var lvl := upgrade_level(id) + 1
	if not world.economy.spend(u.price_for(lvl), u.display_name):
		return false
	upgrades[id] = lvl
	_apply_upgrade(u)
	_refresh_stats()
	_publish_purchases()
	purchases_changed.emit()
	Audio.play_ui(&"level_up")
	Events.notify("Upgrade: %s%s" % [u.display_name, " (level %d)" % lvl if u.max_level > 1 else ""], &"info")
	return true


## One-off grants, each time a level is bought. (Stat effects are not
## applied here: _refresh_stats rebuilds them from the levels owned.)
func _apply_upgrade(u: UpgradeDef) -> void:
	var g := u.all_grants()
	for k in g:
		match StringName(k):
			&"extra_plates":
				_add_to_rack("plate", int(g[k]))
			&"extra_mugs":
				_add_to_rack("mug", int(g[k]))
			&"extinguisher":
				world.deliveries.pending.push_back({"at": 0.0, "vehicle": "van", "items": [{"package": "extinguisher_station"}], "label": "Safety kit"})


func _add_to_rack(kind: String, n: int) -> void:
	for f in world.grid.all_fixtures():
		var r := f.get_component("DishRack") as DishRack
		if r and r.kind == kind:
			r.count += n
			f.mark_dirty()
			return


## Rebuilds the "upgrade:<id>" stat sources from the levels owned.
func _refresh_stats() -> void:
	if world == null or world.stats == null:
		return
	for sid in world.stats.sources.keys():
		var k := String(sid)
		if k.begins_with("upgrade:") and not upgrades.has(StringName(k.trim_prefix("upgrade:"))):
			world.stats.clear_source(sid)
	for id in upgrades:
		var u := Content.upgrade(id)
		if u:
			world.stats.set_source(StringName("upgrade:%s" % id), u.effects_at(upgrade_level(id)))


# -----------------------------------------------------------------------------
# Blueprints (the Workshop)
# -----------------------------------------------------------------------------

func blueprint_offered(b: BlueprintDef) -> bool:
	return b.only_theme == "" or b.only_theme == _theme()


## Why these plans can't be bought yet ("" if they can, money aside).
func blueprint_lock_reason(b: BlueprintDef) -> String:
	if has_blueprint(b.id):
		return "Owned"
	if b.unlock_day > world.day.day:
		return "From day %d" % b.unlock_day
	if b.unlock_stars > stars_best() + 0.001:
		return "Needs %s" % stars_text(b.unlock_stars)
	for r in b.requires:
		if not has_blueprint(r):
			var rb := Content.blueprint(r)
			return "Needs the %s plans" % (rb.display_name if rb else String(r))
	return ""


## Authority: buys plans; the parts they unlock appear in the catalog.
func buy_blueprint(id: StringName) -> bool:
	var b := Content.blueprint(id)
	if b == null or not blueprint_offered(b):
		return false
	var why := blueprint_lock_reason(b)
	if why != "":
		Events.notify("%s: %s" % [b.display_name, why], &"error")
		return false
	if not world.economy.spend(b.price, "%s plans" % b.display_name):
		return false
	blueprints.push_back(id)
	_publish_purchases()
	purchases_changed.emit()
	Audio.play_ui(&"level_up")
	var names: Array[String] = []
	for fid in b.unlocks:
		var fd := Content.fixture(fid)
		if fd:
			names.push_back(fd.display_name)
	Events.notify("New plans! %s: now in the catalog" % (", ".join(names) if not names.is_empty() else b.display_name), &"info")
	return true


func _publish_purchases() -> void:
	if world and world.replicator:
		world.replicator.publish(&"upgrades", save_data())


## Client: the host's upgrade levels and plans (for the catalog).
func apply_shared_upgrades(d: Dictionary) -> void:
	upgrades.clear()
	var u: Dictionary = d.get("upgrades", {})
	for k in u:
		upgrades[StringName(k)] = int(u[k])
	blueprints.clear()
	for x in d.get("blueprints", []):
		blueprints.push_back(StringName(x))
	purchases_changed.emit()


## What an expansion costs after Builder's Discount.
func expansion_price(e: ExpansionDef) -> float:
	return roundf(e.price * Stats.mul_of(world, &"build_cost"))


## Doorways and hatches (Builder's Discount too).
func knock_cost() -> float:
	return roundf(KNOCK_COST * Stats.mul_of(world, &"build_cost"))


func brick_cost() -> float:
	return roundf(BRICK_COST * Stats.mul_of(world, &"build_cost"))


func hatch_cost() -> float:
	return roundf(HATCH_COST * Stats.mul_of(world, &"build_cost"))


func buy_expansion(exp_id: StringName) -> bool:
	var e: ExpansionDef = Content.expansions.get(exp_id)
	if e == null or exp_id in world.grid.built_expansions:
		return false
	if not world.is_calm():
		Events.notify("Construction can only happen outside service hours", &"error")
		return false
	if e.unlock_day > world.day.day:
		Events.notify("%s can be built from day %d" % [e.display_name, e.unlock_day], &"error")
		return false
	if e.unlock_stars > stars_best() + 0.001:  # hook: L1
		Events.notify("%s needs %s" % [e.display_name, stars_text(e.unlock_stars)], &"error")  # hook: L1
		return false  # hook: L1
	if not fits(e) or (e.requires != &"" and not (e.requires in world.grid.built_expansions)):
		return false
	if not world.economy.spend(expansion_price(e), e.display_name):
		return false
	world.grid.built_expansions.push_back(exp_id)
	if e.grows_room != &"":
		world.grid.grow_room(e.grows_room, e.rect)
		_open_way_into(e.rect)
	else:
		world.grid.add_room(exp_id, e.room_type, e.rect)
	world.grid.apply_patch(e.layout_patch)  # hook: L1
	for d in e.doors:
		var a := Vector2i(d.x, d.y)
		var b := Vector2i(d.z, d.w)
		_clear_doorway(a, e.rect)
		_clear_doorway(b, e.rect)
		world.grid.set_opening(a, b, "door")
	for sf in e.starter_fixtures:
		var c: Vector2i = sf.get("cell", Vector2i.ZERO)
		if world.grid.fixture_at(c) == null:
			var f := world.spawn_fixture(StringName(sf.get("def", "counter")), c, int(sf.get("rot", 0)))
			if f:
				_init_new_fixture(f)
	world.replicator.publish(&"layout", world.grid.save_layout())
	setup_plots()
	_construction_fx(e.rect)
	world.customers.mark_tables_dirty()
	Events.notify("%s built!" % e.display_name, &"big", Pal.UI_GOOD)
	return true


## A kitchen that grew over its old back wall usually has a row of stations
## along it, sealing the new space off. If nobody can walk in, move one plain
## counter (nearest the middle) to the far side of the new space.
func _open_way_into(rect: Rect2i) -> void:
	var inside := Vector2i(-99999, 0)
	for x in range(rect.position.x, rect.end.x):
		for z in range(rect.position.y, rect.end.y):
			if inside.x == -99999 and world.grid.walkable(Vector2i(x, z)):
				inside = Vector2i(x, z)
	var outside := Vector2i(-99999, 0)
	var edge := []   ## [cell in the old room next to the new space, fixture]
	for x in range(rect.position.x - 1, rect.end.x + 1):
		for z in range(rect.position.y - 1, rect.end.y + 1):
			var c := Vector2i(x, z)
			if rect.has_point(c) or world.grid.room_index(c) != world.grid.room_index(inside):
				continue
			var touches := false
			for d in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
				if rect.has_point(c + d):
					touches = true
			if not touches:
				continue
			var f := world.grid.fixture_at(c)
			if f == null and world.grid.walkable(c):
				outside = c
			elif f and f.can_lift():
				edge.push_back([c, f])
	if inside.x == -99999 or outside.x != -99999:
		return
	var mid := Rect2(rect).get_center()
	edge.sort_custom(func(a, b):
		var pa: bool = (a[1] as Fixture).def_id == &"counter"
		var pb: bool = (b[1] as Fixture).def_id == &"counter"
		if pa != pb:
			return pa
		return absf(a[0].x + 0.5 - mid.x) < absf(b[0].x + 0.5 - mid.x))
	if edge.is_empty():
		return
	var f: Fixture = edge[0][1]
	var gap: Vector2i = edge[0][0]
	var far := Vector2i(gap.x, rect.position.y if gap.y >= rect.end.y else rect.end.y - 1)
	var target := nearest_free(far, f.def, f)
	world.grid.vacate(f)
	f.place_at(target, f.rot)
	world.grid.occupy(f)
	f.mark_dirty()
	Events.notify("Moved a %s to make a way into the new space" % f.display_name().to_lower(), &"info")


## Moves a fixture out of the way when a new doorway is built through its cell.
func _clear_doorway(c: Vector2i, new_rect: Rect2i) -> void:
	var f := world.grid.fixture_at(c)
	if f == null or not f.def.blocks_movement:
		return
	world.grid.vacate(f)
	var target := c
	var found := false
	for r in range(1, 10):
		for dx in range(-r, r + 1):
			for dz in range(-r, r + 1):
				if found or maxi(absi(dx), absi(dz)) != r:
					continue
				var n := c + Vector2i(dx, dz)
				if new_rect.has_point(n) or world.grid.room_index(n) != world.grid.room_index(c):
					continue
				if can_place_at(n, f.def, f):
					target = n
					found = true
		if found:
			break
	f.place_at(target, f.rot)
	world.grid.occupy(f)
	f.mark_dirty()
	if found:
		Events.notify("Moved the %s to make room for the new doorway" % f.display_name(), &"info")


func _construction_fx(r: Rect2i) -> void:
	Audio.play_at(&"construct", Vector3(Rect2(r).get_center().x, 0, Rect2(r).get_center().y))
	world.camera.add_shake(0.5)
	for x in range(r.position.x, r.end.x, 2):
		for z in range(r.position.y, r.end.y, 2):
			world.fx.dust(Vector3(x + 0.5, 0.2, z + 0.5))


func available_expansions() -> Array[ExpansionDef]:
	var out: Array[ExpansionDef] = []
	if world.location == null:
		return out
	for id in world.location.expansions:
		var e: ExpansionDef = Content.expansions.get(id)
		if e == null or id in world.grid.built_expansions:
			continue
		if e.requires != &"" and not (e.requires in world.grid.built_expansions):
			continue
		if not fits(e):
			continue
		out.push_back(e)
	return out


## Room for it: a new room mustn't overlap one that's already there (an old
## save's Dish Room sits where the kitchen extension would go).
func fits(e: ExpansionDef) -> bool:
	if e.grows_room != &"":
		return world.grid.can_grow_room(e.grows_room, e.rect)
	for r in world.grid.rooms:
		if (r["rect"] as Rect2i).intersects(e.rect):
			return false
	return true


func setup_plots() -> void:
	if not Net.is_authority():
		return
	for p in world.all_of_kind(&"plot"):
		world.despawn(p)
	for e in available_expansions():
		var sign_at := Vector2(Rect2(e.rect).get_center().x, e.rect.end.y - 0.5)
		if world.grid.is_building(Vector2i(int(sign_at.x), e.rect.end.y)):
			# Lot behind the building: a sign on its near edge would hide
			# behind the back wall, so stand it in the middle of the lot.
			sign_at.y = Rect2(e.rect).get_center().y
		world.spawn_entity(&"plot", e.id, {}, {"pos": [sign_at.x, 0, sign_at.y], "yaw": 0.0})


# -----------------------------------------------------------------------------
# Walls
# -----------------------------------------------------------------------------

func _on_phase(_phase: int) -> void:
	_refresh_wall_handles()


func _refresh_wall_handles() -> void:
	for h in _wall_handles:
		if is_instance_valid(h):
			h.queue_free()
	_wall_handles.clear()
	if world == null or world.day == null or not world.is_calm():
		return
	var g := world.grid
	var seen := {}
	for room in g.rooms:
		var rect: Rect2i = room["rect"]
		for x in range(rect.position.x, rect.end.x):
			for z in range(rect.position.y, rect.end.y):
				var a := Vector2i(x, z)
				for d in [Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0), Vector2i(0, -1)]:
					var b: Vector2i = a + d
					var key := RestaurantGrid.edge_key(a, b)
					if seen.has(key):
						continue
					seen[key] = true
					if not g.is_building(b) or g.room_index(a) == g.room_index(b):
						continue
					var op := g.opening_type(a, b)
					if op == "front":
						continue
					if op == "" and not g.wall_between(a, b):
						continue
					var h := WallHandle.new()
					h.manager = self
					h.a = a
					h.b = b
					world.effects_root.add_child(h)
					_wall_handles.push_back(h)


func toggle_opening(a: Vector2i, b: Vector2i) -> bool:
	if not world.is_calm():
		return false
	var g := world.grid
	var op := g.opening_type(a, b)
	if op == "":
		for c in [a, b]:
			var f := g.fixture_at(c)
			if f and f.def.blocks_movement:
				Events.notify("Move the %s out of the way first" % f.display_name(), &"error")
				return false
		if not world.economy.spend(knock_cost(), "Knock through wall"):
			return false
		g.set_opening(a, b, "door")
	else:
		if not world.economy.spend(brick_cost(), "Wall up doorway"):
			return false
		g.set_opening(a, b, "")
	world.customers.mark_tables_dirty()
	world.replicator.publish(&"layout", g.save_layout())
	Audio.play_at(&"construct", (GameConst.cell_center(a) + GameConst.cell_center(b)) * 0.5)
	world.fx.dust((GameConst.cell_center(a) + GameConst.cell_center(b)) * 0.5 + Vector3(0, 0.6, 0))
	world.camera.add_shake(0.25)
	_refresh_wall_handles()
	return true


## Item hatches (# hook: A1): a hole in a wall that machines pass items
## through. People still can't walk or reach through it. Needs the belt plans.
func can_fit_hatch(a: Vector2i, b: Vector2i) -> bool:
	var g := world.grid
	return world.is_calm() and has_blueprint(&"bp_conveyor") and g.opening_type(a, b) == "" and g.wall_between(a, b)


func toggle_hatch(a: Vector2i, b: Vector2i) -> bool:
	var g := world.grid
	if not world.is_calm():
		return false
	if g.has_hatch(a, b):
		g.set_hatch(a, b, false)
	else:
		if not can_fit_hatch(a, b) or not world.economy.spend(hatch_cost(), "Item hatch"):
			return false
		g.set_hatch(a, b, true)
	world.replicator.publish(&"layout", g.save_layout())
	var mid := (GameConst.cell_center(a) + GameConst.cell_center(b)) * 0.5
	Audio.play_at(&"hatch_open" if g.has_hatch(a, b) else &"hatch_close", mid)  # hook: W1
	world.fx.dust(mid + Vector3(0, 0.6, 0))
	_refresh_wall_handles()
	return true


# -----------------------------------------------------------------------------
# Ghost previews (local players)
# -----------------------------------------------------------------------------

func _process(_delta: float) -> void:
	if world == null or world.grid == null:
		return
	var calm := world.day != null and world.is_calm()
	var live := {}
	for p in world.players():
		if not p.is_local():
			continue
		var fd: FixtureDef = null
		var rot := 0
		var ignore: Fixture = null
		if p.carried_fixture:
			fd = p.carried_fixture.def
			rot = p.carried_fixture.rot
			ignore = p.carried_fixture
		elif p.held() is PackageItem and calm:
			fd = (p.held() as PackageItem).fixture_def()
			rot = GameConst.rot_from_dir(-_snap_dir(p.facing_dir()))
		if fd == null:
			continue
		live[p] = true
		var g: Node3D = _ghosts.get(p)
		if g == null or g.get_meta(&"def") != fd.id:
			if g:
				g.queue_free()
			g = _make_ghost(fd)
			world.effects_root.add_child(g)
			_ghosts[p] = g
		var c := placement_cell(p)
		g.position = GameConst.cell_center(c)
		g.rotation.y = rot * PI * 0.5
		var ok := can_place_at(c, fd, ignore)
		var mat := Models.mat_ghost(ok)
		for mi in Item._mesh_instances(g):
			if not mi.has_meta(&"keep_mat"):   # hook: A1 (bright direction arrows)
				mi.material_override = mat
	for p in _ghosts.keys():
		if not live.has(p):
			if is_instance_valid(_ghosts[p]):
				_ghosts[p].queue_free()
			_ghosts.erase(p)


func _make_ghost(fd: FixtureDef) -> Node3D:
	var root := Node3D.new()
	root.set_meta(&"def", fd.id)
	var key := fd.model if fd.model != &"" else fd.id
	var m := Models.instance(key)
	root.add_child(m)
	var floor_mark := MeshInstance3D.new()
	var b := MeshBuilder.new()
	b.block(Vector3.ZERO, Vector3(0.96, 0.02, 0.96), Color(1, 1, 1))
	floor_mark.mesh = b.commit()
	root.add_child(floor_mark)
	var arrows := MachineRegistry.ghost_arrows(fd)   # hook: A1
	if arrows:
		root.add_child(arrows)
	return root
