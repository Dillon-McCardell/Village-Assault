## Feature: troop-selection
## Scene-level coverage for world selection, filtering, and command routing.
extends GdUnitTestSuite

const GAME_SCENE: PackedScene = preload("res://scenes/game.tscn")
const TacticalOrder = preload("res://scripts/game.gd").TacticalOrder
const TroopStatus = preload("res://scripts/test_unit.gd").TroopStatus

var _next_test_port: int = NetworkManager.DEFAULT_PORT + 700

func _reset_runtime_state() -> void:
	NetworkManager.stop_auto_reconnect()
	NetworkManager.shutdown()
	GameState.reset_all()
	GameState.set_current_scene("boot_menu")
	get_tree().paused = false

func _mount_node(node: Node) -> void:
	get_tree().root.add_child(node)
	get_tree().current_scene = node

func _clear_node(node: Node) -> void:
	if node != null and is_instance_valid(node):
		node.queue_free()
	get_tree().current_scene = null
	get_tree().paused = false

func _start_host_game() -> Node:
	_reset_runtime_state()
	NetworkManager.host(_next_test_port)
	_next_test_port += 1
	GameState.set_world_settings(64, 20, 424242)
	GameState.local_team = GameState.Team.LEFT
	var game := GAME_SCENE.instantiate()
	_mount_node(game)
	var heights: Array[int] = []
	heights.resize(64)
	heights.fill(10)
	var territory: TerritoryManager = game.territory_manager
	territory.apply_test_terrain_layout(heights, [], [])
	return game

func _spawn_troop(game: Node, item_id: String, unit_id: int, tile_x: int) -> Node2D:
	var territory := game.get_node("TerritoryManager") as TerritoryManager
	var tile := Vector2i(
		tile_x,
		territory.get_surface_tile_y_at_x(float(tile_x * territory.tile_size)) - 1
	)
	var payload: Dictionary = game.get_troop_spawn_payload(item_id)
	var position := territory.troop_stand_tile_to_world_position(tile, 1)
	game.spawn_unit(position, GameState.Team.LEFT, item_id, unit_id, payload)
	var troop: Node2D = game.get_unit_by_id(unit_id)
	troop.position = territory.troop_stand_tile_to_world_position(
		tile,
		int(troop.get("_troop_occupancy_width_tiles"))
	)
	return troop

func _mouse_button(
	position: Vector2,
	button: int,
	pressed: bool,
	shift_pressed: bool = false
) -> InputEventMouseButton:
	var event := InputEventMouseButton.new()
	event.position = position
	event.button_index = button as MouseButton
	event.pressed = pressed
	event.shift_pressed = shift_pressed
	return event

func _click_troop(game: Node, troop: Node2D, shift_pressed: bool = false) -> void:
	var screen_position: Vector2 = game.world_to_screen_position(troop.global_position)
	game._input(_mouse_button(screen_position, MOUSE_BUTTON_LEFT, true, shift_pressed))
	game._input(_mouse_button(screen_position, MOUSE_BUTTON_LEFT, false, shift_pressed))

func _open_roster(game: Node, item_id: String) -> void:
	var type_button := game.troop_command_ui.get_type_button(item_id) as Button
	type_button.gui_input.emit(_mouse_button(Vector2.ZERO, MOUSE_BUTTON_RIGHT, true))

func test_click_and_shift_click_toggle_selection_cohort() -> void:
	var game := _start_host_game()
	var grunt := _spawn_troop(game, "troop_grunt", 1, 12)
	var ranger := _spawn_troop(game, "troop_ranger", 2, 18)

	_click_troop(game, grunt)
	assert_array(game.get_troop_selection_cohort_ids()).contains_exactly([1])

	_click_troop(game, ranger, true)
	assert_array(game.get_troop_selection_cohort_ids()).contains_exactly([1, 2])

	_click_troop(game, grunt, true)
	assert_array(game.get_troop_selection_cohort_ids()).contains_exactly([2])

	_clear_node(game)
	_reset_runtime_state()

func test_click_area_and_pointer_follow_the_visible_troop_body() -> void:
	var game := _start_host_game()
	var types := ["troop_miner", "troop_grunt", "troop_scout", "troop_ranger", "troop_brute"]
	for i in range(types.size()):
		var troop := _spawn_troop(game, types[i], i + 1, 12 + i * 3)
		var body := troop.get_node("Body") as Polygon2D
		var bounds: Rect2 = troop.get_selection_world_rect()
		assert_vector(bounds.get_center()).is_equal(body.global_position)
		var top := troop.global_position - Vector2(0, troop.unit_height)
		var point: Vector2 = game.world_to_screen_position(top + Vector2.DOWN)
		game._input(_mouse_button(point, MOUSE_BUTTON_LEFT, true))
		game._input(_mouse_button(point, MOUSE_BUTTON_LEFT, false))
		assert_array(game.get_active_troop_selection_ids()).contains_exactly([i + 1])
		assert_vector(troop.to_global(troop._selection_marker_tip())).is_equal(top + Vector2.UP * 2)
		assert_bool(bounds.has_point(troop.global_position + Vector2.DOWN * 6)).is_false()

	_clear_node(game)
	_reset_runtime_state()

func test_selection_pointer_clears_health_bar_and_tracks_active_group() -> void:
	var game := _start_host_game()
	var miner := _spawn_troop(game, "troop_miner", 1, 12)
	_spawn_troop(game, "troop_grunt", 2, 16)
	game.select_troops_by_ids([1, 2])
	var healthy_tip: Vector2 = miner._selection_marker_tip()
	miner.current_health = miner.max_health - 1
	var border := miner.get_node("HealthBar/Border") as ColorRect
	assert_bool(border.is_visible_in_tree()).is_true()
	assert_float(miner.to_global(miner._selection_marker_tip()).y).is_less(border.global_position.y)
	miner.current_health = miner.max_health
	assert_vector(miner._selection_marker_tip()).is_equal(healthy_tip)
	game.filter_troop_selection_to_type("troop_grunt")
	assert_bool(miner._selected).is_true()
	assert_bool(miner._selection_active).is_false()
	game.restore_full_troop_selection()
	assert_bool(miner._selection_active).is_true()
	game.clear_troop_selection()
	assert_bool(miner._selected).is_false()

	_clear_node(game)
	_reset_runtime_state()

func test_drag_selection_captures_multiple_allied_troops() -> void:
	var game := _start_host_game()
	var grunt := _spawn_troop(game, "troop_grunt", 1, 12)
	var ranger := _spawn_troop(game, "troop_ranger", 2, 18)
	var grunt_screen: Vector2 = game.world_to_screen_position(grunt.global_position)
	var ranger_screen: Vector2 = game.world_to_screen_position(ranger.global_position)
	var start := Vector2(minf(grunt_screen.x, ranger_screen.x) - 24.0, grunt_screen.y - 36.0)
	var finish := Vector2(maxf(grunt_screen.x, ranger_screen.x) + 24.0, ranger_screen.y + 36.0)

	game._input(_mouse_button(start, MOUSE_BUTTON_LEFT, true))
	game._input(_mouse_button(finish, MOUSE_BUTTON_LEFT, false))

	assert_array(game.get_troop_selection_cohort_ids()).contains_exactly([1, 2])
	assert_array(game.get_active_troop_selection_ids()).contains_exactly([1, 2])

	_clear_node(game)
	_reset_runtime_state()

func test_type_filter_preserves_cohort_and_commands_only_active_subset() -> void:
	var game := _start_host_game()
	var grunt := _spawn_troop(game, "troop_grunt", 1, 12)
	var ranger := _spawn_troop(game, "troop_ranger", 2, 18)
	game.select_troops_by_ids([1, 2])

	game.filter_troop_selection_to_type("troop_ranger")
	game._on_tactical_order_requested(TacticalOrder.ADVANCE)

	assert_array(game.get_troop_selection_cohort_ids()).contains_exactly([1, 2])
	assert_array(game.get_active_troop_selection_ids()).contains_exactly([2])
	assert_int(grunt.current_order).is_equal(TacticalOrder.DEFEND)
	assert_int(ranger.current_order).is_equal(TacticalOrder.ADVANCE)
	assert_bool(game.troop_command_ui.get_toolbar().visible).is_true()
	# Type filters show the troop icon plus a count; the name lives in the tooltip.
	assert_str(game.troop_command_ui.get_type_button("troop_ranger").text).is_equal("1")
	assert_str(game.troop_command_ui.get_type_button("troop_grunt").text).is_equal("0/1")
	assert_str(game.troop_command_ui.get_type_button("troop_grunt").tooltip_text).contains("Grunt")
	assert_object(game.troop_command_ui.get_type_button("troop_grunt").icon).is_not_null()

	_clear_node(game)
	_reset_runtime_state()

func test_retreat_command_disengages_and_moves_selected_troop_toward_base() -> void:
	var game := _start_host_game()
	var territory := game.get_node("TerritoryManager") as TerritoryManager
	var base_anchor := territory.get_base_anchor_world(GameState.Team.LEFT)
	var base_tile := Vector2i(
		territory.world_to_tile(base_anchor).x,
		territory.get_surface_tile_y_at_x(base_anchor.x) - 1
	)
	assert_bool(territory.is_troop_standable_tile(base_tile, 1, 1)).is_true()
	var start_tile := territory.get_troop_walk_target(base_tile, 1, 1, 1)
	assert_vector(start_tile).is_not_equal(Vector2i(-1, -1))
	var troop := _spawn_troop(game, "troop_grunt", 1, start_tile.x)
	troop.position = territory.troop_stand_tile_to_world_position(start_tile, 1)
	var enemy_position := troop.position + Vector2(8.0, 0.0)
	game.spawn_unit(
		enemy_position,
		GameState.Team.RIGHT,
		"troop_grunt",
		2,
		game.get_troop_spawn_payload("troop_grunt")
	)
	var enemy: Node2D = game.get_unit_by_id(2)
	enemy.position = enemy_position
	game.select_troops_by_ids([1])
	var start_position := troop.position

	game.troop_command_ui.order_requested.emit(TacticalOrder.RETREAT)
	troop._physics_process(0.1)

	assert_int(troop.current_order).is_equal(TacticalOrder.RETREAT)
	assert_int(troop.current_status).is_equal(TroopStatus.RETREATING)
	assert_float(troop.position.x).is_less(start_position.x)

	_clear_node(game)
	_reset_runtime_state()

func test_restore_all_reactivates_every_troop_in_the_cohort() -> void:
	var game := _start_host_game()
	_spawn_troop(game, "troop_grunt", 1, 12)
	_spawn_troop(game, "troop_miner", 2, 18)
	game.select_troops_by_ids([1, 2])
	game.filter_troop_selection_to_type("troop_miner")

	game.restore_full_troop_selection()

	assert_array(game.get_troop_selection_cohort_ids()).contains_exactly([1, 2])
	assert_array(game.get_active_troop_selection_ids()).contains_exactly([1, 2])
	assert_str(game.troop_command_ui.get_all_button().text).is_equal("All 2")

	_clear_node(game)
	_reset_runtime_state()

func test_right_click_move_routes_target_to_active_selection() -> void:
	var game := _start_host_game()
	var grunt := _spawn_troop(game, "troop_grunt", 1, 12)
	var ranger := _spawn_troop(game, "troop_ranger", 2, 18)
	game.select_troops_by_ids([1, 2])
	game.filter_troop_selection_to_type("troop_grunt")
	var territory := game.get_node("TerritoryManager") as TerritoryManager
	var target_tile := Vector2i(
		24,
		territory.get_surface_tile_y_at_x(24.0 * territory.tile_size) - 1
	)
	var target_screen: Vector2 = game.world_to_screen_position(
		territory.troop_stand_tile_to_world_position(target_tile, 1)
	)

	game._input(_mouse_button(target_screen, MOUSE_BUTTON_RIGHT, true))
	game._input(_mouse_button(target_screen, MOUSE_BUTTON_RIGHT, false))

	assert_int(grunt.current_order).is_equal(TacticalOrder.MOVE)
	assert_vector(grunt.command_target_tile).is_equal(target_tile)
	assert_int(ranger.current_order).is_equal(TacticalOrder.DEFEND)

	_clear_node(game)
	_reset_runtime_state()

func test_type_roster_opens_from_right_click_and_disclosure() -> void:
	var game := _start_host_game()
	_spawn_troop(game, "troop_miner", 1, 12)
	_spawn_troop(game, "troop_miner", 2, 16)
	_spawn_troop(game, "troop_miner", 3, 20)
	game.select_troops_by_ids([1, 2, 3])

	_open_roster(game, "troop_miner")

	assert_bool(game.troop_command_ui.get_roster_panel().visible).is_true()
	assert_int(game.troop_command_ui.get_roster_rows().get_child_count()).is_equal(3)
	assert_str(game.troop_command_ui.get_roster_rows().get_child(0).name).is_equal("RosterRow_1")
	assert_bool(game.troop_command_ui.get_roster_all_checkbox().button_pressed).is_true()

	game.troop_command_ui.close_roster()
	game.troop_command_ui.get_type_disclosure_button("troop_miner").pressed.emit()
	assert_bool(game.troop_command_ui.get_roster_panel().visible).is_true()

	_clear_node(game)
	_reset_runtime_state()

func test_roster_narrows_three_miners_and_commands_only_active_rows() -> void:
	var game := _start_host_game()
	var first := _spawn_troop(game, "troop_miner", 1, 12)
	var second := _spawn_troop(game, "troop_miner", 2, 16)
	var third := _spawn_troop(game, "troop_miner", 3, 20)
	game.select_troops_by_ids([1, 2, 3])
	_open_roster(game, "troop_miner")

	game.troop_command_ui.get_roster_row(2).gui_input.emit(
		_mouse_button(Vector2.ZERO, MOUSE_BUTTON_LEFT, true)
	)
	game._on_tactical_order_requested(TacticalOrder.ADVANCE)

	assert_array(game.get_troop_selection_cohort_ids()).contains_exactly([1, 2, 3])
	assert_array(game.get_active_troop_selection_ids()).contains_exactly([1, 3])
	assert_int(first.current_order).is_equal(TacticalOrder.ADVANCE)
	assert_int(second.current_order).is_equal(TacticalOrder.DEFEND)
	assert_int(third.current_order).is_equal(TacticalOrder.ADVANCE)
	assert_bool(game.troop_command_ui.get_roster_panel().visible).is_true()

	_clear_node(game)
	_reset_runtime_state()

func test_roster_shift_click_toggles_stable_contiguous_range() -> void:
	var game := _start_host_game()
	for unit_id in range(1, 5):
		_spawn_troop(game, "troop_grunt", unit_id, 8 + unit_id * 4)
	game.select_troops_by_ids([1, 2, 3, 4])
	game.set_troop_type_active("troop_grunt", false)
	_open_roster(game, "troop_grunt")

	game.troop_command_ui.get_roster_row(2).gui_input.emit(
		_mouse_button(Vector2.ZERO, MOUSE_BUTTON_LEFT, true)
	)
	game.troop_command_ui.get_roster_row(4).gui_input.emit(
		_mouse_button(Vector2.ZERO, MOUSE_BUTTON_LEFT, true, true)
	)

	assert_array(game.get_active_troop_selection_ids()).contains_exactly([2, 3, 4])
	assert_bool(game.troop_command_ui.get_roster_all_checkbox().button_pressed).is_false()
	assert_bool(game.troop_command_ui.get_roster_panel().visible).is_true()

	_clear_node(game)
	_reset_runtime_state()

func test_roster_refreshes_replicated_health_and_status_without_reordering() -> void:
	var game := _start_host_game()
	var first := _spawn_troop(game, "troop_ranger", 1, 12)
	_spawn_troop(game, "troop_ranger", 2, 18)
	game.select_troops_by_ids([1, 2])
	_open_roster(game, "troop_ranger")

	first.max_health = 10
	first.current_health = 3
	first.current_status = TroopStatus.ENGAGING_ENEMY
	game._refresh_troop_selection_state()
	var first_row := game.troop_command_ui.get_roster_row(1) as Button
	var health := first_row.find_child("HealthBar", true, false) as ProgressBar
	var status := first_row.find_child("StatusIcon", true, false) as Label

	assert_float(health.value).is_equal_approx(30.0, 0.01)
	assert_str(health.tooltip_text).is_equal("Health: 3/10")
	assert_str(status.text).is_equal("X")
	assert_str(status.tooltip_text).is_equal("Engaging enemy")
	assert_str(game.troop_command_ui.get_roster_rows().get_child(0).name).is_equal("RosterRow_1")

	_clear_node(game)
	_reset_runtime_state()

func _right_click_tile(game: Node, tile: Vector2i) -> void:
	var center: Vector2 = game.territory_manager.tile_to_world_center(tile)
	var screen: Vector2 = game.world_to_screen_position(center)
	game._input(_mouse_button(screen, MOUSE_BUTTON_RIGHT, true))
	game._input(_mouse_button(screen, MOUSE_BUTTON_RIGHT, false))

func test_move_under_overhang_accepts_background_and_rejects_buried_block() -> void:
	var game := _start_host_game()
	var territory: TerritoryManager = game.territory_manager
	var troop := _spawn_troop(game, "troop_miner", 1, 12)
	game.select_troops_by_ids([1])
	var backdrop := Vector2i(16, 9)
	territory.tile_map.set_cell(territory.UNDERGROUND_LAYER, backdrop, 0, territory.TILE_DIRT_DARK)
	assert_bool(territory.is_fog_revealed_to_team(backdrop, GameState.Team.LEFT)).is_false()
	assert_bool(game.move_feedback.visible).is_false()
	_right_click_tile(game, backdrop)
	assert_bool(game.move_feedback.visible).is_true()
	assert_bool(game.move_feedback.accepted).is_true()
	assert_vector(game.move_feedback.position).is_equal(territory.tile_to_world_center(backdrop))
	assert_vector(troop.command_target_tile).is_equal(backdrop)
	var revision: int = troop.order_revision
	var buried := Vector2i(18, 12)
	_right_click_tile(game, buried)
	assert_bool(game.move_feedback.accepted).is_false()
	assert_vector(game.move_feedback.position).is_equal(territory.tile_to_world_center(buried))
	assert_int(troop.order_revision).is_equal(revision)
	game.move_feedback._process(1.0)
	assert_bool(game.move_feedback.visible).is_false()
	assert_bool(game.move_feedback.is_processing()).is_false()
	for tick in range(180):
		troop._physics_process(1.0 / 60.0)
	assert_vector(troop.position).is_equal(territory.stand_tile_to_world_position(backdrop))
	_clear_node(game)
	_reset_runtime_state()

func test_underground_right_click_preserves_column_and_requires_exploration() -> void:
	var game := _start_host_game()
	var territory: TerritoryManager = game.territory_manager
	var target := Vector2i(14, 13)
	var neighbor := target + Vector2i.LEFT
	territory.apply_test_terrain_layout([], [target, neighbor], [])
	var troop := _spawn_troop(game, "troop_grunt", 1, 12)
	troop.position = territory.stand_tile_to_world_position(neighbor)
	game.select_troops_by_ids([1])
	_right_click_tile(game, target)
	assert_bool(game.move_feedback.visible).is_true()
	assert_bool(game.move_feedback.accepted).is_false()
	assert_int(troop.current_order).is_equal(TacticalOrder.DEFEND)
	territory.reveal_fog_tiles_for_team(GameState.Team.LEFT, [target, neighbor])
	_right_click_tile(game, target)
	assert_bool(game.move_feedback.accepted).is_true()
	assert_vector(troop.command_target_tile).is_equal(target)
	for tick in range(60):
		troop._physics_process(1.0 / 60.0)
	assert_vector(troop.position).is_equal(territory.stand_tile_to_world_position(target))
	_clear_node(game)
	_reset_runtime_state()

func test_camera_drag_does_not_show_move_feedback() -> void:
	var game := _start_host_game()
	_spawn_troop(game, "troop_grunt", 1, 12)
	game.select_troops_by_ids([1])
	var start := Vector2(450, 350)
	game._input(_mouse_button(start, MOUSE_BUTTON_RIGHT, true))
	var motion := InputEventMouseMotion.new()
	motion.position = start + Vector2(50, 0)
	game._input(motion)
	game._input(_mouse_button(motion.position, MOUSE_BUTTON_RIGHT, false))
	assert_bool(game.move_feedback.visible).is_false()
	_clear_node(game)
	_reset_runtime_state()

func test_move_marker_tip_lands_on_the_exact_click_point() -> void:
	var game := _start_host_game()
	var territory: TerritoryManager = game.territory_manager
	_spawn_troop(game, "troop_grunt", 1, 12)
	game.select_troops_by_ids([1])
	# Click off-center inside a surface air tile, not at its center.
	var tile := Vector2i(16, territory.get_surface_tile_y_at_x(16.0 * territory.tile_size) - 1)
	var click := Vector2(tile * territory.tile_size) + Vector2(3.0, 12.5)
	game.issue_troop_order_for_units([1], game.TacticalOrder.MOVE, click)
	assert_bool(game.move_feedback.visible).is_true()
	assert_vector(game.move_feedback.global_position).is_equal(click)
	# Once the landing hop settles, the shield's bottom edge sits at the node.
	game.move_feedback._process(0.2)
	var canvas_scale: Vector2 = game.move_feedback.get_canvas_transform().get_scale()
	var pixel_size := clampf(roundf(canvas_scale.x), 2.0, 3.0)
	var lowest_row: int = game.move_feedback.SHIELD_ROW_WIDTHS.size() - 1 - 8
	var bottom_edge: float = (lowest_row + 1 - game.move_feedback.TIP_LIFT) * pixel_size / canvas_scale.y
	assert_float(bottom_edge).is_equal_approx(0.0, 0.0001)
	_clear_node(game)
	_reset_runtime_state()
