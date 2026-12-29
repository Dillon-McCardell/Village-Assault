## Feature: ranger-sprites
## What the Ranger adds to troop sprites: a shot for every angle, on the ground and from a
## ladder, with the arrow leaving from her bow. How she fights stays as it was.
extends GdUnitTestSuite

const GAME := preload("res://scenes/game.tscn")
const SHEET: TroopSheet = preload("res://assets/troops/ranger_lvl1.tres")
const Order = preload("res://scripts/test_unit.gd").TacticalOrder
const LEFT := GameState.Team.LEFT
const RIGHT := GameState.Team.RIGHT
const TICK := 1.0 / 60.0
const SURFACE := 12
## The point of an arrow, from tools/art/draw_ranger.lua.
const POINT_COLORS: Array[Color] = [Color("f8fbff"), Color("c9d2de")]

var game: Node
var territory: TerritoryManager
var arrows: ArrowVolley
var _image: Image = SHEET.texture.get_image()
var _port := NetworkManager.DEFAULT_PORT + 2700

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
	arrows = game.arrows
	arrows.set_physics_process(false)
	_set_ground({}, [])

func after_test() -> void:
	game.free()
	get_tree().current_scene = null
	NetworkManager.shutdown()
	GameState.reset_all()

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

func _troop(kind: String, tile: Vector2i, id: int, team: int = LEFT) -> Node2D:
	game.spawn_unit(territory.stand_tile_to_world_position(tile), team, kind, id, game.get_troop_spawn_payload(kind))
	var troop: Node2D = game.get_unit_by_id(id)
	troop.set_physics_process(false)
	troop.first_swing_delay = 0.0
	# Spawning puts troops on the ground, and some tests want one in mid-air.
	troop.position = territory.stand_tile_to_world_position(tile)
	troop.get_node("Sprite").set_process(false)
	troop.issue_tactical_order(Order.DEFEND)
	troop.get_node("Sprite").advance(TICK)
	return troop

func _tick(troops: Array) -> void:
	for troop: Node2D in troops:
		troop._physics_process(TICK)
		troop.get_node("Sprite").advance(TICK)

## Runs them until the first one shoots. Returns the arrow, before it has moved.
func _wait_for_shot(troops: Array, seconds: float = 3.0) -> ArrowVolley.Arrow:
	var shots: int = troops[0].attack_count
	for _index in range(roundi(seconds / TICK)):
		_tick(troops)
		if troops[0].attack_count > shots:
			return arrows._arrows[-1]
	return null

func _get_angle(arrow: ArrowVolley.Arrow) -> float:
	return rad_to_deg(atan2(arrow.velocity.y, absf(arrow.velocity.x)))

# --- Art ---

func test_every_animation_fits_the_timing_the_game_gives_it() -> void:
	var ranger := _troop("troop_ranger", Vector2i(20, 11), 1)
	assert_float(SHEET.get_length(&"walk") * ranger.speed).is_equal_approx(32.0, 0.5)
	for shot in RangerSprite.get_shots():
		for animation: StringName in [shot.ground, shot.ladder]:
			assert_float(SHEET.get_length(animation)).override_failure_message(animation).is_equal_approx(ranger.attack_interval, 0.01)
	assert_float(SHEET.get_length(&"climb")).is_equal_approx(ranger.climb_sec, 0.001)
	assert_float(SHEET.get_length(&"climb_two")).is_equal_approx(ranger.climb_two_sec, 0.001)
	assert_float(SHEET.get_length(&"roll")).is_equal_approx(ranger.drop_sec, 0.001)
	assert_float(SHEET.get_length(&"roll_two")).is_equal_approx(ranger.drop_two_sec, 0.001)
	assert_float(SHEET.get_length(&"knocked")).is_equal_approx(ranger.KNOCK_FLIGHT_SEC, 0.001)
	assert_float(SHEET.get_length(&"get_up")).is_equal_approx(ranger.GET_UP_SEC, 0.001)
	assert_float(SHEET.get_length(&"arrive") + ranger.ARRIVAL_HIDDEN_SEC).is_less(ranger.ARRIVAL_OVER_SEC)
	for animation: StringName in [&"ladder", &"ladder_high", &"ladder_top"]:
		assert_int(SHEET.animations[animation]["durations"].size()).is_equal(16)

## Steps take as long as walking the same distance did before she had art.
func test_her_size_hitbox_and_pace_are_what_they_were() -> void:
	var ranger := _troop("troop_ranger", Vector2i(20, 11), 1)
	assert_bool(ranger.get_node("Body").visible).is_false()
	assert_vector(ranger.get_hit_rect().size).is_equal(Vector2(16, 32))
	assert_vector(ranger._selection_body_rect().size).is_equal(Vector2(16, 32))
	assert_float(ranger.climb_sec).is_equal_approx(Vector2(16, 16).length() / ranger.speed, 0.01)
	assert_float(ranger.climb_two_sec).is_equal_approx(Vector2(16, 32).length() / ranger.speed, 0.01)

## The table in RangerSprite says where each arrow's point is. The art has to agree.
func test_the_arrow_is_drawn_where_the_shot_says_it_is() -> void:
	for shot in RangerSprite.get_shots():
		for spot: Array in [[shot.ground, shot.ground_point], [shot.ladder, shot.ladder_point]]:
			var data: Dictionary = SHEET.animations[spot[0]]
			var last := int(data["first"]) + (data["durations"] as PackedFloat32Array).size() - 1
			var corner: Vector2 = Vector2(SHEET.get_region(last, LEFT).position) + Vector2(SHEET.foot) + spot[1]
			var found := false
			for x in range(-2, 3):
				for y in range(-2, 3):
					var pixel := _image.get_pixelv(Vector2i(corner) + Vector2i(x, y))
					found = found or POINT_COLORS.any(func(color: Color) -> bool: return pixel.is_equal_approx(color))
			assert_bool(found).override_failure_message("%s has no arrow at %s" % spot).is_true()

# --- Shooting ---

## Where her target is, with her on the ledge at (20, 11). One is in mid-air.
func test_the_drawn_angle_matches_the_launch_for_both_teams() -> void:
	var seen: Dictionary = {}
	for case: Array in [
		[{}, 5, 0], [{}, 9, 0], [{26: 8, 27: 8}, 6, -4], [{}, 2, -5], [{25: 17, 24: 17, 23: 17, 22: 17, 21: 17, 26: 17}, 5, 5],
		[{21: 17, 22: 17, 23: 17, 24: 17, 25: 17, 26: 17, 27: 17, 28: 17}, 8, 5], [{21: 19, 22: 19, 23: 19, 24: 19}, 3, 7],
	]:
		for team in [LEFT, RIGHT]:
			var ahead := 1 if team == LEFT else -1
			var columns: Dictionary = {}
			for x: int in case[0]:
				columns[20 + (x - 20) * ahead] = case[0][x]
			_set_ground(columns, [])
			var ranger := _troop("troop_ranger", Vector2i(20, 11), 1, team)
			var enemy := _troop("troop_grunt", Vector2i(20 + case[1] * ahead, 11 + case[2]), 2, 1 - team)
			var arrow := _wait_for_shot([ranger])
			var message := "%s for team %d" % [case, team]
			assert_object(arrow).override_failure_message(message).is_not_null()
			var sprite: RangerSprite = ranger.get_node("Sprite")
			var shot := RangerSprite.find_shot(_get_angle(arrow))
			seen[shot.ground] = true
			assert_str(sprite.animation).override_failure_message(message).is_equal(shot.ground)
			assert_int(sprite._shown_frame).is_equal(int(SHEET.animations[shot.ground]["first"]))
			assert_bool(sprite.flip_h).is_equal(team == RIGHT)
			arrows.clear()
			ranger.free()
			enemy.free()
	assert_array(seen.keys()).contains([&"attack", &"attack_up", &"attack_steep", &"attack_down", &"attack_low"])

func test_shots_cover_every_angle_and_far_ones_still_look_level() -> void:
	for case: Array in [
		[-88.0, "attack_lob"], [-65.0, "attack_steep"], [-35.0, "attack_up"], [-21.0, "attack"], [0.0, "attack"],
		[28.0, "attack_down"], [50.0, "attack_low"], [89.0, "attack_low"],
	]:
		assert_str(RangerSprite.find_shot(case[0]).ground).is_equal(case[1])

func test_a_lob_over_an_obstacle_is_drawn_as_one() -> void:
	var ranger := _troop("troop_ranger", Vector2i(20, 11), 1)
	_troop("troop_grunt", Vector2i(30, 11), 2, RIGHT)
	territory.apply_test_terrain_layout([] as Array[int], [] as Array[Vector2i], [Vector2i(25, 10)] as Array[Vector2i])
	var arrow := _wait_for_shot([ranger])
	assert_float(_get_angle(arrow)).is_less(-50.0)
	assert_array(["attack_steep", "attack_lob"]).contains([String(ranger.get_node("Sprite").animation)])

func test_the_arrow_leaves_from_the_bow_and_joins_its_real_path() -> void:
	for team in [LEFT, RIGHT]:
		var ahead := 1 if team == LEFT else -1
		var ranger := _troop("troop_ranger", Vector2i(20, 11), 1, team)
		var enemy := _troop("troop_grunt", Vector2i(20 + 9 * ahead, 11), 2, 1 - team)
		# A crowd draws her somewhere else than she really is.
		ranger.crowd_offset = Vector2(5, 0)
		ranger.get_node("Sprite").advance(TICK)
		var arrow := _wait_for_shot([ranger])
		var drawn_at: Vector2 = ranger.get_drawn_crowd_offset()
		var point := RangerSprite.find_shot(_get_angle(arrow)).ground_point
		assert_vector(arrow.tip).is_equal(ranger._muzzle())
		assert_vector(arrows.get_drawn_tip(arrow)).is_equal_approx(
			ranger.position + drawn_at + Vector2(point.x * ahead, point.y), Vector2(0.6, 0.6)
		)
		# It never slides backward while it catches up.
		var last := arrows.get_drawn_tip(arrow).x
		while arrow.elapsed < ArrowVolley.LEAVE_BOW_SEC:
			arrows._physics_process(TICK)
			assert_float((arrows.get_drawn_tip(arrow).x - last) * ahead).is_greater(0.0)
			last = arrows.get_drawn_tip(arrow).x
		assert_vector(arrows.get_drawn_tip(arrow)).is_equal(arrow.tip)
		arrows.clear()
		ranger.free()
		enemy.free()

func test_a_shot_from_a_troop_that_is_gone_starts_on_its_path() -> void:
	arrows._receive_launch(7, LEFT, Vector2(328, 184), Vector2(268, 0), 1.0, 99)
	assert_vector(arrows.get_drawn_tip(arrows._arrows[-1])).is_equal(Vector2(328, 184))

func test_the_angle_reaches_the_other_player_with_the_shot() -> void:
	var ranger := _troop("troop_ranger", Vector2i(20, 11), 1)
	var config: SceneReplicationConfig = ranger.synchronizer.replication_config
	assert_bool(config.has_property(NodePath(":aim_degrees"))).is_true()
	# As on a client: only the replicated values change.
	ranger.aim_degrees = -60.0
	ranger.attack_count += 1
	ranger.current_status = ranger.TroopStatus.ENGAGING_ENEMY
	ranger.get_node("Sprite").advance(TICK)
	assert_str(ranger.get_node("Sprite").animation).is_equal("attack_steep")

# --- Ladders ---

## A ladder up the side of a cliff, with open air to its right, or in a narrow shaft.
func _build_ladder(is_open: bool) -> void:
	var columns: Dictionary = {}
	for x in range(21, 40):
		columns[x] = 18 if is_open else SURFACE
	_set_ground(columns, [Rect2i(20, 12, 1, 6)])
	for y in range(12, 18):
		territory.place_ladder(Vector2i(20, y))

func test_on_a_ladder_she_faces_her_target_and_leans_out_over_the_drop() -> void:
	_build_ladder(true)
	var ranger := _troop("troop_ranger", Vector2i(20, 14), 1)
	_troop("troop_grunt", Vector2i(26, 17), 2, RIGHT)
	var sprite: RangerSprite = ranger.get_node("Sprite")
	assert_str(sprite.animation).is_equal("ladder")
	# Her health bar is as close to her head as on the ground.
	assert_float(ranger.get_health_bar_root().position.y).is_greater(-34.0)
	var arrow := _wait_for_shot([ranger])
	assert_object(arrow).is_not_null()
	assert_str(sprite.animation).is_equal(RangerSprite.find_shot(_get_angle(arrow)).ladder)
	assert_bool(sprite.flip_h).is_false()
	for _index in range(30):
		_tick([ranger])
	assert_bool(sprite._is_ladder_attack(sprite.animation)).is_true()
	# Her boots rest on a rung, and she is over the middle of the ladder.
	assert_float(fposmod(ranger.position.y + sprite.position.y - TroopSprite.RUNG_FEET, TroopSprite.RUNG_SPACING)).is_equal_approx(0.0, 0.01)
	assert_float(ranger.position.x + sprite.position.x).is_equal(20.5 * 16.0)

func test_in_a_shaft_she_does_not_lean_into_the_wall() -> void:
	_build_ladder(false)
	var ranger := _troop("troop_ranger", Vector2i(20, 13), 1)
	_troop("troop_grunt", Vector2i(20, 17), 2, RIGHT)
	var sprite: RangerSprite = ranger.get_node("Sprite")
	assert_object(_wait_for_shot([ranger])).is_not_null()
	assert_str(sprite.animation).is_equal("ladder_shot_low")
	assert_float(ranger.position.x + sprite.position.x).is_equal(20.5 * 16.0 - RangerSprite.LADDER_LEAN * ranger.get_facing())

# --- Getting around ---

## Opaque pixels inside solid ground right now.
func _count_pixels_in_ground(ranger: Node2D) -> int:
	var sprite: TroopSprite = ranger.get_node("Sprite")
	var region := Rect2i(sprite.region_rect)
	var corner: Vector2 = ranger.position + sprite.position + sprite.offset
	var count := 0
	for x in range(region.size.x):
		var source := region.size.x - 1 - x if sprite.flip_h else x
		for y in range(region.size.y):
			if _image.get_pixel(region.position.x + source, region.position.y + y).a > 0.0 \
					and territory.has_ground_at_tile(territory.world_to_tile(corner + Vector2(x + 0.5, y + 0.5))):
				count += 1
	return count

func test_steps_of_one_and_two_blocks_have_their_own_animation_outside_the_ground() -> void:
	var columns: Dictionary = {}
	for x in range(16, 34):
		columns[x] = 11 if x < 20 else (9 if x < 28 else 10)
	for team in [LEFT, RIGHT]:
		_set_ground(columns, [])
		var ranger := _troop("troop_ranger", Vector2i(13 if team == LEFT else 36, 11), 1, team)
		ranger.issue_tactical_order(Order.MOVE, Vector2i(36 if team == LEFT else 13, 11))
		var sprite: TroopSprite = ranger.get_node("Sprite")
		var seen: Array[String] = []
		for _index in range(roundi(18.0 / TICK)):
			_tick([ranger])
			if seen.is_empty() or seen[-1] != String(sprite.animation):
				seen.append(String(sprite.animation))
			if sprite.animation in [&"climb", &"climb_two", &"roll", &"roll_two"]:
				assert_int(_count_pixels_in_ground(ranger)).override_failure_message(
					"%s frame %d" % [sprite.animation, sprite._shown_frame]
				).is_equal(0)
			if ranger.current_order == Order.DEFEND and sprite.animation == &"idle":
				break
		var steps := seen.filter(func(animation: String) -> bool: return not animation in ["walk", "idle"])
		assert_array(steps).is_equal(
			["climb", "climb_two", "roll", "roll_two"] if team == LEFT else ["climb_two", "climb", "roll_two", "roll"]
		)
		ranger.free()

func test_ladders_in_a_narrow_shaft_and_a_fall() -> void:
	_build_ladder(false)
	var ranger := _troop("troop_ranger", Vector2i(18, 11), 1)
	ranger.issue_tactical_order(Order.MOVE, Vector2i(20, 17))
	var sprite: TroopSprite = ranger.get_node("Sprite")
	var seen: Dictionary = {}
	for _index in range(roundi(8.0 / TICK)):
		_tick([ranger])
		seen[String(sprite.animation)] = true
	assert_array(seen.keys()).contains(["ladder", "ladder_high", "ladder_top"])
	assert_array(seen.keys()).not_contains(["fall"])
	ranger.free()
	# Standing on a pillar that is dug away.
	_set_ground({24: 8}, [])
	ranger = _troop("troop_ranger", Vector2i(24, 7), 2)
	sprite = ranger.get_node("Sprite")
	_set_ground({}, [])
	seen.clear()
	for _index in range(roundi(2.0 / TICK)):
		_tick([ranger])
		seen[String(sprite.animation)] = true
	assert_array(seen.keys()).contains(["fall", "land", "idle"])

## In front of a wall she steps back for her bow, but never off a ledge behind her.
func test_she_makes_room_for_her_bow_in_front_of_a_wall() -> void:
	_set_ground({22: 9, 23: 9}, [])
	var ranger := _troop("troop_ranger", Vector2i(21, 11), 1)
	var sprite: TroopSprite = ranger.get_node("Sprite")
	assert_float(sprite.position.x).is_equal(-(RangerSprite.BOW_CLEARANCE - 8.0))
	_set_ground({22: 9, 23: 9, 20: 15, 19: 15}, [])
	sprite.advance(TICK)
	assert_float(sprite.position.x).is_equal(-(TroopSprite.WALL_CLEARANCE - 8.0))

func test_a_ranger_leaves_remains() -> void:
	var ranger := _troop("troop_ranger", Vector2i(20, 11), 1)
	ranger.take_damage(10000)
	assert_int(game.get_node("Remains").get_count()).is_equal(1)
