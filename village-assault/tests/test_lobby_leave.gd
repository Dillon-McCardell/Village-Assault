## Feature: lobby-leave
## Nobody can get stuck in the lobby or on a connection that never finishes.
extends GdUnitTestSuite

const LOBBY_SCENE_PATH: String = "res://scenes/lobby.tscn"
const BOOT_MENU_PATH: String = "res://scenes/boot_menu.tscn"
const CLIENT: int = 2

var _port: int = 16480

func before_test() -> void:
	_reset()

func after_test() -> void:
	if get_tree().current_scene != null:
		get_tree().current_scene.free()
	get_tree().current_scene = null
	_reset()

func _reset() -> void:
	NetworkManager.stop_auto_reconnect()
	NetworkManager.shutdown()
	GameState.reset_all()
	GameState.set_current_scene("boot_menu")
	BootMenu.return_status_message = ""

func _open(path: String) -> Node:
	var scene: Node = (load(path) as PackedScene).instantiate()
	get_tree().root.add_child(scene)
	get_tree().current_scene = scene
	return scene

func _open_lobby() -> Node:
	NetworkManager.host(_port)
	_port += 1
	return _open(LOBBY_SCENE_PATH)

func _wait_for_scene() -> void:
	for _frame in range(5):
		await get_tree().process_frame

func _seat_client(token: String) -> void:
	GameState._peer_team[CLIENT] = GameState.Team.RIGHT
	NetworkManager._peer_tokens[CLIENT] = token

func test_a_waiting_host_can_cancel_and_host_again() -> void:
	var lobby := _open_lobby()
	var button := lobby.get_node("VBox/LeaveButton") as Button
	assert_bool(button.is_visible_in_tree()).is_true()
	assert_bool(button.disabled).is_false()
	assert_str(button.text).is_equal("Cancel")
	button.pressed.emit()
	await _wait_for_scene()
	assert_str(get_tree().current_scene.scene_file_path).is_equal(BOOT_MENU_PATH)
	assert_object(NetworkManager.peer).is_null()
	# The port is free again.
	assert_int(NetworkManager.host(_port - 1)).is_equal(OK)

func test_a_client_that_leaves_on_purpose_frees_its_seat_at_once() -> void:
	var lobby := _open_lobby()
	_seat_client("a".repeat(64))
	lobby._on_peer_leaving(CLIENT)
	GameState._on_peer_disconnected(CLIENT)
	assert_bool(lobby._disconnect_overlay.is_overlay_visible()).is_false()
	assert_bool(NetworkManager.can_admit_token("b".repeat(64))).is_true()

func test_a_client_that_drops_out_keeps_its_seat() -> void:
	var lobby := _open_lobby()
	_seat_client("a".repeat(64))
	# A goodbye from someone who isn't seated changes nothing.
	lobby._on_peer_leaving(99)
	GameState._on_peer_disconnected(CLIENT)
	assert_bool(lobby._disconnect_overlay.is_overlay_visible()).is_true()
	assert_bool(NetworkManager.can_admit_token("b".repeat(64))).is_false()
	assert_bool(NetworkManager.can_admit_token("a".repeat(64))).is_true()

func test_going_back_gives_up_on_an_unfinished_connection() -> void:
	var menu := _open(BOOT_MENU_PATH) as BootMenu
	menu.join_for_test("127.0.0.1", 16599)
	assert_object(NetworkManager.peer).is_not_null()
	menu._on_back_pressed()
	assert_object(NetworkManager.peer).is_null()
	assert_bool(menu.main_panel.visible).is_true()
	assert_str(menu.status_label.text).is_equal("Status: Idle")
