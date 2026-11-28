class_name PlateCooker
extends Cooker
## A cooker for a whole plate (docs/dev/MENUS.md, "Pizza Parlor and Bar"): the
## broiler melts the cheese on a plate of nachos, the chill cabinet sets a
## tiramisu. The plate cooks whichever of its contents works on this heat
## (Cooker does that); this adds the cold mist, the words, and a machine
## rule: only plates that have something to do here are taken from a belt.


## A machine only delivers plates that this cooker can work on.
func auto_refuse(it: Item) -> String:
	if not (it is DishItem):
		return "only takes plates"
	if (it as DishItem).content_on(heat).is_empty():
		return "only takes plates that need chilling" if heat == &"chill" else "only takes plates that can be broiled"
	return ""


func _process(delta: float) -> void:
	if heat != &"chill":
		super._process(delta)
		return
	if fixture == null:
		return
	var k := cooking()
	var active := not k.is_empty() and fixture.is_working()
	Audio.loop(fixture, loop_sound, active)
	if not active or fixture.world == null:
		return
	_fx_t -= delta
	if _fx_t <= 0.0:
		_fx_t = 0.6
		var pos: Vector3 = (k["item"] as Item).global_position + Vector3(0, 0.16, 0)
		fixture.world.fx.steam(pos, 0.45, Color(0.82, 0.93, 1.0, 0.4), true)


func status_text() -> String:
	var k := cooking()
	if k.is_empty():
		return "Set an assembled tiramisu in to chill" if heat == &"chill" else "Put a plate of nachos under the broiler"
	var p: CookProfile = k["profile"]
	return "%s: %s" % [Content.display_name(k["c"]["id"]) if k.has("c") else "Food", p.stage_name(cook_of(k))]
