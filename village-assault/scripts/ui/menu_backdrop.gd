extends Control

## Menu background: the game's sky over a strip of real terrain tiles.

const TERRAIN_TILES: Texture2D = preload("res://assets/terrain/terrain_tiles.png")
const SKY := Color8(79, 143, 202)
const TILE: int = 16
const TILE_SCALE: int = 3
## Atlas rows: grass, topsoil, deep soil, red clay, stone (see terrain README).
const STRATA: Array[int] = [1, 0, 0, 4, 5, 7]

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	resized.connect(queue_redraw)

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), SKY)
	var cell := float(TILE * TILE_SCALE)
	var top := size.y - cell * STRATA.size()
	for row in range(STRATA.size()):
		for column in range(ceili(size.x / cell)):
			var variant := (column * 7 + row * 3) % 4
			draw_texture_rect_region(
				TERRAIN_TILES,
				Rect2(column * cell, top + row * cell, cell, cell),
				Rect2(variant * TILE, STRATA[row] * TILE, TILE, TILE)
			)
