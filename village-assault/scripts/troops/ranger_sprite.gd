class_name RangerSprite
extends TroopSprite

## A Ranger's animations on top of what every troop does: shooting at six angles, on the
## ground and from a ladder. The angle comes from her last shot, which both peers have.
## Like TroopSprite, it never affects gameplay.

class Shot:
	## The steepest launch this is drawn for, in degrees. Up is negative.
	var above: float
	var ground: StringName
	var ladder: StringName
	## The point of the arrow at full draw, from her feet, facing right.
	var ground_point: Vector2
	var ladder_point: Vector2

	func _init(steepest: float, suffix: String, on_ground: Vector2, on_ladder: Vector2) -> void:
		above = steepest
		ground = StringName("attack" + suffix)
		ladder = StringName("ladder_shot" + suffix)
		ground_point = on_ground
		ladder_point = on_ladder

## On a ladder she leans out this far. With a wall there she stays over the ladder.
const LADDER_LEAN: float = 5.0
## Standing still in front of a wall, she leaves this much room for her bow.
const BOW_CLEARANCE: float = 18.0

## From straight up to straight down. The points are printed by tools/art/draw_ranger.lua.
## At long range even a flat shot starts 21 degrees up, so that still counts as level.
static var _shots: Array[Shot] = [
	Shot.new(-INF, "_lob", Vector2(8, -25), Vector2(13, -24)),
	Shot.new(-73.0, "_steep", Vector2(8, -21), Vector2(15, -23)),
	Shot.new(-50.0, "_up", Vector2(13, -17), Vector2(20, -19)),
	Shot.new(-24.0, "", Vector2(15, -12), Vector2(22, -12)),
	Shot.new(14.0, "_down", Vector2(16, -5), Vector2(20, -5)),
	Shot.new(39.0, "_low", Vector2(13, -1), Vector2(17, -1)),
]

static func get_shots() -> Array[Shot]:
	return _shots

## The drawn shot for an arrow launched at `degrees`, however far left or right.
static func find_shot(degrees: float) -> Shot:
	var found := _shots[0]
	for shot in _shots:
		if degrees >= shot.above:
			found = shot
	return found

## Where the point of an arrow launched at `velocity` is drawn when she lets go.
func get_arrow_point(velocity: Vector2) -> Vector2:
	var shot := find_shot(_troop.get_aim_degrees(velocity))
	var is_on_ladder := _is_shooting_from_ladder()
	var point := shot.ladder_point if is_on_ladder else shot.ground_point
	if is_on_ladder and _has_wall_ahead():
		point.x -= LADDER_LEAN
	return _troop.position + position + Vector2(point.x * _troop.get_facing(), point.y)

func _choose_attack() -> StringName:
	var shot := find_shot(_troop.aim_degrees)
	return shot.ladder if _is_shooting_from_ladder() else shot.ground

func _is_shooting_from_ladder() -> bool:
	return _territory != null and (_on_ladder or _is_on_ladder_step())

func _is_ladder_attack(name: StringName) -> bool:
	return name.begins_with("ladder_shot")

func _has_wall_ahead() -> bool:
	var feet := _find_feet_tile(_get_ladder_feet() + Vector2(0.0, _ladder_shift))
	for up in range(_troop._troop_occupancy_height_tiles):
		if _territory.has_ground_at_tile(feet + Vector2i(_troop.get_facing(), -up)):
			return true
	return false

## She is drawn shorter than she counts as, and doesn't stretch on a ladder.
func _get_ladder_bar_y() -> float:
	return _get_bar_y()

func _get_draw_offset() -> Vector2:
	var drawn := super._get_draw_offset()
	if _is_ladder_attack(animation) and _has_wall_ahead():
		drawn.x -= LADDER_LEAN * _troop.get_facing()
	return drawn

## Shooting from a ladder she faces her target instead of the rungs.
func _is_flipped() -> bool:
	return _troop.get_facing() < 0 if _is_ladder_attack(animation) else super._is_flipped()

func _get_wall_offset() -> float:
	var shift := super._get_wall_offset()
	if shift == 0.0 or _walk_remaining > 0.0:
		return shift
	var ahead: int = _troop.get_facing()
	var further := shift - (BOW_CLEARANCE - WALL_CLEARANCE) * ahead
	var behind := _territory.world_to_tile(_troop.position + Vector2(further - 8.0 * ahead, 1.0))
	return further if _territory.has_ground_at_tile(behind) else shift
