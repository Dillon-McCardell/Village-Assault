## Feature: terrain-changes
## Every change to the ground takes one path: what remembers it is told, and the other
## player's copy ends up the same, whether it hears each change or gets everything at once.
extends GdUnitTestSuite

const TERRAIN_TEST_HARNESS: GDScript = preload("res://scripts/testing/terrain_test_harness.gd")
const LEFT := GameState.Team.LEFT
const RIGHT := GameState.Team.RIGHT
const EVERYONE := GameState.Team.NONE

var _harness: RefCounted = TERRAIN_TEST_HARNESS.new()
var host: TerritoryManager
var _others: Array[TerritoryManager] = []

func before_test() -> void:
	_harness.reset_runtime_state()
	GameState.set_world_settings(48, 24, 31)
	host = _create()

func after_test() -> void:
	for territory in _others:
		territory.free()
	_others.clear()
	host.free()
	get_tree().current_scene = null
	_harness.reset_runtime_state()

func _create() -> TerritoryManager:
	var territory: TerritoryManager = _harness.create_manager()
	_harness.mount_manager(territory)
	territory.set_process(false)
	return territory

func _create_client() -> TerritoryManager:
	var territory := _create()
	_others.append(territory)
	return territory

func _change_at_random(rng: RandomNumberGenerator, territory: TerritoryManager, times: int) -> void:
	for _i in range(times):
		var x := rng.randi_range(1, 46)
		var tile := Vector2i(x, territory.get_surface_tile_y_at_x(x * 16.0) + rng.randi_range(-1, 6))
		var gold := territory.get_gold_tiles().keys()
		match rng.randi_range(0, 6):
			0, 1:
				# Half of these leave the tile standing, partly dug.
				territory.apply_tile_damage(tile, rng.randi_range(1, 2), Vector2i(rng.randi_range(-1, 1), -1))
				territory.reveal_ore_from_exposed_tile(tile, rng.randi_range(LEFT, RIGHT))
			2:
				if not gold.is_empty():
					territory.apply_ore_damage(gold[rng.randi() % gold.size()], [40, 1000][rng.randi() % 2], Vector2i.RIGHT)
			3, 4:
				territory.place_ladder(tile)
			5:
				var ladders := territory.get_ladder_tiles()
				if ladders.size() > 5:
					territory.remove_ladders([ladders[rng.randi() % ladders.size()]] as Array[Vector2i])
			6:
				territory.fog.reveal_fog_circle_for_team(rng.randi_range(LEFT, RIGHT), tile)

func _assert_same_ground(client: TerritoryManager, team: int) -> void:
	for layer in [host.TERRAIN_LAYER, host.RESOURCE_LAYER, host.UNDERGROUND_LAYER, host.LADDER_LAYER]:
		var cells := host.tile_map.get_used_cells(layer)
		assert_array(client.tile_map.get_used_cells(layer)).contains_exactly_in_any_order(cells)
	var expected := host.get_state(team)
	var actual := client.get_state(team)
	assert_array(expected.keys()).is_equal(actual.keys())
	for key: String in expected:
		if key == "ladders":
			assert_array(actual[key]).contains_exactly_in_any_order(expected[key])
		else:
			assert_bool(actual[key] == expected[key]).override_failure_message("%s differs" % key).is_true()

func test_a_client_that_hears_every_change_matches_the_host() -> void:
	var client := _create_client()
	host.changed.connect(func(changes: Dictionary, team: int) -> void:
		if team == EVERYONE or team == RIGHT:
			# Through bytes, as it goes over the network.
			client.apply_changes(bytes_to_var(var_to_bytes(changes)))
	)
	var rng := RandomNumberGenerator.new()
	rng.seed = 8
	_change_at_random(rng, host, 300)
	assert_int(host.get_state(RIGHT)["used_up_ore"].size()).is_greater(3)
	assert_int(host.get_state(RIGHT)["ladders"].size()).is_greater(3)
	assert_int(host.get_dig_marks().size()).is_greater(3)
	_assert_same_ground(client, RIGHT)

## A returning client has either a fresh map, or its own from before with changes missed.
func test_one_full_state_brings_a_returning_client_up_to_date() -> void:
	var fresh := _create_client()
	var stale := _create_client()
	var listener := func(changes: Dictionary, team: int) -> void:
		if team != LEFT:
			stale.apply_changes(changes)
	host.changed.connect(listener)
	var rng := RandomNumberGenerator.new()
	rng.seed = 9
	_change_at_random(rng, host, 150)
	host.changed.disconnect(listener)
	_change_at_random(rng, host, 150)

	for client: TerritoryManager in [fresh, stale]:
		# Old hits show as marks, but nobody sees them land again.
		client.tile_hit.connect(func(_tile: Vector2i, _from: Vector2i, _left: float) -> void: fail("replayed a hit"))
		client.apply_changes(bytes_to_var(var_to_bytes(host.get_state(RIGHT))))
		_assert_same_ground(client, RIGHT)
		assert_bool(client.get_state(LEFT)["fog"] == host.get_state(LEFT)["fog"]).is_false()

## Digging and using up ore once kept separate lists of what to update, and drifted apart.
func test_digging_and_using_up_ore_update_the_same_things() -> void:
	var states: Array = []
	for use_up in [false, true]:
		var territory := _create_client()
		var heights: Array[int] = []
		heights.resize(48)
		heights.fill(8)
		territory.apply_test_terrain_layout(heights, [Vector2i(20, 8), Vector2i(20, 9)] as Array[Vector2i], [])
		var tile := Vector2i(21, 9)
		if use_up:
			territory.place_test_ore(tile)
			territory.reveal_ore_tiles_for_team(LEFT, [tile])
		# Builds the caches that must notice the change.
		territory.find_miner_path(Vector2i(20, 9), [Vector2i(20, 9)] as Array[Vector2i])
		territory.fog.set_fog_local_team(LEFT)
		territory.fog.reveal_fog_circle_for_team(LEFT, Vector2i(20, 9))
		if use_up:
			territory.apply_ore_damage(tile, 1000)
		else:
			territory.apply_tile_damage(tile, 1000)
		states.append([
			territory.is_walkable_air_tile(tile),
			territory.get_gold_tiles().has(tile),
			territory.is_ore_revealed_to_team(tile, LEFT),
			territory.find_miner_path(Vector2i(20, 9), [tile] as Array[Vector2i]),
			territory.fog.reveal_fog_circle_for_team(LEFT, Vector2i(20, 9)).has(tile),
		])
	assert_array(states[1]).is_equal(states[0])
	assert_array(states[0]).is_equal([true, false, false, [Vector2i(20, 9), Vector2i(21, 9)] as Array[Vector2i], true])

func test_only_the_team_that_explored_is_told() -> void:
	var told: Array = []
	host.changed.connect(func(changes: Dictionary, team: int) -> void: told.append([changes.keys(), team]))
	var tile := Vector2i(20, host.get_surface_tile_y_at_x(320.0))
	host.destroy_tile(tile)
	host.destroy_tile(tile + Vector2i.DOWN)
	host.fog.reveal_fog_circle_for_team(RIGHT, tile + Vector2i.DOWN)
	assert_array(told).is_equal([[["dug"], EVERYONE], [["dug"], EVERYONE], [["fog"], RIGHT]])
