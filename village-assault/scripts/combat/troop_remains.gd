class_name TroopRemains
extends Node2D

## Plays death animations after the troops themselves are gone. The host reports
## each death; every peer draws it. Remains are pictures only: they block
## nothing, can't be targeted and aren't counted as units.

## Sheets that may appear here. Peers refer to them by index.
@export var sheets: Array[TroopSheet] = []
@export_range(1, 512) var max_remains: int = 64
@export_range(0.0, 5.0, 0.05) var fade_sec: float = 0.35
## How fast someone killed on a ladder or in mid-air drops, in px/s².
@export_range(0.0, 2000.0, 10.0) var fall_gravity: float = 700.0

const DEATH := &"death"

class Remains:
	var sheet: TroopSheet
	var team: int
	var feet: Vector2
	var facing: int
	var elapsed: float
	var floor_y: float
	var fall_speed: float

var _remains: Array[Remains] = []

@onready var _game: Node = get_parent()

func get_count() -> int:
	return _remains.size()

## Host-only. Troops without a sheet still vanish at once, as before.
func leave(troop: Node2D) -> void:
	var sprite := troop.get_node_or_null("Sprite") as TroopSprite
	if sprite == null:
		return
	var index := sheets.find(sprite.sheet)
	if index < 0:
		push_warning("TroopRemains: %s is missing from sheets" % sprite.sheet.resource_path)
		return
	var feet: Vector2 = troop.position + sprite.get_ground_offset() + troop.get_drawn_crowd_offset()
	_add(index, troop.get_team(), feet, troop.get_facing())
	if multiplayer.multiplayer_peer != null and multiplayer.is_server() and not multiplayer.get_peers().is_empty():
		_receive_death.rpc(index, troop.get_team(), feet, troop.get_facing())

@rpc("authority", "reliable")
func _receive_death(index: int, team: int, feet: Vector2, facing: int) -> void:
	_add(index, team, feet, facing)

func _add(index: int, team: int, feet: Vector2, facing: int) -> void:
	if index < 0 or index >= sheets.size():
		return
	if _remains.size() >= max_remains:
		_remains.pop_front()
	var remains := Remains.new()
	remains.sheet = sheets[index]
	remains.team = team
	remains.feet = feet
	remains.facing = facing
	remains.floor_y = _find_floor(feet, sheets[index].width_tiles)
	_remains.append(remains)
	queue_redraw()

## Height of the ground below any part of the troop, or of the feet if there is none.
func _find_floor(feet: Vector2, width_tiles: int) -> float:
	var territory: TerritoryManager = _game.territory_manager
	var tile := territory.world_to_tile(feet - Vector2((width_tiles - 1) * territory.tile_size * 0.5, 0.01))
	# In a crowd the feet may be drawn slightly into the ground. They stay there.
	for y in range(maxi(tile.y, 0), territory.grid_height):
		for x in range(tile.x, tile.x + width_tiles):
			if territory.has_ground_at_tile(Vector2i(x, y)):
				return maxf(feet.y, float(y * territory.tile_size))
	return feet.y

func _process(delta: float) -> void:
	if _remains.is_empty():
		return
	for index in range(_remains.size() - 1, -1, -1):
		var remains := _remains[index]
		remains.elapsed += delta
		if remains.feet.y < remains.floor_y:
			remains.fall_speed += fall_gravity * delta
			remains.feet.y = minf(remains.feet.y + remains.fall_speed * delta, remains.floor_y)
		if remains.elapsed >= remains.sheet.get_length(DEATH) + fade_sec:
			_remains.remove_at(index)
	queue_redraw()

func _draw() -> void:
	for remains in _remains:
		var sheet := remains.sheet
		var fade := (remains.elapsed - sheet.get_length(DEATH)) / maxf(fade_sec, 0.001)
		var alpha: float = clampf(1.0 - fade, 0.0, 1.0) * _game.team_vision.get_alpha_at(remains.feet - Vector2(0.0, 8.0), remains.team)
		if alpha <= 0.0:
			continue
		draw_set_transform(remains.feet, 0.0, Vector2(remains.facing, 1.0))
		draw_texture_rect_region(
			sheet.texture,
			Rect2(-Vector2(sheet.foot), sheet.frame_size),
			sheet.get_region(sheet.get_frame(DEATH, remains.elapsed), remains.team),
			Color(1.0, 1.0, 1.0, alpha)
		)
	draw_set_transform(Vector2.ZERO)
