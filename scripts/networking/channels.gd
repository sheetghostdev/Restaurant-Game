class_name NetChannels
extends RefCounted
## The built-in shared-state channels: what a client does with each piece of
## manager state the host publishes (`world.replicator.publish(key, data)`).
## New systems register their own with Replicator.register_channel.


static func _w() -> GameWorld:
	return GameWorld.current


func register_all() -> void:
	Replicator.register_channel(&"day", func(d: Dictionary): _w().day.apply_shared(d))
	Replicator.register_channel(&"economy", func(d: Dictionary): _w().economy.apply_shared(d))
	Replicator.register_channel(&"orders", func(d: Dictionary): _w().orders.apply_shared(d))
	Replicator.register_channel(&"inventory", func(d: Dictionary): _w().inventory.apply_shared(d))
	Replicator.register_channel(&"forecast", func(d: Dictionary): _w().disasters.apply_shared_forecast(d))
	Replicator.register_channel(&"standing", func(d: Dictionary): _w().deliveries.apply_shared_standing(d))
	Replicator.register_channel(&"menu", func(d: Dictionary): _w().orders.apply_shared_menu(d))
	Replicator.register_channel(&"power", func(d: Dictionary): _w().disasters.apply_shared_power(d))
	Replicator.register_channel(&"train", _apply_theme)
	Replicator.register_channel(&"orbit", _apply_theme)
	# A one-off event: never replayed to someone joining later.
	Replicator.register_channel(&"results", func(d: Dictionary): Events.day_results.emit(d), false)
	Replicator.register_channel(&"tour", func(d: Dictionary): _w().tour = d)
	Replicator.register_channel(&"paper", func(d: Dictionary): _w().day.apply_shared_paper(d))
	Replicator.register_channel(&"deals", func(d: Dictionary): _w().build.apply_shared_deals(d))
	Replicator.register_channel(&"layout", func(d: Dictionary): _w().grid.load_layout(d))
	Replicator.register_channel(&"upgrades", _apply_upgrades)
	Replicator.register_channel(&"alerts", _apply_alerts)


func _apply_theme(d: Dictionary) -> void:
	var w := _w()
	if w.theme_node and w.theme_node.has_method("apply_shared"):
		w.theme_node.apply_shared(d)


## {"u": {upgrade id: times bought}} (see NetRequests.publish_upgrades).
func _apply_upgrades(d: Dictionary) -> void:
	var b := _w().build
	b.upgrades.clear()
	var u: Dictionary = d.get("u", {})
	for k in u:
		b.upgrades[StringName(k)] = int(u[k])


## {alert id: text} of the alerts showing on the host: raise the new ones,
## clear the ones that went away.
func _apply_alerts(d: Dictionary) -> void:
	var w := _w()
	var before: Dictionary = w.get_meta(&"net_alerts", {})
	for k in before:
		if not d.has(k):
			Events.alert.emit(StringName(k), "", false)
	for k in d:
		if before.get(k) != d[k]:
			Events.alert.emit(StringName(k), String(d[k]), true)
	w.set_meta(&"net_alerts", d.duplicate())
