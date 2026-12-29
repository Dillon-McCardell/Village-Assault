class_name ArrowVolley
extends Node2D

## Every arrow in the match, simulated and drawn by one node. The host decides
## launches, hits and damage. Clients replay the same launch parameters and stop
## each arrow where the host says it landed.

signal arrow_launched(arrow_id: int, team: int, origin: Vector2, velocity: Vector2)
signal arrow_landed(arrow_id: int, landing: Vector2, hit_terrain: bool)

const Structure = preload("res://scripts/structures/structure.gd")

## Arrow records are reused, so this caps memory and per-tick work.
@export_range(1, 1024) var max_arrows: int = 128
@export_range(0.5, 10.0, 0.1) var max_flight_sec: float = 4.0
## How long an arrow stays stuck in the ground. Purely visual.
@export_range(0.0, 5.0, 0.1) var stuck_sec: float = 0.6
## Pixels a struck troop's sprite recoils. Visual only.
@export var knockback: float = 2.0

const HIDDEN_FOG_VISIBILITY: float = 0.3
## Arrows really start at one point in the middle of the archer. They are drawn leaving
## the bow instead, and have joined their real path after this long.
const LEAVE_BOW_SEC: float = 0.15
const INK := Color("241f31")
const SHAFT := Color("d8a566")
const HEAD := Color("eef3f7")
const LEFT_FEATHER := Color("57caff")
const RIGHT_FEATHER := Color("ff8066")

class Arrow:
	var id: int
	var team: int
	var damage: int
	var origin: Vector2
	var velocity: Vector2
	var gravity: float
	var elapsed: float
	var tip: Vector2
	var angle: float
	var stuck_remaining: float
	var is_stuck: bool
	## From where it really started to where the bow is drawn.
	var bow_shift: Vector2

var _arrows: Array[Arrow] = []
var _spare: Array[Arrow] = []
var _next_id: int = 1

@onready var _game: Node = get_parent()

func _is_host() -> bool:
	return multiplayer.multiplayer_peer == null or multiplayer.is_server()

func _has_clients() -> bool:
	return multiplayer.multiplayer_peer != null and not multiplayer.get_peers().is_empty()

func get_flying_count() -> int:
	var count := 0
	for arrow in _arrows:
		if not arrow.is_stuck:
			count += 1
	return count

func get_flying_tips() -> PackedVector2Array:
	var tips := PackedVector2Array()
	for arrow in _arrows:
		if not arrow.is_stuck:
			tips.append(arrow.tip)
	return tips

## Host-only. Returns false when no arrow was fired, so the archer keeps its shot.
## `archer_id` only decides where the arrow is drawn at first.
func fire(team: int, damage: int, origin: Vector2, velocity: Vector2, gravity: float, archer_id: int = 0) -> bool:
	if not _is_host() or not GameState.is_match_active():
		return false
	if _arrows.size() >= max_arrows and not _recycle_stuck_arrow():
		return false
	var arrow_id := _next_id
	_next_id += 1
	_add_arrow(arrow_id, team, damage, origin, velocity, gravity, 0.0, _find_bow_shift(archer_id, origin, velocity))
	if _has_clients():
		_receive_launch.rpc(arrow_id, team, origin, velocity, gravity, archer_id)
	arrow_launched.emit(arrow_id, team, origin, velocity)
	return true

func clear() -> void:
	_spare.append_array(_arrows)
	_arrows.clear()
	queue_redraw()

## Restores arrows in flight for a peer that just (re)loaded the match.
func send_state_to(peer_id: int) -> void:
	if multiplayer.multiplayer_peer == null or not multiplayer.is_server():
		return
	var states: Array = []
	for arrow in _arrows:
		if not arrow.is_stuck:
			states.append([arrow.id, arrow.team, arrow.origin, arrow.velocity, arrow.gravity, arrow.elapsed])
	_receive_state.rpc_id(peer_id, states)

func _physics_process(delta: float) -> void:
	if _arrows.is_empty():
		return
	if not GameState.is_match_active():
		clear()
		return
	var is_host := _is_host()
	# Backwards, because finished arrows swap with the last one.
	for index in range(_arrows.size() - 1, -1, -1):
		var arrow := _arrows[index]
		if arrow.is_stuck:
			arrow.stuck_remaining -= delta
			if arrow.stuck_remaining <= 0.0:
				_remove_at(index)
			continue
		var from := arrow.tip
		_advance(arrow, delta)
		if is_host:
			_resolve_host_step(index, from)
		elif arrow.elapsed > max_flight_sec:
			_remove_at(index)
	queue_redraw()

func _advance(arrow: Arrow, delta: float) -> void:
	arrow.elapsed += delta
	arrow.tip = Ballistics.position_at(arrow.origin, arrow.velocity, arrow.gravity, arrow.elapsed)
	arrow.angle = Ballistics.velocity_at(arrow.velocity, arrow.gravity, arrow.elapsed).angle()

## Sweeps the arrow's whole step, so a slow frame cannot skip over a target.
func _resolve_host_step(index: int, from: Vector2) -> void:
	var arrow := _arrows[index]
	var to := arrow.tip
	var territory: TerritoryManager = _game.territory_manager
	var ground_entry := territory.find_ground_on_segment(from, to)
	var best_entry := INF
	var victim: Node2D = _game.enemies.find_on_segment(arrow.team, from, to)
	if victim != null:
		best_entry = Ballistics.segment_rect_entry(from, to, victim.get_hit_rect())
	var hall: Structure = _game.get_opposing_hall(arrow.team)
	if hall != null and hall.is_alive():
		var hall_entry := Ballistics.segment_rect_entry(from, to, hall.attack_rect)
		if hall_entry < best_entry:
			best_entry = hall_entry
			victim = hall
	if victim != null and best_entry <= ground_entry:
		# Report the landing before the damage it causes, so clients see the
		# arrow arrive no later than the health change.
		var damage := arrow.damage
		var team := arrow.team
		var push := signf(arrow.velocity.x) * knockback
		_finish(index, from.lerp(to, best_entry), false)
		if victim is Structure:
			victim.take_damage_from(team, damage)
		else:
			victim.take_damage(damage, push)
	elif ground_entry != INF:
		_finish(index, from.lerp(to, ground_entry), true)
	elif arrow.elapsed > max_flight_sec or _has_left_world(to, territory.get_world_pixel_rect()):
		_finish(index, to, false)

## The sky above the map is open, so only the sides and bottom end a flight.
func _has_left_world(point: Vector2, world: Rect2) -> bool:
	return point.x < world.position.x or point.x > world.end.x or point.y > world.end.y

func _finish(index: int, landing: Vector2, hit_terrain: bool) -> void:
	var arrow_id := _arrows[index].id
	if _has_clients():
		_receive_landing.rpc(arrow_id, landing, hit_terrain)
	_land(index, landing, hit_terrain)

func _land(index: int, landing: Vector2, hit_terrain: bool) -> void:
	var arrow := _arrows[index]
	var arrow_id := arrow.id
	if hit_terrain and stuck_sec > 0.0:
		arrow.tip = landing
		arrow.is_stuck = true
		arrow.stuck_remaining = stuck_sec
	else:
		_remove_at(index)
	queue_redraw()
	arrow_landed.emit(arrow_id, landing, hit_terrain)

func _add_arrow(
	arrow_id: int, team: int, damage: int, origin: Vector2, velocity: Vector2, gravity: float, elapsed: float,
	bow_shift: Vector2 = Vector2.ZERO
) -> void:
	var arrow: Arrow = _spare.pop_back() if not _spare.is_empty() else Arrow.new()
	arrow.id = arrow_id
	arrow.team = team
	arrow.damage = damage
	arrow.origin = origin
	arrow.velocity = velocity
	arrow.gravity = gravity
	arrow.elapsed = elapsed
	arrow.is_stuck = false
	arrow.stuck_remaining = 0.0
	arrow.bow_shift = bow_shift
	_advance(arrow, 0.0)
	_arrows.append(arrow)
	queue_redraw()

func _find_bow_shift(archer_id: int, origin: Vector2, velocity: Vector2) -> Vector2:
	var archer: Node2D = _game.get_unit_by_id(archer_id) if archer_id > 0 else null
	var sprite := archer.get_node_or_null("Sprite") as RangerSprite if archer != null else null
	return sprite.get_arrow_point(velocity) - origin if sprite != null else Vector2.ZERO

## Where the arrow is drawn, on its way from the bow to its real path.
func get_drawn_tip(arrow: Arrow) -> Vector2:
	return arrow.tip + arrow.bow_shift * maxf(0.0, 1.0 - arrow.elapsed / LEAVE_BOW_SEC)

func _remove_at(index: int) -> void:
	_spare.append(_arrows[index])
	_arrows[index] = _arrows[_arrows.size() - 1]
	_arrows.pop_back()

func _recycle_stuck_arrow() -> bool:
	for index in range(_arrows.size()):
		if _arrows[index].is_stuck:
			_remove_at(index)
			return true
	return false

@rpc("authority", "reliable")
func _receive_launch(
	arrow_id: int, team: int, origin: Vector2, velocity: Vector2, gravity: float, archer_id: int
) -> void:
	# Stuck arrows expire on local time, so the client may briefly hold extras.
	if _arrows.size() >= max_arrows:
		_recycle_stuck_arrow()
	_add_arrow(arrow_id, team, 0, origin, velocity, gravity, 0.0, _find_bow_shift(archer_id, origin, velocity))
	arrow_launched.emit(arrow_id, team, origin, velocity)

@rpc("authority", "reliable")
func _receive_landing(arrow_id: int, landing: Vector2, hit_terrain: bool) -> void:
	for index in range(_arrows.size()):
		if _arrows[index].id == arrow_id:
			_land(index, landing, hit_terrain)
			return

@rpc("authority", "reliable")
func _receive_state(states: Array) -> void:
	clear()
	for state in states:
		_add_arrow(state[0], state[1], 0, state[2], state[3], state[4], state[5])

func _draw() -> void:
	var territory: TerritoryManager = _game.territory_manager
	var local_team := GameState.local_team
	for arrow in _arrows:
		# Enemy arrows obey the same fog as the troops that fire them.
		if local_team != GameState.Team.NONE and arrow.team != local_team \
				and territory.fog.get_current_fog_visibility_at_world_position(arrow.tip, local_team) < HIDDEN_FOG_VISIBILITY:
			continue
		draw_set_transform(get_drawn_tip(arrow), arrow.angle)
		# The tip sits at the origin and the shaft trails behind it.
		draw_rect(Rect2(-13, -1.5, 12, 3), INK)
		draw_rect(Rect2(-4, -2.5, 3, 5), INK)
		draw_rect(Rect2(-12, -0.5, 9, 1), SHAFT)
		draw_rect(Rect2(-3, -1.5, 2, 3), HEAD)
		draw_rect(Rect2(-1, -0.5, 1, 1), HEAD)
		var feather := LEFT_FEATHER if arrow.team == GameState.Team.LEFT else RIGHT_FEATHER
		draw_rect(Rect2(-14, -2.5, 4, 2), feather)
		draw_rect(Rect2(-14, 0.5, 4, 2), feather)
	draw_set_transform(Vector2.ZERO)
