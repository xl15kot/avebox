extends Node
# Multiplayer singleton: ENet host/join plus a tiny LAN discovery protocol.
#
# The model is deliberately client-authoritative: every peer simulates its own
# movement and owns the props it grabbed. Net only carries state; gameplay
# authority (targets, chat, kicks, map choice) lives on the host.
#
# Discovery runs on UDP 42048; the game itself uses ENet 42049 by default.

signal roster_changed(ids)
signal connected_ok
signal connect_failed
signal disconnected
signal servers_updated(list)
signal target_hit(tname, dmg)
signal chat_message(nick, text)
signal kicked(reason)

const GAME_PORT_DEFAULT := 42049
const DISC_PORT := 42048
const DISC_MAGIC := "AVEBOX_DISCOVER_V2"
const DISC_TIMEOUT := 1.25

var peer: NetworkedMultiplayerENet = null
var is_server := false
var host_map := "arena"
var host_name := "AVEBOX"
var game_port := GAME_PORT_DEFAULT

var _roster: Array = []
var _names := {}
var _skins := {}
var _skin_tex := {}
var chat_log: Array = []
var _udp_server: PacketPeerUDP = null
var _udp_client: PacketPeerUDP = null
var _discover_t := 0.0
var _discovering := false
var _servers: Array = []
var _connected_ok_emitted := false

var _tree_connected := false


func _ready() -> void:
	set_process(true)
	Settings.connect("skin_changed", self, "_on_local_skin_changed")


func _connect_tree() -> void:
	if _tree_connected:
		return
	_tree_connected = true
	get_tree().connect("network_peer_connected", self, "_on_peer_connected")
	get_tree().connect("network_peer_disconnected", self, "_on_peer_disconnected")
	get_tree().connect("connected_to_server", self, "_on_connected_to_server")
	get_tree().connect("connection_failed", self, "_on_connection_failed")
	get_tree().connect("server_disconnected", self, "_on_server_disconnected")


# ---------------------------------------------------------------- state

func default_port() -> int:
	return GAME_PORT_DEFAULT


func reset() -> void:
	disconnect_peer()


func is_online() -> bool:
	return peer != null and get_tree().network_peer != null


func has_peers() -> bool:
	return is_online() and get_tree().get_network_connected_peers().size() > 0


func my_id() -> int:
	if not is_online():
		return 0
	return get_tree().get_network_unique_id()


func roster() -> Array:
	return _roster.duplicate()


func nick_of(id: int) -> String:
	return String(_names.get(id, "Player%d" % id))


func skin_of(id: int) -> String:
	var sid := String(_skins.get(id, Settings.SKIN_DEFAULT))
	if Settings.skin_def(sid).empty():
		sid = Settings.SKIN_DEFAULT
	return sid


func skin_texture_of(id: int) -> PoolByteArray:
	var b = _skin_tex.get(id, PoolByteArray())
	return b if b is PoolByteArray else PoolByteArray()


func player_count() -> int:
	var n := _roster.size()
	return n if n > 0 else 1


func is_host() -> bool:
	return is_server


# ---------------------------------------------------------------- hosting / joining

func host(port: int = GAME_PORT_DEFAULT, map_id: String = "arena", server_name: String = "AVEBOX") -> bool:
	disconnect_peer()
	_connect_tree()
	peer = NetworkedMultiplayerENet.new()
	peer.set_bind_ip("*")
	var err := peer.create_server(port, 16)
	if err != OK:
		Log.error("NET", "create_server failed: %d" % err)
		peer = null
		return false
	get_tree().network_peer = peer
	is_server = true
	game_port = port
	host_map = map_id
	host_name = server_name
	_roster = [1]
	_names = {1: Settings.player_nick()}
	_skins = {1: Settings.player_skin()}
	_skin_tex = {}
	if Settings.player_skin() == "skin" and Settings.custom_skin_available():
		_skin_tex[1] = Settings.skin_texture_bytes()
	_connected_ok_emitted = true
	_start_udp_announcer()
	emit_signal("roster_changed", _roster.duplicate())
	emit_signal("connected_ok")
	Log.net("hosting on %d, map=%s" % [port, map_id])
	return true


func join(ip: String, port: int = GAME_PORT_DEFAULT) -> bool:
	disconnect_peer()
	_connect_tree()
	peer = NetworkedMultiplayerENet.new()
	var err := peer.create_client(ip, port)
	if err != OK:
		Log.error("NET", "create_client failed: %d" % err)
		peer = null
		return false
	get_tree().network_peer = peer
	is_server = false
	game_port = port
	_connected_ok_emitted = false
	Log.net("connecting to %s:%d" % [ip, port])
	return true


func disconnect_peer() -> void:
	if peer != null:
		peer.close_connection()
	peer = null
	if get_tree().network_peer != null:
		get_tree().network_peer = null
	is_server = false
	_roster.clear()
	_names.clear()
	_skins.clear()
	_skin_tex.clear()
	_connected_ok_emitted = false
	_stop_udp_announcer()
	stop_discovery()
	emit_signal("roster_changed", [])


# ---------------------------------------------------------------- tree callbacks

func _on_peer_connected(id: int) -> void:
	Log.net("peer connected: %d" % id)
	if is_server:
		_roster.append(id)
		_names[id] = "Player%d" % id
		_skins[id] = Settings.SKIN_DEFAULT
		# Custom maps travel with the host: the joining peer receives the JSON
		# payload first, then the map id, so it is already registered locally
		# by the time the menu switches scenes.
		if Settings.is_custom_map(host_map):
			var payload := Settings.custom_map_payload(host_map)
			if not payload.empty():
				rpc_id(id, "_assign_custom_map", payload)
		# Tell the newcomer which map we are playing.
		rpc_id(id, "_assign_map", host_map, host_name)
		_broadcast_roster()


func _on_peer_disconnected(id: int) -> void:
	Log.net("peer disconnected: %d" % id)
	_roster.erase(id)
	_names.erase(id)
	_skins.erase(id)
	_skin_tex.erase(id)
	_broadcast_roster()
	if is_server:
		rpc("_peer_left", id)


func _on_connected_to_server() -> void:
	_connect_tree()
	# Wait for _assign_map / _assign_custom_map before signalling readiness:
	# the menu must not load the map before the host's map is known.
	_connected_ok_emitted = false
	Log.net("connected to server, my id=%d, waiting for map assignment" % my_id())


func _on_connection_failed() -> void:
	Log.warn("NET", "connection failed")
	peer = null
	get_tree().network_peer = null
	emit_signal("connect_failed")


func _on_server_disconnected() -> void:
	Log.warn("NET", "server disconnected")
	peer = null
	get_tree().network_peer = null
	_roster.clear()
	emit_signal("disconnected")


remote func _assign_map(map_id: String, sname: String) -> void:
	host_map = map_id
	host_name = sname
	if not is_server:
		emit_signal("connected_ok")
		Log.net("assigned map: %s" % map_id)


remote func _assign_custom_map(payload: Dictionary) -> void:
	var id := Settings.install_custom_payload(payload, true)
	Settings.reload_custom_maps()
	Log.net("custom map received: %s" % (id if id != "" else "<bad payload>"))


remote func register_player(nick: String, skin := "avebas", tex = PoolByteArray()) -> void:
	if not is_server:
		return
	var sid := get_tree().get_rpc_sender_id()
	if sid <= 0:
		return
	_names[sid] = nick
	if Settings.skin_def(skin).empty():
		skin = Settings.SKIN_DEFAULT
	_skins[sid] = skin
	if skin == "skin" and tex is PoolByteArray and tex.size() > 0 and tex.size() <= 2 * 1024 * 1024:
		_skin_tex[sid] = tex
	else:
		_skin_tex.erase(sid)
	_broadcast_roster()


func _broadcast_roster() -> void:
	if not is_server:
		return
	if _roster.empty():
		_roster = [1]
	var ids := _roster.duplicate()
	var names := _names.duplicate()
	var skins := _skins.duplicate()
	var texes := _skin_tex.duplicate()
	rpc("_roster_sync", ids, names, skins, texes)
	_apply_roster(ids, names, skins, texes)


remote func _roster_sync(ids: Array, names: Dictionary, skins: Dictionary, texes: Dictionary) -> void:
	_apply_roster(ids, names, skins, texes)
	if not is_server and not _roster.has(my_id()) and _roster.size() > 0:
		_roster.append(my_id())


func _apply_roster(ids: Array, names: Dictionary, skins: Dictionary, texes: Dictionary) -> void:
	_roster = ids.duplicate()
	_names = names.duplicate()
	_skins = skins.duplicate()
	_skin_tex = texes.duplicate()
	emit_signal("roster_changed", _roster.duplicate())


remote func _peer_left(id: int) -> void:
	_roster.erase(id)
	_names.erase(id)
	_skins.erase(id)
	_skin_tex.erase(id)
	emit_signal("roster_changed", _roster.duplicate())


func request_register() -> void:
	if not is_online():
		return
	if is_server:
		# rpc_id(1) from the host targets itself and ENet rejects it; the host
		# already owns id 1, so just refresh the local roster entry.
		refresh_my_skin()
		return
	var tex := PoolByteArray()
	if Settings.player_skin() == "skin":
		tex = Settings.skin_texture_bytes()
	rpc_id(1, "register_player", Settings.player_nick(), Settings.player_skin(), tex)


func _on_local_skin_changed(_id: String) -> void:
	refresh_my_skin()


func refresh_my_skin() -> void:
	if not is_online():
		return
	var tex := PoolByteArray()
	if Settings.player_skin() == "skin":
		tex = Settings.skin_texture_bytes()
	if is_server:
		_skins[1] = Settings.player_skin()
		if tex.size() > 0:
			_skin_tex[1] = tex
		else:
			_skin_tex.erase(1)
		_broadcast_roster()
	else:
		rpc_id(1, "register_player", Settings.player_nick(), Settings.player_skin(), tex)


# ---------------------------------------------------------------- in-game rpc helpers

func send_chat(text: String) -> void:
	var t := text.strip_edges()
	if t == "" or not is_online():
		return
	var nick := Settings.player_nick()
	if is_server:
		rpc("_chat", 1, nick, t)
	else:
		rpc_id(1, "_chat", my_id(), nick, t)


remote func _chat(sender: int, nick: String, text: String) -> void:
	if is_server:
		rpc("_chat_relay", sender, nick, text)
	_note_chat(nick, text)
	emit_signal("chat_message", nick, text)


func _note_chat(nick: String, text: String) -> void:
	chat_log.append({"nick": nick, "text": text, "time": OS.get_unix_time()})
	while chat_log.size() > 100:
		chat_log.pop_front()


remote func _chat_relay(sender: int, nick: String, text: String) -> void:
	_note_chat(nick, text)
	emit_signal("chat_message", nick, text)


func send_target_hit(tname: String, dmg: float) -> void:
	if not is_online():
		return
	if is_server:
		rpc("_target_hit", tname, dmg)
	else:
		rpc_id(1, "_target_report", tname, dmg)


remote func _target_report(tname: String, dmg: float) -> void:
	if is_server:
		var from := get_tree().get_rpc_sender_id()
		for id in get_tree().get_network_connected_peers():
			if int(id) != int(from):
				rpc_id(int(id), "_target_hit", tname, dmg)


remote func _target_hit(tname: String, dmg: float) -> void:
	emit_signal("target_hit", tname, dmg)


func kick(id: int, reason: String = "kicked by host") -> void:
	if not is_server or not is_online():
		return
	if id == 1:
		return
	rpc_id(id, "_kicked", reason)
	Log.net("kick %d: %s" % [id, reason])


remote func _kicked(reason: String) -> void:
	emit_signal("kicked", reason)
	disconnect_peer()
	emit_signal("disconnected")


# ---------------------------------------------------------------- LAN discovery

func _start_udp_announcer() -> void:
	_stop_udp_announcer()
	_udp_server = PacketPeerUDP.new()
	if _udp_server.listen(DISC_PORT, "0.0.0.0") != OK:
		Log.warn("NET", "LAN announcer could not bind %d" % DISC_PORT)
		_udp_server = null


func _stop_udp_announcer() -> void:
	if _udp_server != null:
		_udp_server.close()
		_udp_server = null


func start_discovery() -> void:
	_discovering = true
	_discover_t = DISC_TIMEOUT
	_servers.clear()
	if _udp_client == null:
		_udp_client = PacketPeerUDP.new()
		_udp_client.set_broadcast_enabled(true)
		_udp_client.set_dest_address("255.255.255.255", DISC_PORT)
		var pkt := JSON.print({
			"magic": DISC_MAGIC,
			"query": true,
		}).to_utf8()
		_udp_client.put_packet(pkt)
		Log.net("LAN discovery started")
	emit_signal("servers_updated", _servers)


func stop_discovery() -> void:
	_discovering = false
	if _udp_client != null:
		_udp_client.close()
		_udp_client = null


func discovered_servers() -> Array:
	return _servers.duplicate()


func _process(delta: float) -> void:
	if _udp_server != null and _udp_server.get_available_packet_count() > 0:
		var raw := _udp_server.get_packet()
		var txt := raw.get_string_from_utf8()
		if txt.find(DISC_MAGIC) >= 0:
			var reply := JSON.print({
				"magic": DISC_MAGIC,
				"name": host_name,
				"map": host_map,
				"players": player_count(),
				"max": 16,
				"port": game_port,
			}).to_utf8()
			_udp_server.set_dest_address(_udp_server.get_packet_ip(), _udp_server.get_packet_port())
			_udp_server.put_packet(reply)

	if not _discovering:
		return

	if _udp_client != null and _udp_client.get_available_packet_count() > 0:
		var raw2 := _udp_client.get_packet()
		var txt2 := raw2.get_string_from_utf8()
		var parsed := JSON.parse(txt2)
		if parsed.error == OK and typeof(parsed.result) == TYPE_DICTIONARY:
			var d: Dictionary = parsed.result
			if String(d.get("magic", "")) == DISC_MAGIC and not bool(d.get("query", false)):
				var entry := {
					"name": String(d.get("name", "AVEBOX")),
					"map": String(d.get("map", "arena")),
					"players": int(d.get("players", 1)),
					"max": int(d.get("max", 16)),
					"port": int(d.get("port", GAME_PORT_DEFAULT)),
					"ip": _udp_client.get_packet_ip(),
				}
				var replaced := false
				for i in range(_servers.size()):
					if String(_servers[i]["ip"]) == String(entry["ip"]) and int(_servers[i]["port"]) == int(entry["port"]):
						_servers[i] = entry
						replaced = true
						break
				if not replaced:
					_servers.append(entry)
					Log.net("LAN server: %s @ %s" % [entry["name"], entry["ip"]])
				emit_signal("servers_updated", _servers)

	_discover_t -= delta
	if _discover_t <= 0.0:
		# Send one more query before giving up, then stop polling.
		if _discover_t > -1.0:
			_discover_t = -2.0
			if _udp_client != null:
				_udp_client.put_packet(JSON.print({"magic": DISC_MAGIC, "query": true}).to_utf8())
		else:
			_discovering = false
			emit_signal("servers_updated", _servers)


func status_text() -> String:
	if not is_online():
		return "offline"
	if is_server:
		return "host :%d, %d/%d" % [game_port, _roster.size(), 16]
	return "client %d, host %s, ping %d ms" % [my_id(), host_name, 0]


func _exit_tree() -> void:
	disconnect_peer()
