## Feature: mining-rules
## MiningSelection and MinerJobs by themselves: marking tiles, and sharing out the work.
## test_mining_selection.gd covers the same rules through real clicks in the game.
extends GdUnitTestSuite

const TERRAIN_TEST_HARNESS: GDScript = preload("res://scripts/testing/terrain_test_harness.gd")
const MINER := preload("res://scenes/troops/troop_miner.tscn")
const State := MiningSelection.State
const LEFT := GameState.Team.LEFT
const RIGHT := GameState.Team.RIGHT
const SURFACE := 8

var _harness: RefCounted = TERRAIN_TEST_HARNESS.new()
var territory: TerritoryManager
var menu: MiningMenu
var selection: MiningSelection
var units: Node2D
var jobs: MinerJobs
var changes: int = 0

func before_test() -> void:
	_harness.reset_runtime_state()
	GameState.set_world_settings(32, 20, 1)
	territory = _harness.create_manager()
	_harness.mount_manager(territory)
	var heights: Array[int] = []
	heights.resize(32)
	heights.fill(SURFACE)
	territory.apply_test_terrain_layout(heights, [], [])
	GameState.local_team = LEFT
	GameState.set_match_state(GameState.MatchPhase.ACTIVE, GameState.Team.NONE)
	menu = MiningMenu.new()
	add_child(menu)
	units = Node2D.new()
	territory.add_child(units)
	selection = MiningSelection.new(territory, menu)
	jobs = MinerJobs.new(territory, units)
	changes = 0
	selection.changed.connect(func() -> void: changes += 1)

func after_test() -> void:
	menu.free()
	_harness.clear_manager(territory)
	_harness.reset_runtime_state()

func _miner(unit_id: int, column: int, team: int = LEFT) -> Node2D:
	var miner: Node2D = MINER.instantiate()
	miner.name = "Troop_%d" % unit_id
	miner.unit_id = unit_id
	miner.item_id = "troop_miner"
	miner.team = team
	miner.position = territory.stand_tile_to_world_position(Vector2i(column, SURFACE - 1))
	miner.set_physics_process(false)
	units.add_child(miner)
	return miner

func _column(x: int, depth: int) -> Array[Vector2i]:
	var tiles: Array[Vector2i] = []
	for y in range(depth):
		tiles.append(Vector2i(x, SURFACE + y))
	return tiles

func test_a_stroke_does_to_every_tile_what_it_did_to_the_first() -> void:
	var tiles := _column(10, 3)
	selection.begin([1] as Array[int], State.SELECTING_DIG)
	selection.begin_stroke(tiles[1])
	selection.end_stroke()

	# Starts on a bare tile, so it marks, and leaves the marked one alone.
	selection.begin_stroke(tiles[0])
	selection.drag_to(tiles[1])
	selection.drag_to(tiles[2])
	selection.drag_to(tiles[1])
	assert_array(selection.dig_tiles.keys()).contains_exactly_in_any_order(tiles)
	selection.end_stroke()

	selection.begin_stroke(tiles[2])
	selection.drag_to(tiles[1])
	selection.drag_to(tiles[2])
	assert_array(selection.dig_tiles.keys()).contains_exactly([tiles[0]])

	selection.end_stroke()
	selection.drag_to(tiles[0])
	assert_array(selection.dig_tiles.keys()).contains_exactly([tiles[0]])

func test_an_order_leaves_out_tiles_nobody_can_reach() -> void:
	selection.begin([3, 1] as Array[int], State.SELECTING_DIG)
	var buried := Vector2i(20, SURFACE + 4)
	for tile: Vector2i in [buried] + _column(10, 2):
		selection.toggle_dig(tile)
	assert_array(selection.unreachable_tiles.keys()).contains_exactly([buried])

	var order := selection.take_order()
	assert_array(order["unit_ids"]).contains_exactly([1, 3])
	assert_int(order["job_type"]).is_equal(MinerJobs.Type.DIG)
	assert_array(order["tiles"]).contains_exactly(_column(10, 2))
	assert_int(selection.state).is_equal(State.CONFIRMED)
	assert_dict(selection.dig_tiles).is_empty()
	assert_dict(selection.take_order()).is_empty()

func test_editing_a_miner_starts_from_the_job_it_has() -> void:
	_miner(1, 5)
	jobs.assign(1, jobs.make_dig(1, _column(10, 2), true))
	selection.edit(1, jobs.get_job(1))
	assert_int(selection.state).is_equal(State.JOB_PROMPT)
	assert_array(selection.dig_tiles.keys()).contains_exactly(_column(10, 2))
	assert_bool(menu.get_job_auto_checkbox().button_pressed).is_true()

	jobs.assign(1, jobs.make_harvest(1, [Vector2i(12, 12), Vector2i(4, 13)] as Array[Vector2i]))
	selection.edit(1, jobs.get_job(1))
	assert_dict(selection.dig_tiles).is_empty()
	assert_array(selection.ore_tiles.keys()).contains_exactly([Vector2i(12, 12), Vector2i(4, 13)])

func test_starting_and_ending_leaves_nothing_behind() -> void:
	for end: Callable in [
		func() -> void: selection.cancel(false),
		func() -> void: selection.take_order(),
		func() -> void: selection.pick_from([]),
		func() -> void: selection.begin([2] as Array[int], State.SELECTING_HARVEST),
		func() -> void: selection.edit(2, {}),
	]:
		selection.begin([1] as Array[int], State.SELECTING_DIG)
		selection.choose_dig(false)
		selection.begin_stroke(Vector2i(10, SURFACE))
		selection.toggle_dig(Vector2i(20, SURFACE + 4))
		end.call()
		assert_dict(selection.dig_tiles).is_empty()
		assert_dict(selection.unreachable_tiles).is_empty()
		assert_array(selection.unit_ids).not_contains([1])
		selection.drag_to(Vector2i(11, SURFACE))
		assert_dict(selection.dig_tiles).is_empty()

func test_cancelling_keeps_showing_jobs_only_if_there_are_any() -> void:
	selection.begin([1] as Array[int], State.SELECTING_DIG)
	selection.cancel(true)
	assert_int(selection.state).is_equal(State.CONFIRMED)
	assert_bool(selection.is_active()).is_false()
	selection.cancel(false)
	assert_int(selection.state).is_equal(State.INACTIVE)

func test_the_last_chosen_miner_dying_cancels_the_selection() -> void:
	selection.begin([1, 2] as Array[int], State.SELECTING_DIG)
	selection.keep_only({2: true, 9: true}, false)
	assert_array(selection.unit_ids).contains_exactly([2])
	assert_int(selection.state).is_equal(State.SELECTING_DIG)
	selection.keep_only({9: true}, false)
	assert_int(selection.state).is_equal(State.INACTIVE)
	assert_bool(menu.is_draft_active()).is_false()

func test_an_explored_cave_drops_out_of_the_marks() -> void:
	var cave := Vector2i(10, SURFACE + 3)
	territory.destroy_tile(cave)
	selection.begin([1] as Array[int], State.SELECTING_DIG)
	assert_bool(selection.toggle_dig(cave)).is_true()
	assert_bool(selection.toggle_dig(cave + Vector2i.DOWN)).is_true()
	selection.drop_explored_caves()
	assert_int(selection.dig_tiles.size()).is_equal(2)

	territory.fog.reveal_fog_tiles_for_team(LEFT, [cave])
	selection.drop_explored_caves()
	assert_array(selection.dig_tiles.keys()).contains_exactly([cave + Vector2i.DOWN])

## The overlay layers are slow to rebuild and draw() runs every tick.
func test_drawing_again_without_a_change_touches_nothing() -> void:
	selection.begin([1] as Array[int], State.SELECTING_DIG)
	selection.toggle_dig(Vector2i(10, SURFACE))
	selection.draw({}, {})
	var revision := territory.mining_overlay_revision
	selection.draw({}, {})
	assert_int(territory.mining_overlay_revision).is_equal(revision)
	assert_int(territory.tile_map.get_used_cells(TerritoryManager.MINING_DRAFT_LAYER).size()).is_equal(1)

	# Someone else clearing the layers brings the marks back.
	territory.clear_mining_selection_visuals()
	selection.draw({}, {})
	assert_int(territory.tile_map.get_used_cells(TerritoryManager.MINING_DRAFT_LAYER).size()).is_equal(1)

func test_work_goes_to_the_nearest_miner_and_ties_never_depend_on_luck() -> void:
	_miner(2, 10)
	_miner(1, 14)
	var near_each: Array[Vector2i] = [Vector2i(9, SURFACE), Vector2i(15, SURFACE)]
	assert_dict(jobs.assign_group([2, 1], MinerJobs.Type.DIG, near_each, false, LEFT)).is_equal(
		{1: [near_each[1]] as Array[Vector2i], 2: [near_each[0]] as Array[Vector2i]}
	)
	# Exactly between them: the lower id takes the first, then the other has less to do.
	var between: Array[Vector2i] = [Vector2i(12, SURFACE), Vector2i(12, SURFACE + 1)]
	var shares := jobs.assign_group([2, 1], MinerJobs.Type.DIG, between, false, LEFT)
	assert_array(shares[1]).contains([between[0]])
	assert_int(int(jobs.get_job(1)["job_type"])).is_equal(MinerJobs.Type.DIG)

func test_a_group_order_is_refused_whole() -> void:
	_miner(1, 10)
	_miner(2, 14, RIGHT)
	var tiles := _column(10, 1)
	assert_dict(jobs.assign_group([1, 2], MinerJobs.Type.DIG, tiles, false, LEFT)).is_empty()
	assert_dict(jobs.assign_group([1, 7], MinerJobs.Type.DIG, tiles, false, LEFT)).is_empty()
	assert_dict(jobs.assign_group([1], MinerJobs.Type.DIG, [Vector2i(10, 2)] as Array[Vector2i], false, LEFT)).is_empty()
	assert_dict(jobs.assign_group([1], MinerJobs.Type.HARVEST, tiles, false, LEFT)).is_empty()
	assert_dict(jobs.assign_group([1], MinerJobs.Type.DIG, tiles, false, GameState.Team.NONE)).is_empty()
	GameState.set_match_state(GameState.MatchPhase.FINISHED, LEFT)
	assert_dict(jobs.assign_group([1], MinerJobs.Type.DIG, tiles, false, LEFT)).is_empty()
	assert_int(int(jobs.get_job(1)["job_type"])).is_equal(MinerJobs.Type.IDLE)

func test_miners_are_listed_by_team_and_only_while_alive() -> void:
	_miner(3, 10)
	_miner(1, 12)
	_miner(2, 14, RIGHT)
	_miner(4, 16).current_health = 0
	assert_array(jobs.get_miners(LEFT).map(func(m: Dictionary) -> int: return m["unit_id"])).contains_exactly([1, 3])
	assert_bool(jobs.has_work(LEFT)).is_false()
	jobs.assign(3, jobs.make_dig(3, _column(10, 1), false))
	assert_bool(jobs.has_work(LEFT)).is_true()
	assert_bool(jobs.has_work(RIGHT)).is_false()
	assert_dict(jobs.get_assigned_dig_tiles(LEFT)).is_equal({3: {Vector2i(10, SURFACE): true}})

func test_new_miners_get_a_color_nobody_has() -> void:
	for i in range(MinerJobs.COLORS.size() - 1):
		_miner(i + 1, 5 + i).set_miner_top_color(MinerJobs.COLORS[i])
	assert_that(jobs.pick_color()).is_equal(MinerJobs.COLORS[-1])
	_miner(50, 20).set_miner_top_color(MinerJobs.COLORS[-1])
	assert_that(jobs.pick_color()).is_equal(MinerJobs.COLORS[0])
