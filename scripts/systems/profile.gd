extends Node
## Autoload "Profile": what outlives a restaurant, kept in user://profile.json.
##
##   medals      one per place × restaurant type: bronze (2★), silver (3.5★),
##               gold (legendary); only ever goes up
##   restaurants how far each restaurant got (best rating, days, guests, how it
##               ended), newest first
##   lifetime    days played, guests served, money taken, restaurants opened,
##               milestones, legendary restaurants, closures
##   best_tour   best Franchise Tour score (moved here from the settings file)
##   cosmetics   hats, aprons and badges earned by milestones and medals, and
##               each local player's choice (drawing them is the character
##               package's job: read cosmetics_unlocked() / choice())
##
## Written atomically (temp file, read back, rename; the previous file is kept
## as profile.bak.json) and versioned. A damaged file is set aside, never
## overwritten, and the backup (or a fresh profile) is used instead.
## Every peer keeps its own profile and updates it from what it sees on
## screen: the day's results and milestone moments.

signal changed

const VERSION := 1
const PATH := "user://profile.json"
const MAX_RESTAURANTS := 30

const ST_NEW := "new"
const ST_OK := "ok"
const ST_BACKUP := "backup"
const ST_DAMAGED := "damaged"

const BRONZE_STARS := 2.0
const SILVER_STARS := 3.5
const TIERS := ["", "bronze", "silver", "gold"]

const KINDS := ["hat", "apron", "badge"]
## Every cosmetic: kind, name, how it's earned, and a colour hint for aprons
## and badges. The "_none"/white ones are always available.
const COSMETICS := {
	&"hat_none": {"kind": "hat", "name": "No hat", "how": "Always available"},
	&"hat_cap": {"kind": "hat", "name": "Diner Cap", "how": "Reach 1.5 stars", "color": "d24a3c"},
	&"hat_bandana": {"kind": "hat", "name": "Bandana", "how": "Reach 2.5 stars", "color": "2f7f7a"},
	&"hat_beret": {"kind": "hat", "name": "Beret", "how": "Reach 3.5 stars", "color": "2e2622"},
	&"hat_toque": {"kind": "hat", "name": "Chef's Toque", "how": "Reach 4.5 stars", "color": "ffffff"},
	&"hat_paper": {"kind": "hat", "name": "Paper Hat", "how": "Keep a restaurant open for 14 days", "color": "f6eedf"},
	&"hat_tall": {"kind": "hat", "name": "Tall Toque", "how": "Serve 1,000 guests in one restaurant", "color": "ffffff"},
	&"hat_captain": {"kind": "hat", "name": "Captain's Cap", "how": "Complete the Franchise Tour", "color": "3d4f7a"},
	&"hat_crown": {"kind": "hat", "name": "Golden Crown", "how": "Make a restaurant legendary", "color": "f2b630"},
	&"hat_beanie": {"kind": "hat", "name": "Woolly Beanie", "how": "Always available", "color": "b5492e"},   # hook: V1
	&"hat_propeller": {"kind": "hat", "name": "Propeller Cap", "how": "Serve 100 guests in one restaurant", "color": "f2c230"},   # hook: V1
	&"apron_white": {"kind": "apron", "name": "White Apron", "how": "Always available", "color": "f4f1ea"},
	&"apron_red": {"kind": "apron", "name": "Tomato Apron", "how": "Reach 2 stars", "color": "d24a3c"},
	&"apron_blue": {"kind": "apron", "name": "Sky Apron", "how": "Reach 3 stars", "color": "3d7fd1"},
	&"apron_green": {"kind": "apron", "name": "Mint Apron", "how": "Keep a restaurant open for 7 days", "color": "3e9c5a"},
	&"apron_striped": {"kind": "apron", "name": "Striped Apron", "how": "Reach 4 stars", "color": "e8dcc6"},
	&"apron_denim": {"kind": "apron", "name": "Denim Apron", "how": "Serve 500 guests in one restaurant", "color": "4a6a8f"},
	&"apron_silver": {"kind": "apron", "name": "Silver Apron", "how": "Win any silver medal", "color": "b8bec6"},
	&"apron_black": {"kind": "apron", "name": "Midnight Apron", "how": "Win a gold medal", "color": "22201f"},
	&"apron_gold": {"kind": "apron", "name": "Gold Apron", "how": "Win gold medals in three places", "color": "f2b630"},
	&"apron_gingham": {"kind": "apron", "name": "Gingham Apron", "how": "Always available", "color": "d24a3c"},   # hook: V1
	&"badge_none": {"kind": "badge", "name": "No badge", "how": "Always available"},
	&"badge_bronze": {"kind": "badge", "name": "Bronze Pin", "how": "Win any bronze medal", "color": "c07a3e"},
	&"badge_silver": {"kind": "badge", "name": "Silver Pin", "how": "Win any silver medal", "color": "b8bec6"},
	&"badge_gold": {"kind": "badge", "name": "Gold Pin", "how": "Win any gold medal", "color": "f2b630"},
	&"badge_star": {"kind": "badge", "name": "Star Pin", "how": "Reach five stars", "color": "f2b630"},
	&"badge_calendar": {"kind": "badge", "name": "Calendar Pin", "how": "Keep a restaurant open for 30 days", "color": "6b5d52"},
	&"badge_heart": {"kind": "badge", "name": "Heart Pin", "how": "Bounce back after a rough day", "color": "e79ac7"},
}
const DEFAULTS := [&"hat_none", &"apron_white", &"badge_none", &"hat_beanie", &"apron_gingham"]   # hook: V1 (last two)

var path := PATH
var data := {}
var last_status := ST_NEW
var last_message := ""
## Saving is batched: many changes in one frame write the file once.
var _dirty := false


func _ready() -> void:
	load_profile()


## Tests point the profile at their own file.
func use_path(p: String) -> void:
	flush()
	path = p
	load_profile()


func _bak_path() -> String:
	return path.get_basename() + ".bak.json"


func _tmp_path() -> String:
	return path.get_basename() + ".tmp"


# -----------------------------------------------------------------------------
# Reading and writing
# -----------------------------------------------------------------------------

## Loads the profile (or the backup, or a fresh one) and says what happened.
func load_profile() -> String:
	_dirty = false
	last_message = ""
	if not FileAccess.file_exists(path) and not FileAccess.file_exists(_bak_path()):
		data = _blank()
		last_status = ST_NEW
		_migrate_settings()
		return last_status
	var d := _read(path)
	if not d.is_empty():
		data = _migrate(d)
		last_status = ST_OK
		_migrate_settings()
		return last_status
	if FileAccess.file_exists(path):
		_keep_damaged(path)
	var b := _read(_bak_path())
	if not b.is_empty():
		data = _migrate(b)
		last_status = ST_BACKUP
		last_message = "Your profile was damaged, so the previous copy was loaded."
		save_profile()
	else:
		data = _blank()
		last_status = ST_DAMAGED
		last_message = "Your profile was damaged and has been set aside. A fresh profile was started."
	push_warning("Profile: %s" % last_message)
	_migrate_settings()
	return last_status


func _read(p: String) -> Dictionary:
	if not FileAccess.file_exists(p):
		return {}
	var f := FileAccess.open(p, FileAccess.READ)
	if f == null:
		return {}
	var text := f.get_as_text()
	f.close()
	var json := JSON.new()
	if text.strip_edges() == "" or json.parse(text) != OK:
		return {}
	var d = json.data
	if not (d is Dictionary) or not (d.get("version") is float or d.get("version") is int):
		return {}
	return d


func _keep_damaged(p: String) -> void:
	var stamp := Time.get_datetime_string_from_system().replace(":", "-")
	var dest := "%s.damaged-%s.json" % [p.get_basename(), stamp]
	var k := 2
	while FileAccess.file_exists(dest):
		dest = "%s.damaged-%s-%d.json" % [p.get_basename(), stamp, k]
		k += 1
	DirAccess.rename_absolute(p, dest)


## Writes the profile now: temp file, read back, previous copy kept as the
## backup, then the rename. Returns false (keeping the old file) on failure.
func save_profile() -> bool:
	_dirty = false
	data["version"] = VERSION
	var tmp := _tmp_path()
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		push_error("Profile: cannot write %s" % tmp)
		return false
	f.store_string(JSON.stringify(data, "\t"))
	f.close()
	if _read(tmp).is_empty():
		DirAccess.remove_absolute(tmp)
		return false
	if FileAccess.file_exists(path):
		if _read(path).is_empty():
			_keep_damaged(path)
		else:
			if FileAccess.file_exists(_bak_path()):
				DirAccess.remove_absolute(_bak_path())
			DirAccess.rename_absolute(path, _bak_path())
	if DirAccess.rename_absolute(tmp, path) != OK:
		push_error("Profile: cannot move %s into place" % tmp)
		return false
	return true


func _queue_save() -> void:
	changed.emit()
	if not _dirty:
		_dirty = true
		flush.call_deferred()


func flush() -> void:
	if _dirty:
		save_profile()


func _blank() -> Dictionary:
	return {
		"version": VERSION,
		"medals": {},
		"restaurants": [],
		"lifetime": {"days": 0, "guests": 0, "earned": 0.0, "restaurants": 0, "milestones": 0, "legendary": 0, "closures": 0, "best_stars": 0.0, "tours": 0},
		"best_tour": 0,
		"best_tour_leg": 0,
		"cosmetics": [],
		"choices": {},
		"last_day": "",
	}


## Older (or hand-edited) profiles: fill in anything missing, drop junk.
func _migrate(d: Dictionary) -> Dictionary:
	var out := _blank()
	for k in out:
		if d.has(k) and typeof(d[k]) == typeof(out[k]):
			out[k] = d[k]
		elif d.has(k) and k == "best_tour" and (d[k] is float or d[k] is int):
			out[k] = int(d[k])
	var life: Dictionary = out["lifetime"]
	for k in _blank()["lifetime"]:
		if not life.has(k):
			life[k] = _blank()["lifetime"][k]
	var medals := {}
	for k in (out["medals"] as Dictionary):
		var t := String(out["medals"][k])
		if t in TIERS and t != "":
			medals[String(k)] = t
	out["medals"] = medals
	out["cosmetics"] = (out["cosmetics"] as Array).filter(func(c): return COSMETICS.has(StringName(String(c))))
	out["best_tour"] = int(out["best_tour"])
	out["version"] = VERSION
	return out


## The best Tour score used to live in the settings file: bring it across.
func _migrate_settings() -> void:
	var old = Settings.get_value("best_tour") if Settings else null
	if old != null and int(old) > int(data.get("best_tour", 0)):
		data["best_tour"] = int(old)
		_queue_save()


# -----------------------------------------------------------------------------
# Medals and restaurants
# -----------------------------------------------------------------------------

static func medal_key(location_id: String, format_id: String) -> String:
	return "%s/%s" % [location_id, format_id]


static func tier_for(best_stars: float, is_legendary: bool) -> String:
	if is_legendary:
		return "gold"
	if best_stars + 0.001 >= SILVER_STARS:
		return "silver"
	if best_stars + 0.001 >= BRONZE_STARS:
		return "bronze"
	return ""


func medal(location_id: String, format_id: String) -> String:
	return String((data["medals"] as Dictionary).get(medal_key(location_id, format_id), ""))


func medals() -> Dictionary:
	return (data["medals"] as Dictionary).duplicate()


func medal_count(tier: String) -> int:
	var n := 0
	for k in data["medals"]:
		if TIERS.find(String(data["medals"][k])) >= TIERS.find(tier):
			n += 1
	return n


## Raises a medal (never lowers one). Returns the new tier if it went up.
func award_medal(location_id: String, format_id: String, tier: String) -> String:
	if tier == "" or location_id == "" or format_id == "":
		return ""
	var key := medal_key(location_id, format_id)
	var old := String((data["medals"] as Dictionary).get(key, ""))
	if TIERS.find(tier) <= TIERS.find(old):
		return ""
	data["medals"][key] = tier
	unlock_cosmetic(StringName("badge_%s" % tier))
	if tier in ["silver", "gold"]:
		unlock_cosmetic(&"apron_silver")
	if tier == "gold":
		unlock_cosmetic(&"apron_black")
		var places := {}
		for k in data["medals"]:
			if String(data["medals"][k]) == "gold":
				places[String(k).get_slice("/", 0)] = true
		if places.size() >= 3:
			unlock_cosmetic(&"apron_gold")
	_queue_save()
	return tier


## Updates how far one restaurant got (keyed by its seed and name).
func record_restaurant(entry: Dictionary) -> void:
	var key := "%s|%s" % [str(entry.get("seed", 0)), String(entry.get("name", ""))]
	var list: Array = data["restaurants"]
	var found := -1
	for i in list.size():
		if String((list[i] as Dictionary).get("key", "")) == key:
			found = i
			break
	var e := entry.duplicate()
	e["key"] = key
	e["updated"] = Time.get_datetime_string_from_system()
	if found >= 0:
		var old: Dictionary = list[found]
		e["best"] = maxf(float(old.get("best", 0.0)), float(e.get("best", 0.0)))
		if String(old.get("outcome", "")) in ["legendary"] and String(e.get("outcome", "")) == "open":
			e["outcome"] = "legendary"
		list.remove_at(found)
	else:
		var life: Dictionary = data["lifetime"]
		life["restaurants"] = int(life.get("restaurants", 0)) + 1
	list.push_front(e)
	while list.size() > MAX_RESTAURANTS:
		list.pop_back()
	_queue_save()


func restaurants() -> Array:
	return (data["restaurants"] as Array).duplicate(true)


## Every peer, at each day's results: lifetime stats, the restaurant's record
## and its medal. A results screen shown again after loading a save doesn't
## count twice.
func on_results(r: Dictionary) -> void:
	var w := GameWorld.current
	var c: Dictionary = r.get("career", {})
	var rseed := int(c.get("seed", r.get("seed", 0)))
	var key := "%d|%d" % [rseed, int(r.get("day", 0))]
	if w != null:
		key += "|" + w.restaurant_name
	if String(data.get("last_day", "")) == key:
		return
	data["last_day"] = key
	var life: Dictionary = data["lifetime"]
	life["days"] = int(life.get("days", 0)) + 1
	life["guests"] = int(life.get("guests", 0)) + int(r.get("people_served", 0))
	life["earned"] = snappedf(float(life.get("earned", 0.0)) + maxf(float(r.get("revenue", 0.0)), 0.0), 0.01)
	var best := float(c.get("best", r.get("reputation", 0.0)))
	life["best_stars"] = maxf(float(life.get("best_stars", 0.0)), best)
	if w != null and w.location and w.format:
		var legend := bool(c.get("legendary", false))
		var outcome := "open"
		if legend:
			outcome = "legendary"
		elif String((c.get("trouble", {}) as Dictionary).get("state", "")) == "closed":
			outcome = "closed"
		record_restaurant({"seed": rseed, "name": w.restaurant_name, "location": String(w.location.id), "format": String(w.format.id),
			"place": w.location.display_name, "type": w.format.display_name, "mode": String(c.get("mode", "career")),
			"best": snappedf(best, 0.01), "days": int(r.get("day", 0)), "served": int(c.get("served_total", 0)), "outcome": outcome})
		var tier := tier_for(best, legend)
		var got := award_medal(String(w.location.id), String(w.format.id), tier)
		if got != "":
			r["medal_new"] = got
	_queue_save()


## Every peer, when a milestone is reached.
func on_milestone(d: Dictionary) -> void:
	var life: Dictionary = data["lifetime"]
	life["milestones"] = int(life.get("milestones", 0)) + 1
	if String(d.get("id", "")) == "legendary":
		life["legendary"] = int(life.get("legendary", 0)) + 1
	var cos := String(d.get("cosmetic", ""))
	if cos != "":
		unlock_cosmetic(StringName(cos))
	var md := String(d.get("medal", ""))
	if md != "":
		award_medal(String(d.get("loc", "")), String(d.get("fmt", "")), md)
	_queue_save()


func record_closure() -> void:
	var life: Dictionary = data["lifetime"]
	life["closures"] = int(life.get("closures", 0)) + 1
	_queue_save()


func lifetime() -> Dictionary:
	return (data["lifetime"] as Dictionary).duplicate()


# -----------------------------------------------------------------------------
# The Tour
# -----------------------------------------------------------------------------

func best_tour() -> int:
	return int(data.get("best_tour", 0))


## A finished tour: its score (true if it's a new best) and how many places
## it reached.
func record_tour(score: int, legs := 0) -> bool:
	var life: Dictionary = data["lifetime"]
	life["tours"] = int(life.get("tours", 0)) + 1
	data["best_tour_leg"] = maxi(int(data.get("best_tour_leg", 0)), legs)
	var best := score > best_tour()
	if best:
		data["best_tour"] = score
	_queue_save()
	return best


# -----------------------------------------------------------------------------
# Cosmetics
# -----------------------------------------------------------------------------

func unlock_cosmetic(id: StringName) -> bool:
	if not COSMETICS.has(id) or is_unlocked(id):
		return false
	(data["cosmetics"] as Array).push_back(String(id))
	_queue_save()
	return true


func is_unlocked(id: StringName) -> bool:
	return id in DEFAULTS or (data["cosmetics"] as Array).has(String(id))


## Every cosmetic this profile can use (the defaults included).
func cosmetics_unlocked() -> Array[StringName]:
	var out: Array[StringName] = []
	for id in COSMETICS:
		if is_unlocked(id):
			out.push_back(id)
	return out


static func cosmetics_of_kind(kind: String) -> Array[StringName]:
	var out: Array[StringName] = []
	for id in COSMETICS:
		if String(COSMETICS[id]["kind"]) == kind:
			out.push_back(id)
	return out


static func cosmetic_name(id: StringName) -> String:
	return String(COSMETICS.get(id, {}).get("name", String(id)))


static func cosmetic_def(id: StringName) -> Dictionary:
	return COSMETICS.get(id, {})


## Local player `slot` (0..5)'s pick for `kind` ("hat", "apron", "badge").
func choice(slot: int, kind: String) -> StringName:
	var c: Dictionary = (data["choices"] as Dictionary).get(str(slot), {})
	var id := StringName(String(c.get(kind, "")))
	if id != &"" and is_unlocked(id) and String(COSMETICS[id]["kind"]) == kind:
		return id
	for d in DEFAULTS:
		if String(COSMETICS[d]["kind"]) == kind:
			return d
	return &""


## All of one player's picks: {"hat": id, "apron": id, "badge": id}.
func choices(slot: int) -> Dictionary:
	var out := {}
	for k in KINDS:
		out[k] = choice(slot, k)
	return out


func set_choice(slot: int, kind: String, id: StringName) -> bool:
	if not (kind in KINDS) or not COSMETICS.has(id) or String(COSMETICS[id]["kind"]) != kind or not is_unlocked(id):
		return false
	var all: Dictionary = data["choices"]
	var c: Dictionary = all.get(str(clampi(slot, 0, GameConst.MAX_PLAYERS - 1)), {})
	c[kind] = String(id)
	all[str(clampi(slot, 0, GameConst.MAX_PLAYERS - 1))] = c
	_queue_save()
	return true
