extends Control

const MENU_BACKDROP: GDScript = preload("res://scripts/ui/menu_backdrop.gd")
const UI_FRAME: GDScript = preload("res://scripts/ui/ui_frame.gd")

@onready var status_label: Label = $VBox/StatusLabel
@onready var player_label: Label = $VBox/PlayerLabel
@onready var start_button: Button = $VBox/StartButton
@onready var leave_button: Button = $VBox/LeaveButton

const GAME_SCENE: String = "res://scenes/game.tscn"
const BOOT_MENU_SCENE: String = "res://scenes/boot_menu.tscn"

var _disconnect_overlay_scene: PackedScene = preload("res://scenes/ui/disconnect_overlay.tscn")
var _disconnect_overlay: CanvasLayer

var _player_count: int = 1
## The client that said goodbye, so its disconnect isn't mistaken for a dropout.
var _leaving_peer: int = 0

## Time for the goodbye to arrive before the connection closes.
const LEAVE_NOTICE_SEC: float = 0.1

func _has_active_multiplayer_peer() -> bool:
	return multiplayer.multiplayer_peer != null

func _is_multiplayer_server() -> bool:
	return _has_active_multiplayer_peer() and multiplayer.is_server()

func _get_local_peer_id_or_default(default_value: int = 0) -> int:
	if not _has_active_multiplayer_peer():
		return default_value
	return multiplayer.get_unique_id()

func _get_connected_peer_count() -> int:
	if not _has_active_multiplayer_peer():
		return 0
	return multiplayer.get_peers().size()

func _ready() -> void:
	var backdrop := MENU_BACKDROP.new() as Control
	backdrop.name = "Backdrop"
	add_child(backdrop)
	move_child(backdrop, 0)
	UI_FRAME.frame_behind($VBox)
	($VBox/Title as Label).add_theme_font_size_override("font_size", 40)
	# Register current scene for reconnect routing
	GameState.set_current_scene("lobby")

	# Disconnect overlay setup
	_disconnect_overlay = _disconnect_overlay_scene.instantiate()
	add_child(_disconnect_overlay)

	# GameState disconnect signals
	GameState.peer_disconnected_graceful.connect(_on_peer_disconnected_graceful)
	GameState.peer_reconnected.connect(_on_peer_reconnected)

	# NetworkManager disconnect signals
	NetworkManager.server_disconnected.connect(_on_server_disconnected_lobby)
	NetworkManager.reconnect_succeeded.connect(_on_reconnect_succeeded_lobby)
	NetworkManager.local_disconnected.connect(_on_local_disconnected_lobby)

	# Overlay button signals
	_disconnect_overlay.return_to_menu_pressed.connect(_on_return_to_menu_pressed)

	multiplayer.peer_connected.connect(_on_peer_changed)
	multiplayer.peer_disconnected.connect(_on_peer_changed)
	_update_player_count()
	_update_ui()
	if TestHarness.is_active():
		TestHarness.on_lobby_ready(self)

func _on_peer_changed(_peer_id: int) -> void:
	_update_player_count()
	_update_ui()
	if _player_count == 2 and GameState._inactive_peers.is_empty():
		_disconnect_overlay.hide_overlay()

func _update_player_count() -> void:
	_player_count = 1 + _get_connected_peer_count()

func _update_ui() -> void:
	player_label.text = "Players: %d/2" % _player_count
	if _is_multiplayer_server():
		if _player_count == 2:
			status_label.text = "All players connected."
			start_button.disabled = false
		else:
			status_label.text = "Waiting for player..."
			start_button.disabled = true
		start_button.visible = true
		leave_button.text = "Leave Lobby" if _player_count == 2 else "Cancel"
	else:
		status_label.text = "Waiting for host to start..."
		start_button.visible = false
		leave_button.text = "Leave Lobby"
	if TestHarness.is_active():
		TestHarness.on_lobby_state_changed(self)

## Leaves on purpose. The other player is told, so nobody waits for a reconnect.
func _on_leave_pressed() -> void:
	leave_button.disabled = true
	start_button.disabled = true
	if _get_connected_peer_count() > 0:
		_announce_leaving.rpc()
		await get_tree().create_timer(LEAVE_NOTICE_SEC).timeout
	_on_return_to_menu_pressed()

@rpc("any_peer", "reliable")
func _announce_leaving() -> void:
	_on_peer_leaving(multiplayer.get_remote_sender_id())

func _on_peer_leaving(peer_id: int) -> void:
	if _is_multiplayer_server():
		if GameState.get_team_for_peer(peer_id) != GameState.Team.NONE:
			_leaving_peer = peer_id
	elif peer_id == 1:
		BootMenu.return_status_message = "The host closed the game"
		_on_return_to_menu_pressed()

func _on_start_pressed() -> void:
	if not _is_multiplayer_server() or _player_count != 2:
		return
	start_game.rpc()

@rpc("authority", "reliable", "call_local")
func start_game() -> void:
	get_tree().change_scene_to_file(GAME_SCENE)


# --- Disconnect handling (Tasks 7.1, 7.2) ---

func _on_peer_disconnected_graceful(peer_id: int) -> void:
	if peer_id == _leaving_peer:
		# Free the seat at once instead of holding it for a reconnect.
		_leaving_peer = 0
		GameState.clear_inactive_peer(peer_id)
		return
	_disconnect_overlay.show_client_disconnected()

func _on_peer_reconnected(_peer_id: int) -> void:
	_disconnect_overlay.hide_overlay()
	_update_player_count()
	_update_ui()

func _on_server_disconnected_lobby() -> void:
	# Client side: host disconnected — show overlay and try to reconnect
	_disconnect_overlay.show_host_disconnected()
	NetworkManager.start_auto_reconnect()

func _on_reconnect_succeeded_lobby() -> void:
	_disconnect_overlay.hide_overlay()
	_update_player_count()
	_update_ui()

func _on_local_disconnected_lobby() -> void:
	_disconnect_overlay.show_client_disconnected()

func _on_return_to_menu_pressed() -> void:
	NetworkManager.stop_auto_reconnect()
	NetworkManager.shutdown()
	get_tree().change_scene_to_file(BOOT_MENU_SCENE)

func get_player_count() -> int:
	return _player_count

func start_game_for_test() -> void:
	if _is_multiplayer_server() and TestHarness.is_active():
		start_game.rpc()

func get_test_snapshot() -> Dictionary:
	return {
		"scene": GameState.current_scene,
		"peer_id": _get_local_peer_id_or_default(),
		"is_server": _is_multiplayer_server(),
		"local_team": GameState.local_team,
		"local_money": GameState.local_money,
		"map_width": GameState.map_width,
		"map_height": GameState.map_height,
		"map_seed": GameState.map_seed,
		"paused": get_tree().paused,
		"disconnect_overlay_visible": _disconnect_overlay.is_overlay_visible(),
		"disconnect_overlay_message": _disconnect_overlay.get_message_text(),
		"visible_unit_ids": [],
		"player_count": _player_count,
	}
