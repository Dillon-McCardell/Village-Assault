extends GdUnitTestSuite

## Groups that share one real position are drawn as a crowd (TroopCrowd).

const GAME := preload("res://scenes/game.tscn")
const Order = preload("res://scripts/test_unit.gd").TacticalOrder
const LEFT := GameState.Team.LEFT
const RIGHT := GameState.Team.RIGHT
const TICK := 1.0 / 60.0
const TYPES := ["troop_grunt", "troop_scout", "troop_miner", "troop_ranger", "troop_brute"]

var game: Node
var territory: TerritoryManager
var crowd: TroopCrowd
var _port := NetworkManager.DEFAULT_PORT + 830
var _ticks := 0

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
	crowd = game.get_node("Crowd")
	crowd.set_physics_process(false)
	_ticks = 0
	_build([])

func after_test() -> void:
	game.free()
	get_tree().current_scene = null
	NetworkManager.shutdown()
	GameState.reset_all()

## Flat ground with its surface at row 12, so troops stand on row 11.
func _build(blocks: Array, holes: Array = []) -> void:
	var heights: Array[int] = []
	heights.resize(64)
	heights.fill(12)
	var solid: Array[Vector2i] = []
	solid.assign(blocks)
	var air: Array[Vector2i] = []
	air.assign(holes)
	territory.apply_test_terrain_layout(heights, air, solid)

func _troop(type: String, team: int, tile: Vector2i, id: int, order: int = Order.DEFEND) -> Node2D:
	game.spawn_unit(territory.stand_tile_to_world_position(tile), team, type, id, game.get_troop_spawn_payload(type))
	var troop: Node2D = game.get_unit_by_id(id)
	troop.set_physics_process(false)
	troop.set_process(false)
	if troop.has_node("Sprite"):
		troop.get_node("Sprite").set_process(false)
	troop.position = territory.troop_stand_tile_to_world_position(tile, troop._troop_occupancy_width_tiles)
	troop.issue_tactical_order(order)
	return troop

func _group(type: String, count: int, tile: Vector2i, order: int = Order.DEFEND, team: int = LEFT, first_id: int = 1) -> Array:
	var group := []
	for index in range(count):
		group.append(_troop(type, team, tile, first_id + index, order))
	return group

func _step(troops: Array, seconds: float, each_tick := Callable()) -> void:
	for _tick in range(roundi(seconds / TICK)):
		if _ticks % 6 == 0:
			crowd.update()
		_ticks += 1
		for troop in troops:
			if is_instance_valid(troop) and troop.is_alive():
				troop._physics_process(TICK)
		for troop in troops:
			if is_instance_valid(troop) and troop.is_alive():
				troop._process(TICK)
				if troop.has_node("Sprite"):
					troop.get_node("Sprite").advance(TICK)
		if each_tick.is_valid():
			each_tick.call()

func _drawn(troop: Node2D) -> Vector2:
	return troop.position + troop.get_drawn_crowd_offset()

func _count_shared_spots(troops: Array) -> int:
	var shared := 0
	for a in range(troops.size()):
		for b in range(a):
			if _drawn(troops[a]).distance_to(_drawn(troops[b])) < 0.9:
				shared += 1
	return shared

# --- Standing ---

func test_groups_in_one_spot_are_drawn_side_by_side() -> void:
	for count: int in [2, 8, 30]:
		var group := _group("troop_grunt", count, Vector2i(24, 11))
		_step(group, 2.0)
		assert_int(_count_shared_spots(group)).override_failure_message("%d Grunts share spots" % count).is_equal(0)
		var xs: Array = group.map(func(troop: Node2D) -> float: return _drawn(troop).x)
		xs.sort()
		var expected: float = minf(crowd.gap, crowd.max_width / (count - 1)) * (count - 1)
		assert_float(xs[-1] - xs[0]).is_equal_approx(expected, 0.1)
		# Centered on where they were sent, and never moved for real.
		assert_float((xs[0] + xs[-1]) * 0.5).is_equal_approx(24.5 * 16.0, 0.1)
		for troop in group:
			assert_vector(troop.position).is_equal(Vector2(24.5 * 16.0, 192.0))
			troop.free()

func test_every_troop_type_and_a_mixed_group_spread_out() -> void:
	for type: String in TYPES:
		var group := _group(type, 8, Vector2i(24, 11))
		_step(group, 2.0)
		assert_int(_count_shared_spots(group)).override_failure_message("%s share spots" % type).is_equal(0)
		for troop in group:
			# The plain body moves too, so troops without art spread as well.
			assert_vector(troop.body.offset).is_equal(troop.get_drawn_crowd_offset())
			troop.free()
	var mixed := []
	for index in range(10):
		mixed.append(_troop(TYPES[index % 5], LEFT, Vector2i(24, 11), index + 1))
	_step(mixed, 2.0)
	assert_int(_count_shared_spots(mixed)).is_equal(0)
	# The two-block Brutes stand at the back, where they hide nobody.
	assert_int(maxi(mixed[4].z_index, mixed[9].z_index)).is_less(mini(mixed[0].z_index, mixed[3].z_index))

func test_a_troop_on_its_own_is_drawn_where_it_stands() -> void:
	var grunt := _troop("troop_grunt", LEFT, Vector2i(24, 11), 3)
	var enemy := _troop("troop_grunt", RIGHT, Vector2i(24, 11), 4)
	enemy.max_health = 100000
	enemy.current_health = 100000
	grunt.max_health = 100000
	grunt.current_health = 100000
	_step([grunt, enemy], 1.0)
	for troop in [grunt, enemy]:
		assert_vector(troop.crowd_offset).is_equal(Vector2.ZERO)
		assert_int(troop.z_index).is_equal(0)

func test_both_peers_work_out_the_same_arrangement() -> void:
	# A client may hold its troops in another order, and learns only where they are.
	var group := _group("troop_grunt", 8, Vector2i(24, 11))
	_step(group, 2.0)
	var before: Array = group.map(_drawn)
	for index in range(8):
		game.units_root.move_child(group[index], 0)
		group[index].crowd_offset = Vector2.ZERO
	_step(group, 2.0)
	assert_array(group.map(_drawn)).is_equal(before)

# --- Terrain ---

func test_nobody_is_drawn_in_a_wall_or_past_a_ledge() -> void:
	var cases := {
		"wall on the right": [[Vector2i(26, 11), Vector2i(26, 10)], [], 24, 368.0, 26 * 16 - 6.0],
		"one block wide pit": [[Vector2i(23, 11), Vector2i(25, 11)], [], 24, 390.0, 394.0],
		"ledges on both sides": [[], [Vector2i(22, 12), Vector2i(26, 12)], 24, 23 * 16 + 4.0, 26 * 16 - 4.0],
		"left edge of the map": [[], [], 0, 6.0, 64.0],
		"right edge of the map": [[], [], 63, 960.0, 64 * 16 - 6.0],
	}
	for title: String in cases:
		var data: Array = cases[title]
		_build(data[0], data[1])
		var group := _group("troop_grunt", 8, Vector2i(data[2], 11))
		_step(group, 2.0)
		for troop in group:
			assert_float(_drawn(troop).x).override_failure_message("%s: drawn at %.1f" % [title, _drawn(troop).x]) \
				.is_between(data[3], data[4])
		# Even squeezed into one block, each of them has a slightly different spot.
		var spots := {}
		for troop in group:
			spots[_drawn(troop)] = true
			troop.free()
		assert_int(spots.size()).override_failure_message(title).is_equal(8)

func test_tall_troops_are_not_drawn_in_a_low_tunnel() -> void:
	_build([Vector2i(26, 10), Vector2i(27, 10), Vector2i(28, 10)])
	var group := _group("troop_ranger", 6, Vector2i(25, 11))
	_step(group, 2.0)
	for troop in group:
		assert_float(_drawn(troop).x).is_less_equal(26 * 16 - 6.0)

func test_troops_across_a_wall_do_not_push_each_other() -> void:
	_build([Vector2i(24, 11), Vector2i(24, 10)])
	var left := _troop("troop_grunt", LEFT, Vector2i(23, 11), 1)
	var right := _troop("troop_grunt", LEFT, Vector2i(25, 11), 2)
	_step([left, right], 1.0)
	assert_float(left.crowd_offset.x).is_equal(0.0)
	assert_float(right.crowd_offset.x).is_equal(0.0)

# --- Walking ---

func test_a_walking_group_strings_out_and_takes_a_step_one_by_one() -> void:
	_build([Vector2i(33, 11), Vector2i(34, 11), Vector2i(35, 11), Vector2i(36, 11), Vector2i(37, 11)])
	var group := _group("troop_grunt", 8, Vector2i(24, 11), Order.ADVANCE)
	var most_climbing := [0]
	_step(group, 7.5, func() -> void:
		var heights := {}
		for troop in group:
			if fposmod(troop.position.y, 16.0) > 0.01:
				assert_float(absf(troop.get_drawn_crowd_offset().x)).is_less(20.0)
				heights[snappedf(troop.position.y, 0.1)] = true
		most_climbing[0] = maxi(most_climbing[0], heights.size())
	)
	# Several are on the step at once, each at its own height.
	assert_int(most_climbing[0]).is_greater(2)
	var xs: Array = group.map(func(troop: Node2D) -> float: return troop.position.x)
	assert_float(xs.max() - xs.min()).is_greater(25.0)

func test_stringing_out_never_costs_a_big_group_much_time() -> void:
	var group := _group("troop_grunt", 30, Vector2i(10, 11), Order.ADVANCE)
	_step(group, 10.0)
	var xs: Array = group.map(func(troop: Node2D) -> float: return troop.position.x)
	assert_float(xs.max()).is_equal_approx(10.5 * 16.0 + 320.0, 1.0)
	assert_float(xs.max() - xs.min()).is_less(crowd.max_width + 6.0)

func test_a_faster_troop_is_not_held_up_by_a_slower_one() -> void:
	var grunt := _troop("troop_grunt", LEFT, Vector2i(20, 11), 2, Order.ADVANCE)
	var scout := _troop("troop_scout", LEFT, Vector2i(20, 11), 1, Order.ADVANCE)
	scout.speed = grunt.speed * 2.0
	_step([grunt, scout], 1.0)
	assert_float(scout.march_pace).is_equal(1.0)
	assert_float(scout.position.x).is_equal_approx(20.5 * 16.0 + scout.speed, 1.0)

func test_a_group_stays_out_of_step_through_repeated_orders() -> void:
	var group := _group("troop_grunt", 8, Vector2i(24, 11))
	var enemy := _troop("troop_grunt", RIGHT, Vector2i(35, 11), 50)
	for troop in group + [enemy]:
		troop.max_health = 100000
		troop.current_health = 100000
	for round_number in range(3):
		for order: int in [Order.ADVANCE, Order.DEFEND, Order.RETREAT, Order.ADVANCE]:
			for troop in group:
				troop.issue_tactical_order(order)
			_step(group + [enemy], 1.5)
			var frames := {}
			for troop in group:
				frames[troop.get_node("Sprite")._shown_frame] = true
			assert_int(frames.size()).override_failure_message("round %d order %d: %s" % [round_number, order, frames.keys()]) \
				.is_greater_equal(4)

# --- Fighting ---

func test_every_defender_still_reaches_an_enemy_at_the_front() -> void:
	for count: int in [2, 8, 30]:
		var group := _group("troop_grunt", count, Vector2i(24, 11))
		var enemy := _troop("troop_grunt", RIGHT, Vector2i(28, 11), 90, Order.ADVANCE)
		for troop in group + [enemy]:
			troop.max_health = 100000
			troop.current_health = 100000
		_step(group + [enemy], 4.0)
		for troop in group:
			assert_int(troop.attack_count).is_greater(0)
			# Lined up behind the front one, on their own side of the enemy.
			assert_float(_drawn(troop).x).is_less_equal(troop.position.x + 0.1)
			# Close enough that every hit looks like it could land.
			assert_float(absf(_drawn(enemy).x - _drawn(troop).x)).is_less_equal(troop.attack_range + crowd.fight_width + 0.1)
		var spots := {}
		for troop in group:
			spots[_drawn(troop)] = true
		assert_int(spots.size()).is_equal(count)
		# Once everyone is in, each lands exactly one hit a second.
		var before: int = group.reduce(func(sum: int, troop: Node2D) -> int: return sum + troop.attack_count, 0)
		_step(group + [enemy], 5.0)
		var after: int = group.reduce(func(sum: int, troop: Node2D) -> int: return sum + troop.attack_count, 0)
		assert_int(after - before).is_between(count * 5 - count / 2, count * 5 + count / 2)
		for troop in group + [enemy]:
			troop.free()

func test_a_group_spreads_out_again_once_the_enemy_is_dead() -> void:
	for order: int in [Order.DEFEND, Order.ADVANCE]:
		var group := _group("troop_grunt", 8, Vector2i(24, 11), order)
		var enemy := _troop("troop_grunt", RIGHT, Vector2i(27, 11), 90, Order.ADVANCE)
		enemy.max_health = 100000
		enemy.current_health = 100000
		var get_width := func() -> float:
			var xs: Array = group.map(func(troop: Node2D) -> float: return _drawn(troop).x)
			return xs.max() - xs.min()
		_step(group + [enemy], 4.0)
		assert_float(get_width.call()).is_less_equal(crowd.fight_width + 0.1)
		enemy.free()
		_step(group, 4.0)
		assert_float(get_width.call()).is_greater(35.0)
		for troop in group:
			troop.free()

func test_the_first_swing_is_staggered_and_later_ones_keep_the_normal_interval() -> void:
	seed(61)
	var group := _group("troop_grunt", 8, Vector2i(24, 11))
	var enemy := _troop("troop_grunt", RIGHT, Vector2i(24, 11), 90)
	enemy.max_health = 100000
	enemy.current_health = 100000
	enemy.first_swing_delay = 100.0
	var hits := {}
	var elapsed := [0.0]
	_step(group + [enemy], 3.0, func() -> void:
		elapsed[0] += TICK
		for troop in group:
			var times: Array = hits.get_or_add(troop.unit_id, [])
			if troop.attack_count > times.size():
				times.append(elapsed[0])
	)
	var firsts := {}
	for times: Array in hits.values():
		firsts[snappedf(times[0], TICK)] = true
		assert_float(times[0]).is_less_equal(0.5 + 2.0 * TICK)
		assert_float(times[1] - times[0]).is_equal_approx(1.0, 1.5 * TICK)
		assert_float(times[2] - times[1]).is_equal_approx(1.0, 1.5 * TICK)
	assert_int(firsts.size()).is_greater_equal(5)

func test_losing_an_enemy_for_a_moment_does_not_delay_the_next_swing() -> void:
	var grunt := _troop("troop_grunt", LEFT, Vector2i(24, 11), 1)
	var enemy := _troop("troop_grunt", RIGHT, Vector2i(24, 11), 2)
	enemy.max_health = 100000
	enemy.current_health = 100000
	_step([grunt], 1.6)
	grunt.first_swing_delay = 100.0
	enemy.position.x += 100.0
	_step([grunt], 0.2)
	enemy.position.x -= 100.0
	var before: int = grunt.attack_count
	_step([grunt], 1.0)
	assert_int(grunt.attack_count).is_greater(before)

func test_the_fallen_lie_where_they_were_drawn() -> void:
	var group := _group("troop_grunt", 8, Vector2i(24, 11))
	_step(group, 2.0)
	var remains: TroopRemains = game.get_node("Remains")
	remains.set_process(false)
	var spots: Array = group.map(_drawn)
	for troop in group:
		troop.take_damage(100000)
	remains._process(0.2)
	assert_int(remains.get_count()).is_equal(8)
	for index in range(8):
		assert_vector(remains._remains[index].feet).is_equal(spots[index])

# --- Clicks and health bars ---

func _select_between(from: Vector2, to: Vector2) -> Array[int]:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.position = from
	event.pressed = true
	game.troop_selection.handle_mouse(event, false)
	event.position = to
	event.pressed = false
	game.troop_selection.handle_mouse(event, false)
	return game.troop_selection.unit_ids

func test_clicking_a_troop_where_it_is_drawn_selects_it() -> void:
	var group := _group("troop_grunt", 8, Vector2i(24, 11))
	_step(group, 2.0)
	for troop in group:
		var feet: Vector2 = game.world_to_screen_position(_drawn(troop))
		assert_array(_select_between(feet, feet)).is_equal([troop.unit_id])
	# A box over the right half of the picture leaves out the ones on the left.
	var from: Vector2 = game.world_to_screen_position(Vector2(24.5 * 16.0 + 14.0, 170.0))
	var to: Vector2 = game.world_to_screen_position(Vector2(24.5 * 16.0 + 60.0, 195.0))
	var boxed := _select_between(from, to)
	for troop in group:
		assert_bool(boxed.has(troop.unit_id)).is_equal(_drawn(troop).x + 12.0 > 24.5 * 16.0 + 14.0)

func test_slim_health_bars_follow_the_picture_and_the_head() -> void:
	var group := _group("troop_grunt", 3, Vector2i(24, 11)) + _group("troop_scout", 3, Vector2i(40, 11), Order.DEFEND, LEFT, 11)
	for troop in group:
		troop.max_health = 100
		troop.current_health = 50
	var heights := {}
	_step(group, 4.0, func() -> void:
		for troop in group:
			var bar: Node2D = troop.get_health_bar_root()
			assert_bool(bar.visible).is_true()
			assert_float(bar.position.x).is_equal_approx(troop.crowd_offset.x, 0.01)
			if troop == group[0]:
				heights[bar.position.y - troop.get_drawn_crowd_offset().y] = true
	)
	assert_vector(group[0].get_node("HealthBar/Border").size).is_equal(Vector2(14, 4))
	assert_vector(group[3].get_node("HealthBar/Border").size).is_equal(Vector2(14, 4))
	# It bobs with his breathing, a pixel at a time and never far.
	assert_int(heights.size()).is_greater(1)
	assert_float(heights.keys().max() - heights.keys().min()).is_less_equal(4.0)

func test_every_sheet_lists_a_head_height_for_each_frame() -> void:
	for file in DirAccess.get_files_at("res://assets/troops/"):
		if file.ends_with(".tres"):
			var sheet: TroopSheet = load("res://assets/troops/" + file)
			var frames := 0
			for animation in sheet.animations:
				frames += sheet.animations[animation]["durations"].size()
			assert_int(sheet.head_heights.size()).is_equal(frames)
