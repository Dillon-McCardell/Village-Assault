extends GdUnitTestSuite

const GAME := preload("res://scenes/game.tscn")
const Order = preload("res://scripts/test_unit.gd").TacticalOrder
const LEFT := GameState.Team.LEFT
const RIGHT := GameState.Team.RIGHT

var game: Node
var territory: TerritoryManager
var _port := 16100

func before_test() -> void:
	NetworkManager.shutdown()
	GameState.reset_all()
	assert_int(NetworkManager.host(_port)).is_equal(OK)
	_port += 1
	GameState.set_world_settings(64, 24, 33)
	game = GAME.instantiate()
	get_tree().root.add_child(game)
	get_tree().current_scene = game
	territory = game.territory_manager
	var heights: Array[int] = []
	heights.resize(64)
	heights.fill(9)
	territory.apply_test_terrain_layout(heights, [], [])

func after_test() -> void:
	game.free()
	get_tree().current_scene = null
	NetworkManager.shutdown()
	GameState.reset_all()

func _troop(kind: String, team: int, x: int, id: int = 1) -> Node2D:
	var feet := territory.stand_tile_to_world_position(Vector2i(x, 8))
	game.spawn_unit(feet, team, kind, id, game.get_troop_spawn_payload(kind))
	var troop: Node2D = game.get_unit_by_id(id)
	# Attack at once, so timings are exact.
	troop.first_swing_delay = 0.0
	troop.position = territory.troop_stand_tile_to_world_position(
		Vector2i(x, 8), troop._troop_occupancy_width_tiles
	)
	return troop

func _land_arrows() -> void:
	for tick in range(120):
		game.arrows._physics_process(1.0 / 60.0)

func test_halls_follow_the_flat_pads_without_blocking_spawns_and_retreat() -> void:
	assert_int(game.halls.size()).is_equal(2)
	for team in [LEFT, RIGHT]:
		var hall: Node2D = game.halls[team]
		var pad := territory.get_hall_foundation(team)
		assert_int(hall.team).is_equal(team)
		assert_int(hall.current_health).is_equal(1000)
		assert_float(hall.position.y).is_equal(9.0 * territory.tile_size)
		assert_float(hall.position.x).is_equal(territory.tile_to_world_center(pad.get_center()).x)
		for kind in ["troop_grunt", "troop_scout", "troop_miner", "troop_ranger", "troop_brute"]:
			var pos := territory.get_next_spawn_position_for_team(team)
			var id: int = game.units_root.get_child_count() + 1
			game.spawn_unit(pos, team, kind, id, game.get_troop_spawn_payload(kind))
			var troop: Node2D = game.get_unit_by_id(id)
			var width: int = troop._troop_occupancy_width_tiles
			var home := territory.get_base_troop_stand_tile(team, width, troop._troop_occupancy_height_tiles)
			assert_bool(pad.has_point(home + Vector2i.DOWN)).is_true()
			assert_bool(territory.is_world_pos_in_team_territory(troop.position, team)).is_true()
			troop.issue_tactical_order(Order.RETREAT)
			for tick in range(100):
				troop._physics_process(0.05)
			assert_vector(troop.position).is_equal(territory.troop_stand_tile_to_world_position(home, width))
	GameState.set_world_settings(128, 60, 7)
	assert_float(game.halls[RIGHT].position.x).is_equal(territory.get_base_anchor_world(RIGHT).x)

func test_every_troop_footprint_is_covered_by_terrain_clearance() -> void:
	var id := 1
	for kind in game._troop_scenes.keys():
		game.spawn_unit(
			territory.get_next_spawn_position_for_team(LEFT), LEFT, kind, id, game.get_troop_spawn_payload(kind)
		)
		var troop: Node2D = game.get_unit_by_id(id)
		var footprint := Vector2i(troop._troop_occupancy_width_tiles, troop._troop_occupancy_height_tiles)
		assert_bool(TerritoryManager.TROOP_FOOTPRINTS.has(footprint)).override_failure_message(
			"%s footprint %s is missing from TerritoryManager.TROOP_FOOTPRINTS" % [kind, footprint]
		).is_true()
		id += 1

func test_protected_dig_shows_invalid_preview_and_only_neighbor_is_assigned() -> void:
	var miner := _troop("troop_miner", LEFT, 8)
	var protected_tile := territory.get_hall_foundation(LEFT).position
	var adjacent := protected_tile + Vector2i.LEFT
	game.select_troops_by_ids([1])
	game._on_role_action_requested("miner_dig", [1] as Array[int])
	for tile in [protected_tile, adjacent]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.position = game.world_to_screen_position(territory.tile_to_world_center(tile))
		event.pressed = true
		game._input(event)
		event.pressed = false
		game._input(event)
	assert_bool(game.get_current_invalid_mining_tiles().has(protected_tile)).is_true()
	assert_int(territory.tile_map.get_cell_source_id(
		territory.MINING_INVALID_LAYER, protected_tile
	)).is_equal(territory.MINING_OVERLAY_SOURCE)
	var forged: Array[Vector2i] = [protected_tile]
	assert_dict(game._apply_miner_group_job_request([1], game.MinerJobType.DIG, forged, false, LEFT)).is_empty()
	game.confirm_mining_selection()
	assert_array(miner.get_miner_job().dig_tiles).contains_exactly([adjacent])
	for tick in range(100):
		miner._physics_process(0.05)
	assert_bool(territory.has_ground_at_tile(adjacent)).is_false()
	assert_bool(territory.has_ground_at_tile(protected_tile)).is_true()

func test_advance_prioritizes_defender_then_reuses_cooldown_against_hall() -> void:
	var attacker := _troop("troop_grunt", RIGHT, 7)
	var defender := _troop("troop_grunt", LEFT, 7, 2)
	var hall: Node = game.halls[LEFT]
	attacker.issue_tactical_order(Order.ADVANCE)
	attacker._physics_process(0.01)
	assert_int(defender.current_health).is_equal(defender.max_health - attacker.damage)
	assert_int(hall.current_health).is_equal(1000)
	defender.position.x += 64
	attacker._physics_process(0.5)
	assert_int(hall.current_health).is_equal(1000)
	attacker._physics_process(0.51)
	assert_int(hall.current_health).is_equal(999)
	attacker._physics_process(0.1)
	assert_int(hall.current_health).is_equal(999)
	defender.position = attacker.position
	attacker._physics_process(1.0)
	assert_int(defender.current_health).is_equal(defender.max_health - 2)
	assert_int(hall.current_health).is_equal(999)

func test_ranged_attack_requires_range_clear_line_and_supported_stand() -> void:
	var ranger := _troop("troop_ranger", RIGHT, 10)
	var hall: Node = game.halls[LEFT]
	ranger.issue_tactical_order(Order.ADVANCE)
	ranger.attack_range = 55.0
	assert_object(ranger._get_enemy_target()).is_null()
	ranger.attack_range = 56.0
	# A Ranger's bow clears a one-tile wall, so block its view with three.
	var wall: Array[Vector2i] = [Vector2i(8, 8), Vector2i(8, 7), Vector2i(8, 6)]
	territory.apply_test_terrain_layout([], [], wall)
	assert_object(ranger._get_enemy_target()).is_null()
	for tile in wall:
		territory.destroy_tile(tile)
	ranger._physics_process(0.01)
	_land_arrows()
	assert_int(hall.current_health).is_equal(997)
	territory.destroy_tile(Vector2i(10, 9))
	assert_object(ranger._get_enemy_target()).is_null()
	territory.apply_test_terrain_layout([], [Vector2i(5, 10), Vector2i(5, 11)], [])
	ranger.position = territory.stand_tile_to_world_position(Vector2i(5, 11))
	assert_bool(territory.is_troop_standable_tile(Vector2i(5, 11), 1, 2)).is_true()
	ranger._physics_process(1.1)
	_land_arrows()
	assert_int(hall.current_health).is_equal(997)

func test_sealed_tunnel_cannot_attack_either_lower_corner_of_the_hall() -> void:
	var hall: Node = game.halls[LEFT]
	var ranger := _troop("troop_ranger", RIGHT, 10)
	ranger.attack_range = 64
	ranger.issue_tactical_order(Order.ADVANCE)
	for x in [3, 7]:
		territory.apply_test_terrain_layout([], [Vector2i(x, 10), Vector2i(x, 11)], [])
		ranger.position = territory.stand_tile_to_world_position(Vector2i(x, 11))
		assert_object(ranger._get_enemy_target()).is_null()
	assert_int(hall.current_health).is_equal(1000)

func test_only_advancing_combat_troops_can_damage_the_opposing_hall() -> void:
	var brute := _troop("troop_brute", LEFT, 55)
	var right: Node = game.halls[RIGHT]
	brute.issue_tactical_order(Order.ADVANCE)
	brute._physics_process(0.01)
	assert_int(right.current_health).is_equal(1000)
	brute._physics_process(brute.blow_windup)
	# Three times his damage to troops, because he strikes a third as often.
	assert_int(right.current_health).is_equal(982)
	for order in [Order.RETREAT, Order.DEFEND, Order.MOVE]:
		brute.issue_tactical_order(order, Vector2i(50, 8))
		assert_object(brute._get_enemy_target()).is_null()
		brute._physics_process(1.1)
		brute.position = territory.troop_stand_tile_to_world_position(Vector2i(55, 8), 2)
	var miner := _troop("troop_miner", LEFT, 56, 2)
	miner.issue_tactical_order(Order.ADVANCE)
	miner._physics_process(1.1)
	assert_int(right.current_health).is_equal(982)
	assert_int(game.halls[LEFT].current_health).is_equal(1000)

func test_destroyed_event_is_authoritative_and_only_fires_once() -> void:
	var hall: Node = game.halls[LEFT]
	var events: Array[int] = []
	game.village_hall_destroyed.connect(func(team: int) -> void: events.append(team))
	hall.take_damage_from(LEFT, 1000)
	hall.take_damage_from(GameState.Team.NONE, 1000)
	hall.take_damage_from(RIGHT, -1)
	assert_int(hall.current_health).is_equal(1000)
	hall.take_damage_from(RIGHT, 999)
	assert_array(events).is_empty()
	var attacker := _troop("troop_grunt", RIGHT, 7)
	attacker.issue_tactical_order(Order.ADVANCE)
	attacker._physics_process(0.01)
	hall.take_damage_from(RIGHT, 5000)
	assert_array(events).contains_exactly([LEFT])
	assert_int(hall.current_health).is_equal(0)
	assert_bool(hall.is_alive()).is_false()
	assert_object(attacker._get_enemy_target()).is_null()
