## Feature: ladder-sprites
## Grunts climbing and fighting on ladders: hands and boots stay on the rungs, and
## the picture never changes how a troop moves or fights.
extends GdUnitTestSuite

const GAME := preload("res://scenes/game.tscn")
const Order = preload("res://scripts/test_unit.gd").TacticalOrder
const LEFT := GameState.Team.LEFT
const RIGHT := GameState.Team.RIGHT
const TICK := 1.0 / 60.0
const SURFACE := 12
## The shaft: its column, floor tile and how many ladder tiles it holds.
const COLUMN := 20
const BOTTOM := 17
const RUNGS := 6
const RUNG_ANIMATIONS: Array[StringName] = [&"ladder", &"ladder_top"]

var game: Node
var territory: TerritoryManager
var _port := NetworkManager.DEFAULT_PORT + 860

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
	heights.fill(SURFACE)
	var shaft: Array[Vector2i] = []
	for y in range(SURFACE, BOTTOM + 1):
		shaft.append(Vector2i(COLUMN, y))
	territory.apply_test_terrain_layout(heights, shaft, [] as Array[Vector2i])
	for index in range(RUNGS):
		territory.apply_ladder(Vector2i(COLUMN, BOTTOM - index))

func after_test() -> void:
	game.free()
	get_tree().current_scene = null
	NetworkManager.shutdown()
	GameState.reset_all()

func _grunt(team: int, tile: Vector2i, id: int) -> Node2D:
	game.spawn_unit(
		territory.stand_tile_to_world_position(tile), team, "troop_grunt", id,
		game.get_troop_spawn_payload("troop_grunt")
	)
	var grunt: Node2D = game.get_unit_by_id(id)
	grunt.set_physics_process(false)
	# Attack at once, so timings are exact.
	grunt.first_swing_delay = 0.0
	grunt.get_node("Sprite").set_process(false)
	grunt.issue_tactical_order(Order.DEFEND)
	grunt.get_node("Sprite").advance(TICK)
	return grunt

func _tick(grunts: Array) -> void:
	for grunt in grunts:
		if is_instance_valid(grunt) and grunt.is_alive():
			grunt._physics_process(TICK)
	for grunt in grunts:
		if is_instance_valid(grunt) and grunt.is_alive():
			grunt.get_node("Sprite").advance(TICK)

## Two Grunts on the ladder, `gap` px apart, tough enough to keep fighting.
func _duel(lower_y: float, gap: float) -> Array[Node2D]:
	var fighters: Array[Node2D] = [
		_grunt(LEFT, Vector2i(COLUMN, 14), 1), _grunt(RIGHT, Vector2i(COLUMN, 13), 2)
	]
	fighters[0].position.y = lower_y
	fighters[1].position.y = lower_y - gap
	for fighter in fighters:
		fighter.max_health = 100000
		fighter.current_health = 100000
		fighter.get_node("Sprite").advance(TICK)
	game._invalidate_combat_cache()
	return fighters

func _drawn_feet(grunt: Node2D) -> float:
	return grunt.position.y + grunt.get_node("Sprite").position.y

## The solid art rows of one ladder frame, as world heights within a tile, that show
## a boot sole on a rung. Soles are the darkest leather color.
func _has_sole_at(sheet: TroopSheet, frame: int, row: int) -> bool:
	var region := Rect2i(sheet.get_region(frame, LEFT))
	for x in range(12, 20):
		if sheet.texture.get_image().get_pixel(region.position.x + x, row).to_html(false) == "62382c":
			return true
	return false

# --- Art ---

func test_one_climbing_frame_is_one_pixel_and_a_boot_is_on_a_rung_in_most() -> void:
	var sheet: TroopSheet = _grunt(LEFT, Vector2i(10, 11), 1).get_node("Sprite").sheet
	for animation: StringName in RUNG_ANIMATIONS:
		var data: Dictionary = sheet.animations[animation]
		assert_int(data["durations"].size()).is_equal(territory.tile_size)
		for index in range(16):
			assert_vector(sheet.get_step_offset(animation, int(data["first"]) + index)).is_equal(Vector2(0, -index))
	var first := int(sheet.animations[&"ladder"]["first"])
	var resting := 0
	for index in range(16):
		# Rung tops are 1 and 9 px below the top of each tile.
		resting += int(_has_sole_at(sheet, first + index, 17 + index) or _has_sole_at(sheet, first + index, 25 + index)) \
			if index < 7 else int(_has_sole_at(sheet, first + index, 17 + index) or _has_sole_at(sheet, first + index, 9 + index))
	assert_int(resting).is_greater_equal(10)

func test_ladder_attacks_and_hits_keep_the_normal_timing() -> void:
	var sheet: TroopSheet = _grunt(LEFT, Vector2i(10, 11), 1).get_node("Sprite").sheet
	for pair: Array in [["ladder_up", "attack"], ["ladder_down", "attack"], ["ladder_hurt", "hurt"]]:
		assert_float(sheet.get_length(pair[0])).is_equal_approx(sheet.get_length(pair[1]), 0.001)

# --- Climbing ---

func test_climbing_up_and_down_shows_the_climb_without_slipping() -> void:
	for team: int in [LEFT, RIGHT]:
		var grunt := _grunt(team, Vector2i(COLUMN, BOTTOM), 10 + team)
		var sprite: TroopSprite = grunt.get_node("Sprite")
		for goal: Vector2i in [Vector2i(COLUMN, SURFACE - 1), Vector2i(COLUMN, BOTTOM)]:
			var goal_y := territory.stand_tile_to_world_position(goal).y
			var start_y := grunt.position.y
			var ticks := 0
			var seen: Dictionary = {}
			var flips: Dictionary = {}
			grunt.issue_tactical_order(Order.MOVE, goal)
			while absf(grunt.position.y - goal_y) > 0.001 and ticks < 1000:
				ticks += 1
				_tick([grunt])
				if absf(grunt.position.y - goal_y) < 0.001:
					break
				seen[sprite.animation] = true
				flips[sprite.flip_h] = true
				# The frame says how high his hands and boots are, so the feet must be
				# drawn at exactly that height, in whole pixels.
				var frame: int = sprite._shown_frame - int(sprite.sheet.animations[sprite.animation]["first"])
				assert_float(fposmod(_drawn_feet(grunt) + frame, 16.0)).is_equal_approx(0.0, 0.001)
				assert_float(absf(sprite.position.y)).is_less_equal(1.01)
				assert_float(sprite.position.x).is_equal(0.0)
			assert_array(seen.keys()).contains_exactly_in_any_order(RUNG_ANIMATIONS)
			assert_int(flips.size()).is_equal(1)
			var pace: float = grunt.climb_sec if goal_y < start_y else grunt.drop_sec
			assert_float(ticks * TICK).is_equal_approx(RUNGS * pace, 0.1)
			for _i in range(20):
				_tick([grunt])
			assert_str(sprite.animation).is_equal("idle")
			assert_vector(sprite.position).is_equal(Vector2.ZERO)
		grunt.free()

func test_stopping_partway_holds_the_climbing_pose() -> void:
	var grunt := _grunt(LEFT, Vector2i(COLUMN, BOTTOM), 1)
	var sprite: TroopSprite = grunt.get_node("Sprite")
	grunt.issue_tactical_order(Order.MOVE, Vector2i(COLUMN, SURFACE - 1))
	for _i in range(roundi(1.2 / TICK)):
		_tick([grunt])
	grunt.issue_tactical_order(Order.DEFEND)
	for _i in range(60):
		_tick([grunt])
	var frame := sprite._shown_frame
	assert_str(sprite.animation).is_equal("ladder")
	for _i in range(120):
		_tick([grunt])
		assert_int(sprite._shown_frame).is_equal(frame)

## From a tunnel at the ladder's foot to the grass and back again.
func test_getting_on_and_off_at_a_ledge_climbs_and_walks_instead_of_leaping() -> void:
	territory.apply_test_terrain_layout(
		[] as Array[int], [Vector2i(21, BOTTOM), Vector2i(22, BOTTOM)] as Array[Vector2i], [] as Array[Vector2i]
	)
	for index in range(RUNGS):
		territory.apply_ladder(Vector2i(COLUMN, BOTTOM - index))
	var grunt := _grunt(LEFT, Vector2i(22, BOTTOM), 1)
	var sprite: TroopSprite = grunt.get_node("Sprite")
	var routes := {
		Vector2i(23, SURFACE - 1): [&"walk", &"ladder", &"ladder_top", &"walk", &"idle"],
		Vector2i(22, BOTTOM): [&"walk", &"ladder_top", &"ladder", &"walk", &"idle"],
	}
	for goal: Vector2i in routes:
		var order: Array[StringName] = []
		var last := grunt.position + sprite.position
		grunt.issue_tactical_order(Order.MOVE, goal)
		for _i in range(900):
			_tick([grunt])
			if order.is_empty() or order[-1] != sprite.animation:
				order.append(sprite.animation)
			# He never jumps, and is never drawn inside the block he steps around.
			var feet := grunt.position + sprite.position
			# Sprites keep 4 px back from a wall they walk toward, but not on a ladder.
			assert_float(feet.distance_to(last)).is_less(4.5)
			assert_bool(territory.has_ground_at_tile(territory.world_to_tile(feet - Vector2(0, 1)))).is_false()
			last = feet
		assert_array(order).is_equal(routes[goal])

func test_falling_onto_a_ladder_is_not_climbing() -> void:
	var grunt := _grunt(LEFT, Vector2i(COLUMN, SURFACE - 1), 1)
	var sprite: TroopSprite = grunt.get_node("Sprite")
	var top := grunt.position.y
	grunt.position.y -= 60.0
	sprite.advance(TICK)
	while grunt.position.y < top:
		grunt.position.y = minf(grunt.position.y + 3.0, top)
		sprite.advance(TICK)
		assert_bool(sprite.animation in RUNG_ANIMATIONS).is_false()

func test_losing_the_ladder_ends_the_climb() -> void:
	var grunt := _grunt(LEFT, Vector2i(COLUMN, 14), 1)
	var sprite: TroopSprite = grunt.get_node("Sprite")
	sprite.advance(TICK)
	assert_str(sprite.animation).is_equal("ladder")
	var tiles: Array[Vector2i] = []
	for index in range(RUNGS):
		tiles.append(Vector2i(COLUMN, BOTTOM - index))
	territory.remove_ladders(tiles)
	sprite.advance(TICK)
	assert_bool(sprite.animation in RUNG_ANIMATIONS).is_false()

# --- Fighting ---

func test_two_grunts_on_a_ladder_stab_up_and_down_from_the_rungs() -> void:
	# Every height they could meet at, including both ends of the ladder.
	for offset in range(0, 80, 3):
		var fighters := _duel((BOTTOM + 1) * 16.0 - offset, 11.7)
		var before := [fighters[0].position, fighters[1].position]
		for _i in range(30):
			_tick(fighters)
		var lower: TroopSprite = fighters[0].get_node("Sprite")
		var upper: TroopSprite = fighters[1].get_node("Sprite")
		assert_str(lower._attack_animation).is_equal("ladder_up")
		assert_str(upper._attack_animation).is_equal("ladder_down")
		var lower_feet: float = fighters[0].position.y + lower._ladder_shift
		var upper_feet: float = fighters[1].position.y + upper._ladder_shift
		# The lower one may be standing on the ground rather than on a rung.
		assert_float(lower_feet - upper_feet).is_between(20.9, 24.1)
		var ground := (BOTTOM + 1) * 16.0
		if not is_equal_approx(lower_feet, ground):
			assert_float(fposmod(lower_feet, 8.0)).is_equal_approx(3.0, 0.01)
			assert_float(lower_feet).is_less(ground)
		assert_float(fposmod(upper_feet, 8.0)).is_equal_approx(3.0, 0.01)
		assert_float(absf(lower._ladder_shift)).is_less(16.0)
		assert_float(absf(upper._ladder_shift)).is_less(16.0)
		# Only the pictures move.
		assert_vector(fighters[0].position).is_equal(before[0])
		assert_vector(fighters[1].position).is_equal(before[1])
		for fighter in fighters:
			fighter.free()
		game._invalidate_combat_cache()

func test_ladder_strikes_land_with_the_damage_and_as_often_as_on_the_ground() -> void:
	var fighters := _duel(16.0 * 16.0 - 5.0, 11.7)
	var sprite: TroopSprite = fighters[0].get_node("Sprite")
	var strikes: Array[float] = []
	for tick in range(roundi(4.0 / TICK)):
		var before: int = fighters[0].attack_count
		_tick(fighters)
		if fighters[0].attack_count != before:
			strikes.append(tick * TICK)
			assert_str(sprite.animation).is_equal("ladder_up")
			assert_int(sprite._shown_frame).is_equal(int(sprite.sheet.animations[&"ladder_up"]["first"]))
	assert_int(strikes.size()).is_equal(4)
	for index in range(1, strikes.size()):
		assert_float(strikes[index] - strikes[index - 1]).is_equal_approx(fighters[0].attack_interval, 0.02)

func test_a_hit_on_a_ladder_never_shows_him_standing_in_the_air() -> void:
	var fighters := _duel(16.0 * 16.0 - 5.0, 11.7)
	var seen: Dictionary = {}
	for _i in range(200):
		_tick(fighters)
		for fighter in fighters:
			seen[fighter.get_node("Sprite").animation] = true
	assert_array(seen.keys()).contains_exactly_in_any_order([&"ladder_up", &"ladder_down", &"ladder_hurt"])

func test_he_climbs_on_once_the_enemy_is_gone() -> void:
	var fighters := _duel(16.0 * 16.0 - 5.0, 11.7)
	for _i in range(30):
		_tick(fighters)
	fighters[1].free()
	game._invalidate_combat_cache()
	for _i in range(60):
		_tick([fighters[0]])
	var sprite: TroopSprite = fighters[0].get_node("Sprite")
	assert_str(sprite.animation).is_equal("ladder")
	assert_float(sprite._ladder_shift).is_equal(0.0)

func test_an_enemy_beside_the_ladders_foot_gets_the_normal_attack() -> void:
	var grunt := _grunt(LEFT, Vector2i(COLUMN, BOTTOM), 1)
	var enemy := _grunt(RIGHT, Vector2i(COLUMN, BOTTOM), 2)
	enemy.position.x += 8.0
	game._invalidate_combat_cache()
	_tick([grunt])
	assert_str(grunt.get_node("Sprite").animation).is_equal("attack")

func test_someone_killed_on_a_ladder_drops_to_the_ground() -> void:
	var grunt := _grunt(LEFT, Vector2i(COLUMN, 14), 1)
	var remains: TroopRemains = game.get_node("Remains")
	remains.set_process(false)
	var start := grunt.position.y
	grunt.take_damage(1000)
	assert_float(remains._remains[0].feet.y).is_equal(start)
	for _i in range(roundi(0.6 / TICK)):
		remains._process(TICK)
	assert_float(remains._remains[0].feet.y).is_equal((BOTTOM + 1) * 16.0)
	# On solid ground nobody moves.
	_grunt(LEFT, Vector2i(10, SURFACE - 1), 2).take_damage(1000)
	remains._process(TICK)
	assert_float(remains._remains[-1].feet.y).is_equal(SURFACE * 16.0)

## The picture climbs to the top and then walks across, but he really cuts the corner,
## so partway off he is no longer above the ladder.
func test_attacked_while_getting_off_a_ladder_he_still_faces_the_rungs() -> void:
	for side in [1, -1]:
		var grunt := _grunt(LEFT if side > 0 else RIGHT, Vector2i(COLUMN, SURFACE), 1)
		var sprite: TroopSprite = grunt.get_node("Sprite")
		grunt.max_health = 100
		grunt.current_health = 100
		grunt.issue_tactical_order(Order.MOVE, Vector2i(COLUMN + side * 2, SURFACE - 1))
		var ladder_x := (COLUMN + 0.5) * 16.0
		while absf(grunt.position.x - ladder_x) < 5.0:
			_tick([grunt])
		assert_bool(sprite._is_on_ladder_step()).is_true()
		var enemy := _grunt(RIGHT if side > 0 else LEFT, Vector2i(COLUMN + side, SURFACE - 1), 2)
		enemy.position.x -= side * 7.0
		enemy.max_health = 100
		enemy.current_health = 100
		_tick([grunt])
		assert_int(grunt.attack_count).is_equal(1)
		assert_str(String(sprite.animation)).is_equal("ladder_up")
		assert_float(grunt.position.x + sprite.position.x).is_equal_approx(ladder_x, 0.6)
		# Being hit there doesn't turn him around either.
		grunt.take_damage(1)
		for _count in range(12):
			_tick([grunt])
			assert_array(["ladder_up", "ladder_hurt"]).contains([String(sprite.animation)])
		grunt.free()
		enemy.free()
