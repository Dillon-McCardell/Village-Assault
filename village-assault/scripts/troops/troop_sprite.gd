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
## Going up or down a ladder, seen from behind. Both cover one tile and are shown
## by height, so hands and boots stay on the rungs at any speed and he holds his
## pose when he stops. LADDER_TOP is the last tile, with no rungs above to grab.
const LADDER := &"ladder"
const LADDER_TOP := &"ladder_top"
## Fighting someone above or below on a ladder. These share ATTACK's and HURT's
## timing.
const LADDER_UP := &"ladder_up"
const LADDER_DOWN := &"ladder_down"
const LADDER_HURT := &"ladder_hurt"
const RUNG_SPACING: float = 8.0
## Where the feet go, from the top of a ladder tile, for boots to rest on its rung.
const RUNG_FEET: float = 3.0
## Attack range lets two troops overlap on a ladder, which hides the fight. Their
## pictures move this far apart, feet to feet, at this many pixels per second.
const LADDER_FIGHT_GAP: float = 24.0
const LADDER_SHIFT_SPEED: float = 80.0
## He is stretched taller on a ladder, so his health bar moves up. Someone stabbing
## upward has it under his boots, clear of the enemy above.
const LADDER_BAR_ABOVE: float = -27.0
const LADDER_BAR_BELOW: float = 3.0
## Raised arms don't lift the health bar more than this above a standing head.
const MAX_HEAD_BOB: int = 2
## Share of a step between a ladder and the ledge beside it that is spent on the
## ladder. The rest is walking across its top.
const LADDER_STEP_SHARE: float = 0.65
## Holds a finished step's last frame, so stairs don't flash a walk frame.
const STEP_HOLD_SEC: float = 0.04
## A hit during a step is shown afterward, unless it is older than this.
const HURT_EXPIRY_SEC: float = 0.2
## Walking up to a wall, the sprite stops this far from it to keep its weapon out.
const WALL_CLEARANCE: float = 12.0
## A walk loop is drawn to cover this much ground.
const WALK_LOOP_PX: float = 32.0
## Clients receive positions in bursts, so a walk outlasts short gaps.
const WALK_HOLD_SEC: float = 0.15
## Shuffling into place in a crowd counts as walking above this speed, in px/s.
const SHUFFLE_SPEED: float = 12.0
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
var _step_on_ladder: bool = false
var _daze_remaining: float = 0.0
## The ladder being climbed or fought on. The shift is how far the picture is from
## the troop's real height, and is only used in fights.
var _on_ladder: bool = false
var _ladder_shift: float = 0.0
var _ladder_opponent: Node2D = null
var _attack_animation: StringName = ATTACK
var _last_crowd_x: float = 0.0
var _shown_frame: int = -1
var _shown_team: int = GameState.Team.NONE

@onready var _troop: Node2D = get_parent()

func _ready() -> void:
	centered = false
	region_enabled = true
	texture = sheet.texture
	offset = -Vector2(sheet.foot)
	_last_position = _troop.position
	animation_time = _get_start_time(IDLE)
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
	var crowd: Vector2 = _troop.get_drawn_crowd_offset()
	if absf(crowd.x - _last_crowd_x) > SHUFFLE_SPEED * delta:
		_walk_remaining = maxf(_walk_remaining, WALK_HOLD_SEC)
	_last_crowd_x = crowd.x
	_track_step(delta)
	_track_ladder()
	if _troop.attack_count != _seen_attacks:
		# The first look at a troop only records hits from before it was seen.
		if _seen_attacks >= 0:
			_attacking = true
			_attack_time = 0.0
			_attack_animation = _choose_attack()
			_play(_attack_animation, true)
		_seen_attacks = _troop.attack_count
	if _troop.hit_count != _seen_hits:
		if _seen_hits >= 0 and _since_hurt >= HURT_GAP_SEC and sheet.animations.has(HURT):
			_hurt_pending = true
			_hurt_wait = 0.0
		_seen_hits = _troop.hit_count
	if _attacking and _is_attack_over():
		_attacking = false
	if not _attacking or not _is_at_ladder():
		_ladder_opponent = null
		_attack_animation = ATTACK
	_ladder_shift = move_toward(_ladder_shift, _get_ladder_shift_goal(), LADDER_SHIFT_SPEED * delta)
	var stepping := _step != &"" and not _attacking and _walk_remaining > 0.0
	if _hurt_pending and _hurt_wait > HURT_EXPIRY_SEC:
		_hurt_pending = false
	if _hurt_pending and not stepping and not (_attacking and _attack_time < STRIKE_SEC):
		_hurt_pending = false
		_since_hurt = 0.0
		_play(LADDER_HURT if _on_ladder or _attack_animation != ATTACK else HURT, true)
	var hurting := animation == HURT or (animation == LADDER_HURT and _is_at_ladder())
	if not hurting or animation_time >= sheet.get_length(animation):
		if _attacking:
			animation = _attack_animation
			animation_time = _attack_time
		elif _on_ladder:
			_show_climb()
		elif stepping and _step_on_ladder:
			_show_ladder_step()
		elif stepping:
			animation = _step
			animation_time = _step_progress * sheet.get_length(_step)
		elif _walk_remaining > 0.0:
			_play(DAZE if _daze_remaining > 0.0 else WALK)
		else:
			_play(IDLE)
	position = _get_draw_offset()
	if _is_ladder_animation():
		var feet := position if animation in [LADDER, LADDER_TOP] else Vector2(0.0, _ladder_shift)
		_troop.set_visual_offset(feet, LADDER_BAR_BELOW if _attack_animation == LADDER_UP else LADDER_BAR_ABOVE)
	else:
		_troop.set_visual_offset(position if _step != &"" else Vector2.ZERO, _get_bar_y())
	position += crowd
	_show_frame()

## Just above the head in the current frame. Rolling keeps it level, because his
## head goes all the way around.
func _get_bar_y() -> float:
	var head := sheet.get_head_height(sheet.get_frame(IDLE, 0.0))
	if animation in [IDLE, WALK, ATTACK, HURT]:
		head = mini(sheet.get_head_height(sheet.get_frame(animation, animation_time)), head + MAX_HEAD_BOB)
	return -float(head) - _troop.HEALTH_BAR_OFFSET

## Step and ladder art only lines up in the middle of a block.
func needs_exact_spot() -> bool:
	return _step != &"" or _is_ladder_animation()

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
	var low := _step_origin if next == CLIMB else _step_origin + Vector2(_step_direction * tile, tile)
	_step_on_ladder = sheet.animations.has(LADDER) \
		and _territory.has_ladder(_territory.world_to_tile(low - Vector2(0.0, 1.0)))

func _finish_step(delta: float) -> void:
	if _step == &"":
		return
	# Turning back mid-step lands where it began, with nothing to recover from.
	var landed := _step_progress > 0.5 and absf(_last_move.x) > 0.001
	_step_hold_remaining -= delta
	if landed and _step_hold_remaining > 0.0:
		_step_progress = 1.0
		return
	if landed and _step == ROLL and not _step_on_ladder and sheet.animations.has(DAZE):
		_daze_remaining = sheet.get_length(DAZE)
	_step = &""

## Ladders move a troop straight up or down inside one column. Standing at the
## bottom or on top of one looks like standing anywhere else.
func _track_ladder() -> void:
	_on_ladder = false
	if _territory == null or not sheet.animations.has(LADDER):
		return
	# Walking across a ladder on the level isn't climbing it.
	if absf(_last_move.x) > 0.001 and absf(_last_move.y) < 0.001 and _walk_remaining > 0.0:
		return
	if not _is_centered_in_column():
		return
	var tile := _get_feet_tile()
	var in_ladder := _territory.has_ladder(tile)
	if fposmod(_troop.position.y, float(_territory.tile_size)) > 0.001:
		_on_ladder = in_ladder or _territory.has_ladder(tile + Vector2i.UP)
	else:
		_on_ladder = in_ladder and not _territory.has_ground_at_tile(tile + Vector2i.DOWN)

func _get_feet_tile() -> Vector2i:
	return _territory.world_to_tile(_troop.position - Vector2(0.0, 0.01))

func _is_centered_in_column() -> bool:
	return absf(_troop.position.x - _territory.tile_to_world_center(_get_feet_tile()).x) < 1.0

## On a ladder, at its foot or standing on top of it.
func _is_at_ladder() -> bool:
	if _territory == null or not _is_centered_in_column():
		return false
	var tile := _get_feet_tile()
	return _on_ladder or _territory.has_ladder(tile) or _territory.has_ladder(tile + Vector2i.DOWN)

func _is_ladder_animation() -> bool:
	return animation in [LADDER, LADDER_TOP, LADDER_UP, LADDER_DOWN, LADDER_HURT]

## Picks the frame for the height he is drawn at, one per pixel.
func _show_climb() -> void:
	_show_climb_at(Vector2(_troop.position.x, _troop.position.y + _ladder_shift))

func _show_climb_at(spot: Vector2) -> void:
	var tile := float(_territory.tile_size)
	var feet := spot.y
	var feet_tile := _territory.world_to_tile(spot - Vector2(0.0, 0.01))
	animation = LADDER_TOP if _territory.has_ladder(feet_tile) \
		and not _territory.has_ladder(feet_tile + Vector2i.UP) else LADDER
	var climbed := (feet_tile.y + 1) * tile - feet
	animation_time = (floorf(climbed + 0.01) + 0.5) / tile * sheet.get_length(animation)

## Getting off at a ledge, he climbs to the top of the ladder and walks across it.
## Getting on, he does the opposite. His real position cuts straight across.
func _show_ladder_step() -> void:
	var spot := _get_ladder_step_spot()
	if absf(spot.x - _step_origin.x) < 0.01 if _step == CLIMB else spot.y > _step_origin.y + 0.01:
		_show_climb_at(spot)
		return
	animation = WALK
	animation_time = absf(spot.x - _step_origin.x) / WALK_LOOP_PX * sheet.get_length(WALK)

func _get_ladder_step_spot() -> Vector2:
	var tile := float(_territory.tile_size)
	if _step == CLIMB:
		return _step_origin + Vector2(
			_step_direction * tile * maxf(_step_progress - LADDER_STEP_SHARE, 0.0) / (1.0 - LADDER_STEP_SHARE),
			-tile * minf(_step_progress / LADDER_STEP_SHARE, 1.0)
		)
	var across := 1.0 - LADDER_STEP_SHARE
	return _step_origin + Vector2(
		_step_direction * tile * minf(_step_progress / across, 1.0),
		tile * maxf(_step_progress - across, 0.0) / LADDER_STEP_SHARE
	)

## Aims up or down when the enemy is above or below on a ladder. Halfway up one, he
## has nowhere to stand, so he always fights from the ladder.
func _choose_attack() -> StringName:
	_ladder_opponent = null
	if not sheet.animations.has(LADDER_UP) or not _is_at_ladder():
		return ATTACK
	var game := get_tree().current_scene
	var enemies: Array[Node2D] = []
	if game != null and game.has_method("get_enemies_in_range"):
		# Clients see the enemy a moment late, so look slightly past its reach.
		enemies = game.get_enemies_in_range(_troop.team, _troop.position, _troop.attack_range + 4.0)
	for enemy in enemies:
		var toward: Vector2 = enemy.position - _troop.position
		if absf(toward.y) > absf(toward.x):
			_ladder_opponent = enemy
			return LADDER_UP if toward.y < 0.0 else LADDER_DOWN
	if not _on_ladder:
		return ATTACK
	return LADDER_DOWN if not enemies.is_empty() and enemies[0].position.y > _troop.position.y else LADDER_UP

## How far to move the picture so both boots rest on a rung, clear of the enemy.
func _get_ladder_shift_goal() -> float:
	if _attack_animation == ATTACK or _territory == null:
		return 0.0
	var feet: float = _troop.position.y
	var column := _get_feet_tile()
	if not _territory.has_ladder(column):
		column += Vector2i.DOWN
	if not _territory.has_ladder(column):
		return 0.0
	var top := column.y
	while _territory.has_ladder(Vector2i(column.x, top - 1)):
		top -= 1
	var bottom := column.y
	while _territory.has_ladder(Vector2i(column.x, bottom + 1)):
		bottom += 1
	var highest := float(top * _territory.tile_size)
	# Below the lowest rung there is only the ground, if the ladder reaches it.
	var lowest := float((bottom + 1) * _territory.tile_size) - RUNG_SPACING + RUNG_FEET
	if _territory.has_ground_at_tile(Vector2i(column.x, bottom + 1)):
		lowest = float((bottom + 1) * _territory.tile_size)
	var goal := _snap_to_rung(feet)
	if is_instance_valid(_ladder_opponent) and _ladder_opponent.is_alive():
		var other := _ladder_opponent.get_node_or_null("Sprite") as TroopSprite
		if other != null and other.sheet.animations.has(LADDER_UP):
			# Both troops work this out from the same two positions, so they agree.
			var middle: float = (feet + _ladder_opponent.position.y) * 0.5
			var lower := minf(_snap_to_rung(middle + LADDER_FIGHT_GAP * 0.5), lowest)
			goal = lower if _attack_animation == LADDER_UP else _snap_to_rung(lower - LADDER_FIGHT_GAP)
	return clampf(goal, highest, lowest) - feet

func _snap_to_rung(feet: float) -> float:
	return roundf((feet - RUNG_FEET) / RUNG_SPACING) * RUNG_SPACING + RUNG_FEET

## Where to draw the feet, relative to the troop's real position.
func _get_draw_offset() -> Vector2:
	var on_step := _step != &"" and _step_on_ladder and not _attacking and not animation in [HURT, LADDER_HURT]
	if animation == LADDER or animation == LADDER_TOP:
		var tile := float(_territory.tile_size)
		var spot := _get_ladder_step_spot() if on_step else _troop.position + Vector2(0.0, _ladder_shift)
		spot.y = ceilf((spot.y - 0.01) / tile) * tile
		return spot - _troop.position + sheet.get_step_offset(animation, sheet.get_frame(animation, animation_time))
	if on_step and animation == WALK:
		return _get_ladder_step_spot() - _troop.position
	if _is_ladder_animation():
		var fight := Vector2(0.0, _ladder_shift) \
			+ sheet.get_step_offset(animation, sheet.get_frame(animation, animation_time))
		if animation == LADDER_HURT:
			fight.x = roundf(_troop.hit_push * (1.0 - animation_time / sheet.get_length(LADDER_HURT)))
		return fight.round()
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
	var spot := _troop.position + Vector2(_last_crowd_x, -1.0)
	var tile := _territory.world_to_tile(spot)
	if not _territory.has_ground_at_tile(tile + Vector2i(ahead, 0)) \
			or _territory.has_ground_at_tile(tile - Vector2i(ahead, 0)):
		return 0.0
	var wall_x := float((tile.x + maxi(ahead, 0)) * _territory.tile_size)
	return minf(0.0, absf(wall_x - spot.x) - WALL_CLEARANCE) * ahead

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
	animation_time = _get_start_time(next)

## Every troop idles and walks from its own point in the loop, so a crowd is never
## in step. Golden ratio steps keep any run of unit ids well apart. Attacks always
## start at the beginning, because their first frame lands with the damage.
func _get_start_time(next: StringName) -> float:
	if next != IDLE and next != WALK:
		return 0.0
	return fposmod(_troop.unit_id * 0.618034, 1.0) * sheet.get_length(next)

func _show_frame() -> void:
	# On a ladder his back is to us, so turning around would only swap his hands.
	flip_h = (_troop.team == GameState.Team.RIGHT) if _is_ladder_animation() else _troop.get_facing() < 0
	var next_frame := sheet.get_frame(animation, animation_time)
	if next_frame == _shown_frame and _troop.team == _shown_team:
		return
	_shown_frame = next_frame
	_shown_team = _troop.team
	region_rect = sheet.get_region(next_frame, _shown_team)
