class_name MiningOverlay
extends Node2D

## The marks over the ground for mining orders: tiles being marked, tiles nobody can
## reach, the jobs Miners already have, and the numbered queue of ore. Each player's own
## screen only. MiningSelection decides what to show.

## Columns of the generated mask picture.
enum Mask { DRAFT, INVALID, ASSIGNED }

const TILE_SOURCE: int = 1
const DRAFT_ALPHA: float = 1.0
## Every job is marked in one color. The tiles of selected Miners stand out from the rest.
const JOB_COLOR: Color = Color(1.0, 0.82, 0.36)
const SELECTED_JOB_ALPHA: float = 1.0
const OTHER_JOB_ALPHA: float = 0.4
const INVALID_COLOR: Color = Color(1.0, 0.23, 0.23)
const QUEUE_COLOR: Color = Color(1.0, 0.86, 0.3, 1.0)
const QUEUE_FONT_SIZE: int = 12
const DRAFT_LAYER: int = TerritoryManager.MINING_DRAFT_LAYER
const INVALID_LAYER: int = TerritoryManager.MINING_INVALID_LAYER
const OTHER_JOBS_LAYER: int = TerritoryManager.MINING_OTHER_JOBS_LAYER
const SELECTED_JOBS_LAYER: int = TerritoryManager.MINING_SELECTED_JOBS_LAYER

## Goes up with every change, so MiningSelection can tell when its marks were cleared.
var revision: int = 0
var queue: Array[Vector2i] = []
var _territory: TerritoryManager
var _tile_map: TileMap

func _init(territory: TerritoryManager) -> void:
	name = "MiningOverlay"
	_territory = territory
	_tile_map = territory.tile_map
	z_as_relative = false
	z_index = TerritoryManager.HARVEST_QUEUE_Z_INDEX
	if not _tile_map.tile_set.has_source(TILE_SOURCE):
		_tile_map.tile_set.add_source(_create_mask_source(), TILE_SOURCE)
	for layer in range(DRAFT_LAYER, SELECTED_JOBS_LAYER + 1):
		_tile_map.set_layer_z_index(layer, TerritoryManager.MINING_OVERLAY_Z_INDEX + layer - DRAFT_LAYER)

func clear() -> void:
	revision += 1
	for layer in range(DRAFT_LAYER, SELECTED_JOBS_LAYER + 1):
		_tile_map.clear_layer(layer)
	queue.clear()
	queue_redraw()

func show_draft(tiles: Dictionary) -> void:
	_fill(DRAFT_LAYER, tiles, Color(JOB_COLOR, DRAFT_ALPHA), Mask.DRAFT)

func show_invalid(tiles: Dictionary) -> void:
	_fill(INVALID_LAYER, tiles, INVALID_COLOR, Mask.INVALID)

## The tiles Miners were given: of the selected ones, and of everyone else.
func show_jobs(selected: Dictionary, others: Dictionary) -> void:
	_fill(OTHER_JOBS_LAYER, others, Color(JOB_COLOR, OTHER_JOB_ALPHA), Mask.ASSIGNED)
	_fill(SELECTED_JOBS_LAYER, selected, Color(JOB_COLOR, SELECTED_JOB_ALPHA), Mask.ASSIGNED)

## Numbers `tiles` in the order they will be harvested.
func show_queue(tiles: Array) -> void:
	revision += 1
	queue.assign(tiles)
	queue_redraw()

func _fill(layer: int, tiles: Dictionary, color: Color, mask: Mask) -> void:
	revision += 1
	_tile_map.clear_layer(layer)
	_tile_map.set_layer_modulate(layer, color)
	for tile: Vector2i in tiles:
		# Marks on a hidden cave stay, or the gap would show where it is.
		if _territory.has_ground_at_tile(tile) or _territory.is_dig_selectable_tile(tile, GameState.local_team):
			_tile_map.set_cell(layer, tile, TILE_SOURCE, Vector2i(mask, 0))

func _draw() -> void:
	var tile_size := _territory.tile_size
	var font := ThemeDB.fallback_font
	for i in range(queue.size()):
		var rect := Rect2(Vector2(queue[i] * tile_size), Vector2(tile_size, tile_size))
		draw_rect(rect.grow(-0.5), QUEUE_COLOR, false, 1.0)
		var baseline := _territory.tile_to_world_center(queue[i]) + Vector2(-tile_size * 0.5, QUEUE_FONT_SIZE * 0.35)
		var number := str(i + 1)
		draw_string_outline(
			font, baseline, number, HORIZONTAL_ALIGNMENT_CENTER, tile_size, QUEUE_FONT_SIZE, 3, Color.BLACK
		)
		draw_string(font, baseline, number, HORIZONTAL_ALIGNMENT_CENTER, tile_size, QUEUE_FONT_SIZE, Color.WHITE)

func _create_mask_source() -> TileSetAtlasSource:
	# White masks pick up their color from the layer. Keep the border
	# opaque even on unexplored black tiles, with terrain visible through the fill.
	var size := TerrainTiles.TEXTURE_SIZE
	var image := Image.create(size * Mask.size(), size, false, Image.FORMAT_RGBA8)
	for y in range(size):
		for x in range(size):
			var edge := mini(mini(x, size - 1 - x), mini(y, size - 1 - y))
			# Two pixels keep all four sides visible at the minimum 0.5x zoom.
			var border := edge == 1 or edge == 2
			var cross := edge >= 4 and (absi(x - y) <= 1 or absi(x + y - size + 1) <= 1)
			var corner := border and (x < 6 or x >= size - 6) and (y < 6 or y >= size - 6)
			var rim := 1.0 if edge == 1 else 0.75
			var draft := Color(1, 1, 1, rim if border else 0.44)
			var invalid := Color.WHITE if border or cross else Color(0.20, 0.20, 0.20, 0.8)
			var assigned := Color(1, 1, 1, rim if corner else 0.30)
			image.set_pixel(x + size * Mask.DRAFT, y, draft)
			image.set_pixel(x + size * Mask.INVALID, y, invalid)
			image.set_pixel(x + size * Mask.ASSIGNED, y, assigned)
	var source := TileSetAtlasSource.new()
	source.texture = ImageTexture.create_from_image(image)
	source.texture_region_size = Vector2i(size, size)
	for i in range(Mask.size()):
		source.create_tile(Vector2i(i, 0))
	return source
