class_name TroopSprite
extends Sprite2D

## Animates a troop from state both peers already have: its position, status,
## facing and attack count. It never affects gameplay. The troop's Body polygon
## stays hidden beneath it, because that polygon defines footprint and hitbox.
## A different look, such as a higher level, only needs another `sheet`.

const IDLE := &"idle"
const WALK := &"walk"
const ATTACK := &"attack"
const HURT := &"hurt"
## Stepping up and down one block. A troop's real position slides diagonally
## through the block's corner, so these are drawn around it instead. They follow
## distance covered, so they fit however long the troop takes over a step
## (its climb_sec and drop_sec).
const CLIMB := &"climb"
const ROLL := &"roll"
const DAZE := &"daze"
## Holds a finished step's last frame, so stairs don't flash a walk frame.
const STEP_HOLD_SEC: float = 0.04
## A hit during a step is shown afterward, unless it is older than this.
const HURT_EXPIRY_SEC: float = 0.2
## Walking up to a wall, the sprite stops this far from it to keep its weapon out.
const WALL_CLEARANCE: float = 12.0
## Clients receive positions in bursts, so a walk outlasts short gaps.
const WALK_HOLD_SEC: float = 0.15
## The swing always follows through this far, even if the target just died.
const FOLLOW_THROUGH_SEC: float = 0.34
## How long a finished swing waits for the next hit before relaxing.
const ATTACK_HOLD_SEC: float = 0.25

## A troop's own strike stays on screen this long before a hit can interrupt it.
const STRIKE_SEC: float = 0.1
## Shortest time between hurt reactions, so a troop being swarmed is still seen
## walking and fighting back.
const HURT_GAP_SEC: float = 0.6

@export var sheet: TroopSheet

var animation: StringName = IDLE
var animation_time: float = 0.0
var _last_position: Vector2 = Vector2.ZERO
var _walk_remaining: float = 0.0
var _seen_attacks: int = -1
var _seen_hits: int = -1
var _attacking: bool = false
## Runs on through a hurt reaction, so the swing resumes in time for its hit.
var _attack_time: float = 0.0
var _hurt_pending: bool = false
var _since_hurt: float = HURT_GAP_SEC
var _hurt_wait: float = 0.0
var _last_move: Vector2 = Vector2.ZERO
var _territory: TerritoryManager = null
## The step being taken: its animation (empty when on level ground), how far
## along it is, the feet position it started from and its horizontal direction.
var _step: StringName = &""
var _step_progress: float = 0.0
var _step_origin: Vector2 = Vector2.ZERO
var _step_direction: float = 1.0
var _step_hold_remaining: float = 0.0
var _daze_remaining: float = 0.0
var _shown_frame: int = -1
var _shown_team: int = GameState.Team.NONE

@onready var _troop: Node2D = get_parent()

func _ready() -> void:
	centered = false
	region_enabled = true
	texture = sheet.texture
	offset = -Vector2(sheet.foot)
	_last_position = _troop.position
	# Start out of step, so a crowd doesn't bob in unison.
	animation_time = float(posmod(hash(_troop.unit_id), 1000)) / 1000.0 * sheet.get_length(IDLE)
	_show_frame()

func _process(delta: float) -> void:
	advance(delta)

func advance(delta: float) -> void:
	animation_time += delta
	_attack_time += delta
	_since_hurt += delta
	_hurt_wait += delta
	_daze_remaining -= delta
	_walk_remaining -= delta
	if not _troop.position.is_equal_approx(_last_position):
		_last_move = _troop.position - _last_position
		_last_position = _troop.position
		_walk_remaining = WALK_HOLD_SEC
	_track_step(delta)
	if _troop.attack_count != _seen_attacks:
		# The first look at a troop only records hits from before it was seen.
		if _seen_attacks >= 0:
			_attacking = true
			_attack_time = 0.0
			_play(ATTACK, true)
		_seen_attacks = _troop.attack_count
	if _troop.hit_count != _seen_hits:
		if _seen_hits >= 0 and _since_hurt >= HURT_GAP_SEC and sheet.animations.has(HURT):
			_hurt_pending = true
			_hurt_wait = 0.0
		_seen_hits = _troop.hit_count
	if _attacking and _is_attack_over():
		_attacking = false
	var stepping := _step != &"" and not _attacking and _walk_remaining > 0.0
	if _hurt_pending and _hurt_wait > HURT_EXPIRY_SEC:
		_hurt_pending = false
	if _hurt_pending and not stepping and not (_attacking and _attack_time < STRIKE_SEC):
		_hurt_pending = false
		_since_hurt = 0.0
		_play(HURT, true)
	if animation != HURT or animation_time >= sheet.get_length(HURT):
		if _attacking:
			animation = ATTACK
			animation_time = _attack_time
		elif stepping:
			animation = _step
			animation_time = _step_progress * sheet.get_length(_step)
		elif _walk_remaining > 0.0:
			_play(DAZE if _daze_remaining > 0.0 else WALK)
		else:
			_play(IDLE)
	position = _get_draw_offset()
	_troop.set_visual_offset(position if _step != &"" else Vector2.ZERO)
	_show_frame()

## Works out from position alone whether the troop is between two stand tiles,
## because that is all a client has.
func _track_step(delta: float) -> void:
	if _territory == null:
		# The troop sets this in its own _ready, which runs after this node's.
		_territory = _troop.get("_territory_manager") as TerritoryManager
		if _territory == null:
			return
	var tile := float(_territory.tile_size)
	var height := fposmod(_troop.position.y, tile) / tile
	var between := height > 0.001 and height < 0.999
	# Straight down is a fall, not a step.
	if not between or absf(_last_move.x) < 0.001 or absf(_last_move.y) < 0.001:
		_finish_step(delta)
		return
	var next := CLIMB if _last_move.y < 0.0 else ROLL
	if not sheet.animations.has(next):
		_step = &""
		return
	_step = next
	_step_hold_remaining = STEP_HOLD_SEC
	_step_direction = signf(_last_move.x)
	_step_progress = 1.0 - height if next == CLIMB else height
	var column := fposmod(_troop._troop_occupancy_width_tiles * 0.5, 1.0) * tile
	var start_x: float = _troop.position.x - _step_direction * _step_progress * tile
	_step_origin = Vector2(
		roundf((start_x - column) / tile) * tile + column,
		(ceilf(_troop.position.y / tile) if next == CLIMB else floorf(_troop.position.y / tile)) * tile
	)

func _finish_step(delta: float) -> void:
	if _step == &"":
		return
	# Turning back mid-step lands where it began, with nothing to recover from.
	var landed := _step_progress > 0.5 and absf(_last_move.x) > 0.001
	_step_hold_remaining -= delta
	if landed and _step_hold_remaining > 0.0:
		_step_progress = 1.0
		return
	if landed and _step == ROLL and sheet.animations.has(DAZE):
		_daze_remaining = sheet.get_length(DAZE)
	_step = &""

## Where to draw the feet, relative to the troop's real position.
func _get_draw_offset() -> Vector2:
	if animation == CLIMB or animation == ROLL:
		var drawn := sheet.get_step_offset(animation, sheet.get_frame(animation, animation_time))
		return _step_origin + Vector2(drawn.x * _step_direction, drawn.y) - _troop.position
	var ground := get_ground_offset()
	if ground == Vector2.ZERO:
		ground.x = _get_wall_offset()
	if animation == HURT:
		# Knocked back at once, then eased home in whole pixels.
		ground.x += roundf(_troop.hit_push * (1.0 - animation_time / sheet.get_length(HURT)))
	return ground

## A troop that stops partway through a step to fight is really inside the
## block's corner. This moves its picture to the nearer of the two tiles.
func get_ground_offset() -> Vector2:
	if _step == &"":
		return Vector2.ZERO
	var spot := _step_origin
	if _step_progress >= 0.5:
		var tile := float(_territory.tile_size)
		spot += Vector2(_step_direction * tile, -tile if _step == CLIMB else tile)
	return spot - _troop.position

func _get_wall_offset() -> float:
	if _territory == null:
		return 0.0
	var ahead: int = _troop.get_facing()
	var tile := _territory.world_to_tile(_troop.position - Vector2(0.0, 1.0))
	if not _territory.has_ground_at_tile(tile + Vector2i(ahead, 0)) \
			or _territory.has_ground_at_tile(tile - Vector2i(ahead, 0)):
		return 0.0
	var wall_x := float((tile.x + maxi(ahead, 0)) * _territory.tile_size)
	return minf(0.0, absf(wall_x - _troop.position.x) - WALL_CLEARANCE) * ahead

func _is_attack_over() -> bool:
	if _attack_time < FOLLOW_THROUGH_SEC:
		return false
	return _troop.current_status != _troop.TroopStatus.ENGAGING_ENEMY \
		or not GameState.is_match_active() \
		or _attack_time > sheet.get_length(ATTACK) + ATTACK_HOLD_SEC

func _play(next: StringName, restart: bool = false) -> void:
	if animation == next and not restart:
		return
	animation = next
	animation_time = 0.0

func _show_frame() -> void:
	flip_h = _troop.get_facing() < 0
	var next_frame := sheet.get_frame(animation, animation_time)
	if next_frame == _shown_frame and _troop.team == _shown_team:
		return
	_shown_frame = next_frame
	_shown_team = _troop.team
	region_rect = sheet.get_region(next_frame, _shown_team)
