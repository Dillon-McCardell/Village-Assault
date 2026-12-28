class_name SummonSmoke
extends Node2D

## The puff of magic every troop bought from the shop arrives in. Each peer plays
## it when a new troop first appears there (see arrival_age in test_unit.gd). It is
## only a picture: the troop inside can already fight and take orders.

const FRAME_SIZE := Vector2i(72, 80)
const FOOT := Vector2i(36, 76)
const FRAME_COUNT: int = 16
const FRAME_SEC: float = 0.06
const LENGTH_SEC: float = FRAME_COUNT * FRAME_SEC

## Drawn by tools/art/draw_summon_smoke.lua: small then large, with rows for behind
## and in front of a blue troop, then a red one.
@export var texture: Texture2D

class Puff:
	var troop: Node2D
	var feet: Vector2
	var team: int
	var large: bool
	var age: float

var _puffs: Array[Puff] = []

@onready var _game: Node = get_parent()
## Drawn behind the troop, while this node is drawn in front.
@onready var _back: Node2D = $Back

func _ready() -> void:
	_back.draw.connect(_draw_layer.bind(_back, 0))

func get_count() -> int:
	return _puffs.size()

func play(troop: Node2D) -> void:
	var puff := Puff.new()
	puff.troop = troop
	puff.team = troop.get_team()
	puff.large = maxi(troop._troop_occupancy_width_tiles, troop._troop_occupancy_height_tiles) > 1
	puff.age = troop.arrival_age
	puff.feet = troop.position + troop.get_drawn_crowd_offset()
	_puffs.append(puff)

func _process(delta: float) -> void:
	if _puffs.is_empty():
		return
	for index in range(_puffs.size() - 1, -1, -1):
		var puff := _puffs[index]
		puff.age += delta
		if puff.age >= LENGTH_SEC:
			_puffs.remove_at(index)
		elif is_instance_valid(puff.troop) and puff.troop.is_hidden_by_smoke():
			puff.feet = puff.troop.position + puff.troop.get_drawn_crowd_offset()
	queue_redraw()
	_back.queue_redraw()

func _draw() -> void:
	_draw_layer(self, 1)

func _draw_layer(canvas: Node2D, layer: int) -> void:
	for puff in _puffs:
		var alpha: float = _game.team_vision.get_alpha_at(puff.feet - Vector2(0.0, 8.0), puff.team)
		if alpha <= 0.0:
			continue
		var column := clampi(int(puff.age / FRAME_SEC), 0, FRAME_COUNT - 1) + (FRAME_COUNT if puff.large else 0)
		var row := layer + (2 if puff.team == GameState.Team.RIGHT else 0)
		canvas.draw_texture_rect_region(
			texture,
			Rect2(puff.feet.round() - Vector2(FOOT), FRAME_SIZE),
			Rect2(Vector2i(column, row) * FRAME_SIZE, FRAME_SIZE),
			Color(1.0, 1.0, 1.0, alpha)
		)
