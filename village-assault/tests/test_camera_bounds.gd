## Feature: camera-bounds
## The camera can center any map tile at any zoom, zooms toward the cursor,
## and pans 1:1 with the pointer.
extends GdUnitTestSuite

const GAME_SCENE: PackedScene = preload("res://scenes/game.tscn")

var game: Node
var camera: Camera2D

func _start(width: int, height: int) -> void:
	NetworkManager.stop_auto_reconnect()
	NetworkManager.shutdown()
	GameState.reset_all()
	GameState.set_world_settings(width, height, 9, false)
	game = GAME_SCENE.instantiate()
	get_tree().root.add_child(game)
	get_tree().current_scene = game
	camera = game.get_node("Camera2D") as Camera2D

func after_test() -> void:
	if game != null and is_instance_valid(game):
		game.free()
	get_tree().current_scene = null
	NetworkManager.shutdown()
	GameState.reset_all()

func _wheel(button: MouseButton, screen_pos: Vector2) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = button
	event.pressed = true
	event.position = screen_pos
	camera._input(event)

func test_every_map_corner_can_be_centered_at_min_and_max_zoom() -> void:
	for dims in [Vector2i(64, 20), Vector2i(128, 60)]:
		_start(dims.x, dims.y)
		var world: Rect2 = game.territory_manager.get_world_pixel_rect()
		for zoom_value in [camera.min_zoom, 1.0, camera.max_zoom]:
			camera.zoom = Vector2(zoom_value, zoom_value)
			for corner in [world.position, Vector2(world.end.x, world.position.y), world.end, Vector2(world.position.x, world.end.y)]:
				camera.global_position = corner
				camera._apply_limits()
				assert_vector(camera.global_position).override_failure_message(
					"%s zoom %.2f: corner %s was clamped to %s" % [dims, zoom_value, corner, camera.global_position]
				).is_equal_approx(corner, Vector2.ONE * 0.01)
		after_test()

func test_bounds_stop_the_camera_just_past_the_map() -> void:
	_start(64, 20)
	var world: Rect2 = game.territory_manager.get_world_pixel_rect()
	camera.global_position = world.position - Vector2(5000, 5000)
	camera._apply_limits()
	assert_vector(camera.global_position).is_equal(world.position - Vector2.ONE * camera.bounds_margin)
	camera.global_position = world.end + Vector2(5000, 5000)
	camera._apply_limits()
	assert_vector(camera.global_position).is_equal(world.end + Vector2.ONE * camera.bounds_margin)

func test_wheel_up_zooms_in_toward_the_cursor() -> void:
	_start(64, 20)
	await get_tree().process_frame
	camera.zoom = Vector2.ONE
	camera.global_position = Vector2(400, 160)
	# The canvas transform follows the camera on the next frame.
	await get_tree().process_frame
	var cursor := Vector2(200, 150)
	var world_before: Vector2 = game._screen_to_world_position(cursor)
	_wheel(MOUSE_BUTTON_WHEEL_UP, cursor)
	await get_tree().process_frame
	assert_float(camera.zoom.x).is_greater(1.0)
	assert_vector(game._screen_to_world_position(cursor)).is_equal_approx(world_before, Vector2.ONE * 0.5)
	_wheel(MOUSE_BUTTON_WHEEL_DOWN, cursor)
	await get_tree().process_frame
	assert_float(camera.zoom.x).is_equal_approx(1.0, 0.0001)
	assert_vector(game._screen_to_world_position(cursor)).is_equal_approx(world_before, Vector2.ONE * 0.5)

func test_zoom_reaches_close_inspection_and_steps_are_multiplicative() -> void:
	_start(64, 20)
	camera.zoom = Vector2.ONE
	for _i in range(40):
		camera._apply_zoom(1.0 + camera.zoom_step)
	assert_float(camera.zoom.x).is_equal(camera.max_zoom)
	assert_float(camera.max_zoom).is_greater_equal(6.0)
	camera.zoom = Vector2(2, 2)
	camera._apply_zoom(1.0 + camera.zoom_step)
	assert_float(camera.zoom.x).is_equal_approx(2.0 * (1.0 + camera.zoom_step), 0.0001)

func test_drag_keeps_the_grabbed_world_point_under_the_cursor() -> void:
	_start(64, 20)
	for zoom_value in [0.5, 1.0, 4.0]:
		camera.zoom = Vector2(zoom_value, zoom_value)
		camera.global_position = Vector2(512, 160)
		var start := camera.global_position
		var motion := InputEventMouseMotion.new()
		motion.relative = Vector2(40, -20)
		motion.button_mask = 1 << (MOUSE_BUTTON_RIGHT - 1)
		camera._input(motion)
		assert_vector(camera.global_position).is_equal_approx(
			start - Vector2(40, -20) / zoom_value, Vector2.ONE * 0.001
		)

func test_trackpad_pan_scales_finger_travel_consistently_at_any_zoom() -> void:
	_start(64, 20)
	for zoom_value in [1.0, 3.0]:
		camera.zoom = Vector2(zoom_value, zoom_value)
		camera.global_position = Vector2(512, 160)
		var start := camera.global_position
		# 30 screen points of finger travel, as macOS reports it.
		var gesture := InputEventPanGesture.new()
		gesture.delta = Vector2(30, 0) * camera.PAN_GESTURE_DELTA_PER_POINT
		camera._input(gesture)
		var units_per_point: float = camera.get_viewport_rect().size.x / (
			float(DisplayServer.window_get_size().x) / maxf(1.0, DisplayServer.screen_get_scale())
		)
		# The world moved 30 points' worth of screen (times the pan scale),
		# shrunk by zoom.
		assert_float(camera.global_position.x - start.x).is_equal_approx(
			30.0 * units_per_point * camera.trackpad_pan_scale / zoom_value, 0.01
		)
		# Far faster than the old 1.25 x delta pan, which barely moved.
		assert_float(camera.global_position.x - start.x).is_greater(5.0 / zoom_value)
