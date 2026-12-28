## Feature: fog-of-war
## What each team has explored, what it sees now, and how that is drawn.
## Speed and in-place mask updates are covered by test_fog_performance.gd.
extends GdUnitTestSuite

const TERRAIN_TEST_HARNESS: GDScript = preload("res://scripts/testing/terrain_test_harness.gd")
const LEFT := GameState.Team.LEFT
const RIGHT := GameState.Team.RIGHT
const CAVERN_CENTER := Vector2i(12, 13)

var _terrain_harness: RefCounted = TERRAIN_TEST_HARNESS.new()

func _make_underground_air(manager: TerritoryManager, tile: Vector2i) -> void:
	manager.tile_map.erase_cell(manager.TERRAIN_LAYER, tile)
	manager.tile_map.erase_cell(manager.RESOURCE_LAYER, tile)
	manager.tile_map.set_cell(manager.UNDERGROUND_LAYER, tile, 0, TerrainTiles.UNDERGROUND)
	manager._tile_health.erase(tile)
	manager._invalidate_miner_navigation()

func test_surface_fog_rounds_steps_without_granting_vision() -> void:
	_terrain_harness.reset_runtime_state()
	GameState.set_world_settings(32, 20, 10010)
	var manager: TerritoryManager = _terrain_harness.create_manager()
	_terrain_harness.mount_manager(manager)
	var heights: Array[int] = []
	heights.resize(manager.grid_width)
	heights.fill(8)
	heights[10] = 7
	heights[11] = 7
	manager.apply_test_terrain_layout(heights, [], [])
	manager.fog.set_fog_local_team(GameState.Team.LEFT)
	var tile := Vector2i(10, 8)
	var center := manager.tile_to_world_center(tile)
	var edge := center - Vector2(6, 0)
	assert_float(manager.fog._get_fog_mask_alpha_at_world(center - Vector2(0, 16))).is_equal(0.0)
	assert_float(manager.fog._get_fog_mask_alpha_at_world(edge)).is_between(0.01, 0.1)
	assert_float(manager.fog._get_fog_mask_alpha_at_world(center)).is_between(0.3, 0.5)
	assert_float(manager.fog._get_fog_mask_alpha_at_world(center + Vector2(0, 32))).is_equal(1.0)
	assert_bool(manager.fog.is_fog_revealed_to_team(tile, GameState.Team.LEFT)).is_false()
	assert_float(manager.fog.get_current_fog_visibility_at_world_position(edge, GameState.Team.LEFT)).is_equal(0.0)

	manager.destroy_tile(tile + Vector2i.UP)
	manager.destroy_tile(tile)
	var layer := manager.UNDERGROUND_LAYER
	assert_int(manager.tile_map.get_cell_alternative_tile(layer, tile + Vector2i.UP)).is_equal(
		TerrainTiles.OPEN_SKY_ALTERNATIVE
	)
	assert_int(manager.tile_map.get_cell_alternative_tile(layer, tile)).is_equal(0)
	assert_array(manager.get_destroyed_terrain_tiles()).contains([tile + Vector2i.UP, tile])
	manager.fog.set_current_fog_vision_sources_for_team(GameState.Team.LEFT, [
		{"center": center, "radius_tiles": 3.0}
	])
	manager.fog._update_fog_vision_transition(1.0)
	assert_float(manager.fog._get_fog_mask_alpha_at_world(edge)).is_equal(0.0)
	manager.fog.set_current_fog_vision_sources_for_team(GameState.Team.LEFT, [])
	manager.fog._update_fog_vision_transition(1.0)
	assert_float(manager.fog._get_fog_mask_alpha_at_world(edge)).is_between(0.01, 0.1)
	_terrain_harness.clear_manager(manager)
	_terrain_harness.reset_runtime_state()

func test_fog_reveal_state_resets_per_team_after_terrain_rebuild() -> void:
	_terrain_harness.reset_runtime_state()
	GameState.set_world_settings(32, 20, 10006)
	var manager: TerritoryManager = _terrain_harness.create_manager()
	_terrain_harness.mount_manager(manager)
	var tile := Vector2i(12, manager._get_surface_height(12) + 2)

	manager.fog.reveal_fog_tiles_for_team(GameState.Team.LEFT, [tile])
	assert_bool(manager.fog.is_fog_revealed_to_team(tile, GameState.Team.LEFT)).is_true()

	manager._build_terrain()

	assert_bool(manager.fog.is_fog_revealed_to_team(tile, GameState.Team.LEFT)).is_false()
	assert_bool(manager.fog.is_fog_revealed_to_team(tile, GameState.Team.RIGHT)).is_false()

	_terrain_harness.clear_manager(manager)
	_terrain_harness.reset_runtime_state()

func test_fog_reveal_is_team_specific() -> void:
	_terrain_harness.reset_runtime_state()
	GameState.set_world_settings(32, 20, 10007)
	var manager: TerritoryManager = _terrain_harness.create_manager()
	_terrain_harness.mount_manager(manager)
	var tile := Vector2i(12, manager._get_surface_height(12) + 2)

	var revealed := manager.fog.reveal_fog_tiles_for_team(GameState.Team.LEFT, [tile])

	assert_array(revealed).is_equal([tile])
	assert_bool(manager.fog.is_fog_revealed_to_team(tile, GameState.Team.LEFT)).is_true()
	assert_bool(manager.fog.is_fog_revealed_to_team(tile, GameState.Team.RIGHT)).is_false()

	_terrain_harness.clear_manager(manager)
	_terrain_harness.reset_runtime_state()

func test_disabling_fog_hides_overlay_and_treats_terrain_as_revealed() -> void:
	_terrain_harness.reset_runtime_state()
	GameState.set_world_settings(32, 20, 10017, false)
	var manager: TerritoryManager = _terrain_harness.create_manager()
	_terrain_harness.mount_manager(manager)
	manager.fog.set_fog_local_team(GameState.Team.LEFT)
	manager.fog.set_fog_of_war_enabled(false)
	var tile := Vector2i(12, manager._get_surface_height(12) + 2)

	assert_bool(manager.fog.is_fog_revealed_to_team(tile, GameState.Team.LEFT)).is_true()
	assert_float(manager.fog.get_fog_alpha_at_world_position(
		manager.tile_to_world_center(tile),
		GameState.Team.LEFT
	)).is_equal_approx(0.0, 0.001)
	assert_float(manager.fog.get_current_fog_visibility_at_world_position(
		manager.tile_to_world_center(tile),
		GameState.Team.LEFT
	)).is_equal_approx(1.0, 0.001)
	assert_float(manager.fog._get_fog_mask_alpha_at_world(manager.tile_to_world_center(tile))).is_equal_approx(
		0.0,
		0.001
	)

	_terrain_harness.clear_manager(manager)
	_terrain_harness.reset_runtime_state()

func test_fog_circle_reveal_includes_radius_three_and_excludes_radius_four() -> void:
	_terrain_harness.reset_runtime_state()
	GameState.set_world_settings(32, 20, 10008)
	var manager: TerritoryManager = _terrain_harness.create_manager()
	_terrain_harness.mount_manager(manager)
	var center := Vector2i(12, manager._get_surface_height(12) + 5)
	for x_offset in range(-4, 5):
		for y_offset in range(-4, 5):
			_make_underground_air(manager, center + Vector2i(x_offset, y_offset))

	manager.fog.reveal_fog_circle_for_team(GameState.Team.LEFT, center)

	assert_bool(manager.fog.is_fog_revealed_to_team(center, GameState.Team.LEFT)).is_true()
	assert_bool(manager.fog.is_fog_revealed_to_team(center + Vector2i(3, 0), GameState.Team.LEFT)).is_true()
	assert_bool(manager.fog.is_fog_revealed_to_team(center + Vector2i(2, 2), GameState.Team.LEFT)).is_true()
	assert_bool(manager.fog.is_fog_revealed_to_team(center + Vector2i(4, 0), GameState.Team.LEFT)).is_false()
	assert_bool(manager.fog.is_fog_revealed_to_team(center + Vector2i(3, 3), GameState.Team.LEFT)).is_false()

	_terrain_harness.clear_manager(manager)
	_terrain_harness.reset_runtime_state()

func test_fog_circle_reveal_does_not_cross_ground_into_disconnected_air() -> void:
	_terrain_harness.reset_runtime_state()
	GameState.set_world_settings(32, 20, 10018)
	var manager: TerritoryManager = _terrain_harness.create_manager()
	# Natural caves could connect the two carved tiles; this test needs solid rock.
	manager.map.cave_density = 0.0
	manager.map.overhang_density = 0.0
	_terrain_harness.mount_manager(manager)
	var center := Vector2i(12, manager._get_surface_height(12) + 5)
	var disconnected_air := center + Vector2i(2, 0)
	_make_underground_air(manager, center)
	_make_underground_air(manager, disconnected_air)

	manager.fog.reveal_fog_circle_for_team(GameState.Team.LEFT, center)

	assert_bool(manager.fog.is_fog_revealed_to_team(center, GameState.Team.LEFT)).is_true()
	assert_bool(manager.fog.is_fog_revealed_to_team(disconnected_air, GameState.Team.LEFT)).is_false()
	assert_float(manager.fog.get_fog_alpha_at_world_position(
		manager.tile_to_world_center(disconnected_air),
		GameState.Team.LEFT
	)).is_equal_approx(1.0, 0.001)

	_terrain_harness.clear_manager(manager)
	_terrain_harness.reset_runtime_state()

func test_fog_circle_reveal_feathers_into_adjacent_ground_walls() -> void:
	_terrain_harness.reset_runtime_state()
	GameState.set_world_settings(32, 20, 10011)
	var manager: TerritoryManager = _terrain_harness.create_manager()
	_terrain_harness.mount_manager(manager)
	var center := Vector2i(12, manager._get_surface_height(12) + 5)
	var ground_in_radius := center + Vector2i(1, 0)
	_make_underground_air(manager, center)
	assert_bool(manager.has_ground_at_tile(ground_in_radius)).is_true()

	manager.fog.reveal_fog_circle_for_team(GameState.Team.LEFT, center)

	assert_bool(manager.fog.is_fog_revealed_to_team(center, GameState.Team.LEFT)).is_true()
	assert_bool(manager.fog.is_fog_revealed_to_team(ground_in_radius, GameState.Team.LEFT)).is_true()
	assert_float(manager.fog.get_fog_alpha_at_world_position(
		manager.tile_to_world_center(ground_in_radius),
		GameState.Team.LEFT
	)).is_between(0.69, 1.0)

	_terrain_harness.clear_manager(manager)
	_terrain_harness.reset_runtime_state()

func test_fog_exploration_raster_tracks_subtile_troop_movement() -> void:
	_terrain_harness.reset_runtime_state()
	GameState.set_world_settings(32, 20, 10019)
	var manager: TerritoryManager = _terrain_harness.create_manager()
	_terrain_harness.mount_manager(manager)
	var center := Vector2i(12, manager._get_surface_height(12) + 5)
	for x_offset in range(-4, 6):
		for y_offset in range(-3, 4):
			_make_underground_air(manager, center + Vector2i(x_offset, y_offset))
	var center_world := manager.tile_to_world_center(center)
	var moved_world := center_world + Vector2(float(manager.tile_size) * 0.8, 0.0)
	var newly_reached_tile := center + Vector2i(4, 0)

	manager.fog.reveal_fog_circle_at_world_for_team(GameState.Team.LEFT, center_world)
	assert_bool(manager.fog.is_fog_revealed_to_team(newly_reached_tile, GameState.Team.LEFT)).is_false()
	manager.fog.reveal_fog_circle_at_world_for_team(GameState.Team.LEFT, moved_world)

	var snapshot := manager.fog.get_revealed_fog_snapshot_for_team(GameState.Team.LEFT)
	var exploration: Dictionary = snapshot[GameState.Team.LEFT]
	assert_bool(manager.fog.is_fog_revealed_to_team(newly_reached_tile, GameState.Team.LEFT)).is_true()
	assert_int(exploration.get("width", 0)).is_equal(manager.grid_width * FogOfWar.FOG_MASK_PIXELS_PER_TILE)
	assert_int((exploration.get("data", PackedByteArray()) as PackedByteArray).size()).is_equal(
		manager.grid_width * manager.grid_height * FogOfWar.FOG_MASK_PIXELS_PER_TILE \
			* FogOfWar.FOG_MASK_PIXELS_PER_TILE
	)

	_terrain_harness.clear_manager(manager)
	_terrain_harness.reset_runtime_state()

func test_fog_snapshot_round_trips_through_world_state_snapshot() -> void:
	_terrain_harness.reset_runtime_state()
	GameState.set_world_settings(32, 20, 10009)
	var manager: TerritoryManager = _terrain_harness.create_manager()
	_terrain_harness.mount_manager(manager)
	var left_tile := Vector2i(12, manager._get_surface_height(12) + 2)
	var right_tile := Vector2i(18, manager._get_surface_height(18) + 3)
	manager.fog.reveal_fog_tiles_for_team(GameState.Team.LEFT, [left_tile])
	manager.fog.reveal_fog_tiles_for_team(GameState.Team.RIGHT, [right_tile])
	var fog_snapshot := manager.fog.get_revealed_fog_snapshot()

	manager._build_terrain()
	assert_bool(manager.fog.is_fog_revealed_to_team(left_tile, GameState.Team.LEFT)).is_false()
	assert_bool(manager.fog.is_fog_revealed_to_team(right_tile, GameState.Team.RIGHT)).is_false()

	manager.apply_changes({"fog": fog_snapshot})

	assert_bool(manager.fog.is_fog_revealed_to_team(left_tile, GameState.Team.LEFT)).is_true()
	assert_bool(manager.fog.is_fog_revealed_to_team(right_tile, GameState.Team.RIGHT)).is_true()

	_terrain_harness.clear_manager(manager)
	_terrain_harness.reset_runtime_state()

func test_fog_snapshot_for_team_excludes_other_team_reveals() -> void:
	_terrain_harness.reset_runtime_state()
	GameState.set_world_settings(32, 20, 10014)
	var manager: TerritoryManager = _terrain_harness.create_manager()
	_terrain_harness.mount_manager(manager)
	var left_tile := Vector2i(12, manager._get_surface_height(12) + 2)
	var right_tile := Vector2i(18, manager._get_surface_height(18) + 3)
	manager.fog.reveal_fog_tiles_for_team(GameState.Team.LEFT, [left_tile])
	manager.fog.reveal_fog_tiles_for_team(GameState.Team.RIGHT, [right_tile])

	var left_snapshot := manager.fog.get_revealed_fog_snapshot_for_team(GameState.Team.LEFT)

	assert_bool(left_snapshot.has(GameState.Team.LEFT)).is_true()
	assert_bool(left_snapshot.has(GameState.Team.RIGHT)).is_false()
	assert_bool(left_snapshot[GameState.Team.LEFT].get("data", PackedByteArray()) is PackedByteArray).is_true()

	_terrain_harness.clear_manager(manager)
	_terrain_harness.reset_runtime_state()

func test_terrain_changes_do_not_explore_fog_for_either_team() -> void:
	_terrain_harness.reset_runtime_state()
	GameState.set_world_settings(24, 20, 10016)
	var manager: TerritoryManager = _terrain_harness.create_manager()
	_terrain_harness.mount_manager(manager)
	var dug_tile := Vector2i(12, manager._get_surface_height(12) + 4)

	manager.destroy_tile(dug_tile)

	assert_bool(manager.fog.is_fog_revealed_to_team(dug_tile, GameState.Team.LEFT)).is_false()
	assert_bool(manager.fog.is_fog_revealed_to_team(dug_tile, GameState.Team.RIGHT)).is_false()
	assert_float(manager.fog.get_fog_alpha_at_world_position(
		manager.tile_to_world_center(dug_tile),
		GameState.Team.RIGHT
	)).is_equal_approx(1.0, 0.001)

	manager.fog.reveal_fog_circle_for_team(GameState.Team.LEFT, dug_tile)

	assert_bool(manager.fog.is_fog_revealed_to_team(dug_tile, GameState.Team.LEFT)).is_true()
	assert_bool(manager.fog.is_fog_revealed_to_team(dug_tile, GameState.Team.RIGHT)).is_false()
	assert_float(manager.fog.get_fog_alpha_at_world_position(
		manager.tile_to_world_center(dug_tile),
		GameState.Team.RIGHT
	)).is_equal_approx(1.0, 0.001)

	_terrain_harness.clear_manager(manager)
	_terrain_harness.reset_runtime_state()

func test_fog_composes_unexplored_explored_and_current_vision_states() -> void:
	_terrain_harness.reset_runtime_state()
	GameState.set_world_settings(24, 20, 10010)
	var manager: TerritoryManager = _terrain_harness.create_manager()
	_terrain_harness.mount_manager(manager)
	var center := Vector2i(12, manager._get_surface_height(12) + 5)
	for x_offset in range(-4, 5):
		for y_offset in range(-4, 5):
			_make_underground_air(manager, center + Vector2i(x_offset, y_offset))
	var center_world := manager.tile_to_world_center(center)
	var source := {
		"center": center_world,
		"radius_tiles": 3.0,
		"wall_feather_tiles": 1.0,
		"edge_feather_tiles": 1.0,
		"stamp_spacing_tiles": 0.25,
	}
	manager.fog.set_fog_local_team(GameState.Team.LEFT)

	assert_float(manager.fog._get_fog_mask_alpha_at_world(center_world)).is_equal_approx(1.0, 0.001)

	manager.fog.reveal_fog_from_source_for_team(GameState.Team.LEFT, source)
	assert_float(manager.fog._get_fog_mask_alpha_at_world(center_world)).is_equal_approx(
		FogOfWar.FOG_EXPLORED_OPACITY,
		0.01
	)

	manager.fog.set_current_fog_vision_sources_for_team(GameState.Team.LEFT, [source])
	manager.fog._update_fog_vision_transition(1.0)
	assert_float(manager.fog._get_fog_mask_alpha_at_world(center_world)).is_less(0.01)

	manager.fog.set_current_fog_vision_sources_for_team(GameState.Team.LEFT, [])
	manager.fog._update_fog_vision_transition(1.0)
	assert_float(manager.fog._get_fog_mask_alpha_at_world(center_world)).is_equal_approx(
		FogOfWar.FOG_EXPLORED_OPACITY,
		0.01
	)

	_terrain_harness.clear_manager(manager)
	_terrain_harness.reset_runtime_state()

func test_current_fog_vision_has_a_smooth_circular_edge() -> void:
	_terrain_harness.reset_runtime_state()
	GameState.set_world_settings(24, 20, 10015)
	var manager: TerritoryManager = _terrain_harness.create_manager()
	_terrain_harness.mount_manager(manager)
	var center := Vector2i(12, manager._get_surface_height(12) + 6)
	for x_offset in range(-6, 7):
		for y_offset in range(-6, 7):
			_make_underground_air(manager, center + Vector2i(x_offset, y_offset))
	var center_world := manager.tile_to_world_center(center)
	var source := {
		"center": center_world,
		"radius_tiles": 3.0,
		"wall_feather_tiles": 1.0,
		"edge_feather_tiles": 1.0,
	}
	manager.fog.set_fog_local_team(GameState.Team.LEFT)
	manager.fog.set_current_fog_vision_sources_for_team(GameState.Team.LEFT, [source])

	var inside := manager.fog.get_current_fog_visibility_at_world_position(
		center_world + Vector2(manager.tile_size * 2.4, 0.0),
		GameState.Team.LEFT
	)
	var edge_axis := manager.fog.get_current_fog_visibility_at_world_position(
		center_world + Vector2(manager.tile_size * 3.0, 0.0),
		GameState.Team.LEFT
	)
	var diagonal_offset := manager.tile_size * 3.0 / sqrt(2.0)
	var edge_diagonal := manager.fog.get_current_fog_visibility_at_world_position(
		center_world + Vector2(diagonal_offset, diagonal_offset),
		GameState.Team.LEFT
	)
	var outside := manager.fog.get_current_fog_visibility_at_world_position(
		center_world + Vector2(manager.tile_size * 3.6, 0.0),
		GameState.Team.LEFT
	)

	assert_float(inside).is_greater(edge_axis)
	assert_float(edge_axis).is_greater(outside)
	assert_float(edge_axis).is_between(0.25, 0.75)
	assert_float(edge_diagonal).is_equal_approx(edge_axis, 0.15)

	_terrain_harness.clear_manager(manager)
	_terrain_harness.reset_runtime_state()

func test_current_fog_vision_feathers_one_block_into_cavern_walls() -> void:
	_terrain_harness.reset_runtime_state()
	GameState.set_world_settings(24, 20, 10012)
	var manager: TerritoryManager = _terrain_harness.create_manager()
	_terrain_harness.mount_manager(manager)
	var center := Vector2i(12, manager._get_surface_height(12) + 5)
	_make_underground_air(manager, center)
	var center_world := manager.tile_to_world_center(center)
	manager.fog.set_fog_local_team(GameState.Team.LEFT)
	manager.fog.set_current_fog_vision_sources_for_team(GameState.Team.LEFT, [{
		"center": center_world,
		"radius_tiles": 3.0,
		"wall_feather_tiles": 1.0,
		"edge_feather_tiles": 1.0,
	}])

	var air_edge_x := center_world.x + manager.tile_size * 0.5
	var near_wall := manager.fog.get_current_fog_visibility_at_world_position(
		Vector2(air_edge_x + 1.0, center_world.y),
		GameState.Team.LEFT
	)
	var deep_wall := manager.fog.get_current_fog_visibility_at_world_position(
		Vector2(air_edge_x + manager.tile_size - 1.0, center_world.y),
		GameState.Team.LEFT
	)

	assert_float(near_wall).is_greater(0.7)
	assert_float(deep_wall).is_less(0.2)
	assert_float(near_wall).is_greater(deep_wall)

	_terrain_harness.clear_manager(manager)
	_terrain_harness.reset_runtime_state()

func test_circle_fog_delta_matches_authoritative_feathered_pixels() -> void:
	_terrain_harness.reset_runtime_state()
	GameState.set_world_settings(32, 24, 424242)
	var manager: TerritoryManager = _terrain_harness.create_manager()
	_terrain_harness.mount_manager(manager)
	var center := Vector2i(14, 15)
	for x in range(-4, 5):
		for y in range(-4, 5):
			_make_underground_air(manager, center + Vector2i(x, y))
	var source := manager.fog._normalize_fog_source({"center": manager.tile_to_world_center(center), "radius_tiles": 3.0, "edge_feather_tiles": 1.0, "wall_feather_tiles": 1.0}, true)
	var tiles := manager.fog.reveal_fog_from_source_for_team(0, source)
	var expected: Dictionary = manager.fog.get_revealed_fog_snapshot_for_team(0)[0]
	manager.fog._fog_exploration_images_by_team[0] = manager.fog._create_fog_strength_image()
	manager.fog.apply_revealed_fog_delta_for_team(0, tiles, [source])
	var actual: Dictionary = manager.fog.get_revealed_fog_snapshot_for_team(0)[0]
	assert_that(actual["data"]).is_equal(expected["data"])
	_terrain_harness.clear_manager(manager)
	_terrain_harness.reset_runtime_state()

## Flat ground with one closed 9x5 cavern, seen by the left player.
func _create_cavern() -> TerritoryManager:
	_terrain_harness.reset_runtime_state()
	GameState.set_world_settings(24, 20, 10010)
	var manager: TerritoryManager = _terrain_harness.create_manager()
	_terrain_harness.mount_manager(manager)
	var heights: Array[int] = []
	heights.resize(manager.grid_width)
	heights.fill(8)
	var carved: Array[Vector2i] = []
	for x in range(-4, 5):
		for y in range(-2, 3):
			carved.append(CAVERN_CENTER + Vector2i(x, y))
	manager.apply_test_terrain_layout(heights, carved, [])
	manager.fog.set_fog_local_team(LEFT)
	return manager

func _clear(manager: TerritoryManager) -> void:
	_terrain_harness.clear_manager(manager)
	_terrain_harness.reset_runtime_state()

func _cavern_source(manager: TerritoryManager) -> Dictionary:
	return {"center": manager.tile_to_world_center(CAVERN_CENTER), "radius_tiles": 3.0}

func test_vision_appears_twice_as_fast_as_it_recedes() -> void:
	var manager := _create_cavern()
	var center := manager.tile_to_world_center(CAVERN_CENTER)

	manager.fog.set_current_fog_vision_sources_for_team(LEFT, [_cavern_source(manager)])
	manager.fog._update_fog_vision_transition(0.1)
	assert_float(manager.fog._get_fog_mask_alpha_at_world(center)).is_equal_approx(0.5, 0.02)
	manager.fog._update_fog_vision_transition(0.1)
	assert_float(manager.fog._get_fog_mask_alpha_at_world(center)).is_equal_approx(0.0, 0.02)

	manager.fog.set_current_fog_vision_sources_for_team(LEFT, [])
	manager.fog._update_fog_vision_transition(0.1)
	assert_float(manager.fog._get_fog_mask_alpha_at_world(center)).is_equal_approx(0.25, 0.02)
	manager.fog._update_fog_vision_transition(0.3)
	assert_float(manager.fog._get_fog_mask_alpha_at_world(center)).is_equal_approx(1.0, 0.02)
	_clear(manager)

## What a player can see is a gameplay fact, so it never waits for the fade.
func test_visibility_changes_at_once_while_the_picture_fades() -> void:
	var manager := _create_cavern()
	var center := manager.tile_to_world_center(CAVERN_CENTER)
	manager.fog.set_current_fog_vision_sources_for_team(LEFT, [_cavern_source(manager)])
	assert_float(manager.fog.get_current_fog_visibility_at_world_position(center, LEFT)).is_equal(1.0)
	assert_float(manager.fog._get_fog_mask_alpha_at_world(center)).is_equal(1.0)
	_clear(manager)

func test_looking_again_from_one_place_is_reported_once_until_terrain_changes() -> void:
	var manager := _create_cavern()
	var reports: Array = []
	manager.fog.fog_revealed_for_team.connect(
		func(team: int, tiles: Array, circles: Array) -> void: reports.append([team, tiles, circles])
	)
	var source := _cavern_source(manager)

	assert_array(manager.fog.reveal_fog_from_source_for_team(LEFT, source)).contains([CAVERN_CENTER])
	assert_array(manager.fog.reveal_fog_from_source_for_team(LEFT, source)).is_empty()
	assert_int(reports.size()).is_equal(1)
	assert_int(reports[0][0]).is_equal(LEFT)
	assert_array(reports[0][1]).contains([CAVERN_CENTER])
	assert_float(reports[0][2][0]["radius_tiles"]).is_equal(3.0)

	var dug := CAVERN_CENTER + Vector2i(0, 3)
	manager.destroy_tile(dug)
	assert_array(manager.fog.reveal_fog_from_source_for_team(LEFT, source)).contains([dug])
	assert_int(reports.size()).is_equal(2)
	_clear(manager)

## The host sends what it revealed. A client that announced it again would echo.
func test_applying_the_hosts_fog_is_never_reported_again() -> void:
	var manager := _create_cavern()
	var reports: Array = []
	manager.fog.fog_revealed_for_team.connect(
		func(team: int, _tiles: Array, _circles: Array) -> void: reports.append(team)
	)
	manager.fog.apply_revealed_fog_delta_for_team(LEFT, [CAVERN_CENTER], [_cavern_source(manager)])
	manager.fog.apply_revealed_fog_tiles_for_team(RIGHT, [CAVERN_CENTER])
	manager.apply_changes({"fog": manager.fog.get_revealed_fog_snapshot()})

	assert_bool(manager.fog.is_fog_revealed_to_team(CAVERN_CENTER, LEFT)).is_true()
	assert_bool(manager.fog.is_fog_revealed_to_team(CAVERN_CENTER, RIGHT)).is_true()
	assert_array(reports).is_empty()
	_clear(manager)

func test_a_snapshot_from_another_map_size_is_ignored() -> void:
	var manager := _create_cavern()
	manager.fog.reveal_fog_from_source_for_team(LEFT, _cavern_source(manager))
	var before: Dictionary = manager.fog.get_revealed_fog_snapshot_for_team(LEFT)[LEFT]
	var data := PackedByteArray()
	data.resize(16)
	for snapshot: Dictionary in [
		{"width": 4, "height": 4, "data": data},
		{"width": before["width"], "height": before["height"], "data": data},
		{"width": 0, "height": 0, "data": PackedByteArray()},
	]:
		manager.apply_changes({"fog": {LEFT: snapshot}})
		var after: Dictionary = manager.fog.get_revealed_fog_snapshot_for_team(LEFT)[LEFT]
		assert_bool(after["data"] == before["data"]).is_true()
	_clear(manager)

func test_switching_the_local_team_shows_only_what_that_team_knows() -> void:
	var manager := _create_cavern()
	var center := manager.tile_to_world_center(CAVERN_CENTER)
	manager.fog.reveal_fog_from_source_for_team(LEFT, _cavern_source(manager))
	manager.fog.set_current_fog_vision_sources_for_team(LEFT, [_cavern_source(manager)])
	manager.fog._update_fog_vision_transition(1.0)
	assert_float(manager.fog._get_fog_mask_alpha_at_world(center)).is_equal(0.0)

	manager.fog.set_fog_local_team(RIGHT)
	manager.fog._update_fog_vision_transition(1.0)
	assert_float(manager.fog._get_fog_mask_alpha_at_world(center)).is_equal(1.0)

	manager.fog.set_fog_local_team(LEFT)
	assert_float(manager.fog._get_fog_mask_alpha_at_world(center)).is_equal_approx(0.7, 0.01)
	manager.fog._update_fog_vision_transition(1.0)
	assert_float(manager.fog._get_fog_mask_alpha_at_world(center)).is_equal(0.0)
	_clear(manager)

## The host answers for both players, whichever team its own screen shows.
func test_vision_is_kept_apart_for_each_team() -> void:
	var manager := _create_cavern()
	var center := manager.tile_to_world_center(CAVERN_CENTER)
	manager.fog.set_current_fog_vision_sources_for_team(RIGHT, [_cavern_source(manager)])
	assert_float(manager.fog.get_current_fog_visibility_at_world_position(center, RIGHT)).is_equal(1.0)
	assert_float(manager.fog.get_current_fog_visibility_at_world_position(center, LEFT)).is_equal(0.0)
	_clear(manager)

func test_only_underground_is_ever_fogged() -> void:
	var manager := _create_cavern()
	var sky := manager.tile_to_world_center(Vector2i(12, 7))
	var underground := manager.tile_to_world_center(CAVERN_CENTER)
	assert_float(manager.fog.get_current_fog_visibility_at_world_position(sky, LEFT)).is_equal(1.0)
	assert_float(manager.fog.get_fog_visibility_from_sources(sky, [])).is_equal(1.0)
	assert_float(manager.fog.get_fog_alpha_at_world_position(sky, LEFT)).is_equal(0.0)
	assert_float(manager.fog.get_fog_visibility_from_sources(underground, [])).is_equal(0.0)
	assert_float(manager.fog.get_fog_alpha_at_world_position(underground, LEFT)).is_equal(1.0)
	_clear(manager)

func test_caves_are_hidden_from_digging_until_explored_or_fog_is_off() -> void:
	var manager := _create_cavern()
	assert_bool(manager.fog.is_hidden_cave_air_tile_for_team(CAVERN_CENTER, LEFT)).is_true()
	assert_bool(manager.fog.is_hidden_cave_air_tile_for_team(Vector2i(12, 7), LEFT)).is_false()
	assert_bool(manager.fog.is_hidden_cave_air_tile_for_team(Vector2i(12, 17), LEFT)).is_false()
	manager.fog.reveal_fog_from_source_for_team(LEFT, _cavern_source(manager))
	assert_bool(manager.fog.is_hidden_cave_air_tile_for_team(CAVERN_CENTER, LEFT)).is_false()
	assert_bool(manager.fog.is_hidden_cave_air_tile_for_team(CAVERN_CENTER, RIGHT)).is_true()
	manager.fog.set_fog_of_war_enabled(false)
	assert_bool(manager.fog.is_hidden_cave_air_tile_for_team(CAVERN_CENTER, RIGHT)).is_false()
	_clear(manager)

## Same as digging: the hole must open up for a troop that never moved.
func test_used_up_ore_leaves_a_hole_that_can_be_seen() -> void:
	var manager := _create_cavern()
	var ore := CAVERN_CENTER + Vector2i(0, 3)
	var hole := manager.tile_to_world_center(ore)
	manager.place_test_ore(ore)
	var source := _cavern_source(manager)
	source["center"] += Vector2(0, manager.tile_size)
	manager.fog.reveal_fog_from_source_for_team(LEFT, source)
	manager.fog.set_current_fog_vision_sources_for_team(LEFT, [source])
	manager.fog._update_fog_vision_transition(1.0)

	assert_bool(manager.apply_ore_damage(ore, manager.ORE_HEALTH_DEFAULT)).is_true()

	assert_array(manager.fog.reveal_fog_from_source_for_team(LEFT, source)).contains([ore])
	manager.fog._update_fog_vision_transition(1.0)
	assert_bool(manager.fog.is_hidden_cave_air_tile_for_team(ore, LEFT)).is_false()
	assert_float(manager.fog.get_current_fog_visibility_at_world_position(hole, LEFT)).is_greater(0.9)
	assert_float(manager.fog._get_fog_mask_alpha_at_world(hole)).is_less(0.1)
	_clear(manager)
