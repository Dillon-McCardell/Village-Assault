extends Node2D

const Structure = preload("res://scripts/structures/structure.gd")
const TROOP_INVALID_TILE := Vector2i(-1, -1)
const TROOP_FALL_ACCELERATION: float = 900.0
const TROOP_MAX_FALL_SPEED: float = 400.0
const DEFEND_PURSUIT_RADIUS: float = 64.0
## How fast pictures shuffle into their places in a crowd, in px/s.
const CROWD_SETTLE_SPEED: float = 32.0
const CROWD_RETURN_SPEED: float = 96.0
const CROWD_DEPTH_SPEED: float = 12.0

enum TacticalOrder {
	MOVE,
	ADVANCE,
	DEFEND,
	RETREAT,
}

enum TroopStatus {
	IDLE,
	MOVING,
	ADVANCING,
	DEFENDING,
	RETREATING,
	ENGAGING_ENEMY,
	MINING,
	MOVING_TO_DIG_SITE,
	HARVESTING_ORE,
	RETURNING_ORE_TO_BASE,
}

## A heavy blow sends a troop flying onto its back. FLYING lasts until it is on the
## ground, however far it falls.
enum KnockPhase {
	NONE,
	FLYING,
	DOWN,
	RISING,
}
const KNOCKBACK_TILES: int = 2
const KNOCK_FLIGHT_SEC: float = 0.34
## From hitting the ground until it is back on its feet. The last part is getting up.
const KNOCKDOWN_SEC: float = 1.5
const GET_UP_SEC: float = 0.65
## Once up, it can't be knocked down again for this long.
const KNOCKDOWN_RECOVERY_SEC: float = 1.5
## Summoned troops can't be seen for this long, until the smoke lets go of them.
const ARRIVAL_HIDDEN_SEC: float = 0.4
const ARRIVAL_OVER_SEC: float = 2.0

@export var speed: float = 32.0
@export var stop_range: float = 12.0
## Seconds to step up or down one tile. Zero moves at the normal speed. Match
## these to the length of the troop's `climb` and `roll` animations.
@export_range(0.0, 5.0, 0.01) var climb_sec: float = 0.0
@export_range(0.0, 5.0, 0.01) var drop_sec: float = 0.0
## The same for stepping two tiles at once, which only troops two tiles tall can do.
@export_range(0.0, 5.0, 0.01) var climb_two_sec: float = 0.0
@export_range(0.0, 5.0, 0.01) var drop_two_sec: float = 0.0
@export var unit_height: float = 16.0
@export var attack_range: float = 12.0
@export var attack_interval: float = 1.0
## The first attack of each fight waits a random moment up to this long, so a
## group doesn't strike in unison.
@export_range(0.0, 5.0, 0.05) var first_swing_delay: float = 0.5
## Above zero, attacks are heavy blows: this long after a swing starts it hits every
## enemy in reach in front, wherever they are by then, and knocks them down.
@export_range(0.0, 5.0, 0.01) var blow_windup: float = 0.0
## The most enemies one blow can hit, nearest first. Zero is no limit.
@export_range(0, 100) var max_blow_victims: int = 0
## After it lands, the troop stands still for this long.
@export_range(0.0, 5.0, 0.01) var blow_recovery: float = 0.0
## The same after hitting someone above or below on a ladder.
@export_range(0.0, 5.0, 0.01) var ladder_blow_recovery: float = 0.0
## Heavy blows still hurt a troop that can't be knocked down.
@export var can_be_knocked_down: bool = true
## Damage to a Hall is multiplied by this, to make up for slow attacks.
@export_range(0.0, 10.0, 0.1) var hall_damage_scale: float = 1.0
@export var item_id: String = ""
@export var unit_id: int = -1
var _team: int = GameState.Team.NONE
@export var team: int = GameState.Team.NONE:
	set(value):
		_team = value
		if is_inside_tree():
			var scene := get_tree().current_scene
			if scene != null and scene.has_method("_invalidate_combat_cache"):
				scene._invalidate_combat_cache()
		_update_color()
	get:
		return _team
var _max_health: int = 1
@export var max_health: int = 1:
	set(value):
		_max_health = maxi(1, value)
		if _current_health > _max_health:
			_current_health = _max_health
		_refresh_health_bar()
	get:
		return _max_health
var _current_health: int = 1
@export var current_health: int = 1:
	set(value):
		_current_health = clampi(value, 0, max_health)
		_refresh_health_bar()
	get:
		return _current_health
@export var damage: int = 0
## How far, in pixels, a hit makes the victim's sprite recoil. Visual only.
@export var knockback: float = 2.0
@export var defense: int = 0
@export var tile_damage: int = 0
@export var current_order: int = TacticalOrder.DEFEND
@export var command_target_tile: Vector2i = TROOP_INVALID_TILE
@export var defense_anchor_tile: Vector2i = TROOP_INVALID_TILE
@export var order_revision: int = 0
@export var current_status: int = TroopStatus.DEFENDING
## Presentation state for TroopSprite. Attacks made so far, and the side the troop
## faces: -1 left, 1 right, or 0 until it first acts (then its team's front).
@export var attack_count: int = 0
@export var facing: int = 0
## Hits taken so far, and the last one's recoil: pixels, positive to the right.
@export var hit_count: int = 0
@export var hit_push: float = 0.0
@export var knock_phase: KnockPhase = KnockPhase.NONE
## Seconds since it was summoned from the shop, or INF for a troop that wasn't. It is
## only sent when the troop first appears on a peer and counts up on its own there, so
## a player who reconnects doesn't see old arrivals again.
@export var arrival_age: float = INF

## Slim enough that bars in a crowd don't merge. The border adds 1 px all around.
const HEALTH_BAR_WIDTH: float = 12.0
const HEALTH_BAR_HEIGHT: float = 2.0
const HEALTH_BAR_OFFSET: float = 4.0
## Above every troop in a crowd, whose depth stays below this (see TroopCrowd).
const HEALTH_BAR_Z_INDEX: int = 15
const HEALTH_BAR_BORDER_COLOR := Color(0.06, 0.06, 0.06, 0.95)
const HEALTH_BAR_BACKGROUND_COLOR := Color(0.18, 0.18, 0.18, 0.9)
const HEALTH_BAR_FILL_HIGH := Color(0.2, 0.82, 0.34, 1.0)
const HEALTH_BAR_FILL_LOW := Color(0.92, 0.18, 0.18, 1.0)

@onready var body: Polygon2D = $Body
var synchronizer: MultiplayerSynchronizer = null

var _target: Node2D
var _attack_cooldown: float = 0.0
## Seconds since it last had a target.
var _since_fight: float = INF
## Seconds since a heavy blow started, or -1. `_blow_side` is 1 or -1 when it is aimed at
## someone below or above, as on a ladder, rather than ahead.
var _blow_time: float = -1.0
var _blow_side: int = 0
var _territory_manager: TerritoryManager
var _world_rect: Rect2
@onready var _health_bar_root: Node2D = $HealthBar
@onready var _health_bar_border: ColorRect = $HealthBar/Border
@onready var _health_bar_background: ColorRect = $HealthBar/Background
@onready var _health_bar_fill: ColorRect = $HealthBar/Fill
var _visual_max_health: int = -1
var _visual_current_health: int = -1
var _body_width: float = 16.0
## How much further away a troop can be hit because it is wide. Ranges are measured
## from its middle.
var body_reach: float = 0.0
var _visual_offset: Vector2 = Vector2.ZERO
## Height of the health bar relative to the feet.
var _health_bar_y: float = -20.0
## Share of its speed a troop walks at. The host's TroopCrowd lowers it while the
## troop is bunched up behind another.
var march_pace: float = 1.0
## Where the troop is drawn in a crowd, relative to its real position, and where
## it is headed. Pictures only.
var crowd_offset: Vector2 = Vector2.ZERO
var _crowd_goal: Vector2 = Vector2.ZERO
@onready var _sprite: Node2D = get_node_or_null("Sprite")
var _troop_occupancy_width_tiles: int = 1
var _troop_occupancy_height_tiles: int = 1
var _troop_fall_velocity: float = 0.0
## A summoned troop stands wherever it arrived, even between two blocks, until it
## has a reason to move. INF once it has.
var _arrival_spot: Vector2 = Vector2.INF
var _arrival_seen: bool = false
var _knock_remaining: float = 0.0
var _knock_recovery: float = 0.0
var _knock_from: Vector2 = Vector2.ZERO
var _knock_to: Vector2 = Vector2.ZERO
var _troop_movement_target_tile: Vector2i = TROOP_INVALID_TILE
var _troop_path_tiles: Array[Vector2i] = []
var _troop_path_index: int = 0
var _troop_path_goal_tile: Vector2i = TROOP_INVALID_TILE
var _selected := false
var _selection_active := false

func _enter_tree() -> void:
	_configure_synchronizer()

func prepare_for_network_spawn() -> void:
	_configure_synchronizer()

func _ready() -> void:
	_ensure_health_bar()
	if _health_bar_root != null:
		_health_bar_root.z_index = HEALTH_BAR_Z_INDEX
	if multiplayer.multiplayer_peer != null:
		set_multiplayer_authority(1, true)
	add_to_group("troops")
	set_notify_local_transform(true)
	var current_scene := get_tree().get_current_scene()
	if current_scene != null:
		_territory_manager = current_scene.get_node_or_null("TerritoryManager") as TerritoryManager
	if _territory_manager:
		_world_rect = _territory_manager.get_world_pixel_rect()
	_snap_to_ground()
	_initialize_defense_anchor_if_needed()
	_update_color()
	_refresh_health_bar()

func _process(delta: float) -> void:
	_refresh_health_bar_if_needed()
	_settle_into_crowd(delta)
	_advance_arrival(delta)

## Host-only, before the troop enters the scene. Its position is where it stays.
## `size_tiles` is needed that early to tell whether it can stand there.
func arrive(size_tiles: Vector2i) -> void:
	arrival_age = 0.0
	_troop_occupancy_width_tiles = size_tiles.x
	_troop_occupancy_height_tiles = size_tiles.y
	_arrival_spot = position

func _is_holding_arrival_spot() -> bool:
	return position.is_equal_approx(_arrival_spot)

func _advance_arrival(delta: float) -> void:
	if arrival_age == INF:
		return
	if not _arrival_seen:
		_arrival_seen = true
		var scene := get_tree().current_scene
		var smoke := scene.get_node_or_null("Smoke") as SummonSmoke if scene != null else null
		if smoke != null and arrival_age < SummonSmoke.LENGTH_SEC:
			smoke.play(self)
	arrival_age += delta
	_show_picture(not is_hidden_by_smoke())
	if arrival_age > ARRIVAL_OVER_SEC:
		arrival_age = INF

func is_hidden_by_smoke() -> bool:
	return arrival_age < ARRIVAL_HIDDEN_SEC and is_entrance_undisturbed()

## An order or a fight cuts the entrance short.
func is_entrance_undisturbed() -> bool:
	return attack_count == 0 and hit_count == 0 and knock_phase == KnockPhase.NONE \
		and current_status in [TroopStatus.IDLE, TroopStatus.DEFENDING]

func _show_picture(shown: bool) -> void:
	if _sprite != null:
		_sprite.visible = shown
	else:
		_get_body().visible = shown

## True while the troop's picture may be moved: standing or walking on level
## ground. Steps and ladders are drawn for the middle of a block.
func can_stand_aside() -> bool:
	if _territory_manager == null:
		return false
	var tile_size := float(_territory_manager.tile_size)
	if absf(position.y - roundf(position.y / tile_size) * tile_size) > 0.01:
		return false
	if _sprite != null and _sprite.needs_exact_spot():
		return false
	return _territory_manager.has_ground_at_tile(_territory_manager.world_to_tile(position + Vector2(0.0, 1.0)))

func is_marching() -> bool:
	return current_status in [TroopStatus.MOVING, TroopStatus.ADVANCING, TroopStatus.RETREATING] \
		or (current_status == TroopStatus.DEFENDING and facing != 0)

func set_crowd_goal(offset_x: float, offset_y: float, depth: int) -> void:
	_crowd_goal = Vector2(offset_x, offset_y)
	z_index = depth
	if _health_bar_root != null:
		# Climbers follow each other closely, and their bars would hide them.
		_health_bar_root.z_index = 0 if _sprite != null and _sprite.needs_exact_spot() else HEALTH_BAR_Z_INDEX

func _settle_into_crowd(delta: float) -> void:
	if crowd_offset == _crowd_goal:
		return
	# Off level ground the picture has to line up again quickly.
	var pace := CROWD_SETTLE_SPEED if _crowd_goal != Vector2.ZERO else CROWD_RETURN_SPEED
	crowd_offset.x = move_toward(crowd_offset.x, _crowd_goal.x, pace * delta)
	crowd_offset.y = move_toward(crowd_offset.y, _crowd_goal.y, CROWD_DEPTH_SPEED * delta)
	_on_crowd_offset_changed()

func _on_crowd_offset_changed() -> void:
	var current_body := _get_body()
	if current_body != null:
		current_body.offset = get_drawn_crowd_offset()
	_place_health_bar()
	if _selected:
		queue_redraw()

func get_drawn_crowd_offset() -> Vector2:
	return Vector2(crowd_offset.x, roundf(crowd_offset.y))

## Keep the game's combat spatial index current. Fires for every position
## change, including direct teleports, but only reports bucket crossings.
var _combat_bucket: int = 0x7fffffff

func _notification(what: int) -> void:
	if what != NOTIFICATION_LOCAL_TRANSFORM_CHANGED or not is_inside_tree():
		return
	var scene := get_tree().current_scene
	if scene == null or not scene.has_method("on_troop_combat_bucket_changed"):
		return
	var bucket := floori(position.x / float(scene.COMBAT_BUCKET_WIDTH))
	if bucket == _combat_bucket:
		return
	_combat_bucket = bucket
	scene.on_troop_combat_bucket_changed(self, bucket)

func _physics_process(delta: float) -> void:
	if not _has_simulation_authority():
		return
	# Troops hold position before play starts and freeze once a result is in.
	if not GameState.is_match_active():
		return
	if not is_alive():
		return
	_attack_cooldown = maxf(_attack_cooldown - delta, 0.0)
	_since_fight += delta
	if _process_knockdown(delta) or _process_heavy_blow(delta):
		return
	_target = _acquire_target(delta)
	if _target != null:
		_arrival_spot = Vector2.INF
		# Losing sight of an enemy for a moment doesn't make it a new fight.
		if _since_fight > attack_interval:
			_attack_cooldown = maxf(_attack_cooldown, randf() * first_swing_delay)
		_since_fight = 0.0
		current_status = TroopStatus.ENGAGING_ENEMY
		_face_toward(_target.position.x - position.x)
		_attack_target()
		return
	var start_x := position.x
	_process_current_order(delta)
	if is_equal_approx(position.x, start_x) and current_order == TacticalOrder.DEFEND:
		facing = 0
	else:
		_face_toward(position.x - start_x)
	_check_despawn()

func set_team(value: int) -> void:
	team = value

func set_item_id(value: String) -> void:
	item_id = value

func set_unit_id(value: int) -> void:
	unit_id = value

func initialize_from_spawn_payload(spawn_payload: Dictionary) -> void:
	initialize_runtime_state(
		max(1, int(spawn_payload.get("health", 1))),
		max(0, int(spawn_payload.get("damage", 0))),
		max(0, int(spawn_payload.get("defense", 0))),
		max(0, int(spawn_payload.get("tile_damage", 0)))
	)
	var vision_component := get_node_or_null("VisionComponent") as VisionComponent
	if vision_component != null:
		vision_component.configure_from_spawn_payload(spawn_payload)

func get_vision_source() -> Dictionary:
	var vision_component := get_node_or_null("VisionComponent") as VisionComponent
	if vision_component == null:
		return {}
	return vision_component.get_vision_source()

func initialize_runtime_state(health: int, damage_value: int, defense_value: int, tile_damage_value: int = 0) -> void:
	max_health = max(1, health)
	current_health = max_health
	damage = max(0, damage_value)
	defense = max(0, defense_value)
	tile_damage = max(0, tile_damage_value)

func sync_current_health(value: int) -> void:
	current_health = value

func _acquire_target(_delta: float) -> Node2D:
	return _get_enemy_target()

func _get_enemy_target() -> Node2D:
	if current_order == TacticalOrder.RETREAT:
		return null
	var scene := get_tree().current_scene
	if scene != null and scene.has_method("find_enemy_in_range"):
		var pursuit_anchor := Vector2.ZERO
		var pursuit_radius := -1.0
		if current_order == TacticalOrder.DEFEND and _territory_manager != null \
				and defense_anchor_tile != TROOP_INVALID_TILE:
			pursuit_anchor = _territory_manager.troop_stand_tile_to_world_position(
				defense_anchor_tile, _troop_occupancy_width_tiles
			)
			pursuit_radius = DEFEND_PURSUIT_RADIUS
		var enemy: Node2D = scene.find_enemy_in_range(team, position, attack_range, pursuit_anchor, pursuit_radius)
		if enemy != null:
			return enemy
	else:
		for node in get_tree().get_nodes_in_group("troops"):
			if not is_instance_valid(node) or node == self or not node is Node2D:
				continue
			if not node.has_method("is_alive") or not node.is_alive():
				continue
			if not node.has_method("get_team") or node.get_team() == team:
				continue
			if current_order == TacticalOrder.DEFEND and not _is_within_defense_pursuit_radius(node.position):
				continue
			if position.distance_to(node.position) <= attack_range + node.body_reach:
				return node as Node2D
	if current_order == TacticalOrder.ADVANCE and item_id != "troop_miner" \
			and _territory_manager != null and scene != null and scene.has_method("get_opposing_hall"):
		var hall: Structure = scene.get_opposing_hall(team)
		if hall != null and hall.is_alive() and _territory_manager.can_attack_structure(
			position, _troop_occupancy_width_tiles, _troop_occupancy_height_tiles,
			hall.attack_rect, attack_range
		):
			return hall
	return null

func _is_within_defense_pursuit_radius(world_pos: Vector2) -> bool:
	if _territory_manager == null or defense_anchor_tile == TROOP_INVALID_TILE:
		return true
	var anchor_world := _territory_manager.troop_stand_tile_to_world_position(
		defense_anchor_tile,
		_troop_occupancy_width_tiles
	)
	return anchor_world.distance_to(world_pos) <= DEFEND_PURSUIT_RADIUS

func _attack_target() -> void:
	if not _has_combat_authority():
		return
	if _target == null or not _target.is_alive():
		return
	if _attack_cooldown > 0.0:
		return
	if blow_windup > 0.0:
		_start_heavy_blow()
		return
	if _target is Structure:
		_target.take_damage_from(team, damage)
	elif _target.has_method("take_damage"):
		_target.take_damage(damage, float(get_facing()) * knockback)
	else:
		return
	_attack_cooldown = attack_interval
	attack_count += 1

## Counts as an attack right away, so both players see the windup.
func _start_heavy_blow() -> void:
	var toward := Vector2.ZERO if _target is Structure else _target.position - position
	_blow_side = int(signf(toward.y)) if absf(toward.y) > absf(toward.x) else 0
	_blow_time = 0.0
	_attack_cooldown = attack_interval
	attack_count += 1

## Runs instead of everything else from the start of a swing until he has recovered.
func _process_heavy_blow(delta: float) -> bool:
	if _blow_time < 0.0:
		return false
	var landed := _blow_time >= blow_windup
	_blow_time += delta
	_since_fight = 0.0
	if not landed and _blow_time >= blow_windup:
		_land_heavy_blow()
	if _blow_time >= blow_windup + (blow_recovery if _blow_side == 0 else ladder_blow_recovery):
		_blow_time = -1.0
	return true

func _land_heavy_blow() -> void:
	var victims := 0
	for enemy in _get_enemies_in_reach():
		if not _is_in_way_of_blow(enemy):
			continue
		victims += 1
		enemy.take_heavy_blow(damage, _get_blow_direction(enemy))
		if victims == max_blow_victims:
			break
	if victims > 0:
		return
	var target := _get_enemy_target()
	if target is Structure:
		target.take_damage_from(team, roundi(damage * hall_damage_scale))

func _get_blow_direction(enemy: Node2D) -> float:
	var away := float(get_facing())
	if _blow_side != 0 and enemy.position.x != position.x:
		away = signf(enemy.position.x - position.x)
	return away

func _get_enemies_in_reach() -> Array[Node2D]:
	var scene := get_tree().current_scene
	if scene != null and scene.has_method("get_enemies_in_range"):
		return scene.get_enemies_in_range(team, position, attack_range)
	var target := _get_enemy_target()
	var enemies: Array[Node2D] = []
	if target != null and not target is Structure:
		enemies.append(target)
	return enemies

func _is_in_way_of_blow(enemy: Node2D) -> bool:
	var toward := enemy.position - position
	if _blow_side != 0:
		if toward.y * _blow_side <= 0.0:
			return false
	elif toward.x * get_facing() < 0.0:
		return false
	if _territory_manager == null:
		return true
	# From his middle or the side of him nearest the enemy. The corner of a ledge he
	# stands on, or climbs beside, only blocks one of them.
	var side := _body_width * 0.5 - 1.0
	for from_x: float in [0.0, clampf(toward.x, -side, side)]:
		var from := position + Vector2(from_x, -unit_height * 0.5)
		if _territory_manager.find_ground_on_segment(from, enemy.get_hit_rect().get_center()) == INF:
			return true
	return false

func _check_despawn() -> void:
	if _territory_manager == null:
		return
	if position.x < _world_rect.position.x - 1.0:
		queue_free()
		return
	if position.x > _world_rect.position.x + _world_rect.size.x + 1.0:
		queue_free()

func _update_color() -> void:
	var current_body := _get_body()
	if current_body == null:
		return
	match team:
		GameState.Team.LEFT:
			current_body.color = Color(0.25, 0.45, 0.85, 1)
		GameState.Team.RIGHT:
			current_body.color = Color(0.85, 0.35, 0.35, 1)
		_:
			current_body.color = Color(0.9, 0.75, 0.25, 1)

func get_facing() -> int:
	if facing != 0:
		return facing
	return -1 if team == GameState.Team.RIGHT else 1

func _face_toward(offset_x: float) -> void:
	if absf(offset_x) > 0.01:
		facing = -1 if offset_x < 0.0 else 1

## World-space box that projectiles collide with. Position is at the feet.
func get_hit_rect() -> Rect2:
	return Rect2(position.x - _body_width * 0.5, position.y - unit_height, _body_width, unit_height)

func get_team() -> int:
	return team

func get_unit_id() -> int:
	return unit_id

func issue_tactical_order(order: int, target_tile: Vector2i = TROOP_INVALID_TILE) -> void:
	current_order = order
	command_target_tile = target_tile
	order_revision += 1
	_arrival_spot = Vector2.INF
	if order == TacticalOrder.RETREAT and _blow_time < blow_windup:
		_blow_time = -1.0
	_troop_movement_target_tile = TROOP_INVALID_TILE
	_clear_troop_path()
	_on_tactical_order_replaced()
	match current_order:
		TacticalOrder.MOVE:
			current_status = TroopStatus.MOVING
		TacticalOrder.ADVANCE:
			current_status = TroopStatus.ADVANCING
		TacticalOrder.RETREAT:
			current_status = TroopStatus.RETREATING
		_:
			_set_defense_anchor_from_current_position()
			current_status = TroopStatus.DEFENDING

func get_command_state() -> Dictionary:
	return {
		"current_order": current_order,
		"target_tile": command_target_tile,
		"defense_anchor": defense_anchor_tile,
		"order_revision": order_revision,
		"current_status": current_status,
	}

func get_role_actions() -> Array[Dictionary]:
	return []

func _selection_body_rect() -> Rect2:
	var current_body := _get_body()
	if current_body == null or current_body.polygon.is_empty():
		return Rect2(-8.0, -unit_height, 16.0, unit_height)
	var points := current_body.polygon
	var bounds := Rect2(points[0], Vector2.ZERO)
	for point in points:
		bounds = bounds.expand(point)
	# Troops are anchored at their feet. The polygon is offset upward after spawn.
	bounds.position += current_body.offset
	return current_body.transform * bounds

func get_selection_world_rect() -> Rect2:
	return global_transform * _selection_body_rect().grow(4.0)

func set_selection_visual(selected: bool, active: bool = true) -> void:
	if _selected == selected and _selection_active == active:
		return
	_selected = selected
	_selection_active = active
	queue_redraw()

func _selection_marker_tip() -> Vector2:
	var bounds := _selection_body_rect()
	bounds.position += _visual_offset
	var top := bounds.position.y
	if _health_bar_root != null and _health_bar_root.visible:
		top = minf(top, _health_bar_root.position.y + _health_bar_border.position.y)
	return Vector2(bounds.get_center().x, top - 2.0)

func _draw() -> void:
	if not _selected:
		return
	# Stepped edges keep the pointer crisp against sky, soil and black fog.
	var tip := _selection_marker_tip()
	var ink := Color("142333")
	var fill := Color("ffcb48") if _selection_active else Color("96a4b4")
	var highlight := Color("fff5bc") if _selection_active else Color("c0c9d3")
	for row in range(8):
		var half_width := mini(6, row + 2)
		var start := tip - Vector2(half_width, row + 1)
		var strip := Rect2(start, Vector2(half_width * 2, 1))
		draw_rect(strip, ink)
		if row > 0 and row < 7:
			var inset := 1 if row >= 5 else 2
			strip = strip.grow_individual(-inset, 0, -inset, 0)
			draw_rect(strip, highlight if row == 6 else fill)

func _on_tactical_order_replaced() -> void:
	pass

func is_alive() -> bool:
	return current_health > 0

## `push` only feeds the hurt animation. Being hit never delays a troop's own
## attacks, so whoever strikes first can't lock the other down.
func take_damage(amount: int, push: float = 0.0) -> void:
	if not _has_combat_authority():
		return
	if not is_alive():
		return
	var applied_damage: int = maxi(1, amount - defense)
	current_health = maxi(0, current_health - applied_damage)
	hit_push = push
	hit_count += 1
	if current_health == 0:
		_die()

## A blow heavy enough to knock the troop off its feet, away from the attacker:
## `direction` is positive to the right. Several troops can be hit at once. Host-only.
## Someone on a ladder is hurt but keeps hold of it, or the blow would throw him past
## whoever is blocking his way down.
func take_heavy_blow(amount: int, direction: float) -> void:
	if not _has_combat_authority() or not is_alive():
		return
	take_damage(amount, signf(direction) * knockback)
	if not is_alive() or not can_be_knocked_down or knock_phase != KnockPhase.NONE or _knock_recovery > 0.0 \
			or is_zero_approx(direction) or _territory_manager == null or _is_on_ladder():
		return
	var side := 1 if direction > 0.0 else -1
	facing = -side
	_arrival_spot = Vector2.INF
	_target = null
	_blow_time = -1.0
	_troop_movement_target_tile = TROOP_INVALID_TILE
	_troop_fall_velocity = 0.0
	_clear_troop_path()
	_on_knocked_down()
	current_status = TroopStatus.IDLE
	knock_phase = KnockPhase.FLYING
	_knock_remaining = KNOCK_FLIGHT_SEC
	_knock_from = position
	_knock_to = _find_knockback_spot(side)

## Holding on to a ladder or standing on top of one, rather than on the ground.
func _is_on_ladder() -> bool:
	var tile_size := _territory_manager.tile_size
	var feet := _territory_manager.world_to_tile(position - Vector2((_troop_occupancy_width_tiles - 1) * tile_size * 0.5, 0.01))
	var below := floori((position.y + 0.01) / tile_size)
	var found := false
	for column in range(feet.x, feet.x + _troop_occupancy_width_tiles):
		if below > feet.y and _territory_manager.has_ground_at_tile(Vector2i(column, below)):
			return false
		found = found or _territory_manager.has_ladder(Vector2i(column, feet.y)) \
			or _territory_manager.has_ladder(Vector2i(column, feet.y + 1))
	return found

## Drops whatever else a kind of troop was busy with. It plans again once it is up.
func _on_knocked_down() -> void:
	pass

## Up to two blocks away at the height it was hit, stopping at the first wall or the
## edge of the map.
func _find_knockback_spot(side: int) -> Vector2:
	var tile_size := float(_territory_manager.tile_size)
	var left := position.x / tile_size - _troop_occupancy_width_tiles * 0.5
	var row := ceili((position.y - 0.01) / tile_size) - 1
	var column := roundi(left)
	var goal := roundi(left + side * KNOCKBACK_TILES)
	if not is_equal_approx(position.y, (row + 1) * tile_size):
		# Halfway through a step it is in the corner between two blocks. It lands on
		# whichever of the two is behind it.
		column = floori(left + 0.01) if side < 0 else ceili(left - 0.01)
		if not _is_body_clear(Vector2i(column, row)):
			row -= 1
	if not _is_body_clear(Vector2i(column, row)):
		return position
	while column != goal and _is_body_clear(Vector2i(column + side, row)):
		column += side
	return _territory_manager.troop_stand_tile_to_world_position(Vector2i(column, row), _troop_occupancy_width_tiles)

func _is_body_clear(tile: Vector2i) -> bool:
	return _territory_manager.is_troop_body_clear(tile, _troop_occupancy_width_tiles, _troop_occupancy_height_tiles)

## Runs instead of everything else the troop does until it is back on its feet, and
## returns whether it did. Its order stays as it was.
func _process_knockdown(delta: float) -> bool:
	if knock_phase == KnockPhase.NONE:
		_knock_recovery = maxf(0.0, _knock_recovery - delta)
		return false
	_knock_remaining -= delta
	if knock_phase == KnockPhase.FLYING:
		var flown := clampf(1.0 - _knock_remaining / KNOCK_FLIGHT_SEC, 0.0, 1.0)
		if position != _knock_to and _troop_fall_velocity == 0.0:
			position.x = lerpf(_knock_from.x, _knock_to.x, 1.0 - pow(1.0 - flown, 1.5))
			position.y = lerpf(_knock_from.y, _knock_to.y, minf(1.0, flown * 3.0))
			if flown < 1.0:
				return true
			position = _knock_to
		if _knock_remaining <= 0.0 and not _fall_to_ground(delta):
			knock_phase = KnockPhase.DOWN
			_knock_remaining = KNOCKDOWN_SEC
		return true
	if _fall_to_ground(delta):
		# The ground was dug away under it.
		knock_phase = KnockPhase.FLYING
		_knock_to = position
		_knock_remaining = 0.0
	elif _knock_remaining <= 0.0:
		knock_phase = KnockPhase.NONE
		_knock_recovery = KNOCKDOWN_RECOVERY_SEC
	elif _knock_remaining <= GET_UP_SEC:
		knock_phase = KnockPhase.RISING
	return true

## Falls straight down past any ladder, onto solid ground. False once it is there.
func _fall_to_ground(delta: float) -> bool:
	var tile_size := float(_territory_manager.tile_size)
	var row := floori((position.y + 0.01) / tile_size)
	if absf(position.y - row * tile_size) <= 0.01 and _is_ground_below(row):
		_troop_fall_velocity = 0.0
		return false
	_troop_fall_velocity = minf(_troop_fall_velocity + TROOP_FALL_ACCELERATION * delta, TROOP_MAX_FALL_SPEED)
	var next_y := position.y + minf(_troop_fall_velocity * delta, tile_size)
	var next_floor := (row + 1) * tile_size
	if next_y >= next_floor and _is_ground_below(row + 1):
		next_y = next_floor
	position.y = next_y
	_knock_to = position
	return true

func _is_ground_below(row: int) -> bool:
	if row >= _territory_manager.grid_height:
		return true
	var left := roundi(position.x / _territory_manager.tile_size - _troop_occupancy_width_tiles * 0.5)
	for column in range(left, left + _troop_occupancy_width_tiles):
		if _territory_manager.has_ground_at_tile(Vector2i(column, row)):
			return true
	return false

func _snap_to_ground() -> void:
	if _territory_manager == null:
		return
	if _is_holding_arrival_spot() and _get_troop_exact_stand_tile_from_position() != TROOP_INVALID_TILE:
		_initialize_defense_anchor_if_needed()
		return
	var stand_tile := _territory_manager.get_troop_standable_tile_for_world_position(
		position,
		_troop_occupancy_width_tiles,
		_troop_occupancy_height_tiles
	)
	if stand_tile == TROOP_INVALID_TILE:
		stand_tile = _find_spawn_stand_tile_in_column()
	if stand_tile == TROOP_INVALID_TILE:
		return
	position = _territory_manager.troop_stand_tile_to_world_position(stand_tile, _troop_occupancy_width_tiles)
	_troop_fall_velocity = 0.0
	_troop_movement_target_tile = TROOP_INVALID_TILE
	if defense_anchor_tile == TROOP_INVALID_TILE:
		defense_anchor_tile = stand_tile

func set_body_polygon(points: PackedVector2Array) -> void:
	var current_body := _get_body()
	if current_body == null or points.is_empty():
		return
	current_body.polygon = points
	var bounds := _get_polygon_vertical_bounds(points)
	unit_height = bounds.y - bounds.x
	var tile_size_value := float(_territory_manager.tile_size if _territory_manager != null else 16)
	var polygon_width := 0.0
	for point in points:
		polygon_width = maxf(polygon_width, absf(point.x))
	_body_width = polygon_width * 2.0
	_troop_occupancy_width_tiles = maxi(1, int(ceil((polygon_width * 2.0) / tile_size_value)))
	body_reach = (_troop_occupancy_width_tiles - 1) * tile_size_value * 0.5
	_troop_occupancy_height_tiles = maxi(1, int(ceil(unit_height / float(_territory_manager.tile_size if _territory_manager != null else 16))))
	current_body.position.y = -bounds.y
	if _selected:
		queue_redraw()
	_update_health_bar_position(bounds)
	_snap_to_ground()

func _get_polygon_vertical_bounds(points: PackedVector2Array) -> Vector2:
	var min_y := points[0].y
	var max_y := points[0].y
	for point in points:
		min_y = minf(min_y, point.y)
		max_y = maxf(max_y, point.y)
	return Vector2(min_y, max_y)

func _die() -> void:
	var scene := get_tree().current_scene
	if scene != null and scene.has_node("Remains"):
		scene.get_node("Remains").leave(self)
	queue_free()

func get_health_bar_root() -> Node2D:
	return _health_bar_root

func get_health_bar_fill() -> ColorRect:
	return _health_bar_fill

func _ensure_health_bar() -> void:
	if _health_bar_root == null:
		_health_bar_root = get_node_or_null("HealthBar") as Node2D
	if _health_bar_border == null:
		_health_bar_border = get_node_or_null("HealthBar/Border") as ColorRect
	if _health_bar_background == null:
		_health_bar_background = get_node_or_null("HealthBar/Background") as ColorRect
	if _health_bar_fill == null:
		_health_bar_fill = get_node_or_null("HealthBar/Fill") as ColorRect
	if _health_bar_root == null or _health_bar_border == null or _health_bar_background == null or _health_bar_fill == null:
		return

	_health_bar_border.color = HEALTH_BAR_BORDER_COLOR
	_health_bar_border.position = Vector2(-HEALTH_BAR_WIDTH * 0.5 - 1.0, -1.0)
	_health_bar_border.size = Vector2(HEALTH_BAR_WIDTH + 2.0, HEALTH_BAR_HEIGHT + 2.0)
	_health_bar_background.color = HEALTH_BAR_BACKGROUND_COLOR
	_health_bar_background.position = Vector2(-HEALTH_BAR_WIDTH * 0.5, 0.0)
	_health_bar_background.size = Vector2(HEALTH_BAR_WIDTH, HEALTH_BAR_HEIGHT)
	_health_bar_fill.color = HEALTH_BAR_FILL_HIGH
	_health_bar_fill.position = Vector2(-HEALTH_BAR_WIDTH * 0.5, 0.0)
	_health_bar_fill.size = Vector2(HEALTH_BAR_WIDTH, HEALTH_BAR_HEIGHT)

	var current_body := _get_body()
	if current_body != null and not current_body.polygon.is_empty():
		_update_health_bar_position(_get_polygon_vertical_bounds(current_body.polygon))
	else:
		_health_bar_y = -unit_height - HEALTH_BAR_OFFSET
		_place_health_bar()

func _update_health_bar_position(bounds: Vector2) -> void:
	_health_bar_y = bounds.x - bounds.y - HEALTH_BAR_OFFSET
	_place_health_bar()

func _place_health_bar() -> void:
	if _health_bar_root != null:
		_health_bar_root.position = Vector2(0.0, _health_bar_y) + _visual_offset + get_drawn_crowd_offset()

## Keeps the health bar and selection marker over a sprite that is drawn away
## from the troop's real position, as it is while stepping between blocks.
## `bar_y` is the bar's height relative to the drawn feet, so it follows the head.
func set_visual_offset(value: Vector2, bar_y: float) -> void:
	if value == _visual_offset and bar_y == _health_bar_y:
		return
	_visual_offset = value
	_health_bar_y = bar_y
	_place_health_bar()
	if _selected:
		queue_redraw()

func _refresh_health_bar() -> void:
	_ensure_health_bar()
	if _health_bar_root == null or _health_bar_fill == null:
		return
	var clamped_max_health: int = maxi(1, max_health)
	var clamped_current_health: int = clampi(current_health, 0, clamped_max_health)
	var ratio: float = float(clamped_current_health) / float(clamped_max_health)
	_visual_max_health = clamped_max_health
	_visual_current_health = clamped_current_health
	var show_bar := clamped_current_health > 0 and clamped_current_health < clamped_max_health
	if _selected and _health_bar_root.visible != show_bar:
		queue_redraw()
	_health_bar_root.visible = show_bar
	_health_bar_fill.size.x = HEALTH_BAR_WIDTH * ratio
	_health_bar_fill.color = HEALTH_BAR_FILL_LOW.lerp(HEALTH_BAR_FILL_HIGH, ratio)

func _get_body() -> Polygon2D:
	if body == null:
		body = get_node_or_null("Body") as Polygon2D
	return body

func _refresh_health_bar_if_needed() -> void:
	var clamped_max_health: int = maxi(1, max_health)
	var clamped_current_health: int = clampi(current_health, 0, clamped_max_health)
	if clamped_max_health == _visual_max_health and clamped_current_health == _visual_current_health:
		return
	_refresh_health_bar()

func _has_combat_authority() -> bool:
	return multiplayer.multiplayer_peer == null or multiplayer.is_server()

func _has_simulation_authority() -> bool:
	if multiplayer.multiplayer_peer == null:
		return true
	return is_multiplayer_authority()

func _process_current_order(delta: float) -> void:
	match current_order:
		TacticalOrder.MOVE:
			current_status = TroopStatus.MOVING
			_process_move_order(delta)
		TacticalOrder.ADVANCE:
			current_status = TroopStatus.ADVANCING
			_process_advance_order(delta)
		TacticalOrder.RETREAT:
			current_status = TroopStatus.RETREATING
			_process_retreat_order(delta)
		_:
			current_status = TroopStatus.DEFENDING
			_process_defend_order(delta)

func _process_advance_order(delta: float) -> void:
	var direction_x := 0
	if team == GameState.Team.LEFT:
		direction_x = 1
	elif team == GameState.Team.RIGHT:
		direction_x = -1
	if direction_x == 0:
		return
	if _territory_manager == null:
		position.x += float(direction_x) * speed * delta
		return
	if _troop_movement_target_tile != TROOP_INVALID_TILE:
		if _territory_manager.is_troop_standable_tile(
			_troop_movement_target_tile,
			_troop_occupancy_width_tiles,
			_troop_occupancy_height_tiles
		):
			_follow_troop_ground_target(_troop_movement_target_tile, delta)
			return
		_troop_movement_target_tile = TROOP_INVALID_TILE
	var current_tile := _get_troop_exact_stand_tile_from_position()
	if _apply_troop_fall_if_unsupported(delta, current_tile):
		return
	if current_tile == TROOP_INVALID_TILE:
		current_tile = _territory_manager.get_troop_standable_tile_for_world_position(
			position,
			_troop_occupancy_width_tiles,
			_troop_occupancy_height_tiles
		)
	if current_tile == TROOP_INVALID_TILE:
		return
	var forward_tile := _territory_manager.get_troop_walk_target(
		current_tile,
		direction_x,
		_troop_occupancy_width_tiles,
		_troop_occupancy_height_tiles
	)
	if forward_tile == TROOP_INVALID_TILE:
		forward_tile = _territory_manager.get_troop_ladder_advance_target(
			current_tile,
			direction_x,
			_troop_occupancy_width_tiles,
			_troop_occupancy_height_tiles
		)
	if forward_tile == TROOP_INVALID_TILE:
		_troop_movement_target_tile = TROOP_INVALID_TILE
		return
	_follow_troop_ground_target(forward_tile, delta)

func _process_move_order(delta: float) -> void:
	if _territory_manager == null or command_target_tile == TROOP_INVALID_TILE:
		issue_tactical_order(TacticalOrder.DEFEND)
		return
	if _troop_path_goal_tile == TROOP_INVALID_TILE:
		var current_tile := _get_current_troop_stand_tile(delta)
		if current_tile == TROOP_INVALID_TILE:
			return
		_troop_path_tiles = _plan_troop_path(current_tile)
		if _troop_path_tiles.is_empty():
			issue_tactical_order(TacticalOrder.DEFEND)
			return
		_troop_path_index = 0
		_troop_path_goal_tile = _troop_path_tiles[_troop_path_tiles.size() - 1]
	if _follow_troop_path(delta):
		return
	var completed_tile := _troop_path_goal_tile
	defense_anchor_tile = completed_tile
	issue_tactical_order(TacticalOrder.DEFEND, completed_tile)

func _plan_troop_path(current_tile: Vector2i) -> Array[Vector2i]:
	return _territory_manager.find_troop_path_to_nearest_reachable(
		current_tile,
		command_target_tile,
		_troop_occupancy_width_tiles,
		_troop_occupancy_height_tiles
	)

## Called on each path tile before moving to the next. False makes the troop wait.
func _is_ready_for_troop_step(_from_tile: Vector2i, _to_tile: Vector2i) -> bool:
	return true

func _process_retreat_order(delta: float) -> void:
	if _territory_manager == null:
		issue_tactical_order(TacticalOrder.DEFEND)
		return
	var base_tile := _territory_manager.get_base_troop_stand_tile(
		team,
		_troop_occupancy_width_tiles,
		_troop_occupancy_height_tiles
	)
	if base_tile == TROOP_INVALID_TILE:
		issue_tactical_order(TacticalOrder.DEFEND)
		return
	command_target_tile = base_tile
	_process_move_order(delta)
	current_status = TroopStatus.RETREATING if current_order == TacticalOrder.MOVE else current_status

func _process_defend_order(delta: float) -> void:
	if _territory_manager == null:
		return
	if _is_holding_arrival_spot():
		if _get_troop_exact_stand_tile_from_position() != TROOP_INVALID_TILE:
			return
		_arrival_spot = Vector2.INF
	if defense_anchor_tile == TROOP_INVALID_TILE:
		_set_defense_anchor_from_current_position()
	var current_tile := _get_current_troop_stand_tile(delta)
	if current_tile == TROOP_INVALID_TILE:
		return
	var anchor_world := _territory_manager.troop_stand_tile_to_world_position(defense_anchor_tile, _troop_occupancy_width_tiles)
	if position.distance_to(anchor_world) <= 0.01:
		return
	if position.distance_to(anchor_world) <= DEFEND_PURSUIT_RADIUS:
		command_target_tile = defense_anchor_tile
		_process_move_order(delta)
		current_order = TacticalOrder.DEFEND
		current_status = TroopStatus.DEFENDING

func _follow_troop_path(delta: float) -> bool:
	if _territory_manager == null or _troop_path_tiles.is_empty():
		return false
	while _troop_path_index < _troop_path_tiles.size():
		var target_tile: Vector2i = _troop_path_tiles[_troop_path_index]
		if _troop_path_index > 0 \
				and not _is_ready_for_troop_step(_troop_path_tiles[_troop_path_index - 1], target_tile):
			return true
		if not _territory_manager.is_troop_standable_tile(
			target_tile,
			_troop_occupancy_width_tiles,
			_troop_occupancy_height_tiles
		):
			_troop_movement_target_tile = TROOP_INVALID_TILE
			_clear_troop_path()
			return true
		var target_world := _territory_manager.troop_stand_tile_to_world_position(
			target_tile,
			_troop_occupancy_width_tiles
		)
		if position.distance_to(target_world) <= 0.01:
			position = target_world
			_troop_movement_target_tile = TROOP_INVALID_TILE
			_troop_path_index += 1
			continue
		_follow_troop_ground_target(target_tile, delta)
		return true
	return false

func _get_current_troop_stand_tile(delta: float) -> Vector2i:
	if _territory_manager == null:
		return TROOP_INVALID_TILE
	var current_tile := _get_troop_exact_stand_tile_from_position()
	if _apply_troop_fall_if_unsupported(delta, current_tile):
		return TROOP_INVALID_TILE
	if current_tile == TROOP_INVALID_TILE:
		current_tile = _territory_manager.get_troop_standable_tile_for_world_position(
			position,
			_troop_occupancy_width_tiles,
			_troop_occupancy_height_tiles
		)
	return current_tile

func _clear_troop_path() -> void:
	_troop_path_tiles.clear()
	_troop_path_index = 0
	_troop_path_goal_tile = TROOP_INVALID_TILE

func _initialize_defense_anchor_if_needed() -> void:
	if defense_anchor_tile != TROOP_INVALID_TILE:
		return
	_set_defense_anchor_from_current_position()

func _set_defense_anchor_from_current_position() -> void:
	if _territory_manager == null:
		return
	var current_tile := _territory_manager.get_troop_standable_tile_for_world_position(
		position,
		_troop_occupancy_width_tiles,
		_troop_occupancy_height_tiles
	)
	if current_tile != TROOP_INVALID_TILE:
		defense_anchor_tile = current_tile

func _follow_troop_ground_target(target_tile: Vector2i, delta: float) -> void:
	if _territory_manager == null:
		return
	_troop_movement_target_tile = target_tile
	var target_world := _territory_manager.troop_stand_tile_to_world_position(target_tile, _troop_occupancy_width_tiles)
	var move_step := speed * march_pace * delta
	var rise_step := move_step
	var offset := target_world - position
	var is_up := offset.y < 0.0
	# Two tiles at once keeps to the same line all the way, so what is left of it shows
	# how high the whole step is.
	var is_two := absf(offset.x) > 0.01 and absf(offset.y) > absf(offset.x) * 1.5
	var step_sec := climb_sec if is_up else drop_sec
	if is_two:
		step_sec = climb_two_sec if is_up else drop_two_sec
	if step_sec > 0.0 and absf(offset.y) > 0.01:
		move_step = _territory_manager.tile_size * delta / step_sec
		rise_step = move_step * (2.0 if is_two else 1.0)
	position.x = move_toward(position.x, target_world.x, move_step)
	position.y = move_toward(position.y, target_world.y, rise_step)
	if position.distance_to(target_world) <= 0.01:
		position = target_world
		_troop_movement_target_tile = TROOP_INVALID_TILE

func _get_troop_exact_stand_tile_from_position() -> Vector2i:
	if _territory_manager == null:
		return TROOP_INVALID_TILE
	var exact_tile := Vector2i(
		int(round((position.x / _territory_manager.tile_size) - (_troop_occupancy_width_tiles * 0.5))),
		int(floor(position.y / _territory_manager.tile_size)) - 1
	)
	if _territory_manager.is_troop_standable_tile(exact_tile, _troop_occupancy_width_tiles, _troop_occupancy_height_tiles):
		return exact_tile
	return TROOP_INVALID_TILE

func _apply_troop_fall_if_unsupported(delta: float, current_tile: Vector2i) -> bool:
	if _territory_manager == null:
		return false
	if current_tile != TROOP_INVALID_TILE:
		if _troop_fall_velocity > 0.0:
			position = _territory_manager.troop_stand_tile_to_world_position(current_tile, _troop_occupancy_width_tiles)
		_troop_fall_velocity = 0.0
		return false
	_troop_fall_velocity = minf(_troop_fall_velocity + TROOP_FALL_ACCELERATION * delta, TROOP_MAX_FALL_SPEED)
	# Never skip a floor during a long frame.
	position.y += minf(_troop_fall_velocity * delta, _territory_manager.tile_size)
	var landed_tile := _territory_manager.get_troop_standable_tile_for_world_position(
		position,
		_troop_occupancy_width_tiles,
		_troop_occupancy_height_tiles
	)
	if landed_tile != TROOP_INVALID_TILE:
		position = _territory_manager.troop_stand_tile_to_world_position(landed_tile, _troop_occupancy_width_tiles)
		_troop_fall_velocity = 0.0
	return true

func _find_spawn_stand_tile_in_column() -> Vector2i:
	if _territory_manager == null:
		return TROOP_INVALID_TILE
	var max_tile_x := _territory_manager.grid_width - _troop_occupancy_width_tiles
	var base_tile_x := int(round((position.x / _territory_manager.tile_size) - (_troop_occupancy_width_tiles * 0.5)))
	base_tile_x = clampi(base_tile_x, 0, maxi(0, max_tile_x))
	for tile_y in range(_territory_manager.grid_height):
		var candidate := Vector2i(base_tile_x, tile_y)
		if _territory_manager.is_troop_standable_tile(
			candidate,
			_troop_occupancy_width_tiles,
			_troop_occupancy_height_tiles
		):
			return candidate
	return TROOP_INVALID_TILE

func _configure_synchronizer() -> void:
	if synchronizer == null:
		synchronizer = get_node_or_null("Synchronizer") as MultiplayerSynchronizer
	if synchronizer == null:
		return
	synchronizer.root_path = NodePath("..")
	var config := SceneReplicationConfig.new()
	_add_replicated_property(config, NodePath(":position"), true, SceneReplicationConfig.REPLICATION_MODE_ALWAYS)
	_add_replicated_property(config, NodePath(":team"), true, SceneReplicationConfig.REPLICATION_MODE_ON_CHANGE)
	_add_replicated_property(config, NodePath(":item_id"), true, SceneReplicationConfig.REPLICATION_MODE_ON_CHANGE)
	_add_replicated_property(config, NodePath(":unit_id"), true, SceneReplicationConfig.REPLICATION_MODE_ON_CHANGE)
	_add_replicated_property(config, NodePath(":max_health"), true, SceneReplicationConfig.REPLICATION_MODE_ON_CHANGE)
	_add_replicated_property(config, NodePath(":current_health"), true, SceneReplicationConfig.REPLICATION_MODE_ON_CHANGE)
	_add_replicated_property(config, NodePath(":damage"), true, SceneReplicationConfig.REPLICATION_MODE_ON_CHANGE)
	_add_replicated_property(config, NodePath(":defense"), true, SceneReplicationConfig.REPLICATION_MODE_ON_CHANGE)
	_add_replicated_property(config, NodePath(":tile_damage"), true, SceneReplicationConfig.REPLICATION_MODE_ON_CHANGE)
	_add_replicated_property(config, NodePath(":current_order"), true, SceneReplicationConfig.REPLICATION_MODE_ON_CHANGE)
	_add_replicated_property(config, NodePath(":command_target_tile"), true, SceneReplicationConfig.REPLICATION_MODE_ON_CHANGE)
	_add_replicated_property(config, NodePath(":defense_anchor_tile"), true, SceneReplicationConfig.REPLICATION_MODE_ON_CHANGE)
	_add_replicated_property(config, NodePath(":order_revision"), true, SceneReplicationConfig.REPLICATION_MODE_ON_CHANGE)
	_add_replicated_property(config, NodePath(":current_status"), true, SceneReplicationConfig.REPLICATION_MODE_ON_CHANGE)
	_add_replicated_property(config, NodePath(":attack_count"), true, SceneReplicationConfig.REPLICATION_MODE_ON_CHANGE)
	_add_replicated_property(config, NodePath(":facing"), true, SceneReplicationConfig.REPLICATION_MODE_ON_CHANGE)
	_add_replicated_property(config, NodePath(":hit_count"), true, SceneReplicationConfig.REPLICATION_MODE_ON_CHANGE)
	_add_replicated_property(config, NodePath(":hit_push"), true, SceneReplicationConfig.REPLICATION_MODE_ON_CHANGE)
	_add_replicated_property(config, NodePath(":knock_phase"), true, SceneReplicationConfig.REPLICATION_MODE_ON_CHANGE)
	_add_replicated_property(config, NodePath(":arrival_age"), true, SceneReplicationConfig.REPLICATION_MODE_NEVER)
	synchronizer.replication_config = config

func _add_replicated_property(
	config: SceneReplicationConfig,
	path: NodePath,
	include_on_spawn: bool,
	replication_mode: SceneReplicationConfig.ReplicationMode
) -> void:
	config.add_property(path)
	config.property_set_spawn(path, include_on_spawn)
	config.property_set_replication_mode(path, replication_mode)
