extends "res://scripts/test_unit.gd"

## Fights at range with arrows. `attack_range` is the bow's reach; it and the
## values below are tuned in troop_ranger.tscn.

## Launch speed and gravity set the arc: reach on level ground is speed^2 / gravity.
@export_range(1.0, 2000.0) var arrow_speed: float = 268.0
@export_range(1.0, 2000.0) var arrow_gravity: float = 300.0
## Bow height above the feet.
@export var muzzle_height: float = 20.0
## On Move a Ranger only stops for enemies this close, like other troops, so a
## distant enemy cannot pin it in place.
@export var move_engage_range: float = 12.0
## Seconds between searches for a new target.
@export var target_scan_interval: float = 0.2

## How steeply the last arrow left, in degrees. Up is negative. Only for drawing it.
@export var aim_degrees: float = 0.0

var _scan_remaining: float = 0.0
var _tracked_target_id: int = 0
var _tracked_position: Vector2 = Vector2.ZERO
var _tracked_velocity: Vector2 = Vector2.ZERO
var _tracked_ticks: int = 0

func _ready() -> void:
	super._ready()
	set_body_polygon(PackedVector2Array([Vector2(-8, -16), Vector2(8, -16), Vector2(8, 16), Vector2(-8, 16)]))
	body.color = Color(0.2, 0.4, 0.9, 1)

func _update_color() -> void:
	pass

func _configure_synchronizer() -> void:
	super._configure_synchronizer()
	if synchronizer == null or synchronizer.replication_config == null:
		return
	var config: SceneReplicationConfig = synchronizer.replication_config
	if not config.has_property(NodePath(":aim_degrees")):
		_add_replicated_property(config, NodePath(":aim_degrees"), true, SceneReplicationConfig.REPLICATION_MODE_ON_CHANGE)
	synchronizer.replication_config = config

func get_aim_degrees(velocity: Vector2) -> float:
	return rad_to_deg(atan2(velocity.y, absf(velocity.x)))

func _get_arrows() -> ArrowVolley:
	var scene := get_tree().current_scene
	return scene.get_node_or_null("Arrows") as ArrowVolley if scene != null else null

func _on_tactical_order_replaced() -> void:
	_scan_remaining = 0.0
	_target = null

func _on_knocked_down() -> void:
	_scan_remaining = 0.0

func _engage_range() -> float:
	return attack_range if current_order != TacticalOrder.MOVE else move_engage_range

## Line of sight and arc checks are costly, so a Ranger holds a living target
## in range between searches instead of repeating them every tick.
func _acquire_target(delta: float) -> Node2D:
	_scan_remaining -= delta
	var target: Node2D = null
	if is_instance_valid(_target) and _target.is_alive() and current_order != TacticalOrder.RETREAT:
		if _scan_remaining > 0.0 and (_target is Structure or position.distance_to(_target.position) <= _engage_range()):
			target = _target
		else:
			_scan_remaining = 0.0
	elif _target != null:
		_scan_remaining = 0.0
	if target == null and _scan_remaining <= 0.0:
		# Vary the interval per unit so a group doesn't search on the same tick.
		_scan_remaining = target_scan_interval * (0.75 + float(posmod(unit_id, 8)) / 16.0)
		target = _get_enemy_target()
	_track(target, delta)
	return target

func _track(target: Node2D, delta: float) -> void:
	if target == null:
		_tracked_target_id = 0
		return
	if target.get_instance_id() != _tracked_target_id:
		_tracked_target_id = target.get_instance_id()
		_tracked_velocity = Vector2.ZERO
		_tracked_ticks = 0
	elif delta > 0.0 and not target is Structure:
		_tracked_velocity = ((target.position - _tracked_position) / delta).limit_length(target.speed * sqrt(2.0))
		_tracked_ticks += 1
	_tracked_position = target.position

## Nearest enemy troop its player can see and it can hit, then the enemy Hall on Advance.
func _get_enemy_target() -> Node2D:
	var scene := get_tree().current_scene
	if _get_arrows() == null or _territory_manager == null:
		return super._get_enemy_target()
	if current_order == TacticalOrder.RETREAT or not _has_firm_footing():
		return null
	var checked: Dictionary = {}
	for enemy: Node2D in scene.enemies.find_all_in_range(team, position, _engage_range()):
		# Stacked enemies of one size share a result. This bounds the work by
		# nearby tiles rather than by army size.
		var spot := _territory_manager.world_to_tile(enemy.position)
		var key := Vector3i(spot.x, spot.y, int(enemy.unit_height))
		if checked.has(key):
			continue
		checked[key] = true
		if _find_shot(enemy) != Vector2.ZERO:
			return enemy
	if current_order == TacticalOrder.ADVANCE:
		var hall: Structure = scene.get_opposing_hall(team)
		if hall != null and hall.is_alive() and _is_hall_in_range(hall) and _find_shot(hall) != Vector2.ZERO:
			return hall
	return null

## Troops may shoot mid-step, but not while falling.
func _has_firm_footing() -> bool:
	return _troop_movement_target_tile != TROOP_INVALID_TILE \
		or _get_troop_exact_stand_tile_from_position() != TROOP_INVALID_TILE

func _is_hall_in_range(hall: Structure) -> bool:
	var chest := position - Vector2(0.0, _territory_manager.tile_size * 0.5)
	return chest.distance_to(chest.clamp(hall.attack_rect.position, hall.attack_rect.end)) <= attack_range

func _muzzle() -> Vector2:
	return position - Vector2(0.0, muzzle_height)

## Center of mass first, then the head for enemies partly behind a ledge.
func _aim_points(target: Node2D) -> PackedVector2Array:
	if target is Structure:
		var rect: Rect2 = target.attack_rect.grow(-4.0)
		var x := clampf(position.x, rect.position.x, rect.end.x)
		return PackedVector2Array([Vector2(x, rect.get_center().y), Vector2(x, rect.position.y)])
	var hit_rect: Rect2 = target.get_hit_rect()
	return PackedVector2Array([
		hit_rect.get_center(), Vector2(hit_rect.get_center().x, hit_rect.position.y + 3.0)
	])

## Launch velocity for an arrow that reaches `target`, leading it by
## `target_velocity`. Zero when fog hides the target from this Ranger's player,
## or terrain blocks the view or every arc.
func _find_shot(target: Node2D, target_velocity: Vector2 = Vector2.ZERO) -> Vector2:
	if not target is Structure and not get_tree().current_scene.team_vision.can_see(team, target):
		return Vector2.ZERO
	var muzzle := _muzzle()
	for aim in _aim_points(target):
		if _territory_manager.find_ground_on_segment(muzzle, aim) != INF:
			continue
		if target_velocity != Vector2.ZERO:
			var led_shot := _find_arc(muzzle, aim, target_velocity)
			if led_shot != Vector2.ZERO:
				return led_shot
		var shot := _find_arc(muzzle, aim, Vector2.ZERO)
		if shot != Vector2.ZERO:
			return shot
	return Vector2.ZERO

func _find_arc(muzzle: Vector2, aim: Vector2, target_velocity: Vector2) -> Vector2:
	for arc in range(2):
		var offset := aim - muzzle
		var times := Ballistics.flight_times(offset, arrow_speed, arrow_gravity)
		if target_velocity != Vector2.ZERO:
			# Where the target will be depends on the flight time, and the
			# reverse. A few rounds settle it to within a pixel.
			for _round in range(3):
				if times.is_empty():
					break
				offset = aim + target_velocity * times[arc] - muzzle
				times = Ballistics.flight_times(offset, arrow_speed, arrow_gravity)
		if times.is_empty():
			continue
		var velocity := Ballistics.launch_velocity(offset, arrow_gravity, times[arc])
		if Ballistics.is_arc_clear(_territory_manager, muzzle, velocity, arrow_gravity, times[arc]):
			return velocity
	return Vector2.ZERO

func _attack_target() -> void:
	var arrows := _get_arrows()
	if arrows == null or _territory_manager == null:
		super._attack_target()
		return
	if not _has_combat_authority() or _attack_cooldown > 0.0:
		return
	if _target == null or not _target.is_alive():
		return
	# One tick of tracking tells a walking target from a standing one.
	if _tracked_ticks == 0 and not _target is Structure:
		return
	var velocity := _find_shot(_target, _tracked_velocity)
	if velocity == Vector2.ZERO:
		_scan_remaining = 0.0
		return
	if arrows.fire(team, damage, _muzzle(), velocity, arrow_gravity, unit_id):
		aim_degrees = get_aim_degrees(velocity)
		_attack_cooldown = attack_interval
		attack_count += 1
