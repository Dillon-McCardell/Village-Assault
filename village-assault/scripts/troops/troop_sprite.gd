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
## The same for two blocks at once, which only a troop two blocks tall can do.
const CLIMB_TWO := &"climb_two"
const ROLL_TWO := &"roll_two"
## Going up or down a ladder, seen from behind. Both cover one tile and are shown
## by height, so hands and boots stay on the rungs at any speed and he holds his
## pose when he stops. LADDER_TOP is the last tile, with no rungs above to grab.
## LADDER_HIGH is the tile below it, for a tall troop who would already reach past them.
const LADDER := &"ladder"
const LADDER_TOP := &"ladder_top"
const LADDER_HIGH := &"ladder_high"
## Fighting someone above or below on a ladder. These share ATTACK's and HURT's
## timing.
const LADDER_UP := &"ladder_up"
const LADDER_DOWN := &"ladder_down"
const LADDER_HURT := &"ladder_hurt"
## At an enemy one block higher or lower. These share ATTACK's timing.
const ATTACK_UP := &"attack_up"
const ATTACK_DOWN := &"attack_down"
## Dropping straight down, and hitting the ground.
const FALL := &"fall"
const LAND := &"land"
## Behind the result screen. Nobody won a draw, so both sides sulk.
const CHEER := &"cheer"
const SULK := &"sulk"
## Leaving the smoke he was summoned in.
const ARRIVE := &"arrive"
## Hit by a heavy blow: in the air, hitting the ground, lying dazed, getting up.
const KNOCKED := &"knocked"
const SLAM := &"slam"
const LIE := &"lie"
const GET_UP := &"get_up"
const RUNG_SPACING: float = 8.0
## Where the feet go, from the top of a ladder tile, for boots to rest on its rung.
const RUNG_FEET: float = 3.0
## Attack range lets two troops overlap on a ladder, which hides the fight. Their
## pictures move apart until the upper one's feet are this far above the lower one's
## head, at this many pixels per second.
const LADDER_HEADROOM: float = 8.0
const LADDER_SHIFT_SPEED: float = 80.0
## He is stretched taller on a ladder, so his health bar moves up, this far above his
## own height. Someone stabbing upward has it under his boots, clear of the enemy above.
const LADDER_BAR_ABOVE: float = -11.0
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
## A wide troop walks right up to a wall, then steps back this far once it stands
## there, at this many pixels per second.
const WALL_STEP_BACK: float = 12.0
const WALL_STEP_SPEED: float = 32.0
## Half over a drop, a wide troop is drawn up to this far back, with both boots on the
## ground.
const FOOTING_SHIFT: float = 8.0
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

## Walking off right after a fall still shows this much of the landing.
const LAND_MIN_SEC: float = 0.16
## Someone climbing still hangs from the ledge until this far along.
const CLIMB_ON_TOP: float = 0.77
## A fighter caught mid-step is drawn in the middle of a block, which may be where
## his enemy stands. The enemy's picture makes this much room, up to a limit.
const FIGHT_GAP: float = 12.0
const FIGHT_PUSH_MAX: float = 10.0
const FIGHT_PUSH_SPEED: float = 60.0
## Moving straight down further than this in one frame is landing early, not walking.
const SNAP_DROP: float = 8.0
## A knocked down troop flies in an arc this high.
const KNOCK_ARC: float = 12.0
## Lying down reaches this much further past his own block, behind and ahead.
const LYING_REACH_BACK: float = 4.0
const LYING_REACH_AHEAD: float = 3.0
## Each troop waits up to this long to react to the result, so nobody is in step.
const FINALE_WAIT_SEC: float = 0.6
## Nothing moves once a match is over, so anyone in mid-air is lowered to the ground.
const FINALE_DROP_SPEED: float = 300.0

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
## How high the whole step is, in pixels.
var _step_rise: float = 0.0
var _wall_step: float = 0.0
var _daze_remaining: float = 0.0
## The ladder being climbed or fought on. The shift is how far the picture is from
## the troop's real height, and is only used in fights.
var _on_ladder: bool = false
var _ladder_shift: float = 0.0
var _ladder_opponent: Node2D = null
var _attack_animation: StringName = ATTACK
var _last_crowd_x: float = 0.0
var _falling: bool = false
## A falling troop is put on the ground up to a block early. The picture covers the
## rest of the way itself, this far above the troop.
var _fall_lag: float = 0.0
var _fall_speed: float = 0.0
## The part of a knockdown being shown, which goes on by itself if the match ends.
var _knock_phase: int = 0
var _knock_time: float = 0.0
## Keeps two fighters from being drawn on top of each other around a step.
var _fighting: bool = false
var _holds_step_origin: bool = false
var _fight_push: float = 0.0
var _fight_push_goal: float = 0.0
var _finale_time: float = -1.0
var _finale_drop: float = 0.0
var _shown_frame: int = -1
var _shown_team: int = GameState.Team.NONE

@onready var _troop: Node2D = get_parent()
## How far a wide troop's outer columns are from its middle: 8 px for two columns.
@onready var _column_offset: float = (sheet.width_tiles - 1) * 8.0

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
	var moved: bool = not _troop.position.is_equal_approx(_last_position)
	if moved:
		_last_move = _troop.position - _last_position
		_last_position = _troop.position
		_walk_remaining = WALK_HOLD_SEC
	var crowd: Vector2 = _troop.get_drawn_crowd_offset()
	if absf(crowd.x - _last_crowd_x) > SHUFFLE_SPEED * delta:
		_walk_remaining = maxf(_walk_remaining, WALK_HOLD_SEC)
	_last_crowd_x = crowd.x
	_track_step(delta)
	_track_ladder()
	var landed := _track_fall(moved, delta)
	_track_knockdown(delta)
	_track_finale(delta)
	var was_fighting := _fighting
	_fighting = _troop.current_status == _troop.TroopStatus.ENGAGING_ENEMY
	if _fighting and (not was_fighting or _troop.attack_count != _seen_attacks):
		_make_room_to_fight()
	elif not _fighting or moved:
		_holds_step_origin = false
		_fight_push_goal = 0.0
	_fight_push = move_toward(_fight_push, _fight_push_goal, FIGHT_PUSH_SPEED * delta)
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
	if not _attacking or (_is_ladder_attack(_attack_animation) and not _is_at_ladder()):
		_ladder_opponent = null
		_attack_animation = ATTACK
	_ladder_shift = move_toward(_ladder_shift, _get_ladder_shift_goal(), LADDER_SHIFT_SPEED * delta)
	var stepping := _step != &"" and not _attacking and _walk_remaining > 0.0
	if _knock_phase != _troop.KnockPhase.NONE:
		_attacking = false
		_hurt_pending = false
	if _hurt_pending and _hurt_wait > HURT_EXPIRY_SEC:
		_hurt_pending = false
	if _hurt_pending and not stepping and not _is_dropping() and not (_attacking and _attack_time < _get_strike_sec()):
		_hurt_pending = false
		_since_hurt = 0.0
		_play(LADDER_HURT if _on_ladder or _is_ladder_attack(_attack_animation) else HURT, true)
	var task := _get_task_animation()
	var hurting := animation == HURT or (animation == LADDER_HURT and _is_at_ladder())
	if _knock_phase != _troop.KnockPhase.NONE:
		_show_knockdown()
	elif _finale_time >= _get_finale_wait() and not _is_dropping():
		_play(CHEER if GameState.match_winner_team == _troop.team else SULK)
	elif not hurting or animation_time >= sheet.get_length(animation):
		if _attacking:
			animation = _attack_animation
			animation_time = _attack_time
		elif task != &"":
			_play(task)
		elif _on_ladder:
			_show_climb()
		elif _is_dropping():
			_play(FALL)
		elif landed:
			_play(LAND, true)
		elif stepping and _step_on_ladder:
			_show_ladder_step()
		elif stepping:
			animation = _step
			animation_time = _step_progress * sheet.get_length(_step)
		elif animation == LAND and animation_time < (LAND_MIN_SEC if _walk_remaining > 0.0 else sheet.get_length(LAND)):
			pass
		elif _walk_remaining > 0.0:
			_play(DAZE if _daze_remaining > 0.0 else WALK)
		elif _is_entering():
			animation = ARRIVE
			animation_time = _troop.arrival_age - _troop.ARRIVAL_HIDDEN_SEC
		else:
			_play(IDLE)
	_track_wall(delta)
	position = _get_draw_offset()
	if _is_ladder_animation():
		var feet := position if animation in [LADDER, LADDER_TOP, LADDER_HIGH] \
			else _get_ladder_feet() - _troop.position + Vector2(0.0, _ladder_shift)
		_troop.set_visual_offset(feet, LADDER_BAR_BELOW if _attack_animation == LADDER_UP else _get_ladder_bar_y())
	else:
		var is_moved: bool = _step != &"" or _knock_phase != _troop.KnockPhase.NONE or _finale_time >= 0.0
		var feet := position if is_moved else Vector2(_get_footing(_troop.position) + _wall_step, 0.0)
		if animation == ATTACK_DOWN:
			# He is only drawn higher in these frames, to fit the knife below him.
			feet = get_ground_offset()
		_troop.set_visual_offset(feet, _get_bar_y())
	if _knock_phase == _troop.KnockPhase.NONE:
		position.y -= roundf(_fall_lag)
	position += crowd
	_show_frame()

## What a troop with work of its own is busy with, before climbing, falling or walking.
## Empty for everyone else.
func _get_task_animation() -> StringName:
	return &""

func _get_ladder_bar_y() -> float:
	return LADDER_BAR_ABOVE - _troop.unit_height

## Just above the head in the current frame. Rolling keeps it level, because his
## head goes all the way around.
func _get_bar_y() -> float:
	var head := sheet.get_head_height(sheet.get_frame(IDLE, 0.0))
	if animation in [IDLE, WALK, ATTACK, HURT]:
		head = mini(sheet.get_head_height(sheet.get_frame(animation, animation_time)), head + MAX_HEAD_BOB)
	return -float(head) - _troop.HEALTH_BAR_OFFSET

## Step and ladder art only lines up in the middle of a block.
func needs_exact_spot() -> bool:
	return _step != &"" or _is_ladder_animation() or _knock_phase != _troop.KnockPhase.NONE

## Works out from position alone whether the troop is between two stand tiles,
## because that is all a client has.
func _track_step(delta: float) -> void:
	if _territory == null:
		# The troop sets this in its own _ready, which runs after this node's.
		_territory = _troop.get("_territory_manager") as TerritoryManager
		if _territory == null:
			return
	var tile := float(_territory.tile_size)
	var column := fposmod(_troop._troop_occupancy_width_tiles * 0.5, 1.0) * tile
	var is_up := _last_move.y < 0.0
	var is_two := false
	var progress := fposmod(_troop.position.y, tile) / tile
	if is_up:
		progress = 1.0 - progress
	if sheet.animations.has(CLIMB_TWO):
		# Height alone can't tell one block from two, but he always moves one across.
		progress = fposmod((_troop.position.x - column) * signf(_last_move.x), tile) / tile
		is_two = _get_step_error(progress, is_up, 2.0) < _get_step_error(progress, is_up, 1.0)
	var between := progress > 0.001 and progress < 0.999
	# Straight down is a fall, not a step.
	if not between or absf(_last_move.x) < 0.001 or absf(_last_move.y) < 0.001:
		_finish_step(delta)
		return
	var next := (CLIMB_TWO if is_two else CLIMB) if is_up else (ROLL_TWO if is_two else ROLL)
	if not sheet.animations.has(next):
		_step = &""
		return
	_step = next
	_step_hold_remaining = STEP_HOLD_SEC
	_step_direction = signf(_last_move.x)
	_step_progress = progress
	_step_rise = tile * (2.0 if is_two else 1.0)
	var start: Vector2 = _troop.position - Vector2(_step_direction * tile, -_step_rise if is_up else _step_rise) * progress
	_step_origin = Vector2(roundf((start.x - column) / tile) * tile + column, roundf(start.y / tile) * tile)
	var low := _step_origin if is_up else _step_origin + Vector2(_step_direction * tile, _step_rise)
	_step_on_ladder = sheet.animations.has(LADDER) and _territory.has_ladder(_find_feet_tile(low))

## How far, in blocks, a step this high would have started from a block's edge.
func _get_step_error(progress: float, is_up: bool, blocks: float) -> float:
	var start: float = _troop.position.y / _territory.tile_size + (blocks if is_up else -blocks) * progress
	return absf(start - roundf(start))

func _is_stepping_up() -> bool:
	return _step == CLIMB or _step == CLIMB_TWO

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

## A drop straight down with no ladder is a fall. Returns true when the picture lands.
func _track_fall(moved: bool, delta: float) -> bool:
	if _territory == null or not sheet.animations.has(FALL):
		return false
	var drop := _last_move.y if moved and absf(_last_move.x) < 0.001 and not _on_ladder else 0.0
	_fall_speed = minf(_fall_speed + _troop.TROOP_FALL_ACCELERATION * delta, _troop.TROOP_MAX_FALL_SPEED) \
		if _is_dropping() else 0.0
	if not _is_grounded():
		if moved:
			_falling = drop > 0.001
		return false
	var was_dropping := _is_dropping()
	if (_falling or drop > SNAP_DROP) and drop <= _territory.tile_size * 1.5 \
			and not _territory.has_ladder(_get_feet_tile()) and not _territory.has_ladder(_get_feet_tile() + Vector2i.DOWN):
		_fall_lag = drop
		was_dropping = true
	_falling = false
	_fall_lag = maxf(0.0, _fall_lag - _fall_speed * delta)
	return was_dropping and _fall_lag == 0.0

func _is_dropping() -> bool:
	return _falling or _fall_lag > 0.0

## Standing on something, or on or at the top of a ladder.
func _is_grounded() -> bool:
	if absf(_troop.position.y - roundf(_troop.position.y / _territory.tile_size) * _territory.tile_size) > 0.01:
		return false
	var below := _get_feet_tile() + Vector2i.DOWN
	return _has_ground_below(_troop.position) or _territory.has_ladder(below) \
		or _territory.has_ladder(below + Vector2i.UP) or not _territory.is_tile_in_bounds(below)

## Follows the host through a knockdown. When the match ends the host stops, so the
## rest plays out here.
func _track_knockdown(delta: float) -> void:
	if not sheet.animations.has(KNOCKED):
		return
	var phases: Dictionary = _troop.KnockPhase
	_knock_time += delta
	var next := _knock_phase
	if _finale_time < 0.0:
		next = _troop.knock_phase
	elif _knock_phase == phases.FLYING and _knock_time >= sheet.get_length(KNOCKED) and _get_finale_drop_goal() == _finale_drop:
		next = phases.DOWN
	elif _knock_phase == phases.DOWN and _knock_time >= _troop.KNOCKDOWN_SEC - _troop.GET_UP_SEC:
		next = phases.RISING
	elif _knock_phase == phases.RISING and _knock_time >= sheet.get_length(GET_UP):
		next = phases.NONE
	if next == _knock_phase:
		return
	# Someone already on the ground when first seen has landed long ago.
	_knock_time = sheet.get_length(SLAM) if next == phases.DOWN and _knock_phase == phases.NONE else 0.0
	_knock_phase = next

func _show_knockdown() -> void:
	match _knock_phase:
		_troop.KnockPhase.FLYING:
			animation = KNOCKED
			animation_time = _knock_time
		_troop.KnockPhase.DOWN:
			var slam := sheet.get_length(SLAM)
			animation = SLAM if _knock_time < slam else LIE
			animation_time = _knock_time if _knock_time < slam else _knock_time - slam
		_:
			animation = GET_UP
			animation_time = _knock_time

func _track_finale(delta: float) -> void:
	if not GameState.is_match_finished() or _territory == null or not sheet.animations.has(CHEER):
		return
	_finale_time = maxf(_finale_time, 0.0) + delta
	_finale_drop = move_toward(_finale_drop, _get_finale_drop_goal(), FINALE_DROP_SPEED * delta)
	if _falling and _finale_drop == _get_finale_drop_goal():
		_falling = false

func _get_finale_wait() -> float:
	return INF if _finale_time < 0.0 else fposmod(_troop.unit_id * 0.618034, 1.0) * FINALE_WAIT_SEC

## How far below him the ground is, for someone the result caught in mid-air.
func _get_finale_drop_goal() -> float:
	if _step != &"" or _on_ladder or _is_grounded():
		return 0.0
	var feet := Vector2(_troop.position.x, (_get_feet_tile().y + 1) * _territory.tile_size)
	while feet.y < _territory.grid_height * _territory.tile_size and not _has_ground_below(feet):
		feet.y += _territory.tile_size
	return feet.y - _troop.position.y

func _is_entering() -> bool:
	return sheet.animations.has(ARRIVE) and _troop.arrival_age >= _troop.ARRIVAL_HIDDEN_SEC \
		and _troop.arrival_age < _troop.ARRIVAL_HIDDEN_SEC + sheet.get_length(ARRIVE) \
		and _troop.is_entrance_undisturbed()

## Ladders move a troop straight up or down inside one column. Standing at the
## bottom or on top of one looks like standing anywhere else.
func _track_ladder() -> void:
	_on_ladder = false
	if _territory == null or not sheet.animations.has(LADDER):
		return
	# Walking across a ladder on the level isn't climbing it.
	if absf(_last_move.x) > 0.001 and absf(_last_move.y) < 0.001 and _walk_remaining > 0.0:
		return
	# A wide troop getting off one still has it under his other half.
	if not _is_centered_in_column() or (sheet.width_tiles > 1 and _step != &""):
		return
	var tile := _get_feet_tile()
	var in_ladder := _territory.has_ladder(tile)
	if fposmod(_troop.position.y, float(_territory.tile_size)) > 0.001:
		_on_ladder = in_ladder or _territory.has_ladder(tile + Vector2i.UP)
	else:
		_on_ladder = in_ladder and not _has_ground_below(_troop.position)

func _get_feet_tile() -> Vector2i:
	return _find_feet_tile(_troop.position)

## The tile his feet are in. A wide troop stands in two: the one with a ladder in it
## counts, or else the left one.
func _find_feet_tile(feet: Vector2) -> Vector2i:
	var tile := _territory.world_to_tile(feet - Vector2(_column_offset, 0.01))
	for column in range(sheet.width_tiles if sheet.width_tiles > 1 else 0):
		for row in [0, 1, -1]:
			if _territory.has_ladder(tile + Vector2i(column, row)):
				return tile + Vector2i(column, 0)
	return tile

func _has_ground_below(feet: Vector2) -> bool:
	var tile := _territory.world_to_tile(feet + Vector2(-_column_offset, 0.01))
	for column in range(sheet.width_tiles):
		if _territory.has_ground_at_tile(tile + Vector2i(column, 0)):
			return true
	return false

func _is_centered_in_column() -> bool:
	var tile := float(_territory.tile_size)
	var x: float = _troop.position.x - sheet.width_tiles * tile * 0.5
	return absf(x - roundf(x / tile) * tile) < 1.0

## Wide troops are drawn with the ladder under their left half.
func _is_ladder_on_right() -> bool:
	var feet := _get_ladder_feet()
	return _territory.tile_to_world_center(_find_feet_tile(feet)).x > feet.x

## Getting on or off at a ledge, but still drawn on the ladder.
func _is_on_ladder_step() -> bool:
	if _step == &"" or not _step_on_ladder:
		return false
	var ladder_x := _step_origin.x + (0.0 if _is_stepping_up() else _step_direction * _territory.tile_size)
	return absf(_get_ladder_step_spot().x - ladder_x) < 0.01

## Where he is on the ladder. While he gets on or off, his real position cuts across.
func _get_ladder_feet() -> Vector2:
	return _get_ladder_step_spot() if _is_on_ladder_step() else _troop.position

## On a ladder, at its foot or standing on top of it.
func _is_at_ladder() -> bool:
	if _territory == null:
		return false
	if _is_on_ladder_step():
		return true
	if not _is_centered_in_column():
		return false
	var tile := _get_feet_tile()
	return _on_ladder or _territory.has_ladder(tile) or _territory.has_ladder(tile + Vector2i.DOWN)

func _is_ladder_animation() -> bool:
	return animation in [LADDER, LADDER_TOP, LADDER_HIGH, LADDER_HURT] or _is_ladder_attack(animation)

func _is_ladder_attack(name: StringName) -> bool:
	return name in [LADDER_UP, LADDER_DOWN]

## Picks the frame for the height he is drawn at, one per pixel.
func _show_climb() -> void:
	_show_climb_at(Vector2(_troop.position.x, _troop.position.y + _ladder_shift))

func _show_climb_at(spot: Vector2) -> void:
	var tile := float(_territory.tile_size)
	var feet := spot.y
	var feet_tile := _find_feet_tile(spot)
	animation = LADDER
	if _territory.has_ladder(feet_tile):
		if not _territory.has_ladder(feet_tile + Vector2i.UP):
			animation = LADDER_TOP
		elif sheet.animations.has(LADDER_HIGH) and not _territory.has_ladder(feet_tile + Vector2i.UP * 2):
			animation = LADDER_HIGH
	var climbed := (feet_tile.y + 1) * tile - feet
	animation_time = (floorf(climbed + 0.01) + 0.5) / tile * sheet.get_length(animation)

## Getting off at a ledge, he climbs to the top of the ladder and walks across it.
## Getting on, he does the opposite. His real position cuts straight across.
func _show_ladder_step() -> void:
	var spot := _get_ladder_step_spot()
	if absf(spot.x - _step_origin.x) < 0.01 if _is_stepping_up() else spot.y > _step_origin.y + 0.01:
		_show_climb_at(spot)
		return
	animation = WALK
	animation_time = absf(spot.x - _step_origin.x) / WALK_LOOP_PX * sheet.get_length(WALK)

func _get_ladder_step_spot() -> Vector2:
	var tile := float(_territory.tile_size)
	if _is_stepping_up():
		return _step_origin + Vector2(
			_step_direction * tile * maxf(_step_progress - LADDER_STEP_SHARE, 0.0) / (1.0 - LADDER_STEP_SHARE),
			-_step_rise * minf(_step_progress / LADDER_STEP_SHARE, 1.0)
		)
	var across := 1.0 - LADDER_STEP_SHARE
	return _step_origin + Vector2(
		_step_direction * tile * minf(_step_progress / across, 1.0),
		_step_rise * maxf(_step_progress - across, 0.0) / LADDER_STEP_SHARE
	)

func _find_enemies() -> Array[Node2D]:
	var enemies: Array[Node2D] = []
	var game := get_tree().current_scene
	if game != null and "enemies" in game:
		# Clients see the enemy a moment late, so look slightly past its reach.
		enemies = game.enemies.find_all_in_range(_troop.team, _troop.position, _troop.attack_range + 4.0)
	return enemies

## Where an enemy's feet are drawn, apart from any room it makes for others.
func _get_drawn_feet(enemy: Node2D) -> Vector2:
	var other := enemy.get_node_or_null("Sprite") as TroopSprite
	return enemy.position + (other.get_ground_offset() if other != null else Vector2.ZERO)

func _make_room_to_fight() -> void:
	_holds_step_origin = false
	_fight_push_goal = 0.0
	var enemies := _find_enemies()
	if enemies.is_empty() or _territory == null or _step_on_ladder:
		return
	var enemy := enemies[0]
	if _step != &"":
		_holds_step_origin = _is_stepping_up() and _step_progress < CLIMB_ON_TOP \
			and (enemy.position.x - _troop.position.x) * _step_direction > 0.0
		return
	var other := enemy.get_node_or_null("Sprite") as TroopSprite
	if other == null or other._step == &"":
		return
	var gap := _get_drawn_feet(enemy) - _troop.position
	var apart: float = FIGHT_GAP + _troop.body_reach + enemy.body_reach
	if absf(gap.y) > 1.0 or absf(gap.x) >= apart:
		return
	var away: float = -_troop.get_facing()
	var push := minf(apart - gap.x * _troop.get_facing(), FIGHT_PUSH_MAX) * away
	# Only onto ground that is there, and not into a wall.
	var edge := _territory.world_to_tile(_troop.position + Vector2(push + away * (_column_offset + 7.0), -1.0))
	if _territory.has_ground_at_tile(edge + Vector2i.DOWN) and not _territory.has_ground_at_tile(edge):
		_fight_push_goal = push

## Aims up or down when the enemy is above or below on a ladder, or one block higher
## or lower. Halfway up a ladder he has nowhere to stand, so he fights from there.
func _choose_attack() -> StringName:
	_ladder_opponent = null
	if _territory == null:
		return ATTACK
	var enemies := _find_enemies()
	if sheet.animations.has(LADDER_UP) and _is_at_ladder():
		var feet := _get_ladder_feet()
		for enemy in enemies:
			var toward: Vector2 = enemy.position - feet
			if absf(toward.y) > absf(toward.x):
				_ladder_opponent = enemy
				return LADDER_UP if toward.y < 0.0 else LADDER_DOWN
		if _on_ladder or _is_on_ladder_step():
			return LADDER_DOWN if not enemies.is_empty() and enemies[0].position.y > feet.y else LADDER_UP
	if enemies.is_empty() or not sheet.animations.has(ATTACK_UP):
		return ATTACK
	var rise: float = _troop.position.y + get_ground_offset().y - _get_drawn_feet(enemies[0]).y
	if absf(rise) < _territory.tile_size * 0.4:
		return ATTACK
	return ATTACK_UP if rise > 0.0 else ATTACK_DOWN

## How far to move the picture so both boots rest on a rung, clear of the enemy.
func _get_ladder_shift_goal() -> float:
	if not _is_ladder_attack(_attack_animation) or _territory == null:
		return 0.0
	var feet := _get_ladder_feet().y
	var column := _find_feet_tile(_get_ladder_feet())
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
			var is_lower := _attack_animation == LADDER_UP
			var gap: float = (_troop if is_lower else _ladder_opponent).unit_height + LADDER_HEADROOM
			var lower := minf(_snap_to_rung(middle + gap * 0.5), lowest)
			goal = lower if is_lower else _snap_to_rung(lower - gap)
	return clampf(goal, highest, lowest) - feet

func _snap_to_rung(feet: float) -> float:
	return roundf((feet - RUNG_FEET) / RUNG_SPACING) * RUNG_SPACING + RUNG_FEET

## Where to draw the feet, relative to the troop's real position.
func _get_draw_offset() -> Vector2:
	var on_step := _step != &"" and _step_on_ladder and not _attacking and not animation in [HURT, LADDER_HURT]
	if animation in [LADDER, LADDER_TOP, LADDER_HIGH]:
		var tile := float(_territory.tile_size)
		var spot := _get_ladder_step_spot() if on_step else _troop.position + Vector2(0.0, _ladder_shift)
		spot.y = ceilf((spot.y - 0.01) / tile) * tile
		return spot - _troop.position + sheet.get_step_offset(animation, sheet.get_frame(animation, animation_time))
	if on_step and animation == WALK:
		return _get_ladder_step_spot() - _troop.position
	if _is_ladder_animation():
		var fight: Vector2 = _get_ladder_feet() - _troop.position + Vector2(0.0, _ladder_shift) \
			+ sheet.get_step_offset(animation, sheet.get_frame(animation, animation_time))
		if animation == LADDER_HURT:
			fight.x += roundf(_troop.hit_push * (1.0 - animation_time / sheet.get_length(LADDER_HURT)))
		return fight.round()
	if animation in [CLIMB, ROLL, CLIMB_TWO, ROLL_TWO]:
		var drawn := sheet.get_step_offset(animation, sheet.get_frame(animation, animation_time))
		return _step_origin + Vector2(drawn.x * _step_direction, drawn.y) - _troop.position
	if _knock_phase != _troop.KnockPhase.NONE:
		return _get_knocked_offset()
	var ground := get_ground_offset()
	if _finale_time >= 0.0:
		ground.y += _finale_drop
		if _on_ladder:
			ground.y = _snap_to_rung(_troop.position.y) - _troop.position.y
	if sheet.width_tiles > 1:
		ground.x += roundf(_get_footing(_troop.position + ground) + _wall_step)
	elif ground == Vector2.ZERO and animation != ATTACK_UP:
		ground.x = _get_wall_offset()
	ground.x += roundf(_fight_push)
	if animation == HURT:
		# Knocked back at once, then eased home in whole pixels.
		ground.x += roundf(_troop.hit_push * (1.0 - animation_time / sheet.get_length(HURT)))
	elif animation in [ATTACK_UP, ATTACK_DOWN, CHEER, ARRIVE]:
		var drawn := sheet.get_step_offset(animation, sheet.get_frame(animation, animation_time))
		ground += Vector2(drawn.x * _troop.get_facing(), drawn.y)
	return ground

## Through the air in an arc, then flat on the ground and out of any wall beside him.
func _get_knocked_offset() -> Vector2:
	if animation == KNOCKED:
		var flown := minf(1.0, animation_time / sheet.get_length(KNOCKED))
		return Vector2(0.0, _finale_drop - roundf(KNOCK_ARC * 4.0 * flown * (1.0 - flown)))
	var ahead: int = _troop.get_facing()
	var tile := _get_feet_tile()
	var shift := 0.0
	if animation != GET_UP and _territory.has_ground_at_tile(tile - Vector2i(ahead, 0)):
		shift += LYING_REACH_BACK * ahead
	if animation != GET_UP and _territory.has_ground_at_tile(tile + Vector2i(ahead, 0)):
		shift -= LYING_REACH_AHEAD * ahead
	return Vector2(shift, _finale_drop)

## A troop that stops partway through a step to fight is really inside the
## block's corner. This moves its picture to the nearer of the two tiles.
func get_ground_offset() -> Vector2:
	if _step == &"":
		return Vector2.ZERO
	var spot := _step_origin
	if _step_progress >= 0.5 and not _holds_step_origin:
		spot += Vector2(_step_direction * _territory.tile_size, -_step_rise if _is_stepping_up() else _step_rise)
	return spot - _troop.position

## Near a drop a wide troop is really half over it. This moves the picture back onto the
## ground, further the closer its middle is to the edge.
func _get_footing(feet: Vector2) -> float:
	if sheet.width_tiles == 1 or _territory == null or _on_ladder:
		return 0.0
	var tile := float(_territory.tile_size)
	var row := roundi(feet.y / tile)
	if absf(feet.y - row * tile) > 0.01:
		return 0.0
	var left := floori((feet.x - 0.01) / tile)
	var right := floori((feet.x + 0.01) / tile)
	var shift := 0.0
	if _is_floor(left, row) and _is_floor(right, row):
		if not _is_floor(right + 1, row):
			shift -= 1.0 - ((right + 1) * tile - feet.x) / tile
		if not _is_floor(left - 1, row):
			shift += 1.0 - (feet.x - left * tile) / tile
	elif _is_floor(left, row):
		shift = -1.0
	elif _is_floor(right, row):
		shift = 1.0
	# Not into a wall behind him.
	if shift != 0.0 and _is_wall(floori((feet.x + signf(shift) * (tile + 0.01)) / tile), row):
		return 0.0
	return shift * FOOTING_SHIFT

func _is_floor(column: int, row: int) -> bool:
	return _territory.has_ground_at_tile(Vector2i(column, row)) or _territory.has_ladder(Vector2i(column, row))

## Whether anything beside a wide troop standing on `row` is in its way.
func _is_wall(column: int, row: int) -> bool:
	for up in range(1, _troop._troop_occupancy_height_tiles + 1):
		if _territory.has_ground_at_tile(Vector2i(column, row - up)):
			return true
	return false

## Standing still in front of a wall, a wide troop makes room for its weapon.
func _track_wall(delta: float) -> void:
	if sheet.width_tiles == 1 or _territory == null:
		return
	var goal := 0.0
	if _walk_remaining <= 0.0 and _step == &"" and not _on_ladder and _get_footing(_troop.position) == 0.0:
		var tile := float(_territory.tile_size)
		var row := roundi(_troop.position.y / tile)
		var ahead: int = _troop.get_facing()
		var front := floori((_troop.position.x + ahead * (tile + 1.0)) / tile)
		var back := floori((_troop.position.x - ahead * (tile + 1.0)) / tile)
		if _is_wall(front, row) and not _is_wall(back, row) and _is_floor(back, row):
			goal = -WALL_STEP_BACK * ahead
	_wall_step = move_toward(_wall_step, goal, WALL_STEP_SPEED * delta)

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

## How long a troop's own attack can't be hidden by a hit. A heavy blow shows from the
## start of its windup until he has recovered.
func _get_strike_sec() -> float:
	if _troop.blow_windup <= 0.0:
		return STRIKE_SEC
	var on_ladder := _is_ladder_attack(_attack_animation)
	return _troop.blow_windup + (_troop.ladder_blow_recovery if on_ladder else _troop.blow_recovery)

func _is_attack_over() -> bool:
	if _attack_time < _troop.blow_windup and _troop.current_status != _troop.TroopStatus.ENGAGING_ENEMY:
		return true # Called off before it landed.
	if _attack_time < maxf(FOLLOW_THROUGH_SEC, _get_strike_sec()):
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

func _is_flipped() -> bool:
	if not _is_ladder_animation():
		return _troop.get_facing() < 0
	# On a ladder his back is to us, so turning around would only swap his hands.
	if sheet.width_tiles > 1:
		return _is_ladder_on_right()
	return _troop.team == GameState.Team.RIGHT

func _show_frame() -> void:
	flip_h = _is_flipped()
	var next_frame := sheet.get_frame(animation, animation_time)
	if next_frame == _shown_frame and _troop.team == _shown_team:
		return
	_shown_frame = next_frame
	_shown_team = _troop.team
	region_rect = sheet.get_region(next_frame, _shown_team)
