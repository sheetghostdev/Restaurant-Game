extends Node
## Plays a matrix of simulated restaurants headless and writes one CSV row
## per day (docs/dev/BALANCE.md). One cell per process call, or a list:
##
##   tools/dev/gd.sh run --fixed-fps 60 res://tools/dev/playtest/runner.tscn -- \
##       --place=main_street --type=diner --crew=1 --skill=average --days=3 \
##       --seed=11 --speed=8 --out=docs/dev/balance_data/x.csv
##   ... -- --matrix=tools/dev/playtest/matrix_a.txt --out=...   (one cell per
##       line: "place type crew skill days seed", # comments)
##
## --speed=N runs N physics steps of 1/60 s per frame. Rows are the same at
## 4 and 8 but not at 1 or 16 (some game code runs per frame, not per physics
## step: see BALANCE.md), so compare runs at one speed. --buy=0 turns the
## buying policy off.

var session: PlaytestSession


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	var cfg := PlaytestSession.cfg_from_args(args, {"place": "main_street", "type": "diner", "crew": 1, "skill": "average", "days": 1, "seed": 11, "speed": 8, "buy": 1})
	cfg["buy"] = int(cfg.get("buy", 1)) != 0
	cfg["verbose"] = int(cfg.get("verbose", 0)) != 0
	PlaytestSession.set_speed(float(cfg["speed"]))
	session = PlaytestSession.new()
	add_child(session)
	var cells := []
	if cfg.has("matrix"):
		var f := FileAccess.open(String(cfg["matrix"]), FileAccess.READ)
		while f and not f.eof_reached():
			var line := f.get_line().strip_edges()
			if line == "" or line.begins_with("#"):
				continue
			var p := line.split(" ", false)
			if p.size() < 6:
				continue
			cells.push_back({"place": p[0], "type": p[1], "crew": int(p[2]), "skill": p[3], "days": int(p[4]), "seed": int(p[5])})
	else:
		cells.push_back(cfg)
	var out := String(cfg.get("out", ""))
	var t0 := Time.get_ticks_msec()
	for c in cells:
		var cc: Dictionary = cfg.duplicate()
		cc.merge(c, true)
		var c0 := Time.get_ticks_msec()
		var rows: Array = await session.run(cc)
		print("PLAYTEST CELL %s %s crew=%d %s days=%d seed=%d: %d rows in %.0f s" % [cc["place"], cc["type"], int(cc["crew"]), cc["skill"], int(cc["days"]), int(cc["seed"]), rows.size(), (Time.get_ticks_msec() - c0) / 1000.0])
		if out != "":
			PlaytestSession.append_csv(out, rows)
	print("PLAYTEST DONE %d cells in %.0f s" % [cells.size(), (Time.get_ticks_msec() - t0) / 1000.0])
	Engine.time_scale = 1.0
	get_tree().quit(0)
