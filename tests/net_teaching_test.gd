extends Node
## Two-process test of the guide online (package T1).
##   tools/dev/gd.sh net net_teaching_test
## The host opens a new restaurant with the guided first day; the client
## joins late and must see the current step, finish the first step for
## everyone by walking its own player, see the next one, and skip the guide
## for everyone from its pause menu ("I know this" is the guide_skip request).

var main: Node
var is_host := false


func _ready() -> void:
	is_host = "--net-host" in OS.get_cmdline_user_args()
	Saves.active_slot = "net_teach_host" if is_host else "net_teach_client"
	Saves.delete()
	GuideMemory.use_path("user://net_teach_%s.json" % ("host" if is_host else "client"))
	GuideMemory.reset()
	main = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await get_tree().process_frame
	if is_host:
		await _host()
	else:
		await _client()


func _host() -> void:
	main.start_host({"location": "main_street", "format": "diner", "teach": true, "guide": true})
	var w := GameWorld.current
	w.players()[0].input_override = true
	var t := 0.0
	while t < 40.0 and w.tutorial.walk_active():
		await get_tree().create_timer(0.25).timeout
		t += 0.25
	print("HOST: walk %s, held %s, players %d" % [w.tutorial.walk_state, w.day.held, w.players().size()])
	await get_tree().create_timer(8.0).timeout
	get_tree().quit()


func _client() -> void:
	await get_tree().create_timer(3.0).timeout
	main.start_join("127.0.0.1")
	var t := 0.0
	while GameWorld.current == null and t < 20.0:
		await get_tree().create_timer(0.25).timeout
		t += 0.25
	var w := GameWorld.current
	if w == null:
		print("CLIENT FAIL: never received the world")
		get_tree().quit(1)
		return
	await get_tree().create_timer(3.0).timeout
	var fails := 0
	var v := w.tutorial.view
	print("CLIENT: step %s: %s" % [v.get("id", "-"), v.get("text", "")])
	if not v.get("on", false) or String(v.get("id", "")) != "move":
		fails += 1
		print("CLIENT FAIL: a late joiner doesn't see the current step")
	var card := w.hud.get_node_or_null("GuideCard") as GuideCard
	if card == null or not card._card.visible:
		fails += 1
		print("CLIENT FAIL: the guide card isn't on screen")
	elif not card._text.get_parsed_text().contains(Inputs.glyph(w.players().filter(func(p): return p.is_local())[0].device, "move")):
		fails += 1
		print("CLIENT FAIL: the card doesn't show this screen's own buttons: %s" % card._text.get_parsed_text())
	# Walk our own player: the host sees it and the step is done for everyone.
	var me: PlayerCharacter = null
	for p in w.players():
		if p.is_local():
			me = p
	me.input_override = true
	me.set_input(Vector2(1, 0), false, false, false, false)
	await get_tree().create_timer(0.8).timeout
	me.set_input(Vector2(-1, 0), false, false, false, false)
	await get_tree().create_timer(0.8).timeout
	me.set_input(Vector2.ZERO, false, false, false, false)
	t = 0.0
	while t < 8.0 and String(w.tutorial.view.get("id", "")) == "move":
		await get_tree().create_timer(0.25).timeout
		t += 0.25
	print("CLIENT: after walking, step %s" % w.tutorial.view.get("id", "-"))
	if String(w.tutorial.view.get("id", "")) in ["", "move"]:
		fails += 1
		print("CLIENT FAIL: the joining player's walk didn't finish the step")
	# "I know this" from the client's pause menu.
	w.hud.pause_menu.open()
	await get_tree().process_frame
	var skip: Button = null
	for b in w.hud.pause_menu._list.get_children():
		if b is Button and (b as Button).text.begins_with("I know this"):
			skip = b
	if skip == null or not skip.visible:
		fails += 1
		print("CLIENT FAIL: no \"I know this\" in the joiner's pause menu")
	else:
		skip.pressed.emit()
	t = 0.0
	while t < 6.0 and w.tutorial.view.get("kind", "") == "walk":
		await get_tree().create_timer(0.25).timeout
		t += 0.25
	if w.tutorial.view.get("kind", "") == "walk" or w.tutorial.walk_active():
		fails += 1
		print("CLIENT FAIL: skipping from the client didn't end the guide")
	print("CLIENT: after skipping, the card shows %s (two players: the co-op tip may come next)" % w.tutorial.view.get("id", "nothing"))
	print("CLIENT RESULT: %s (%d failures)" % ["PASS" if fails == 0 else "FAIL", fails])
	get_tree().quit(1 if fails > 0 else 0)
