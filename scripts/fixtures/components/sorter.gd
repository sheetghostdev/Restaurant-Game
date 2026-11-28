class_name Sorter
extends Splitter
## Takes items from behind. Items that match its filter go straight on; the
## rest turn off to its right (or its left, if nothing stands on the right).
## Set the filter like any machine's: USE holding an item. With no filter
## set, everything turns off.


func _ready() -> void:
	super._ready()
	uses_filter = true


func _send(s: ItemSlot) -> void:
	var it := s.item
	var key := Automation.kind_key(it)
	var local := Vector2i(0, 1)
	var where := "in front"
	if filter == "" or key != filter:
		local = Vector2i(-1, 0)
		where = "beside"
		if neighbour(world_dir(local)) == null and neighbour(world_dir(Vector2i(1, 0))) != null:
			local = Vector2i(1, 0)
	if pass_slot(s, world_dir(local), 1, where):
		t = 0.0
		if local.x != 0:
			Audio.play_at(&"sorter_route", fixture.global_position, -10.0)  # hook: W1
		set_status(Lamp.GO, "Sorting")
		fixture.mark_dirty()


func idle_text() -> String:
	return "Waiting for something to sort"


func _aim_dir() -> Vector2i:
	var s := fixture.primary_slot()
	if s.item and filter != "" and Automation.kind_key(s.item) == filter:
		return Vector2i(0, 1)
	if s.item and neighbour(world_dir(Vector2i(-1, 0))) == null and neighbour(world_dir(Vector2i(1, 0))) != null:
		return Vector2i(1, 0)
	return Vector2i(-1, 0) if s.item else Vector2i(0, 1)


func output_cells() -> Array[Vector2i]:
	return [fixture.front_cell(), fixture.cell + world_dir(Vector2i(-1, 0)), fixture.cell + world_dir(Vector2i(1, 0))]


func status_text() -> String:
	if why == "":
		return ""
	if filter == "":
		return "%s · No filter: everything turns off" % why
	return "%s · Straight on: %s; the rest turn off" % [why, Automation.kind_name(filter).to_lower()]
