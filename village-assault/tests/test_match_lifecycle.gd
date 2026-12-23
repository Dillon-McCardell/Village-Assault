## Feature: match-lifecycle
## Host-owned preparation, Hall resolution, post-result freeze, reconnect
## restoration and rematch/lobby transitions.
extends GdUnitTestSuite

const GAME_SCENE: PackedScene = preload("res://scenes/game.tscn")
const Order = preload("res://scripts/test_unit.gd").TacticalOrder
const MinerJobType = preload("res://scripts/game.gd").MinerJobType
const Phase = preload("res://scripts/game_state.gd").MatchPhase
const LEFT := GameState.Team.LEFT
const RIGHT := GameState.Team.RIGHT
const NONE := GameState.Team.NONE

var _port := NetworkManager.DEFAULT_PORT + 600
var _games: Array[Node] = []

func before_test() -> void:
	NetworkManager.stop_auto_reconnect()
	NetworkManager.shutdown()
	GameState.reset_all()
	GameState.set_current_scene("boot_menu")
	get_tree().paused = false
	assert_int(NetworkManager.host(_port)).is_equal(OK)
	_port += 1
	GameState.set_world_settings(64, 24, 33)

func after_test() -> void:
	for game in _games:
		if is_instance_valid(game):
			game.free()
	_games.clear()
	get_tree().current_scene = null
	get_tree().paused = false
	NetworkManager.shutdown()
	GameState.reset_all()

func _start_game() -> Node:
	var game := GAME_SCENE.instantiate()
	game.suppress_scene_changes_for_test = true
	get_tree().root.add_child(game)
	get_tree().current_scene = game
	_games.append(game)
	var heights: Array[int] = []
	heights.resize(64)
	heights.fill(9)
	var no_tiles: Array[Vector2i] = []
	game.territory_manager.apply_test_terrain_layout(heights, no_tiles, no_tiles)
	return game

## Simulates a second seated client that has not reported its scene yet.
func _seat_remote_peer(peer_id: int = 2, team: int = RIGHT) -> void:
	GameState._peer_team[peer_id] = team
	GameState._peer_money[peer_id] = GameState.STARTING_MONEY

func _troop(game: Node, kind: String, team: int, x: int, id: int) -> Node2D:
	var territory: TerritoryManager = game.territory_manager
	game.spawn_unit(territory.stand_tile_to_world_position(Vector2i(x, 8)), team, kind, id, game.get_troop_spawn_payload(kind))
	var troop: Node2D = game.get_unit_by_id(id)
	troop.position = territory.troop_stand_tile_to_world_position(Vector2i(x, 8), troop._troop_occupancy_width_tiles)
	return troop

func _finish(game: Node, destroyed_team: int) -> void:
	game.halls[destroyed_team].take_damage_from(1 - destroyed_team, 5000)
	game._physics_process(0.016)

func _shop_item(game: Node, item_id: String) -> ShopItem:
	var shop: Node = game.get_node("CanvasLayer/UI/ShopMenu")
	for category in shop._shop_data:
		for item in category["items"]:
			if item.id == item_id:
				return item
	return null

# --- Preparation ---

func test_host_alone_starts_immediately_and_waits_for_every_seated_peer() -> void:
	var solo := _start_game()
	assert_int(GameState.match_phase).is_equal(Phase.ACTIVE)
	solo.free()
	_games.clear()

	_seat_remote_peer()
	var game := _start_game()
	assert_int(GameState.match_phase).is_equal(Phase.PREPARING)
	var troop := _troop(game, "troop_grunt", LEFT, 10, 1)
	troop.issue_tactical_order(Order.ADVANCE)
	var start := troop.position
	troop._physics_process(0.5)
	assert_vector(troop.position).is_equal(start)
	assert_bool(game.issue_troop_order_for_units([1], Order.DEFEND)).is_false()

	game._mark_peer_match_ready(2)
	assert_int(GameState.match_phase).is_equal(Phase.ACTIVE)
	troop._physics_process(0.5)
	assert_vector(troop.position).is_not_equal(start)

func test_disconnected_seat_blocks_the_start_until_it_returns() -> void:
	_seat_remote_peer()
	var game := _start_game()
	GameState._on_peer_disconnected(2)
	game._mark_peer_match_ready(2)
	assert_int(GameState.match_phase).is_equal(Phase.PREPARING)

	GameState._inactive_peers.clear()
	_seat_remote_peer(3)
	game._mark_peer_match_ready(3)
	assert_int(GameState.match_phase).is_equal(Phase.ACTIVE)

func test_purchases_are_rejected_before_play_starts() -> void:
	_seat_remote_peer()
	var game := _start_game()
	var shop: Node = game.get_node("CanvasLayer/UI/ShopMenu")
	shop._process_purchase_request(1, _shop_item(game, "troop_grunt"))
	assert_int(GameState.get_money_for_peer(1)).is_equal(GameState.STARTING_MONEY)
	assert_array(GameState._spawn_queue).is_empty()

# --- Resolution ---

func test_one_fallen_hall_resolves_exactly_once_for_the_other_team() -> void:
	var game := _start_game()
	var results: Array[int] = []
	game.match_finished.connect(func(winner: int) -> void: results.append(winner))
	game.halls[RIGHT].take_damage_from(LEFT, 5000)
	# Resolution waits for the tick boundary.
	assert_int(GameState.match_phase).is_equal(Phase.ACTIVE)
	game._physics_process(0.016)
	game.halls[RIGHT].destroyed.emit(RIGHT)
	game._physics_process(0.016)
	game.halls[LEFT].take_damage_from(RIGHT, 5000)
	game._physics_process(0.016)

	assert_int(GameState.match_phase).is_equal(Phase.FINISHED)
	assert_int(GameState.match_winner_team).is_equal(LEFT)
	assert_array(results).contains_exactly([LEFT])
	assert_int(game.halls[LEFT].current_health).is_equal(game.halls[LEFT].max_health)

func test_both_halls_falling_in_one_tick_is_a_draw() -> void:
	var game := _start_game()
	var results: Array[int] = []
	game.match_finished.connect(func(winner: int) -> void: results.append(winner))
	game.halls[LEFT].take_damage_from(RIGHT, 5000)
	game.halls[RIGHT].take_damage_from(LEFT, 5000)
	game._physics_process(0.016)

	assert_int(GameState.match_phase).is_equal(Phase.FINISHED)
	assert_int(GameState.match_winner_team).is_equal(NONE)
	assert_array(results).contains_exactly([NONE])
	assert_str(game.get_local_match_outcome()).is_equal("draw")

func test_result_is_shown_from_the_local_perspective() -> void:
	var game := _start_game()
	assert_int(GameState.local_team).is_equal(LEFT)
	_finish(game, RIGHT)
	assert_str(game.get_local_match_outcome()).is_equal("victory")
	assert_bool(game._result_panel.is_result_visible()).is_true()
	assert_str(game._result_panel.get_title_text()).is_equal("Victory")

	# A client seated on the losing side sees Defeat for the same result.
	GameState.local_team = RIGHT
	game._on_match_state_updated(GameState.match_phase, GameState.match_winner_team)
	assert_str(game.get_local_match_outcome()).is_equal("defeat")
	assert_str(game._result_panel.get_title_text()).is_equal("Defeat")

# --- Post-result freeze ---

func test_finished_match_freezes_simulation_and_rejects_late_requests() -> void:
	var game := _start_game()
	var attacker := _troop(game, "troop_grunt", LEFT, 20, 1)
	var defender := _troop(game, "troop_grunt", RIGHT, 21, 2)
	var miner := _troop(game, "troop_miner", LEFT, 12, 3)
	var dig_tile := Vector2i(12, 9)
	var dig_order: Array[Vector2i] = [dig_tile]
	miner.set_miner_job(game._build_dig_job(3, dig_order, false))
	attacker.issue_tactical_order(Order.ADVANCE)
	GameState.enqueue_spawn({"peer_id": 1, "item_id": "troop_grunt", "team": LEFT, "price": 10})
	_finish(game, RIGHT)

	assert_array(GameState._spawn_queue).is_empty()
	var attacker_start := attacker.position
	var defender_health: int = defender.current_health
	for _i in range(20):
		attacker._physics_process(0.1)
		miner._physics_process(0.1)
		game._physics_process(0.1)
	assert_vector(attacker.position).is_equal(attacker_start)
	assert_int(defender.current_health).is_equal(defender_health)
	assert_bool(game.territory_manager.has_ground_at_tile(dig_tile)).is_true()

	var money := GameState.get_money_for_peer(1)
	game.get_node("CanvasLayer/UI/ShopMenu")._process_purchase_request(1, _shop_item(game, "troop_grunt"))
	assert_int(GameState.get_money_for_peer(1)).is_equal(money)
	assert_array(GameState._spawn_queue).is_empty()
	assert_bool(game._apply_troop_order_request([1], Order.RETREAT, Vector2i.ZERO, LEFT)).is_false()
	var job_order: Array[Vector2i] = [Vector2i(13, 9)]
	assert_bool(game._apply_miner_group_job_request([3], MinerJobType.DIG, job_order, false, LEFT).is_empty()).is_true()
	var left_health: int = game.halls[LEFT].current_health
	game.halls[LEFT].take_damage_from(RIGHT, 100)
	assert_int(game.halls[LEFT].current_health).is_equal(left_health)
	assert_bool(game._apply_pause_request(1, true)).is_false()

func test_free_test_spawns_require_an_explicit_test_session() -> void:
	var game := _start_game()
	assert_bool(game.spawn_button.visible).is_false()
	var units_before: int = game.units_root.get_child_count()
	game.request_spawn_test_unit()
	assert_int(game.units_root.get_child_count()).is_equal(units_before)

	game.test_spawns_enabled = true
	game.request_spawn_test_unit()
	assert_int(game.units_root.get_child_count()).is_equal(units_before + 1)

	_finish(game, RIGHT)
	game.request_spawn_test_unit()
	assert_int(game.units_root.get_child_count()).is_equal(units_before + 1)

# --- Reconnect and unpause never revive a result ---

func test_restore_and_unpause_never_revive_a_finished_match() -> void:
	var game := _start_game()
	var troop := _troop(game, "troop_grunt", LEFT, 20, 1)
	troop.issue_tactical_order(Order.ADVANCE)
	_finish(game, RIGHT)

	assert_bool(GameState.set_match_state(Phase.ACTIVE)).is_false()
	game._restore_session_pause(false, 0)
	game._set_paused(false)
	game._mark_peer_match_ready(1)
	var start := troop.position
	troop._physics_process(0.5)
	assert_int(GameState.match_phase).is_equal(Phase.FINISHED)
	assert_vector(troop.position).is_equal(start)
	assert_bool(game._result_panel.is_result_visible()).is_true()

func test_client_applies_a_restored_result_from_the_host_snapshot() -> void:
	var game := _start_game()
	game.halls[LEFT]._receive_health(0, 1000)
	GameState._receive_match_state(Phase.FINISHED, RIGHT)
	GameState._receive_rematch_votes([RIGHT])

	assert_int(game.halls[LEFT].current_health).is_equal(0)
	assert_str(game.get_local_match_outcome()).is_equal("defeat")
	assert_bool(game._result_panel.is_result_visible()).is_true()
	assert_array(GameState.get_rematch_vote_teams()).contains_exactly([RIGHT])
	# With the opponent connected, the restored vote is surfaced to the player.
	game._result_panel.set_controls_enabled(true, true)
	assert_str(game._result_panel.get_vote_text()).contains("opponent wants a rematch")
	assert_bool(game._result_panel.get_rematch_button().disabled).is_false()

# --- Rematch and lobby ---

func test_mutual_rematch_resets_the_economy_and_starts_a_fresh_match() -> void:
	_seat_remote_peer()
	var game := _start_game()
	game._mark_peer_match_ready(2)
	_troop(game, "troop_grunt", LEFT, 20, 1)
	GameState.set_money_for_peer(1, 37)
	GameState._peer_money[2] = 210
	GameState.enqueue_spawn({"peer_id": 1, "item_id": "troop_grunt", "team": LEFT, "price": 10})
	_finish(game, LEFT)
	assert_str(game.get_local_match_outcome()).is_equal("defeat")

	assert_bool(game._apply_rematch_request(1)).is_false()
	assert_str(game.last_requested_scene_change).is_empty()
	assert_bool(game._apply_rematch_request(1)).is_false()
	assert_array(GameState.get_rematch_vote_teams()).contains_exactly([LEFT])
	assert_bool(game._apply_rematch_request(2)).is_true()
	assert_str(game.last_requested_scene_change).is_equal(game.GAME_SCENE_PATH)
	assert_str(GameState._pending_client_scene_reload).is_equal(game.GAME_SCENE_PATH)

	# The host's next scene load is the fresh match.
	game.free()
	_games.clear()
	var next := _start_game()
	assert_str(GameState._pending_client_scene_reload).is_empty()
	assert_int(GameState.match_phase).is_equal(Phase.PREPARING)
	assert_int(GameState.get_money_for_peer(1)).is_equal(GameState.STARTING_MONEY)
	assert_int(GameState.get_money_for_peer(2)).is_equal(GameState.STARTING_MONEY)
	assert_array(GameState.get_rematch_vote_teams()).is_empty()
	assert_array(GameState._spawn_queue).is_empty()
	assert_int(next.units_root.get_child_count()).is_equal(0)
	assert_int(next.halls[LEFT].current_health).is_equal(next.halls[LEFT].max_health)
	assert_bool(next._result_panel.is_result_visible()).is_false()
	next._mark_peer_match_ready(2)
	assert_int(GameState.match_phase).is_equal(Phase.ACTIVE)

func test_rematch_vote_of_a_departed_player_is_cleared_and_must_be_recast() -> void:
	_seat_remote_peer()
	var game := _start_game()
	game._mark_peer_match_ready(2)
	_finish(game, RIGHT)
	assert_bool(game._apply_rematch_request(2)).is_false()
	GameState._on_peer_disconnected(2)
	assert_array(GameState.get_rematch_vote_teams()).is_empty()

	# The waiting host keeps its vote, but no rematch starts without the opponent.
	assert_bool(game._apply_rematch_request(1)).is_false()
	assert_array(GameState.get_rematch_vote_teams()).contains_exactly([LEFT])
	assert_str(game.last_requested_scene_change).is_empty()
	assert_bool(game._result_panel.get_rematch_button().disabled).is_true()
	assert_bool(game._result_panel.get_lobby_button().disabled).is_false()

func test_either_seat_can_return_the_session_to_the_lobby() -> void:
	_seat_remote_peer()
	var game := _start_game()
	game._mark_peer_match_ready(2)
	assert_bool(game._apply_return_to_lobby_request(2)).is_false()
	_finish(game, RIGHT)
	assert_bool(game._apply_return_to_lobby_request(99)).is_false()
	assert_bool(game._apply_return_to_lobby_request(2)).is_true()
	assert_str(game.last_requested_scene_change).is_equal(game.LOBBY_SCENE_PATH)
	assert_int(GameState.match_phase).is_equal(Phase.PREPARING)
