## Feature: hidden-ground
## Orders never tell a player what lies in unexplored ground (#71). Soil, gold and caves
## get the same answer until someone has been there, and then Miners deal with what it is.
extends GdUnitTestSuite

const GAME := preload("res://scenes/game.tscn")
const State := MiningSelection.State
const Order = preload("res://scripts/test_unit.gd").TacticalOrder
const LEFT := GameState.Team.LEFT
const RIGHT := GameState.Team.RIGHT
const TICK := 1.0 / 60.0
const SURFACE := 8
## Deep enough that nothing on the surface lights it.
const SPOT := Vector2i(20, 14)

var game: Node
var territory: TerritoryManager
var _port := NetworkManager.DEFAULT_PORT + 2600

func after_test() -> void:
	_close()

## Flat ground at SURFACE with `caves` dug out and `gold` in it.
func _open(caves: Array = [], gold: Array = [], team: int = LEFT) -> void:
	_close()
	assert_int(NetworkManager.host(_port)).is_equal(OK)
	_port += 1
	GameState.set_world_settings(64, 28, 33)
	game = GAME.instantiate()
	get_tree().root.add_child(game)
	get_tree().current_scene = game
	territory = game.territory_manager
	var heights: Array[int] = []
	heights.resize(64)
	heights.fill(SURFACE)
	var dug: Array[Vector2i] = []
	for cave: Rect2i in caves:
		for x in range(cave.position.x, cave.end.x):
			for y in range(cave.position.y, cave.end.y):
				dug.append(Vector2i(x, y))
	territory.apply_test_terrain_layout(heights, dug, [] as Array[Vector2i])
	for tile: Vector2i in gold:
		territory.place_test_ore(tile)
	GameState.local_team = team
	GameState._passive_income_timer.stop()

func _close() -> void:
	if is_instance_valid(game):
		game.free()
	game = null
	get_tree().current_scene = null
	NetworkManager.stop_auto_reconnect()
	NetworkManager.shutdown()
	GameState.reset_all()

func _miner(tile: Vector2i, id: int, team: int = LEFT) -> Node2D:
	game.spawn_unit(
		territory.stand_tile_to_world_position(tile), team, "troop_miner", id, game.get_troop_spawn_payload("troop_miner")
	)
	var miner: Node2D = game.get_unit_by_id(id)
	miner.set_physics_process(false)
	return miner

func _dig(miner: Node2D, tiles: Array) -> void:
	miner.issue_tactical_order(Order.DEFEND)
	var order := MinerJobs.to_tiles(tiles)
	assert_dict(game.miner_jobs.assign_group([miner.unit_id], MinerJobs.Type.DIG, order, miner.team)).is_not_empty()

## Runs him and what his team explores, until `done` or the time is up.
func _run(miner: Node2D, seconds: float, done: Callable = func() -> bool: return false) -> bool:
	for _tick in range(roundi(seconds / TICK)):
		if done.call():
			return true
		miner._physics_process(TICK)
		game.team_vision.explore(TICK)
	return done.call()

func _column(x: int, from: int, to: int) -> Array[Vector2i]:
	var tiles: Array[Vector2i] = []
	for y in range(from, to + 1):
		tiles.append(Vector2i(x, y))
	return tiles

func _click(tile: Vector2i, button: MouseButton, along: Array = []) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = button
	event.position = _on_screen(tile)
	event.pressed = true
	game._input(event)
	for next: Vector2i in along:
		var motion := InputEventMouseMotion.new()
		motion.position = _on_screen(next)
		motion.button_mask = MOUSE_BUTTON_MASK_LEFT
		game._input(motion)
	event = event.duplicate()
	event.pressed = false
	event.position = _on_screen(along[-1] if not along.is_empty() else tile)
	game._input(event)

func _on_screen(tile: Vector2i) -> Vector2:
	return game.world_to_screen_position(territory.tile_to_world_center(tile))

## Everything the mining marks show right now.
func _marks() -> Array:
	var cells: Array = []
	for layer in range(territory.MINING_DRAFT_LAYER, territory.MINING_SELECTED_JOBS_LAYER + 1):
		var used := territory.tile_map.get_used_cells(layer)
		used.sort()
		cells.append(used)
	return [cells, game.mining_selection.dig_tiles.keys(), game.mining_selection.unreachable_tiles.keys(),
		territory.mining_overlay.queue.duplicate()]

## Tries SPOT with every order a player has, and returns all the answers.
func _probe(team: int) -> Array:
	var answers: Array = []
	var near := _miner(Vector2i(16, SURFACE - 1), 1, team)
	_miner(Vector2i(27, SURFACE - 1), 2, team)
	var first_line := DebugConsole.get_buffered_lines().size()

	game.troop_selection.select([1])
	for tile: Vector2i in [SPOT, SPOT + Vector2i.RIGHT, SPOT + Vector2i.DOWN, SPOT + Vector2i.UP]:
		_click(tile, MOUSE_BUTTON_RIGHT)
		answers.append([game.move_feedback.visible, game.move_feedback.accepted, near.current_order])

	game.mining_selection.begin([1, 2] as Array[int], State.SELECTING_DIG)
	_click(SPOT, MOUSE_BUTTON_LEFT)
	answers.append(_marks())
	_click(SPOT + Vector2i(-3, 0), MOUSE_BUTTON_LEFT, [SPOT + Vector2i.LEFT, SPOT + Vector2i.RIGHT, SPOT + Vector2i(3, 0)])
	answers.append(_marks())
	# Down from the surface, through it and on, so that it can all be reached.
	_click(Vector2i(SPOT.x, SURFACE), MOUSE_BUTTON_LEFT, _column(SPOT.x, SURFACE + 1, SPOT.y + 2))
	answers.append(_marks())
	game.confirm_mining_selection()
	answers.append(_marks())
	answers.append(game.miner_jobs.get_assigned_dig_tiles(team))

	game.mining_selection.begin([1] as Array[int], State.SELECTING_HARVEST)
	_click(SPOT, MOUSE_BUTTON_LEFT)
	answers.append(_marks())
	answers.append(game.mining_selection.ore_tiles.keys())
	# The debug overlay shows this to anyone who turns it on.
	for line in DebugConsole.get_buffered_lines().slice(first_line):
		answers.append(line.get_slice("] ", 1))
	return answers

func test_every_order_gets_the_same_answer_on_hidden_soil_gold_and_caves() -> void:
	DebugConsole._lines.clear()
	for team in [LEFT, RIGHT]:
		_open([], [], team)
		var on_soil := _probe(team)
		_open([], [SPOT, SPOT + Vector2i.RIGHT, SPOT + Vector2i.DOWN], team)
		var on_gold := _probe(team)
		_open([Rect2i(SPOT, Vector2i(2, 2))], [], team)
		var in_cave := _probe(team)
		assert_array(on_gold).is_equal(on_soil)
		assert_array(in_cave).is_equal(on_soil)
		# And the answers are the ones for soil: a red X, then marks.
		assert_bool(on_soil[0][1]).is_false()
		assert_array(on_soil[4][0][0]).contains_exactly([SPOT])
		assert_array(on_soil[6][1]).contains([SPOT])
		assert_array(on_soil[6][2]).not_contains([SPOT])

func test_the_host_shares_work_out_without_hinting_at_a_cave() -> void:
	# A cave under one Miner leads right up to the tile. Neither knows about it.
	var shares: Array = []
	for caves: Array in [[], [Rect2i(26, SURFACE, 1, 7), Rect2i(21, 14, 6, 1)]]:
		_open(caves)
		_miner(Vector2i(16, SURFACE - 1), 1)
		_miner(Vector2i(27, SURFACE - 1), 2)
		shares.append(game.miner_jobs.assign_group([1, 2], MinerJobs.Type.DIG, [SPOT] as Array[Vector2i], LEFT))
	assert_dict(shares[1]).is_equal(shares[0])

func test_known_ground_still_works_as_before() -> void:
	_open([Rect2i(SPOT, Vector2i(2, 2))], [Vector2i(22, 14)])
	territory.fog.reveal_fog_circle_for_team(LEFT, SPOT)
	assert_bool(territory.is_dig_selectable_tile(SPOT, LEFT)).is_false()
	assert_bool(territory.is_dig_selectable_tile(Vector2i(22, 14), LEFT)).is_false()
	assert_bool(territory.is_dig_selectable_tile(SPOT + Vector2i.LEFT, LEFT)).is_true()
	# The other team hasn't been there, so for them it is all soil.
	for tile in [SPOT, Vector2i(22, 14), SPOT + Vector2i.LEFT]:
		assert_bool(territory.is_dig_selectable_tile(tile, RIGHT)).is_true()
	# Bedrock is no secret.
	assert_bool(territory.is_dig_selectable_tile(Vector2i(20, 27), LEFT)).is_false()

func test_gold_in_an_explored_cave_can_be_harvested_and_only_there() -> void:
	var seen := Vector2i(22, 14)
	var unseen := Vector2i(40, 14)
	_open([Rect2i(SPOT, Vector2i(2, 2))], [seen, unseen])
	_miner(Vector2i(16, SURFACE - 1), 1)
	game.mining_selection.begin([1] as Array[int], State.SELECTING_HARVEST)
	assert_bool(game.mining_selection.toggle_ore(seen)).is_false()
	territory.fog.reveal_fog_circle_for_team(LEFT, SPOT)
	assert_bool(game.mining_selection.toggle_ore(seen)).is_true()
	assert_bool(game.mining_selection.toggle_ore(unseen)).is_false()
	assert_bool(game.miner_jobs.is_allowed(game.miner_jobs.make_harvest(1, [seen] as Array[Vector2i]), LEFT)).is_true()
	assert_bool(game.miner_jobs.is_allowed(game.miner_jobs.make_harvest(1, [seen] as Array[Vector2i]), RIGHT)).is_false()

func test_marks_on_gold_and_caves_go_once_the_player_has_seen_them() -> void:
	_open([Rect2i(SPOT, Vector2i(2, 2))], [Vector2i(22, 14)])
	_miner(Vector2i(16, SURFACE - 1), 1)
	game.mining_selection.begin([1] as Array[int], State.SELECTING_DIG)
	for tile in [SPOT, Vector2i(22, 14), Vector2i(19, 14)]:
		assert_bool(game.mining_selection.toggle_dig(tile)).is_true()
	territory.fog.reveal_fog_circle_for_team(RIGHT, SPOT)
	assert_int(game.mining_selection.dig_tiles.size()).is_equal(3)
	territory.fog.reveal_fog_circle_for_team(LEFT, SPOT)
	assert_array(game.mining_selection.dig_tiles.keys()).contains_exactly([Vector2i(19, 14)])

func test_a_miner_digs_everything_else_and_then_calls_about_the_gold() -> void:
	var gold := Vector2i(21, SURFACE + 2)
	_open([], [gold])
	var miner := _miner(Vector2i(20, SURFACE - 1), 1)
	var others := _column(20, SURFACE, SURFACE + 3)
	_dig(miner, others + [gold])
	assert_bool(_run(miner, 40.0, miner.needs_attention)).is_true()
	for tile in others:
		assert_bool(territory.has_ground_at_tile(tile)).is_false()
	assert_array(miner.get_miner_job()["dig_tiles"]).contains_exactly([gold])
	assert_int(territory.get_ore_health(gold)).is_equal(100)
	# He never swung at it.
	assert_int(miner.attack_count).is_equal(others.size() * 2)
	_run(miner, 3.0)
	assert_bool(miner.needs_attention()).is_true()

func test_with_auto_harvest_he_takes_the_gold_he_was_told_to_dig() -> void:
	var gold := Vector2i(20, SURFACE + 2)
	_open([], [gold])
	var miner := _miner(Vector2i(20, SURFACE - 1), 1)
	miner.auto_harvest = true
	_dig(miner, _column(20, SURFACE, SURFACE + 3))
	var is_harvesting := func() -> bool: return miner.get_miner_job()["job_type"] == MinerJobs.Type.HARVEST
	assert_bool(_run(miner, 30.0, is_harvesting)).is_true()
	assert_array(miner.get_miner_job()["assigned_ore_tiles"]).contains_exactly([gold])

func test_hidden_gold_right_beside_him_is_found_and_not_struck() -> void:
	var gold := Vector2i(21, SURFACE + 5)
	_open([Rect2i(20, SURFACE + 5, 1, 1)], [gold])
	var miner := _miner(Vector2i(20, SURFACE + 5), 1)
	_dig(miner, [gold])
	# Without exploring anything, as in the moment before his team's view catches up.
	for _tick in range(60):
		miner._physics_process(TICK)
	assert_int(miner.attack_count).is_equal(0)
	assert_bool(territory.is_ore_revealed_to_team(gold, LEFT)).is_true()
	assert_bool(miner.needs_attention()).is_true()

func test_a_cave_in_the_middle_of_a_job_is_skipped() -> void:
	_open([Rect2i(20, SURFACE + 2, 1, 2)])
	var miner := _miner(Vector2i(20, SURFACE - 1), 1)
	_dig(miner, _column(20, SURFACE, SURFACE + 5))
	assert_bool(_run(miner, 60.0, func() -> bool: return not miner.has_job())).is_true()
	for tile in _column(20, SURFACE, SURFACE + 5):
		assert_bool(territory.has_ground_at_tile(tile)).is_false()
