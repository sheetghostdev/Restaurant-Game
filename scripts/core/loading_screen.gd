class_name LoadingScreen
extends CanvasLayer
## The card between the title screen and the restaurant, and between tour
## legs (package Q1). It covers the screen while Prewarm builds the models,
## people and shaders the restaurant will need, a few milliseconds per
## frame, so the window never freezes and the bar shows real progress.
## Minimal on purpose, in the UITheme look; restyle freely (V3), keeping
## `open`, `step` and `close`.
##
## Main uses it like this (see main.gd):
##     var ls := LoadingScreen.open(self, "Opening the restaurant")
##     await ls.warm_content()        # before the restaurant is built
##     ... build the restaurant ...
##     await ls.warm_world(world)     # what the restaurant needs, then a first draw
##     ls.close()
## With no screen (headless tests) `wanted()` is false and nothing waits.

## Off: restaurants open at once, as before (dev tools that time their own
## steps from the moment they ask for a restaurant switch it off).
static var enabled := true

## Seconds of warming per phase the card may show before it gives up and
## lets the restaurant open anyway (a very slow machine still gets in).
const MAX_WARM := 20.0

var _bar: ProgressBar
var _step: Label
var _title: Label
var _shown := 0.0     ## what the bar shows (eases towards the real value)
var _target := 0.0
var _from := 0.0      ## the share of the bar this phase starts at
var _span := 1.0      ## and how much of it it fills


static func wanted() -> bool:
	return enabled and DisplayServer.get_name() != "headless"


static func open(parent: Node, title: String) -> LoadingScreen:
	var ls := LoadingScreen.new()
	ls._make(title)
	parent.add_child(ls)
	return ls


func _make(title: String) -> void:
	layer = 120
	process_mode = Node.PROCESS_MODE_ALWAYS
	name = "LoadingScreen"
	var bg := ColorRect.new()
	bg.color = Pal.UI_PAPER_DARK
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(bg)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.theme = UITheme.get_theme()
	bg.add_child(center)
	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(520, 0)
	center.add_child(card)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 14)
	card.add_child(box)
	_title = Label.new()
	_title.text = title
	_title.add_theme_font_override("font", UITheme.font("display"))
	_title.add_theme_font_size_override("font_size", 34)
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_title)
	_bar = ProgressBar.new()
	_bar.min_value = 0.0
	_bar.max_value = 1.0
	_bar.show_percentage = false
	_bar.custom_minimum_size = Vector2(0, 22)
	box.add_child(_bar)
	_step = Label.new()
	_step.text = "Unlocking the doors"
	_step.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_step.add_theme_color_override("font_color", Pal.UI_INK_SOFT)
	box.add_child(_step)


func _process(delta: float) -> void:
	_shown = move_toward(_shown, _target, delta * 1.5) if _target > _shown else _target
	if _bar:
		_bar.value = _shown


## Says what is happening and how far along it is (0..1 of the whole load).
func step(text: String, at: float) -> void:
	if _step:
		_step.text = text
	_target = clampf(at, 0.0, 1.0)


func _run(p: Prewarm) -> void:
	var t0 := Time.get_ticks_msec()
	while not p.run_slice():
		step(p.label(), _from + _span * p.progress())
		await get_tree().process_frame
		if float(Time.get_ticks_msec() - t0) / 1000.0 > MAX_WARM:
			break
	step(p.label(), _from + _span)
	await get_tree().process_frame


## Models and dishes: needs no restaurant (the first 70% of the bar).
func warm_content() -> void:
	await get_tree().process_frame   # the card is on screen before any work
	var p := Prewarm.new()
	Prewarm.content_steps(p)
	_from = 0.0
	_span = 0.7
	await _run(p)
	step("Setting the tables", 0.72)
	await get_tree().process_frame


## The restaurant just built: its people, then one draw of everything.
func warm_world(w: GameWorld) -> void:
	var p := Prewarm.new()
	Prewarm.world_steps(p, w)
	_from = 0.75
	_span = 0.25
	await _run(p)
	step("Open for business", 1.0)


func close() -> void:
	var tw := create_tween()
	tw.tween_property(get_child(0), "modulate:a", 0.0, 0.25)
	tw.tween_callback(queue_free)
