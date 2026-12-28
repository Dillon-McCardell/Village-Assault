## Feature: mining-overlay
## The marks over the ground for mining orders, and what they are drawn above.
extends GdUnitTestSuite

const TERRAIN_TEST_HARNESS: GDScript = preload("res://scripts/testing/terrain_test_harness.gd")

var _terrain_harness: RefCounted = TERRAIN_TEST_HARNESS.new()

func test_mining_selection_layers_render_and_clear_independently() -> void:
	_terrain_harness.reset_runtime_state()
	GameState.set_world_settings(64, 20, 9995)
	var manager: TerritoryManager = _terrain_harness.create_manager()
	_terrain_harness.mount_manager(manager)
	var draft_tile := Vector2i(8, manager._get_surface_height(8))
	var committed_tile := Vector2i(9, manager._get_surface_height(9))

	manager.mining_overlay.show_draft({draft_tile: true})
	manager.mining_overlay.show_assigned({1: {committed_tile: true}}, {})

	assert_int(manager.tile_map.get_cell_source_id(
		manager.MINING_DRAFT_LAYER, draft_tile
	)).is_equal(MiningOverlay.TILE_SOURCE)
	assert_int(manager.tile_map.get_cell_source_id(
		manager.MINING_COMMITTED_LAYER_START, committed_tile
	)).is_equal(MiningOverlay.TILE_SOURCE)
	assert_float(manager.tile_map.get_layer_modulate(manager.MINING_DRAFT_LAYER).a).is_equal_approx(
		MiningOverlay.DRAFT_ALPHA,
		0.001
	)
	assert_float(manager.tile_map.get_layer_modulate(manager.MINING_COMMITTED_LAYER_START).a).is_equal_approx(
		MiningOverlay.ASSIGNED_ALPHA,
		0.001
	)

	manager.mining_overlay.clear()

	assert_int(manager.tile_map.get_cell_source_id(manager.MINING_DRAFT_LAYER, draft_tile)).is_equal(-1)
	assert_int(manager.tile_map.get_cell_source_id(manager.MINING_COMMITTED_LAYER_START, committed_tile)).is_equal(-1)

	_terrain_harness.clear_manager(manager)
	_terrain_harness.reset_runtime_state()

func test_mining_masks_cover_the_tile_and_distinguish_each_state() -> void:
	_terrain_harness.reset_runtime_state()
	var manager: TerritoryManager = _terrain_harness.create_manager()
	_terrain_harness.mount_manager(manager)
	var source := manager.tile_map.tile_set.get_source(MiningOverlay.TILE_SOURCE) as TileSetAtlasSource
	var image := source.texture.get_image()
	var size := TerrainTiles.TEXTURE_SIZE
	var center := size / 2
	var draft := size * MiningOverlay.Mask.DRAFT
	var invalid := size * MiningOverlay.Mask.INVALID
	var committed := size * MiningOverlay.Mask.ASSIGNED
	var minimum_alpha := 1.0
	for y in range(size):
		for x in range(size):
			minimum_alpha = minf(minimum_alpha, image.get_pixel(draft + x, y).a)
	assert_float(minimum_alpha * MiningOverlay.DRAFT_ALPHA).is_greater(0.4)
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

	manager.mining_overlay.show_queue(ore_tiles)
	assert_array(manager.mining_overlay.queue).is_equal(ore_tiles)
	# Markers drawn by the manager itself sat under its TileMap child, so queued
	# ore looked unselected. They must render above ore, fog and mining layers.
	var overlay := manager.mining_overlay
	assert_bool(overlay.z_as_relative).is_false()
	assert_int(overlay.z_index).is_greater(manager.FOG_OVERLAY_Z_INDEX)
	assert_int(overlay.z_index).is_greater(manager.tile_map.get_layer_z_index(manager.RESOURCE_LAYER))
	for layer in range(manager.MINING_DRAFT_LAYER, manager.MINING_COMMITTED_LAYER_END + 1):
		assert_int(overlay.z_index).is_greater(manager.tile_map.get_layer_z_index(layer))

	manager.mining_overlay.clear()
	assert_array(manager.mining_overlay.queue).is_empty()

	_terrain_harness.clear_manager(manager)
	_terrain_harness.reset_runtime_state()
