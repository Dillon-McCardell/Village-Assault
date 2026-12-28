## Feature: territory-manager
## Direct tests for terrain generation, spawn bounds, and anchors.
extends GdUnitTestSuite

const TERRAIN_TEST_HARNESS: GDScript = preload("res://scripts/testing/terrain_test_harness.gd")

var _terrain_harness: RefCounted = TERRAIN_TEST_HARNESS.new()

func _clear_and_fill_ground(manager: TerritoryManager, tiles: Array[Vector2i]) -> void:
	manager.tile_map.clear()
	manager._gold_tiles.clear()
	manager._tile_health.clear()
	for tile in tiles:
		manager.tile_map.set_cell(manager.TERRAIN_LAYER, tile, 0, TerrainTiles.DIRT)
		manager._tile_health[tile] = manager.TILE_HEALTH_DEFAULT
	manager._invalidate_miner_navigation()

func _make_underground_air(manager: TerritoryManager, tile: Vector2i) -> void:
	manager.tile_map.erase_cell(manager.TERRAIN_LAYER, tile)
	manager.tile_map.erase_cell(manager.RESOURCE_LAYER, tile)
	manager.tile_map.set_cell(manager.UNDERGROUND_LAYER, tile, 0, TerrainTiles.UNDERGROUND)
	manager._tile_health.erase(tile)
	manager._invalidate_miner_navigation()

func test_spawn_positions_always_land_inside_team_territory() -> void:
	_terrain_harness.reset_runtime_state()
	GameState.set_world_settings(64, 20, 12345)
	var manager: TerritoryManager = _terrain_harness.create_manager()
	_terrain_harness.mount_manager(manager)

	for _i in range(20):
		var left_spawn: Vector2 = manager.get_next_spawn_position_for_team(GameState.Team.LEFT)
		var right_spawn: Vector2 = manager.get_next_spawn_position_for_team(GameState.Team.RIGHT)
		assert_bool(manager.is_world_pos_in_team_territory(left_spawn, GameState.Team.LEFT)).is_true()
		assert_bool(manager.is_world_pos_in_team_territory(right_spawn, GameState.Team.RIGHT)).is_true()
		assert_bool(manager.is_world_pos_in_team_territory(left_spawn, GameState.Team.RIGHT)).is_false()
		assert_bool(manager.is_world_pos_in_team_territory(right_spawn, GameState.Team.LEFT)).is_false()

	_terrain_harness.clear_manager(manager)
	_terrain_harness.reset_runtime_state()

func test_spawn_positions_cycle_within_team_bounds() -> void:
	_terrain_harness.reset_runtime_state()
	GameState.set_world_settings(40, 20, 222)
	var manager: TerritoryManager = _terrain_harness.create_manager()
	_terrain_harness.mount_manager(manager)
	var left_bounds: Rect2i = manager._get_team_bounds(GameState.Team.LEFT)
	var right_bounds: Rect2i = manager._get_team_bounds(GameState.Team.RIGHT)
	var left_tiles: Array[int] = []
	var right_tiles: Array[int] = []

	for _i in range(left_bounds.size.x * 2):
		left_tiles.append(manager.world_to_tile(
			manager.get_next_spawn_position_for_team(GameState.Team.LEFT)
		).x)
	for _i in range(right_bounds.size.x * 2):
		right_tiles.append(manager.world_to_tile(
			manager.get_next_spawn_position_for_team(GameState.Team.RIGHT)
		).x)

	for tile_x in left_tiles:
		assert_bool(left_bounds.has_point(Vector2i(tile_x, 0))).is_true()
	for tile_x in right_tiles:
		assert_bool(right_bounds.has_point(Vector2i(tile_x, 0))).is_true()
	for i in range(left_bounds.size.x):
		assert_int(left_tiles[i]).is_equal(left_tiles[i + left_bounds.size.x])
	for i in range(right_bounds.size.x):
		assert_int(right_tiles[i]).is_equal(right_tiles[i + right_bounds.size.x])

	_terrain_harness.clear_manager(manager)
	_terrain_harness.reset_runtime_state()

func test_territory_checks_reject_out_of_bounds_and_cross_team_points() -> void:
	_terrain_harness.reset_runtime_state()
	GameState.set_world_settings(48, 20, 333)
	var manager: TerritoryManager = _terrain_harness.create_manager()
	_terrain_harness.mount_manager(manager)
	var left_spawn: Vector2 = manager.get_next_spawn_position_for_team(GameState.Team.LEFT)
	var right_spawn: Vector2 = manager.get_next_spawn_position_for_team(GameState.Team.RIGHT)

	assert_bool(manager.is_world_pos_in_team_territory(Vector2(-8, 0), GameState.Team.LEFT)).is_false()
	assert_bool(manager.is_world_pos_in_team_territory(Vector2(99999, 99999), GameState.Team.RIGHT)).is_false()
	assert_bool(manager.is_world_pos_in_team_territory(left_spawn, GameState.Team.RIGHT)).is_false()
	assert_bool(manager.is_world_pos_in_team_territory(right_spawn, GameState.Team.LEFT)).is_false()

	_terrain_harness.clear_manager(manager)
	_terrain_harness.reset_runtime_state()

func test_base_anchors_stay_in_their_territories_after_world_size_changes() -> void:
	_terrain_harness.reset_runtime_state()
	GameState.set_world_settings(64, 20, 6666)
	var manager: TerritoryManager = _terrain_harness.create_manager()
	_terrain_harness.mount_manager(manager)

	GameState.set_world_settings(96, 30, 7777)
	await get_tree().process_frame

	var left_anchor: Vector2 = manager.get_base_anchor_world(GameState.Team.LEFT)
	var right_anchor: Vector2 = manager.get_base_anchor_world(GameState.Team.RIGHT)
	assert_bool(manager.is_world_pos_in_team_territory(left_anchor, GameState.Team.LEFT)).is_true()
	assert_bool(manager.is_world_pos_in_team_territory(right_anchor, GameState.Team.RIGHT)).is_true()

	_terrain_harness.clear_manager(manager)
	_terrain_harness.reset_runtime_state()

func test_base_troop_stand_tiles_are_valid_for_all_troop_sizes() -> void:
	_terrain_harness.reset_runtime_state()
	GameState.set_world_settings(64, 20, 7788)
	var manager: TerritoryManager = _terrain_harness.create_manager()
	_terrain_harness.mount_manager(manager)

	for team in [GameState.Team.LEFT, GameState.Team.RIGHT]:
		for size in [Vector2i(1, 1), Vector2i(1, 2), Vector2i(2, 2)]:
			var stand_tile := manager.get_base_troop_stand_tile(team, size.x, size.y)
			assert_vector(stand_tile).is_not_equal(Vector2i(-1, -1))
			assert_bool(manager.is_troop_standable_tile(stand_tile, size.x, size.y)).is_true()
			var stand_world := manager.troop_stand_tile_to_world_position(stand_tile, size.x)
			assert_bool(manager.is_world_pos_in_team_territory(stand_world, team)).is_true()

	_terrain_harness.clear_manager(manager)
	_terrain_harness.reset_runtime_state()

func test_world_pixel_rect_matches_world_settings_and_tile_size() -> void:
	_terrain_harness.reset_runtime_state()
	GameState.set_world_settings(72, 24, 8888)
	var manager: TerritoryManager = _terrain_harness.create_manager()
	manager.tile_size = 20
	_terrain_harness.mount_manager(manager)
	var world_rect: Rect2 = manager.get_world_pixel_rect()

	assert_float(world_rect.size.x).is_equal(72.0 * 20.0)
	assert_float(world_rect.size.y).is_equal(24.0 * 20.0)

	_terrain_harness.clear_manager(manager)
	_terrain_harness.reset_runtime_state()

func test_invalid_mining_selection_tiles_require_air_connectivity() -> void:
	_terrain_harness.reset_runtime_state()
	GameState.set_world_settings(64, 20, 9996)
	var manager: TerritoryManager = _terrain_harness.create_manager()
	_terrain_harness.mount_manager(manager)
	var valid_tile := Vector2i(12, manager._get_surface_height(12))
	var invalid_tile := Vector2i(12, manager._get_surface_height(12) + 2)

	var invalid_tiles := manager.get_invalid_mining_selection_tiles({
		valid_tile: true,
		invalid_tile: true,
	})

	assert_bool(invalid_tiles.has(valid_tile)).is_false()
	assert_bool(invalid_tiles.has(invalid_tile)).is_true()

	_terrain_harness.clear_manager(manager)
	_terrain_harness.reset_runtime_state()

func test_hidden_cave_air_is_dig_selectable_until_explored() -> void:
	_terrain_harness.reset_runtime_state()
	GameState.set_world_settings(64, 20, 9996)
	var manager: TerritoryManager = _terrain_harness.create_manager()
	_terrain_harness.mount_manager(manager)
	var cave_tile := Vector2i(12, manager._get_surface_height(12) + 3)
	var surface_air := Vector2i(12, manager._get_surface_height(12) - 1)
	assert_bool(manager.is_mineable_terrain_tile(cave_tile)).is_true()
	manager.destroy_tile(cave_tile)

	assert_bool(manager.fog.is_hidden_cave_air_tile_for_team(cave_tile, GameState.Team.LEFT)).is_true()
	assert_bool(manager.is_dig_selectable_tile(cave_tile, GameState.Team.LEFT)).is_true()
	assert_bool(manager.is_dig_selectable_tile(surface_air, GameState.Team.LEFT)).is_false()
	assert_bool(manager.is_dig_selectable_tile(cave_tile, GameState.Team.NONE)).is_false()

	manager.fog.reveal_fog_tiles_for_team(GameState.Team.LEFT, [cave_tile])

	assert_bool(manager.fog.is_hidden_cave_air_tile_for_team(cave_tile, GameState.Team.LEFT)).is_false()
	assert_bool(manager.is_dig_selectable_tile(cave_tile, GameState.Team.LEFT)).is_false()
	assert_bool(manager.is_dig_selectable_tile(cave_tile, GameState.Team.RIGHT)).is_true()

	manager.fog.set_fog_of_war_enabled(false)
	assert_bool(manager.is_dig_selectable_tile(cave_tile, GameState.Team.RIGHT)).is_false()

	_terrain_harness.clear_manager(manager)
	_terrain_harness.reset_runtime_state()

func test_mining_selection_validity_treats_hidden_cave_air_like_terrain() -> void:
	_terrain_harness.reset_runtime_state()
	GameState.set_world_settings(64, 20, 9996)
	var manager: TerritoryManager = _terrain_harness.create_manager()
	_terrain_harness.mount_manager(manager)
	var team := GameState.Team.LEFT
	var surface_y := manager._get_surface_height(12)
	var cave_tile := Vector2i(12, surface_y + 3)
	var sealed_neighbor := Vector2i(12, surface_y + 2)
	var control_neighbor := Vector2i(14, manager._get_surface_height(14) + 2)
	manager.destroy_tile(cave_tile)

	# A sealed solid tile next to unselected hidden cave air must look exactly
	# like one with no cave nearby, or the validity overlay leaks the cave.
	var leak_check := manager.get_invalid_mining_selection_tiles({sealed_neighbor: true}, team)
	var control_check := manager.get_invalid_mining_selection_tiles({control_neighbor: true}, team)
	assert_bool(leak_check.has(sealed_neighbor)).is_true()
	assert_bool(control_check.has(control_neighbor)).is_true()

	# Selected hidden cave air chains validity like unexplored solid terrain.
	var chain: Dictionary = {
		Vector2i(12, surface_y): true,
		Vector2i(12, surface_y + 1): true,
		sealed_neighbor: true,
		cave_tile: true,
	}
	assert_bool(manager.get_invalid_mining_selection_tiles(chain, team).is_empty()).is_true()

	# Once explored, the tile behaves like ordinary air: no longer selectable,
	# but it seeds air connectivity for its neighbors.
	manager.fog.reveal_fog_tiles_for_team(team, [cave_tile])
	var explored_check := manager.get_invalid_mining_selection_tiles(chain, team)
	assert_bool(explored_check.has(cave_tile)).is_true()
	assert_bool(manager.get_invalid_mining_selection_tiles({sealed_neighbor: true}, team).is_empty()).is_true()

	_terrain_harness.clear_manager(manager)
	_terrain_harness.reset_runtime_state()

func test_bedrock_floor_is_lit_like_the_tile_above_it() -> void:
	_terrain_harness.reset_runtime_state()
	GameState.set_world_settings(48, 16, 12345)
	var manager: TerritoryManager = _terrain_harness.create_manager()
	_terrain_harness.mount_manager(manager)
	manager.fog.set_fog_local_team(GameState.Team.LEFT)
	var x := 12
	var surface_y := manager._get_surface_height(x)
	for y in range(surface_y, manager.grid_height - 1):
		manager.destroy_tile(Vector2i(x, y))
	var floor_air := Vector2i(x, manager.grid_height - 2)
	var bedrock := Vector2i(x, manager.grid_height - 1)
	var side_wall := floor_air + Vector2i.LEFT

	manager.fog.reveal_fog_from_source_for_team(GameState.Team.LEFT, {
		"center": manager.tile_to_world_center(floor_air),
		"radius_tiles": 3.0,
	})

	# The exposed bottom mirrors the visibility of the tile standing on it
	# instead of fading to black inside its own row.
	var floor_alpha := manager.fog._get_fog_mask_alpha_at_world(manager.tile_to_world_center(floor_air))
	var bedrock_alpha := manager.fog._get_fog_mask_alpha_at_world(manager.tile_to_world_center(bedrock))
	var bedrock_bottom_alpha := manager.fog._get_fog_mask_alpha_at_world(
		manager.tile_to_world_center(bedrock) + Vector2(0.0, manager.tile_size * 0.49)
	)
	var side_alpha := manager.fog._get_fog_mask_alpha_at_world(manager.tile_to_world_center(side_wall))
	assert_float(bedrock_alpha).is_equal_approx(floor_alpha, 0.02)
	assert_float(bedrock_bottom_alpha).is_equal_approx(floor_alpha, 0.02)
	assert_bool(bedrock_alpha < side_alpha).is_true()
	# Unexplored bedrock stays dark.
	var far_bedrock := Vector2i(x + 10, manager.grid_height - 1)
	assert_float(manager.fog._get_fog_mask_alpha_at_world(
		manager.tile_to_world_center(far_bedrock)
	)).is_equal_approx(1.0, 0.02)

	_terrain_harness.clear_manager(manager)
	_terrain_harness.reset_runtime_state()

func test_dug_surface_tile_opens_to_sky_only_when_the_tile_above_shows_sky() -> void:
	_terrain_harness.reset_runtime_state()
	GameState.set_world_settings(32, 16, 4242)
	var manager: TerritoryManager = _terrain_harness.create_manager()
	_terrain_harness.mount_manager(manager)
	var heights: Array[int] = []
	heights.resize(32)
	heights.fill(8)
	var no_tiles: Array[Vector2i] = []
	manager.apply_test_terrain_layout(heights, no_tiles, no_tiles)
	var open_tile := Vector2i(14, 8)
	var covered_tile := Vector2i(17, 8)
	# An overhang background connector sits directly above the covered tile.
	manager.tile_map.set_cell(manager.UNDERGROUND_LAYER, covered_tile + Vector2i.UP, 0, TerrainTiles.DIRT_DARK)

	manager.destroy_tile(open_tile)
	manager.destroy_tile(covered_tile)

	assert_int(manager.tile_map.get_cell_alternative_tile(manager.UNDERGROUND_LAYER, open_tile)) \
		.is_equal(TerrainTiles.OPEN_SKY_ALTERNATIVE)
	assert_int(manager.tile_map.get_cell_alternative_tile(manager.UNDERGROUND_LAYER, covered_tile)) \
		.is_equal(0)
	assert_bool(manager.is_underground_tile(covered_tile)).is_true()

	_terrain_harness.clear_manager(manager)
	_terrain_harness.reset_runtime_state()

func test_destroyed_tiles_become_underground_air() -> void:
	_terrain_harness.reset_runtime_state()
	GameState.set_world_settings(64, 20, 9997)
	var manager: TerritoryManager = _terrain_harness.create_manager()
	_terrain_harness.mount_manager(manager)
	var tile := Vector2i(12, manager._get_surface_height(12))

	assert_int(manager.get_tile_health(tile)).is_equal(manager.TILE_HEALTH_DEFAULT)
	assert_bool(manager.apply_tile_damage(tile, 1)).is_false()
	assert_int(manager.get_tile_health(tile)).is_equal(1)
	assert_bool(manager.apply_tile_damage(tile, 1)).is_true()
	assert_bool(manager.has_ground_at_tile(tile)).is_false()
	assert_bool(manager.is_underground_tile(tile)).is_true()
	assert_bool(manager.is_walkable_air_tile(tile)).is_true()

	_terrain_harness.clear_manager(manager)
	_terrain_harness.reset_runtime_state()

func test_stand_surface_world_y_at_x_snaps_to_nearest_supported_floor() -> void:
	_terrain_harness.reset_runtime_state()
	GameState.set_world_settings(12, 12, 9999)
	var manager: TerritoryManager = _terrain_harness.create_manager()
	_terrain_harness.mount_manager(manager)
	_clear_and_fill_ground(manager, [
		Vector2i(3, 5),
		Vector2i(4, 4),
	])

	var low_floor_y: float = manager.stand_tile_to_world_position(Vector2i(3, 4)).y
	var high_floor_y: float = manager.stand_tile_to_world_position(Vector2i(4, 3)).y

	assert_float(manager.get_stand_surface_world_y_at_x(3.5 * manager.tile_size, high_floor_y)).is_equal_approx(
		low_floor_y,
		0.001
	)
	assert_float(manager.get_stand_surface_world_y_at_x(4.5 * manager.tile_size, low_floor_y)).is_equal_approx(
		high_floor_y,
		0.001
	)

	_terrain_harness.clear_manager(manager)
	_terrain_harness.reset_runtime_state()

func test_troop_standability_respects_unit_height_and_width() -> void:
	_terrain_harness.reset_runtime_state()
	GameState.set_world_settings(12, 12, 10000)
	var manager: TerritoryManager = _terrain_harness.create_manager()
	_terrain_harness.mount_manager(manager)
	_clear_and_fill_ground(manager, [
		Vector2i(3, 5),
		Vector2i(4, 5),
		Vector2i(5, 5),
		Vector2i(4, 4),
		Vector2i(5, 4),
	])

	assert_bool(manager.is_troop_standable_tile(Vector2i(3, 4), 1, 1)).is_true()
	assert_bool(manager.is_troop_standable_tile(Vector2i(3, 4), 1, 2)).is_true()
	assert_bool(manager.is_troop_standable_tile(Vector2i(4, 4), 1, 1)).is_false()
	assert_bool(manager.is_troop_standable_tile(Vector2i(3, 4), 2, 2)).is_false()
	assert_bool(manager.is_troop_standable_tile(Vector2i(4, 4), 2, 2)).is_false()

	_terrain_harness.clear_manager(manager)
	_terrain_harness.reset_runtime_state()

func test_wide_troop_can_stand_with_partial_support() -> void:
	_terrain_harness.reset_runtime_state()
	GameState.set_world_settings(12, 12, 10004)
	var manager: TerritoryManager = _terrain_harness.create_manager()
	_terrain_harness.mount_manager(manager)
	_clear_and_fill_ground(manager, [
		Vector2i(4, 5),
	])

	assert_bool(manager.is_troop_standable_tile(Vector2i(3, 4), 2, 2)).is_true()
	assert_bool(manager.is_troop_standable_tile(Vector2i(4, 4), 2, 2)).is_true()
	assert_bool(manager.is_troop_standable_tile(Vector2i(5, 4), 2, 2)).is_false()

	_terrain_harness.clear_manager(manager)
	_terrain_harness.reset_runtime_state()

func test_troop_walk_target_allows_one_tile_climb_for_supported_sizes() -> void:
	_terrain_harness.reset_runtime_state()
	GameState.set_world_settings(12, 12, 10001)
	var manager: TerritoryManager = _terrain_harness.create_manager()
	_terrain_harness.mount_manager(manager)
	_clear_and_fill_ground(manager, [
		Vector2i(6, 9),
		Vector2i(7, 8),
		Vector2i(8, 8),
	])

	assert_vector(manager.get_troop_walk_target(Vector2i(6, 8), 1, 1, 1)).is_equal(Vector2i(7, 7))
	assert_vector(manager.get_troop_walk_target(Vector2i(6, 8), 1, 1, 2)).is_equal(Vector2i(7, 7))
	assert_vector(manager.get_troop_walk_target(Vector2i(6, 8), 1, 2, 2)).is_equal(Vector2i(7, 7))

	_terrain_harness.clear_manager(manager)
	_terrain_harness.reset_runtime_state()

func test_troop_walk_target_allows_two_tile_climb_for_tall_units_only() -> void:
	_terrain_harness.reset_runtime_state()
	GameState.set_world_settings(12, 12, 10005)
	var manager: TerritoryManager = _terrain_harness.create_manager()
	_terrain_harness.mount_manager(manager)
	_clear_and_fill_ground(manager, [
		Vector2i(6, 9),
		Vector2i(7, 7),
		Vector2i(8, 7),
	])

	assert_vector(manager.get_troop_walk_target(Vector2i(6, 8), 1, 1, 1)).is_equal(Vector2i(-1, -1))
	assert_vector(manager.get_troop_walk_target(Vector2i(6, 8), 1, 1, 2)).is_equal(Vector2i(7, 6))
	assert_vector(manager.get_troop_walk_target(Vector2i(6, 8), 1, 2, 2)).is_equal(Vector2i(7, 6))

	_terrain_harness.clear_manager(manager)
	_terrain_harness.reset_runtime_state()

func test_troop_walk_target_allows_size_based_forward_drops() -> void:
	_terrain_harness.reset_runtime_state()
	GameState.set_world_settings(12, 14, 10002)
	var manager: TerritoryManager = _terrain_harness.create_manager()
	_terrain_harness.mount_manager(manager)

	_clear_and_fill_ground(manager, [
		Vector2i(6, 9),
		Vector2i(7, 10),
	])

	assert_vector(manager.get_troop_walk_target(Vector2i(6, 8), 1, 1, 1)).is_equal(Vector2i(7, 9))

	_clear_and_fill_ground(manager, [
		Vector2i(6, 9),
		Vector2i(7, 11),
		Vector2i(8, 11),
	])

	assert_vector(manager.get_troop_walk_target(Vector2i(6, 8), 1, 1, 2)).is_equal(Vector2i(7, 10))
	assert_vector(manager.get_troop_walk_target(Vector2i(6, 8), 1, 2, 2)).is_equal(Vector2i(7, 10))

	_terrain_harness.clear_manager(manager)
	_terrain_harness.reset_runtime_state()

func test_troop_path_returns_nearest_reachable_fallback_in_one_search() -> void:
	_terrain_harness.reset_runtime_state()
	GameState.set_world_settings(16, 12, 10020)
	var manager: TerritoryManager = _terrain_harness.create_manager()
	_terrain_harness.mount_manager(manager)
	var support_tiles: Array[Vector2i] = []
	for tile_x in range(2, 9):
		support_tiles.append(Vector2i(tile_x, 8))
	_clear_and_fill_ground(manager, support_tiles)

	var path := manager.find_troop_path_to_nearest_reachable(
		Vector2i(2, 7),
		Vector2i(10, 7),
		1,
		1
	)

	assert_int(path.size()).is_equal(7)
	assert_vector(path[0]).is_equal(Vector2i(2, 7))
	assert_vector(path[path.size() - 1]).is_equal(Vector2i(8, 7))

	_terrain_harness.clear_manager(manager)
	_terrain_harness.reset_runtime_state()

func test_miner_attack_tiles_allow_diagonal_stair_step_when_shared_corner_is_air() -> void:
	_terrain_harness.reset_runtime_state()
	GameState.set_world_settings(12, 12, 10000)
	var manager: TerritoryManager = _terrain_harness.create_manager()
	_terrain_harness.mount_manager(manager)
	_clear_and_fill_ground(manager, [
		Vector2i(3, 5),
		Vector2i(4, 4),
	])

	var target_tile := Vector2i(4, 4)
	var attack_tiles: Array[Vector2i] = manager.get_miner_attack_tiles(target_tile)

	assert_bool(attack_tiles.has(Vector2i(3, 4))).is_true()
	assert_bool(attack_tiles.has(Vector2i(5, 3))).is_true()

	_terrain_harness.clear_manager(manager)
	_terrain_harness.reset_runtime_state()

func test_miner_attack_tiles_reject_diagonal_when_corner_is_fully_blocked() -> void:
	_terrain_harness.reset_runtime_state()
	GameState.set_world_settings(12, 12, 10001)
	var manager: TerritoryManager = _terrain_harness.create_manager()
	_terrain_harness.mount_manager(manager)
	_clear_and_fill_ground(manager, [
		Vector2i(3, 5),
		Vector2i(4, 4),
		Vector2i(3, 4),
		Vector2i(4, 3),
	])

	var target_tile := Vector2i(4, 4)
	var attack_tiles: Array[Vector2i] = manager.get_miner_attack_tiles(target_tile)

	assert_bool(attack_tiles.has(Vector2i(3, 3))).is_false()

	_terrain_harness.clear_manager(manager)
	_terrain_harness.reset_runtime_state()

func test_ore_health_defaults_to_100_and_depletion_clears_ore() -> void:
	_terrain_harness.reset_runtime_state()
	GameState.set_world_settings(32, 20, 10002)
	var manager: TerritoryManager = _terrain_harness.create_manager()
	_terrain_harness.mount_manager(manager)
	var ore_tile := Vector2i(-1, -1)
	for raw_tile in manager.get_gold_tiles().keys():
		ore_tile = raw_tile
		break

	assert_bool(manager.is_ore_tile(ore_tile)).is_true()
	assert_int(manager.get_ore_health(ore_tile)).is_equal(manager.ORE_HEALTH_DEFAULT)
	assert_bool(manager.apply_ore_damage(ore_tile, 99)).is_false()
	assert_int(manager.get_ore_health(ore_tile)).is_equal(1)
	assert_bool(manager.apply_ore_damage(ore_tile, 1)).is_true()
	assert_bool(manager.is_ore_tile(ore_tile)).is_false()
	assert_bool(manager.is_underground_tile(ore_tile)).is_true()
	assert_bool(manager.is_walkable_air_tile(ore_tile)).is_true()

	_terrain_harness.clear_manager(manager)
	_terrain_harness.reset_runtime_state()

func test_reveal_ore_from_exposed_tile_marks_team_visibility_only() -> void:
	_terrain_harness.reset_runtime_state()
	GameState.set_world_settings(32, 20, 10003)
	var manager: TerritoryManager = _terrain_harness.create_manager()
	_terrain_harness.mount_manager(manager)
	var ore_tile := Vector2i(-1, -1)
	for raw_tile in manager.get_gold_tiles().keys():
		ore_tile = raw_tile
		break
	var exposed_tile := ore_tile + Vector2i.LEFT
	manager.tile_map.erase_cell(manager.TERRAIN_LAYER, exposed_tile)
	manager.tile_map.set_cell(manager.UNDERGROUND_LAYER, exposed_tile, 0, TerrainTiles.UNDERGROUND)

	var revealed := manager.reveal_ore_from_exposed_tile(exposed_tile, GameState.Team.LEFT)

	assert_array(revealed).is_equal([ore_tile])
	assert_bool(manager.is_ore_revealed_to_team(ore_tile, GameState.Team.LEFT)).is_true()
	assert_bool(manager.is_ore_revealed_to_team(ore_tile, GameState.Team.RIGHT)).is_false()

	_terrain_harness.clear_manager(manager)
	_terrain_harness.reset_runtime_state()

func test_world_state_snapshot_reapplies_destroyed_tiles_depleted_ore_and_revealed_ore() -> void:
	_terrain_harness.reset_runtime_state()
	GameState.set_world_settings(32, 20, 10005)
	var manager: TerritoryManager = _terrain_harness.create_manager()
	_terrain_harness.mount_manager(manager)
	var terrain_tile := Vector2i(10, manager._get_surface_height(10))
	assert_bool(manager.apply_tile_damage(terrain_tile, manager.TILE_HEALTH_DEFAULT)).is_true()

	var ore_tile := Vector2i(-1, -1)
	for raw_tile in manager.get_gold_tiles().keys():
		ore_tile = raw_tile
		break
	assert_bool(manager.is_ore_tile(ore_tile)).is_true()
	var exposed_tile := ore_tile + Vector2i.LEFT
	manager.tile_map.erase_cell(manager.TERRAIN_LAYER, exposed_tile)
	manager.tile_map.set_cell(manager.UNDERGROUND_LAYER, exposed_tile, 0, TerrainTiles.UNDERGROUND)
	manager.reveal_ore_from_exposed_tile(exposed_tile, GameState.Team.LEFT)
	assert_bool(manager.apply_ore_damage(ore_tile, manager.ORE_HEALTH_DEFAULT)).is_true()

	var destroyed_tiles := manager.get_destroyed_terrain_tiles()
	var depleted_ore_tiles := manager.get_depleted_ore_tiles()
	var revealed_snapshot := manager.get_revealed_ore_snapshot()

	manager._build_terrain()
	assert_bool(manager.has_ground_at_tile(terrain_tile)).is_true()
	assert_bool(manager.is_ore_revealed_to_team(ore_tile, GameState.Team.LEFT)).is_false()
	assert_bool(manager.is_ore_tile(ore_tile)).is_true()

	manager.apply_changes({"dug": destroyed_tiles, "used_up_ore": depleted_ore_tiles, "revealed_ore": revealed_snapshot})

	assert_bool(manager.has_ground_at_tile(terrain_tile)).is_false()
	assert_bool(manager.is_ore_tile(ore_tile)).is_false()
	assert_bool(manager.is_ore_revealed_to_team(ore_tile, GameState.Team.LEFT)).is_false()

	_terrain_harness.clear_manager(manager)
	_terrain_harness.reset_runtime_state()

func test_world_snapshot_preserves_depleted_ore_classification() -> void:
	_terrain_harness.reset_runtime_state()
	GameState.set_world_settings(64, 32, 424242)
	var manager: TerritoryManager = _terrain_harness.create_manager()
	_terrain_harness.mount_manager(manager)
	var ore: Vector2i = manager.get_gold_tiles().keys()[0]
	manager.apply_changes({"dug": [ore], "used_up_ore": [ore]})
	assert_bool(manager.is_ore_tile(ore)).is_false()
	assert_array(manager.get_depleted_ore_tiles()).contains([ore])
	manager.apply_changes({"dug": [ore], "used_up_ore": [ore]})
	assert_array(manager.get_depleted_ore_tiles()).contains([ore])
	_terrain_harness.clear_manager(manager)
	_terrain_harness.reset_runtime_state()

func test_nearest_miner_work_uses_distance_then_stable_target_coordinates() -> void:
	_terrain_harness.reset_runtime_state()
	GameState.set_world_settings(32, 20, 424242)
	var manager: TerritoryManager = _terrain_harness.create_manager()
	_terrain_harness.mount_manager(manager)
	var heights: Array[int] = []
	heights.resize(32)
	heights.fill(8)
	manager.apply_test_terrain_layout(heights, [], [])
	var targets: Array[Vector2i] = [Vector2i(14, 8), Vector2i(6, 8)]
	var chosen := manager.find_nearest_miner_work(Vector2i(10, 7), targets)
	assert_vector(chosen["tile"]).is_equal(Vector2i(6, 8))
	var path: Array[Vector2i] = chosen["path"]
	assert_vector(path[0]).is_equal(Vector2i(10, 7))
	assert_vector(path[-1]).is_equal(Vector2i(7, 7))
	var costs := manager.get_miner_work_costs(Vector2i(10, 7), targets)
	assert_int(int(costs[Vector2i(6, 8)])).is_equal(path.size())
	assert_int(int(costs[Vector2i(14, 8)])).is_equal(path.size())
	_terrain_harness.clear_manager(manager)
	_terrain_harness.reset_runtime_state()

func test_hall_foundations_protect_only_the_support_and_cannot_bridge_a_dig() -> void:
	_terrain_harness.reset_runtime_state()
	GameState.set_world_settings(64, 20, 33)
	var manager: TerritoryManager = _terrain_harness.create_manager()
	_terrain_harness.mount_manager(manager)
	for team in [GameState.Team.LEFT, GameState.Team.RIGHT]:
		var pad := manager.get_hall_foundation(team)
		assert_vector(pad.size).is_equal(Vector2i(3, 1))
		for x in range(pad.position.x, pad.end.x):
			var tile := Vector2i(x, pad.position.y)
			assert_bool(manager.is_world_pos_in_team_territory(manager.tile_to_world_center(tile), team)).is_true()
			assert_bool(manager.is_mineable_terrain_tile(tile)).is_false()
			assert_bool(manager.apply_tile_damage(tile, 999)).is_false()
			manager.destroy_tile(tile)
			assert_bool(manager.has_ground_at_tile(tile)).is_true()
			assert_int(manager.get_tile_health(tile)).is_equal(manager.TILE_HEALTH_DEFAULT)
		var center := pad.get_center()
		var below := center + Vector2i.DOWN
		assert_bool(manager.is_mineable_terrain_tile(below)).is_true()
		var invalid := manager.get_invalid_mining_selection_tiles({center: true, below: true})
		assert_bool(invalid.has(center) and invalid.has(below)).is_true()
		assert_bool(manager.apply_tile_damage(pad.end + Vector2i.UP, 999)).is_true()
	_terrain_harness.clear_manager(manager)
	_terrain_harness.reset_runtime_state()

func test_miner_landing_checks_only_crossed_floors_in_the_current_column() -> void:
	_terrain_harness.reset_runtime_state()
	GameState.set_world_settings(12, 12, 9998)
	var manager: TerritoryManager = _terrain_harness.create_manager()
	_terrain_harness.mount_manager(manager)
	_clear_and_fill_ground(manager, [Vector2i(2, 5), Vector2i(3, 7), Vector2i(3, 10)])
	var start := manager.stand_tile_to_world_position(Vector2i(3, 4))
	var distance := 2.0 * manager.tile_size
	assert_vector(manager.get_miner_landing_tile(start, distance - 1.0)).is_equal(Vector2i(-1, -1))
	assert_vector(manager.get_miner_landing_tile(start, distance)).is_equal(Vector2i(3, 6))
	assert_vector(manager.get_miner_landing_tile(start, 200.0)).is_equal(Vector2i(3, 6))

	_terrain_harness.clear_manager(manager)
	_terrain_harness.reset_runtime_state()

func test_move_click_resolves_exposed_floor_without_snapping_sideways() -> void:
	_terrain_harness.reset_runtime_state()
	GameState.set_world_settings(12, 12, 9998)
	var manager: TerritoryManager = _terrain_harness.create_manager()
	_terrain_harness.mount_manager(manager)
	_clear_and_fill_ground(manager, [Vector2i(4, 8), Vector2i(4, 9), Vector2i(5, 9)])
	assert_vector(manager.get_move_target_tile(Vector2i(4, 8))).is_equal(Vector2i(4, 7))
	assert_vector(manager.get_move_target_tile(Vector2i(4, 9))).is_equal(Vector2i(-1, -1))
	assert_vector(manager.get_move_target_tile(Vector2i(5, 8))).is_equal(Vector2i(5, 8))
	assert_vector(manager.get_move_target_tile(Vector2i(-1, 8))).is_equal(Vector2i(-1, -1))
	_terrain_harness.clear_manager(manager)
	_terrain_harness.reset_runtime_state()

func test_bedrock_is_continuous_and_resists_damage_and_layout_edits() -> void:
	_terrain_harness.reset_runtime_state()
	GameState.set_world_settings(64, 24, 44)
	var manager: TerritoryManager = _terrain_harness.create_manager()
	_terrain_harness.mount_manager(manager)
	var floor_y := manager.grid_height - 1
	var carve_attempt: Array[Vector2i] = [Vector2i(0, floor_y)]
	var fill_attempt: Array[Vector2i] = [Vector2i(1, floor_y)]
	manager.apply_test_terrain_layout([], carve_attempt, fill_attempt)
	for x in range(manager.grid_width):
		var tile := Vector2i(x, floor_y)
		assert_bool(manager.has_ground_at_tile(tile)).is_true()
		assert_bool(manager.is_mineable_terrain_tile(tile)).is_false()
		assert_bool(manager.is_ore_tile(tile)).is_false()
		assert_int(manager.tile_map.get_cell_alternative_tile(manager.TERRAIN_LAYER, tile)).is_equal(TerrainTiles.BEDROCK_ALTERNATIVE)
		assert_bool(manager.apply_tile_damage(tile, 999)).is_false()
		manager.destroy_tile(tile)
		assert_bool(manager.has_ground_at_tile(tile)).is_true()

	_terrain_harness.clear_manager(manager)
	_terrain_harness.reset_runtime_state()
