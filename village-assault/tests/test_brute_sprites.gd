## Feature: brute-sprites
## What the Brute's size adds to troop sprites: steps of two blocks, ladders under one
## half of him, standing half over a drop, and a blow with a windup.
extends GdUnitTestSuite

const GAME := preload("res://scenes/game.tscn")
const SHEET: TroopSheet = preload("res://assets/troops/brute_lvl1.tres")
const Order = preload("res://scripts/test_unit.gd").TacticalOrder
const LEFT := GameState.Team.LEFT
const RIGHT := GameState.Team.RIGHT
const TICK := 1.0 / 60.0

var game: Node
var territory: TerritoryManager
var _image: Image
var _port := NetworkManager.DEFAULT_PORT + 2300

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
	_image = SHEET.texture.get_image()
	_set_ground({})

func after_test() -> void:
	game.free()
	get_tree().current_scene = null
	NetworkManager.shutdown()
	GameState.reset_all()

func _set_ground(columns: Dictionary, dug: Array[Vector2i] = []) -> void:
	var heights: Array[int] = []
	for x in range(64):
		heights.append(columns.get(x, 12))
	territory.apply_test_terrain_layout(heights, dug, [] as Array[Vector2i])

func _troop(kind: String, tile: Vector2i, id: int, team: int) -> Node2D:
	game.spawn_unit(territory.stand_tile_to_world_position(tile), team, kind, id, game.get_troop_spawn_payload(kind))
	var troop: Node2D = game.get_unit_by_id(id)
	troop.set_physics_process(false)
	troop.first_swing_delay = 0.0
	troop.position = territory.troop_stand_tile_to_world_position(tile, troop._troop_occupancy_width_tiles)
	troop.get_node("Sprite").set_process(false)
	troop.issue_tactical_order(Order.DEFEND)
	troop.get_node("Sprite").advance(TICK)
	game._invalidate_combat_cache()
	return troop

func _tick(troops: Array) -> void:
	for troop in troops:
		if is_instance_valid(troop) and troop.is_alive():
			troop._physics_process(TICK)
	for troop in troops:
		if is_instance_valid(troop) and troop.is_alive():
			troop.get_node("Sprite").advance(TICK)

## Every animation shown on the way, in order.
func _watch(troops: Array, seconds: float, check: Callable = Callable()) -> Array[String]:
	var seen: Array[String] = []
	var sprite: TroopSprite = troops[0].get_node("Sprite")
	for _index in range(roundi(seconds / TICK)):
		_tick(troops)
		if seen.is_empty() or seen[-1] != String(sprite.animation):
			seen.append(String(sprite.animation))
		if check.is_valid():
			check.call()
	return seen

## World columns of his pixels in the two rows his boots stand in.
func _boot_columns(brute: Node2D) -> PackedFloat32Array:
	var sprite: TroopSprite = brute.get_node("Sprite")
	var columns := PackedFloat32Array()
	var region := Rect2i(sprite.region_rect)
	for x in range(region.size.x):
		var source := region.size.x - 1 - x if sprite.flip_h else x
		if _image.get_pixel(region.position.x + source, region.position.y + SHEET.foot.y - 2).a > 0.0:
			columns.append(brute.position.x + sprite.position.x + sprite.offset.x + x)
	return columns

func _dig_shaft(ladder_column: int) -> void:
	var dug: Array[Vector2i] = []
	for y in range(12, 18):
		dug.append_array([Vector2i(20, y), Vector2i(21, y)])
	_set_ground({}, dug)
	for y in range(12, 18):
		territory.place_ladder(Vector2i(ladder_column, y))

func test_every_animation_fits_the_timing_the_game_gives_it() -> void:
	var brute := _troop("troop_brute", Vector2i(20, 11), 1, LEFT)
	assert_float(SHEET.get_length(&"walk") * brute.speed).is_equal_approx(32.0, 0.5)
	for animation: StringName in [&"attack", &"attack_up", &"attack_down", &"ladder_up", &"ladder_down"]:
		assert_float(SHEET.get_length(animation)).override_failure_message(animation).is_equal_approx(brute.attack_interval, 0.01)
	assert_float(SHEET.get_length(&"climb")).is_equal_approx(brute.climb_sec, 0.01)
	assert_float(SHEET.get_length(&"climb_two")).is_equal_approx(brute.climb_two_sec, 0.01)
	assert_float(SHEET.get_length(&"roll")).is_equal_approx(brute.drop_sec, 0.01)
	assert_float(SHEET.get_length(&"roll_two")).is_equal_approx(brute.drop_two_sec, 0.01)
	assert_float(SHEET.get_length(&"arrive") + brute.ARRIVAL_HIDDEN_SEC).is_less(brute.ARRIVAL_OVER_SEC)
	for animation: StringName in [&"ladder", &"ladder_high", &"ladder_top"]:
		assert_int(SHEET.animations[animation]["durations"].size()).is_equal(16)
	assert_int(SHEET.width_tiles).is_equal(brute._troop_occupancy_width_tiles)

func test_his_size_and_hitbox_are_what_they_were() -> void:
	var brute := _troop("troop_brute", Vector2i(20, 11), 1, LEFT)
	assert_bool(brute.get_node("Body").visible).is_false()
	assert_vector(brute.get_hit_rect().size).is_equal(Vector2(32, 32))
	assert_vector(brute._selection_body_rect().size).is_equal(Vector2(32, 32))

func test_steps_of_one_and_two_blocks_each_have_their_own_animation() -> void:
	for team in [LEFT, RIGHT]:
		var columns := {}
		for x in range(14, 32):
			columns[x] = 11 if x < 20 else (9 if x < 27 else 10)
		_set_ground(columns)
		var brute := _troop("troop_brute", Vector2i(9 if team == LEFT else 36, 11), team, team)
		brute.issue_tactical_order(Order.MOVE, Vector2i(36 if team == LEFT else 9, 11))
		var seen := _watch([brute], 22.0)
		var expected: Array[String] = ["walk", "climb", "walk", "climb_two", "walk", "roll", "walk", "roll_two", "walk", "idle"]
		if team == RIGHT:
			expected = ["walk", "climb_two", "walk", "climb", "walk", "roll_two", "walk", "roll", "walk", "idle"]
		assert_array(seen).is_equal(expected)
		assert_float(brute.position.x).is_equal(37 * 16.0 if team == LEFT else 10 * 16.0)
		brute.free()

## His pixels inside solid ground right now, apart from the mace held out in front.
func _pixels_in_ground(brute: Node2D) -> int:
	var sprite: TroopSprite = brute.get_node("Sprite")
	var region := Rect2i(sprite.region_rect)
	var corner: Vector2 = brute.position + sprite.position + sprite.offset
	var count := 0
	for x in range(SHEET.foot.x - 16, SHEET.foot.x + 15):
		for y in range(SHEET.foot.y - 34, SHEET.foot.y):
			var source := region.size.x - 1 - x if sprite.flip_h else x
			if _image.get_pixel(region.position.x + source, region.position.y + y).a > 0.0 \
					and territory.has_ground_at_tile(territory.world_to_tile(corner + Vector2(x + 0.5, y + 0.5))):
				count += 1
	return count

func test_he_is_never_drawn_inside_the_ground_on_steps_and_ladders() -> void:
	var worst: Dictionary = {}
	for team in [LEFT, RIGHT]:
		var columns := {}
		for x in range(14, 32):
			columns[x] = 11 if x < 20 else (9 if x < 27 else 10)
		_set_ground(columns)
		var brute := _troop("troop_brute", Vector2i(9 if team == LEFT else 36, 11), team, team)
		brute.issue_tactical_order(Order.MOVE, Vector2i(36 if team == LEFT else 9, 11))
		var check := func() -> void:
			var animation: StringName = brute.get_node("Sprite").animation
			worst[animation] = maxi(worst.get(animation, 0), _pixels_in_ground(brute))
		_watch([brute], 22.0, check)
		brute.free()
	assert_array(worst.keys()).contains([&"climb", &"climb_two", &"roll", &"roll_two"])
	for animation: StringName in worst:
		# A little outline or dust may touch the edge.
		assert_int(worst[animation]).override_failure_message("%s: %d pixels" % [animation, worst[animation]]).is_less(9)

func test_a_two_block_step_takes_as_long_as_it_is_drawn() -> void:
	_set_ground({22: 10, 23: 10, 24: 10, 25: 10})
	var brute := _troop("troop_brute", Vector2i(20, 11), 1, LEFT)
	brute.issue_tactical_order(Order.ADVANCE)
	var seconds := 0.0
	while brute.position.y > 160.0 and seconds < 3.0:
		_tick([brute])
		seconds += TICK
	assert_float(seconds).is_equal_approx(brute.climb_two_sec, 0.05)
	assert_float(brute.position.x).is_equal(22 * 16.0)

func test_both_boots_stay_on_the_ground_beside_a_drop() -> void:
	# He really stands half over it: the ground ends right under his middle.
	_set_ground({21: 15, 22: 15, 23: 15})
	for x in [320.0, 336.0]:
		var brute := _troop("troop_brute", Vector2i(19, 11), int(x), LEFT)
		brute.position.x = x
		for _index in range(5):
			brute.get_node("Sprite").advance(TICK)
		var boots := _boot_columns(brute)
		assert_float(boots[-1]).override_failure_message("a boot hangs over the edge from %s" % x).is_less(337.0)
		brute.free()

func test_he_climbs_a_ladder_under_either_half_of_him() -> void:
	for column in [20, 21]:
		_dig_shaft(column)
		var brute := _troop("troop_brute", Vector2i(17, 11), column, LEFT)
		var sprite: TroopSprite = brute.get_node("Sprite")
		var flips: Dictionary = {}
		var check := func() -> void:
			if sprite._is_ladder_animation():
				flips[sprite.flip_h] = true
		brute.issue_tactical_order(Order.MOVE, Vector2i(20, 17))
		var down := _watch([brute], 9.0, check)
		assert_array(down).contains(["ladder_top", "ladder_high", "ladder"])
		assert_vector(brute.position).is_equal(Vector2(336, 288))
		brute.issue_tactical_order(Order.MOVE, Vector2i(25, 11))
		var up := _watch([brute], 9.0, check)
		assert_array(up).is_equal(["ladder", "ladder_high", "ladder_top", "walk", "idle"] as Array[String])
		# He is drawn with the ladder on his left, so he's mirrored for the other side.
		assert_array(flips.keys()).is_equal([column == 21])
		brute.free()

func test_climbing_shows_one_frame_per_pixel_and_never_slips() -> void:
	_dig_shaft(20)
	var brute := _troop("troop_brute", Vector2i(20, 17), 1, LEFT)
	var sprite: TroopSprite = brute.get_node("Sprite")
	brute.issue_tactical_order(Order.MOVE, Vector2i(25, 11))
	for _index in range(120):
		_tick([brute])
		if sprite.animation == &"ladder":
			var climbed := posmod(int(floorf(288.0 - brute.position.y + 0.01)), 16)
			assert_int(sprite._shown_frame - int(SHEET.animations["ladder"]["first"])).is_equal(climbed)
			# The drawing sits on whole pixels, level with the rungs.
			assert_float(fposmod(brute.position.y + sprite.position.y + climbed, 16.0)).is_equal_approx(0.0, 0.01)

func test_the_mace_connects_on_the_frame_that_hurts() -> void:
	for case in [[&"attack", {}, 22], [&"attack_up", {22: 11, 23: 11, 24: 11, 25: 11}, 22], [&"attack_down", {22: 13, 23: 13, 24: 13, 25: 13}, 22]]:
		_set_ground(case[1])
		var brute := _troop("troop_brute", Vector2i(20, 11), 1, LEFT)
		var enemy := _troop("troop_grunt", Vector2i(case[2], case[1].get(22, 12) - 1), 2, RIGHT)
		var sprite: TroopSprite = brute.get_node("Sprite")
		for _index in range(70):
			_tick([brute])
			if enemy.current_health < 10:
				break
			assert_str(sprite.animation).is_equal(case[0])
		assert_int(enemy.current_health).is_equal(4)
		# The swing's hit is drawn 0.9 s in, for a tenth of a second.
		var before := SHEET.get_frame(case[0], brute.blow_windup - 0.02)
		assert_int(sprite._shown_frame).is_equal(before + 1)
		brute.free()
		enemy.free()

func test_a_hit_never_hides_his_blow_but_shows_afterward() -> void:
	var brute := _troop("troop_brute", Vector2i(20, 11), 1, LEFT)
	var enemy := _troop("troop_grunt", Vector2i(22, 11), 2, RIGHT)
	enemy.max_health = 100
	enemy.current_health = 100
	enemy.can_be_knocked_down = false
	var shown: Dictionary = {}
	for index in range(170):
		if index % 10 == 0:
			brute.take_damage(1, 1.0)
		_tick([brute])
		shown[brute.get_node("Sprite").animation] = shown.get(brute.get_node("Sprite").animation, index)
	assert_array(shown.keys()).contains_exactly([&"attack", &"hurt"])
	assert_float(shown[&"hurt"] * TICK).is_greater_equal(brute.blow_windup + brute.blow_recovery)
	assert_int(enemy.current_health).is_equal(94)

func test_a_called_off_blow_stops_right_away() -> void:
	var brute := _troop("troop_brute", Vector2i(30, 11), 1, LEFT)
	_troop("troop_grunt", Vector2i(32, 11), 2, RIGHT)
	_watch([brute], 0.5)
	assert_str(brute.get_node("Sprite").animation).is_equal("attack")
	brute.issue_tactical_order(Order.RETREAT)
	_watch([brute], 0.1)
	assert_str(brute.get_node("Sprite").animation).is_equal("walk")

func test_ladder_fights_aim_up_and_down_and_stay_clear_of_each_other() -> void:
	for is_up in [true, false]:
		_dig_shaft(20)
		var brute := _troop("troop_brute", Vector2i(20, 17), 1, LEFT)
		var grunt := _troop("troop_grunt", Vector2i(20, 17), 2, RIGHT)
		brute.position.y = 256.0
		grunt.position = Vector2(328, 240 if is_up else 272)
		grunt.max_health = 100
		grunt.current_health = 100
		game._invalidate_combat_cache()
		_watch([brute, grunt], 0.6)
		var sprite: TroopSprite = brute.get_node("Sprite")
		var other: TroopSprite = grunt.get_node("Sprite")
		assert_str(String(sprite.animation)).is_equal("ladder_up" if is_up else "ladder_down")
		assert_str(String(other.animation)).is_equal("ladder_down" if is_up else "ladder_up")
		var gap := absf(brute.position.y + sprite._ladder_shift - grunt.position.y - other._ladder_shift)
		assert_float(gap).is_equal(40.0 if is_up else 24.0)
		brute.free()
		grunt.free()

func test_falling_lands_in_a_crouch_even_with_one_boot_over_a_hole() -> void:
	# The ground goes, except for one block under his right half further down.
	var columns := {}
	for x in range(14, 30):
		columns[x] = 18
	columns[21] = 16
	var brute := _troop("troop_brute", Vector2i(20, 11), 1, LEFT)
	_set_ground(columns)
	var seen := _watch([brute], 1.6)
	assert_array(seen).contains(["fall", "land", "idle"])
	assert_float(brute.position.y).is_equal(256.0)

func test_he_dies_on_his_knees_and_the_picture_is_not_a_unit() -> void:
	var brute := _troop("troop_brute", Vector2i(20, 11), 1, LEFT)
	brute.take_damage(1000)
	var remains: TroopRemains = game.get_node("Remains")
	assert_int(remains.get_count()).is_equal(1)
	assert_object(remains._remains[0].sheet).is_same(SHEET)
	assert_float(remains._remains[0].floor_y).is_equal(192.0)

func test_he_makes_room_for_his_mace_beside_a_wall() -> void:
	_set_ground({22: 9, 23: 9, 24: 9})
	var brute := _troop("troop_brute", Vector2i(20, 11), 1, LEFT)
	_watch([brute], 0.6)
	assert_float(brute.get_node("Sprite").position.x).is_equal(-TroopSprite.WALL_STEP_BACK)
	# Only the picture moves.
	assert_float(brute.position.x).is_equal(336.0)
