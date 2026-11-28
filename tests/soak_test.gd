extends Node
## Soak test: plays two full days at high speed with real scheduled guests,
## served by the simulated crew (tools/dev/playtest, docs/dev/BALANCE.md):
## bot players who walk, cook every dish from the recipe data, serve, clear,
## wash and restock through the real interactions. Every phase and most
## guest outcomes get exercised. Any script error in the log means failure
## (run it through a log grep, see README).
## Run: tools/dev/gd.sh soak [--format=bar] [--location=express] [--crew=2] [--days=2] [--skill=novice]

var session: PlaytestSession


func _ready() -> void:
	Saves.active_slot = "soak_test"
	Saves.delete()
	var setup := _setup()
	var cfg := PlaytestSession.cfg_from_args(OS.get_cmdline_user_args(), {"crew": 1, "days": 2, "skill": "average", "seed": 20261128})
	cfg["type"] = setup.get("format", "diner")
	cfg["place"] = setup.get("location", "main_street")
	PlaytestSession.set_speed(float(cfg.get("speed", 8)))
	session = PlaytestSession.new()
	add_child(session)
	var rows: Array = await session.run(cfg)
	for r in rows:
		print("SOAK: day %d results %s" % [r["day"], JSON.stringify(r).substr(0, 240)])
	var w := GameWorld.current
	var last: Dictionary = rows.back() if not rows.is_empty() else {}
	print("SOAK: day=%d money=%.0f rep=%.2f served=%d lost=%d entities=%d" % [int(last.get("day", 0)), float(last.get("cash", 0)), float(last.get("rating_after", 0)),
		rows.reduce(func(a, r): return a + int(r["groups_served"]), 0), rows.reduce(func(a, r): return a + int(r["walkouts"]), 0), w.entities.size() if w else 0])
	print("SOAK DONE")
	Saves.delete()
	Engine.time_scale = 1.0
	Engine.physics_ticks_per_second = 60
	get_tree().quit()


## "--format=bar --location=main_street" on the command line, as before.
func _setup() -> Dictionary:
	return load("res://scripts/core/main.gd").setup_from_args()
