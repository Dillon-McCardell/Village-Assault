extends Camera2D

signal zoom_changed

## Godot 4 zoom: values above 1 magnify the world.
@export var min_zoom: float = 0.5
@export var max_zoom: float = 6.0
## Each zoom step multiplies or divides zoom by (1 + zoom_step), so steps feel
## even across the whole range.
@export var zoom_step: float = 0.32
## Extra room past the map edges the camera center may travel, in world pixels.
@export var bounds_margin: float = 32.0
## Multiplier on 1:1 trackpad panning. 1.0 moves the map exactly with the fingers.
@export var trackpad_pan_scale: float = 1.0

## Godot's macOS backend scales precise (trackpad) scroll deltas by 0.03 before
## emitting InputEventPanGesture, so one delta unit is 1 / 0.03 screen points.
const PAN_GESTURE_DELTA_PER_POINT: float = 0.03
@export var drag_button: int = MOUSE_BUTTON_RIGHT
@export var zoom_sensitivity: float = 0.2
@export var move_speed: float = 300.0

var _dragging: bool = false
var _world_rect: Rect2 = Rect2()
var _has_world_rect: bool = false

func _ready() -> void:
	_ensure_input_actions()
	set_process(true)
	set_process_input(true)

func _input(event: InputEvent) -> void:
	if _is_over_ui():
		return
	var event_class := event.get_class()
	if event_class == "InputEventMagnify" or event_class == "InputEventMagnifyGesture":
		var factor: float = float(event.get("factor"))
		_apply_zoom(1.0 + (factor - 1.0) * zoom_sensitivity, event.get("position"))
		return
	if event_class == "InputEventPanGesture":
		var raw_delta: Variant = event.get("delta")
		if raw_delta is Vector2:
			var delta: Vector2 = raw_delta
			# Trackpad pans track the fingers 1:1 at any zoom.
			global_position += pan_gesture_to_viewport_units(delta) * trackpad_pan_scale / zoom.x
		return
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP and event.pressed:
			_apply_zoom(1.0 + zoom_step, event.position)
			return
		if event.button_index == MOUSE_BUTTON_WHEEL_DOWN and event.pressed:
			_apply_zoom(1.0 / (1.0 + zoom_step), event.position)
			return
		if event.button_index == drag_button:
			_dragging = event.pressed
			return
	if event is InputEventMouseMotion:
		if _dragging or (event.button_mask & (1 << (drag_button - 1))) != 0:
			# Dragging keeps the grabbed world point under the cursor.
			global_position -= event.relative / zoom.x

func _process(delta: float) -> void:
	_handle_keyboard_move(delta)
	_handle_keyboard_zoom()
	_apply_limits()

func _handle_keyboard_move(delta: float) -> Vector2:
	var dir := Vector2.ZERO
	if Input.is_action_pressed("cam_left"):
		dir.x -= 1.0
	if Input.is_action_pressed("cam_right"):
		dir.x += 1.0
	if Input.is_action_pressed("cam_up"):
		dir.y -= 1.0
	if Input.is_action_pressed("cam_down"):
		dir.y += 1.0
	if dir != Vector2.ZERO:
		# Keyboard panning covers the same screen distance at any zoom.
		global_position += dir.normalized() * move_speed * delta / zoom.x
	return dir

func _handle_keyboard_zoom() -> void:
	if Input.is_action_just_pressed("cam_zoom_in"):
		_apply_zoom(1.0 + zoom_step)
	elif Input.is_action_just_pressed("cam_zoom_out"):
		_apply_zoom(1.0 / (1.0 + zoom_step))

func _ensure_input_actions() -> void:
	_add_action_if_missing("cam_left", [KEY_LEFT, KEY_A])
	_add_action_if_missing("cam_right", [KEY_RIGHT, KEY_D])
	_add_action_if_missing("cam_up", [KEY_UP, KEY_W])
	_add_action_if_missing("cam_down", [KEY_DOWN, KEY_S])
	_add_action_if_missing("cam_zoom_in", [KEY_Q, KEY_EQUAL, KEY_KP_ADD])
	_add_action_if_missing("cam_zoom_out", [KEY_E, KEY_MINUS, KEY_KP_SUBTRACT])

func _add_action_if_missing(action_name: String, keys: Array) -> void:
	if InputMap.has_action(action_name):
		return
	InputMap.add_action(action_name)
	for keycode in keys:
		var ev := InputEventKey.new()
		ev.keycode = keycode as Key
		InputMap.action_add_event(action_name, ev)

## Converts a pan-gesture delta to base viewport units: delta -> screen points
## -> window pixels -> viewport units under the canvas_items stretch.
func pan_gesture_to_viewport_units(delta: Vector2) -> Vector2:
	var points := delta / PAN_GESTURE_DELTA_PER_POINT
	var window_pixels := Vector2(DisplayServer.window_get_size())
	if window_pixels.x <= 0.0:
		return points
	var points_per_window := window_pixels / maxf(1.0, DisplayServer.screen_get_scale())
	return points * (get_viewport_rect().size.x / points_per_window.x)

## Zooms by `factor` (above 1 zooms in). With a screen `focus` point, the world
## point under it stays put, so zooming in homes in on the cursor.
func _apply_zoom(factor: float, focus: Variant = null) -> void:
	var next_zoom := clampf(zoom.x * factor, min_zoom, max_zoom)
	if is_equal_approx(next_zoom, zoom.x):
		return
	if focus is Vector2:
		var from_center: Vector2 = (focus as Vector2) - get_viewport_rect().size * 0.5
		var world_focus := global_position + from_center / zoom.x
		global_position = world_focus - from_center / next_zoom
	zoom = Vector2(next_zoom, next_zoom)
	_apply_limits()
	zoom_changed.emit()

func _is_over_ui() -> bool:
	var hovered := get_viewport().gui_get_hovered_control()
	if hovered == null:
		return false
	if not hovered.is_visible_in_tree():
		return false
	if hovered.name == "UI":
		return false
	if hovered is Button or hovered is LineEdit or hovered is OptionButton or hovered is CheckBox or hovered is HSlider or hovered is VSlider:
		return true
	return hovered.mouse_filter == Control.MOUSE_FILTER_STOP and hovered != self


## The camera center may sit anywhere over the map plus `bounds_margin`, so any
## tile, including corners and bedrock, can be brought to the screen center at
## every zoom. The bounds don't depend on zoom, so zooming never snaps the view.
func _apply_limits() -> void:
	if not _has_world_rect:
		return
	global_position = global_position.clamp(
		_world_rect.position - Vector2.ONE * bounds_margin,
		_world_rect.end + Vector2.ONE * bounds_margin
	)

func get_center_bounds() -> Rect2:
	return _world_rect.grow(bounds_margin)

func set_world_rect(rect: Rect2) -> void:
	_world_rect = rect
	_has_world_rect = rect.size != Vector2.ZERO
