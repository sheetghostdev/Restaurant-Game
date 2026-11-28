class_name NetSimPeer
extends MultiplayerPeerExtension
## Wraps a real MultiplayerPeer (ENet, Steam) to make the network worse on
## purpose, and to count what goes over it. For tests and development only:
##
##   --net-lag=150     milliseconds added to every packet this game receives
##   --net-jitter=30   up to this many more, at random
##   --net-loss=2      percent of unreliable packets this game receives dropped
##
## The delay applies to what this game *receives*, so with the same flags on
## host and joiner a round trip gets twice the lag. Reliable packets are never
## dropped or reordered (as on a real connection, they only arrive late).
## A peer's disconnect is reported only once its delayed packets are through,
## so a "goodbye" sent just before still arrives.
##
## Counting: `bytes_out[peer]` / `bytes_in[peer]` and `packets_out[peer]` /
## `packets_in[peer]` are the payload bytes and packets per remote peer
## (RPC headers included, UDP and ENet headers not).

var inner: MultiplayerPeer
var lag_ms := 0.0
var jitter_ms := 0.0
var loss := 0.0                 ## 0..1
var bytes_out := {}
var bytes_in := {}
var packets_out := {}
var packets_in := {}

var _queue: Array = []          ## [due_ms, peer, channel, mode, PackedByteArray]
var _cur: Array = []            ## the packet being read (peer, channel, mode)
var _last_due := {}             ## "peer:channel" -> due msec of the last ordered packet
var _gone := {}                 ## peer -> true: disconnected, waiting for its packets to drain
var _target := 0
var _mode := MultiplayerPeer.TRANSFER_MODE_RELIABLE
var _channel := 0
var _rng := RandomNumberGenerator.new()
var _was_connected := false


static func wrap(p: MultiplayerPeer, lag: float, jitter: float, loss_percent: float, seed_value := 0) -> NetSimPeer:
	var s := NetSimPeer.new()
	s.inner = p
	s.lag_ms = maxf(lag, 0.0)
	s.jitter_ms = maxf(jitter, 0.0)
	s.loss = clampf(loss_percent / 100.0, 0.0, 1.0)
	if seed_value != 0:
		s._rng.seed = seed_value
	else:
		s._rng.randomize()
	p.peer_connected.connect(func(id: int): s.peer_connected.emit(id))
	p.peer_disconnected.connect(s._on_inner_gone)
	return s


func total_out() -> int:
	var n := 0
	for k in bytes_out:
		n += int(bytes_out[k])
	return n


func total_in() -> int:
	var n := 0
	for k in bytes_in:
		n += int(bytes_in[k])
	return n


func reset_counters() -> void:
	bytes_out.clear()
	bytes_in.clear()
	packets_out.clear()
	packets_in.clear()


func _on_inner_gone(id: int) -> void:
	if _has_queued(id):
		_gone[id] = true
	else:
		peer_disconnected.emit(id)


func _has_queued(id: int) -> bool:
	for q in _queue:
		if int(q[1]) == id:
			return true
	return false


func _now() -> float:
	return float(Time.get_ticks_msec())


func _poll() -> void:
	if inner == null:
		return
	inner.poll()
	var now := _now()
	while inner.get_available_packet_count() > 0:
		var peer := inner.get_packet_peer()
		var ch := inner.get_packet_channel()
		var mode := inner.get_packet_mode()
		var data := inner.get_packet()
		packets_in[peer] = int(packets_in.get(peer, 0)) + 1
		bytes_in[peer] = int(bytes_in.get(peer, 0)) + data.size()
		if mode == MultiplayerPeer.TRANSFER_MODE_UNRELIABLE and loss > 0.0 and _rng.randf() < loss:
			continue
		var due := now + lag_ms + (_rng.randf() * jitter_ms if jitter_ms > 0.0 else 0.0)
		if mode != MultiplayerPeer.TRANSFER_MODE_UNRELIABLE:
			# Ordered packets keep their order: never due before the last one.
			var key := "%d:%d" % [peer, ch]
			due = maxf(due, float(_last_due.get(key, 0.0)))
			_last_due[key] = due
		_queue.push_back([due, peer, ch, mode, data])
	if not _gone.is_empty():
		for id in _gone.keys():
			if not _has_queued(id):
				_gone.erase(id)
				peer_disconnected.emit(id)


func _first_due() -> int:
	var now := _now()
	var best := -1
	var best_due := INF
	for i in _queue.size():
		var d: float = _queue[i][0]
		if d <= now and d < best_due:
			best_due = d
			best = i
	return best


func _get_available_packet_count() -> int:
	var now := _now()
	var n := 0
	for q in _queue:
		if float(q[0]) <= now:
			n += 1
	return n


func _get_packet_script() -> PackedByteArray:
	var i := _first_due()
	if i < 0:
		return PackedByteArray()
	var q: Array = _queue[i]
	_queue.remove_at(i)
	_cur = [q[1], q[2], q[3]]
	return q[4]


func _get_packet_peer() -> int:
	if _cur.is_empty():
		var i := _first_due()
		return int(_queue[i][1]) if i >= 0 else 0
	return int(_cur[0])


func _get_packet_channel() -> int:
	if _cur.is_empty():
		var i := _first_due()
		return int(_queue[i][2]) if i >= 0 else 0
	return int(_cur[1])


func _get_packet_mode() -> MultiplayerPeer.TransferMode:
	if _cur.is_empty():
		var i := _first_due()
		return int(_queue[i][3]) as MultiplayerPeer.TransferMode if i >= 0 else MultiplayerPeer.TRANSFER_MODE_RELIABLE
	return int(_cur[2]) as MultiplayerPeer.TransferMode


func _put_packet_script(buf: PackedByteArray) -> Error:
	if inner == null:
		return ERR_UNCONFIGURED
	inner.set_target_peer(_target)
	inner.transfer_mode = _mode
	inner.transfer_channel = _channel
	var err := inner.put_packet(buf)
	if err == OK:
		var key := _target
		packets_out[key] = int(packets_out.get(key, 0)) + 1
		bytes_out[key] = int(bytes_out.get(key, 0)) + buf.size()
	return err


func _set_target_peer(p: int) -> void:
	_target = p


func _set_transfer_mode(m: MultiplayerPeer.TransferMode) -> void:
	_mode = m


func _get_transfer_mode() -> MultiplayerPeer.TransferMode:
	return _mode


func _set_transfer_channel(c: int) -> void:
	_channel = c


func _get_transfer_channel() -> int:
	return _channel


func _get_unique_id() -> int:
	return inner.get_unique_id() if inner else 0


func _is_server() -> bool:
	return inner != null and inner.get_unique_id() == 1


func _is_server_relay_supported() -> bool:
	return inner != null and inner.is_server_relay_supported()


func _get_connection_status() -> MultiplayerPeer.ConnectionStatus:
	if inner == null:
		return MultiplayerPeer.CONNECTION_DISCONNECTED
	var st := inner.get_connection_status()
	if st == MultiplayerPeer.CONNECTION_CONNECTED:
		_was_connected = true
	elif st == MultiplayerPeer.CONNECTION_DISCONNECTED and _was_connected and not _queue.is_empty():
		# Let what was already "in the wire" arrive before the line goes dead.
		return MultiplayerPeer.CONNECTION_CONNECTED
	return st


func _get_max_packet_size() -> int:
	return 1 << 24


func _close() -> void:
	if inner:
		inner.close()
	_queue.clear()
	_gone.clear()


func _disconnect_peer(p: int, force: bool) -> void:
	if inner:
		inner.disconnect_peer(p, force)


func _set_refuse_new_connections(enable: bool) -> void:
	if inner:
		inner.refuse_new_connections = enable


func _is_refusing_new_connections() -> bool:
	return inner != null and inner.refuse_new_connections
