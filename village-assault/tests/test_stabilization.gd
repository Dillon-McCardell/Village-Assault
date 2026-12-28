extends GdUnitTestSuite

var _port: int = 15920

func _game(flat: bool = true) -> Node:
	NetworkManager.shutdown()
	GameState.reset_all()
	NetworkManager.host(_port)
	_port += 1
	GameState.set_world_settings(64, 24, 424242)
	var game := preload("res://scenes/game.tscn").instantiate()
	get_tree().root.add_child(game)
	get_tree().current_scene = game
	if flat:
		var heights: Array[int] = []
		heights.resize(64)
		heights.fill(8)
		var territory: TerritoryManager = game.territory_manager
		territory.apply_test_terrain_layout(heights, [], [])
	return game

func _cleanup(game: Node) -> void:
	get_tree().paused = false
	game.free()
	get_tree().current_scene = null
	NetworkManager.shutdown()
	GameState.reset_all()

func test_reconnect_requires_matching_credential_and_preserves_reservation() -> void:
	var game := _game()
	var token := "a".repeat(64)
	GameState._inactive_peers[17] = {"team": 1, "money": 237, "reconnect_token": token}
	assert_bool(NetworkManager.can_admit_token("b".repeat(64))).is_false()
	assert_bool(NetworkManager.can_admit_token(token)).is_true()
	assert_bool(GameState.try_restore_peer(1, "b".repeat(64))).is_false()
	assert_bool(GameState._inactive_peers.has(17)).is_true()
	assert_bool(GameState.try_restore_peer(1, token)).is_true()
	assert_int(GameState.local_money).is_equal(237)
	_cleanup(game)

func test_admission_rejects_extra_players_and_midgame_fresh_join() -> void:
	var game := _game()
	assert_bool(NetworkManager.can_admit_token("a".repeat(64))).is_false()
	GameState.set_current_scene("lobby")
	assert_bool(NetworkManager.can_admit_token("a".repeat(64))).is_true()
	GameState._peer_team[2] = GameState.Team.RIGHT
	assert_bool(NetworkManager.can_admit_token("a".repeat(64))).is_false()
	GameState._assign_team_to_peer(3)
	assert_int(GameState.get_team_for_peer(3)).is_equal(GameState.Team.NONE)
	_cleanup(game)

func test_failed_host_does_not_install_a_peer_or_enter_lobby() -> void:
	NetworkManager.shutdown()
	GameState.reset_all()
	var occupied := ENetMultiplayerPeer.new()
	assert_int(occupied.create_server(15980, 1)).is_equal(OK)
	var menu := preload("res://scenes/boot_menu.tscn").instantiate()
	get_tree().root.add_child(menu)
	get_tree().current_scene = menu
	menu.start_custom_test_host(15980, 64, 20, 42)
	assert_bool(NetworkManager.peer == null).is_true()
	assert_str(GameState.current_scene).is_equal("boot_menu")
	assert_bool(menu.status_label.text.contains("Unable to host")).is_true()
	occupied.close()
	_cleanup(menu)

func test_rejected_paid_spawn_is_refunded_once() -> void:
	var game := _game()
	GameState.set_money_for_peer(1, 90)
	GameState.enqueue_spawn({"peer_id": 1, "team": 0, "item_id": "missing", "price": 10})
	game._process_spawn_queue()
	game._process_spawn_queue()
	assert_int(GameState.local_money).is_equal(100)
	_cleanup(game)

func test_miner_retains_path_and_invalidates_it_on_terrain_and_order_changes() -> void:
	var game := _game()
	var territory: TerritoryManager = game.territory_manager
	game.spawn_unit(territory.stand_tile_to_world_position(Vector2i(5, 7)), 0, "troop_miner", 10, game.get_troop_spawn_payload("troop_miner"))
	var miner: Node = game.get_unit_by_id(10)
	var targets: Array[Vector2i] = [Vector2i(20, 8), Vector2i(21, 8)]
	miner.set_miner_job(game.miner_jobs.make_dig(10, targets, false))
	miner._physics_process(0.016)
	var searches := territory.miner_path_search_count
	for tick in range(60):
		miner._physics_process(0.016)
	assert_int(territory.miner_path_search_count).is_equal(searches)
	territory.destroy_tile(Vector2i(30, 8))
	miner._physics_process(0.016)
	assert_int(territory.miner_path_search_count).is_equal(searches)
	territory.destroy_tile(Vector2i(14, 8))
	miner._physics_process(0.016)
	assert_int(territory.miner_path_search_count).is_greater(searches)
	miner.issue_tactical_order(3)
	assert_array(miner._path_tiles).is_empty()
	assert_int(int(miner.get_miner_job()["job_type"])).is_equal(0)
	_cleanup(game)

func test_idle_miner_does_not_reserialize_unchanged_runtime_every_tick() -> void:
	var game := _game()
	var territory: TerritoryManager = game.territory_manager
	game.spawn_unit(territory.stand_tile_to_world_position(Vector2i(5, 7)), 0, "troop_miner", 10, game.get_troop_spawn_payload("troop_miner"))
	var miner: Node = game.get_unit_by_id(10)
	miner._physics_process(0.016)
	var serializations: int = miner.snapshot_serialization_count
	for tick in range(120):
		miner._physics_process(0.016)
	assert_int(miner.snapshot_serialization_count).is_equal(serializations)
	_cleanup(game)

func test_seeded_normal_spawns_have_valid_footprints() -> void:
	for map_seed_value in [1, 7]:
		var game := _game(false)
		GameState.set_world_settings(64, 24, map_seed_value)
		var territory: TerritoryManager = game.territory_manager
		var identifier := 1
		for item_id in ["troop_grunt", "troop_ranger", "troop_brute", "troop_scout", "troop_miner"]:
			game.spawn_unit(territory.get_next_spawn_position_for_team(0), 0, item_id, identifier, game.get_troop_spawn_payload(item_id))
			var unit: Node = game.get_unit_by_id(identifier)
			assert_vector(territory.get_troop_standable_tile_for_world_position(unit.position, unit._troop_occupancy_width_tiles, unit._troop_occupancy_height_tiles)).is_not_equal(Vector2i(-1, -1))
			identifier += 1
		_cleanup(game)

func test_blocked_harvest_retries_at_bounded_rate_and_resumes_after_opening_route() -> void:
	var game := _game()
	var territory: TerritoryManager = game.territory_manager
	var ore := Vector2i(20, 8)
	territory._gold_tiles[ore] = true
	territory._ore_health[ore] = 100
	for y in range(8):
		territory.tile_map.set_cell(territory.TERRAIN_LAYER, Vector2i(10, y), 0, territory.TILE_DIRT)
	territory._invalidate_miner_navigation()
	game.spawn_unit(territory.stand_tile_to_world_position(Vector2i(5, 7)), 0, "troop_miner", 10, game.get_troop_spawn_payload("troop_miner"))
	var miner: Node = game.get_unit_by_id(10)
	var targets: Array[Vector2i] = [ore]
	miner.set_miner_job(game.miner_jobs.make_harvest(10, targets))
	for tick in range(120):
		miner._physics_process(1.0 / 60.0)
	assert_int(territory.get_ore_health(ore)).is_equal(100)
	assert_int(territory.miner_path_search_count).is_less_equal(5)
	assert_str(miner.get_passive_status_text()).is_equal("Blocked")
	territory.destroy_tile(Vector2i(10, 7))
	for tick in range(600):
		miner._physics_process(1.0 / 60.0)
		if territory.get_ore_health(ore) < 100:
			break
	assert_int(territory.get_ore_health(ore)).is_less(100)
	assert_float(miner.position.distance_to(territory.stand_tile_to_world_position(Vector2i(19, 7)))).is_less(0.01)
	_cleanup(game)

func test_lobby_reservation_expires_but_match_reservation_does_not() -> void:
	var game := _game()
	GameState._inactive_peers[2] = {"team": 1, "money": 20, "reconnect_token": "a".repeat(64), "disconnect_time": Time.get_ticks_msec() - 61000}
	assert_bool(NetworkManager.can_admit_token("b".repeat(64))).is_false()
	assert_bool(GameState._inactive_peers.has(2)).is_true()
	GameState.set_current_scene("lobby")
	assert_bool(NetworkManager.can_admit_token("b".repeat(64))).is_true()
	assert_bool(GameState._inactive_peers.is_empty()).is_true()
	_cleanup(game)

func test_combat_membership_cache_handles_team_changes_deaths_and_new_spawns() -> void:
	var game := _game()
	var territory: TerritoryManager = game.territory_manager
	var position := territory.troop_stand_tile_to_world_position(Vector2i(5, 7), 1)
	for identifier in range(1, 4):
		game.spawn_unit(position, 1 if identifier == 2 else 0, "troop_grunt", identifier, game.get_troop_spawn_payload("troop_grunt"))
	var troop: Node = game.get_unit_by_id(1)
	var enemy: Node = game.get_unit_by_id(2)
	var friend: Node = game.get_unit_by_id(3)
	assert_object(troop._get_enemy_target()).is_same(enemy)
	enemy.team = 0
	assert_bool(troop._get_enemy_target() == null).is_true()
	friend.team = 1
	assert_object(troop._get_enemy_target()).is_same(friend)
	friend.take_damage(10000)
	assert_bool(troop._get_enemy_target() == null).is_true()
	game.spawn_unit(position, 1, "troop_grunt", 4, game.get_troop_spawn_payload("troop_grunt"))
	assert_object(troop._get_enemy_target()).is_same(game.get_unit_by_id(4))
	_cleanup(game)

func test_miner_replans_mid_climb_without_falling_through_ground() -> void:
	_check_uphill_dig(true)

func test_miner_climbs_to_dig_without_entering_sealed_cave() -> void:
	_check_uphill_dig(false)

func _check_uphill_dig(replan: bool) -> void:
	var game := _game()
	var territory: TerritoryManager = game.territory_manager
	var heights: Array[int] = []
	for x in range(64):
		heights.append(8 if x < 11 else (7 if x < 13 else 6))
	var cave: Array[Vector2i] = [Vector2i(11, 12), Vector2i(11, 13), Vector2i(11, 14)]
	territory.apply_test_terrain_layout(heights, cave, [])
	var start := territory.stand_tile_to_world_position(Vector2i(10, 7))
	game.spawn_unit(start, 0, "troop_miner", 10, game.get_troop_spawn_payload("troop_miner"))
	var miner: Node2D = game.get_unit_by_id(10)
	var targets: Array[Vector2i] = [Vector2i(19, 6), Vector2i(19, 7)]
	game.miner_jobs.assign(10, game.miner_jobs.make_dig(10, targets, false))
	var crossed_step := false
	var entered_ground := false
	for tick in range(600):
		miner._physics_process(1.0 / 60.0)
		game._process_troop_fog_reveal(1.0 / 60.0)
		if not crossed_step and miner.position.x >= 11 * territory.tile_size:
			crossed_step = true
			if replan:
				territory.destroy_tile(Vector2i(26, 6))
		if territory.has_ground_at_tile(territory.world_to_tile(miner.position + Vector2.UP)):
			entered_ground = true
		if territory.get_tile_health(targets[0]) < territory.TILE_HEALTH_DEFAULT:
			break
	assert_bool(crossed_step).is_true()
	assert_bool(entered_ground).is_false()
	assert_bool(territory.is_fog_revealed_to_team(cave[1], GameState.Team.LEFT)).is_false()
	assert_int(territory.get_tile_health(targets[0])).is_less(territory.TILE_HEALTH_DEFAULT)
	_cleanup(game)

func test_miner_switches_from_advance_to_dig_on_a_ledge() -> void:
	var game := _game()
	var territory: TerritoryManager = game.territory_manager
	territory.apply_test_terrain_layout([], [], [Vector2i(11, 7)])
	var start := territory.stand_tile_to_world_position(Vector2i(10, 7))
	game.spawn_unit(start, 0, "troop_miner", 10, game.get_troop_spawn_payload("troop_miner"))
	var miner: Node2D = game.get_unit_by_id(10)
	miner.issue_tactical_order(game.TacticalOrder.ADVANCE)
	for tick in range(90):
		miner._physics_process(1.0 / 60.0)
		if miner.position.x >= 11 * territory.tile_size:
			break
	assert_float(miner.position.x).is_greater_equal(float(11 * territory.tile_size))
	var targets: Array[Vector2i] = [Vector2i(14, 8)]
	game.miner_jobs.assign(10, game.miner_jobs.make_dig(10, targets, false))
	for tick in range(300):
		miner._physics_process(1.0 / 60.0)
		if territory.get_tile_health(targets[0]) < territory.TILE_HEALTH_DEFAULT:
			break
	assert_int(territory.get_tile_health(targets[0])).is_less(territory.TILE_HEALTH_DEFAULT)
	assert_float(miner.position.y).is_equal(start.y)
	_cleanup(game)

func test_working_miner_lands_on_first_floor_after_support_loss_on_long_tick() -> void:
	var game := _game()
	var territory: TerritoryManager = game.territory_manager
	var start := territory.stand_tile_to_world_position(Vector2i(10, 7))
	game.spawn_unit(start, 0, "troop_miner", 10, game.get_troop_spawn_payload("troop_miner"))
	var miner: Node2D = game.get_unit_by_id(10)
	var targets: Array[Vector2i] = [Vector2i(14, 8)]
	game.miner_jobs.assign(10, game.miner_jobs.make_dig(10, targets, false))
	territory.destroy_tile(Vector2i(10, 8))
	territory.destroy_tile(Vector2i(10, 9))
	miner._physics_process(0.5)
	assert_vector(miner.position).is_equal(territory.stand_tile_to_world_position(Vector2i(10, 9)))
	_cleanup(game)

func test_miner_lands_on_bedrock_when_last_dirt_floor_is_mined() -> void:
	var game := _game()
	var territory: TerritoryManager = game.territory_manager
	var floor := Vector2i(12, territory.grid_height - 1)
	var support := floor + Vector2i.UP
	var stand := support + Vector2i.UP
	territory.apply_test_terrain_layout([], [stand], [])
	var start := territory.stand_tile_to_world_position(stand)
	game.spawn_unit(start, 0, "troop_miner", 10, game.get_troop_spawn_payload("troop_miner"))
	var miner: Node2D = game.get_unit_by_id(10)
	var targets: Array[Vector2i] = [support]
	game.miner_jobs.assign(10, game.miner_jobs.make_dig(10, targets, false))
	for tick in range(180):
		miner._physics_process(1.0 / 60.0)
	assert_bool(territory.has_ground_at_tile(support)).is_false()
	assert_vector(miner.position).is_equal(territory.stand_tile_to_world_position(support))
	assert_bool(territory.is_standable_tile(support)).is_true()
	_cleanup(game)
