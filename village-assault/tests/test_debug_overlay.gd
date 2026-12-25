## Feature: debug-overlay
## The Settings checkbox toggles FPS, connection details and the console.
extends GdUnitTestSuite

const GAME := preload("res://scenes/game.tscn")
const BOOT_MENU := preload("res://scenes/boot_menu.tscn")
const TEST_SETTINGS_PATH := "user://test_settings_debug_overlay.cfg"

var _was_enabled: bool

func before_test() -> void:
	_was_enabled = UserSettings.debug_overlay_enabled
	UserSettings.set_debug_overlay_enabled(false, false)
	NetworkManager.shutdown()
	GameState.reset_all()

func after_test() -> void:
	UserSettings.set_debug_overlay_enabled(_was_enabled, false)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_SETTINGS_PATH))
	NetworkManager.shutdown()
	GameState.reset_all()

func _start_game() -> Node:
	var game: Node = GAME.instantiate()
	get_tree().root.add_child(game)
	get_tree().current_scene = game
	return game

func test_overlay_is_off_by_default_and_hides_debug_details() -> void:
	var game := _start_game()
	GameState._receive_player_state(GameState.Team.LEFT, 150)
	assert_bool(game.debug_panel.visible).is_false()
	assert_bool(game.debug_overlay.visible).is_false()
	assert_bool(game.debug_info_label.visible).is_false()
	# The normal HUD keeps only money; connection and team moved to the overlay.
	assert_str(game.status_label.text).is_equal("$150")
	game.free()

func test_toggling_the_overlay_shows_fps_status_team_and_console() -> void:
	var game := _start_game()
	GameState._receive_player_state(GameState.Team.LEFT, 100)
	DebugConsole.log_msg("before overlay")

	UserSettings.set_debug_overlay_enabled(true, false)
	assert_bool(game.debug_panel.visible).is_true()
	assert_bool(game.debug_overlay.visible).is_true()
	assert_bool(game.debug_info_label.visible).is_true()
	assert_str(game.debug_info_label.text).contains("FPS:")
	assert_str(game.debug_info_label.text).contains("Status: Offline")
	assert_str(game.debug_info_label.text).contains("Team: Left")
	# Lines logged while hidden are restored from the buffer.
	assert_str(game.debug_overlay.text).contains("before overlay")
	DebugConsole.log_msg("while visible")
	assert_str(game.debug_overlay.text).contains("while visible")

	UserSettings.set_debug_overlay_enabled(false, false)
	assert_bool(game.debug_panel.visible).is_false()
	assert_bool(game.debug_info_label.visible).is_false()
	var hidden_text: String = game.debug_overlay.text
	DebugConsole.log_msg("while hidden")
	# Hidden logging never touches the TextEdit.
	assert_str(game.debug_overlay.text).is_equal(hidden_text)
	game.free()

func test_console_keeps_a_bounded_buffer() -> void:
	var game := _start_game()
	UserSettings.set_debug_overlay_enabled(true, false)
	for i in range(DebugConsole.MAX_BUFFERED_LINES + 50):
		DebugConsole.log_msg("line %d" % i)
	assert_int(DebugConsole.get_buffered_lines().size()).is_equal(DebugConsole.MAX_BUFFERED_LINES)
	assert_int(game.debug_overlay.get_line_count()).is_less_equal(DebugConsole.MAX_BUFFERED_LINES + 1)
	assert_str(game.debug_overlay.text).contains("line %d" % (DebugConsole.MAX_BUFFERED_LINES + 49))
	assert_str(game.debug_overlay.text).not_contains("line 0\n")
	game.free()

func test_setting_persists_and_reloads() -> void:
	UserSettings.set_debug_overlay_enabled(true, true, TEST_SETTINGS_PATH)
	UserSettings.set_debug_overlay_enabled(false, false)
	UserSettings.load_settings(TEST_SETTINGS_PATH)
	assert_bool(UserSettings.debug_overlay_enabled).is_true()

func test_main_menu_and_pause_menu_checkboxes_drive_the_setting() -> void:
	var menu: Control = BOOT_MENU.instantiate()
	get_tree().root.add_child(menu)
	var menu_box := menu.find_child("DebugOverlayCheckBox", true, false) as CheckBox
	assert_object(menu_box).is_not_null()
	assert_bool(menu_box.button_pressed).is_false()
	UserSettings.set_debug_overlay_enabled(true, false)
	assert_bool(menu_box.button_pressed).is_true()
	UserSettings.set_debug_overlay_enabled(false, false)
	menu.free()

	var game := _start_game()
	var pause_menu: CanvasLayer = game._pause_menu
	pause_menu.show_pause_menu()
	(pause_menu.find_child("SettingsButton", true, false) as Button).emit_signal("pressed")
	assert_bool(pause_menu.settings_view.visible).is_true()
	var pause_box := pause_menu.settings_view.find_child("DebugOverlayCheckBox", true, false) as CheckBox
	# Toggling persists by default, so drive the setting without saving it.
	pause_box.set_pressed_no_signal(true)
	UserSettings.set_debug_overlay_enabled(true, false)
	assert_bool(game.debug_info_label.visible).is_true()
	(pause_menu.settings_view.find_child("SettingsBackButton", true, false) as Button).emit_signal("pressed")
	assert_bool(pause_menu.settings_view.visible).is_false()
	game.free()

func test_console_spans_the_window_bottom_and_hud_reclaims_its_space() -> void:
	var game := _start_game()
	await get_tree().process_frame
	var window_size: Vector2 = game.get_viewport().get_visible_rect().size
	var shop_button: Button = game.get_node("CanvasLayer/UI/ShopMenu")._origin_button
	# With the console hidden, the Shop sits near the true window bottom.
	var hidden_bottom := shop_button.position.y + shop_button.size.y
	assert_float(window_size.y - hidden_bottom).is_less(40.0)

	UserSettings.set_debug_overlay_enabled(true, false)
	await get_tree().process_frame
	var panel: ColorRect = game.debug_panel
	assert_float(panel.get_global_rect().end.y).is_equal_approx(window_size.y, 0.5)
	assert_float(panel.get_global_rect().size.x).is_equal_approx(window_size.x, 0.5)
	# With the console shown, the Shop moves up to clear it.
	var shown_bottom := shop_button.position.y + shop_button.size.y
	assert_float(shown_bottom).is_less_equal(panel.get_global_rect().position.y)
	game.free()

func test_pause_dim_covers_the_whole_window() -> void:
	var game := _start_game()
	await get_tree().process_frame
	var background := game._pause_menu.get_node("Background") as ColorRect
	game._pause_menu.show_pause_menu()
	assert_float(background.get_global_rect().end.y).is_equal_approx(
		game.get_viewport().get_visible_rect().size.y, 0.5
	)
	game.free()

func test_fullscreen_setting_persists_and_never_applies_in_test_runs() -> void:
	var was := UserSettings.fullscreen_enabled
	# GdUnit runs must keep their window, whatever the player's saved choice.
	assert_bool(UserSettings.can_change_window_mode()).is_false()
	UserSettings.set_fullscreen_enabled(true, true, TEST_SETTINGS_PATH)
	assert_int(DisplayServer.window_get_mode()).is_not_equal(DisplayServer.WINDOW_MODE_FULLSCREEN)
	UserSettings.set_fullscreen_enabled(false, false)
	UserSettings.load_settings(TEST_SETTINGS_PATH)
	assert_bool(UserSettings.fullscreen_enabled).is_true()
	UserSettings.set_fullscreen_enabled(was, false)

func test_settings_form_has_a_fullscreen_checkbox_that_tracks_the_setting() -> void:
	var was := UserSettings.fullscreen_enabled
	UserSettings.set_fullscreen_enabled(false, false)
	var menu: Control = BOOT_MENU.instantiate()
	get_tree().root.add_child(menu)
	var box := menu.find_child("FullscreenCheckBox", true, false) as CheckBox
	assert_object(box).is_not_null()
	assert_bool(box.button_pressed).is_false()
	UserSettings.set_fullscreen_enabled(true, false)
	assert_bool(box.button_pressed).is_true()
	UserSettings.set_fullscreen_enabled(was, false)
	menu.free()

func test_debug_details_stay_clear_of_the_action_bar() -> void:
	var game := _start_game()
	GameState._receive_player_state(GameState.Team.LEFT, 100)
	UserSettings.set_debug_overlay_enabled(true, false)
	await get_tree().process_frame
	var info: Rect2 = game.debug_info_label.get_global_rect()
	var toolbar: Rect2 = game.troop_command_ui._toolbar.get_global_rect()
	# The details stack one per line in the left margin instead of one long row.
	assert_int(game.debug_info_label.text.count("\n")).is_greater_equal(2)
	assert_bool(info.intersects(toolbar)).override_failure_message(
		"debug details %s overlap the action bar %s" % [info, toolbar]
	).is_false()
	game.free()
