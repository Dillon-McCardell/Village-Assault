## Feature: miner-sprites
## What the Miner adds to troop sprites: a swing for every direction, the ground wearing
## away under it, chips that land on real ground, a sack of gold, and asking for attention.
extends GdUnitTestSuite

const GAME := preload("res://scenes/game.tscn")
const EMPTY: TroopSheet = preload("res://assets/troops/miner_lvl1.tres")
const LOADED: TroopSheet = preload("res://assets/troops/miner_loaded_lvl1.tres")
const Order = preload("res://scripts/test_unit.gd").TacticalOrder
const LEFT := GameState.Team.LEFT
const RIGHT := GameState.Team.RIGHT
const TICK := 1.0 / 60.0
const SURFACE := 8

var game: Node
var territory: TerritoryManager
var effects: DigEffects
var _port := NetworkManager.DEFAULT_PORT + 2500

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
	effects = game.get_node("DigEffects")
	effects.set_process(false)
	GameState.local_team = LEFT
	GameState._passive_income_timer.stop()
	_set_ground({}, [])

func after_test() -> void:
	game.free()
	get_tree().current_scene = null
	NetworkManager.shutdown()
	GameState.reset_all()

## Flat ground at SURFACE except in `columns`, with each Rect2i of `caves` dug out.
func _set_ground(columns: Dictionary, caves: Array) -> void:
	var heights: Array[int] = []
	for x in range(64):
		heights.append(columns.get(x, SURFACE))
	var dug: Array[Vector2i] = []
	for cave: Rect2i in caves:
		for x in range(cave.position.x, cave.end.x):
			for y in range(cave.position.y, cave.end.y):
				dug.append(Vector2i(x, y))
	territory.apply_test_terrain_layout(heights, dug, [] as Array[Vector2i])

func _add_gold(tile: Vector2i) -> void:
	territory.place_test_ore(tile)
	territory.reveal_ore_tiles_for_team(LEFT, [tile])

func _miner(tile: Vector2i, id: int = 1, team: int = LEFT) -> Node2D:
	game.spawn_unit(
		territory.stand_tile_to_world_position(tile), team, "troop_miner", id, game.get_troop_spawn_payload("troop_miner")
	)
	var miner: Node2D = game.get_unit_by_id(id)
	miner.set_physics_process(false)
	miner.first_swing_delay = 0.0
	miner.get_node("Sprite").set_process(false)
	miner.issue_tactical_order(Order.DEFEND)
	miner.get_node("Sprite").advance(TICK)
	game.team_vision.look(1.0)
	return miner

func _dig(miner: Node2D, tiles: Array) -> void:
	miner.set_miner_job(game.miner_jobs.make_dig(miner.unit_id, MinerJobs.to_tiles(tiles)))

## Runs him for up to `seconds`, or until `done`. Returns every animation shown, in order.
func _watch(miner: Node2D, seconds: float, done: Callable = func() -> bool: return false) -> Array[String]:
	var seen: Array[String] = []
	var sprite: MinerSprite = miner.get_node("Sprite")
	for _index in range(roundi(seconds / TICK)):
		miner._physics_process(TICK)
		sprite.advance(TICK)
		effects._process(TICK)
		if seen.is_empty() or seen[-1] != String(sprite.animation):
			seen.append(String(sprite.animation))
		if done.call():
			break
	return seen

func _has_struck(miner: Node2D, times: int = 1) -> Callable:
	return func() -> bool: return miner.attack_count >= times

# --- Swings ---

func test_both_sheets_hold_the_same_animations() -> void:
	assert_array(LOADED.animations.keys()).contains_exactly_in_any_order(EMPTY.animations.keys())
	for animation: StringName in EMPTY.animations:
		assert_float(LOADED.get_length(animation)).is_equal_approx(EMPTY.get_length(animation), 0.001)

## The tile to dig, seen from a Miner at (20, 12), with the air around him.
func test_he_swings_toward_the_tile_and_the_first_frame_lands_the_hit() -> void:
	var tunnel := Rect2i(18, 12, 3, 1)
	for case: Array in [
		[Vector2i(21, 12), [tunnel], "dig", false],
		[Vector2i(17, 12), [Rect2i(18, 12, 1, 1)], "dig", true, Vector2i(18, 12)],
		[Vector2i(20, 11), [tunnel], "dig_up", false],
		[Vector2i(20, 11), [Rect2i(20, 12, 1, 1)], "dig_up_shaft", false],
		[Vector2i(20, 13), [Rect2i(20, 12, 1, 1)], "dig_down", false],
		[Vector2i(21, 11), [tunnel, Rect2i(20, 11, 1, 1)], "dig_up_side", false],
		[Vector2i(21, 13), [tunnel, Rect2i(21, 12, 1, 1)], "dig_down_side", false],
	]:
		_set_ground({}, case[1])
		var miner := _miner(case[4] if case.size() > 4 else Vector2i(20, 12))
		_dig(miner, [case[0]])
		_watch(miner, 3.0, _has_struck(miner))
		var sprite: MinerSprite = miner.get_node("Sprite")
		assert_str(sprite.animation).override_failure_message("%s: %s" % [case, sprite.animation]).is_equal(case[2])
		assert_int(sprite._shown_frame).is_equal(int(EMPTY.animations[case[2]]["first"]))
		assert_bool(sprite.flip_h).override_failure_message(str(case)).is_equal(case[3])
		miner.free()

func test_beside_a_ladder_he_swings_without_his_boots_on_the_ground() -> void:
	_set_ground({}, [Rect2i(20, 8, 1, 6)])
	for y in range(8, 14):
		territory.place_ladder(Vector2i(20, y))
	var miner := _miner(Vector2i(20, 11))
	_dig(miner, [Vector2i(21, 11)])
	assert_array(_watch(miner, 3.0, _has_struck(miner))).contains(["dig_ladder"])

func test_steps_on_a_job_are_climbs_and_rolls_and_never_falls() -> void:
	_set_ground({18: 7, 19: 6, 20: 6, 21: 7}, [])
	var miner := _miner(Vector2i(16, 7))
	_dig(miner, [Vector2i(24, 8)])
	var seen := _watch(miner, 15.0, _has_struck(miner))
	assert_int(seen.count("climb")).is_equal(2)
	assert_int(seen.count("roll")).is_equal(2)
	assert_array(seen).not_contains(["fall", "land"])

func test_he_holds_up_a_ladder_and_sets_it_down() -> void:
	_set_ground({}, [Rect2i(20, 8, 1, 4)])
	var miner := _miner(Vector2i(19, 7))
	_dig(miner, [Vector2i(21, 11)])
	assert_array(_watch(miner, 12.0, _has_struck(miner))).contains(["place", "place_ready", "ladder"])

# --- The ground ---

func test_a_tile_shows_its_first_hit_and_forgets_it_when_it_breaks() -> void:
	_set_ground({}, [Rect2i(18, 12, 3, 1)])
	var tile := Vector2i(21, 12)
	var miner := _miner(Vector2i(20, 12))
	_dig(miner, [tile])
	_watch(miner, 3.0, _has_struck(miner))
	assert_dict(territory.get_dig_marks()).is_equal({tile: [Vector2i.LEFT, 0.5]})
	assert_int(effects.get_mark_stage(tile, 0.5)).is_equal(0)
	assert_int(effects.get_bit_count()).is_greater_equal(DigEffects.CHIPS_PER_HIT)
	_watch(miner, 3.0, _has_struck(miner, 2))
	assert_dict(territory.get_dig_marks()).is_empty()
	assert_bool(territory.is_walkable_air_tile(tile)).is_true()

func test_gold_wears_down_in_three_stages() -> void:
	var gold := Vector2i(20, SURFACE)
	_add_gold(gold)
	for case: Array in [[1.0, -1], [0.8, -1], [0.75, 1], [0.6, 1], [0.5, 2], [0.25, 3], [0.01, 3]]:
		assert_int(effects.get_mark_stage(gold, case[0])).is_equal(case[1])

func test_chips_and_pieces_come_to_rest_on_the_ground_that_is_there() -> void:
	# A tunnel that opens onto a pit, so some of it lands two tiles further down.
	_set_ground({}, [Rect2i(18, 12, 3, 1), Rect2i(18, 13, 1, 2)])
	_miner(Vector2i(20, 12))
	for _hit in range(6):
		territory.tile_hit.emit(Vector2i(21, 12), Vector2i.LEFT, 0.5)
	for bit in effects._bits:
		bit.stay = 100.0
	for _step in range(300):
		effects._process(TICK)
	var rows: Dictionary = {}
	for bit in effects._bits:
		assert_bool(effects._is_ground(bit.place)).is_false()
		assert_bool(effects._is_ground(bit.place + Vector2(0, 1))).is_true()
		rows[territory.world_to_tile(bit.place).y] = true
	assert_array(rows.keys()).contains_exactly_in_any_order([12, 14])

func test_loose_pieces_go_away_and_never_pile_up_without_limit() -> void:
	_miner(Vector2i(20, SURFACE - 1))
	for x in range(100):
		territory.tile_hit.emit(Vector2i(20, SURFACE), Vector2i.UP, 0.0)
	assert_int(effects.get_bit_count()).is_equal(DigEffects.MAX_BITS)
	for _step in range(300):
		effects._process(TICK)
	assert_int(effects.get_bit_count()).is_equal(0)

func test_an_unseen_enemy_miner_makes_no_chips_and_leaves_no_sack() -> void:
	# Everyone sees the surface, so this has to be underground.
	_set_ground({}, [Rect2i(43, 14, 3, 1)])
	_miner(Vector2i(12, SURFACE - 1))
	var enemy := _miner(Vector2i(45, 14), 2, RIGHT)
	_dig(enemy, [Vector2i(46, 14)])
	_watch(enemy, 4.0, _has_struck(enemy))
	assert_int(enemy.attack_count).is_equal(1)
	effects.leave_sack(enemy.position, RIGHT)
	assert_int(effects.get_bit_count()).is_equal(0)
	assert_int(effects.get_sack_count()).is_equal(0)
	assert_int(effects._flashes.size()).is_equal(0)

# --- Gold ---

func test_he_carries_a_sack_home_and_leaves_it_at_the_hall() -> void:
	var gold := Vector2i(12, SURFACE)
	_add_gold(gold)
	var miner := _miner(Vector2i(11, SURFACE - 1))
	var sprite: MinerSprite = miner.get_node("Sprite")
	miner.set_miner_job(game.miner_jobs.make_harvest(1, [gold] as Array[Vector2i]))
	assert_object(sprite.sheet).is_same(EMPTY)
	_watch(miner, 10.0, func() -> bool: return miner.get_runtime_snapshot_view()["cargo_full"])
	_watch(miner, 0.5)
	assert_object(sprite.sheet).is_same(LOADED)
	assert_object(sprite.texture).is_same(LOADED.texture)
	assert_int(effects.get_sack_count()).is_equal(0)
	var money := GameState.get_money_for_peer(1)
	_watch(miner, 20.0, func() -> bool: return GameState.get_money_for_peer(1) > money)
	assert_object(sprite.sheet).is_same(EMPTY)
	assert_int(effects.get_sack_count()).is_equal(1)
	_watch(miner, DigEffects.SACK_LIFE_SEC + 0.1)
	assert_int(effects.get_sack_count()).is_equal(0)

func test_he_calls_for_attention_when_gold_blocks_his_job() -> void:
	_add_gold(Vector2i(21, SURFACE))
	var miner := _miner(Vector2i(20, SURFACE - 1))
	var mark: Sprite2D = miner.get_node("Mark")
	_dig(miner, [Vector2i(21, SURFACE + 1)])
	assert_array(_watch(miner, 1.0)).contains(["call"])
	assert_bool(miner.needs_attention()).is_true()
	assert_bool(miner.is_blocked()).is_false()
	assert_bool(mark.visible).is_true()
	assert_str(miner.get_passive_status_text()).is_equal("Gold in the way")

	# Only his own player gets the mark.
	GameState.local_team = RIGHT
	_watch(miner, TICK)
	assert_bool(mark.visible).is_false()
	GameState.local_team = LEFT

	# Someone else opening another way ends it.
	territory.destroy_tile(Vector2i(22, SURFACE))
	territory.destroy_tile(Vector2i(22, SURFACE + 1))
	_watch(miner, 1.0)
	assert_bool(miner.needs_attention()).is_false()
	assert_bool(mark.visible).is_false()

func test_a_new_order_or_auto_harvest_ends_the_call() -> void:
	var gold := Vector2i(21, SURFACE)
	_add_gold(gold)
	var miner := _miner(Vector2i(20, SURFACE - 1))
	_dig(miner, [gold + Vector2i.DOWN])
	_watch(miner, 1.0)
	assert_bool(miner.needs_attention()).is_true()
	miner.issue_tactical_order(Order.DEFEND)
	_watch(miner, TICK)
	assert_bool(miner.needs_attention()).is_false()
	assert_bool(miner.get_node("Mark").visible).is_false()

	_dig(miner, [gold + Vector2i.DOWN])
	_watch(miner, 1.0)
	assert_bool(miner.needs_attention()).is_true()
	miner.auto_harvest = true
	_watch(miner, 1.0)
	assert_bool(miner.needs_attention()).is_false()
	assert_int(miner.get_miner_job()["job_type"]).is_equal(MinerJobs.Type.HARVEST)
	assert_array(miner.get_miner_job()["assigned_ore_tiles"]).contains_exactly([gold])

func test_without_gold_nearby_he_is_only_blocked() -> void:
	var miner := _miner(Vector2i(20, SURFACE - 1))
	_dig(miner, [Vector2i(21, SURFACE + 5)])
	assert_array(_watch(miner, 1.0)).contains(["blocked"])
	assert_bool(miner.is_blocked()).is_true()
	assert_bool(miner.get_node("Mark").visible).is_false()
	# Gold his team hasn't found must not give itself away.
	territory.place_test_ore(Vector2i(21, SURFACE + 4))
	_watch(miner, 1.0)
	assert_bool(miner.needs_attention()).is_false()

func test_in_a_low_tunnel_he_hops_instead_of_jumping() -> void:
	_set_ground({}, [Rect2i(18, 12, 3, 1)])
	_add_gold(Vector2i(21, 12))
	var miner := _miner(Vector2i(20, 12))
	_dig(miner, [Vector2i(22, 12)])
	var seen := _watch(miner, 1.0)
	assert_array(seen).contains(["call_low"])
	assert_array(seen).not_contains(["call"])
