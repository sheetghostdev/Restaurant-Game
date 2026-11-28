extends Node
## Autoload "Saves": versioned JSON save files in user://saves/, one per slot.
##
## A save is the world's entity records plus each system's data (see
## GameWorld.make_save). Writing is atomic and backed up, so a crash or a
## damaged file never costs a restaurant:
##   1. the new save goes to `<slot>.tmp` and is read back to check it parses;
##   2. the current file becomes `<slot>.bak1.json` (bak1 -> bak2, ...);
##   3. the temp file is renamed over `<slot>.json`.
## At every instant one of main / tmp / bak1 / bak2 holds a complete save.
## A damaged file is never overwritten: it is kept as `<slot>.damaged-*.json`.
##
## Loading reports what happened (`load_slot()["status"]`):
##   "none"       nothing saved in this slot
##   "ok"         loaded
##   "backup"     the save was damaged; an earlier copy was loaded
##   "damaged"    damaged, and no usable copy either
##   "too_new"    written by a newer version of the game
##   "unplayable" its place or kind of restaurant is not in this version
##
## Every file carries a "version"; `migrate()` upgrades older saves one step
## at a time (v0 -> v1 -> v2 ...), so format changes don't break old games.

const DIR := "user://saves"
## The player's slots, shown on the title screen.
const SLOTS: Array[String] = ["slot1", "slot2", "slot3"]
## The slots in use (tests point these at their own files).
var slots: Array[String] = SLOTS.duplicate()
const DEFAULT_SLOT := "slot1"
## The single save file of 0.7 and earlier; moved into a slot on start.
const LEGACY_SLOT := "restaurant"
const BACKUPS := 2

const ST_NONE := "none"
const ST_OK := "ok"
const ST_BACKUP := "backup"
const ST_DAMAGED := "damaged"
const ST_TOO_NEW := "too_new"
const ST_UNPLAYABLE := "unplayable"

## Said whenever a save is asked for mid-day, and on leaving mid-day.
const MIDDAY_NOTE := "The game saves each morning and evening. If you leave now, today will restart from this morning."
const MIDDAY_QUIT_NOTE := "Not saved mid-day: today will restart from this morning."

## Tests redirect saves to their own slot so they never touch the player's game.
var active_slot := DEFAULT_SLOT
## What the last load_slot() found, for the title screen and tests.
var last_status := ST_NONE
var last_message := ""
var last_warnings: Array[String] = []

signal saved(path: String)


func _ready() -> void:
	_adopt_legacy_save()


# -----------------------------------------------------------------------------
# Paths
# -----------------------------------------------------------------------------

func _slot(slot: String) -> String:
	return active_slot if slot == "" else slot


func path_for(slot := "") -> String:
	return "%s/%s.json" % [DIR, _slot(slot)]


func _tmp_path(slot: String) -> String:
	return "%s/%s.tmp" % [DIR, _slot(slot)]


func _bak_path(slot: String, n: int) -> String:
	return "%s/%s.bak%d.json" % [DIR, _slot(slot), n]


## Every file that may hold this slot's save, newest first.
func _candidates(slot: String) -> Array[String]:
	var out: Array[String] = [path_for(slot), _tmp_path(slot)]
	for n in range(1, BACKUPS + 1):
		out.push_back(_bak_path(slot, n))
	return out


func has_save(slot := "") -> bool:
	for p in _candidates(slot):
		if FileAccess.file_exists(p):
			return true
	return false


# -----------------------------------------------------------------------------
# Writing
# -----------------------------------------------------------------------------

## True if the world is at a safe point: a morning, the end-of-day results,
## or an evening. During service and closing nothing is written, so the day
## can never be replayed with its takings kept.
func can_save_now(world: GameWorld) -> bool:
	if world == null or world.day == null:
		return false
	return world.day.phase in [GameConst.Phase.MORNING, GameConst.Phase.RESULTS, GameConst.Phase.EVENING]


## Saves the running restaurant at a safe point. Returns false (and writes
## nothing) mid-day, on clients and if the disk refuses.
func save_game(world: GameWorld, slot := "") -> bool:
	if world == null or not Net.is_authority():
		return false
	if not can_save_now(world):
		return false
	var data := world.make_save()
	return write_data(data, slot)


## The pause menu's and quick-save key's "Save game": saves if it can and
## tells the player plainly what happened.
func save_now(world: GameWorld) -> bool:
	if world == null:
		return false
	if not Net.is_authority():
		Net.request("save")
		Events.notify("Asked the host to save", &"info")
		return true
	if not can_save_now(world):
		Events.notify(MIDDAY_NOTE, &"warning")
		return false
	if save_game(world):
		Events.notify("Game saved", &"info")
		return true
	Events.notify("Could not save the game. Check there is free disk space.", &"warning")
	return false


## Leaving the restaurant (quit to title, window closed): saves at a safe
## point, otherwise keeps the last safe point. Returns a note for the player
## ("" if nothing to say).
func save_on_quit(world: GameWorld) -> String:
	if world == null or not Net.is_authority():
		return ""
	if not can_save_now(world):
		return MIDDAY_QUIT_NOTE
	if not save_game(world):
		return "Could not save the game. Check there is free disk space."
	return ""


## Safe-point autosave (start of a morning, the day's results, start of an
## evening). The snapshot is taken now, so a phase change later in the same
## frame can't skip or alter it.
func autosave(world: GameWorld) -> void:
	save_game(world)


func write_data(data: Dictionary, slot := "") -> bool:
	return _write_atomic(slot, JSON.stringify(data, "\t"))


func _write_atomic(slot: String, text: String) -> bool:
	DirAccess.make_dir_recursive_absolute(DIR)
	var tmp := _tmp_path(slot)
	var main := path_for(slot)
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		push_error("Saves: cannot write %s (error %d)" % [tmp, FileAccess.get_open_error()])
		return false
	f.store_string(text)
	f.close()
	if _read(tmp).is_empty():
		push_error("Saves: the save written to %s does not read back; keeping the previous one" % tmp)
		DirAccess.remove_absolute(tmp)
		return false
	if FileAccess.file_exists(main):
		if _read(main).is_empty():
			_keep_damaged(main)
		else:
			_rotate_backups(slot)
	if DirAccess.rename_absolute(tmp, main) != OK:
		push_error("Saves: cannot move %s into place" % tmp)
		return false
	saved.emit(main)
	return true


## main -> bak1 -> bak2 ...; the oldest generation falls off the end.
func _rotate_backups(slot: String) -> void:
	var oldest := _bak_path(slot, BACKUPS)
	if FileAccess.file_exists(oldest):
		DirAccess.remove_absolute(oldest)
	for n in range(BACKUPS - 1, 0, -1):
		if FileAccess.file_exists(_bak_path(slot, n)):
			DirAccess.rename_absolute(_bak_path(slot, n), _bak_path(slot, n + 1))
	DirAccess.rename_absolute(path_for(slot), _bak_path(slot, 1))


## Moves a damaged file aside (never deleted) so the player or support can
## still recover it.
func _keep_damaged(path: String) -> String:
	var stem := path.get_basename()
	var stamp := Time.get_datetime_string_from_system().replace(":", "-")
	var dest := "%s.damaged-%s.json" % [stem, stamp]
	var k := 2
	while FileAccess.file_exists(dest):
		dest = "%s.damaged-%s-%d.json" % [stem, stamp, k]
		k += 1
	if DirAccess.rename_absolute(path, dest) != OK:
		push_error("Saves: cannot move damaged %s aside" % path)
		return ""
	push_warning("Saves: kept damaged save as %s" % dest)
	return dest


# -----------------------------------------------------------------------------
# Reading
# -----------------------------------------------------------------------------

## A save file's contents, or {} if it is missing or damaged (does not parse,
## or lacks the version and meta every save has).
func _read(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	var text := f.get_as_text()
	f.close()
	if text.strip_edges() == "":
		return {}
	var json := JSON.new()
	if json.parse(text) != OK:
		return {}
	var d = json.data
	if not (d is Dictionary) or not d.has("version") or not (d.get("meta") is Dictionary):
		return {}
	if not (d["version"] is float or d["version"] is int):
		return {}
	return d


## The newest complete copy of a slot without changing any file:
## {"data", "from": "main"|"tmp"|"bak1"..., "main_damaged": bool}, or {}.
func _best_copy(slot: String) -> Dictionary:
	var main := path_for(slot)
	var main_exists := FileAccess.file_exists(main)
	var d := _read(main)
	if not d.is_empty():
		return {"data": d, "from": "main", "main_damaged": false}
	# A save interrupted between the backup step and the rename leaves the
	# new file as a complete .tmp and no main file: that is the newest save.
	d = _read(_tmp_path(slot))
	if not d.is_empty():
		return {"data": d, "from": "tmp", "main_damaged": main_exists}
	for n in range(1, BACKUPS + 1):
		d = _read(_bak_path(slot, n))
		if not d.is_empty():
			return {"data": d, "from": "bak%d" % n, "main_damaged": main_exists}
	return {}


## Loads a slot and says what happened: {"status", "message", "data",
## "warnings"}. "data" is ready for GameWorld.load_save only when status is
## "ok" or "backup". A damaged file found on the way is set aside and the
## good copy put back in its place, so the next save starts clean.
func load_slot(slot := "") -> Dictionary:
	slot = _slot(slot)
	var res := _probe(slot)
	var best: Dictionary = res.get("_best", {})
	res.erase("_best")
	if res["status"] in [ST_OK, ST_BACKUP]:
		var from := String(best.get("from", "main"))
		if from != "main":
			# Repair: the damaged main file is kept aside, and the copy we
			# loaded becomes the slot's save again.
			if FileAccess.file_exists(path_for(slot)):
				_keep_damaged(path_for(slot))
			if from == "tmp":
				DirAccess.rename_absolute(_tmp_path(slot), path_for(slot))
			else:
				DirAccess.copy_absolute(_bak_path(slot, int(from.substr(3))), path_for(slot))
	last_status = res["status"]
	last_message = res["message"]
	last_warnings.assign(res.get("warnings", []))
	for w in last_warnings:
		push_warning("Saves: %s" % w)
	return res


## Reads and checks a slot without touching its files.
func _probe(slot: String) -> Dictionary:
	if not has_save(slot):
		return {"status": ST_NONE, "message": "", "data": {}, "meta": {}}
	var best := _best_copy(slot)
	if best.is_empty():
		return {"status": ST_DAMAGED, "meta": {}, "data": {},
			"message": "This save is damaged and can't be opened, and there is no backup to fall back on. The file has been kept, not deleted."}
	var d: Dictionary = best["data"]
	var status := ST_BACKUP if bool(best["main_damaged"]) or String(best["from"]).begins_with("bak") else ST_OK
	var message := ""
	if status == ST_BACKUP:
		message = "Your latest save was damaged, so the copy from %s was loaded instead." % _when(d)
	var v := int(d.get("version", 0))
	if v > GameConst.SAVE_VERSION:
		return {"status": ST_TOO_NEW, "meta": d.get("meta", {}), "data": {},
			"message": "This restaurant was saved by a newer version of the game. Update the game to keep playing it."}
	d = migrate(d.duplicate(true))
	var problem := check_playable(d)
	if problem != "":
		return {"status": ST_UNPLAYABLE, "meta": d.get("meta", {}), "data": {}, "message": problem}
	var warnings := sanitize(d)
	return {"status": status, "message": message, "data": d, "meta": d.get("meta", {}), "warnings": warnings, "_best": best}


func _when(d: Dictionary) -> String:
	var at := String(d.get("meta", {}).get("saved_at", ""))
	var day := int(d.get("meta", {}).get("day", 0))
	if day > 0:
		return "day %d (%s)" % [day, at.replace("T", " ")] if at != "" else "day %d" % day
	return at.replace("T", " ") if at != "" else "earlier"


## Compatibility: the loaded data of a slot, or {} if it can't be played.
func load_data(slot := "") -> Dictionary:
	var r := load_slot(slot)
	return r["data"] if r["status"] in [ST_OK, ST_BACKUP] else {}


func meta(slot := "") -> Dictionary:
	return _probe(_slot(slot)).get("meta", {})


# -----------------------------------------------------------------------------
# Slots
# -----------------------------------------------------------------------------

## The title screen's slot list: one entry per slot in `slots` with
## {slot, index, status, message, empty, name, location, place, format, type,
##  mode, day, stars, money, saved_at, phase, difficulty, tour}.
func list_slots() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for i in slots.size():
		out.push_back(slot_info(slots[i], i + 1))
	return out


func slot_info(slot: String, index := 0) -> Dictionary:
	var r := _probe(slot)
	var m: Dictionary = r.get("meta", {})
	var loc_id := String(m.get("location", ""))
	var fmt_id := String(m.get("format", ""))
	var loc: LocationDef = Content.locations.get(StringName(loc_id))
	var fmt: RestaurantFormatDef = Content.formats.get(StringName(fmt_id))
	var tour: Dictionary = m.get("tour", {}) if m.get("tour") is Dictionary else {}
	return {
		"slot": slot, "index": index, "status": r["status"], "message": r["message"],
		"empty": r["status"] == ST_NONE,
		"name": String(m.get("name", "")),
		"location": loc_id, "place": loc.display_name if loc else String(m.get("place", loc_id)),
		"format": fmt_id, "type": fmt.display_name if fmt else String(m.get("type", fmt_id)),
		"mode": String(m.get("mode", "tour" if not tour.is_empty() else "career")),
		"day": int(m.get("day", 0)), "stars": float(m.get("reputation", 0.0)), "money": float(m.get("money", 0.0)),
		"saved_at": String(m.get("saved_at", "")), "phase": String(m.get("phase", "morning")),
		"difficulty": int(m.get("difficulty", -1)), "tour": tour,
	}


func first_empty_slot() -> String:
	for s in slots:
		if not has_save(s):
			return s
	return ""


## The slot played most recently (newest file), or "" if all are empty.
func latest_slot() -> String:
	var best := ""
	var best_t := -1
	for s in slots:
		for p in _candidates(s):
			if FileAccess.file_exists(p):
				var t := int(FileAccess.get_modified_time(p))
				if t > best_t:
					best_t = t
					best = s
	return best


## Copies the newest good save of `from` into `to` (which must be empty
## unless `replace`). The copy is written atomically like any save.
func copy_slot(from: String, to: String, replace := false) -> bool:
	if from == to or (has_save(to) and not replace):
		return false
	var best := _best_copy(from)
	if best.is_empty():
		return false
	return _write_atomic(to, JSON.stringify(best["data"], "\t"))


## Deletes a slot's save and its backups. A damaged file is kept aside, not
## deleted, in case it can still be recovered.
func delete(slot := "") -> void:
	slot = _slot(slot)
	for p in _candidates(slot):
		if not FileAccess.file_exists(p):
			continue
		if p == path_for(slot) and _read(p).is_empty():
			_keep_damaged(p)
		else:
			DirAccess.remove_absolute(p)


## Before slots there was one file, restaurant.json: it becomes slot 1 (or
## the first free slot), with nothing lost if every slot is taken.
func _adopt_legacy_save() -> void:
	var legacy := path_for(LEGACY_SLOT)
	if not FileAccess.file_exists(legacy):
		return
	var to := first_empty_slot()
	if to == "":
		return
	if DirAccess.rename_absolute(legacy, path_for(to)) == OK:
		print("Saves: moved the old save into %s" % to)


# -----------------------------------------------------------------------------
# Versions
# -----------------------------------------------------------------------------

## Upgrades old save data to the current format, one version at a time.
func migrate(d: Dictionary) -> Dictionary:
	var v := int(d.get("version", 0))
	if v < 1:
		# v0 (prototype) saves had no versioned manager sections.
		d["economy"] = d.get("economy", {"money": d.get("meta", {}).get("money", 250.0), "reputation": d.get("meta", {}).get("reputation", 1.0)})
		d["day"] = d.get("day", {"day": d.get("meta", {}).get("day", 1)})
		v = 1
	if v < 2:
		_migrate_v1_to_v2(d)
		v = 2
	# Next format change: if v < 3: _migrate_v2_to_v3(d); v = 3
	d["version"] = v
	return d


## v2: system sections live under "systems", keyed by the node name under
## GameWorld/Systems; the day records its phase (v1 saves were always taken
## in the morning); meta gains phase, mode, difficulty and display names.
func _migrate_v1_to_v2(d: Dictionary) -> void:
	var systems: Dictionary = d.get("systems", {}) if d.get("systems") is Dictionary else {}
	for pair in [["economy", "Economy"], ["deliveries", "Deliveries"], ["staff", "Staff"], ["build", "Build"], ["day", "Day"]]:
		if d.has(pair[0]):
			if d[pair[0]] is Dictionary and not systems.has(pair[1]):
				systems[pair[1]] = d[pair[0]]
			d.erase(pair[0])
	var day: Dictionary = systems.get("Day", {})
	day["phase"] = String(day.get("phase", "morning"))
	systems["Day"] = day
	d["systems"] = systems
	var m: Dictionary = d["meta"]
	var tour = m.get("tour", {})
	m["phase"] = day["phase"]
	m["mode"] = "tour" if tour is Dictionary and not tour.is_empty() else "career"
	m["difficulty"] = int(m.get("difficulty", -1))   # not recorded before v2


## "" if this version of the game can open the save, else why not (in plain
## words). A place or kind of restaurant that no longer exists can't be
## rebuilt, so the save is refused instead of crashing.
func check_playable(d: Dictionary) -> String:
	var m: Dictionary = d.get("meta", {})
	var loc := String(m.get("location", "main_street"))
	var fmt := String(m.get("format", "diner"))
	if not Content.locations.has(StringName(loc)):
		return "This restaurant is in a place this version of the game doesn't have (\"%s\"), so it can't be opened." % loc
	if not Content.formats.has(StringName(fmt)):
		return "This restaurant is a kind this version of the game doesn't have (\"%s\"), so it can't be opened." % fmt
	return ""


## Drops anything this version of the game doesn't know (fixtures, items,
## supplies, dishes, upgrades, expansions) so the rest loads. Returns a
## warning per thing dropped.
func sanitize(d: Dictionary) -> Array[String]:
	var warn: Array[String] = []
	var ents: Array = d.get("entities", []) if d.get("entities") is Array else []
	var kept := []
	for r in ents:
		var why := _unknown_in_entity(r)
		if why != "":
			warn.push_back(why)
			continue
		var st = r.get("st", {})
		if st is Dictionary and st.get("c") is Array:
			# Dish contents: drop ingredients that no longer exist.
			var c: Array = st["c"]
			var ok := c.filter(func(e): return e is Dictionary and Content.item(StringName(String(e.get("id", "")))) != null)
			if ok.size() != c.size():
				warn.push_back("a dish lost %d unknown ingredient(s)" % (c.size() - ok.size()))
				st["c"] = ok
		kept.push_back(r)
	d["entities"] = kept
	var layout = d.get("layout", {})
	if layout is Dictionary and layout.get("built_expansions") is Array:
		layout["built_expansions"] = _known(layout["built_expansions"], Content.expansions, "expansion", warn)
	var menu = d.get("menu", {})
	if menu is Dictionary and menu.get("struck") is Array:
		menu["struck"] = _known(menu["struck"], Content.items, "menu ingredient", warn)
	var systems: Dictionary = d.get("systems", {})
	var dl = systems.get("Deliveries", {})
	if dl is Dictionary:
		if dl.get("order") is Dictionary:
			var o: Dictionary = dl["order"]
			for k in o.keys():
				if Content.supply(StringName(String(k))) == null:
					warn.push_back("unknown supply '%s' dropped from tomorrow's order" % k)
					o.erase(k)
		if dl.get("auto") is Array:
			dl["auto"] = _known(dl["auto"], Content.supplies, "auto-order supply", warn)
		if dl.get("pending") is Array:
			for road in dl["pending"]:
				if road is Dictionary and road.get("items") is Array:
					road["items"] = (road["items"] as Array).filter(func(it):
						var bad: bool = not (it is Dictionary) or (it.has("supply") and Content.supply(StringName(String(it["supply"]))) == null)
						if bad:
							warn.push_back("an unknown delivery item was dropped")
						return not bad)
	var bd = systems.get("Build", {})
	if bd is Dictionary and bd.get("upgrades") is Dictionary:
		var u: Dictionary = bd["upgrades"]
		for k in u.keys():
			if not Content.upgrades.has(StringName(String(k))):
				warn.push_back("unknown upgrade '%s' dropped" % k)
				u.erase(k)
	return warn


func _unknown_in_entity(r) -> String:
	if not (r is Dictionary) or not (r.get("k") is String):
		return "a damaged entity record was skipped"
	var def := StringName(String(r.get("def", "")))
	var st = r.get("st", {})
	if not (st is Dictionary):
		r["st"] = {}
		st = r["st"]
	if not (r.get("loc", {}) is Dictionary):
		r["loc"] = {}
	match String(r["k"]):
		"fixture":
			if Content.fixture(def) == null:
				return "unknown fixture '%s' skipped" % def
		"item":
			if Content.item(def) == null:
				return "unknown item '%s' skipped" % def
			if def == &"crate" and Content.supply(StringName(String(st.get("su", "")))) == null:
				return "crate of unknown supply '%s' skipped" % st.get("su", "")
			if def == &"package" and Content.fixture(StringName(String(st.get("f", "")))) == null:
				return "package of unknown fixture '%s' skipped" % st.get("f", "")
		"staff":
			if not Content.staff.has(def):
				return "unknown worker '%s' skipped" % def
		"plot":
			if not Content.expansions.has(def):
				return "unknown expansion plot '%s' skipped" % def
	return ""


func _known(ids: Array, table: Dictionary, what: String, warn: Array[String]) -> Array:
	var out := []
	for id in ids:
		if table.has(StringName(String(id))):
			out.push_back(id)
		else:
			warn.push_back("unknown %s '%s' dropped" % [what, id])
	return out
