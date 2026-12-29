## Feature: ranger-arrows
## Rangers shoot gravity-bound arrows at enemies within 10 tiles that they can
## see. The host owns every launch, hit and point of damage.
extends GdUnitTestSuite

const GAME := preload("res://scenes/game.tscn")
const Order = preload("res://scripts/test_unit.gd").TacticalOrder
const LEFT := GameState.Team.LEFT
const RIGHT := GameState.Team.RIGHT
const TICK := 1.0 / 60.0

var game: Node
var territory: TerritoryManager
var arrows: ArrowVolley
var _port := NetworkManager.DEFAULT_PORT + 620

func before_test() -> void:
	NetworkManager.shutdown()
	GameState.reset_all()
	assert_int(NetworkManager.host(_port)).is_equal(OK)
	_port += 1
	GameState.set_world_settings(64, 24, 33, false)
	game = GAME.instantiate()
	get_tree().root.add_child(game)
	get_tree().current_scene = game
	territory = game.territory_manager
	arrows = game.arrows
	# Tests step the simulation by hand.
	arrows.set_physics_process(false)
	var heights: Array[int] = []
	heights.resize(64)
	heights.fill(12)
	territory.apply_test_terrain_layout(heights, [] as Array[Vector2i], [] as Array[Vector2i])

func after_test() -> void:
	game.free()
	get_tree().current_scene = null
	NetworkManager.shutdown()
	GameState.reset_all()

func _troop(kind: String, team: int, tile: Vector2i, id: int, order: int = Order.DEFEND) -> Node2D:
	game.spawn_unit(
		territory.stand_tile_to_world_position(tile), team, kind, id, game.get_troop_spawn_payload(kind)
	)
	var troop: Node2D = game.get_unit_by_id(id)
	troop.set_physics_process(false)
	# Attack at once, so timings are exact.
	troop.first_swing_delay = 0.0
	troop.position = territory.troop_stand_tile_to_world_position(tile, troop._troop_occupancy_width_tiles)
	troop.issue_tactical_order(order)
	return troop

func _ranger(tile_x: int, order: int = Order.DEFEND, id: int = 1, team: int = LEFT) -> Node2D:
	return _troop("troop_ranger", team, Vector2i(tile_x, 11), id, order)

func _blocks(tiles: Array) -> void:
	var typed: Array[Vector2i] = []
	typed.assign(tiles)
	territory.apply_test_terrain_layout([] as Array[int], [] as Array[Vector2i], typed)

func _step(troops: Array, seconds: float) -> void:
	for _tick in range(roundi(seconds / TICK)):
		for troop in troops:
			if is_instance_valid(troop) and troop.is_alive():
				troop._physics_process(TICK)
		arrows._physics_process(TICK)

# --- Targeting ---

func test_targets_reach_exactly_ten_tiles() -> void:
	var ranger := _ranger(20)
	var enemy := _troop("troop_grunt", RIGHT, Vector2i(30, 11), 2)
	assert_float(ranger.attack_range).is_equal(160.0)
	assert_object(ranger._get_enemy_target()).is_same(enemy)
	enemy.position.x += 1.0
	assert_object(ranger._get_enemy_target()).is_null()

func test_terrain_blocks_line_of_sight_until_it_is_dug_out() -> void:
	var ranger := _ranger(20)
	var enemy := _troop("troop_grunt", RIGHT, Vector2i(26, 11), 2)
	var wall := [Vector2i(23, 11), Vector2i(23, 10), Vector2i(23, 9)]
	_blocks(wall)
	assert_object(ranger._get_enemy_target()).is_null()
	for tile in wall:
		territory.destroy_tile(tile)
	assert_object(ranger._get_enemy_target()).is_same(enemy)

func test_picks_the_nearest_enemy_it_can_see() -> void:
	var ranger := _ranger(20)
	var hidden := _troop("troop_grunt", RIGHT, Vector2i(17, 11), 2)
	var far := _troop("troop_grunt", RIGHT, Vector2i(28, 11), 3)
	var near := _troop("troop_grunt", RIGHT, Vector2i(25, 11), 4)
	_blocks([Vector2i(18, 11), Vector2i(18, 10), Vector2i(18, 9)])
	assert_object(ranger._get_enemy_target()).is_same(near)
	near.current_health = 0
	assert_object(ranger._get_enemy_target()).is_same(far)
	far.current_health = 0
	assert_bool(hidden.is_alive()).is_true()
	assert_object(ranger._get_enemy_target()).is_null()

func test_holds_fire_when_no_arc_clears_a_low_ceiling() -> void:
	var ranger := _ranger(20)
	_troop("troop_grunt", RIGHT, Vector2i(29, 11), 2)
	assert_object(ranger._get_enemy_target()).is_not_null()
	# Sight stays clear under the ceiling, but the arrow must rise over 8 px.
	var ceiling: Array = []
	for x in range(18, 32):
		ceiling.append(Vector2i(x, 9))
	_blocks(ceiling)
	ranger.arrow_speed = 225.0
	assert_float(territory.find_ground_on_segment(
		ranger._muzzle(), ranger._aim_points(game.get_unit_by_id(2))[0]
	)).is_equal(INF)
	assert_object(ranger._get_enemy_target()).is_null()

func test_lobs_over_an_obstacle_that_blocks_only_the_flat_arc() -> void:
	var ranger := _ranger(20)
	_troop("troop_grunt", RIGHT, Vector2i(30, 11), 2)
	var flat: Vector2 = ranger._find_shot(game.get_unit_by_id(2))
	# Hang a block in the flat arc's path, above the straight line of sight.
	_blocks([Vector2i(25, 10)])
	var lob: Vector2 = ranger._find_shot(game.get_unit_by_id(2))
	assert_float(lob.length()).is_equal_approx(ranger.arrow_speed, 0.5)
	assert_float(lob.y).is_less(flat.y - 50.0)

func test_a_falling_ranger_does_not_shoot() -> void:
	var ranger := _ranger(20)
	_troop("troop_grunt", RIGHT, Vector2i(25, 11), 2)
	ranger.position.y -= 40.0
	assert_object(ranger._get_enemy_target()).is_null()

func test_segment_query_finds_the_first_ground_crossed() -> void:
	_blocks([Vector2i(23, 8)])
	var y := 8.5 * 16.0
	assert_float(territory.find_ground_on_segment(Vector2(320, y), Vector2(420, y))).is_equal_approx(0.48, 0.001)
	assert_float(territory.find_ground_on_segment(Vector2(420, y), Vector2(320, y))).is_equal_approx(0.36, 0.001)
	assert_float(territory.find_ground_on_segment(Vector2(320, y), Vector2(360, y))).is_equal(INF)
	assert_float(territory.find_ground_on_segment(Vector2(370, y), Vector2(300, y))).is_equal(0.0)
	assert_float(territory.find_ground_on_segment(Vector2(376, 0), Vector2(376, 256))).is_equal_approx(0.5, 0.001)

# --- Fog ---

## A two-tile-high tunnel under the surface, open to neither team's vision.
func _fogged_tunnel() -> void:
	GameState.fog_of_war_enabled = true
	territory.fog.set_fog_of_war_enabled(true)
	var carved: Array[Vector2i] = []
	for x in range(18, 36):
		carved.append(Vector2i(x, 15))
		carved.append(Vector2i(x, 16))
	territory.apply_test_terrain_layout([] as Array[int], carved, [] as Array[Vector2i])

## Runs for both teams: the host plays Left, but must also judge what Right sees.
func test_fogged_enemies_are_safe_until_a_teammate_sees_them() -> void:
	_fogged_tunnel()
	for team: int in [LEFT, RIGHT]:
		var ranger := _troop("troop_ranger", team, Vector2i(20, 16), 10 + team)
		var enemy := _troop("troop_grunt", 1 - team, Vector2i(28, 16), 20 + team)
		assert_float(territory.find_ground_on_segment(
			ranger._muzzle(), enemy.get_hit_rect().get_center()
		)).is_equal(INF)
		assert_object(ranger._get_enemy_target()).is_null()
		var scout := _troop("troop_scout", team, Vector2i(26, 16), 30 + team)
		game._invalidate_combat_cache()
		assert_object(ranger._get_enemy_target()).is_same(enemy)
		# Losing sight between acquiring and shooting also stops the shot.
		ranger._target = enemy
		ranger._tracked_ticks = 1
		scout.current_health = 0
		game._invalidate_combat_cache()
		var fired: int = arrows._next_id
		ranger._attack_target()
		assert_int(arrows._next_id).is_equal(fired)
		for troop in [ranger, enemy, scout]:
			troop.free()

func test_a_ranger_sees_for_itself_up_close_and_on_the_surface() -> void:
	_fogged_tunnel()
	var ranger := _troop("troop_ranger", LEFT, Vector2i(20, 16), 1)
	var enemy := _troop("troop_grunt", RIGHT, Vector2i(22, 16), 2)
	assert_object(ranger._get_enemy_target()).is_same(enemy)
	var lookout := _ranger(40, Order.DEFEND, 3)
	var surface_enemy := _troop("troop_grunt", RIGHT, Vector2i(49, 11), 4)
	assert_object(lookout._get_enemy_target()).is_same(surface_enemy)

## The host's per-point check must agree with the fog the player is shown.
func test_visibility_check_matches_the_rendered_fog() -> void:
	_fogged_tunnel()
	_troop("troop_scout", LEFT, Vector2i(26, 16), 1)
	var enemy := _troop("troop_grunt", RIGHT, Vector2i(20, 16), 2)
	territory.fog.set_fog_local_team(LEFT)
	territory.fog.set_current_fog_vision_sources_for_team(LEFT, game.team_vision.get_sources(LEFT))
	var seen := 0
	for step in range(60):
		enemy.position.x = 19 * 16.0 + step * 4.0
		game._invalidate_combat_cache()
		var sample: Vector2 = game.team_vision.get_sample_position(enemy)
		var rendered: float = territory.fog.get_current_fog_visibility_at_world_position(sample, LEFT)
		var checked: float = territory.fog.get_fog_visibility_from_sources(
			sample, territory.fog.normalize_fog_sources(game.team_vision.get_sources(LEFT))
		)
		assert_float(checked).is_equal_approx(rendered, 0.1)
		seen += int(game.team_vision.can_see(LEFT, enemy))
	assert_int(seen).is_between(20, 50)

# --- Flight ---

func test_arrow_follows_a_gravity_arc_and_hits_its_target() -> void:
	var ranger := _ranger(20)
	var enemy := _troop("troop_grunt", RIGHT, Vector2i(30, 11), 2)
	var launches: Array = []
	arrows.arrow_launched.connect(func(_id: int, _team: int, from: Vector2, launch: Vector2) -> void:
		launches.append([from, launch]))
	_step([ranger], 2 * TICK)
	assert_int(launches.size()).is_equal(1)
	var origin: Vector2 = launches[0][0]
	var velocity: Vector2 = launches[0][1]
	assert_float(velocity.length()).is_equal_approx(ranger.arrow_speed, 0.5)
	assert_float(velocity.y).is_less(0.0)
	var highest := origin.y
	var elapsed := TICK
	while arrows.get_flying_count() == 1:
		var expected := origin + velocity * elapsed + Vector2(0, 0.5 * ranger.arrow_gravity * elapsed * elapsed)
		assert_vector(arrows.get_flying_tips()[0]).is_equal_approx(expected, Vector2(0.01, 0.01))
		highest = minf(highest, arrows.get_flying_tips()[0].y)
		assert_int(enemy.current_health).is_equal(enemy.max_health)
		arrows._physics_process(TICK)
		elapsed += TICK
	assert_float(origin.y - highest).is_greater(6.0)
	assert_int(enemy.current_health).is_equal(enemy.max_health - maxi(1, ranger.damage - enemy.defense))

func test_arrow_stops_on_terrain_without_changing_it() -> void:
	var enemy := _troop("troop_grunt", RIGHT, Vector2i(26, 11), 2)
	_blocks([Vector2i(23, 11), Vector2i(23, 10), Vector2i(23, 9)])
	var health: int = territory.get_tile_health(Vector2i(23, 10))
	var landings: Array = []
	arrows.arrow_landed.connect(func(_id: int, landing: Vector2, hit_terrain: bool) -> void:
		landings.append([landing, hit_terrain]))
	assert_bool(arrows.fire(LEFT, 5, Vector2(328, 172), Vector2(268, 0), 300.0)).is_true()
	_step([], 0.5)
	assert_int(landings.size()).is_equal(1)
	assert_float(landings[0][0].x).is_equal_approx(23 * 16.0, 0.01)
	assert_bool(landings[0][1]).is_true()
	assert_bool(territory.has_ground_at_tile(Vector2i(23, 10))).is_true()
	assert_int(territory.get_tile_health(Vector2i(23, 10))).is_equal(health)
	assert_int(enemy.current_health).is_equal(enemy.max_health)
	_step([], arrows.stuck_sec)
	assert_int(arrows._arrows.size()).is_equal(0)

func test_arrow_passes_friends_and_hits_only_the_first_enemy() -> void:
	var friend := _troop("troop_brute", LEFT, Vector2i(22, 11), 2)
	var first := _troop("troop_grunt", RIGHT, Vector2i(25, 11), 3)
	var second := _troop("troop_grunt", RIGHT, Vector2i(26, 11), 4)
	assert_bool(arrows.fire(LEFT, 3, Vector2(328, 180), Vector2(400, 0), 1.0)).is_true()
	_step([], 1.0)
	assert_int(friend.current_health).is_equal(friend.max_health)
	assert_int(first.current_health).is_less(first.max_health)
	assert_int(second.current_health).is_equal(second.max_health)

func test_one_long_tick_cannot_skip_over_an_enemy() -> void:
	var enemy := _troop("troop_grunt", RIGHT, Vector2i(25, 11), 2)
	arrows.fire(LEFT, 3, Vector2(328, 184), Vector2(400, 0), 1.0)
	arrows._physics_process(0.5)
	assert_int(enemy.current_health).is_less(enemy.max_health)

func test_shots_lead_a_walking_enemy() -> void:
	for direction: int in [LEFT, RIGHT]:
		var ranger := _ranger(20 if direction == RIGHT else 35, Order.DEFEND, 10 + direction, 1 - direction)
		var walker := _troop("troop_grunt", direction, Vector2i(29 if direction == RIGHT else 26, 11), 20 + direction, Order.ADVANCE)
		_step([ranger, walker], 0.9)
		assert_int(walker.current_health).override_failure_message(
			"The first arrow missed a walking enemy of team %d" % direction
		).is_less(walker.max_health)
		ranger.free()
		walker.free()
		arrows.clear()

# --- Orders ---

func test_advance_stops_at_range_and_resumes_after_the_kill() -> void:
	var ranger := _ranger(20, Order.ADVANCE)
	var enemy := _troop("troop_grunt", RIGHT, Vector2i(33, 11), 2)
	_step([ranger], 4.0)
	var gap: float = enemy.position.x - ranger.position.x
	assert_float(gap).is_between(150.0, 160.0)
	assert_int(enemy.current_health).is_less(enemy.max_health)
	enemy.current_health = 0
	var held_x := ranger.position.x
	_step([ranger], 0.5)
	assert_float(ranger.position.x).is_greater(held_x)

func test_defend_shoots_at_full_range_without_leaving_its_post() -> void:
	var ranger := _ranger(20)
	var enemy := _troop("troop_grunt", RIGHT, Vector2i(29, 11), 2)
	var post := ranger.position
	_step([ranger], 1.0)
	assert_vector(ranger.position).is_equal(post)
	assert_int(enemy.current_health).is_less(enemy.max_health)

func test_retreat_never_shoots() -> void:
	var ranger := _ranger(20, Order.RETREAT)
	_troop("troop_grunt", RIGHT, Vector2i(21, 11), 2)
	var start_x := ranger.position.x
	_step([ranger], 1.5)
	assert_int(arrows._next_id).is_equal(1)
	assert_float(ranger.position.x).is_less(start_x)

func test_retreat_order_interrupts_an_engaged_ranger() -> void:
	var ranger := _ranger(20)
	_troop("troop_grunt", RIGHT, Vector2i(28, 11), 2)
	_step([ranger], 0.1)
	assert_int(arrows._next_id).is_equal(2)
	ranger.issue_tactical_order(Order.RETREAT)
	_step([ranger], 1.5)
	assert_int(arrows._next_id).is_equal(2)

func test_move_is_not_pinned_by_distant_enemies() -> void:
	var ranger := _ranger(20)
	_troop("troop_grunt", RIGHT, Vector2i(28, 11), 2)
	ranger.issue_tactical_order(Order.MOVE, Vector2i(16, 11))
	_step([ranger], 1.0)
	assert_int(arrows._next_id).is_equal(1)
	assert_float(ranger.position.x).is_less(20 * 16.0)

func test_advance_shoots_troops_first_then_the_hall() -> void:
	var hall: Node = game.halls[LEFT]
	var hall_edge: float = hall.attack_rect.end.x
	var ranger := _ranger(int(hall_edge / 16.0) + 9, Order.ADVANCE, 1, RIGHT)
	var defender := _troop("troop_grunt", LEFT, Vector2i(int(hall_edge / 16.0) + 3, 11), 2)
	assert_object(ranger._get_enemy_target()).is_same(defender)
	defender.free()
	assert_object(ranger._get_enemy_target()).is_same(hall)
	_step([ranger], 1.0)
	assert_int(hall.current_health).is_equal(hall.max_health - ranger.damage)
	ranger.issue_tactical_order(Order.DEFEND)
	assert_object(ranger._get_enemy_target()).is_null()

func test_arrow_ignores_the_friendly_hall() -> void:
	var hall: Node = game.halls[LEFT]
	var start := Vector2(hall.attack_rect.position.x - 8.0, hall.attack_rect.get_center().y)
	arrows.fire(LEFT, 5, start, Vector2(268, 0), 1.0)
	_step([], 0.4)
	assert_int(arrows.get_flying_count()).is_equal(1)
	assert_float(arrows.get_flying_tips()[0].x).is_greater(hall.attack_rect.end.x)
	assert_int(hall.current_health).is_equal(hall.max_health)

# --- Match lifecycle ---

func test_finishing_the_match_removes_arrows_in_flight() -> void:
	var enemy := _troop("troop_grunt", RIGHT, Vector2i(25, 11), 2)
	arrows.fire(LEFT, 5, Vector2(328, 184), Vector2(268, 0), 1.0)
	game.halls[RIGHT].take_damage_from(LEFT, 100000)
	game._physics_process(TICK)
	assert_bool(GameState.is_match_finished()).is_true()
	assert_int(arrows.get_flying_count()).is_equal(0)
	_step([], 1.0)
	assert_int(enemy.current_health).is_equal(enemy.max_health)
	assert_bool(arrows.fire(LEFT, 5, Vector2(328, 184), Vector2(268, 0), 1.0)).is_false()

func test_arrows_felling_both_halls_in_one_tick_draw() -> void:
	for team in [LEFT, RIGHT]:
		var hall: Node = game.halls[team]
		hall.current_health = 1
		var center: Vector2 = hall.attack_rect.get_center()
		arrows.fire(1 - team, 5, center - Vector2(0, 30), Vector2(0, 1200), 1.0)
	arrows._physics_process(TICK * 2)
	assert_bool(GameState.is_match_active()).is_true()
	game._physics_process(TICK)
	assert_bool(GameState.is_match_finished()).is_true()
	assert_int(GameState.match_winner_team).is_equal(GameState.Team.NONE)

# --- Cost ---

func test_arrows_are_capped_and_reused() -> void:
	arrows.max_arrows = 4
	for _i in range(4):
		assert_bool(arrows.fire(LEFT, 1, Vector2(328, 100), Vector2(0, -50), 300.0)).is_true()
	assert_bool(arrows.fire(LEFT, 1, Vector2(328, 100), Vector2(0, -50), 300.0)).is_false()
	arrows.clear()
	assert_int(arrows._spare.size()).is_equal(4)
	assert_bool(arrows.fire(LEFT, 1, Vector2(328, 100), Vector2(0, -50), 300.0)).is_true()
	assert_int(arrows._spare.size()).is_equal(3)

func test_client_replay_shows_the_arrow_without_dealing_damage() -> void:
	var enemy := _troop("troop_grunt", RIGHT, Vector2i(25, 11), 2)
	arrows._receive_launch(7, LEFT, Vector2(328, 184), Vector2(268, 0), 1.0, 0)
	arrows._physics_process(TICK)
	assert_int(arrows.get_flying_count()).is_equal(1)
	arrows._receive_landing(7, Vector2(400, 184), false)
	assert_int(arrows.get_flying_count()).is_equal(0)
	assert_int(enemy.current_health).is_equal(enemy.max_health)
	arrows._receive_state([[9, RIGHT, Vector2(328, 100), Vector2(100, 0), 300.0, 0.5]])
	assert_vector(arrows.get_flying_tips()[0]).is_equal_approx(Vector2(378, 137.5), Vector2(0.01, 0.01))
