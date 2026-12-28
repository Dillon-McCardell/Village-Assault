## Feature: fog-performance
## Troop movement must update the fog mask in place, never by full rebuilds.
extends GdUnitTestSuite

const GAME := preload("res://scenes/game.tscn")
const Order = preload("res://scripts/test_unit.gd").TacticalOrder

var _port := NetworkManager.DEFAULT_PORT + 420
var game: Node
var territory: TerritoryManager

func before_test() -> void:
	NetworkManager.shutdown()
	GameState.reset_all()
	assert_int(NetworkManager.host(_port)).is_equal(OK)
	_port += 1
	GameState.set_world_settings(64, 20, 5, true)
	game = GAME.instantiate()
	get_tree().root.add_child(game)
	get_tree().current_scene = game
	territory = game.territory_manager

func after_test() -> void:
	game.free()
	get_tree().current_scene = null
	NetworkManager.shutdown()
	GameState.reset_all()

## The #49 layout: a flat surface with a tunnel under it and 1x1 shafts at
## both ends, so surface troops see underground air only over the holes.
func _build_holes_layout() -> void:
	var heights: Array[int] = []
	heights.resize(64)
	heights.fill(8)
	var carved: Array[Vector2i] = []
	for x in range(20, 41):
		carved.append(Vector2i(x, 10))
	for shaft_x in [20, 40]:
		carved.append(Vector2i(shaft_x, 8))
		carved.append(Vector2i(shaft_x, 9))
	territory.apply_test_terrain_layout(heights, carved, [] as Array[Vector2i])

func _advance_brutes(count: int, ticks: int) -> Array:
	var units: Array = []
	for i in range(count):
		var pos := territory.get_next_spawn_position_for_team(GameState.Team.LEFT)
		game.spawn_unit(pos, GameState.Team.LEFT, "troop_brute", i + 1, game.get_troop_spawn_payload("troop_brute"))
		var troop: Node2D = game.get_unit_by_id(i + 1)
		troop.issue_tactical_order(Order.ADVANCE)
		units.append(troop)
	var dt := 1.0 / 60.0
	for _tick in range(ticks):
		for troop in units:
			troop._physics_process(dt)
		game._process_troop_fog_reveal(dt)
		game._refresh_local_fog_vision(dt)
		territory._process(dt)
	return units

func test_advancing_over_holes_updates_fog_without_full_rebuilds() -> void:
	_build_holes_layout()
	var explored_before: Image = territory.fog._get_or_create_fog_exploration_image(GameState.Team.LEFT).duplicate()
	var rebuilds_before := territory.fog.fog_mask_full_rebuild_count

	var units := _advance_brutes(3, 600)

	assert_int(territory.fog.fog_mask_full_rebuild_count).is_equal(rebuilds_before)
	# The lead Brute actually crossed the first shaft and explored the tunnel.
	var furthest_x := 0.0
	for troop in units:
		furthest_x = maxf(furthest_x, troop.position.x / territory.tile_size)
	assert_float(furthest_x).is_greater(22.0)
	var explored_after: Image = territory.fog._get_or_create_fog_exploration_image(GameState.Team.LEFT)
	assert_bool(explored_after.get_data() == explored_before.get_data()).is_false()

func test_incremental_fog_mask_matches_a_full_rebuild() -> void:
	_build_holes_layout()
	_advance_brutes(3, 420)
	# Dig into the tunnel as well, which used to force a full rebuild per tile.
	territory.destroy_tile(Vector2i(30, 11))
	territory.destroy_tile(Vector2i(31, 11))
	var dt := 1.0 / 60.0
	for _tick in range(60):
		territory._process(dt)
	var incremental: Image = territory.fog._fog_mask_image.duplicate()
	var target_incremental: Image = territory.fog._fog_current_target_image.duplicate()

	territory.fog._rebuild_current_fog_vision_target()
	territory.fog._rebuild_fog_mask()

	assert_bool(territory.fog._fog_current_target_image.get_data() == target_incremental.get_data()).is_true()
	assert_bool(territory.fog._fog_mask_image.get_data() == incremental.get_data()).override_failure_message(
		"In-place fog mask updates diverged from a full rebuild"
	).is_true()
