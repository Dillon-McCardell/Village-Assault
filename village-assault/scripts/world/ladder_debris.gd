class_name LadderDebris
extends Node2D

## Draws ladders falling apart. Every peer starts it when it hears that ladders
## fell. It is only a picture, and sits below the fog like the ladders did.

const LIFE_SEC: float = 0.75
const FADE_SEC: float = 0.25
const GRAVITY: float = 420.0
const MAX_LADDERS: int = 128
## Both rails in halves, and both rungs, as cut from the 16x16 ladder tile.
const PIECES: Array[Rect2] = [
	Rect2(0, 0, 5, 8), Rect2(0, 8, 5, 8), Rect2(11, 0, 5, 8), Rect2(11, 8, 5, 8),
	Rect2(4, 1, 8, 5), Rect2(4, 9, 8, 5),
]

## Ladder tile to seconds since it fell.
var _fallen: Dictionary = {}

func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	(get_parent().get_node("TerritoryManager") as TerritoryManager).ladders_fell.connect(_on_ladders_fell)

func get_count() -> int:
	return _fallen.size()

func _on_ladders_fell(tiles: Array[Vector2i]) -> void:
	for tile in tiles:
		if _fallen.size() < MAX_LADDERS:
			_fallen[tile] = 0.0
	queue_redraw()

func _process(delta: float) -> void:
	if _fallen.is_empty():
		return
	for tile: Vector2i in _fallen.keys():
		_fallen[tile] += delta
		if _fallen[tile] >= LIFE_SEC:
			_fallen.erase(tile)
	queue_redraw()

func _draw() -> void:
	for tile: Vector2i in _fallen:
		var elapsed: float = _fallen[tile]
		var color := Color(1, 1, 1, clampf((LIFE_SEC - elapsed) / FADE_SEC, 0.0, 1.0))
		for index in range(PIECES.size()):
			var piece := PIECES[index]
			# Scattered by tile, so a tall ladder doesn't fall in step.
			var scatter := float(posmod(hash(tile * 7 + Vector2i(index, 0)), 100)) / 100.0
			var center := piece.get_center()
			var velocity := Vector2((center.x - 8.0) * 5.0 + (scatter - 0.5) * 30.0, -45.0 * scatter)
			var place := Vector2(tile * 16) + center + velocity * elapsed
			place.y += 0.5 * GRAVITY * elapsed * elapsed
			# Quarter-of-a-right-angle steps keep the pixels chunky.
			var turn := snappedf((scatter - 0.5) * 9.0 * elapsed, PI / 8.0)
			draw_set_transform(place.round(), turn)
			draw_texture_rect_region(
				TerritoryManager.LADDER_TEXTURE, Rect2(-piece.size * 0.5, piece.size), piece, color
			)
	draw_set_transform(Vector2.ZERO)
