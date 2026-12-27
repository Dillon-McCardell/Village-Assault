## Feature: troop-arrival
## Troops from the shop are summoned at a random spot behind their own Hall.
extends GdUnitTestSuite

const GAME := preload("res://scenes/game.tscn")
const Order = preload("res://scripts/test_unit.gd").TacticalOrder
const LEFT := GameState.Team.LEFT
const RIGHT := GameState.Team.RIGHT
const TICK := 1.0 / 60.0
const KINDS := {
	"troop_grunt": Vector2i(1, 1), "troop_scout": Vector2i(1, 1), "troop_ranger": Vector2i(1, 2),
	"troop_brute": Vector2i(2, 2), "troop_miner": Vector2i(1, 1),
}

var game: Node
var territory: TerritoryManager
var _port := NetworkManager.DEFAULT_PORT + 1960

func _start(width: int = 64) -> void:
	NetworkManager.shutdown()
	GameState.reset_all()
	assert_int(NetworkManager.host(_port)).is_equal(OK)
	_port += 1
	GameState.set_world_settings(width, 24, 33, false)
	game = GAME.instantiate()
	get_tree().root.add_child(game)
	get_tree().current_scene = game
	territory = game.territory_manager

func after_test() -> void:
	if is_instance_valid(game):
		game.free()
	get_tree().current_scene = null
	NetworkManager.shutdown()
	GameState.reset_all()

func _buy(kind: String, team: int = LEFT) -> Node2D:
	GameState.enqueue_spawn({"peer_id": 1, "item_id": kind, "team": team})
	game._process_spawn_queue()
	return game.units_root.get_child(game.units_root.get_child_count() - 1)

func _assert_behind_hall(troop: Node2D, team: int) -> void:
	var hall := territory.get_hall_foundation(team)
	var body: Rect2 = troop.get_hit_rect()
	var where := "%s at %s for team %d" % [troop.item_id, troop.position, team]
	var low := 0.0 if team == LEFT else hall.end.x * 16.0
	var high := hall.position.x * 16.0 if team == LEFT else territory.grid_width * 16.0
	assert_bool(body.position.x >= low and body.end.x <= high).override_failure_message(where).is_true()
	assert_float(troop.position.y).override_failure_message(where).is_equal(hall.position.y * 16.0)

func test_the_size_used_to_find_a_spot_matches_the_troop() -> void:
	_start()
	for kind in KINDS:
		assert_vector(game._get_troop_size_tiles(kind)).is_equal(KINDS[kind])
		var troop := _buy(kind)
		assert_int(troop._troop_occupancy_width_tiles).is_equal(KINDS[kind].x)
		assert_int(troop._troop_occupancy_height_tiles).is_equal(KINDS[kind].y)

func test_every_troop_arrives_between_its_hall_and_the_edge_of_the_map() -> void:
	for width in [32, 64, 160]:
		_start(width)
		for team in [LEFT, RIGHT]:
			for kind in KINDS:
				for _copy in range(4):
					var troop := _buy(kind, team)
					_assert_behind_hall(troop, team)
					troop._physics_process(TICK)
					_assert_behind_hall(troop, team)
		after_test()

func test_spots_are_random_cover_the_whole_space_and_never_repeat() -> void:
	_start()
	var seen: Dictionary = {}
	for _copy in range(60):
		var troop := _buy("troop_grunt")
		assert_bool(seen.has(troop.position)).is_false()
		seen[troop.position] = true
	var xs: Array = seen.keys().map(func(spot: Vector2) -> float: return spot.x)
	assert_float(xs.min()).is_less(12.0)
	assert_float(xs.max()).is_greater(52.0)
	# Not only the middles of the blocks.
	assert_int(xs.filter(func(x: float) -> bool: return fposmod(x, 16.0) != 8.0).size()).is_greater(30)

func test_they_stay_where_they_arrived_until_they_get_an_order() -> void:
	_start()
	for kind in KINDS:
		var troop := _buy(kind)
		troop.set_physics_process(false)
		troop.position.x = 27.0
		troop._arrival_spot = troop.position
		for _tick in range(60):
			troop._physics_process(TICK)
		assert_float(troop.position.x).is_equal(27.0)
		troop.issue_tactical_order(Order.MOVE, Vector2i(3, territory.get_hall_foundation(LEFT).position.y - 1))
		for _tick in range(240):
			troop._physics_process(TICK)
		assert_float(troop.position.x).is_equal(3.0 * 16.0 + KINDS[kind].x * 8.0)

func test_dug_out_ground_never_puts_anyone_in_a_block_or_off_the_map() -> void:
	_start()
	var ground := territory.get_hall_foundation(LEFT).position.y
	# One block left at the usual height, then none.
	for columns in [[0, 1, 3], [2]]:
		for column in columns:
			for y in range(ground, ground + 3):
				territory.apply_tile_damage(Vector2i(column, y), 10000)
		for kind in KINDS:
			for _copy in range(6):
				var troop := _buy(kind)
				var body: Rect2 = troop.get_hit_rect().grow(-0.01)
				assert_float(body.position.x).is_greater_equal(0.0)
				for x in range(floori(body.position.x / 16.0), floori(body.end.x / 16.0) + 1):
					for y in range(floori(body.position.y / 16.0), floori(body.end.y / 16.0) + 1):
						assert_bool(territory.has_ground_at_tile(Vector2i(x, y))).override_failure_message(
							"%s inside %s" % [kind, Vector2i(x, y)]
						).is_false()
				assert_bool(territory.has_ground_at_tile(territory.world_to_tile(troop.position + Vector2(-1.0, 1.0)))
					or territory.has_ground_at_tile(territory.world_to_tile(troop.position + Vector2(1.0, 1.0)))).is_true()

func test_the_smoke_hides_a_new_troop_and_plays_once() -> void:
	_start()
	var smoke: SummonSmoke = game.get_node("Smoke")
	for kind in ["troop_grunt", "troop_brute", "troop_miner"]:
		var troop := _buy(kind)
		var picture: Node2D = troop.get_node("Sprite") if troop.has_node("Sprite") else troop.get_node("Body")
		troop._process(0.0)
		assert_int(smoke.get_count()).is_equal(1)
		assert_bool(picture.visible).is_false()
		troop._process(0.41)
		troop._process(0.01)
		assert_bool(picture.visible).is_true()
		assert_int(smoke.get_count()).is_equal(1)
		smoke._process(SummonSmoke.LENGTH_SEC)
		assert_int(smoke.get_count()).is_equal(0)
		troop._process(3.0)
		assert_float(troop.arrival_age).is_equal(INF)

func test_a_fight_or_an_order_cuts_the_entrance_short() -> void:
	_start()
	for index in range(3):
		var troop := _buy("troop_grunt")
		var sprite: TroopSprite = troop.get_node("Sprite")
		troop.set_physics_process(false)
		troop._process(0.1)
		assert_bool(sprite.visible).is_false()
		match index:
			0: troop.issue_tactical_order(Order.ADVANCE)
			1: troop.take_damage(1)
			2: troop.take_heavy_blow(1, 1.0)
		troop._process(0.01)
		assert_bool(sprite.visible).is_true()
		sprite.advance(0.4)
		assert_str(String(sprite.animation)).is_not_equal("arrive")

func test_the_grunt_strikes_a_pose_as_the_smoke_clears() -> void:
	_start()
	var troop := _buy("troop_grunt")
	var sprite: TroopSprite = troop.get_node("Sprite")
	troop.set_physics_process(false)
	troop._process(0.45)
	sprite.advance(TICK)
	assert_str(String(sprite.animation)).is_equal("arrive")
	troop._process(0.7)
	sprite.advance(TICK)
	assert_str(String(sprite.animation)).is_equal("idle")

func test_troops_that_were_not_bought_do_not_arrive_in_smoke() -> void:
	_start()
	game.spawn_unit(territory.get_next_spawn_position_for_team(LEFT), LEFT, "troop_grunt", 900, game.get_troop_spawn_payload("troop_grunt"))
	var troop: Node2D = game.get_unit_by_id(900)
	troop._process(TICK)
	assert_int(game.get_node("Smoke").get_count()).is_equal(0)
	assert_bool(troop.get_node("Sprite").visible).is_true()
