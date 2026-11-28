class_name GuideMemory
extends RefCounted
## What the guide remembers about this player across restaurants, kept in
## its own small file (user://guide.json) beside the profile:
##
##   walk   "" (never seen), "done" or "skipped": the guided first day
##   seen   tip id -> true: "first time" tips already shown (they fire once)
##   log    [{id, topic, text}] everything the guide has said, oldest first,
##          for the tips log ({grab}-style tokens are kept, so the log shows
##          the buttons of whatever device reads it later)
##
## Written whole each time (it is tiny); a damaged file just starts afresh.
## Tests point it at their own file with use_path().

const PATH := "user://guide.json"
const MAX_LOG := 200

static var path := PATH
static var _data := {}
static var _loaded := false


static func use_path(p: String) -> void:
	path = p
	_loaded = false
	_data = {}


static func _blank() -> Dictionary:
	return {"version": 1, "walk": "", "seen": {}, "log": []}


static func data() -> Dictionary:
	if not _loaded:
		_loaded = true
		_data = _blank()
		if FileAccess.file_exists(path):
			var f := FileAccess.open(path, FileAccess.READ)
			if f:
				var d = JSON.parse_string(f.get_as_text())
				f.close()
				if d is Dictionary:
					for k in _data:
						if d.has(k) and typeof(d[k]) == typeof(_data[k]):
							_data[k] = d[k]
	return _data


static func _save() -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(data(), "\t"))
		f.close()


## Forgets everything (tests; "show me everything again"); `keep_log`
## keeps what the tips log can show.
static func reset(keep_log := false) -> void:
	var log: Array = data()["log"] if keep_log else []
	_data = _blank()
	_data["log"] = log
	_loaded = true
	_save()


static func walk_state() -> String:
	return String(data().get("walk", ""))


static func set_walk_state(s: String) -> void:
	data()["walk"] = s
	_save()


## The new-game screen ticks "Show me how" for a profile that has never
## opened a restaurant and never finished or skipped the guided day.
static func should_offer_walk() -> bool:
	if walk_state() != "":
		return false
	var life: Dictionary = Profile.lifetime() if Profile else {}
	return int(life.get("restaurants", 0)) == 0 and int(life.get("days", 0)) == 0


static func has_seen(id: String) -> bool:
	return (data()["seen"] as Dictionary).has(id)


static func mark_seen(id: String) -> void:
	if has_seen(id):
		return
	data()["seen"][id] = true
	_save()


## A tip cut short (another needed the card): it may come again.
static func unsee(id: String) -> void:
	if has_seen(id):
		(data()["seen"] as Dictionary).erase(id)
		_save()


## Remembers a line the guide showed, for the tips log (newest wording wins).
static func remember(id: String, topic: String, text: String) -> void:
	if id == "" or text == "":
		return
	var log: Array = data()["log"]
	for e in log:
		if String((e as Dictionary).get("id", "")) == id:
			if String(e.get("text", "")) == text and String(e.get("topic", "")) == topic:
				return
			e["text"] = text
			e["topic"] = topic
			_save()
			return
	log.push_back({"id": id, "topic": topic, "text": text})
	while log.size() > MAX_LOG:
		log.pop_front()
	_save()


static func log_entries() -> Array:
	return (data()["log"] as Array).duplicate(true)
