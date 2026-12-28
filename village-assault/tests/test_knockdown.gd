## Feature: troop-knockdown
## A heavy blow throws a troop back two blocks, onto the ground, and it gets up
## again. test_heavy_blow.gd covers the Brute, who strikes them.
extends GdUnitTestSuite

const GAME := preload("res://scenes/game.tscn")
const Order = preload("res://scripts/test_unit.gd").TacticalOrder
const Phase = preload("res://scripts/test_unit.gd").KnockPhase
const LEFT := GameState.Team.LEFT
const RIGHT := GameState.Team.RIGHT
const TICK := 1.0 / 60.0
const KINDS := ["troop_grunt", "troop_scout", "troop_ranger", "troop_miner"]
const DOWN_SEC := 2.1 # flight, lying down and getting up, with a little to spare

var game: Node
var territory: TerritoryManager
var _port := NetworkManager.DEFAULT_PORT + 1900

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
	_set_ground({})

func after_test() -> void:
	game.free()
	get_tree().current_scene = null
	NetworkManager.shutdown()
	GameState.reset_all()

## Level ground at row 12, except for the given columns.
func _set_ground(columns: Dictionary) -> void:
	var heights: Array[int] = []
	for x in range(64):
		heights.append(columns.get(x, 12))
	territory.apply_test_terrain_layout(heights, [] as Array[Vector2i], [] as Array[Vector2i])

func _troop(kind: String, tile: Vector2i, id: int = 1, team: int = LEFT) -> Node2D:
	game.spawn_unit(territory.stand_tile_to_world_position(tile), team, kind, id, game.get_troop_spawn_payload(kind))
	var troop: Node2D = game.get_unit_by_id(id)
	troop.set_physics_process(false)
	troop.max_health = 100
	troop.current_health = 100
	troop.first_swing_delay = 0.0
	return troop

func _is_inside_ground(troop: Node2D) -> bool:
	var rect: Rect2 = troop.get_hit_rect().grow(-0.1)
	for x in range(floori(rect.position.x / 16.0), floori(rect.end.x / 16.0) + 1):
		for y in range(floori(rect.position.y / 16.0), floori(rect.end.y / 16.0) + 1):
			if x < 0 or x >= territory.grid_width or territory.has_ground_at_tile(Vector2i(x, y)):
				return true
	return false

## Runs the troop, checking all the way that it never enters the ground.
func _run(troop: Node2D, seconds: float, check_ground: bool = true) -> void:
	for tick in range(roundi(seconds / TICK)):
		troop._physics_process(TICK)
		if check_ground and _is_inside_ground(troop):
			assert_bool(true).override_failure_message(
				"%s is inside the ground at %s, tick %d" % [troop.item_id, troop.position, tick]
			).is_false()
			return

func test_every_kind_of_troop_is_thrown_back_two_blocks_and_gets_up() -> void:
	for index in range(KINDS.size()):
		var troop := _troop(KINDS[index], Vector2i(10 + index * 6, 11), index + 1)
		for direction in [1.0, -1.0]:
			var start := troop.position
			troop.take_heavy_blow(3, direction)
			assert_int(troop.knock_phase).is_equal(Phase.FLYING)
			assert_int(troop.get_facing()).is_equal(-int(direction))
			_run(troop, 0.4)
			assert_int(troop.knock_phase).is_equal(Phase.DOWN)
			assert_vector(troop.position).is_equal_approx(start + Vector2(32.0 * direction, 0.0), Vector2(0.01, 0.01))
			# Otherwise it walks back to where it was defending.
			troop.issue_tactical_order(Order.DEFEND)
			_run(troop, 1.0)
			assert_int(troop.knock_phase).is_equal(Phase.RISING)
			_run(troop, 0.6)
			assert_int(troop.knock_phase).is_equal(Phase.NONE)
			# Long enough to be knocked down again.
			troop._knock_recovery = 0.0
		troop.set_process(false)

func test_a_downed_troop_neither_attacks_nor_walks_and_then_keeps_its_order() -> void:
	var troop := _troop("troop_grunt", Vector2i(20, 11))
	var enemy := _troop("troop_grunt", Vector2i(21, 11), 2, RIGHT)
	troop.issue_tactical_order(Order.MOVE, Vector2i(30, 11))
	_run(troop, 0.3)
	enemy.position = troop.position + Vector2(8.0, 0.0)
	troop.take_heavy_blow(1, -1.0)
	enemy.position = territory.stand_tile_to_world_position(Vector2i(18, 11))
	var attacks: int = troop.attack_count
	_run(troop, 0.5)
	var lying: Vector2 = troop.position
	enemy.position = lying + Vector2(4.0, 0.0)
	_run(troop, 1.0)
	assert_vector(troop.position).is_equal(lying)
	assert_int(troop.attack_count).is_equal(attacks)
	enemy.free()
	assert_int(troop.current_order).is_equal(Order.MOVE)
	_run(troop, 10.0)
	assert_vector(troop.position).is_equal_approx(territory.stand_tile_to_world_position(Vector2i(30, 11)), Vector2(0.01, 0.01))

func test_an_order_given_while_down_is_followed_after_getting_up() -> void:
	var troop := _troop("troop_grunt", Vector2i(20, 11))
	troop.take_heavy_blow(1, 1.0)
	_run(troop, 0.6)
	var lying: Vector2 = troop.position
	troop.issue_tactical_order(Order.MOVE, Vector2i(26, 11))
	_run(troop, 0.5)
	assert_vector(troop.position).is_equal(lying)
	_run(troop, 5.0)
	assert_float(troop.position.x).is_equal_approx(26.5 * 16.0, 0.01)

func test_a_wall_stops_him_early() -> void:
	_set_ground({22: 11, 24: 10})
	var troop := _troop("troop_grunt", Vector2i(20, 11))
	troop.take_heavy_blow(1, 1.0)
	_run(troop, 0.5)
	assert_vector(troop.position).is_equal(territory.stand_tile_to_world_position(Vector2i(21, 11)))
	# With his back already against it, he just goes down.
	_run(troop, DOWN_SEC)
	troop._knock_recovery = 0.0
	troop.issue_tactical_order(Order.DEFEND)
	troop.take_heavy_blow(1, 1.0)
	_run(troop, 0.5)
	assert_int(troop.knock_phase).is_equal(Phase.DOWN)
	assert_vector(troop.position).is_equal(territory.stand_tile_to_world_position(Vector2i(21, 11)))

func test_a_wide_troop_fits_wherever_it_lands() -> void:
	_set_ground({24: 10})
	var brute := _troop("troop_brute", Vector2i(20, 11))
	brute.can_be_knocked_down = true
	brute.take_heavy_blow(1, 1.0)
	_run(brute, 0.5)
	assert_vector(brute.position).is_equal(territory.troop_stand_tile_to_world_position(Vector2i(22, 11), 2))

func test_the_edge_of_the_map_stops_him() -> void:
	for side in [-1, 1]:
		for kind in ["troop_grunt", "troop_brute"]:
			var tile := Vector2i(1 if side < 0 else 62, 11)
			var troop := _troop(kind, tile, 1 if kind == "troop_grunt" else 2)
			troop.take_heavy_blow(1, side)
			_run(troop, DOWN_SEC)
			assert_bool(troop.is_queued_for_deletion()).is_false()
			assert_int(troop.knock_phase).is_equal(Phase.NONE)
			troop.free()

func test_past_a_ledge_he_falls_to_the_ground_below() -> void:
	_set_ground({22: 17, 23: 17, 24: 17})
	var troop := _troop("troop_grunt", Vector2i(20, 11))
	troop.take_heavy_blow(1, 1.0)
	_run(troop, 0.4)
	# He isn't down until he lands, however long that takes.
	assert_int(troop.knock_phase).is_equal(Phase.FLYING)
	_run(troop, 0.6)
	assert_int(troop.knock_phase).is_equal(Phase.DOWN)
	assert_vector(troop.position).is_equal(territory.stand_tile_to_world_position(Vector2i(22, 16)))
	_run(troop, 1.6, false)
	assert_int(troop.knock_phase).is_equal(Phase.NONE)

func test_on_a_ladder_he_is_hurt_but_keeps_hold() -> void:
	_set_ground({22: 17})
	for y in range(12, 17):
		assert_bool(territory.place_ladder(Vector2i(22, y))).is_true()
	var troop := _troop("troop_grunt", Vector2i(22, 14))
	# Partway up, and standing on top. Otherwise he'd be thrown past whoever hit him.
	for y in [14.0 * 16.0 + 5.0, 12.0 * 16.0]:
		troop.position = Vector2(22.5 * 16.0, y)
		troop.take_heavy_blow(1, 1.0)
		assert_int(troop.knock_phase).is_equal(Phase.NONE)
		assert_float(troop.position.y).is_equal(y)
	assert_int(troop.current_health).is_equal(98)
	# At the foot of it he stands on the ground like anyone else.
	troop.position = territory.stand_tile_to_world_position(Vector2i(22, 16))
	troop.take_heavy_blow(1, 1.0)
	assert_int(troop.knock_phase).is_equal(Phase.FLYING)

func test_halfway_through_a_step_he_lands_on_solid_ground() -> void:
	# A step up to the right at column 22: the low side is column 21.
	for direction in [1.0, -1.0]:
		for progress in [0.2, 0.5, 0.8]:
			_set_ground({22: 11, 23: 11, 24: 11, 25: 11, 26: 11})
			var troop := _troop("troop_grunt", Vector2i(21, 11))
			troop.position += Vector2(16.0, -16.0) * progress
			troop.take_heavy_blow(1, direction)
			_run(troop, 0.6, false)
			assert_bool(_is_inside_ground(troop)).is_false()
			var tile := territory.world_to_tile(troop.position - Vector2(0.0, 1.0))
			assert_vector(troop.position).is_equal(territory.stand_tile_to_world_position(tile))
			assert_int(tile.y).is_equal(10 if direction > 0.0 else 11)
			assert_bool(tile.x > 22 if direction > 0.0 else tile.x < 21).is_true()
			troop.free()

func test_digging_the_ground_away_drops_him_again() -> void:
	var troop := _troop("troop_grunt", Vector2i(20, 11))
	troop.take_heavy_blow(1, 1.0)
	_run(troop, 0.6)
	_set_ground({22: 15})
	_run(troop, 0.5)
	assert_float(troop.position.y).is_equal(15.0 * 16.0)
	_run(troop, 1.6)
	assert_int(troop.knock_phase).is_equal(Phase.NONE)

func test_a_deadly_blow_just_kills() -> void:
	var troop := _troop("troop_grunt", Vector2i(20, 11))
	troop.current_health = 3
	troop.take_heavy_blow(50, 1.0)
	assert_bool(troop.is_alive()).is_false()
	assert_int(troop.knock_phase).is_equal(Phase.NONE)
	assert_int(game.get_node("Remains").get_count()).is_equal(1)

func test_repeated_blows_cannot_keep_him_down() -> void:
	var troop := _troop("troop_grunt", Vector2i(30, 11))
	var standing := 0.0
	for tick in range(roundi(8.0 / TICK)):
		if tick % 6 == 0:
			troop.take_heavy_blow(1, 1.0)
			troop.current_health = 100
		troop._physics_process(TICK)
		if troop.knock_phase == Phase.NONE:
			standing += TICK
	# Every blow still hurts, but after each knockdown he has time to act.
	assert_float(standing).is_greater(2.5)
	assert_int(troop.hit_count).is_equal(80)

func test_one_blow_can_knock_down_several_who_get_up_on_their_own() -> void:
	var troops: Array[Node2D] = []
	for id in range(1, 5):
		troops.append(_troop("troop_grunt", Vector2i(18 + id, 11), id))
	for troop in troops:
		troop.take_heavy_blow(1, 1.0)
	_run(troops[0], 0.5)
	assert_int(troops[1].knock_phase).is_equal(Phase.FLYING)
	for troop in troops:
		_run(troop, DOWN_SEC)
		assert_int(troop.knock_phase).is_equal(Phase.NONE)

func test_a_busy_miner_is_knocked_down_and_goes_back_to_digging() -> void:
	var miner := _troop("troop_miner", Vector2i(20, 11))
	miner.set_miner_job(game.miner_jobs.make_dig(1, [Vector2i(24, 12)] as Array[Vector2i], false))
	_run(miner, 0.3)
	miner.take_heavy_blow(1, -1.0)
	_run(miner, 0.6)
	assert_int(miner.knock_phase).is_equal(Phase.DOWN)
	var lying: Vector2 = miner.position
	_run(miner, 0.5)
	assert_vector(miner.position).is_equal(lying)
	_run(miner, 12.0, false)
	assert_bool(territory.has_ground_at_tile(Vector2i(24, 12))).is_false()

func test_ordinary_hits_never_knock_anyone_down() -> void:
	var troop := _troop("troop_grunt", Vector2i(20, 11))
	var start := troop.position
	troop.take_damage(20, 2.0)
	_run(troop, 0.5)
	assert_int(troop.knock_phase).is_equal(Phase.NONE)
	assert_vector(troop.position).is_equal(start)
