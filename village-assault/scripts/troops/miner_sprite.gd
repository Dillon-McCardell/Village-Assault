class_name MinerSprite
extends TroopSprite

## A Miner's animations on top of what every troop does: digging in eight directions,
## placing ladders, carrying gold and asking for attention. All of it comes from his job
## and runtime state, which both peers have. Like TroopSprite, it never affects gameplay.

const DIG := &"dig"
const DIG_UP := &"dig_up"
## The same with walls on both sides, where his pickaxe has to stay above his hat.
const DIG_UP_SHAFT := &"dig_up_shaft"
const DIG_DOWN := &"dig_down"
const DIG_UP_SIDE := &"dig_up_side"
const DIG_DOWN_SIDE := &"dig_down_side"
## Beside him while he hangs on a ladder, which takes both boots off the ground.
const DIG_LADDER := &"dig_ladder"
## Holding up the next piece of ladder, and setting it down.
const PLACE_READY := &"place_ready"
const PLACE := &"place"
## Gold is in the way of his job. He jumps, or only hops where the ceiling is low.
const CALL := &"call"
const CALL_LOW := &"call_low"
const BLOCKED := &"blocked"

## These lean away from the tile. With a wall behind him he moves this much closer.
const DIG_LEAN: Dictionary = {DIG: 3.0, DIG_UP: 4.0, DIG_DOWN: 4.0, DIG_UP_SIDE: 3.0, DIG_DOWN_SIDE: 3.0}
## Where the attention mark goes: behind him, its lowest pixel this far above his feet.
const MARK_BEHIND: float = 15.0
const MARK_ABOVE: float = 22.0
const MARK_ABOVE_LOW: float = 17.0
const MARK_SIZE := Vector2(16, 16)
## The mark grows when the player zooms out this far, so it stays easy to spot.
const MARK_DOUBLE_ZOOM: float = 0.75

## The same animations with a sack of gold on his back.
@export var loaded_sheet: TroopSheet

var _empty_sheet: TroopSheet
var _is_loaded: bool = false
var _seen_ladders: int = -1
var _placing_sec: float = 0.0

@onready var _mark: Sprite2D = _troop.get_node("Mark")

func _ready() -> void:
	_empty_sheet = sheet
	super._ready()

func advance(delta: float) -> void:
	var state: Dictionary = _troop.get_runtime_snapshot_view()
	_carry(bool(state["cargo_full"]))
	_placing_sec -= delta
	var ladders: int = state["ladders_built"]
	if _seen_ladders >= 0 and ladders != _seen_ladders:
		_placing_sec = sheet.get_length(PLACE)
	_seen_ladders = ladders
	# Arriving at the next tile, he picks up the swing where the last hit left it.
	if _is_mining() and not _attacking and _attack_time < sheet.get_length(DIG) and _seen_attacks > 0:
		_attacking = true
		_attack_animation = _choose_attack()
	super.advance(delta)
	_show_mark()

func _is_mining() -> bool:
	return _troop.current_status in [_troop.TroopStatus.MINING, _troop.TroopStatus.HARVESTING_ORE]

func _carry(loaded: bool) -> void:
	if loaded == _is_loaded:
		return
	_is_loaded = loaded
	sheet = loaded_sheet if loaded else _empty_sheet
	texture = sheet.texture
	_shown_frame = -1
	if not loaded:
		var effects := get_tree().current_scene.get_node_or_null("DigEffects") as DigEffects
		if effects != null:
			effects.leave_sack(_troop.position, _troop.team)

func _choose_attack() -> StringName:
	if _troop.current_status == _troop.TroopStatus.ENGAGING_ENEMY:
		return super._choose_attack()
	var strike: Vector2i = _troop.get_runtime_snapshot_view()["strike"]
	if strike.x == 0:
		if strike.y > 0:
			return DIG_DOWN
		return DIG_UP_SHAFT if _has_wall(-1) and _has_wall(1) else DIG_UP
	if strike.y != 0:
		return DIG_UP_SIDE if strike.y < 0 else DIG_DOWN_SIDE
	return DIG_LADDER if _on_ladder else DIG

func _is_digging() -> bool:
	return _is_swing(animation)

func _is_swing(name: StringName) -> bool:
	return name in DIG_LEAN or name in [DIG_LADDER, DIG_UP_SHAFT]

func _has_wall(side: int) -> bool:
	return _territory != null and _territory.has_ground_at_tile(_get_feet_tile() + Vector2i(side, 0))

func _is_attack_over() -> bool:
	if _is_swing(_attack_animation):
		# Falling out of the hole he dug cuts his swing short.
		if _is_dropping():
			return true
		if _is_mining() and GameState.is_match_active():
			return _attack_time > sheet.get_length(_attack_animation) + ATTACK_HOLD_SEC
		return _attack_time >= FOLLOW_THROUGH_SEC
	return super._is_attack_over()

func _get_task_animation() -> StringName:
	if _is_dropping() or _finale_time >= 0.0:
		return &""
	if _placing_sec > 0.0:
		return PLACE
	var state: Dictionary = _troop.get_runtime_snapshot_view()
	if state["waits_to_build"]:
		return PLACE_READY
	if _on_ladder or _walk_remaining > 0.0:
		return &""
	if _troop.needs_attention():
		return CALL if _has_headroom() else CALL_LOW
	return BLOCKED if _troop.is_blocked() else &""

func _has_headroom() -> bool:
	return _territory != null and not _territory.has_ground_at_tile(_get_feet_tile() + Vector2i.UP)

func _track_step(delta: float) -> void:
	if not _troop.has_job():
		super._track_step(delta)
		return
	if _territory == null:
		_territory = _troop.get("_territory_manager") as TerritoryManager
		if _territory == null:
			return
	if _step == &"" and _walk_remaining > 0.0:
		_start_step()
	if _step == &"":
		return
	var tile := float(_territory.tile_size)
	var across: float = absf(_troop.position.x - _step_origin.x)
	var along: float = absf(_troop.position.y - _step_origin.y)
	var is_up := _step == CLIMB
	var first := along if is_up else across
	var second := across if is_up else along
	_step_progress = (first + second) / (tile * 2.0)
	# Anywhere else, he turned around or was given something else to do.
	var strayed := first > tile + 0.01 or second > tile + 0.01 or (second > 0.01 and first < tile - 0.01)
	if strayed or _step_progress > 0.999 or (_step_progress < 0.001 and _walk_remaining <= 0.0):
		_step = &""

## A step starts by rising where there is no ladder, or by walking out over a drop of one.
func _start_step() -> void:
	var tile := float(_territory.tile_size)
	var spot: Vector2 = _troop.position
	var column := floorf(spot.x / tile) * tile + tile * 0.5
	if _last_move.y < -0.001 and absf(spot.x - column) < 0.01:
		var feet := _get_feet_tile()
		if _territory.has_ladder(feet) or _territory.has_ladder(feet + Vector2i.DOWN) or _is_grounded():
			return
		_step = CLIMB
		_step_origin = Vector2(column, ceilf(spot.y / tile) * tile)
		_step_direction = _troop.get_facing()
	elif absf(_last_move.x) > 0.001 and absf(_last_move.y) < 0.001:
		var direction := signf(_last_move.x)
		var start := column if (spot.x - column) * direction > 0.0 else column - direction * tile
		var ahead := _territory.world_to_tile(Vector2(start + direction * tile, spot.y + 0.01))
		if absf(spot.x - start) >= tile or _territory.has_ground_at_tile(ahead) or _territory.has_ladder(ahead) \
				or not _territory.has_ground_at_tile(ahead + Vector2i.DOWN) \
				or not _territory.has_ground_at_tile(ahead - Vector2i(int(direction), 0)):
			return
		_step = ROLL
		_step_origin = Vector2(start, spot.y)
		_step_direction = direction
	else:
		return
	_step_rise = tile
	_step_on_ladder = false

## The second half of a step down looks like a fall, but isn't one.
func _track_fall(moved: bool, delta: float) -> bool:
	if _step != &"" and _troop.has_job():
		_falling = false
		_fall_lag = 0.0
		return false
	return super._track_fall(moved, delta)

## Digging poses are drawn from the middle of his tile, leaning back where there is room.
func _get_wall_offset() -> float:
	if not _is_digging():
		return super._get_wall_offset()
	var ahead: int = _troop.get_facing()
	return DIG_LEAN.get(animation, 0.0) * ahead if _has_wall(-ahead) else 0.0

## Only for his own player, and above the fog.
func _show_mark() -> void:
	_mark.visible = _troop.needs_attention() and _troop.team == GameState.local_team and visible
	if not _mark.visible:
		return
	var zoom := get_viewport().get_canvas_transform().get_scale().x
	_mark.scale = Vector2.ONE * (2.0 if zoom < MARK_DOUBLE_ZOOM else 1.0)
	var above := MARK_ABOVE if _has_headroom() else MARK_ABOVE_LOW
	_mark.position = Vector2(-MARK_BEHIND * _troop.get_facing(), -above) + _troop.get_drawn_crowd_offset()
	_mark.offset = Vector2(-MARK_SIZE.x * 0.5, -MARK_SIZE.y)
