## Feature: map-generator
## New maps: ground height, caves, overhangs and gold, and which picture each tile gets.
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

func _troop_reaches_enemy_base(manager: TerritoryManager, size: Vector2i) -> bool:
	var start := manager.get_base_troop_stand_tile(GameState.Team.LEFT, size.x, size.y)
	var goal := manager.get_base_troop_stand_tile(GameState.Team.RIGHT, size.x, size.y)
	var path := manager.find_troop_path_to_nearest_reachable(start, goal, size.x, size.y)
	return not path.is_empty() and path[path.size() - 1] == goal

func test_fixed_map_seed_produces_deterministic_heightmap() -> void:
	_terrain_harness.reset_runtime_state()
	GameState.set_world_settings(64, 20, 4444)
	var manager_a: TerritoryManager = _terrain_harness.create_manager()
	manager_a.map.gold_target_ratio = 0.08
	_terrain_harness.mount_manager(manager_a)
	var heights_a: Array[int] = manager_a.map.surface.duplicate()
	var gold_a: Array[String] = _terrain_harness.encode_gold_tiles(manager_a.get_gold_tiles())
	_terrain_harness.clear_manager(manager_a)

	var manager_b: TerritoryManager = _terrain_harness.create_manager()
	manager_b.map.gold_target_ratio = 0.08
	_terrain_harness.mount_manager(manager_b)
	var heights_b: Array[int] = manager_b.map.surface.duplicate()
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
	var flat_width: int = manager.map.get_flat_width()
	var base_height := int(clamp(
		manager.map.base_surface_height,
		manager.map.min_surface_height,
		manager.map.max_surface_height
	))

	for i in range(flat_width):
		assert_int(manager.map.surface[i]).is_equal(base_height)
		assert_int(manager.map.surface[manager.grid_width - 1 - i]).is_equal(base_height)

	_terrain_harness.clear_manager(manager)
	_terrain_harness.reset_runtime_state()

func test_surface_uses_multiple_elevations_without_exceeding_step_limit() -> void:
	_terrain_harness.reset_runtime_state()
	GameState.set_world_settings(96, 40, 735019)
	var manager: TerritoryManager = _terrain_harness.create_manager()
	manager.map.cave_density = 0.0
	manager.map.overhang_density = 0.0
	_terrain_harness.mount_manager(manager)
	var elevations: Dictionary = {}
	var flat_width: int = manager.map.get_flat_width()

	for x in range(flat_width, manager.grid_width - flat_width):
		elevations[manager.map.surface[x]] = true
		if x > flat_width:
			assert_int(abs(manager.map.surface[x] - manager.map.surface[x - 1])).is_less_equal(
				manager.map.max_step
			)

	assert_int(elevations.size()).is_greater_equal(3)

	_terrain_harness.clear_manager(manager)
	_terrain_harness.reset_runtime_state()

func test_gold_tiles_stay_below_surface_and_respect_window_density_limits() -> void:
	_terrain_harness.reset_runtime_state()
	GameState.set_world_settings(64, 20, 9991)
	var manager: TerritoryManager = _terrain_harness.create_manager()
	manager.map.gold_target_ratio = 0.1
	_terrain_harness.mount_manager(manager)

	assert_int(manager.get_gold_tiles().size()).is_greater(0)
	_terrain_harness.assert_gold_tiles_respect_rules(self, manager)

	_terrain_harness.clear_manager(manager)
	_terrain_harness.reset_runtime_state()

func test_gold_tiles_regenerate_validly_after_world_settings_change() -> void:
	_terrain_harness.reset_runtime_state()
	GameState.set_world_settings(64, 20, 9993)
	var manager: TerritoryManager = _terrain_harness.create_manager()
	manager.map.gold_target_ratio = 0.08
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

func test_natural_caves_are_background_air_without_collision_ground() -> void:
	_terrain_harness.reset_runtime_state()
	GameState.set_world_settings(64, 24, 99922)
	var manager: TerritoryManager = _terrain_harness.create_manager()
	manager.map.cave_density = 1.0
	manager.map.overhang_density = 0.0
	_terrain_harness.mount_manager(manager)

	assert_int(manager.map.cave_tiles.size()).is_greater(0)
	var min_cave_x: int = manager.grid_width
	var max_cave_x: int = -1
	for raw_tile in manager.map.cave_tiles.keys():
		var tile: Vector2i = raw_tile
		min_cave_x = min(min_cave_x, tile.x)
		max_cave_x = max(max_cave_x, tile.x)
		assert_bool(manager.has_ground_at_tile(tile)).is_false()
		assert_bool(manager.is_underground_tile(tile)).is_true()
		assert_bool(manager.is_walkable_air_tile(tile)).is_true()
	assert_int(manager.map.cave_tiles.size()).is_greater(30)
	assert_int(max_cave_x - min_cave_x).is_greater(8)

	_terrain_harness.clear_manager(manager)
	_terrain_harness.reset_runtime_state()

func test_tall_maps_distribute_caves_across_multiple_regions() -> void:
	_terrain_harness.reset_runtime_state()
	GameState.set_world_settings(128, 60, 735019)
	var manager: TerritoryManager = _terrain_harness.create_manager()
	manager.map.cave_density = 0.6
	manager.map.overhang_density = 0.0
	_terrain_harness.mount_manager(manager)

	assert_int(_count_connected_tile_regions(manager.map.cave_tiles)).is_greater_equal(3)
	assert_int(manager.map.cave_tiles.size()).is_greater(120)

	_terrain_harness.clear_manager(manager)
	_terrain_harness.reset_runtime_state()

func test_overhangs_create_solid_islands_and_noncollision_background_connectors() -> void:
	_terrain_harness.reset_runtime_state()
	GameState.set_world_settings(64, 24, 99923)
	var manager: TerritoryManager = _terrain_harness.create_manager()
	manager.map.cave_density = 0.0
	manager.map.overhang_density = 1.0
	_terrain_harness.mount_manager(manager)
	var background_connector_count: int = 0

	assert_int(manager.map.overhang_tiles.size()).is_greater(0)
	for raw_tile in manager.map.overhang_tiles.keys():
		var tile: Vector2i = raw_tile
		assert_bool(manager.has_ground_at_tile(tile)).is_true()
		assert_bool(tile.y < manager._get_surface_height(tile.x)).is_true()
	for raw_tile in manager.map.overhang_background_tiles.keys():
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
		assert_bool(TerrainTiles.is_material(
			manager.tile_map.get_cell_atlas_coords(manager.UNDERGROUND_LAYER, tile),
			TerrainTiles.DIRT_DARK
		)).is_true()

	assert_int(background_connector_count).is_greater(0)

	_terrain_harness.clear_manager(manager)
	_terrain_harness.reset_runtime_state()

func test_every_troop_footprint_can_walk_between_bases_on_generated_maps() -> void:
	_terrain_harness.reset_runtime_state()
	GameState.set_world_settings(64, 20, 1, false)
	var manager: TerritoryManager = _terrain_harness.create_manager()
	_terrain_harness.mount_manager(manager)
	var overhang_maps: int = 0

	for dims in [Vector2i(64, 20), Vector2i(96, 32)]:
		for map_seed in range(1, 101):
			manager.map.overhang_density = 0.55
			GameState.set_world_settings(dims.x, dims.y, map_seed, false)
			if not manager.map.overhang_tiles.is_empty():
				overhang_maps += 1
			for raw_tile in manager.map.overhang_tiles.keys():
				var tile: Vector2i = raw_tile
				assert_int(tile.y).override_failure_message(
					"seed %d %s: overhang tile %s is below the clearance floor" % [map_seed, dims, tile]
				).is_less_equal(manager.map.get_overhang_clearance_floor_y(tile.x))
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

	assert_int(manager.map.get_overhang_clearance_floor_y(10)).is_equal(12 - tallest - 1)
	# A raised column lowers the floor everywhere a body could stand on it or
	# step off it: width tiles on either side.
	assert_int(manager.map.get_overhang_clearance_floor_y(22 - widest)).is_equal(10 - tallest - 1)
	assert_int(manager.map.get_overhang_clearance_floor_y(22 + widest)).is_equal(10 - tallest - 1)
	assert_int(manager.map.get_overhang_clearance_floor_y(22 + widest + 1)).is_equal(12 - tallest - 1)

	_terrain_harness.clear_manager(manager)
	_terrain_harness.reset_runtime_state()

func test_overhangs_are_deterministic_and_backed_by_a_rock_wall() -> void:
	_terrain_harness.reset_runtime_state()
	GameState.set_world_settings(96, 32, 1, false)
	var manager: TerritoryManager = _terrain_harness.create_manager()
	_terrain_harness.mount_manager(manager)

	for map_seed in range(1, 41):
		GameState.set_world_settings(96, 32, map_seed, false)
		var solid: Dictionary = manager.map.overhang_tiles.duplicate()
		var background: Dictionary = manager.map.overhang_background_tiles.duplicate()
		GameState.set_world_settings(64, 20, 9999, false)
		GameState.set_world_settings(96, 32, map_seed, false)
		assert_dict(manager.map.overhang_tiles).is_equal(solid)
		assert_dict(manager.map.overhang_background_tiles).is_equal(background)
		for raw_tile in background.keys():
			var tile: Vector2i = raw_tile
			assert_bool(manager.has_ground_at_tile(tile)).is_false()
		# No sky shows between a cap and the ground: the back wall fills it.
		for raw_tile in solid.keys():
			var tile: Vector2i = raw_tile
			# Solid caps never borrow the back-wall material.
			assert_bool(TerrainTiles.is_material(
				manager.tile_map.get_cell_atlas_coords(manager.TERRAIN_LAYER, tile),
				TerrainTiles.DIRT_DARK
			)).is_false()
			if solid.has(tile + Vector2i.DOWN):
				continue
			for y in range(tile.y + 1, manager._get_surface_height(tile.x)):
				assert_bool(background.has(Vector2i(tile.x, y))).override_failure_message(
					"seed %d: sky gap at %s under the overhang" % [map_seed, Vector2i(tile.x, y)]
				).is_true()

	_terrain_harness.clear_manager(manager)
	_terrain_harness.reset_runtime_state()

func test_gold_tiles_render_on_resource_layer_without_replacing_surface_grass() -> void:
	_terrain_harness.reset_runtime_state()
	GameState.set_world_settings(64, 20, 9992)
	var manager: TerritoryManager = _terrain_harness.create_manager()
	manager.map.gold_target_ratio = 0.1
	_terrain_harness.mount_manager(manager)

	assert_int(manager.get_gold_tiles().size()).is_greater(0)
	for x in range(manager.grid_width):
		var surface_tile := Vector2i(x, manager._get_surface_height(x))
		assert_bool(
			TerrainTiles.is_material(
				manager.tile_map.get_cell_atlas_coords(manager.TERRAIN_LAYER, surface_tile),
				TerrainTiles.GRASS
			)
		).is_true()
		assert_int(
			manager.tile_map.get_cell_source_id(manager.RESOURCE_LAYER, surface_tile)
		).is_equal(-1)
	for raw_tile in manager.get_gold_tiles().keys():
		var gold_tile: Vector2i = raw_tile
		assert_bool(
			TerrainTiles.is_material(
				manager.tile_map.get_cell_atlas_coords(manager.RESOURCE_LAYER, gold_tile),
				TerrainTiles.GOLD
			)
		).is_true()
		assert_bool(
			TerrainTiles.is_dirt(
				manager.tile_map.get_cell_atlas_coords(manager.TERRAIN_LAYER, gold_tile)
			)
		).is_true()

	_terrain_harness.clear_manager(manager)
	_terrain_harness.reset_runtime_state()

func test_terrain_generation_uses_visual_dirt_variants_below_surface() -> void:
	_terrain_harness.reset_runtime_state()
	GameState.set_world_settings(64, 24, 99921)
	var manager: TerritoryManager = _terrain_harness.create_manager()
	manager.map.cave_density = 0.0
	manager.map.overhang_density = 0.0
	_terrain_harness.mount_manager(manager)
	var dirt_materials: Dictionary = {}

	for x in range(manager.grid_width):
		var surface_y: int = manager._get_surface_height(x)
		for y in range(surface_y + 1, manager.grid_height):
			var atlas_coords := manager.tile_map.get_cell_atlas_coords(
				manager.TERRAIN_LAYER,
				Vector2i(x, y)
			)
			if TerrainTiles.is_dirt(atlas_coords):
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
		TerrainTiles.MATERIAL_COUNT * TerrainTiles.VARIANT_COUNT
	)
	var atlas_image: Image = source.texture.get_image()
	var transparent_gold_pixels: int = 0
	var visible_gold_pixels: int = 0
	for x in range(atlas_image.get_width()):
		for y in range(TerrainTiles.GOLD.y * TerrainTiles.TEXTURE_SIZE, atlas_image.get_height()):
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
			var current_variant := manager._tiles.pick(
				TerrainTiles.STONE_DIRT,
				Vector2i(x, y),
				7
			).x
			var diagonal_variant := manager._tiles.pick(
				TerrainTiles.STONE_DIRT,
				Vector2i(x + 1, y - 1),
				7
			).x
			variants[current_variant] = true
			comparisons += 1
			if current_variant == diagonal_variant:
				diagonal_matches += 1

	assert_int(variants.size()).is_equal(TerrainTiles.VARIANT_COUNT)
	assert_float(float(diagonal_matches) / float(comparisons)).is_less(0.55)

	_terrain_harness.clear_manager(manager)
	_terrain_harness.reset_runtime_state()

func test_sedimentary_materials_form_broad_regions_instead_of_tile_noise() -> void:
	_terrain_harness.reset_runtime_state()
	GameState.set_world_settings(96, 40, 999212)
	var manager: TerritoryManager = _terrain_harness.create_manager()
	manager.map.cave_density = 0.0
	manager.map.overhang_density = 0.0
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

## Both players build the map from its seed, and saved seeds should keep their maps, so a
## change here must be on purpose. If it is, replace the numbers with the printed ones.
func test_known_seeds_still_make_the_same_maps() -> void:
	var expected := {
		Vector3i(64, 20, 5): 3363428974,
		Vector3i(96, 40, 77): 1807761490,
		Vector3i(128, 60, 424242): 336828514,
	}
	var made: Dictionary = {}
	for key: Vector3i in expected:
		var map := MapGenerator.new()
		map.generate(key.x, key.y, TerrainNoise.new(key.z))
		made[key] = hash([
			map.surface, map.cave_tiles.keys(), map.overhang_tiles.keys(), map.gold_tiles.keys(),
			map.cave_background_tiles.keys(), map.overhang_background_tiles.keys(),
		])
	assert_dict(made).is_equal(expected)

func test_a_generator_can_be_used_again() -> void:
	var map := MapGenerator.new()
	map.generate(128, 60, TerrainNoise.new(9))
	map.generate(64, 20, TerrainNoise.new(5))
	var fresh := MapGenerator.new()
	fresh.generate(64, 20, TerrainNoise.new(5))
	for field in ["surface", "cave_tiles", "overhang_tiles", "gold_tiles", "cave_background_tiles", "overhang_background_tiles"]:
		assert_that(map.get(field)).is_equal(fresh.get(field))

	map.use_surface(20, [8, 8, 7] as Array[int])
	assert_int(map.get_surface_height(2)).is_equal(7)
	assert_dict(map.gold_tiles).is_empty()
	assert_dict(map.cave_tiles).is_empty()
