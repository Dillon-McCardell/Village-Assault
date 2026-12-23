## Feature: territory-manager
## Direct tests for terrain generation, spawn bounds, and anchors.
extends GdUnitTestSuite

const TERRAIN_TEST_HARNESS: GDScript = preload("res://scripts/testing/terrain_test_harness.gd")

var _terrain_harness: RefCounted = TERRAIN_TEST_HARNESS.new()

func _count_connected_tile_regions(tiles: Dictionary) -> int:
	var remaining: Dictionary = tiles.duplicate()
	var region_count: int = 0
	var directions: Array[Vector2i] = [
		Vector2i.LEFT,
		Vector2i.RIGHT,
		Vector2i.UP,
		Vector2i.DOWN,
	]
	while not remaining.is_empty():
		var start: Vector2i = remaining.keys()[0]
		var frontier: Array[Vector2i] = [start]
		var frontier_index: int = 0
		remaining.erase(start)
		region_count += 1
		while frontier_index < frontier.size():
			var current: Vector2i = frontier[frontier_index]
			frontier_index += 1
			for direction in directions:
				var neighbor: Vector2i = current + direction
				if not remaining.has(neighbor):
					continue
				remaining.erase(neighbor)
				frontier.append(neighbor)
	return region_count

func _clear_and_fill_ground(manager: TerritoryManager, tiles: Array[Vector2i]) -> void:
	manager.tile_map.clear()
	manager._gold_tiles.clear()
	manager._tile_health.clear()
	for tile in tiles:
		manager.tile_map.set_cell(manager.TERRAIN_LAYER, tile, 0, manager.TILE_DIRT)
		manager._tile_health[tile] = manager.TILE_HEALTH_DEFAULT

func _make_underground_air(manager: TerritoryManager, tile: Vector2i) -> void:
	manager.tile_map.erase_cell(manager.TERRAIN_LAYER, tile)
	manager.tile_map.erase_cell(manager.RESOURCE_LAYER, tile)
	manager.tile_map.set_cell(manager.UNDERGROUND_LAYER, tile, 0, manager.TILE_UNDERGROUND)
	manager._tile_health.erase(tile)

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

func test_fixed_map_seed_produces_deterministic_heightmap() -> void:
	_terrain_harness.reset_runtime_state()
	GameState.set_world_settings(64, 20, 4444)
	var manager_a: TerritoryManager = _terrain_harness.create_manager()
	manager_a.gold_target_ratio = 0.08
	_terrain_harness.mount_manager(manager_a)
	var heights_a: Array[int] = manager_a._heightmap.duplicate()
	var gold_a: Array[String] = _terrain_harness.encode_gold_tiles(manager_a.get_gold_tiles())
	_terrain_harness.clear_manager(manager_a)

	var manager_b: TerritoryManager = _terrain_harness.create_manager()
	manager_b.gold_target_ratio = 0.08
	_terrain_harness.mount_manager(manager_b)
	var heights_b: Array[int] = manager_b._heightmap.duplicate()
	var gold_b: Array[String] = _terrain_harness.encode_gold_tiles(manager_b.get_gold_tiles())

	assert_array(heights_b).is_equal(heights_a)
	assert_array(gold_b).is_equal(gold_a)

	_terrain_harness.clear_manager(manager_b)
	_terrain_harness.reset_runtime_state()

func test_flat_base_pads_are_preserved_after_terrain_generation() -> void:
	_terrain_harness.reset_runtime_state()
	GameState.set_world_settings(64, 20, 5555)
	var manager: TerritoryManager = _terrain_harness.create_manager()
	_terrain_harness.mount_manager(manager)
	var flat_width: int = manager._get_flat_width()
	var base_height := int(clamp(
		manager.base_surface_height,
		manager.min_surface_height,
		manager.max_surface_height
	))

	for i in range(flat_width):
		assert_int(manager._heightmap[i]).is_equal(base_height)
		assert_int(manager._heightmap[manager.grid_width - 1 - i]).is_equal(base_height)

	_terrain_harness.clear_manager(manager)
	_terrain_harness.reset_runtime_state()

func test_surface_uses_multiple_elevations_without_exceeding_step_limit() -> void:
	_terrain_harness.reset_runtime_state()
	GameState.set_world_settings(96, 40, 735019)
	var manager: TerritoryManager = _terrain_harness.create_manager()
	manager.cave_density = 0.0
	manager.overhang_density = 0.0
	_terrain_harness.mount_manager(manager)
	var elevations: Dictionary = {}
	var flat_width: int = manager._get_flat_width()

	for x in range(flat_width, manager.grid_width - flat_width):
		elevations[manager._heightmap[x]] = true
		if x > flat_width:
			assert_int(abs(manager._heightmap[x] - manager._heightmap[x - 1])).is_less_equal(
				manager.max_step
			)

	assert_int(elevations.size()).is_greater_equal(3)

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

func test_gold_tiles_stay_below_surface_and_respect_window_density_limits() -> void:
	_terrain_harness.reset_runtime_state()
	GameState.set_world_settings(64, 20, 9991)
	var manager: TerritoryManager = _terrain_harness.create_manager()
	manager.gold_target_ratio = 0.1
	_terrain_harness.mount_manager(manager)

	assert_int(manager.get_gold_tiles().size()).is_greater(0)
	_terrain_harness.assert_gold_tiles_respect_rules(self, manager)

	_terrain_harness.clear_manager(manager)
	_terrain_harness.reset_runtime_state()

func test_gold_tiles_render_on_resource_layer_without_replacing_surface_grass() -> void:
	_terrain_harness.reset_runtime_state()
	GameState.set_world_settings(64, 20, 9992)
	var manager: TerritoryManager = _terrain_harness.create_manager()
	manager.gold_target_ratio = 0.1
	_terrain_harness.mount_manager(manager)

	assert_int(manager.get_gold_tiles().size()).is_greater(0)
	for x in range(manager.grid_width):
		var surface_tile := Vector2i(x, manager._get_surface_height(x))
		assert_bool(
			manager._is_material_atlas_coords(
				manager.tile_map.get_cell_atlas_coords(manager.TERRAIN_LAYER, surface_tile),
				manager.TILE_GRASS
			)
		).is_true()
		assert_int(
			manager.tile_map.get_cell_source_id(manager.RESOURCE_LAYER, surface_tile)
		).is_equal(-1)
	for raw_tile in manager.get_gold_tiles().keys():
		var gold_tile: Vector2i = raw_tile
		assert_bool(
			manager._is_material_atlas_coords(
				manager.tile_map.get_cell_atlas_coords(manager.RESOURCE_LAYER, gold_tile),
				manager.TILE_GOLD
			)
		).is_true()
		assert_bool(
			manager._is_dirt_atlas_coords(
				manager.tile_map.get_cell_atlas_coords(manager.TERRAIN_LAYER, gold_tile)
			)
		).is_true()

	_terrain_harness.clear_manager(manager)
	_terrain_harness.reset_runtime_state()

func test_terrain_generation_uses_visual_dirt_variants_below_surface() -> void:
	_terrain_harness.reset_runtime_state()
	GameState.set_world_settings(64, 24, 99921)
	var manager: TerritoryManager = _terrain_harness.create_manager()
	manager.cave_density = 0.0
	manager.overhang_density = 0.0
	_terrain_harness.mount_manager(manager)
	var dirt_materials: Dictionary = {}

	for x in range(manager.grid_width):
		var surface_y: int = manager._get_surface_height(x)
		for y in range(surface_y + 1, manager.grid_height):
			var atlas_coords := manager.tile_map.get_cell_atlas_coords(
				manager.TERRAIN_LAYER,
				Vector2i(x, y)
			)
			if manager._is_dirt_atlas_coords(atlas_coords):
				dirt_materials[atlas_coords.y] = true

	assert_int(dirt_materials.size()).is_greater(3)

	_terrain_harness.clear_manager(manager)
	_terrain_harness.reset_runtime_state()

func test_terrain_tileset_loads_editable_png_with_four_variants_per_material() -> void:
	_terrain_harness.reset_runtime_state()
	GameState.set_world_settings(64, 24, 999211)
	var manager: TerritoryManager = _terrain_harness.create_manager()
	_terrain_harness.mount_manager(manager)
	var source := manager.tile_map.tile_set.get_source(0) as TileSetAtlasSource

	assert_object(source).is_not_null()
	assert_str(source.texture.resource_path).is_equal("res://assets/terrain/terrain_tiles.png")
	assert_int(source.get_tiles_count()).is_equal(
		manager.TERRAIN_MATERIAL_COUNT * manager.TERRAIN_TILE_VARIANT_COUNT
	)
	var atlas_image: Image = source.texture.get_image()
	var transparent_gold_pixels: int = 0
	var visible_gold_pixels: int = 0
	for x in range(atlas_image.get_width()):
		for y in range(manager.TILE_GOLD.y * manager.TERRAIN_TEXTURE_TILE_SIZE, atlas_image.get_height()):
			if atlas_image.get_pixel(x, y).a < 0.01:
				transparent_gold_pixels += 1
			else:
				visible_gold_pixels += 1
	assert_int(transparent_gold_pixels).is_greater(0)
	assert_int(visible_gold_pixels).is_greater(0)

	_terrain_harness.clear_manager(manager)
	_terrain_harness.reset_runtime_state()

func test_visual_tile_variants_do_not_repeat_in_diagonal_bands() -> void:
	_terrain_harness.reset_runtime_state()
	GameState.set_world_settings(128, 60, 735019)
	var manager: TerritoryManager = _terrain_harness.create_manager()
	_terrain_harness.mount_manager(manager)
	var diagonal_matches: int = 0
	var comparisons: int = 0
	var variants: Dictionary = {}

	for y in range(1, manager.grid_height):
		for x in range(manager.grid_width - 1):
			var current_variant := manager._get_tile_variant(
				manager.TILE_STONE_DIRT,
				Vector2i(x, y),
				7
			).x
			var diagonal_variant := manager._get_tile_variant(
				manager.TILE_STONE_DIRT,
				Vector2i(x + 1, y - 1),
				7
			).x
			variants[current_variant] = true
			comparisons += 1
			if current_variant == diagonal_variant:
				diagonal_matches += 1

	assert_int(variants.size()).is_equal(manager.TERRAIN_TILE_VARIANT_COUNT)
	assert_float(float(diagonal_matches) / float(comparisons)).is_less(0.55)

	_terrain_harness.clear_manager(manager)
	_terrain_harness.reset_runtime_state()

func test_sedimentary_materials_form_broad_regions_instead_of_tile_noise() -> void:
	_terrain_harness.reset_runtime_state()
	GameState.set_world_settings(96, 40, 999212)
	var manager: TerritoryManager = _terrain_harness.create_manager()
	manager.cave_density = 0.0
	manager.overhang_density = 0.0
	_terrain_harness.mount_manager(manager)
	var comparisons: int = 0
	var material_transitions: int = 0

	for x in range(1, manager.grid_width):
		for y in range(max(manager._get_surface_height(x), manager._get_surface_height(x - 1)) + 3, manager.grid_height):
			var current := manager.tile_map.get_cell_atlas_coords(manager.TERRAIN_LAYER, Vector2i(x, y))
			var left := manager.tile_map.get_cell_atlas_coords(manager.TERRAIN_LAYER, Vector2i(x - 1, y))
			if current == Vector2i(-1, -1) or left == Vector2i(-1, -1):
				continue
			comparisons += 1
			if current.y != left.y:
				material_transitions += 1

	assert_int(comparisons).is_greater(0)
	assert_float(float(material_transitions) / float(comparisons)).is_less(0.2)

	_terrain_harness.clear_manager(manager)
	_terrain_harness.reset_runtime_state()

func test_natural_caves_are_background_air_without_collision_ground() -> void:
	_terrain_harness.reset_runtime_state()
	GameState.set_world_settings(64, 24, 99922)
	var manager: TerritoryManager = _terrain_harness.create_manager()
	manager.cave_density = 1.0
	manager.overhang_density = 0.0
	_terrain_harness.mount_manager(manager)

	assert_int(manager._natural_air_tiles.size()).is_greater(0)
	var min_cave_x: int = manager.grid_width
	var max_cave_x: int = -1
	for raw_tile in manager._natural_air_tiles.keys():
		var tile: Vector2i = raw_tile
		min_cave_x = min(min_cave_x, tile.x)
		max_cave_x = max(max_cave_x, tile.x)
		assert_bool(manager.has_ground_at_tile(tile)).is_false()
		assert_bool(manager.is_underground_tile(tile)).is_true()
		assert_bool(manager.is_walkable_air_tile(tile)).is_true()
	assert_int(manager._natural_air_tiles.size()).is_greater(30)
	assert_int(max_cave_x - min_cave_x).is_greater(8)

	_terrain_harness.clear_manager(manager)
	_terrain_harness.reset_runtime_state()

func test_tall_maps_distribute_caves_across_multiple_regions() -> void:
	_terrain_harness.reset_runtime_state()
	GameState.set_world_settings(128, 60, 735019)
	var manager: TerritoryManager = _terrain_harness.create_manager()
	manager.cave_density = 0.6
	manager.overhang_density = 0.0
	_terrain_harness.mount_manager(manager)

	assert_int(_count_connected_tile_regions(manager._natural_air_tiles)).is_greater_equal(3)
	assert_int(manager._natural_air_tiles.size()).is_greater(120)

	_terrain_harness.clear_manager(manager)
	_terrain_harness.reset_runtime_state()

func test_overhangs_create_solid_islands_and_noncollision_background_connectors() -> void:
	_terrain_harness.reset_runtime_state()
	GameState.set_world_settings(64, 24, 99923)
	var manager: TerritoryManager = _terrain_harness.create_manager()
	manager.cave_density = 0.0
	manager.overhang_density = 1.0
	_terrain_harness.mount_manager(manager)
	var background_connector_count: int = 0

	assert_int(manager._overhang_tiles.size()).is_greater(0)
	for raw_tile in manager._overhang_tiles.keys():
		var tile: Vector2i = raw_tile
		assert_bool(manager.has_ground_at_tile(tile)).is_true()
		assert_bool(tile.y < manager._get_surface_height(tile.x)).is_true()
	for raw_tile in manager._overhang_background_tiles.keys():
		var tile: Vector2i = raw_tile
		if tile.y >= manager._get_surface_height(tile.x):
			continue
		if manager.has_ground_at_tile(tile):
			continue
		background_connector_count += 1
		assert_bool(manager.move_target_requires_exploration(tile)).is_false()
		assert_vector(manager.get_move_target_tile(tile)).is_equal(tile)
		assert_bool(manager.is_underground_tile(tile)).is_true()
		assert_bool(manager.is_walkable_air_tile(tile)).is_true()
		assert_bool(manager._is_material_atlas_coords(
			manager.tile_map.get_cell_atlas_coords(manager.UNDERGROUND_LAYER, tile),
			manager.TILE_DIRT_DARK
		)).is_true()

	assert_int(background_connector_count).is_greater(0)

	_terrain_harness.clear_manager(manager)
	_terrain_harness.reset_runtime_state()

func _troop_reaches_enemy_base(manager: TerritoryManager, size: Vector2i) -> bool:
	var start := manager.get_base_troop_stand_tile(GameState.Team.LEFT, size.x, size.y)
	var goal := manager.get_base_troop_stand_tile(GameState.Team.RIGHT, size.x, size.y)
	var path := manager.find_troop_path_to_nearest_reachable(start, goal, size.x, size.y)
	return not path.is_empty() and path[path.size() - 1] == goal

func test_every_troop_footprint_can_walk_between_bases_on_generated_maps() -> void:
	_terrain_harness.reset_runtime_state()
	GameState.set_world_settings(64, 20, 1, false)
	var manager: TerritoryManager = _terrain_harness.create_manager()
	_terrain_harness.mount_manager(manager)
	var overhang_maps: int = 0

	for dims in [Vector2i(64, 20), Vector2i(96, 32)]:
		for map_seed in range(1, 101):
			manager.overhang_density = 0.55
			GameState.set_world_settings(dims.x, dims.y, map_seed, false)
			if not manager._overhang_tiles.is_empty():
				overhang_maps += 1
			for raw_tile in manager._overhang_tiles.keys():
				var tile: Vector2i = raw_tile
				assert_int(tile.y).override_failure_message(
					"seed %d %s: overhang tile %s is below the clearance floor" % [map_seed, dims, tile]
				).is_less_equal(manager.get_overhang_clearance_floor_y(tile.x))
			# The surface step limit follows the climb rules, so no seed may
			# strand any footprint, with or without overhangs.
			for size in TerritoryManager.TROOP_FOOTPRINTS:
				assert_bool(_troop_reaches_enemy_base(manager, size)).override_failure_message(
					"seed %d %s: a %s troop cannot reach the enemy base" % [map_seed, dims, size]
				).is_true()

	assert_int(overhang_maps).is_greater(150)
	_terrain_harness.clear_manager(manager)
	_terrain_harness.reset_runtime_state()

func test_overhang_clearance_floor_covers_climbs_and_drops_beside_a_column() -> void:
	_terrain_harness.reset_runtime_state()
	GameState.set_world_settings(40, 20, 1, false)
	var manager: TerritoryManager = _terrain_harness.create_manager()
	_terrain_harness.mount_manager(manager)
	var heights: Array[int] = []
	heights.resize(40)
	heights.fill(12)
	heights[22] = 10
	manager.apply_test_terrain_layout(heights, [], [])
	var tallest: int = 0
	var widest: int = 0
	for footprint in TerritoryManager.TROOP_FOOTPRINTS:
		tallest = maxi(tallest, footprint.y)
		widest = maxi(widest, footprint.x)

	assert_int(manager.get_overhang_clearance_floor_y(10)).is_equal(12 - tallest - 1)
	# A raised column lowers the floor everywhere a body could stand on it or
	# step off it: width tiles on either side.
	assert_int(manager.get_overhang_clearance_floor_y(22 - widest)).is_equal(10 - tallest - 1)
	assert_int(manager.get_overhang_clearance_floor_y(22 + widest)).is_equal(10 - tallest - 1)
	assert_int(manager.get_overhang_clearance_floor_y(22 + widest + 1)).is_equal(12 - tallest - 1)

	_terrain_harness.clear_manager(manager)
	_terrain_harness.reset_runtime_state()

func test_overhangs_are_deterministic_and_backed_by_a_rock_wall() -> void:
	_terrain_harness.reset_runtime_state()
	GameState.set_world_settings(96, 32, 1, false)
	var manager: TerritoryManager = _terrain_harness.create_manager()
	_terrain_harness.mount_manager(manager)

	for map_seed in range(1, 41):
		GameState.set_world_settings(96, 32, map_seed, false)
		var solid: Dictionary = manager._overhang_tiles.duplicate()
		var background: Dictionary = manager._overhang_background_tiles.duplicate()
		GameState.set_world_settings(64, 20, 9999, false)
		GameState.set_world_settings(96, 32, map_seed, false)
		assert_dict(manager._overhang_tiles).is_equal(solid)
		assert_dict(manager._overhang_background_tiles).is_equal(background)
		for raw_tile in background.keys():
			var tile: Vector2i = raw_tile
			assert_bool(manager.has_ground_at_tile(tile)).is_false()
		# No sky shows between a cap and the ground: the back wall fills it.
		for raw_tile in solid.keys():
			var tile: Vector2i = raw_tile
			# Solid caps never borrow the back-wall material.
			assert_bool(manager._is_material_atlas_coords(
				manager.tile_map.get_cell_atlas_coords(manager.TERRAIN_LAYER, tile),
				manager.TILE_DIRT_DARK
			)).is_false()
			if solid.has(tile + Vector2i.DOWN):
				continue
			for y in range(tile.y + 1, manager._get_surface_height(tile.x)):
				assert_bool(background.has(Vector2i(tile.x, y))).override_failure_message(
					"seed %d: sky gap at %s under the overhang" % [map_seed, Vector2i(tile.x, y)]
				).is_true()

	_terrain_harness.clear_manager(manager)
	_terrain_harness.reset_runtime_state()

func test_gold_tiles_regenerate_validly_after_world_settings_change() -> void:
	_terrain_harness.reset_runtime_state()
	GameState.set_world_settings(64, 20, 9993)
	var manager: TerritoryManager = _terrain_harness.create_manager()
	manager.gold_target_ratio = 0.08
	_terrain_harness.mount_manager(manager)
	var original_gold: Array[String] = _terrain_harness.encode_gold_tiles(manager.get_gold_tiles())

	GameState.set_world_settings(96, 30, 9994)
	await get_tree().process_frame

	var regenerated_gold: Dictionary = manager.get_gold_tiles()
	assert_array(_terrain_harness.encode_gold_tiles(regenerated_gold)).is_not_equal(original_gold)
	assert_int(regenerated_gold.size()).is_greater(0)
	for raw_tile in regenerated_gold.keys():
		var tile: Vector2i = raw_tile
		assert_bool(tile.x >= 0 and tile.x < manager.grid_width).is_true()
		assert_bool(tile.y >= 0 and tile.y < manager.grid_height).is_true()
	_terrain_harness.assert_gold_tiles_respect_rules(self, manager)

	_terrain_harness.clear_manager(manager)
	_terrain_harness.reset_runtime_state()

func test_mining_selection_layers_render_and_clear_independently() -> void:
	_terrain_harness.reset_runtime_state()
	GameState.set_world_settings(64, 20, 9995)
	var manager: TerritoryManager = _terrain_harness.create_manager()
	_terrain_harness.mount_manager(manager)
	var draft_tile := Vector2i(8, manager._get_surface_height(8))
	var committed_tile := Vector2i(9, manager._get_surface_height(9))

	manager.set_mining_draft_tiles({draft_tile: true})
	manager.set_mining_committed_tiles({committed_tile: true})

	assert_int(manager.tile_map.get_cell_source_id(
		manager.MINING_DRAFT_LAYER, draft_tile
	)).is_equal(manager.MINING_OVERLAY_SOURCE)
	assert_int(manager.tile_map.get_cell_source_id(
		manager.MINING_COMMITTED_LAYER, committed_tile
	)).is_equal(manager.MINING_OVERLAY_SOURCE)
	assert_float(manager.tile_map.get_layer_modulate(manager.MINING_DRAFT_LAYER).a).is_equal_approx(
		manager.MINING_DRAFT_ALPHA,
		0.001
	)
	assert_float(manager.tile_map.get_layer_modulate(manager.MINING_COMMITTED_LAYER).a).is_equal_approx(
		manager.MINING_COMMITTED_ALPHA,
		0.001
	)

	manager.clear_mining_selection_visuals()

	assert_int(manager.tile_map.get_cell_source_id(manager.MINING_DRAFT_LAYER, draft_tile)).is_equal(-1)
	assert_int(manager.tile_map.get_cell_source_id(manager.MINING_COMMITTED_LAYER, committed_tile)).is_equal(-1)

	_terrain_harness.clear_manager(manager)
	_terrain_harness.reset_runtime_state()

func test_mining_masks_cover_the_tile_and_distinguish_each_state() -> void:
	_terrain_harness.reset_runtime_state()
	var manager: TerritoryManager = _terrain_harness.create_manager()
	_terrain_harness.mount_manager(manager)
	var source := manager.tile_map.tile_set.get_source(manager.MINING_OVERLAY_SOURCE) as TileSetAtlasSource
	var image := source.texture.get_image()
	var size := manager.TERRAIN_TEXTURE_TILE_SIZE
	var center := size / 2
	var draft := size * manager.MiningMask.DRAFT
	var invalid := size * manager.MiningMask.INVALID
	var committed := size * manager.MiningMask.COMMITTED
	var minimum_alpha := 1.0
	for y in range(size):
		for x in range(size):
			minimum_alpha = minf(minimum_alpha, image.get_pixel(draft + x, y).a)
	assert_float(minimum_alpha * manager.MINING_DRAFT_ALPHA).is_greater(0.4)
	assert_float(image.get_pixel(draft + center, 1).a).is_equal(1.0)
	assert_float(image.get_pixel(draft + center, 2).a).is_greater(0.7)
	assert_float(image.get_pixel(invalid + center, center).r).is_equal(1.0)
	assert_float(image.get_pixel(invalid + center, 4).r).is_less(0.3)
	assert_float(image.get_pixel(committed + 1, 1).a).is_equal(1.0)
	assert_float(image.get_pixel(committed + center, 1).a).is_less(0.4)
	_terrain_harness.clear_manager(manager)
	_terrain_harness.reset_runtime_state()

func test_mining_selection_layers_render_above_fog_overlay() -> void:
	_terrain_harness.reset_runtime_state()
	GameState.set_world_settings(64, 20, 9997)
	var manager: TerritoryManager = _terrain_harness.create_manager()
	_terrain_harness.mount_manager(manager)

	assert_int(manager.tile_map.get_layer_z_index(manager.UNDERGROUND_LAYER)).is_less(
		manager.FOG_OVERLAY_Z_INDEX
	)
	assert_int(manager.FOG_OVERLAY_Z_INDEX).is_less(
		manager.tile_map.get_layer_z_index(manager.MINING_DRAFT_LAYER)
	)
	assert_int(manager.FOG_OVERLAY_Z_INDEX).is_less(
		manager.tile_map.get_layer_z_index(manager.MINING_INVALID_LAYER)
	)
	assert_int(manager.FOG_OVERLAY_Z_INDEX).is_less(
		manager.tile_map.get_layer_z_index(manager.MINING_COMMITTED_LAYER_START)
	)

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

	assert_bool(manager.is_hidden_cave_air_tile_for_team(cave_tile, GameState.Team.LEFT)).is_true()
	assert_bool(manager.is_dig_selectable_tile(cave_tile, GameState.Team.LEFT)).is_true()
	assert_bool(manager.is_dig_selectable_tile(surface_air, GameState.Team.LEFT)).is_false()
	assert_bool(manager.is_dig_selectable_tile(cave_tile, GameState.Team.NONE)).is_false()

	manager.reveal_fog_tiles_for_team(GameState.Team.LEFT, [cave_tile])

	assert_bool(manager.is_hidden_cave_air_tile_for_team(cave_tile, GameState.Team.LEFT)).is_false()
	assert_bool(manager.is_dig_selectable_tile(cave_tile, GameState.Team.LEFT)).is_false()
	assert_bool(manager.is_dig_selectable_tile(cave_tile, GameState.Team.RIGHT)).is_true()

	manager.set_fog_of_war_enabled(false)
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
	manager.reveal_fog_tiles_for_team(team, [cave_tile])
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
	manager.set_fog_local_team(GameState.Team.LEFT)
	var x := 12
	var surface_y := manager._get_surface_height(x)
	for y in range(surface_y, manager.grid_height - 1):
		manager.destroy_tile(Vector2i(x, y))
	var floor_air := Vector2i(x, manager.grid_height - 2)
	var bedrock := Vector2i(x, manager.grid_height - 1)
	var side_wall := floor_air + Vector2i.LEFT

	manager.reveal_fog_from_source_for_team(GameState.Team.LEFT, {
		"center": manager.tile_to_world_center(floor_air),
		"radius_tiles": 3.0,
	})

	# The exposed bottom mirrors the visibility of the tile standing on it
	# instead of fading to black inside its own row.
	var floor_alpha := manager._get_fog_mask_alpha_at_world(manager.tile_to_world_center(floor_air))
	var bedrock_alpha := manager._get_fog_mask_alpha_at_world(manager.tile_to_world_center(bedrock))
	var bedrock_bottom_alpha := manager._get_fog_mask_alpha_at_world(
		manager.tile_to_world_center(bedrock) + Vector2(0.0, manager.tile_size * 0.49)
	)
	var side_alpha := manager._get_fog_mask_alpha_at_world(manager.tile_to_world_center(side_wall))
	assert_float(bedrock_alpha).is_equal_approx(floor_alpha, 0.02)
	assert_float(bedrock_bottom_alpha).is_equal_approx(floor_alpha, 0.02)
	assert_bool(bedrock_alpha < side_alpha).is_true()
	# Unexplored bedrock stays dark.
	var far_bedrock := Vector2i(x + 10, manager.grid_height - 1)
	assert_float(manager._get_fog_mask_alpha_at_world(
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
	manager.tile_map.set_cell(manager.UNDERGROUND_LAYER, covered_tile + Vector2i.UP, 0, manager.TILE_DIRT_DARK)

	manager.destroy_tile(open_tile)
	manager.destroy_tile(covered_tile)

	assert_int(manager.tile_map.get_cell_alternative_tile(manager.UNDERGROUND_LAYER, open_tile)) \
		.is_equal(manager.OPEN_SKY_ALTERNATIVE)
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

func test_miner_walk_neighbors_allow_one_tile_climb_and_two_tile_drop_only() -> void:
	_terrain_harness.reset_runtime_state()
	GameState.set_world_settings(12, 12, 9998)
	var manager: TerritoryManager = _terrain_harness.create_manager()
	_terrain_harness.mount_manager(manager)
	_clear_and_fill_ground(manager, [
		Vector2i(2, 5),
		Vector2i(3, 5),
		Vector2i(4, 4),
		Vector2i(4, 7),
	])

	var start_tile := Vector2i(3, 4)
	var neighbors: Array[Vector2i] = manager.get_miner_walk_neighbors(start_tile)

	assert_bool(neighbors.has(Vector2i(2, 4))).is_true()
	assert_bool(neighbors.has(Vector2i(4, 3))).is_true()
	assert_bool(neighbors.has(Vector2i(4, 6))).is_false() # Sealed below the step.
	assert_bool(neighbors.has(Vector2i(4, 2))).is_false()
	assert_bool(neighbors.has(Vector2i(4, 5))).is_false()

	manager.destroy_tile(Vector2i(4, 4))
	assert_bool(manager.get_miner_walk_neighbors(start_tile).has(Vector2i(4, 6))).is_true()
	_clear_and_fill_ground(manager, [Vector2i(3, 5), Vector2i(4, 8)])
	assert_bool(manager.get_miner_walk_neighbors(start_tile).has(Vector2i(4, 7))).is_false()
	_clear_and_fill_ground(manager, [Vector2i(3, 5), Vector2i(3, 3), Vector2i(4, 4)])
	assert_bool(manager.get_miner_walk_neighbors(start_tile).has(Vector2i(4, 3))).is_false()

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
	manager.tile_map.set_cell(manager.UNDERGROUND_LAYER, exposed_tile, 0, manager.TILE_UNDERGROUND)

	var revealed := manager.reveal_ore_from_exposed_tile(exposed_tile, GameState.Team.LEFT)

	assert_array(revealed).is_equal([ore_tile])
	assert_bool(manager.is_ore_revealed_to_team(ore_tile, GameState.Team.LEFT)).is_true()
	assert_bool(manager.is_ore_revealed_to_team(ore_tile, GameState.Team.RIGHT)).is_false()

	_terrain_harness.clear_manager(manager)
	_terrain_harness.reset_runtime_state()

func test_harvest_queue_overlay_only_tracks_current_selection_order() -> void:
	_terrain_harness.reset_runtime_state()
	GameState.set_world_settings(32, 20, 10004)
	var manager: TerritoryManager = _terrain_harness.create_manager()
	_terrain_harness.mount_manager(manager)
	var ore_tiles: Array[Vector2i] = []
	for raw_tile in manager.get_gold_tiles().keys():
		ore_tiles.append(raw_tile)
		if ore_tiles.size() == 2:
			break

	manager.set_harvest_queue_overlay(ore_tiles)
	assert_bool(manager._harvest_queue_overlay_visible).is_true()
	assert_array(manager._harvest_queue_overlay_tiles).is_equal(ore_tiles)
	# Markers drawn by the manager itself sat under its TileMap child, so queued
	# ore looked unselected. They must render above ore, fog and mining layers.
	var overlay := manager.get_node("HarvestQueueOverlay") as Node2D
	assert_bool(overlay.z_as_relative).is_false()
	assert_int(overlay.z_index).is_greater(manager.FOG_OVERLAY_Z_INDEX)
	assert_int(overlay.z_index).is_greater(manager.tile_map.get_layer_z_index(manager.RESOURCE_LAYER))
	for layer in range(manager.MINING_DRAFT_LAYER, manager.MINING_COMMITTED_LAYER_END + 1):
		assert_int(overlay.z_index).is_greater(manager.tile_map.get_layer_z_index(layer))

	manager.clear_harvest_queue_overlay()
	assert_bool(manager._harvest_queue_overlay_visible).is_false()
	assert_array(manager._harvest_queue_overlay_tiles).is_empty()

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
	manager.tile_map.set_cell(manager.UNDERGROUND_LAYER, exposed_tile, 0, manager.TILE_UNDERGROUND)
	manager.reveal_ore_from_exposed_tile(exposed_tile, GameState.Team.LEFT)
	assert_bool(manager.apply_ore_damage(ore_tile, manager.ORE_HEALTH_DEFAULT)).is_true()

	var destroyed_tiles := manager.get_destroyed_terrain_tiles()
	var depleted_ore_tiles := manager.get_depleted_ore_tiles()
	var revealed_snapshot := manager.get_revealed_ore_snapshot()

	manager._build_terrain()
	assert_bool(manager.has_ground_at_tile(terrain_tile)).is_true()
	assert_bool(manager.is_ore_revealed_to_team(ore_tile, GameState.Team.LEFT)).is_false()
	assert_bool(manager.is_ore_tile(ore_tile)).is_true()

	manager.apply_world_state_snapshot(destroyed_tiles, depleted_ore_tiles, revealed_snapshot)

	assert_bool(manager.has_ground_at_tile(terrain_tile)).is_false()
	assert_bool(manager.is_ore_tile(ore_tile)).is_false()
	assert_bool(manager.is_ore_revealed_to_team(ore_tile, GameState.Team.LEFT)).is_false()

	_terrain_harness.clear_manager(manager)
	_terrain_harness.reset_runtime_state()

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
	manager.set_fog_local_team(GameState.Team.LEFT)
	var tile := Vector2i(10, 8)
	var center := manager.tile_to_world_center(tile)
	var edge := center - Vector2(6, 0)
	assert_float(manager._get_fog_mask_alpha_at_world(center - Vector2(0, 16))).is_equal(0.0)
	assert_float(manager._get_fog_mask_alpha_at_world(edge)).is_between(0.01, 0.1)
	assert_float(manager._get_fog_mask_alpha_at_world(center)).is_between(0.3, 0.5)
	assert_float(manager._get_fog_mask_alpha_at_world(center + Vector2(0, 32))).is_equal(1.0)
	assert_bool(manager.is_fog_revealed_to_team(tile, GameState.Team.LEFT)).is_false()
	assert_float(manager.get_current_fog_visibility_at_world_position(edge, GameState.Team.LEFT)).is_equal(0.0)

	manager.destroy_tile(tile + Vector2i.UP)
	manager.destroy_tile(tile)
	var layer := manager.UNDERGROUND_LAYER
	assert_int(manager.tile_map.get_cell_alternative_tile(layer, tile + Vector2i.UP)).is_equal(
		manager.OPEN_SKY_ALTERNATIVE
	)
	assert_int(manager.tile_map.get_cell_alternative_tile(layer, tile)).is_equal(0)
	assert_array(manager.get_destroyed_terrain_tiles()).contains([tile + Vector2i.UP, tile])
	manager.set_current_fog_vision_sources_for_team(GameState.Team.LEFT, [
		{"center": center, "radius_tiles": 3.0}
	])
	manager._update_fog_vision_transition(1.0)
	assert_float(manager._get_fog_mask_alpha_at_world(edge)).is_equal(0.0)
	manager.set_current_fog_vision_sources_for_team(GameState.Team.LEFT, [])
	manager._update_fog_vision_transition(1.0)
	assert_float(manager._get_fog_mask_alpha_at_world(edge)).is_between(0.01, 0.1)
	_terrain_harness.clear_manager(manager)
	_terrain_harness.reset_runtime_state()

func test_fog_reveal_state_resets_per_team_after_terrain_rebuild() -> void:
	_terrain_harness.reset_runtime_state()
	GameState.set_world_settings(32, 20, 10006)
	var manager: TerritoryManager = _terrain_harness.create_manager()
	_terrain_harness.mount_manager(manager)
	var tile := Vector2i(12, manager._get_surface_height(12) + 2)

	manager.reveal_fog_tiles_for_team(GameState.Team.LEFT, [tile])
	assert_bool(manager.is_fog_revealed_to_team(tile, GameState.Team.LEFT)).is_true()

	manager._build_terrain()

	assert_bool(manager.is_fog_revealed_to_team(tile, GameState.Team.LEFT)).is_false()
	assert_bool(manager.is_fog_revealed_to_team(tile, GameState.Team.RIGHT)).is_false()

	_terrain_harness.clear_manager(manager)
	_terrain_harness.reset_runtime_state()

func test_fog_reveal_is_team_specific() -> void:
	_terrain_harness.reset_runtime_state()
	GameState.set_world_settings(32, 20, 10007)
	var manager: TerritoryManager = _terrain_harness.create_manager()
	_terrain_harness.mount_manager(manager)
	var tile := Vector2i(12, manager._get_surface_height(12) + 2)

	var revealed := manager.reveal_fog_tiles_for_team(GameState.Team.LEFT, [tile])

	assert_array(revealed).is_equal([tile])
	assert_bool(manager.is_fog_revealed_to_team(tile, GameState.Team.LEFT)).is_true()
	assert_bool(manager.is_fog_revealed_to_team(tile, GameState.Team.RIGHT)).is_false()

	_terrain_harness.clear_manager(manager)
	_terrain_harness.reset_runtime_state()

func test_disabling_fog_hides_overlay_and_treats_terrain_as_revealed() -> void:
	_terrain_harness.reset_runtime_state()
	GameState.set_world_settings(32, 20, 10017, false)
	var manager: TerritoryManager = _terrain_harness.create_manager()
	_terrain_harness.mount_manager(manager)
	manager.set_fog_local_team(GameState.Team.LEFT)
	manager.set_fog_of_war_enabled(false)
	var tile := Vector2i(12, manager._get_surface_height(12) + 2)

	assert_bool(manager.is_fog_revealed_to_team(tile, GameState.Team.LEFT)).is_true()
	assert_float(manager.get_fog_alpha_at_world_position(
		manager.tile_to_world_center(tile),
		GameState.Team.LEFT
	)).is_equal_approx(0.0, 0.001)
	assert_float(manager.get_current_fog_visibility_at_world_position(
		manager.tile_to_world_center(tile),
		GameState.Team.LEFT
	)).is_equal_approx(1.0, 0.001)
	assert_float(manager._get_fog_mask_alpha_at_world(manager.tile_to_world_center(tile))).is_equal_approx(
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

	manager.reveal_fog_circle_for_team(GameState.Team.LEFT, center)

	assert_bool(manager.is_fog_revealed_to_team(center, GameState.Team.LEFT)).is_true()
	assert_bool(manager.is_fog_revealed_to_team(center + Vector2i(3, 0), GameState.Team.LEFT)).is_true()
	assert_bool(manager.is_fog_revealed_to_team(center + Vector2i(2, 2), GameState.Team.LEFT)).is_true()
	assert_bool(manager.is_fog_revealed_to_team(center + Vector2i(4, 0), GameState.Team.LEFT)).is_false()
	assert_bool(manager.is_fog_revealed_to_team(center + Vector2i(3, 3), GameState.Team.LEFT)).is_false()

	_terrain_harness.clear_manager(manager)
	_terrain_harness.reset_runtime_state()

func test_fog_circle_reveal_does_not_cross_ground_into_disconnected_air() -> void:
	_terrain_harness.reset_runtime_state()
	GameState.set_world_settings(32, 20, 10018)
	var manager: TerritoryManager = _terrain_harness.create_manager()
	# Natural caves could connect the two carved tiles; this test needs solid rock.
	manager.cave_density = 0.0
	manager.overhang_density = 0.0
	_terrain_harness.mount_manager(manager)
	var center := Vector2i(12, manager._get_surface_height(12) + 5)
	var disconnected_air := center + Vector2i(2, 0)
	_make_underground_air(manager, center)
	_make_underground_air(manager, disconnected_air)

	manager.reveal_fog_circle_for_team(GameState.Team.LEFT, center)

	assert_bool(manager.is_fog_revealed_to_team(center, GameState.Team.LEFT)).is_true()
	assert_bool(manager.is_fog_revealed_to_team(disconnected_air, GameState.Team.LEFT)).is_false()
	assert_float(manager.get_fog_alpha_at_world_position(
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

	manager.reveal_fog_circle_for_team(GameState.Team.LEFT, center)

	assert_bool(manager.is_fog_revealed_to_team(center, GameState.Team.LEFT)).is_true()
	assert_bool(manager.is_fog_revealed_to_team(ground_in_radius, GameState.Team.LEFT)).is_true()
	assert_float(manager.get_fog_alpha_at_world_position(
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

	manager.reveal_fog_circle_at_world_for_team(GameState.Team.LEFT, center_world)
	assert_bool(manager.is_fog_revealed_to_team(newly_reached_tile, GameState.Team.LEFT)).is_false()
	manager.reveal_fog_circle_at_world_for_team(GameState.Team.LEFT, moved_world)

	var snapshot := manager.get_revealed_fog_snapshot_for_team(GameState.Team.LEFT)
	var exploration: Dictionary = snapshot[GameState.Team.LEFT]
	assert_bool(manager.is_fog_revealed_to_team(newly_reached_tile, GameState.Team.LEFT)).is_true()
	assert_int(exploration.get("width", 0)).is_equal(manager.grid_width * manager.FOG_MASK_PIXELS_PER_TILE)
	assert_int((exploration.get("data", PackedByteArray()) as PackedByteArray).size()).is_equal(
		manager.grid_width * manager.grid_height * manager.FOG_MASK_PIXELS_PER_TILE \
			* manager.FOG_MASK_PIXELS_PER_TILE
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
	manager.reveal_fog_tiles_for_team(GameState.Team.LEFT, [left_tile])
	manager.reveal_fog_tiles_for_team(GameState.Team.RIGHT, [right_tile])
	var fog_snapshot := manager.get_revealed_fog_snapshot()

	manager._build_terrain()
	assert_bool(manager.is_fog_revealed_to_team(left_tile, GameState.Team.LEFT)).is_false()
	assert_bool(manager.is_fog_revealed_to_team(right_tile, GameState.Team.RIGHT)).is_false()

	manager.apply_world_state_snapshot([], [], {}, fog_snapshot)

	assert_bool(manager.is_fog_revealed_to_team(left_tile, GameState.Team.LEFT)).is_true()
	assert_bool(manager.is_fog_revealed_to_team(right_tile, GameState.Team.RIGHT)).is_true()

	_terrain_harness.clear_manager(manager)
	_terrain_harness.reset_runtime_state()

func test_fog_snapshot_for_team_excludes_other_team_reveals() -> void:
	_terrain_harness.reset_runtime_state()
	GameState.set_world_settings(32, 20, 10014)
	var manager: TerritoryManager = _terrain_harness.create_manager()
	_terrain_harness.mount_manager(manager)
	var left_tile := Vector2i(12, manager._get_surface_height(12) + 2)
	var right_tile := Vector2i(18, manager._get_surface_height(18) + 3)
	manager.reveal_fog_tiles_for_team(GameState.Team.LEFT, [left_tile])
	manager.reveal_fog_tiles_for_team(GameState.Team.RIGHT, [right_tile])

	var left_snapshot := manager.get_revealed_fog_snapshot_for_team(GameState.Team.LEFT)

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

	assert_bool(manager.is_fog_revealed_to_team(dug_tile, GameState.Team.LEFT)).is_false()
	assert_bool(manager.is_fog_revealed_to_team(dug_tile, GameState.Team.RIGHT)).is_false()
	assert_float(manager.get_fog_alpha_at_world_position(
		manager.tile_to_world_center(dug_tile),
		GameState.Team.RIGHT
	)).is_equal_approx(1.0, 0.001)

	manager.reveal_fog_circle_for_team(GameState.Team.LEFT, dug_tile)

	assert_bool(manager.is_fog_revealed_to_team(dug_tile, GameState.Team.LEFT)).is_true()
	assert_bool(manager.is_fog_revealed_to_team(dug_tile, GameState.Team.RIGHT)).is_false()
	assert_float(manager.get_fog_alpha_at_world_position(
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
	manager.set_fog_local_team(GameState.Team.LEFT)

	assert_float(manager._get_fog_mask_alpha_at_world(center_world)).is_equal_approx(1.0, 0.001)

	manager.reveal_fog_from_source_for_team(GameState.Team.LEFT, source)
	assert_float(manager._get_fog_mask_alpha_at_world(center_world)).is_equal_approx(
		manager.fog_explored_opacity,
		0.01
	)

	manager.set_current_fog_vision_sources_for_team(GameState.Team.LEFT, [source])
	manager._update_fog_vision_transition(1.0)
	assert_float(manager._get_fog_mask_alpha_at_world(center_world)).is_less(0.01)

	manager.set_current_fog_vision_sources_for_team(GameState.Team.LEFT, [])
	manager._update_fog_vision_transition(1.0)
	assert_float(manager._get_fog_mask_alpha_at_world(center_world)).is_equal_approx(
		manager.fog_explored_opacity,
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
	manager.set_fog_local_team(GameState.Team.LEFT)
	manager.set_current_fog_vision_sources_for_team(GameState.Team.LEFT, [source])

	var inside := manager.get_current_fog_visibility_at_world_position(
		center_world + Vector2(manager.tile_size * 2.4, 0.0),
		GameState.Team.LEFT
	)
	var edge_axis := manager.get_current_fog_visibility_at_world_position(
		center_world + Vector2(manager.tile_size * 3.0, 0.0),
		GameState.Team.LEFT
	)
	var diagonal_offset := manager.tile_size * 3.0 / sqrt(2.0)
	var edge_diagonal := manager.get_current_fog_visibility_at_world_position(
		center_world + Vector2(diagonal_offset, diagonal_offset),
		GameState.Team.LEFT
	)
	var outside := manager.get_current_fog_visibility_at_world_position(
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
	manager.set_fog_local_team(GameState.Team.LEFT)
	manager.set_current_fog_vision_sources_for_team(GameState.Team.LEFT, [{
		"center": center_world,
		"radius_tiles": 3.0,
		"wall_feather_tiles": 1.0,
		"edge_feather_tiles": 1.0,
	}])

	var air_edge_x := center_world.x + manager.tile_size * 0.5
	var near_wall := manager.get_current_fog_visibility_at_world_position(
		Vector2(air_edge_x + 1.0, center_world.y),
		GameState.Team.LEFT
	)
	var deep_wall := manager.get_current_fog_visibility_at_world_position(
		Vector2(air_edge_x + manager.tile_size - 1.0, center_world.y),
		GameState.Team.LEFT
	)

	assert_float(near_wall).is_greater(0.7)
	assert_float(deep_wall).is_less(0.2)
	assert_float(near_wall).is_greater(deep_wall)

	_terrain_harness.clear_manager(manager)
	_terrain_harness.reset_runtime_state()

func test_world_snapshot_preserves_depleted_ore_classification() -> void:
	_terrain_harness.reset_runtime_state()
	GameState.set_world_settings(64, 32, 424242)
	var manager: TerritoryManager = _terrain_harness.create_manager()
	_terrain_harness.mount_manager(manager)
	var ore: Vector2i = manager.get_gold_tiles().keys()[0]
	manager.apply_world_state_snapshot([ore], [ore], {})
	assert_bool(manager.is_ore_tile(ore)).is_false()
	assert_array(manager.get_depleted_ore_tiles()).contains([ore])
	manager.apply_world_state_snapshot([ore], [ore], {})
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
	var distances := manager.get_miner_distance_field(Vector2i(10, 7))
	assert_int(int(distances[path[-1]])).is_equal(path.size())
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
	var source := manager._normalize_fog_source({"center": manager.tile_to_world_center(center), "radius_tiles": 3.0, "edge_feather_tiles": 1.0, "wall_feather_tiles": 1.0}, true)
	var tiles := manager.reveal_fog_from_source_for_team(0, source)
	var expected: Dictionary = manager.get_revealed_fog_snapshot_for_team(0)[0]
	manager._fog_exploration_images_by_team[0] = manager._create_fog_strength_image()
	manager.apply_revealed_fog_delta_for_team(0, tiles, [source])
	var actual: Dictionary = manager.get_revealed_fog_snapshot_for_team(0)[0]
	assert_that(actual["data"]).is_equal(expected["data"])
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
		assert_int(manager.tile_map.get_cell_alternative_tile(manager.TERRAIN_LAYER, tile)).is_equal(manager.BEDROCK_ALTERNATIVE)
		assert_bool(manager.apply_tile_damage(tile, 999)).is_false()
		manager.destroy_tile(tile)
		assert_bool(manager.has_ground_at_tile(tile)).is_true()

	_terrain_harness.clear_manager(manager)
	_terrain_harness.reset_runtime_state()
