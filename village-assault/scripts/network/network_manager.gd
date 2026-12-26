extends Node

const DEFAULT_PORT: int = 12345
const DEFAULT_MAX_CLIENTS: int = 1

signal host_started(port: int)
signal join_started(address: String, port: int)
signal connection_failed
signal connected_to_server
signal server_disconnected
signal reconnect_attempted
signal reconnect_succeeded
signal reconnect_failed
signal local_disconnected

var _joined_successfully: bool = false
var reconnect_token: String = ""
var _peer_tokens: Dictionary = {}
var peer: ENetMultiplayerPeer
var _last_host_address: String = ""
var _last_host_port: int = DEFAULT_PORT
var _last_host_max_clients: int = DEFAULT_MAX_CLIENTS
var _was_host: bool = false
var _auto_reconnect_timer: Timer = null
var _is_reconnecting: bool = false

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var scene_multiplayer := multiplayer as SceneMultiplayer
	scene_multiplayer.auth_callback = _on_auth_data
	scene_multiplayer.peer_authenticating.connect(_on_peer_authenticating)
	scene_multiplayer.peer_authentication_failed.connect(_on_auth_failed)
	multiplayer.connected_to_server.connect(_on_connected_to_server)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)

func _unhandled_input(event: InputEvent) -> void:
	if BuildInfo.is_release():
		return
	# F9: toggle simulated disconnect / reconnect for testing
	if event is InputEventKey and event.pressed and event.keycode == KEY_F9:
		if peer == null:
			if _was_host:
				DebugConsole.log_msg("F9: Re-hosting on port %d" % _last_host_port)
				host(_last_host_port, _last_host_max_clients)
			else:
				DebugConsole.log_msg("F9: Reconnecting to %s:%d" % [_last_host_address, _last_host_port])
				attempt_reconnect()
		else:
			DebugConsole.log_msg("F9: Simulating disconnect")
			simulate_disconnect()

func host(port: int = DEFAULT_PORT, max_clients: int = DEFAULT_MAX_CLIENTS) -> Error:
	_last_host_port = port
	_last_host_max_clients = max_clients
	_was_host = true
	forget_session()
	stop_auto_reconnect()
	shutdown()
	_peer_tokens.clear()
	var enet := ENetMultiplayerPeer.new()
	var result := enet.create_server(port, mini(max_clients, DEFAULT_MAX_CLIENTS))
	if result != OK:
		return result
	multiplayer.multiplayer_peer = enet
	peer = enet
	host_started.emit(port)
	return OK

func join(address: String, port: int = DEFAULT_PORT) -> Error:
	if address != _last_host_address or port != _last_host_port:
		forget_session()
	elif _joined_successfully:
		_is_reconnecting = true
	if not _is_reconnecting:
		stop_auto_reconnect()
	if reconnect_token.is_empty():
		reconnect_token = Crypto.new().generate_random_bytes(32).hex_encode()
	_was_host = false
	shutdown()
	_last_host_address = address
	_last_host_port = port
	var enet := ENetMultiplayerPeer.new()
	var result := enet.create_client(address, port)
	if result != OK:
		return result
	multiplayer.multiplayer_peer = enet
	peer = enet
	join_started.emit(address, port)
	return OK

func is_host() -> bool:
	return multiplayer.multiplayer_peer != null and multiplayer.is_server()

func shutdown() -> void:
	if multiplayer.multiplayer_peer:
		multiplayer.multiplayer_peer.close()
	multiplayer.multiplayer_peer = null
	peer = null

## Simulate a network disconnect without closing the window.
## Useful for testing disconnect handling. Closes the ENet peer so the
## remote side sees a proper peer_disconnected / server_disconnected event.
func simulate_disconnect() -> void:
	if peer == null:
		push_warning("simulate_disconnect: no active peer to disconnect")
		return
	var was_server := multiplayer.is_server()
	push_warning("simulate_disconnect: forcing ENet peer disconnect (was_server=%s)" % str(was_server))
	# Manually trigger peer_disconnected for all remote peers before closing,
	# because peer.close() + nulling multiplayer_peer races with Godot's
	# internal disconnect callbacks.
	if was_server:
		var remote_peers := multiplayer.get_peers()
		peer.close()
		multiplayer.multiplayer_peer = null
		peer = null
		for remote_id in remote_peers:
			GameState._on_peer_disconnected(remote_id)
	else:
		peer.close()
		multiplayer.multiplayer_peer = null
		peer = null
	local_disconnected.emit()

func attempt_reconnect() -> void:
	# Clean up any stale peer before reconnecting
	if multiplayer.multiplayer_peer:
		multiplayer.multiplayer_peer.close()
		multiplayer.multiplayer_peer = null
		peer = null
	_is_reconnecting = true
	reconnect_attempted.emit()
	if join(_last_host_address, _last_host_port) != OK:
		_on_connection_failed()

func start_auto_reconnect(interval: float = 5.0) -> void:
	stop_auto_reconnect()
	_auto_reconnect_timer = Timer.new()
	_auto_reconnect_timer.wait_time = interval
	_auto_reconnect_timer.one_shot = false
	_auto_reconnect_timer.timeout.connect(attempt_reconnect)
	add_child(_auto_reconnect_timer)
	_auto_reconnect_timer.start()

func stop_auto_reconnect() -> void:
	if _auto_reconnect_timer != null:
		_auto_reconnect_timer.stop()
		_auto_reconnect_timer.queue_free()
		_auto_reconnect_timer = null

func _on_connected_to_server() -> void:
	_joined_successfully = true
	# Scene listeners must see the reconnect flag until routing has completed.
	connected_to_server.emit()
	if _is_reconnecting:
		GameState.request_current_scene.rpc_id(1)
		_is_reconnecting = false
		stop_auto_reconnect()
		reconnect_succeeded.emit()

func _on_connection_failed() -> void:
	shutdown()
	if _is_reconnecting:
		reconnect_failed.emit()
	connection_failed.emit()

func _on_peer_authenticating(peer_id: int) -> void:
	if not is_host():
		(multiplayer as SceneMultiplayer).send_auth(peer_id, reconnect_token.to_utf8_buffer())

func can_admit_token(token: String) -> bool:
	GameState.expire_lobby_reservations()
	if token.length() != 64 or not token.is_valid_hex_number(false):
		return false
	if GameState._peer_team.size() >= 2 or not _peer_tokens.is_empty():
		return false
	if not GameState._inactive_peers.is_empty():
		for record in GameState._inactive_peers.values():
			if record.get("reconnect_token", "") == token:
				return true
		return false
	return GameState.current_scene == "lobby"

func forget_session() -> void:
	stop_auto_reconnect()
	_is_reconnecting = false
	_joined_successfully = false
	reconnect_token = ""

func get_peer_token(peer_id: int) -> String:
	return str(_peer_tokens.get(peer_id, ""))

func _on_auth_data(peer_id: int, data: PackedByteArray) -> void:
	var api := multiplayer as SceneMultiplayer
	if is_host():
		var token := data.get_string_from_utf8()
		if not can_admit_token(token):
			api.disconnect_peer(peer_id)
			return
		_peer_tokens[peer_id] = token
		api.send_auth(peer_id, "accepted".to_utf8_buffer())
		api.complete_auth(peer_id)
	elif peer_id == 1 and data.get_string_from_utf8() == "accepted":
		api.complete_auth(peer_id)

func _on_auth_failed(peer_id: int) -> void:
	_peer_tokens.erase(peer_id)
	if not is_host():
		call_deferred("_on_connection_failed")

func _on_server_disconnected() -> void:
	server_disconnected.emit()
