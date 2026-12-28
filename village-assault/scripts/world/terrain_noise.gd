class_name TerrainNoise
extends RefCounted

## Repeatable noise from a map's seed. The same seed and place always give the same value,
## on every computer, so both players see the same map without sending it.
## `salt` keeps different uses apart.

var map_seed: int = 0

func _init(seed_value: int) -> void:
	map_seed = seed_value

func smooth_1d(x: int, salt: int, cell_size: int) -> float:
	var safe_cell_size: int = max(1, cell_size)
	var left_cell: int = int(floor(float(x) / float(safe_cell_size)))
	var local_t: float = float(x - left_cell * safe_cell_size) / float(safe_cell_size)
	var smooth_t: float = local_t * local_t * (3.0 - 2.0 * local_t)
	return lerpf(
		_value(Vector2i(left_cell, 0), salt),
		_value(Vector2i(left_cell + 1, 0), salt),
		smooth_t
	)

func smooth_2d(tile: Vector2i, salt: int, cell_size: int) -> float:
	var safe_cell_size: int = max(1, cell_size)
	var cell_x: int = int(floor(float(tile.x) / float(safe_cell_size)))
	var cell_y: int = int(floor(float(tile.y) / float(safe_cell_size)))
	var local_x: float = float(tile.x - cell_x * safe_cell_size) / float(safe_cell_size)
	var local_y: float = float(tile.y - cell_y * safe_cell_size) / float(safe_cell_size)
	var smooth_x: float = local_x * local_x * (3.0 - 2.0 * local_x)
	var smooth_y: float = local_y * local_y * (3.0 - 2.0 * local_y)
	var top: float = lerpf(
		_value(Vector2i(cell_x, cell_y), salt),
		_value(Vector2i(cell_x + 1, cell_y), salt),
		smooth_x
	)
	var bottom: float = lerpf(
		_value(Vector2i(cell_x, cell_y + 1), salt),
		_value(Vector2i(cell_x + 1, cell_y + 1), salt),
		smooth_x
	)
	return lerpf(top, bottom, smooth_y)

func _value(cell: Vector2i, salt: int) -> float:
	return float(hash_tile(cell, salt) % 2001) / 1000.0 - 1.0

func hash_tile(tile: Vector2i, salt: int) -> int:
	var value: int = (
		tile.x * 928371
		+ tile.y * 364479
		+ salt * 15731
		+ map_seed
	)
	value = int(abs((value * 1103515245 + 12345) % 2147483647))
	return value
