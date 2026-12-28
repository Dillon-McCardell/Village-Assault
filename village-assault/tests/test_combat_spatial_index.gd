## Feature: combat-spatial-index
## Target acquisition uses a per-frame spatial index of enemies. It must pick
## exactly what a full scan would, even when troops move within one frame.
extends GdUnitTestSuite

const GAME := preload("res://scenes/game.tscn")

var _port := NetworkManager.DEFAULT_PORT + 470
var game: Node
var territory: TerritoryManager

func before_test() -> void:
	NetworkManager.shutdown()
	GameState.reset_all()
	assert_int(NetworkManager.host(_port)).is_equal(OK)
	_port += 1
	GameState.set_world_settings(64, 20, 3, false)
	game = GAME.instantiate()
	get_tree().root.add_child(game)
	get_tree().current_scene = game
	territory = game.territory_manager
	var heights: Array[int] = []
	heights.resize(64)
	heights.fill(9)
	territory.apply_test_terrain_layout(heights, [] as Array[Vector2i], [] as Array[Vector2i])

func after_test() -> void:
	game.free()
	get_tree().current_scene = null
	NetworkManager.shutdown()
	GameState.reset_all()

func _spawn(team: int, tile_x: int, unit_id: int) -> Node2D:
	game.spawn_unit(
		territory.stand_tile_to_world_position(Vector2i(tile_x, 8)), team, "troop_grunt", unit_id,
		game.get_troop_spawn_payload("troop_grunt")
	)
	return game.get_unit_by_id(unit_id)

## The behavior before the index: the first live enemy, in group order,
## within range.
func _brute_force(attacker: Node2D) -> Node2D:
	for node in get_tree().get_nodes_in_group("troops"):
		if node == attacker or node.get_team() == attacker.get_team() or not node.is_alive():
			continue
		if attacker.position.distance_to(node.position) <= attacker.attack_range:
			return node
	return null

func test_index_matches_a_full_scan_while_troops_move_and_teleport() -> void:
	var troops: Array = []
	for i in range(12):
		troops.append(_spawn(GameState.Team.LEFT if i % 2 == 0 else GameState.Team.RIGHT, 10 + i * 3, i + 1))
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	# Physics frames never advance in this loop, so every change below must
	# reach the index through the troops' own position notifications.
	for step in range(200):
		var mover: Node2D = troops[rng.randi_range(0, troops.size() - 1)]
		if step % 10 == 0:
			mover.position.x = rng.randf_range(0.0, 63.0 * territory.tile_size)
		else:
			mover.position.x = clampf(mover.position.x + rng.randf_range(-20.0, 20.0), 0.0, 63.0 * territory.tile_size)
		for attacker in troops:
			var expected := _brute_force(attacker)
			var actual: Node2D = game.enemies.find_in_range(attacker.get_team(), attacker.position, attacker.attack_range)
			assert_object(actual).override_failure_message(
				"step %d: unit %d expected %s got %s" % [step, attacker.unit_id, expected, actual]
			).is_same(expected)

func test_index_skips_dead_enemies_and_respects_the_pursuit_radius() -> void:
	var attacker := _spawn(GameState.Team.LEFT, 20, 1)
	var near := _spawn(GameState.Team.RIGHT, 20, 2)
	var also_near := _spawn(GameState.Team.RIGHT, 20, 3)
	assert_object(game.enemies.find_in_range(GameState.Team.LEFT, attacker.position, 12.0)).is_same(near)
	near.current_health = 0
	assert_object(game.enemies.find_in_range(GameState.Team.LEFT, attacker.position, 12.0)).is_same(also_near)
	var far_anchor := attacker.position + Vector2(400, 0)
	assert_object(game.enemies.find_in_range(
		GameState.Team.LEFT, attacker.position, 12.0, far_anchor, 50.0
	)).is_null()
