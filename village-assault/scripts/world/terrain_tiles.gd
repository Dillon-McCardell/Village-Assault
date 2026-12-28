class_name TerrainTiles
extends RefCounted

## Which picture each terrain tile gets, and the tile set they come from. Only looks:
## what a tile does is in TerritoryManager. See assets/terrain/README.md for the art.

const TERRAIN_TEXTURE: Texture2D = preload("res://assets/terrain/terrain_tiles.png")
const LADDER_TEXTURE: Texture2D = preload("res://assets/terrain/ladder.png")
const LADDER_SOURCE: int = 2
const VARIANT_COUNT: int = 4
const MATERIAL_COUNT: int = 10
const TEXTURE_SIZE: int = 16
const DIRT: Vector2i = Vector2i(0, 0)
const GRASS: Vector2i = Vector2i(0, 1)
const UNDERGROUND: Vector2i = Vector2i(0, 2)
const DIRT_LIGHT: Vector2i = Vector2i(0, 3)
const DIRT_DARK: Vector2i = Vector2i(0, 4)
const CLAY: Vector2i = Vector2i(0, 5)
const SILT: Vector2i = Vector2i(0, 6)
const STONE_DIRT: Vector2i = Vector2i(0, 7)
const GRASS_DARK: Vector2i = Vector2i(0, 8)
const GOLD: Vector2i = Vector2i(0, 9)
const OPEN_SKY_ALTERNATIVE: int = 1
const BEDROCK_ALTERNATIVE: int = 1

var _noise: TerrainNoise

func _init(noise: TerrainNoise) -> void:
	_noise = noise

func pick(material_tile: Vector2i, tile: Vector2i, salt: int) -> Vector2i:
	var value: int = (
		tile.x * 374761393
		+ tile.y * 668265263
		+ salt * 1442695041
		+ _noise.map_seed * 69069
	) & 0x7fffffff
	value = ((value ^ (value >> 13)) * 1274126177) & 0x7fffffff
	value = value ^ (value >> 16)
	return Vector2i(value % VARIANT_COUNT, material_tile.y)

func pick_dirt(tile: Vector2i, surface_y: int) -> Vector2i:
	var depth: int = max(1, tile.y - surface_y)
	if depth <= 2:
		var topsoil := DIRT_LIGHT if depth == 2 and _noise.smooth_1d(tile.x, 457, 13) > 0.35 else DIRT
		return pick(topsoil, tile, 7)
	var strata_warp: int = int(round(
		_noise.smooth_1d(tile.x, 461, 19) * 2.5
		+ _noise.smooth_1d(tile.x, 463, 8)
	))
	var warped_depth: int = depth + strata_warp
	var material_tile := DIRT_DARK
	if warped_depth > 15:
		material_tile = STONE_DIRT
	elif warped_depth > 10:
		material_tile = SILT
	elif warped_depth > 5:
		material_tile = CLAY
	var lens_noise: float = _noise.smooth_2d(tile, 467, 11)
	if warped_depth >= 7 and warped_depth <= 14 and lens_noise > 0.58:
		material_tile = SILT
	elif warped_depth >= 11 and lens_noise < -0.62:
		material_tile = CLAY
	if warped_depth >= 13 and _noise.smooth_2d(tile, 479, 14) > 0.55:
		material_tile = STONE_DIRT
	return pick(material_tile, tile, 7)

func pick_overhang(tile: Vector2i, is_top: bool) -> Vector2i:
	# Match the surface topsoil so a cap reads as part of the same hillside.
	# Never use DIRT_DARK: that is the back-wall material, and solid tiles
	# drawn with it look like part of the hollow behind the cap.
	if is_top:
		return pick(GRASS, tile, 3)
	return pick(DIRT, tile, 7)

static func is_dirt(atlas_coords: Vector2i) -> bool:
	for material_tile in [
		DIRT,
		DIRT_LIGHT,
		DIRT_DARK,
		CLAY,
		SILT,
		STONE_DIRT,
		GRASS_DARK,
	]:
		if is_material(atlas_coords, material_tile):
			return true
	return false

static func is_material(atlas_coords: Vector2i, material_tile: Vector2i) -> bool:
	return (
		atlas_coords.y == material_tile.y
		and atlas_coords.x >= 0
		and atlas_coords.x < VARIANT_COUNT
	)

static func create_tile_set(tile_size: int) -> TileSet:
	var tileset := TileSet.new()
	tileset.tile_size = Vector2i(tile_size, tile_size)
	var source := TileSetAtlasSource.new()
	source.texture = TERRAIN_TEXTURE
	source.texture_region_size = Vector2i(TEXTURE_SIZE, TEXTURE_SIZE)
	tileset.add_source(source)
	for material_index in range(MATERIAL_COUNT):
		for variant_index in range(VARIANT_COUNT):
			source.create_tile(Vector2i(variant_index, material_index))
	for variant_index in range(VARIANT_COUNT):
		var coords := Vector2i(variant_index, STONE_DIRT.y)
		source.create_alternative_tile(coords, BEDROCK_ALTERNATIVE)
		source.get_tile_data(coords, BEDROCK_ALTERNATIVE).modulate = Color("858fb4")
	source.create_alternative_tile(UNDERGROUND, OPEN_SKY_ALTERNATIVE)
	source.get_tile_data(UNDERGROUND, OPEN_SKY_ALTERNATIVE).modulate = Color.TRANSPARENT
	var ladders := TileSetAtlasSource.new()
	ladders.texture = LADDER_TEXTURE
	ladders.texture_region_size = source.texture_region_size
	for variant_index in range(VARIANT_COUNT):
		ladders.create_tile(Vector2i(variant_index, 0))
	tileset.add_source(ladders, LADDER_SOURCE)
	return tileset
