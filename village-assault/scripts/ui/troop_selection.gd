class_name TroopSelection
extends RefCounted

## Which of their own troops a player has selected, and which of those will take the next
## order. Belongs to this player's own peer, and nothing here is sent. Orders are sent by
## `game.gd` and checked by the host.
##
## `unit_ids` is the whole selection. The command bar can switch single troops or kinds off
## without losing them, so only the active ones follow an order.

## The player right-clicked the ground to send the active troops there.
signal move_requested(screen_position: Vector2)

const DRAG_THRESHOLD: float = 6.0
const PANEL_INTERVAL_SEC: float = 0.1
const MOVE: int = preload("res://scripts/test_unit.gd").TacticalOrder.MOVE

## Read these freely, but change them only through the functions below.
var unit_ids: Array[int] = []
## The order the command bar shows as chosen.
var order: int = MOVE

var _active: Dictionary = {}
var _units_root: Node2D
var _panel: TroopCommandUI
var _panel_wait: float = 0.0
var _dragging: bool = false
var _drag_start: Vector2 = Vector2.ZERO
var _right_pressed: bool = false
var _right_start: Vector2 = Vector2.ZERO
var _right_dragged: bool = false

func _init(units_root: Node2D, panel: TroopCommandUI) -> void:
	_units_root = units_root
	_panel = panel

func get_active_ids() -> Array[int]:
	return unit_ids.filter(is_active)

func is_active(unit_id: int) -> bool:
	return _active.has(unit_id)

## Selects these, leaving out troops that aren't the player's. With `additive`, each one is
## added, or taken out if it was already selected.
func select(chosen_ids: Array, additive: bool = false) -> void:
	var own := _get_own_troops()
	if not additive:
		unit_ids.clear()
	for unit_id: int in chosen_ids:
		if not own.has(unit_id):
			continue
		if additive and unit_ids.has(unit_id):
			unit_ids.erase(unit_id)
		else:
			unit_ids.append(unit_id)
	unit_ids.sort()
	order = MOVE
	activate_all()

func clear() -> void:
	select([])

func activate_all() -> void:
	_active.clear()
	set_active(unit_ids, true)

func set_active(chosen_ids: Array, active: bool) -> void:
	for unit_id: int in chosen_ids:
		if active and unit_ids.has(unit_id):
			_active[unit_id] = true
		elif not active:
			_active.erase(unit_id)
	refresh()

func set_kind_active(item_id: String, active: bool) -> void:
	set_active(_get_ids_of_kind(item_id), active)

## Leaves only this kind active. With `additive`, switches the kind on or off instead.
func filter_to_kind(item_id: String, additive: bool = false) -> void:
	var kind := _get_ids_of_kind(item_id)
	if not additive:
		_active.clear()
	set_active(kind, not additive or kind.is_empty() or not kind.all(is_active))

func set_order(new_order: int) -> void:
	order = new_order
	refresh()

## Drops troops that died. Call it every tick.
func prune() -> void:
	if unit_ids.is_empty():
		return
	var own := _get_own_troops()
	var living: Array[int] = unit_ids.filter(func(unit_id: int) -> bool: return own.has(unit_id))
	if living.size() == unit_ids.size():
		return
	unit_ids = living
	for unit_id: int in _active.keys():
		if not own.has(unit_id):
			_active.erase(unit_id)
	refresh()

## Shows the selection on the troops and in the command bar.
func refresh() -> void:
	var own := _get_own_troops()
	for unit_id: int in own:
		own[unit_id].set_selection_visual(unit_ids.has(unit_id), is_active(unit_id))
	_update_panel(own)

## Keeps health and status in the command bar up to date.
func update_panel(delta: float) -> void:
	_panel_wait -= delta
	if unit_ids.is_empty():
		_panel_wait = 0.0
	elif _panel_wait <= 0.0:
		_panel_wait = PANEL_INTERVAL_SEC
		_update_panel(_get_own_troops())

## Left button selects, by click or by dragging a box. Right button sends troops.
func handle_mouse(event: InputEventMouse, is_over_ui: bool) -> void:
	if event is InputEventMouseMotion:
		if _dragging and _is_drag(_drag_start, event.position):
			_panel.show_selection_rect(_to_rect(_drag_start, event.position))
		if _right_pressed and event.position.distance_to(_right_start) >= DRAG_THRESHOLD:
			_right_dragged = true
	elif event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed and not is_over_ui:
			_dragging = true
			_drag_start = event.position
		elif not event.pressed and _dragging:
			_dragging = false
			_panel.hide_selection_rect()
			_select_on_screen(event.position, event.shift_pressed)
	elif event.button_index == MOUSE_BUTTON_RIGHT:
		if event.pressed and not is_over_ui and not unit_ids.is_empty():
			_right_pressed = true
			_right_start = event.position
			_right_dragged = false
		elif not event.pressed and _right_pressed:
			_right_pressed = false
			# A right drag moves the camera.
			if not _right_dragged and not is_over_ui and order == MOVE and not _active.is_empty():
				move_requested.emit(event.position)

func cancel_mouse() -> void:
	_dragging = false
	_right_pressed = false

func _select_on_screen(finish: Vector2, additive: bool) -> void:
	var area := _to_rect(_drag_start, finish)
	var own := _get_own_troops()
	var canvas := _units_root.get_viewport().get_canvas_transform()
	var is_box := _is_drag(_drag_start, finish)
	var found: Array[int] = []
	var nearest := INF
	for unit_id: int in own:
		var troop: Node2D = own[unit_id]
		if not troop.visible:
			continue
		var body: Rect2 = troop.get_selection_world_rect()
		var on_screen := _to_rect(canvas * body.position, canvas * body.end)
		if is_box:
			if area.intersects(on_screen, true):
				found.append(unit_id)
		elif on_screen.has_point(area.get_center()):
			# A click takes the nearest of the troops drawn there, or the lowest id.
			var drawn_at: Vector2 = canvas * (troop.global_position + troop.get_drawn_crowd_offset())
			var distance := area.get_center().distance_squared_to(drawn_at)
			if distance < nearest and not is_equal_approx(distance, nearest):
				nearest = distance
				found = [unit_id]
	select(found, additive)

func _is_drag(start: Vector2, finish: Vector2) -> bool:
	return _to_rect(start, finish).size.length() >= DRAG_THRESHOLD

## At least 2 px each way, so that a click still covers something.
func _to_rect(start: Vector2, finish: Vector2) -> Rect2:
	var rect := Rect2(start, finish - start).abs()
	if rect.size.x < 1.0:
		rect = Rect2(rect.position.x - 1.0, rect.position.y, 2.0, rect.size.y)
	if rect.size.y < 1.0:
		rect = Rect2(rect.position.x, rect.position.y - 1.0, rect.size.x, 2.0)
	return rect

func _update_panel(own: Dictionary) -> void:
	var entries: Array[Dictionary] = []
	for unit_id in unit_ids:
		if own.has(unit_id):
			entries.append(_describe(own[unit_id]))
	_panel.update_selection(entries, _active, order)

func _describe(troop: Node2D) -> Dictionary:
	return {
		"unit_id": troop.unit_id,
		"item_id": troop.item_id,
		"current_health": troop.current_health,
		"max_health": troop.max_health,
		"current_status": troop.current_status,
		"portrait_color": _get_portrait_color(troop),
		"role_actions": troop.get_role_actions() if troop.has_method("get_role_actions") else [],
		"node": troop,
	}

func _get_portrait_color(troop: Node2D) -> Color:
	var shape := (troop.get_node_or_null("TopBody") if troop.has_node("TopBody") else troop.get_node("Body")) as Polygon2D
	return shape.color

## The player's living troops by unit id, in unit id order.
func _get_own_troops() -> Dictionary:
	var troops: Array[Node] = _units_root.get_children().filter(
		func(troop: Node) -> bool: return troop.team == GameState.local_team and troop.is_alive()
	)
	troops.sort_custom(func(a: Node, b: Node) -> bool: return a.unit_id < b.unit_id)
	var own: Dictionary = {}
	for troop in troops:
		own[troop.unit_id] = troop
	return own

func _get_ids_of_kind(item_id: String) -> Array[int]:
	return unit_ids.filter(func(unit_id: int) -> bool:
		var troop := _units_root.get_node_or_null("Troop_%d" % unit_id)
		return troop != null and troop.item_id == item_id
	)
