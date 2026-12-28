## Feature: heavy-blow
## The Brute's attack: a long windup, then one blow that knocks down up to three
## enemies in front of him.
extends GdUnitTestSuite

const GAME := preload("res://scenes/game.tscn")
const Order = preload("res://scripts/test_unit.gd").TacticalOrder
const Phase = preload("res://scripts/test_unit.gd").KnockPhase
const LEFT := GameState.Team.LEFT
const RIGHT := GameState.Team.RIGHT
const TICK := 1.0 / 60.0

var game: Node
var territory: TerritoryManager
var _port := NetworkManager.DEFAULT_PORT + 2100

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
	_set_ground([] as Array[Vector2i])

func after_test() -> void:
	game.free()
	get_tree().current_scene = null
	NetworkManager.shutdown()
	GameState.reset_all()

func _set_ground(dug: Array[Vector2i], solid: Array[Vector2i] = []) -> void:
	var heights: Array[int] = []
	heights.resize(64)
	heights.fill(12)
	territory.apply_test_terrain_layout(heights, dug, solid)

func _troop(kind: String, x: float, id: int, team: int, health: int = 100) -> Node2D:
	game.spawn_unit(Vector2(x, 192), team, kind, id, game.get_troop_spawn_payload(kind))
	var troop: Node2D = game.get_unit_by_id(id)
	troop.set_physics_process(false)
	troop.position = Vector2(x, 192)
	troop.max_health = health
	troop.current_health = health
	troop.first_swing_delay = 0.0
	troop.issue_tactical_order(Order.ADVANCE)
	game._invalidate_combat_cache()
	return troop

func _run(troops: Array, seconds: float) -> void:
	for _tick in range(roundi(seconds / TICK)):
		for troop in troops:
			if is_instance_valid(troop) and troop.is_alive():
				troop._physics_process(TICK)

func _hurt(troops: Array) -> int:
	return troops.filter(func(troop: Node2D) -> bool: return troop.current_health < troop.max_health).size()

func test_the_blow_lands_after_the_windup_and_comes_every_three_seconds() -> void:
	var brute := _troop("troop_brute", 320, 1, LEFT)
	var enemy := _troop("troop_grunt", 340, 2, RIGHT)
	_run([brute], TICK)
	# Both players see the attack begin right away.
	assert_int(brute.attack_count).is_equal(1)
	assert_int(brute.current_status).is_equal(brute.TroopStatus.ENGAGING_ENEMY)
	_run([brute], 0.85)
	assert_int(enemy.current_health).is_equal(100)
	_run([brute], 0.1)
	assert_int(enemy.current_health).is_equal(94)
	assert_int(enemy.knock_phase).is_equal(Phase.FLYING)
	_run([brute], 1.95)
	assert_int(brute.attack_count).is_equal(1)
	_run([brute], 0.2)
	assert_int(brute.attack_count).is_equal(2)

func test_it_hits_the_three_nearest_however_many_there_are() -> void:
	for count in [1, 3, 8, 30]:
		var brute := _troop("troop_brute", 320, 1, LEFT)
		var enemies: Array = []
		for index in range(count):
			enemies.append(_troop("troop_grunt", 327 + (index % 7) * 3, 10 + index, RIGHT))
		_run([brute], 1.0)
		assert_int(_hurt(enemies)).is_equal(mini(count, 3))
		for enemy in enemies:
			assert_bool(enemy.knock_phase == Phase.FLYING).is_equal(enemy.current_health < 100)
			if enemy.current_health < 100:
				assert_float(enemy.position.x).is_less_equal(336.0)
		for troop in enemies + [brute]:
			troop.free()

func test_it_spares_friends_and_whoever_is_behind_him() -> void:
	var brute := _troop("troop_brute", 320, 1, LEFT)
	var ahead := _troop("troop_grunt", 340, 2, RIGHT)
	var others := [_troop("troop_grunt", 300, 3, RIGHT), _troop("troop_grunt", 338, 4, LEFT)]
	_run([brute], 1.0)
	assert_int(ahead.current_health).is_equal(94)
	assert_int(_hurt(others)).is_equal(0)

func test_it_misses_if_everyone_leaves_during_the_windup() -> void:
	var brute := _troop("troop_brute", 320, 1, LEFT)
	var enemy := _troop("troop_grunt", 340, 2, RIGHT)
	_run([brute], 0.5)
	enemy.position.x = 420
	_run([brute], 0.6)
	assert_int(enemy.current_health).is_equal(100)
	assert_int(brute.attack_count).is_equal(1)
	# He has to recover before he can move on.
	assert_float(brute.position.x).is_equal(320.0)
	_run([brute], 0.6)
	assert_float(brute.position.x).is_greater(320.0)

func test_someone_who_steps_in_during_the_windup_is_hit() -> void:
	var brute := _troop("troop_brute", 320, 1, LEFT)
	var first := _troop("troop_grunt", 340, 2, RIGHT)
	var second := _troop("troop_grunt", 420, 3, RIGHT)
	_run([brute], 0.5)
	second.position.x = 344
	_run([brute], 0.5)
	assert_int(_hurt([first, second])).is_equal(2)

func test_it_never_reaches_through_ground() -> void:
	# A block between them at chest height.
	_set_ground([] as Array[Vector2i], [Vector2i(21, 11), Vector2i(21, 10)] as Array[Vector2i])
	var brute := _troop("troop_brute", 320, 1, LEFT)
	brute.attack_range = 60.0
	var enemy := _troop("troop_grunt", 360, 2, RIGHT)
	_run([brute], 1.0)
	assert_int(brute.attack_count).is_equal(1)
	assert_int(enemy.current_health).is_equal(100)

func test_someone_already_down_is_still_hurt() -> void:
	var brute := _troop("troop_brute", 320, 1, LEFT)
	var enemy := _troop("troop_grunt", 340, 2, RIGHT)
	enemy.take_heavy_blow(1, 1.0)
	_run([enemy], 0.5)
	enemy.position.x = 340
	enemy._knock_to = enemy.position
	var remaining: float = enemy._knock_remaining
	_run([brute], 1.0)
	assert_int(enemy.current_health).is_equal(93)
	assert_int(enemy.knock_phase).is_equal(Phase.DOWN)
	assert_float(enemy._knock_remaining).is_equal(remaining)

func test_brutes_hurt_but_never_knock_down_each_other() -> void:
	var fighters := [_troop("troop_brute", 320, 1, LEFT, 30), _troop("troop_brute", 356, 2, RIGHT, 24)]
	for brute in fighters:
		brute.defense = 0
	for _second in range(20):
		_run(fighters, 1.0)
		for brute in fighters:
			if is_instance_valid(brute):
				assert_int(brute.knock_phase).is_equal(Phase.NONE)
	assert_bool(fighters[0].is_alive()).is_true()
	assert_bool(is_instance_valid(fighters[1]) and fighters[1].is_alive()).is_false()

func test_retreating_calls_off_a_blow_that_has_not_landed() -> void:
	var brute := _troop("troop_brute", 480, 1, LEFT)
	var enemy := _troop("troop_grunt", 500, 2, RIGHT)
	_run([brute], 0.5)
	brute.issue_tactical_order(Order.RETREAT)
	_run([brute], 1.0)
	assert_int(enemy.current_health).is_equal(100)
	assert_float(brute.position.x).is_less(480.0)

func test_on_a_ladder_it_hurts_whoever_he_aims_at_but_nobody_gets_past() -> void:
	var dug: Array[Vector2i] = []
	for y in range(12, 20):
		dug.append_array([Vector2i(20, y), Vector2i(21, y)])
	_set_ground(dug)
	for y in range(12, 20):
		territory.place_ladder(Vector2i(20, y))
	var brute := _troop("troop_brute", 336, 1, LEFT)
	var above := _troop("troop_grunt", 328, 2, RIGHT)
	var below := _troop("troop_grunt", 328, 3, RIGHT)
	brute.position = Vector2(336, 272)
	above.position = Vector2(328, 252)
	below.position = Vector2(328, 296)
	_run([brute], 1.0)
	assert_int(above.current_health).is_equal(94)
	assert_int(below.current_health).is_equal(100)
	# He keeps his place instead of falling past the Brute.
	assert_int(above.knock_phase).is_equal(Phase.NONE)
	assert_vector(above.position).is_equal(Vector2(328, 252))

func test_someone_on_the_ledge_beside_a_ladder_is_thrown_back_onto_it() -> void:
	var dug: Array[Vector2i] = []
	for y in range(12, 20):
		dug.append_array([Vector2i(20, y), Vector2i(21, y)])
	_set_ground(dug)
	for y in range(12, 20):
		territory.place_ladder(Vector2i(20, y))
	var brute := _troop("troop_brute", 336, 1, LEFT)
	var enemy := _troop("troop_grunt", 354, 2, RIGHT)
	brute.position.y = 214
	_run([brute], 1.0)
	assert_int(enemy.current_health).is_equal(94)
	_run([enemy], 0.5)
	assert_vector(enemy.position).is_equal_approx(Vector2(384, 192), Vector2(8.1, 0.01))

func test_wide_troops_are_reached_from_their_side() -> void:
	var grunt := _troop("troop_grunt", 320, 1, LEFT)
	var brute := _troop("troop_brute", 340, 2, RIGHT)
	assert_object(grunt._get_enemy_target()).is_same(brute)
	assert_array(game.enemies.find_all_in_range(LEFT, grunt.position, grunt.attack_range)).contains_exactly([brute])
	brute.position.x = 341
	assert_object(grunt._get_enemy_target()).is_null()

func test_enough_grunts_still_beat_a_brute() -> void:
	seed(5)
	for group in [[6, true], [20, false]]:
		var brute := _troop("troop_brute", 320, 1, LEFT, 150)
		var troops: Array = [brute]
		for index in range(group[0]):
			troops.append(_troop("troop_grunt", 370 + index * 6, 10 + index, RIGHT, 10))
			troops[-1].first_swing_delay = 0.5
		_run(troops, 30.0)
		assert_bool(is_instance_valid(brute) and brute.is_alive()).override_failure_message(
			"%d Grunts against a Brute" % group[0]
		).is_equal(group[1])
		for troop in troops:
			if is_instance_valid(troop):
				troop.free()

func test_it_reaches_past_the_edge_he_stands_on() -> void:
	var dug: Array[Vector2i] = []
	for x in range(21, 26):
		dug.append(Vector2i(x, 12))
	_set_ground(dug)
	var brute := _troop("troop_brute", 320, 1, LEFT)
	var enemy := _troop("troop_grunt", 344, 2, RIGHT)
	enemy.position = Vector2(344, 208)
	_run([brute], 1.0)
	assert_int(enemy.current_health).is_equal(94)
