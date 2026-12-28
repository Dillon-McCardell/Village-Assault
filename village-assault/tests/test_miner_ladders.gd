## Feature: miner-ladders
## Ladder terrain rules, miner routes that build ladders, and troops using them.
extends GdUnitTestSuite

const TICK: float = 1.0 / 60.0
const NONE := Vector2i(-1, -1)
const SURFACE: int = 8
const DEFEND: int = 2
const ADVANCE: int = 1
const MOVE: int = 0
const RETREAT: int = 3

var _placed: Array[Vector2i] = []
var _placed_at: Array[float] = []
var _clock: float = 0.0
var _port: int = 16120

func _game(width: int = 64, height: int = 28) -> Node:
	NetworkManager.stop_auto_reconnect()
	NetworkManager.shutdown()
	GameState.reset_all()
	NetworkManager.host(_port)
	_port += 1
	GameState.set_world_settings(width, height, 424242)
	var game := preload("res://scenes/game.tscn").instantiate()
	get_tree().root.add_child(game)
	get_tree().current_scene = game
	var heights: Array[int] = []
	heights.resize(width)
	heights.fill(SURFACE)
	var territory: TerritoryManager = game.territory_manager
	territory.apply_test_terrain_layout(heights, [], [])
	GameState._passive_income_timer.stop()
	_placed.clear()
	_placed_at.clear()
	_clock = 0.0
	territory.ladder_placed.connect(func(tile: Vector2i) -> void:
		_placed.append(tile)
		_placed_at.append(_clock)
	)
	return game

func _cleanup(game: Node) -> void:
	game.free()
	get_tree().current_scene = null
	NetworkManager.shutdown()
	GameState.reset_all()

func _spawn(game: Node, item_id: String, tile: Vector2i, unit_id: int = 10, team: int = 0) -> Node2D:
	var territory: TerritoryManager = game.territory_manager
	game.spawn_unit(territory.stand_tile_to_world_position(tile), team, item_id, unit_id, game.get_troop_spawn_payload(item_id))
	var unit: Node2D = game.get_unit_by_id(unit_id)
	unit.set_physics_process(false)
	return unit

func _carve(game: Node, rects: Array[Rect2i]) -> void:
	var tiles: Array[Vector2i] = []
	for rect in rects:
		for x in range(rect.position.x, rect.end.x):
			for y in range(rect.position.y, rect.end.y):
				tiles.append(Vector2i(x, y))
	var territory: TerritoryManager = game.territory_manager
	territory.apply_test_terrain_layout([], tiles, [])

func _add_ore(territory: TerritoryManager, ore: Vector2i, revealed: bool = true) -> void:
	territory._gold_tiles[ore] = true
	territory._ore_health[ore] = 100
	if revealed:
		territory.reveal_ore_tiles_for_team(0, [ore])

## Runs the units and the ladder upkeep until `done` or the time is up. Returns
## whether it was done.
func _run(units: Array, seconds: float, done: Callable = func() -> bool: return false) -> bool:
	var territory := get_tree().current_scene.get_node("TerritoryManager") as TerritoryManager
	var troops: Array[Node] = []
	troops.assign(units)
	for _tick in range(ceili(seconds / TICK)):
		if done.call():
			return true
		_clock += TICK
		territory.update_loose_ladders(TICK, troops)
		for unit in units:
			unit._physics_process(TICK)
	return done.call()

func _dig(game: Node, miner: Node, tiles: Array[Vector2i], auto: bool = false) -> void:
	miner.issue_tactical_order(DEFEND)
	miner.set_miner_job(game.miner_jobs.make_dig(miner.unit_id, tiles))
	miner.auto_harvest = auto

func _harvest(game: Node, miner: Node, ore: Vector2i) -> void:
	miner.issue_tactical_order(DEFEND)
	miner.set_miner_job(game.miner_jobs.make_harvest(miner.unit_id, [ore] as Array[Vector2i]))

func _is_idle(miner: Node) -> bool:
	return int(miner.get_miner_job()["job_type"]) == 0

func _column(x: int, top: int, count: int) -> Array[Vector2i]:
	var tiles: Array[Vector2i] = []
	for y in range(top, top + count):
		tiles.append(Vector2i(x, y))
	return tiles

func _feet_tile(game: Node, unit: Node2D) -> Vector2i:
	return game.territory_manager.world_to_tile(unit.position - Vector2(0, 1))

func _assert_spacing() -> void:
	for index in range(1, _placed_at.size()):
		assert_float(_placed_at[index] - _placed_at[index - 1]).is_greater_equal(1.0 - 0.001)

func test_ladders_need_support_and_stay_air_for_everything_else() -> void:
	var game := _game()
	var territory: TerritoryManager = game.territory_manager
	_carve(game, [Rect2i(20, 8, 5, 6)])
	assert_bool(territory.can_place_ladder(Vector2i(22, 10))).is_false() # Open air.
	assert_bool(territory.can_place_ladder(Vector2i(20, 10))).is_true() # Beside a wall.
	assert_bool(territory.can_place_ladder(Vector2i(24, 10))).is_true()
	assert_bool(territory.can_place_ladder(Vector2i(22, 13))).is_true() # On the floor.
	assert_bool(territory.can_place_ladder(Vector2i(19, 10))).is_false() # Solid.
	assert_bool(territory.can_place_ladder(territory.get_hall_foundation(0).position)).is_false()
	for outside in [Vector2i(-1, 5), Vector2i(64, 5), Vector2i(20, -1), Vector2i(20, 28)]:
		assert_bool(territory.can_place_ladder(outside)).is_false()
	assert_bool(territory.place_ladder(Vector2i(22, 13))).is_true()
	assert_bool(territory.place_ladder(Vector2i(22, 13))).is_false()
	assert_bool(territory.place_ladder(Vector2i(22, 12))).is_true() # On a ladder.
	assert_bool(territory.place_ladder(Vector2i(20, 10))).is_true()
	assert_bool(territory.place_ladder(Vector2i(20, 11))).is_true()
	assert_array(territory.get_ladder_tiles()).is_equal(
		[Vector2i(22, 13), Vector2i(22, 12), Vector2i(20, 10), Vector2i(20, 11)]
	)
	var tile := Vector2i(20, 10)
	assert_bool(territory.is_walkable_air_tile(tile)).is_true()
	assert_bool(territory.is_underground_tile(tile)).is_true()
	assert_bool(territory.fog._is_underground_air_fog_candidate(tile)).is_true()
	assert_bool(territory.is_mineable_terrain_tile(tile)).is_false()
	assert_float(territory.find_ground_on_segment(
		territory.tile_to_world_center(Vector2i(24, 10)), territory.tile_to_world_center(tile)
	)).is_equal(INF)
	# It outlives the wall that held it.
	territory.destroy_tile(Vector2i(19, 10))
	assert_bool(territory.has_ladder(tile)).is_true()
	assert_bool(territory.is_standable_tile(tile)).is_true()
	_cleanup(game)

func test_troops_stand_in_and_on_ladders_when_their_body_fits() -> void:
	var game := _game()
	var territory: TerritoryManager = game.territory_manager
	_carve(game, [Rect2i(20, 8, 1, 6), Rect2i(30, 8, 2, 6)])
	for x in [20, 30]:
		for y in range(9, 14):
			territory.place_ladder(Vector2i(x, y))
		for size: Vector2i in [Vector2i(1, 1), Vector2i(1, 2), Vector2i(2, 2)]:
			var fits: bool = x == 30 or size.x == 1
			assert_bool(territory.is_troop_standable_tile(Vector2i(x, 11), size.x, size.y)).is_equal(fits)
			assert_bool(territory.is_troop_standable_tile(Vector2i(x, 8), size.x, size.y)).is_equal(fits)
			var path := territory.find_troop_path(Vector2i(x, 13), [Vector2i(x - 4, 7)] as Array[Vector2i], size.x, size.y)
			assert_bool(path.is_empty()).is_equal(not fits)
			path = territory.find_troop_path(Vector2i(x - 4, 7), [Vector2i(x, 13)] as Array[Vector2i], size.x, size.y)
			assert_bool(path.is_empty()).is_equal(not fits)
	_cleanup(game)

func test_miner_routes_use_the_fewest_new_ladders_then_the_fewest_steps() -> void:
	var game := _game()
	var territory: TerritoryManager = game.territory_manager
	# A four-deep pit whose right side also has a long staircase out.
	_carve(game, [Rect2i(20, 8, 2, 4), Rect2i(22, 9, 1, 3), Rect2i(22, 8, 1, 1),
		Rect2i(23, 8, 1, 3), Rect2i(24, 8, 1, 2), Rect2i(25, 8, 1, 1)])
	var goal: Array[Vector2i] = [Vector2i(18, 7)]
	var up := Vector2i(20, 11)
	var stairs := territory.find_miner_path(up, [Vector2i(27, 7)] as Array[Vector2i])
	assert_int(stairs.size()).is_equal(8)
	# The left side has no way out without a ladder for each of its four blocks.
	var path := territory.find_miner_path(up, goal)
	assert_array(path).is_equal([up, Vector2i(20, 10), Vector2i(20, 9), Vector2i(20, 8), Vector2i(20, 7), Vector2i(19, 7), Vector2i(18, 7)])
	# Once built they add nothing to the cost: six tiles to a spot beside the work.
	for y in range(8, 12):
		territory.place_ladder(Vector2i(20, y))
	assert_int(int(territory.get_miner_work_costs(up, [Vector2i(18, 8)] as Array[Vector2i])[Vector2i(18, 8)])).is_equal(6)
	# One ladder across a narrow gap beats climbing down and up again.
	_carve(game, [Rect2i(40, 8, 1, 5)])
	path = territory.find_miner_path(Vector2i(39, 7), [Vector2i(42, 7)] as Array[Vector2i])
	assert_array(path).is_equal([Vector2i(39, 7), Vector2i(40, 7), Vector2i(41, 7), Vector2i(42, 7)])
	_cleanup(game)

func test_miner_reaches_any_air_connected_to_its_own() -> void:
	# Every open tile of random caves must be reachable, and nothing else.
	var game := _game(24, 24)
	var territory: TerritoryManager = game.territory_manager
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for _round in range(6):
		var carved: Array[Rect2i] = []
		for _hole in range(130):
			carved.append(Rect2i(rng.randi_range(0, 23), rng.randi_range(9, 22), 1, 1))
		_carve(game, carved)
		var navigator := territory._get_miner_navigator()
		var start := Vector2i(1, territory.get_miner_landing_tile(Vector2(24, 0), 400.0).y)
		for x in range(24):
			for y in range(24):
				var goal := Vector2i(x, y)
				if not territory.is_walkable_air_tile(goal):
					continue
				var path := territory.find_miner_path(start, [goal] as Array[Vector2i])
				if navigator.is_connected_air(start, goal) == path.is_empty():
					fail("No route from %s to %s" % [start, goal])
		var heights: Array[int] = []
		heights.resize(24)
		heights.fill(SURFACE)
		territory.apply_test_terrain_layout(heights, [], [])
	_cleanup(game)

func test_miner_hauls_ore_out_of_a_shaft_of_any_depth() -> void:
	for depth in range(1, 11):
		var game := _game()
		var territory: TerritoryManager = game.territory_manager
		var miner := _spawn(game, "troop_miner", Vector2i(14, 7))
		var ore := Vector2i(15, SURFACE + depth - 1)
		_add_ore(territory, ore)
		_dig(game, miner, _column(14, SURFACE, depth))
		assert_bool(_run([miner], 60.0, _is_idle.bind(miner))).is_true()
		_run([miner], 1.0)
		assert_vector(_feet_tile(game, miner)).is_equal(Vector2i(14, SURFACE + depth - 1))
		assert_array(_placed).is_empty()
		_harvest(game, miner, ore)
		var money := GameState.get_money_for_peer(1)
		assert_bool(_run([miner], 90.0, func() -> bool: return GameState.get_money_for_peer(1) >= money + 20)).is_true()
		# One block is only a step. Otherwise it reaches from the floor to the edge.
		assert_int(_placed.size()).is_equal(depth if depth > 1 else 0)
		_assert_spacing()
		# The second trip down and back reuses them.
		assert_bool(_run([miner], 90.0, func() -> bool: return GameState.get_money_for_peer(1) >= money + 40)).is_true()
		# One block is only a step. Otherwise it reaches from the floor to the edge.
		assert_int(_placed.size()).is_equal(depth if depth > 1 else 0)
		_cleanup(game)

func test_miner_lowers_itself_down_a_ledge_one_ladder_at_a_time() -> void:
	var game := _game()
	var territory: TerritoryManager = game.territory_manager
	_carve(game, [Rect2i(20, 8, 6, 7)])
	var miner := _spawn(game, "troop_miner", Vector2i(16, 7))
	miner.issue_tactical_order(MOVE, Vector2i(24, 14))
	var fastest_drop := [0.0]
	var last_y := [miner.position.y]
	assert_bool(_run([miner], 40.0, func() -> bool:
		fastest_drop[0] = maxf(fastest_drop[0], miner.position.y - last_y[0])
		last_y[0] = miner.position.y
		# Ladders only ever appear right beside or below the miner.
		if not _placed.is_empty():
			assert_int(_placed.back().y - _feet_tile(game, miner).y).is_less_equal(1)
		return miner.current_order == DEFEND
	)).is_true()
	assert_vector(_feet_tile(game, miner)).is_equal(Vector2i(24, 14))
	# Flush with the ledge at the top and with the floor at the bottom.
	assert_array(_placed).is_equal(_column(20, 8, 7))
	assert_float(fastest_drop[0]).is_less_equal(miner.speed * TICK + 0.001)
	_assert_spacing()
	# Retreating climbs the same ladders.
	miner.issue_tactical_order(RETREAT)
	assert_bool(_run([miner], 40.0, func() -> bool: return miner.current_order == DEFEND)).is_true()
	assert_vector(_feet_tile(game, miner)).is_equal(territory.get_base_troop_stand_tile(0, 1, 1))
	assert_int(_placed.size()).is_equal(7)
	_cleanup(game)

func test_miner_digging_into_a_cave_hangs_a_ladder_instead_of_falling() -> void:
	var game := _game()
	_carve(game, [Rect2i(18, 11, 6, 6)])
	var miner := _spawn(game, "troop_miner", Vector2i(20, 7))
	_dig(game, miner, _column(20, 8, 3))
	assert_bool(_run([miner], 30.0, _is_idle.bind(miner))).is_true()
	_run([miner], 2.0)
	assert_array(_placed).is_equal([Vector2i(20, 10)])
	assert_vector(_feet_tile(game, miner)).is_equal(Vector2i(20, 9))
	# From there it climbs all the way down for more work.
	_dig(game, miner, [Vector2i(22, 17)] as Array[Vector2i])
	assert_bool(_run([miner], 40.0, _is_idle.bind(miner))).is_true()
	assert_array(_placed).is_equal(_column(20, 10, 7))
	_assert_spacing()
	_cleanup(game)

func test_miner_still_falls_when_something_else_removes_its_floor() -> void:
	var game := _game()
	var territory: TerritoryManager = game.territory_manager
	_carve(game, [Rect2i(18, 11, 6, 6), Rect2i(20, 9, 1, 2)])
	var miner := _spawn(game, "troop_miner", Vector2i(20, 7))
	_dig(game, miner, [Vector2i(21, 8)] as Array[Vector2i])
	_run([miner], 0.5)
	territory.destroy_tile(Vector2i(20, 8))
	assert_bool(_run([miner], 3.0, func() -> bool: return _feet_tile(game, miner) == Vector2i(20, 16))).is_true()
	assert_array(_placed).is_empty()
	_cleanup(game)

func test_walkable_routes_need_no_ladders() -> void:
	var game := _game()
	_carve(game, [Rect2i(20, 8, 9, 1), Rect2i(21, 9, 7, 1), Rect2i(22, 10, 5, 1)])
	var miner := _spawn(game, "troop_miner", Vector2i(16, 7))
	_add_ore(game.territory_manager as TerritoryManager, Vector2i(24, 11))
	_harvest(game, miner, Vector2i(24, 11))
	var money := GameState.get_money_for_peer(1)
	assert_bool(_run([miner], 60.0, func() -> bool: return GameState.get_money_for_peer(1) >= money + 40)).is_true()
	assert_array(_placed).is_empty()
	_cleanup(game)

func test_dig_and_auto_harvests_ore_uncovered_below_or_beside_the_shaft() -> void:
	for ore: Vector2i in [Vector2i(20, 11), Vector2i(21, 10), Vector2i(21, 9), Vector2i(19, 8)]:
		var game := _game()
		var miner := _spawn(game, "troop_miner", Vector2i(20, 7))
		_add_ore(game.territory_manager as TerritoryManager, ore, false)
		_dig(game, miner, _column(20, 8, 3), true)
		assert_bool(_run([miner], 30.0, func() -> bool: return int(miner.get_miner_job()["job_type"]) == 2)).is_true()
		var money := GameState.get_money_for_peer(1)
		assert_bool(_run([miner], 60.0, func() -> bool: return GameState.get_money_for_peer(1) > money)).is_true()
		_cleanup(game)

func test_harvesting_the_ore_underfoot_into_a_cave_does_not_drop_the_miner() -> void:
	var game := _game()
	var territory: TerritoryManager = game.territory_manager
	_carve(game, [Rect2i(18, 9, 6, 6)])
	_add_ore(territory, Vector2i(20, 8))
	territory._ore_health[Vector2i(20, 8)] = 1
	var miner := _spawn(game, "troop_miner", Vector2i(20, 7))
	var miner_job: Dictionary = game.miner_jobs.make_harvest(10, [Vector2i(20, 8)] as Array[Vector2i])
	miner.set_miner_job(miner_job)
	assert_bool(_run([miner], 20.0, _is_idle.bind(miner))).is_true()
	assert_array(_placed).is_equal([Vector2i(20, 8)])
	_cleanup(game)

func test_miner_without_any_route_shows_blocked_and_resumes_when_one_opens() -> void:
	var game := _game()
	var territory: TerritoryManager = game.territory_manager
	_carve(game, [Rect2i(20, 14, 4, 2)])
	var miner := _spawn(game, "troop_miner", Vector2i(21, 15))
	_add_ore(territory, Vector2i(24, 15))
	_harvest(game, miner, Vector2i(24, 15))
	_run([miner], 10.0)
	assert_bool(bool(miner.get_runtime_snapshot()["cargo_full"])).is_true()
	assert_str(miner.get_passive_status_text()).is_equal("Blocked")
	var money := GameState.get_money_for_peer(1)
	for y in range(13, 7, -1):
		territory.destroy_tile(Vector2i(20, y))
	# It notices at once instead of waiting for its next timed retry.
	miner._physics_process(TICK)
	assert_str(miner.get_passive_status_text()).is_equal("Returning")
	assert_bool(_run([miner], 60.0, func() -> bool: return GameState.get_money_for_peer(1) > money)).is_true()
	_cleanup(game)

func test_two_miners_share_the_ladders_of_one_shaft() -> void:
	var game := _game()
	_carve(game, [Rect2i(20, 8, 1, 6)])
	var first := _spawn(game, "troop_miner", Vector2i(18, 7), 10)
	var second := _spawn(game, "troop_miner", Vector2i(18, 7), 11)
	for miner in [first, second]:
		miner.issue_tactical_order(MOVE, Vector2i(20, 13))
	assert_bool(_run([first, second], 30.0, func() -> bool:
		return first.current_order == DEFEND and second.current_order == DEFEND
	)).is_true()
	for miner in [first, second]:
		assert_vector(_feet_tile(game, miner)).is_equal(Vector2i(20, 13))
	assert_array(_placed).is_equal(_column(20, 8, 6))
	_cleanup(game)

func test_a_new_order_at_any_point_of_a_climb_leaves_a_valid_miner() -> void:
	for interrupt_tick in range(5, 400, 23):
		var game := _game()
		var territory: TerritoryManager = game.territory_manager
		_carve(game, [Rect2i(20, 8, 1, 5)])
		var miner := _spawn(game, "troop_miner", Vector2i(20, 12))
		miner.issue_tactical_order(RETREAT)
		_run([miner], interrupt_tick * TICK)
		if interrupt_tick % 2 == 0:
			miner.issue_tactical_order(DEFEND)
			_run([miner], 3.0)
			assert_bool(territory.is_standable_tile(_feet_tile(game, miner))).is_true()
			assert_float(fposmod(miner.position.y, 16.0)).is_equal_approx(0.0, 0.01)
		_dig(game, miner, [Vector2i(20, 13)] as Array[Vector2i])
		assert_bool(_run([miner], 30.0, _is_idle.bind(miner))).is_true()
		_run([miner], 1.0)
		# With a ladder in the last tile it stays on that instead of dropping.
		assert_vector(_feet_tile(game, miner)).is_equal(
			Vector2i(20, 12 if territory.has_ladder(Vector2i(20, 12)) else 13)
		)
		assert_float(fposmod(miner.position.y, 16.0)).is_equal_approx(0.0, 0.01)
		_cleanup(game)

func test_every_troop_moves_and_retreats_over_ladders() -> void:
	for item_id in ["troop_grunt", "troop_ranger", "troop_brute", "troop_scout"]:
		var game := _game()
		var territory: TerritoryManager = game.territory_manager
		_carve(game, [Rect2i(20, 8, 2, 6)])
		for y in range(8, 14):
			territory.place_ladder(Vector2i(20, y))
		var troop := _spawn(game, item_id, Vector2i(16, 7))
		troop.issue_tactical_order(MOVE, Vector2i(20, 13))
		assert_bool(_run([troop], 40.0, func() -> bool: return troop.current_order == DEFEND)).is_true()
		assert_float(troop.position.y).is_equal(14.0 * 16.0)
		troop.issue_tactical_order(RETREAT)
		_run([troop], 2.0)
		# Stopping on the ladder holds there instead of falling.
		troop.issue_tactical_order(DEFEND)
		_run([troop], 3.0)
		assert_float(troop.position.y).is_less(14.0 * 16.0)
		assert_float(troop.position.y).is_greater(8.0 * 16.0)
		troop.issue_tactical_order(RETREAT)
		assert_bool(_run([troop], 60.0, func() -> bool: return troop.current_order == DEFEND)).is_true()
		assert_float(troop.position.y).is_equal(8.0 * 16.0)
		_cleanup(game)

func test_only_miners_build_and_brutes_need_a_two_wide_gap() -> void:
	var game := _game()
	var territory: TerritoryManager = game.territory_manager
	_carve(game, [Rect2i(20, 8, 1, 6)])
	var grunt := _spawn(game, "troop_grunt", Vector2i(20, 13), 11)
	grunt.issue_tactical_order(RETREAT)
	_run([grunt], 5.0)
	assert_vector(_feet_tile(game, grunt)).is_equal(Vector2i(20, 13))
	assert_array(_placed).is_empty()
	for y in range(8, 14):
		territory.place_ladder(Vector2i(20, y))
	var brute := _spawn(game, "troop_brute", Vector2i(15, 7), 12)
	brute.issue_tactical_order(MOVE, Vector2i(20, 13))
	_run([brute], 20.0)
	assert_float(brute.position.y).is_equal(8.0 * 16.0)
	_cleanup(game)

func test_advancing_troops_take_a_ladder_only_at_a_wall() -> void:
	var game := _game()
	var territory: TerritoryManager = game.territory_manager
	_carve(game, [Rect2i(14, 8, 7, 5)])
	var grunt := _spawn(game, "troop_grunt", Vector2i(16, 12))
	grunt.issue_tactical_order(ADVANCE)
	# This one is behind it, so it is ignored.
	for y in range(8, 13):
		territory.place_ladder(Vector2i(17, y))
	_run([grunt], 8.0)
	assert_vector(_feet_tile(game, grunt)).is_equal(Vector2i(20, 12))
	for y in range(8, 13):
		territory.place_ladder(Vector2i(20, y))
	assert_bool(_run([grunt], 15.0, func() -> bool: return _feet_tile(game, grunt).x >= 24)).is_true()
	assert_vector(_feet_tile(game, grunt)).is_equal(Vector2i(24, 7))
	_cleanup(game)

func test_ladders_that_lead_nowhere_fall_apart() -> void:
	var game := _game()
	var territory: TerritoryManager = game.territory_manager
	_carve(game, [Rect2i(20, 8, 10, 6), Rect2i(35, 8, 1, 6), Rect2i(40, 8, 2, 6)])
	var useful := _column(20, 8, 6) + _column(35, 9, 5) + ([Vector2i(40, 8), Vector2i(41, 8)] as Array[Vector2i])
	# Standing in the open, and hanging from the far edge without reaching down.
	var junk := _column(24, 10, 4) + _column(29, 8, 3)
	for tiles in [useful, junk]:
		for tile: Vector2i in tiles:
			territory.apply_ladder(tile)
	_run([], LadderUpkeep.GRACE_SEC - 0.1)
	assert_int(territory.get_ladder_tiles().size()).is_equal(useful.size() + junk.size())
	_run([], 1.5)
	assert_array(territory.get_ladder_tiles()).is_equal(useful)
	assert_int(territory.tile_map.get_used_cells(territory.LADDER_LAYER).size()).is_equal(useful.size())
	assert_int(game.get_node("LadderDebris").get_count()).is_equal(junk.size())
	# Digging away the ledge it led to makes the first one useless as well.
	for y in range(8, 14):
		for x in range(17, 20):
			territory.destroy_tile(Vector2i(x, y))
	_run([], 3.0)
	assert_bool(territory.has_ladder(Vector2i(20, 10))).is_false()
	assert_bool(territory.has_ladder(Vector2i(35, 10))).is_true()
	_cleanup(game)

func test_a_ladder_in_an_unfinished_shaft_stays_when_the_miner_leaves() -> void:
	var game := _game()
	var territory: TerritoryManager = game.territory_manager
	# Digging up from a tunnel that is closed off from the surface.
	_carve(game, [Rect2i(20, 18, 10, 1)])
	var miner := _spawn(game, "troop_miner", Vector2i(22, 18))
	_dig(game, miner, _column(24, 12, 6))
	assert_bool(_run([miner], 60.0, _is_idle.bind(miner))).is_true()
	var built := _placed.duplicate()
	assert_int(built.size()).is_greater(3)
	_dig(game, miner, [Vector2i(30, 18), Vector2i(31, 18)] as Array[Vector2i])
	assert_bool(_run([miner], 60.0, _is_idle.bind(miner))).is_true()
	_run([miner], 5.0)
	assert_array(territory.get_ladder_tiles()).is_equal(built)
	# Without a floor under it, all but the one bridging the new hole fall.
	territory.destroy_tile(Vector2i(24, 19))
	_run([miner], 5.0)
	assert_array(territory.get_ladder_tiles()).is_equal([Vector2i(24, 18)])
	_cleanup(game)

func test_only_terrain_beside_the_upper_part_anchors_a_ladder() -> void:
	var game := _game()
	var territory: TerritoryManager = game.territory_manager
	# One room with a block on its floor. The second ladder stands beside it.
	_carve(game, [Rect2i(20, 10, 12, 5), Rect2i(20, 15, 5, 1), Rect2i(26, 15, 6, 1)])
	var leaning := _column(20, 11, 5)
	for tile: Vector2i in leaning + _column(24, 11, 5) + ([Vector2i(31, 15)] as Array[Vector2i]):
		territory.apply_ladder(tile)
	_run([], 4.0)
	# Against the wall it stays. Beside only a low block, or one tile tall, it falls.
	assert_array(territory.get_ladder_tiles()).is_equal(leaning)
	_cleanup(game)

func test_a_ladder_holds_while_a_troop_is_on_it() -> void:
	var game := _game()
	var territory: TerritoryManager = game.territory_manager
	_carve(game, [Rect2i(20, 8, 10, 6)])
	for tile in _column(24, 9, 5):
		territory.apply_ladder(tile)
	var grunt := _spawn(game, "troop_grunt", Vector2i(24, 10))
	assert_vector(_feet_tile(game, grunt)).is_equal(Vector2i(24, 10))
	_run([grunt], 6.0)
	assert_int(territory.get_ladder_tiles().size()).is_equal(5)
	# Walking past at the bottom doesn't count.
	grunt.issue_tactical_order(MOVE, Vector2i(24, 13))
	_run([grunt], 8.0)
	assert_vector(_feet_tile(game, grunt)).is_equal(Vector2i(24, 13))
	assert_array(territory.get_ladder_tiles()).is_empty()
	_cleanup(game)

func test_a_ladder_to_ore_lasts_until_the_ore_is_gone() -> void:
	var game := _game()
	var territory: TerritoryManager = game.territory_manager
	# The way in is a staircase, so only the ore needs a ladder.
	_carve(game, [Rect2i(14, 8, 10, 1), Rect2i(15, 9, 9, 1), Rect2i(16, 10, 8, 1),
		Rect2i(17, 11, 12, 1), Rect2i(18, 12, 11, 1), Rect2i(19, 13, 10, 1)])
	var ore := Vector2i(27, 10)
	_add_ore(territory, ore)
	territory.apply_ladder(Vector2i(27, 13))
	territory.apply_ladder(Vector2i(27, 12))
	_run([], 4.0)
	assert_int(territory.get_ladder_tiles().size()).is_greater(0)
	territory.apply_ore_damage(ore, 1000)
	_run([], 4.0)
	assert_array(territory.get_ladder_tiles()).is_empty()
	_cleanup(game)

func test_peers_drop_the_ladders_the_host_drops() -> void:
	var game := _game()
	var territory: TerritoryManager = game.territory_manager
	_carve(game, [Rect2i(20, 8, 1, 6)])
	for tile in _column(20, 9, 4):
		territory.apply_changes({"ladders_added": [tile]})
	territory.apply_changes({"ladders_removed": [Vector2i(20, 9), Vector2i(20, 10), Vector2i(3, 3)]})
	assert_array(territory.get_ladder_tiles()).is_equal(_column(20, 11, 2))
	# A snapshot replaces whatever a reconnecting peer still had.
	territory.apply_changes({"ladders": [Vector2i(20, 12), Vector2i(20, 13)]})
	assert_array(territory.get_ladder_tiles()).is_equal(_column(20, 12, 2))
	_cleanup(game)

func test_blocked_searches_and_ladder_checks_stay_cheap_on_a_large_map() -> void:
	var game := _game(128, 60)
	var territory: TerritoryManager = game.territory_manager
	var rects: Array[Rect2i] = []
	for column in range(18):
		rects.append(Rect2i(6 + column * 6, 8, 1, 45))
	for row in range(8):
		rects.append(Rect2i(6, 15 + row * 5, 103, 1))
	rects.append(Rect2i(115, 40, 3, 3))
	_carve(game, rects)
	for column in range(18):
		for y in range(9, 53):
			territory.apply_ladder(Vector2i(6 + column * 6, y))
	var start := Vector2i(116, 42)
	territory.find_miner_path(start, [start] as Array[Vector2i])
	var began := Time.get_ticks_usec()
	for _miner in range(200):
		assert_array(territory.find_miner_path(start, [Vector2i(5, 7)] as Array[Vector2i])).is_empty()
	# 200 blocked miners retrying in one frame. Generous, for slow machines.
	assert_int(Time.get_ticks_usec() - began).is_less(100000)
	# Digging beside one of many ladders only looks at that one again.
	_run([], 1.0)
	territory.destroy_tile(Vector2i(41, 31))
	began = Time.get_ticks_usec()
	_run([], 1.0)
	assert_int(Time.get_ticks_usec() - began).is_less(20000)
	print("ladder upkeep: %d us" % (Time.get_ticks_usec() - began))
	assert_int(territory.get_ladder_tiles().size()).is_equal(18 * 44)
	_cleanup(game)

func test_ladders_are_restored_from_a_snapshot_and_cleared_with_the_terrain() -> void:
	var game := _game()
	var territory: TerritoryManager = game.territory_manager
	_carve(game, [Rect2i(20, 8, 1, 6)])
	# The wall it hangs from is gone by the time a peer reconnects.
	var tiles: Array[Vector2i] = [Vector2i(20, 10), Vector2i(20, 11)]
	territory.apply_changes({
		"dug": [Vector2i(19, 10), Vector2i(21, 10), Vector2i(19, 11), Vector2i(21, 11)], "ladders": tiles,
	})
	assert_array(territory.get_ladder_tiles()).is_equal(tiles)
	for tile in tiles:
		assert_int(territory.tile_map.get_cell_source_id(territory.LADDER_LAYER, tile)).is_equal(TerrainTiles.LADDER_SOURCE)
	territory.apply_changes({"ladders_added": [tiles[0]]})
	assert_int(territory.get_ladder_tiles().size()).is_equal(2)
	GameState.set_world_settings(64, 28, 5)
	assert_array(territory.get_ladder_tiles()).is_empty()
	assert_array(territory.tile_map.get_used_cells(territory.LADDER_LAYER)).is_empty()
	_cleanup(game)

func test_ladder_art_fills_the_tile_and_stacks() -> void:
	var image := TerrainTiles.LADDER_TEXTURE.get_image()
	assert_vector(image.get_size()).is_equal(Vector2i(64, 16))
	for variant in range(4):
		var edges := [0, 0, 0, 0]
		for i in range(16):
			edges[0] += int(image.get_pixel(variant * 16, i).a == 1.0)
			edges[1] += int(image.get_pixel(variant * 16 + 15, i).a == 1.0)
			# The same rails cross every seam.
			for other in range(4):
				assert_bool(image.get_pixel(variant * 16 + i, 15).a == image.get_pixel(other * 16 + i, 0).a).is_true()
		assert_int(edges[0]).is_equal(16)
		assert_int(edges[1]).is_equal(16)
