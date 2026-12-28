## Feature: troop-sprites
## Animated troop art: the exported sheets stay crisp and aligned, and sprites
## follow troop state without changing gameplay.
extends GdUnitTestSuite

const GAME := preload("res://scenes/game.tscn")
const Order = preload("res://scripts/test_unit.gd").TacticalOrder
const LEFT := GameState.Team.LEFT
const RIGHT := GameState.Team.RIGHT
const TICK := 1.0 / 60.0
const SHEET_DIR := "res://assets/troops/"
## The Miner needs the most, because he also holds pieces of ladder and a sack.
const MAX_COLORS := 34

var game: Node
var territory: TerritoryManager
var _port := NetworkManager.DEFAULT_PORT + 760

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
	var heights: Array[int] = []
	heights.resize(64)
	heights.fill(12)
	territory.apply_test_terrain_layout(heights, [] as Array[Vector2i], [] as Array[Vector2i])

func after_test() -> void:
	game.free()
	get_tree().current_scene = null
	NetworkManager.shutdown()
	GameState.reset_all()

func _sheets() -> Array[TroopSheet]:
	var sheets: Array[TroopSheet] = []
	for file in DirAccess.get_files_at(SHEET_DIR):
		if file.ends_with(".tres"):
			sheets.append(load(SHEET_DIR + file))
	return sheets

func _grunt(team: int, tile_x: int, id: int, order: int = Order.DEFEND) -> Node2D:
	game.spawn_unit(
		territory.stand_tile_to_world_position(Vector2i(tile_x, 11)), team, "troop_grunt", id,
		game.get_troop_spawn_payload("troop_grunt")
	)
	var grunt: Node2D = game.get_unit_by_id(id)
	grunt.set_physics_process(false)
	# Attack at once, so timings are exact.
	grunt.first_swing_delay = 0.0
	grunt.get_node("Sprite").set_process(false)
	grunt.issue_tactical_order(order)
	return grunt

func _step(grunts: Array, seconds: float) -> void:
	for _tick in range(roundi(seconds / TICK)):
		for grunt in grunts:
			if grunt.is_alive():
				grunt._physics_process(TICK)
				grunt.get_node("Sprite").advance(TICK)

# --- Art ---

func test_sheets_are_crisp_aligned_and_use_few_colors() -> void:
	var sheets := _sheets()
	assert_int(sheets.size()).is_greater(0)
	for sheet in sheets:
		var path := sheet.resource_path
		var image := sheet.texture.get_image()
		var frames := 0
		for animation in sheet.animations:
			frames += sheet.animations[animation]["durations"].size()
		var columns := sheet.columns if sheet.columns > 0 else frames
		assert_vector(image.get_size()).override_failure_message("%s has uneven frames" % path).is_equal(
			Vector2i(sheet.frame_size.x * columns, sheet.frame_size.y * 2 * ceili(float(frames) / columns))
		)
		# Whole pixels at once, because a big sheet has millions.
		var colors: Dictionary = {}
		var soft_pixels := 0
		image.convert(Image.FORMAT_RGBA8)
		for pixel in image.get_data().to_int32_array():
			var alpha := (pixel >> 24) & 0xff
			if alpha == 0 or colors.has(pixel):
				continue
			colors[pixel] = true
			soft_pixels += int(alpha != 0xff)
		assert_int(soft_pixels).override_failure_message("%s has soft pixels" % path).is_equal(0)
		assert_int(colors.size()).override_failure_message("%s uses %d colors" % [path, colors.size()]).is_less_equal(MAX_COLORS)

func test_feet_touch_the_ground_line_in_every_standing_frame() -> void:
	for sheet in _sheets():
		var image := sheet.texture.get_image()
		for animation: String in ["idle", "walk", "attack", "death", "hurt", "daze"]:
			if not sheet.animations.has(animation):
				continue
			var data: Dictionary = sheet.animations[animation]
			for index in range(data["durations"].size()):
				for team in [LEFT, RIGHT]:
					var region := Rect2i(sheet.get_region(int(data["first"]) + index, team))
					var bottom := image.get_region(region).get_used_rect().end.y
					# Falling over may lift him off the ground for a moment, but he ends up on it.
					if animation == "death" and index > 0 and index < data["durations"].size() - 1:
						bottom = maxi(bottom, int(sheet.foot.y))
					assert_int(bottom).override_failure_message(
						"%s %s frame %d floats or sinks" % [sheet.resource_path, animation, index]
					).is_equal(sheet.foot.y)

func test_teams_share_a_shape_but_not_colors() -> void:
	for sheet in _sheets():
		var image := sheet.texture.get_image()
		var left := image.get_region(Rect2i(sheet.get_region(0, LEFT)))
		var right := image.get_region(Rect2i(sheet.get_region(0, RIGHT)))
		var recolored := 0
		for x in range(left.get_width()):
			for y in range(left.get_height()):
				assert_float(left.get_pixel(x, y).a).is_equal(right.get_pixel(x, y).a)
				recolored += int(left.get_pixel(x, y) != right.get_pixel(x, y))
		assert_int(recolored).override_failure_message(sheet.resource_path).is_greater(18)

func test_grunt_timing_matches_its_speed_and_attack_interval() -> void:
	var grunt := _grunt(LEFT, 20, 1)
	var sheet: TroopSheet = grunt.get_node("Sprite").sheet
	# The walk is drawn to cover 32 px per loop. Any other pace skates.
	assert_float(sheet.get_length(&"walk") * grunt.speed).is_equal_approx(32.0, 0.5)
	assert_float(sheet.get_length(&"attack")).is_equal_approx(grunt.attack_interval, 0.01)
	assert_float(sheet.get_length(&"climb")).is_equal_approx(grunt.climb_sec, 0.01)
	assert_float(sheet.get_length(&"roll")).is_equal_approx(grunt.drop_sec, 0.01)

# --- Behavior ---

func test_the_sprite_leaves_the_footprint_hitbox_and_click_target_alone() -> void:
	var grunt := _grunt(LEFT, 20, 1)
	assert_bool(grunt.get_node("Body").visible).is_false()
	assert_int(grunt._troop_occupancy_width_tiles).is_equal(1)
	assert_int(grunt._troop_occupancy_height_tiles).is_equal(1)
	assert_vector(grunt.get_hit_rect().size).is_equal(Vector2(16, 16))
	assert_vector(grunt._selection_body_rect().size).is_equal(Vector2(16, 16))

func test_animation_follows_standing_walking_and_stopping() -> void:
	var grunt := _grunt(LEFT, 20, 1)
	var sprite: TroopSprite = grunt.get_node("Sprite")
	_step([grunt], 0.2)
	assert_str(sprite.animation).is_equal("idle")
	grunt.issue_tactical_order(Order.ADVANCE)
	_step([grunt], 0.2)
	assert_str(sprite.animation).is_equal("walk")
	assert_bool(sprite.flip_h).is_false()
	grunt.issue_tactical_order(Order.MOVE, Vector2i(18, 11))
	_step([grunt], 0.2)
	assert_bool(sprite.flip_h).is_true()
	_step([grunt], 3.0)
	assert_str(sprite.animation).is_equal("idle")
	# Back at its post, a troop looks toward the enemy side again.
	assert_bool(sprite.flip_h).is_false()

func test_the_strike_frame_shows_when_damage_lands() -> void:
	var grunt := _grunt(LEFT, 20, 1)
	var enemy := _grunt(RIGHT, 20, 2)
	enemy.position.x -= 6.0
	var sprite: TroopSprite = grunt.get_node("Sprite")
	var strike := int(sprite.sheet.animations["attack"]["first"])
	sprite.advance(TICK)
	for hit in range(3):
		var health: int = enemy.current_health
		while enemy.current_health == health:
			_step([grunt], TICK)
		assert_str(sprite.animation).is_equal("attack")
		assert_int(sprite._shown_frame).is_equal(strike)
		assert_bool(sprite.flip_h).is_true()
	assert_int(grunt.attack_count).is_equal(3)
	enemy.free()
	game._invalidate_combat_cache()
	_step([grunt], 0.5)
	assert_str(sprite.animation).is_equal("idle")

func test_a_troop_first_seen_mid_battle_does_not_replay_old_hits() -> void:
	var grunt := _grunt(LEFT, 20, 1)
	grunt.attack_count = 7
	var sprite: TroopSprite = grunt.get_node("Sprite")
	sprite.advance(TICK)
	assert_str(sprite.animation).is_equal("idle")

# --- Stepping between blocks ---

## Hills with single and consecutive steps, up and down.
func _build_stairs() -> void:
	var heights: Array[int] = []
	heights.resize(64)
	heights.fill(12)
	for x in range(20, 40):
		heights[x] = [11, 11, 11, 10, 9, 8, 8, 8, 8, 9, 10, 11, 11, 11, 11, 11, 11, 11, 11, 11][x - 20]
	territory.apply_test_terrain_layout(heights, [] as Array[Vector2i], [] as Array[Vector2i])

## Opaque sprite pixels drawn over solid ground right now.
func _pixels_in_terrain(grunt: Node2D, image: Image) -> int:
	var sprite: TroopSprite = grunt.get_node("Sprite")
	var region := Rect2i(sprite.region_rect)
	var corner: Vector2 = grunt.position + sprite.position + sprite.offset
	var count := 0
	for x in range(region.size.x):
		var source_x := region.size.x - 1 - x if sprite.flip_h else x
		for y in range(region.size.y):
			if image.get_pixel(region.position.x + source_x, region.position.y + y).a > 0.0 \
					and territory.has_ground_at_tile(territory.world_to_tile(corner + Vector2(x + 0.5, y + 0.5))):
				count += 1
	return count

func test_steps_never_draw_through_terrain_and_take_the_time_they_should() -> void:
	_build_stairs()
	for team: int in [LEFT, RIGHT]:
		var start := 17 if team == LEFT else 42
		var grunt := _grunt(team, start, 10 + team, Order.ADVANCE)
		var sprite: TroopSprite = grunt.get_node("Sprite")
		var image: Image = sprite.sheet.texture.get_image()
		var seen: Dictionary = {}
		var worst := 0
		var start_x := grunt.position.x
		var goal_x := (42.5 if team == LEFT else 17.5) * 16.0
		var ticks := 0
		while absf(grunt.position.x - goal_x) > 0.6 and ticks < 2000:
			ticks += 1
			_step([grunt], TICK)
			seen[String(sprite.animation)] = true
			worst = maxi(worst, _pixels_in_terrain(grunt, image))
		assert_int(worst).override_failure_message(
			"team %d drew %d pixels inside terrain" % [team, worst]
		).is_equal(0)
		assert_array(seen.keys()).contains(["walk", "climb", "roll", "daze"])
		# 25 tiles: 4 climbs, 4 drops and 17 level ones at full speed.
		var level_tiles := absf(goal_x - start_x) / 16.0 - 8.0
		var expected: float = level_tiles * 16.0 / grunt.speed + 4.0 * grunt.climb_sec + 4.0 * grunt.drop_sec
		assert_float(ticks * TICK).is_equal_approx(expected, 0.1)
		grunt.free()

func test_a_climb_ends_on_the_block_and_a_roll_ends_below_it() -> void:
	_build_stairs()
	var grunt := _grunt(LEFT, 19, 1, Order.ADVANCE)
	var sprite: TroopSprite = grunt.get_node("Sprite")
	_step([grunt], grunt.climb_sec * 0.5)
	assert_str(sprite.animation).is_equal("climb")
	# Halfway through, he is still hanging on the wall he is climbing.
	assert_float(grunt.position.x + sprite.position.x).is_equal_approx(19.5 * 16.0, 0.01)
	# His health bar stays over his head rather than following the hidden slide.
	assert_float(grunt.get_health_bar_root().position.x).is_equal(sprite.position.x)
	_step([grunt], grunt.climb_sec * 0.5 + 4.0 * TICK)
	assert_vector(sprite.position).is_equal_approx(Vector2.ZERO, Vector2(0.1, 0.1))
	assert_float(grunt.get_health_bar_root().position.x).is_equal(0.0)

func test_a_troop_that_stops_mid_step_to_fight_stands_on_solid_ground() -> void:
	_build_stairs()
	for seconds: float in [0.25, 0.65]:
		var grunt := _grunt(LEFT, 19, 1, Order.ADVANCE)
		var sprite: TroopSprite = grunt.get_node("Sprite")
		_step([grunt], seconds)
		var enemy := _grunt(RIGHT, 19, 2)
		enemy.position = grunt.position + Vector2(-4, 0)
		enemy.max_health = 1000
		enemy.current_health = 1000
		game._invalidate_combat_cache()
		_step([grunt], 0.05)
		assert_str(sprite.animation).is_equal("attack")
		var feet: Vector2 = grunt.position + sprite.position
		assert_float(fposmod(feet.y, 16.0)).is_equal_approx(0.0, 0.01)
		assert_bool(territory.has_ground_at_tile(territory.world_to_tile(feet + Vector2(0, 1)))).is_true()
		grunt.free()
		enemy.free()

func test_falling_straight_down_is_not_a_roll() -> void:
	var grunt := _grunt(LEFT, 20, 1, Order.ADVANCE)
	var sprite: TroopSprite = grunt.get_node("Sprite")
	grunt.position.y -= 40.0
	sprite.advance(TICK)
	for tick in range(10):
		grunt.position.y += 3.0
		sprite.advance(TICK)
		assert_str(sprite.animation).is_not_equal("roll")

# --- Getting hit ---

func test_a_hit_shows_a_short_recoil_away_from_the_attacker() -> void:
	var grunt := _grunt(LEFT, 20, 1)
	var sprite: TroopSprite = grunt.get_node("Sprite")
	var post := grunt.position
	sprite.advance(TICK)
	grunt.take_damage(1, -2.0)
	sprite.advance(TICK)
	assert_str(sprite.animation).is_equal("hurt")
	assert_float(sprite.position.x).is_equal(-2.0)
	_step([grunt], 0.35)
	assert_str(sprite.animation).is_equal("idle")
	assert_float(sprite.position.x).is_equal(0.0)
	# The recoil is a picture. The troop itself never leaves its tile.
	assert_vector(grunt.position).is_equal(post)

func test_recoil_scales_with_the_attackers_knockback() -> void:
	var victim := _grunt(LEFT, 20, 1)
	var attacker := _grunt(RIGHT, 20, 2)
	attacker.position.x += 6.0
	attacker.knockback = 5.0
	_step([attacker], TICK)
	assert_float(victim.hit_push).is_equal(-5.0)
	assert_int(victim.hit_count).is_equal(1)

## Seconds between a grunt's attacks while it takes a hit every `hit_every` sec.
func _attack_times(id: int, hit_every: float) -> Array[float]:
	var grunt := _grunt(LEFT, 20, id)
	var dummy := _grunt(RIGHT, 20, id + 1)
	for troop in [grunt, dummy]:
		troop.max_health = 100000
		troop.current_health = 100000
	grunt.get_node("Sprite").advance(TICK)
	var times: Array[float] = []
	var until_hit := hit_every
	for tick in range(roundi(5.0 / TICK)):
		var before: int = grunt.attack_count
		_step([grunt], TICK)
		if grunt.attack_count != before:
			times.append(tick * TICK)
			# However often it is hit, its own strike is always the frame shown.
			assert_str(grunt.get_node("Sprite").animation).is_equal("attack")
		until_hit -= TICK
		if hit_every > 0.0 and until_hit <= 0.0:
			until_hit = hit_every
			grunt.take_damage(1, 2.0)
	grunt.free()
	dummy.free()
	return times

func test_being_hit_never_delays_a_troops_own_attacks() -> void:
	var undisturbed := _attack_times(1, 0.0)
	assert_int(undisturbed.size()).is_greater_equal(5)
	for hit_every: float in [0.05, 0.3, 1.0]:
		assert_array(_attack_times(3, hit_every)).is_equal(undisturbed)

func test_a_hit_interrupts_the_swing_which_then_resumes_on_time() -> void:
	var grunt := _grunt(LEFT, 20, 1)
	_grunt(RIGHT, 20, 2).max_health = 1000
	game.get_unit_by_id(2).current_health = 1000
	var sprite: TroopSprite = grunt.get_node("Sprite")
	sprite.advance(TICK)
	_step([grunt], TICK)
	# Hit in the same instant: its own strike is seen first.
	grunt.take_damage(1, 2.0)
	_step([grunt], TICK)
	assert_str(sprite.animation).is_equal("attack")
	_step([grunt], 0.12)
	assert_str(sprite.animation).is_equal("hurt")
	_step([grunt], 0.3)
	assert_str(sprite.animation).is_equal("attack")
	assert_float(sprite.animation_time).is_between(0.4, 0.5)

func test_a_swarmed_troop_is_not_stuck_in_its_hurt_pose() -> void:
	var grunt := _grunt(LEFT, 20, 1)
	grunt.max_health = 100000
	grunt.current_health = 100000
	var sprite: TroopSprite = grunt.get_node("Sprite")
	sprite.advance(TICK)
	var hurt_ticks := 0
	for tick in range(300):
		grunt.take_damage(1, 2.0)
		_step([grunt], TICK)
		hurt_ticks += int(sprite.animation == &"hurt")
	assert_int(hurt_ticks).is_between(60, 150)

func test_death_leaves_a_picture_that_is_not_a_unit() -> void:
	var grunt := _grunt(RIGHT, 20, 1)
	var remains: TroopRemains = game.get_node("Remains")
	var sheet: TroopSheet = grunt.get_node("Sprite").sheet
	remains.set_process(false)
	grunt.take_damage(1000)
	assert_int(remains.get_count()).is_equal(1)
	assert_int(remains._remains[0].facing).is_equal(-1)
	await get_tree().process_frame
	assert_int(game.units_root.get_child_count()).is_equal(0)
	assert_object(game.enemies.find_in_range(LEFT, remains._remains[0].feet, 50.0)).is_null()
	remains._process(sheet.get_length(&"death"))
	assert_int(remains.get_count()).is_equal(1)
	remains._process(remains.fade_sec + 0.01)
	assert_int(remains.get_count()).is_equal(0)

func test_remains_are_capped() -> void:
	var remains: TroopRemains = game.get_node("Remains")
	remains.set_process(false)
	for i in range(remains.max_remains + 5):
		remains._receive_death(0, LEFT, Vector2(i, 0), 1)
	assert_int(remains.get_count()).is_equal(remains.max_remains)
	remains._receive_death(99, LEFT, Vector2.ZERO, 1)
	assert_float(remains._remains[-1].feet.x).is_equal(float(remains.max_remains + 4))

func test_enemy_deaths_stay_hidden_in_fog() -> void:
	GameState.fog_of_war_enabled = true
	territory.fog.set_fog_of_war_enabled(true)
	var carved: Array[Vector2i] = [Vector2i(20, 15), Vector2i(21, 15)]
	territory.apply_test_terrain_layout([] as Array[int], carved, [] as Array[Vector2i])
	GameState.local_team = LEFT
	territory.fog.set_fog_local_team(LEFT)
	var spot := territory.tile_to_world_center(Vector2i(20, 15))
	assert_float(game.team_vision.get_alpha_at(spot, RIGHT)).is_equal(0.0)
	assert_float(game.team_vision.get_alpha_at(spot, LEFT)).is_equal(1.0)
	assert_float(game.team_vision.get_alpha_at(territory.tile_to_world_center(Vector2i(20, 11)), RIGHT)).is_equal(1.0)

# --- Reactions ---

const REACTIONS: Array[StringName] = [
	&"fall", &"land", &"attack_up", &"attack_down", &"cheer", &"sulk", &"arrive", &"knocked", &"slam", &"lie", &"get_up",
]

func _sprite(grunt: Node2D) -> TroopSprite:
	return grunt.get_node("Sprite")

## Runs the troops and returns every animation the first one showed, in order.
func _watch(grunts: Array, seconds: float) -> Array[String]:
	var seen: Array[String] = []
	for _tick in range(roundi(seconds / TICK)):
		_step(grunts, TICK)
		if is_instance_valid(grunts[0]) and (seen.is_empty() or seen[-1] != String(_sprite(grunts[0]).animation)):
			seen.append(String(_sprite(grunts[0]).animation))
	return seen

func _finish_match(winner: int) -> void:
	GameState.set_match_state(GameState.MatchPhase.FINISHED, winner)

func _set_heights(columns: Dictionary) -> void:
	var heights: Array[int] = []
	for x in range(64):
		heights.append(columns.get(x, 12))
	territory.apply_test_terrain_layout(heights, [] as Array[Vector2i], [] as Array[Vector2i])

func test_the_grunt_has_art_for_every_reaction() -> void:
	var sheet: TroopSheet = load(SHEET_DIR + "grunt_lvl1.tres")
	for animation in REACTIONS:
		assert_bool(sheet.animations.has(animation)).override_failure_message(String(animation)).is_true()
	for animation: StringName in [&"attack_up", &"attack_down"]:
		assert_float(sheet.get_length(animation)).is_equal_approx(sheet.get_length(&"attack"), 0.001)
	# The host decides how long he is down, and the art has to fit.
	var script: GDScript = load("res://scripts/test_unit.gd")
	var constants := script.get_script_constant_map()
	assert_float(sheet.get_length(&"knocked")).is_equal_approx(constants["KNOCK_FLIGHT_SEC"], 0.001)
	assert_float(sheet.get_length(&"get_up")).is_equal_approx(constants["GET_UP_SEC"], 0.001)

## A hole wide enough that nobody is helped onto the ledge beside it.
func _pit(middle: int, floor_y: int) -> Dictionary:
	var columns := {}
	for x in range(middle - 2, middle + 3):
		columns[x] = floor_y
	return columns

func test_a_fall_shows_the_drop_and_then_the_landing() -> void:
	for depth in [1, 2, 6]:
		_set_heights(_pit(20, 12 + depth))
		var grunt := _grunt(LEFT, 20, 1)
		grunt.position.y = 12.0 * 16.0
		_sprite(grunt).advance(TICK)
		var drawn: Array[float] = []
		var seen: Array[String] = []
		for _tick in range(90):
			_step([grunt], TICK)
			drawn.append(grunt.position.y + _sprite(grunt).position.y)
			if seen.is_empty() or seen[-1] != String(_sprite(grunt).animation):
				seen.append(String(_sprite(grunt).animation))
		assert_array(seen).override_failure_message("%d blocks: %s" % [depth, seen]).is_equal(["fall", "land", "idle"])
		# The picture never jumps, even though the troop is put on the ground early.
		for index in range(1, drawn.size()):
			assert_float(drawn[index] - drawn[index - 1]).is_between(0.0, 9.0)
		grunt.free()

func test_an_order_does_not_wait_for_the_landing() -> void:
	_set_heights(_pit(21, 14))
	var grunt := _grunt(LEFT, 21, 1)
	grunt.position.y = 12.0 * 16.0
	grunt.issue_tactical_order(Order.MOVE, Vector2i(23, 13))
	_step([grunt], 0.32)
	var x: float = grunt.position.x
	_step([grunt], 0.1)
	assert_float(grunt.position.x).is_greater(x + 2.0)
	_step([grunt], 0.2)
	assert_str(String(_sprite(grunt).animation)).is_equal("walk")

func test_teleporting_onto_the_ground_is_not_a_landing() -> void:
	var grunt := _grunt(LEFT, 20, 1)
	grunt.position.y -= 40.0
	_sprite(grunt).advance(TICK)
	grunt.position.y += 40.0
	_sprite(grunt).advance(TICK)
	assert_str(String(_sprite(grunt).animation)).is_not_equal("land")

func test_fights_between_blocks_aim_up_and_down_for_both_teams() -> void:
	for blue_is_low in [true, false]:
		var low_columns := {}
		for x in range(20, 40):
			low_columns[x] = 11 if blue_is_low else 13
		_set_heights(low_columns)
		var blue := _grunt(LEFT, 17, 1, Order.ADVANCE)
		var red := _grunt(RIGHT, 22, 2, Order.ADVANCE)
		red.position.y = low_columns[22] * 16.0
		for grunt in [blue, red]:
			grunt.max_health = 1000
			grunt.current_health = 1000
		var animations := {blue: {}, red: {}}
		for _tick in range(roundi(6.0 / TICK)):
			_step([blue, red], TICK)
			for grunt in animations:
				if grunt.attack_count > 1:
					animations[grunt][String(_sprite(grunt).animation)] = true
		# On a slope they stop halfway through a step, so this only holds if they did.
		if absf(blue.position.y - red.position.y) > 4.0:
			assert_array(animations[blue].keys()).contains(["attack_up" if blue_is_low else "attack_down"])
			assert_array(animations[red].keys()).contains(["attack_down" if blue_is_low else "attack_up"])
			assert_array(animations[blue].keys()).not_contains(["attack"])
			assert_array(animations[red].keys()).not_contains(["attack"])
		else:
			assert_bool(true).override_failure_message("they met on level ground").is_false()
		blue.free()
		red.free()

func test_wherever_two_grunts_meet_around_a_step_they_are_drawn_apart() -> void:
	var slopes := 0
	for start in range(12):
		var columns := {}
		for x in range(20, 40):
			columns[x] = 11
		_set_heights(columns)
		var blue := _grunt(LEFT, 15, 1, Order.ADVANCE)
		var red := _grunt(RIGHT, 24, 2, Order.ADVANCE)
		blue.position.x += start * 6.0
		for grunt in [blue, red]:
			grunt.max_health = 1000
			grunt.current_health = 1000
		for _tick in range(400):
			_step([blue, red], TICK)
			if blue.attack_count > 1 and red.attack_count > 1:
				break
		_step([blue, red], 0.5)
		var feet: Array[Vector2] = []
		for grunt in [blue, red]:
			feet.append(grunt.position + _sprite(grunt).get_ground_offset() + Vector2(_sprite(grunt)._fight_push, 0.0))
		assert_float(absf(feet[0].x - feet[1].x)).override_failure_message(
			"start %d: %s, really at %s and %s" % [start, feet, blue.position, red.position]
		).is_between(9.0, 24.0)
		assert_float(feet[0].x).is_less(feet[1].x)
		if absf(feet[0].y - feet[1].y) > 1.0:
			slopes += 1
			assert_str(String(_sprite(blue)._attack_animation)).is_equal("attack_up")
			assert_str(String(_sprite(red)._attack_animation)).is_equal("attack_down")
		else:
			assert_str(String(_sprite(blue)._attack_animation)).is_equal("attack")
			assert_str(String(_sprite(red)._attack_animation)).is_equal("attack")
		blue.free()
		red.free()
	assert_int(slopes).is_greater(2)

func test_level_fights_still_stab_straight_ahead() -> void:
	var blue := _grunt(LEFT, 20, 1)
	var red := _grunt(RIGHT, 21, 2)
	red.position.x -= 6.0
	for grunt in [blue, red]:
		grunt.max_health = 100
		grunt.current_health = 100
	var seen := _watch([blue, red], 3.0)
	assert_array(seen).contains(["attack"])
	assert_array(seen).not_contains(["attack_up", "attack_down"])

func test_a_knockdown_plays_through_and_lies_flat() -> void:
	var grunt := _grunt(LEFT, 20, 1)
	grunt.max_health = 100
	grunt.current_health = 100
	_step([grunt], 0.1)
	grunt.take_heavy_blow(1, -1.0)
	grunt.issue_tactical_order(Order.DEFEND)
	var seen := _watch([grunt], 0.6)
	assert_array(seen).is_equal(["knocked", "slam", "lie"])
	assert_vector(_sprite(grunt).position).is_equal(Vector2.ZERO)
	assert_array(_watch([grunt], 0.7)).is_equal(["lie", "get_up"])

func test_someone_already_down_when_first_seen_does_not_fall_again() -> void:
	# What a player who reconnects sees.
	var grunt := _grunt(LEFT, 20, 1)
	grunt.knock_phase = grunt.KnockPhase.DOWN
	_sprite(grunt).advance(TICK)
	assert_str(String(_sprite(grunt).animation)).is_equal("lie")

func test_lying_down_stays_out_of_a_wall() -> void:
	# He is thrown left with a wall behind him.
	_set_heights({18: 10})
	var grunt := _grunt(LEFT, 19, 1)
	grunt.max_health = 100
	grunt.current_health = 100
	grunt.take_heavy_blow(1, -1.0)
	_step([grunt], 0.8)
	var sprite := _sprite(grunt)
	assert_str(String(sprite.animation)).is_equal("lie")
	var frame := sprite.sheet.texture.get_image().get_region(Rect2i(sprite.region_rect))
	var used := frame.get_used_rect()
	assert_float(grunt.position.x + sprite.position.x - 16.0 + used.position.x + 3.0).is_greater_equal(19.0 * 16.0)

func test_winners_cheer_losers_sulk_and_a_draw_is_the_same_for_both() -> void:
	for winner in [LEFT, RIGHT, GameState.Team.NONE]:
		var blue := _grunt(LEFT, 20, 1)
		var red := _grunt(RIGHT, 40, 2)
		_step([blue, red], 0.2)
		_finish_match(winner)
		_step([blue, red], 1.0)
		assert_str(String(_sprite(blue).animation)).is_equal("cheer" if winner == LEFT else "sulk")
		assert_str(String(_sprite(red).animation)).is_equal("cheer" if winner == RIGHT else "sulk")
		# It keeps going for as long as the result is up.
		_step([blue, red], 5.0)
		assert_str(String(_sprite(blue).animation)).is_equal("cheer" if winner == LEFT else "sulk")
		blue.free()
		red.free()
		GameState.set_match_state(GameState.MatchPhase.ACTIVE, GameState.Team.NONE)

func test_a_crowd_does_not_cheer_in_step() -> void:
	var grunts: Array = []
	for id in range(1, 7):
		grunts.append(_grunt(LEFT, 20, id))
	_step(grunts, 0.2)
	_finish_match(LEFT)
	_step(grunts, 2.0)
	var frames: Dictionary = {}
	for grunt in grunts:
		frames[_sprite(grunt).animation_time] = true
	assert_int(frames.size()).is_equal(6)

func test_the_result_reaches_grunts_in_odd_places() -> void:
	# Mid-step, falling, thrown through the air, lying down and on a ladder. The
	# simulation has stopped, so each picture has to settle on its own.
	var columns := {20: 11, 21: 11, 50: 17}
	columns.merge(_pit(30, 17))
	columns.merge(_pit(40, 17))
	_set_heights(columns)
	for y in range(12, 17):
		territory.place_ladder(Vector2i(50, y))
	var stepping := _grunt(LEFT, 19, 1)
	stepping.issue_tactical_order(Order.MOVE, Vector2i(21, 10))
	var falling := _grunt(LEFT, 30, 2)
	falling.position = Vector2(30.5 * 16.0, 12.0 * 16.0)
	var flying := _grunt(LEFT, 38, 3)
	var lying := _grunt(LEFT, 45, 4)
	var climbing := _grunt(LEFT, 50, 5)
	climbing.position = territory.stand_tile_to_world_position(Vector2i(50, 16))
	climbing.issue_tactical_order(Order.MOVE, Vector2i(50, 11))
	for grunt in [flying, lying]:
		grunt.max_health = 100
		grunt.current_health = 100
	lying.take_heavy_blow(1, 1.0)
	_step([lying], 0.6)
	_step([stepping, climbing], 0.6)
	flying.take_heavy_blow(1, 1.0)
	_step([flying, falling], 0.15)
	var all := [stepping, falling, flying, lying, climbing]
	_step(all, TICK)
	assert_bool(_sprite(stepping)._step != &"").is_true()
	assert_str(String(_sprite(falling).animation)).is_equal("fall")
	assert_str(String(_sprite(flying).animation)).is_equal("knocked")
	assert_str(String(_sprite(climbing).animation)).is_equal("ladder")
	_finish_match(LEFT)
	_step(all, 4.0)
	for grunt in all:
		var sprite := _sprite(grunt)
		assert_str(String(sprite.animation)).override_failure_message("unit %d" % grunt.unit_id).is_equal("cheer")
		sprite.animation_time = 0.0
		var feet: Vector2 = grunt.position + sprite._get_draw_offset()
		if grunt == climbing:
			assert_float(fposmod(feet.y, 8.0)).is_equal(3.0)
			continue
		var ground := territory.world_to_tile(feet + Vector2(0.0, 1.0))
		assert_float(feet.y).override_failure_message("unit %d at %s" % [grunt.unit_id, feet]).is_equal(ground.y * 16.0)
		assert_bool(territory.has_ground_at_tile(ground)).is_true()
		assert_bool(territory.has_ground_at_tile(ground + Vector2i.UP)).is_false()
