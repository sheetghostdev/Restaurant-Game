extends Node
## Top-level scene manager: title menu ↔ running restaurant (offline, hosting
## or joined), plus clean shutdown back to the menu.

const WORLD_SCENE := preload("res://scenes/world/game_world.tscn")

var world: GameWorld
var menu: MainMenu
var _pending_client := false


func _ready() -> void:
	add_to_group(&"main")
	Net.world_init_received.connect(_on_world_init)
	Net.world_reinit_received.connect(_on_world_reinit)
	Net.join_failed.connect(_on_session_ended)
	Net.disconnected.connect(_on_session_ended)
	var args := OS.get_cmdline_user_args()
	if "--autostart" in args:
		start_offline(false, setup_from_args())
	elif "--host" in args:
		start_host(setup_from_args())
	else:
		var ji := args.find("--join")
		if ji >= 0 and ji + 1 < args.size():
			start_join(args[ji + 1])
		else:
			show_menu()


## "--format=bar --location=main_street" on the command line (dev and tests).
static func setup_from_args() -> Dictionary:
	var out := {}
	for a in OS.get_cmdline_user_args():
		for k in ["format", "location", "mode"]:
			if a.begins_with("--%s=" % k):
				out[k] = a.split("=", true, 1)[1]
	return out


func show_menu() -> void:
	if menu == null:
		menu = MainMenu.new()
		menu.main = self
		add_child(menu)
	menu.refresh()
	Audio.set_music_state(&"menu")


func _hide_menu() -> void:
	if menu:
		menu.queue_free()
		menu = null


func _new_world() -> GameWorld:
	_teardown_world()
	world = WORLD_SCENE.instantiate()
	add_child(world)
	return world


func _teardown_world() -> void:
	Audio.stop_all_loops()
	Inputs.release_all()
	get_tree().paused = false
	if world:
		world.queue_free()
		world = null


## `setup` picks a new restaurant: {"location", "format", "name"} (defaults
## to the Corner Diner on Main Street).
func start_offline(continue_save: bool, setup := {}) -> void:
	_hide_menu()
	_launch(continue_save, setup)


func start_host(setup := {}) -> void:
	var port := Net.default_port()
	var err := Net.host(port)
	if err != OK:
		show_menu()
		menu.set_status("Could not host: port %d is in use. Is another game already hosting?" % port)
		return
	_hide_menu()
	_launch(setup.is_empty() and Saves.has_save(), setup)
	Events.notify("Hosting on port %d — friends can join with your IP" % port, &"info")


func start_join(address: String) -> void:
	var err := Net.join(address)
	if err != OK:
		show_menu()
		menu.set_status("Could not connect to %s" % address)
		return
	_pending_client = true
	if menu:
		menu.set_status("Connecting to %s…" % address)


## The online session ended (refused, kicked, host gone, connection lost):
## back to the title, saying why in plain words.
func _on_session_ended(reason: String) -> void:
	_pending_client = false
	_teardown_world()
	show_menu()
	menu.set_status(reason)


## The host moved on (the next tour leg): rebuild from its new restaurant.
func _on_world_reinit(meta: Dictionary, layout: Dictionary) -> void:
	var w := _new_world()
	w.start_client(meta, layout)


func _on_world_init(meta: Dictionary, layout: Dictionary) -> void:
	if not _pending_client:
		return
	_pending_client = false
	_hide_menu()
	var w := _new_world()
	w.start_client(meta, layout)


## Opens the active save slot (`continue_save`) or starts a new restaurant.
## A save that can't be opened never turns into a new game: the title
## screen comes back and says why. Returns false in that case.
func _launch(continue_save: bool, setup := {}) -> bool:
	var data := {}
	var note := ""
	if continue_save:
		var res := Saves.load_slot()
		if not (res["status"] in [Saves.ST_OK, Saves.ST_BACKUP]):
			_launch_failed(String(res["message"]) if res["status"] != Saves.ST_NONE else "There is no saved restaurant in this slot.")
			return false
		data = res["data"]
		note = String(res["message"])
	var w := _new_world()
	if continue_save:
		if not w.load_save(data):
			_teardown_world()
			_launch_failed("This save can't be opened by this version of the game.")
			return false
		if note != "":
			Events.notify(note, &"warning")
	else:
		var fmt := StringName(setup.get("format", "diner"))
		var loc := StringName(setup.get("location", "main_street"))
		var tour: Dictionary = setup.get("tour", {})
		if setup.get("mode", "") == "tour" and tour.is_empty():
			tour = Tour.start(bool(setup.get("strike", false)))
		if not tour.is_empty():
			loc = Tour.location(tour)
		if not Content.formats.has(fmt):
			fmt = &"diner"
		if not Content.locations.has(loc):
			loc = &"main_street"
		w.career.prepare(setup, tour)   # hook: P1 (the run's seed and difficulty)
		w.start_new(loc, fmt, String(setup.get("name", "")), tour)
	w.add_local_player(Inputs.take_primary_device())   # hook: F3 (any device can be player one)
	if "--coop-test" in OS.get_cmdline_user_args():
		w.add_local_player(Inputs.KB_B)
	return true


func _launch_failed(message: String) -> void:
	if Net.is_online():
		Net.leave()
	show_menu()
	menu.set_status(message)


## Closing the window saves too, but only at a safe point (a morning, the
## day's results or an evening); mid-day the last safe point stands.
func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST and world and is_instance_valid(world):
		Saves.save_on_quit(world)


## Franchise Tour: the leg was won, so open at the next place, with the
## same crew (local players and anyone connected online).
func start_next_leg() -> void:
	if world == null or world.tour.is_empty() or not Net.is_authority():
		return
	var t := Tour.next_leg(world.tour, world.economy.money, world.economy.reputation)
	var setup := {"format": String(world.format.id), "name": world.restaurant_name, "tour": t}
	var devices := []
	for p in world.players():
		if p.is_local() and p.device != Inputs.p1_device:   # hook: F3
			devices.push_back(p.device)
	_launch(false, setup)
	for dev in devices:
		world.add_local_player(dev)
	if Net.is_online():
		Net.reinit_peers()
	Events.notify("Franchised! Welcome to %s" % Tour.place_name(Tour.location(t)), &"big", Pal.UI_GOOD)


## The tour is over (won or lost): the run's save goes, back to the title.
func end_tour() -> void:
	Saves.delete()
	_teardown_world()
	Net.leave()
	show_menu()


## hook: P1. Career: reopen the active slot with the same crew (a closed
## restaurant retrying its last day from that morning's save).
func reload_slot() -> void:
	if world == null or not Net.is_authority():
		return
	var devices := []
	for p in world.players():
		if p.is_local() and p.device != Inputs.KB_A:
			devices.push_back(p.device)
	if not _launch(true):
		return
	for dev in devices:
		world.add_local_player(dev)
	if Net.is_online():
		Net.reinit_peers()
	Events.notify("Back to this morning: one more chance", &"big", Pal.UI_WARN)


## hook: P1. Career: the restaurant closed for good; back to the title.
func close_restaurant(note: String) -> void:
	end_tour()
	if menu:
		menu.set_status(note)


## Quit to title: saves at a safe point; mid-day it keeps the last safe
## point (this morning) and says so on the title screen.
func return_to_menu() -> void:
	var note := ""
	if world and Net.is_authority():
		note = Saves.save_on_quit(world)
	_teardown_world()
	Net.leave()
	show_menu()
	if note != "":
		menu.set_status(note)


func debug_reset() -> void:
	var setup := {}
	if world and world.format and world.location:
		setup = {"location": String(world.location.id), "format": String(world.format.id), "name": world.restaurant_name}
	Saves.delete()
	_teardown_world()
	if Net.is_online():
		Net.leave()
	start_offline(false, setup)
