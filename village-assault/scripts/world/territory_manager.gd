extends Node2D
class_name TerritoryManager

signal terrain_rebuilt
signal tile_destroyed(tile_pos: Vector2i)
signal ore_revealed_for_team(team: int, tiles: Array)
signal ore_depleted(tile_pos: Vector2i)
signal ladder_placed(tile_pos: Vector2i)
signal ladders_fell(tiles: Array[Vector2i])
signal fog_revealed_for_team(team: int, tiles: Array, circles: Array)

@export var grid_width: int = 64
@export var grid_height: int = 20
@export var tile_size: int = 16
@export_range(0.05, 0.45, 0.05) var left_territory_ratio: float = 0.2
@export_range(0.05, 0.45, 0.05) var right_territory_ratio: float = 0.2

@export var terrain_seed: int = 0

@onready var tile_map: TileMap = $WorldTileMap

## Every troop occupancy footprint (width, height) in tiles. Terrain generation
## guarantees clearance for these; a test fails if a troop scene adds a new one.
const TROOP_FOOTPRINTS: Array[Vector2i] = [Vector2i(1, 1), Vector2i(1, 2), Vector2i(2, 2)]

var _spawn_offsets: Dictionary = {
	GameState.Team.LEFT: 0,
	GameState.Team.RIGHT: 0,
}

var _hall_foundations: Array[Rect2i] = []
## The map as it was generated. Digging changes the tiles below, never this.
var map := MapGenerator.new()
var _tiles: TerrainTiles
var _gold_tiles: Dictionary = {}
var _tile_health: Dictionary = {}
var _ore_health: Dictionary = {}
var _depleted_ore_tiles: Dictionary = {}
## Placed ladders, in the order they were placed. Their tiles are still air for
## everything except standing, climbing and drawing.
var _ladder_tiles: Dictionary = {}
var _ladder_upkeep := LadderUpkeep.new(self)
## Marks for mining orders. MiningSelection draws them.
var mining_overlay: MiningOverlay
## Fog of war. New code should call this directly.
var fog := FogOfWar.new(self)
var _miner_navigator := MinerNavigator.new()
var _miner_navigator_stale: bool = true
var _revealed_ore_tiles_by_team: Dictionary = {}

const MAX_MINER_OVERLAY_LAYERS: int = 6
const TILE_HEALTH_DEFAULT: int = 2
const TERRAIN_LAYER: int = 0
const RESOURCE_LAYER: int = 1
const UNDERGROUND_LAYER: int = 2
const MINING_DRAFT_LAYER: int = 3
const MINING_INVALID_LAYER: int = 4
const MINING_COMMITTED_LAYER_START: int = 5
const MINING_COMMITTED_LAYER_END: int = MINING_COMMITTED_LAYER_START + MAX_MINER_OVERLAY_LAYERS - 1
const LADDER_LAYER: int = MINING_COMMITTED_LAYER_END + 1
const TERRAIN_RENDER_Z_INDEX: int = 0
const RESOURCE_RENDER_Z_INDEX: int = 1
const UNDERGROUND_RENDER_Z_INDEX: int = 2
const LADDER_RENDER_Z_INDEX: int = 3
const FOG_OVERLAY_Z_INDEX: int = 8
const MINING_OVERLAY_Z_INDEX: int = 10
const UNDERGROUND_LAYER_MODULATE: Color = Color(0.62, 0.62, 0.62, 1.0)
const ORE_HEALTH_DEFAULT: int = 100
## Queued ore markers draw above the ore, fog and every mining overlay layer.
const HARVEST_QUEUE_Z_INDEX: int = MINING_OVERLAY_Z_INDEX + 2 + MAX_MINER_OVERLAY_LAYERS


func _ready() -> void:
	GameState.world_settings_updated.connect(_on_world_settings_updated)
	_apply_world_settings()
	_ensure_tilemap_layers()
	if tile_map.tile_set == null:
		tile_map.tile_set = TerrainTiles.create_tile_set(tile_size)
		tile_map.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	fog.fog_revealed_for_team.connect(fog_revealed_for_team.emit)
	mining_overlay = MiningOverlay.new(self)
	add_child(mining_overlay)
	_build_terrain()

func _process(delta: float) -> void:
	fog.advance(delta)

func is_world_pos_in_team_territory(world_pos: Vector2, team: int) -> bool:
	var tile := world_to_tile(world_pos)
	if tile.x < 0 or tile.y < 0 or tile.x >= grid_width or tile.y >= grid_height:
		return false
	var bounds := _get_team_bounds(team)
	return bounds.has_point(tile)

func get_next_spawn_position_for_team(team: int) -> Vector2:
	var bounds := _get_team_bounds(team)
	if bounds.size.x <= 0:
		return Vector2.ZERO
	var offset: int = int(_spawn_offsets.get(team, 0))
	var spawn_x: int = bounds.position.x + int(offset % bounds.size.x)
	var surface_y: int = _get_surface_height(spawn_x)
	var spawn_y: int = int(clamp(surface_y - 1, 0, grid_height - 1))
	var spawn_tile := Vector2i(spawn_x, spawn_y)
	_spawn_offsets[team] = offset + 1
	return tile_to_world_center(spawn_tile)

## A random spot for a new troop's feet: on the ground between the team's Hall and
## its edge of the map, at any pixel and not only in the middle of a block, but never
## exactly where one of `taken` already stands. INF when nothing there is standable.
func get_arrival_position(team: int, width_tiles: int, height_tiles: int, taken: Array[Vector2] = []) -> Vector2:
	var hall := get_hall_foundation(team)
	var first := 0 if team == GameState.Team.LEFT else hall.end.x
	var end := hall.position.x if team == GameState.Team.LEFT else grid_width
	var width := maxi(1, width_tiles)
	var width_px := width * tile_size
	var floors := PackedInt32Array()
	for column in range(first, end):
		floors.append(_find_open_floor(column, maxi(1, height_tiles)))
	# Someone may have dug here. Holes are a last resort.
	var spots: Array[Vector2] = []
	var highest := grid_height
	for left_px in range(first * tile_size, end * tile_size - width_px + 1):
		var left_column := left_px / tile_size
		var columns := (left_px + width_px - 1) / tile_size - left_column + 1
		var floor_y := floors[left_column - first]
		if floor_y < 0 or floor_y > highest:
			continue
		var is_level := true
		for column in range(1, columns):
			is_level = is_level and floors[left_column - first + column] == floor_y
		if not is_level:
			continue
		if floor_y < highest:
			highest = floor_y
			spots.clear()
		spots.append(Vector2(left_px + width_px * 0.5, floor_y * tile_size))
	if spots.is_empty():
		# No level ground is wide enough. A wide troop can also stand on an edge.
		for column in range(first, end - width + 1):
			for y in range(grid_height):
				if is_troop_standable_tile(Vector2i(column, y), width, height_tiles):
					spots.append(troop_stand_tile_to_world_position(Vector2i(column, y), width))
					break
		return Vector2.INF if spots.is_empty() else spots.pick_random()
	var free := spots.filter(func(spot: Vector2) -> bool: return not taken.has(spot))
	if free.is_empty():
		# Every pixel is taken, so stand between two of them. With a single spot they
		# have to share it, and TroopCrowd draws them side by side.
		if spots.size() == 1:
			return spots[0]
		return spots[randi() % (spots.size() - 1)] + Vector2(randf_range(0.05, 0.95), 0.0)
	return free.pick_random()

## Row of the highest ground in a column with room above it to stand, or -1.
func _find_open_floor(column: int, height_tiles: int) -> int:
	for y in range(height_tiles, grid_height):
		if has_ground_at_tile(Vector2i(column, y)):
			if is_troop_body_clear(Vector2i(column, y - 1), 1, height_tiles):
				return y
	return -1

func is_troop_body_clear(tile_pos: Vector2i, width_tiles: int, height_tiles: int) -> bool:
	return _is_troop_body_clear_at(tile_pos, width_tiles, height_tiles)

func world_to_tile(world_pos: Vector2) -> Vector2i:
	return Vector2i(floor(world_pos.x / tile_size), floor(world_pos.y / tile_size))

func tile_to_world_center(tile_pos: Vector2i) -> Vector2:
	return Vector2((tile_pos.x + 0.5) * tile_size, (tile_pos.y + 0.5) * tile_size)

func get_gold_tiles() -> Dictionary:
	return _gold_tiles.duplicate()

func has_gold_at_tile(tile_pos: Vector2i) -> bool:
	return _gold_tiles.has(tile_pos)

func is_ore_tile(tile_pos: Vector2i) -> bool:
	return _gold_tiles.has(tile_pos)

func is_mineable_terrain_tile(tile_pos: Vector2i) -> bool:
	return has_ground_at_tile(tile_pos) and not is_ore_tile(tile_pos) and not is_protected_terrain_tile(tile_pos)

func is_dig_selectable_tile(tile_pos: Vector2i, team: int) -> bool:
	return is_mineable_terrain_tile(tile_pos) or is_hidden_cave_air_tile_for_team(tile_pos, team)

func is_bedrock_tile(tile: Vector2i) -> bool:
	return tile.y == grid_height - 1 and is_tile_in_bounds(tile)

func is_protected_terrain_tile(tile: Vector2i) -> bool:
	return is_bedrock_tile(tile) or is_hall_foundation(tile)

func is_hall_foundation(tile: Vector2i) -> bool:
	for foundation in _hall_foundations:
		if foundation.has_point(tile):
			return true
	return false

func get_hall_foundation(team: int) -> Rect2i:
	if team not in [GameState.Team.LEFT, GameState.Team.RIGHT]:
		return Rect2i()
	return _hall_foundations[team]

func _rebuild_hall_foundations() -> void:
	_hall_foundations.clear()
	var width := mini(3, map.get_flat_width())
	for team in [GameState.Team.LEFT, GameState.Team.RIGHT]:
		var center_x := world_to_tile(get_base_anchor_world(team)).x
		var x := clampi(center_x - width / 2, 0, grid_width - width)
		_hall_foundations.append(Rect2i(x, _get_surface_height(center_x), width, 1))

func can_attack_structure(
	feet: Vector2, width: int, height: int, target: Rect2, reach: float
) -> bool:
	# Measure from the nearest occupied column so a two-tile Brute can fight
	# from the adjacent stand tile. Reject mid-step, falling and unsupported units.
	var offset := (width - 1) * tile_size * 0.5
	if feet.x + offset + reach < target.position.x or feet.x - offset - reach > target.end.x:
		return false
	var stand := world_to_tile(feet - Vector2(offset, tile_size * 0.5))
	if not is_troop_standable_tile(stand, width, height) \
			or feet.distance_to(troop_stand_tile_to_world_position(stand, width)) > 0.01:
		return false
	var origin := Vector2(
		clampf(target.get_center().x, feet.x - offset, feet.x + offset),
		feet.y - tile_size * 0.5
	)
	var hit := origin.clamp(target.position, target.end)
	if origin.distance_to(hit) > reach:
		return false
	# The tile rectangle below already overlaps the segment on X and Y.
	# The only remaining separating axis is perpendicular to the shot.
	var normal := (hit - origin).orthogonal()
	var half_extent := (absf(normal.x) + absf(normal.y)) * tile_size * 0.5
	# Include the near side of a grid boundary when a shot grazes a corner.
	var first := world_to_tile(origin.min(hit) - Vector2.ONE * 0.01)
	var last := world_to_tile(origin.max(hit))
	for x in range(first.x, last.x + 1):
		for y in range(first.y, last.y + 1):
			var tile := Vector2i(x, y)
			if has_ground_at_tile(tile):
				var separation := normal.dot(tile_to_world_center(tile) - origin)
				if absf(separation) <= half_extent:
					return false
	return true

## Fraction of the way from `from` to `to` where the segment first meets solid
## ground, 0 when it starts inside ground, or INF when the way is clear.
func find_ground_on_segment(from: Vector2, to: Vector2) -> float:
	var tile := world_to_tile(from)
	if has_ground_at_tile(tile):
		return 0.0
	var last := world_to_tile(to)
	if tile == last:
		return INF
	# Walk the crossed tiles in order, always over the nearer grid line.
	var delta := to - from
	var step := Vector2i(signi(last.x - tile.x), signi(last.y - tile.y))
	var steps_x := absi(last.x - tile.x)
	var steps_y := absi(last.y - tile.y)
	var next_x := INF
	var next_y := INF
	if steps_x > 0:
		next_x = ((tile.x + maxi(step.x, 0)) * tile_size - from.x) / delta.x
	if steps_y > 0:
		next_y = ((tile.y + maxi(step.y, 0)) * tile_size - from.y) / delta.y
	while steps_x > 0 or steps_y > 0:
		var entry := 0.0
		if steps_y == 0 or (steps_x > 0 and next_x <= next_y):
			entry = next_x
			tile.x += step.x
			next_x += tile_size / absf(delta.x)
			steps_x -= 1
		else:
			entry = next_y
			tile.y += step.y
			next_y += tile_size / absf(delta.y)
			steps_y -= 1
		if has_ground_at_tile(tile):
			return clampf(entry, 0.0, 1.0)
	return INF

func has_ground_at_tile(tile_pos: Vector2i) -> bool:
	if not is_tile_in_bounds(tile_pos):
		return false
	return tile_map.get_cell_source_id(TERRAIN_LAYER, tile_pos) != -1

func is_underground_tile(tile_pos: Vector2i) -> bool:
	if not is_tile_in_bounds(tile_pos):
		return false
	return tile_map.get_cell_source_id(UNDERGROUND_LAYER, tile_pos) != -1

func is_walkable_air_tile(tile_pos: Vector2i) -> bool:
	return is_tile_in_bounds(tile_pos) and not has_ground_at_tile(tile_pos)

func is_tile_in_bounds(tile_pos: Vector2i) -> bool:
	return tile_pos.x >= 0 and tile_pos.y >= 0 and tile_pos.x < grid_width and tile_pos.y < grid_height

func get_tile_health(tile_pos: Vector2i) -> int:
	return int(_tile_health.get(tile_pos, 0))

func get_ore_health(tile_pos: Vector2i) -> int:
	return int(_ore_health.get(tile_pos, 0))

func is_ore_revealed_to_team(tile_pos: Vector2i, team: int) -> bool:
	var team_lookup: Dictionary = _revealed_ore_tiles_by_team.get(team, {})
	return team_lookup.has(tile_pos)

func get_revealed_ore_tiles_for_team(team: int) -> Dictionary:
	var team_lookup: Dictionary = _revealed_ore_tiles_by_team.get(team, {})
	return team_lookup.duplicate(true)

func get_destroyed_terrain_tiles() -> Array[Vector2i]:
	var destroyed_tiles: Array[Vector2i] = []
	for raw_tile in tile_map.get_used_cells(UNDERGROUND_LAYER):
		var tile: Vector2i = raw_tile
		destroyed_tiles.append(tile)
	destroyed_tiles.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		if a.y == b.y:
			return a.x < b.x
		return a.y < b.y
	)
	return destroyed_tiles

func get_depleted_ore_tiles() -> Array[Vector2i]:
	var depleted_tiles: Array[Vector2i] = []
	for raw_tile in _depleted_ore_tiles.keys():
		var tile: Vector2i = raw_tile
		depleted_tiles.append(tile)
	depleted_tiles.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		if a.y == b.y:
			return a.x < b.x
		return a.y < b.y
	)
	return depleted_tiles

func get_ladder_tiles() -> Array[Vector2i]:
	var tiles: Array[Vector2i] = []
	tiles.assign(_ladder_tiles.keys())
	return tiles

func has_ladder(tile_pos: Vector2i) -> bool:
	return _ladder_tiles.has(tile_pos)

## A new ladder needs something to hold it: solid ground beside or below it, or
## another ladder above or below. Losing that later doesn't matter, only whether
## the ladder still leads somewhere (see LadderUpkeep).
func can_place_ladder(tile_pos: Vector2i) -> bool:
	if has_ladder(tile_pos) or not is_walkable_air_tile(tile_pos) or is_protected_terrain_tile(tile_pos):
		return false
	return has_ladder(tile_pos + Vector2i.UP) or has_ladder(tile_pos + Vector2i.DOWN) \
		or has_ground_at_tile(tile_pos + Vector2i.DOWN) \
		or has_ground_at_tile(tile_pos + Vector2i.LEFT) \
		or has_ground_at_tile(tile_pos + Vector2i.RIGHT)

## The host's way to add a ladder. False means the tile can't hold a new one.
func place_ladder(tile_pos: Vector2i) -> bool:
	if not can_place_ladder(tile_pos):
		return false
	apply_ladder(tile_pos)
	return true

## Adds a ladder the host already approved. Its support may be gone by now, so
## clients must not check the placement rules again.
func apply_ladder(tile_pos: Vector2i) -> void:
	if has_ladder(tile_pos) or not is_walkable_air_tile(tile_pos):
		return
	_ladder_tiles[tile_pos] = true
	tile_map.set_cell(
		LADDER_LAYER, tile_pos, TerrainTiles.LADDER_SOURCE, _tiles.pick(Vector2i.ZERO, tile_pos, 41)
	)
	if not _miner_navigator_stale:
		_miner_navigator.set_ladder(tile_pos, true)
	_ladder_upkeep.note_change(tile_pos)
	ladder_placed.emit(tile_pos)

func remove_ladders(tiles: Array[Vector2i]) -> void:
	var fallen: Array[Vector2i] = []
	for tile in tiles:
		if not _ladder_tiles.erase(tile):
			continue
		tile_map.erase_cell(LADDER_LAYER, tile)
		if not _miner_navigator_stale:
			_miner_navigator.set_ladder(tile, false)
		_ladder_upkeep.note_change(tile)
		fallen.append(tile)
	if not fallen.is_empty():
		ladders_fell.emit(fallen)

## Host-only. Drops ladders that have led nowhere for a while with nobody on them.
func update_loose_ladders(delta: float, troops: Array[Node]) -> void:
	if not _ladder_tiles.is_empty():
		remove_ladders(_ladder_upkeep.advance(delta, troops))

func get_revealed_ore_snapshot() -> Dictionary:
	var snapshot: Dictionary = {}
	for raw_team in _revealed_ore_tiles_by_team.keys():
		var team := int(raw_team)
		var ordered_tiles: Array[Vector2i] = []
		for raw_tile in (_revealed_ore_tiles_by_team.get(team, {}) as Dictionary).keys():
			var tile: Vector2i = raw_tile
			ordered_tiles.append(tile)
		ordered_tiles.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
			if a.y == b.y:
				return a.x < b.x
			return a.y < b.y
		)
		snapshot[team] = ordered_tiles
	return snapshot

func apply_world_state_snapshot(
	destroyed_tiles: Array,
	depleted_ore_tiles: Array,
	revealed_snapshot: Dictionary,
	revealed_fog_snapshot: Dictionary = {},
	ladder_tiles: Array = []
) -> void:
	# Depletion must be classified before generic destruction removes ore identity.
	for raw_tile in depleted_ore_tiles:
		if raw_tile is Vector2i:
			deplete_ore_tile(raw_tile)
	for raw_tile in destroyed_tiles:
		if raw_tile is Vector2i:
			destroy_tile(raw_tile)
	remove_ladders(get_ladder_tiles().filter(
		func(tile: Vector2i) -> bool: return not ladder_tiles.has(tile)
	))
	for raw_tile in ladder_tiles:
		if raw_tile is Vector2i:
			apply_ladder(raw_tile)
	for raw_team in revealed_snapshot.keys():
		var team := int(raw_team)
		reveal_ore_tiles_for_team(team, revealed_snapshot.get(raw_team, []))
	for raw_team in revealed_fog_snapshot.keys():
		var team := int(raw_team)
		fog.apply_revealed_fog_snapshot_for_team(team, revealed_fog_snapshot.get(raw_team, []))

# Fog of war lives in FogOfWar. These keep callers that already ask the territory
# working; new code should use `fog` directly.

func is_fog_revealed_to_team(tile_pos: Vector2i, team: int) -> bool:
	return fog.is_fog_revealed_to_team(tile_pos, team)

func is_hidden_cave_air_tile_for_team(tile_pos: Vector2i, team: int) -> bool:
	return fog.is_hidden_cave_air_tile_for_team(tile_pos, team)

func get_fog_alpha_at_world_position(world_pos: Vector2, team: int) -> float:
	return fog.get_fog_alpha_at_world_position(world_pos, team)

func get_current_fog_visibility_at_world_position(world_pos: Vector2, team: int) -> float:
	return fog.get_current_fog_visibility_at_world_position(world_pos, team)

func get_fog_visibility_from_sources(world_pos: Vector2, sources: Array) -> float:
	return fog.get_fog_visibility_from_sources(world_pos, sources)

func normalize_fog_sources(sources: Array) -> Array:
	return fog.normalize_fog_sources(sources)

func set_fog_local_team(team: int) -> void:
	fog.set_fog_local_team(team)

func set_fog_of_war_enabled(enabled: bool) -> void:
	fog.set_fog_of_war_enabled(enabled)

func set_current_fog_vision_sources_for_team(team: int, sources: Array) -> void:
	fog.set_current_fog_vision_sources_for_team(team, sources)

func reveal_fog_circle_for_team(
	team: int,
	center_tile: Vector2i,
	radius_tiles: float = FogOfWar.FOG_REVEAL_RADIUS_TILES
) -> Array[Vector2i]:
	return fog.reveal_fog_circle_for_team(team, center_tile, radius_tiles)

func reveal_fog_from_source_for_team(team: int, raw_source: Dictionary) -> Array[Vector2i]:
	return fog.reveal_fog_from_source_for_team(team, raw_source)

func reveal_fog_tiles_for_team(team: int, tiles: Array) -> Array[Vector2i]:
	return fog.reveal_fog_tiles_for_team(team, tiles)

func apply_revealed_fog_tiles_for_team(team: int, tiles: Array) -> Array[Vector2i]:
	return fog.apply_revealed_fog_tiles_for_team(team, tiles)

func apply_revealed_fog_delta_for_team(team: int, tiles: Array, circles: Array = []) -> Array[Vector2i]:
	return fog.apply_revealed_fog_delta_for_team(team, tiles, circles)

func get_revealed_fog_snapshot() -> Dictionary:
	return fog.get_revealed_fog_snapshot()

func get_revealed_fog_snapshot_for_team(team: int) -> Dictionary:
	return fog.get_revealed_fog_snapshot_for_team(team)

func get_invalid_mining_selection_tiles(selected_tiles: Dictionary, team: int = GameState.Team.NONE) -> Dictionary:
	var valid_tiles := _get_air_connected_selected_tiles(selected_tiles, team)
	var invalid_tiles: Dictionary = {}
	for raw_tile in selected_tiles.keys():
		var tile: Vector2i = raw_tile
		if not valid_tiles.has(tile):
			invalid_tiles[tile] = true
	return invalid_tiles

func find_path_to_any_walkable_tile(start_tile: Vector2i, goal_tiles: Array[Vector2i]) -> Array[Vector2i]:
	if not is_walkable_air_tile(start_tile):
		return []
	if goal_tiles.is_empty():
		return []
	var goal_lookup: Dictionary = {}
	for tile in goal_tiles:
		if is_walkable_air_tile(tile):
			goal_lookup[tile] = true
	if goal_lookup.is_empty():
		return []
	if goal_lookup.has(start_tile):
		return [start_tile]
	var frontier: Array[Vector2i] = [start_tile]
	var visited: Dictionary = {start_tile: true}
	var previous: Dictionary = {}
	var frontier_index := 0
	while frontier_index < frontier.size():
		var current: Vector2i = frontier[frontier_index]
		frontier_index += 1
		for neighbor in get_orthogonal_neighbors(current):
			if not is_walkable_air_tile(neighbor):
				continue
			if visited.has(neighbor):
				continue
			visited[neighbor] = true
			previous[neighbor] = current
			if goal_lookup.has(neighbor):
				return _reconstruct_path(previous, start_tile, neighbor)
			frontier.append(neighbor)
	return []

func get_orthogonal_neighbors(tile: Vector2i) -> Array[Vector2i]:
	var neighbors: Array[Vector2i] = []
	var candidates: Array[Vector2i] = [
		tile + Vector2i.LEFT,
		tile + Vector2i.RIGHT,
		tile + Vector2i.UP,
		tile + Vector2i.DOWN,
	]
	for candidate in candidates:
		if is_tile_in_bounds(candidate):
			neighbors.append(candidate)
	return neighbors

func get_adjacent_walkable_tiles(tile: Vector2i) -> Array[Vector2i]:
	var walkable: Array[Vector2i] = []
	for neighbor in get_orthogonal_neighbors(tile):
		if is_walkable_air_tile(neighbor):
			walkable.append(neighbor)
	return walkable

func get_miner_attack_tiles(tile: Vector2i) -> Array[Vector2i]:
	var attack_tiles: Array[Vector2i] = []
	for neighbor in get_orthogonal_neighbors(tile):
		if is_walkable_air_tile(neighbor):
			attack_tiles.append(neighbor)
	var diagonals: Array[Vector2i] = [
		Vector2i(-1, -1),
		Vector2i(1, -1),
		Vector2i(-1, 1),
		Vector2i(1, 1),
	]
	for diagonal in diagonals:
		var attack_tile: Vector2i = tile + diagonal
		if not is_walkable_air_tile(attack_tile):
			continue
		var shared_horizontal: Vector2i = tile + Vector2i(diagonal.x, 0)
		var shared_vertical: Vector2i = tile + Vector2i(0, diagonal.y)
		if is_walkable_air_tile(shared_horizontal) or is_walkable_air_tile(shared_vertical):
			attack_tiles.append(attack_tile)
	return attack_tiles

## Ground or a ladder below holds a troop up. So does a ladder in the tile itself.
func is_standable_tile(tile_pos: Vector2i) -> bool:
	if not is_tile_in_bounds(tile_pos):
		return false
	if has_ground_at_tile(tile_pos):
		return false
	var support_tile := tile_pos + Vector2i.DOWN
	if not is_tile_in_bounds(support_tile):
		return false
	return has_ground_at_tile(support_tile) or has_ladder(support_tile) or has_ladder(tile_pos)

func is_troop_standable_tile(tile_pos: Vector2i, width_tiles: int, height_tiles: int) -> bool:
	var clamped_width := maxi(1, width_tiles)
	var clamped_height := maxi(1, height_tiles)
	if not _is_troop_body_clear_at(tile_pos, clamped_width, clamped_height):
		return false
	var has_support := false
	for x_offset in range(clamped_width):
		var body_x := tile_pos.x + x_offset
		var support_tile := Vector2i(body_x, tile_pos.y + 1)
		if not is_tile_in_bounds(support_tile):
			return false
		if has_ground_at_tile(support_tile) or has_ladder(support_tile) \
				or has_ladder(support_tile + Vector2i.UP):
			has_support = true
	return has_support

func _is_troop_body_clear_at(tile_pos: Vector2i, width_tiles: int, height_tiles: int) -> bool:
	var clamped_width := maxi(1, width_tiles)
	var clamped_height := maxi(1, height_tiles)
	for x_offset in range(clamped_width):
		var body_x := tile_pos.x + x_offset
		for y_offset in range(clamped_height):
			var body_tile := Vector2i(body_x, tile_pos.y - y_offset)
			if not is_tile_in_bounds(body_tile):
				return false
			if has_ground_at_tile(body_tile):
				return false
	return true

static func get_troop_max_drop_tiles(height_tiles: int) -> int:
	return 2 if maxi(1, height_tiles) >= 2 else 1

static func get_troop_max_climb_tiles(height_tiles: int) -> int:
	return 2 if maxi(1, height_tiles) >= 2 else 1

func stand_tile_to_world_position(tile_pos: Vector2i) -> Vector2:
	return Vector2((tile_pos.x + 0.5) * tile_size, (tile_pos.y + 1.0) * tile_size)

func troop_stand_tile_to_world_position(tile_pos: Vector2i, width_tiles: int) -> Vector2:
	var clamped_width := maxi(1, width_tiles)
	return Vector2((tile_pos.x + clamped_width * 0.5) * tile_size, (tile_pos.y + 1.0) * tile_size)

func get_stand_surface_world_y_at_x(world_x: float, reference_world_y: float) -> float:
	var tile_x: int = int(clamp(int(floor(world_x / tile_size)), 0, grid_width - 1))
	var best_y: float = reference_world_y
	var best_distance: float = INF
	for tile_y in range(grid_height):
		var candidate := Vector2i(tile_x, tile_y)
		if not is_standable_tile(candidate):
			continue
		var candidate_y: float = stand_tile_to_world_position(candidate).y
		var distance_to_reference: float = absf(candidate_y - reference_world_y)
		if distance_to_reference < best_distance:
			best_distance = distance_to_reference
			best_y = candidate_y
	return best_y

func get_standable_tile_for_world_position(world_pos: Vector2) -> Vector2i:
	var base_tile := world_to_tile(world_pos)
	var candidates: Array[Vector2i] = [
		base_tile,
		base_tile + Vector2i.UP,
		base_tile + Vector2i.DOWN,
		base_tile + Vector2i.LEFT,
		base_tile + Vector2i.RIGHT,
		base_tile + Vector2i(-1, -1),
		base_tile + Vector2i(1, -1),
		base_tile + Vector2i(-1, 1),
		base_tile + Vector2i(1, 1),
	]
	for candidate in candidates:
		if is_standable_tile(candidate):
			return candidate
	return Vector2i(-1, -1)

func get_troop_standable_tile_for_world_position(world_pos: Vector2, width_tiles: int, height_tiles: int) -> Vector2i:
	var clamped_width := maxi(1, width_tiles)
	var base_tile_x := int(round((world_pos.x / tile_size) - (clamped_width * 0.5)))
	var base_tile_y := int(floor(world_pos.y / tile_size)) - 1
	var candidates: Array[Vector2i] = [
		Vector2i(base_tile_x, base_tile_y),
		Vector2i(base_tile_x, base_tile_y - 1),
		Vector2i(base_tile_x, base_tile_y + 1),
		Vector2i(base_tile_x - 1, base_tile_y),
		Vector2i(base_tile_x + 1, base_tile_y),
		Vector2i(base_tile_x - 1, base_tile_y - 1),
		Vector2i(base_tile_x + 1, base_tile_y - 1),
		Vector2i(base_tile_x - 1, base_tile_y + 1),
		Vector2i(base_tile_x + 1, base_tile_y + 1),
	]
	for candidate in candidates:
		if is_troop_standable_tile(candidate, width_tiles, height_tiles):
			return candidate
	return Vector2i(-1, -1)

## A click on a floor means the air directly above it. Never snap through a
## wall or sideways into another column before checking exploration.
func get_move_target_tile(clicked: Vector2i) -> Vector2i:
	if not is_tile_in_bounds(clicked):
		return Vector2i(-1, -1)
	var target := clicked + Vector2i.UP if has_ground_at_tile(clicked) else clicked
	return target if is_walkable_air_tile(target) else Vector2i(-1, -1)

func move_target_requires_exploration(tile: Vector2i) -> bool:
	# Overhang backdrops share the underground layer but are in open air.
	return is_underground_tile(tile) and tile.y >= _get_surface_height(tile.x)

func get_troop_walk_target(tile_pos: Vector2i, direction_x: int, width_tiles: int, height_tiles: int) -> Vector2i:
	if direction_x == 0:
		return Vector2i(-1, -1)
	var same_level := tile_pos + Vector2i(direction_x, 0)
	if is_troop_standable_tile(same_level, width_tiles, height_tiles):
		return same_level
	var max_climb := get_troop_max_climb_tiles(height_tiles)
	for climb_distance in range(1, max_climb + 1):
		var climb := tile_pos + Vector2i(direction_x, -climb_distance)
		if is_troop_standable_tile(climb, width_tiles, height_tiles):
			return climb
	var max_drop := get_troop_max_drop_tiles(height_tiles)
	for drop_distance in range(1, max_drop + 1):
		var drop := tile_pos + Vector2i(direction_x, drop_distance)
		if not is_troop_standable_tile(drop, width_tiles, height_tiles):
			continue
		var clear_drop := true
		for step in range(0, drop_distance + 1):
			var step_tile := tile_pos + Vector2i(direction_x, step)
			if not _is_troop_body_clear_at(step_tile, width_tiles, height_tiles):
				clear_drop = false
				break
		if clear_drop:
			return drop
	return Vector2i(-1, -1)

## Scan the foot column, including the current row in case a job took over
## partway through a tactical step with the miner's feet inside the ledge. A miner
## partway along a ladder slides down to the next tile instead.
func get_miner_landing_tile(feet: Vector2, fall_distance: float) -> Vector2i:
	var start := world_to_tile(feet)
	var end_row := mini(grid_height - 1, floori((feet.y + fall_distance) / tile_size))
	for row in range(start.y, end_row + 1):
		var stand := Vector2i(start.x, row - 1)
		if stand_tile_to_world_position(stand).y < feet.y - 0.01 \
				and not has_ground_at_tile(stand + Vector2i.DOWN):
			continue
		if is_standable_tile(stand):
			return stand
	return Vector2i(-1, -1)

func get_air_tile_for_world_position(world_pos: Vector2) -> Vector2i:
	var tile := world_to_tile(world_pos)
	if is_walkable_air_tile(tile):
		return tile
	var above := tile + Vector2i.UP
	if is_walkable_air_tile(above):
		return above
	var below := tile + Vector2i.DOWN
	if is_walkable_air_tile(below):
		return below
	for neighbor in get_orthogonal_neighbors(tile):
		if is_walkable_air_tile(neighbor):
			return neighbor
	return above

## Miner routes may include ladders that aren't built yet. They use the fewest new
## ladders, then the fewest steps. get_ladder_needed_for_step() says when to build.
func find_miner_path(start_tile: Vector2i, goal_tiles: Array[Vector2i]) -> Array[Vector2i]:
	return _get_miner_navigator().find_path(start_tile, goal_tiles)

func find_nearest_miner_work(start: Vector2i, targets: Array[Vector2i]) -> Dictionary:
	return _get_miner_navigator().find_nearest_work(start, _get_miner_work_stands(targets))

## Travel cost from `start` to each target, leaving out any without a route.
func get_miner_work_costs(start: Vector2i, targets: Array[Vector2i]) -> Dictionary:
	return _get_miner_navigator().find_work_costs(start, _get_miner_work_stands(targets))

var miner_path_search_count: int:
	get:
		return _miner_navigator.search_count

## Where a miner must build before stepping between two neighboring path tiles,
## or (-1, -1) when it can go right away. Asked on arrival, because another miner
## may have built it since the route was planned.
func get_ladder_needed_for_step(from: Vector2i, to: Vector2i) -> Vector2i:
	if from.x == to.x:
		# The lower of the two tiles needs the ladder, whichever way it goes.
		var lower := from if from.y > to.y else to
		return lower if not has_ladder(lower) else Vector2i(-1, -1)
	return to + Vector2i.DOWN if not is_standable_tile(to) else Vector2i(-1, -1)

func _get_miner_work_stands(targets: Array[Vector2i]) -> Dictionary:
	var stands: Dictionary = {}
	for target in targets:
		for stand in get_miner_attack_tiles(target):
			if not stands.has(stand):
				stands[stand] = []
			stands[stand].append(target)
	return stands

func _get_miner_navigator() -> MinerNavigator:
	if _miner_navigator_stale:
		_miner_navigator_stale = false
		_miner_navigator.rebuild(
			Vector2i(grid_width, grid_height), tile_map.get_used_cells(TERRAIN_LAYER), _ladder_tiles.keys()
		)
	return _miner_navigator

## Needed after changing terrain cells without destroy_tile() or place_ladder().
func _invalidate_miner_navigation() -> void:
	_miner_navigator_stale = true
	_ladder_upkeep.reset()

func find_troop_path(
	start_tile: Vector2i,
	goal_tiles: Array[Vector2i],
	width_tiles: int,
	height_tiles: int
) -> Array[Vector2i]:
	if not is_troop_standable_tile(start_tile, width_tiles, height_tiles):
		return []
	if goal_tiles.is_empty():
		return []
	var goal_lookup: Dictionary = {}
	for tile in goal_tiles:
		if is_troop_standable_tile(tile, width_tiles, height_tiles):
			goal_lookup[tile] = true
	if goal_lookup.is_empty():
		return []
	if goal_lookup.has(start_tile):
		return [start_tile]
	var frontier: Array[Vector2i] = [start_tile]
	var frontier_index := 0
	var visited: Dictionary = {start_tile: true}
	var previous: Dictionary = {}
	while frontier_index < frontier.size():
		var current: Vector2i = frontier[frontier_index]
		frontier_index += 1
		for neighbor in get_troop_walk_neighbors(current, width_tiles, height_tiles):
			if visited.has(neighbor):
				continue
			visited[neighbor] = true
			previous[neighbor] = current
			if goal_lookup.has(neighbor):
				return _reconstruct_path(previous, start_tile, neighbor)
			frontier.append(neighbor)
	return []

func find_troop_path_to_nearest_reachable(
	start_tile: Vector2i,
	preferred_goal: Vector2i,
	width_tiles: int,
	height_tiles: int
) -> Array[Vector2i]:
	if not is_troop_standable_tile(start_tile, width_tiles, height_tiles):
		return []
	var frontier: Array[Vector2i] = [start_tile]
	var frontier_index := 0
	var visited: Dictionary = {start_tile: true}
	var previous: Dictionary = {}
	var best_tile := start_tile
	var best_distance := _deterministic_tile_distance(start_tile, preferred_goal)
	while frontier_index < frontier.size():
		var current: Vector2i = frontier[frontier_index]
		frontier_index += 1
		if current == preferred_goal:
			return _reconstruct_path(previous, start_tile, current)
		var distance := _deterministic_tile_distance(current, preferred_goal)
		if distance < best_distance or (
				distance == best_distance and _is_tile_before(current, best_tile)):
			best_tile = current
			best_distance = distance
		for neighbor in get_troop_walk_neighbors(current, width_tiles, height_tiles):
			if visited.has(neighbor):
				continue
			visited[neighbor] = true
			previous[neighbor] = current
			frontier.append(neighbor)
	return _reconstruct_path(previous, start_tile, best_tile)

func get_troop_walk_neighbors(tile: Vector2i, width_tiles: int, height_tiles: int) -> Array[Vector2i]:
	var neighbors: Array[Vector2i] = []
	for direction_x in [-1, 1]:
		var neighbor := get_troop_walk_target(tile, direction_x, width_tiles, height_tiles)
		if neighbor != Vector2i(-1, -1) and not neighbors.has(neighbor):
			neighbors.append(neighbor)
	if _ladder_tiles.is_empty():
		return neighbors
	for direction in [Vector2i.UP, Vector2i.DOWN]:
		if can_troop_climb_ladder(tile, direction, width_tiles, height_tiles):
			neighbors.append(tile + direction)
	return neighbors

## A ladder at the troop's feet, in the tile it leaves or the one it enters, lets
## it go straight up or down. One ladder is enough for a two-wide troop.
func can_troop_climb_ladder(
	tile: Vector2i, direction: Vector2i, width_tiles: int, height_tiles: int
) -> bool:
	var target := tile + direction
	for x_offset in range(maxi(1, width_tiles)):
		var offset := Vector2i(x_offset, 0)
		if has_ladder(tile + offset) or has_ladder(target + offset):
			return is_troop_standable_tile(target, width_tiles, height_tiles)
	return false

## The next rung for an advancing troop: only straight up, and only when a wall
## right in front of it is what stops it.
func get_troop_ladder_advance_target(
	tile: Vector2i, direction_x: int, width_tiles: int, height_tiles: int
) -> Vector2i:
	if _is_troop_body_clear_at(tile + Vector2i(direction_x, 0), width_tiles, height_tiles) \
			or not can_troop_climb_ladder(tile, Vector2i.UP, width_tiles, height_tiles):
		return Vector2i(-1, -1)
	return tile + Vector2i.UP

func find_nearest_reachable_troop_tile(
	start_tile: Vector2i,
	preferred_goal: Vector2i,
	width_tiles: int,
	height_tiles: int
) -> Vector2i:
	var path := find_troop_path_to_nearest_reachable(
		start_tile,
		preferred_goal,
		width_tiles,
		height_tiles
	)
	return path[path.size() - 1] if not path.is_empty() else Vector2i(-1, -1)

func apply_tile_damage(tile_pos: Vector2i, amount: int) -> bool:
	if amount <= 0 or not is_mineable_terrain_tile(tile_pos):
		return false
	var remaining_health: int = max(0, get_tile_health(tile_pos) - amount)
	if remaining_health <= 0:
		destroy_tile(tile_pos)
		return true
	_tile_health[tile_pos] = remaining_health
	return false

func destroy_tile(tile_pos: Vector2i) -> void:
	if not has_ground_at_tile(tile_pos) or is_protected_terrain_tile(tile_pos):
		return
	tile_map.erase_cell(TERRAIN_LAYER, tile_pos)
	tile_map.erase_cell(RESOURCE_LAYER, tile_pos)
	_set_excavation_background(tile_pos)
	_gold_tiles.erase(tile_pos)
	_tile_health.erase(tile_pos)
	_ore_health.erase(tile_pos)
	for team in _revealed_ore_tiles_by_team.keys():
		var team_lookup: Dictionary = _revealed_ore_tiles_by_team.get(team, {})
		team_lookup.erase(tile_pos)
		_revealed_ore_tiles_by_team[team] = team_lookup
	fog.forget_terrain()
	if not _miner_navigator_stale:
		_miner_navigator.open_tile(tile_pos)
	_ladder_upkeep.note_change(tile_pos)
	tile_destroyed.emit(tile_pos)
	fog.refresh_around(tile_pos)

func _set_excavation_background(tile: Vector2i) -> void:
	# Keep the excavation in snapshots, but don't leave floating cave walls in the
	# sky. A surface tile only opens to the sky when the tile above it already
	# shows sky; under an overhang or its background it stays an excavation.
	var open_sky := tile.y <= _get_surface_height(tile.x) and _shows_open_sky(tile + Vector2i.UP)
	var alternative := TerrainTiles.OPEN_SKY_ALTERNATIVE if open_sky else 0
	tile_map.set_cell(UNDERGROUND_LAYER, tile, 0, TerrainTiles.UNDERGROUND, alternative)

## True when the sky backdrop is visible at this tile: no ground and no opaque
## background. Above the top of the map counts as open sky.
func _shows_open_sky(tile: Vector2i) -> bool:
	if not is_tile_in_bounds(tile):
		return tile.y < 0
	if has_ground_at_tile(tile):
		return false
	if tile_map.get_cell_source_id(UNDERGROUND_LAYER, tile) == -1:
		return true
	return tile_map.get_cell_alternative_tile(UNDERGROUND_LAYER, tile) == TerrainTiles.OPEN_SKY_ALTERNATIVE

func apply_test_terrain_layout(
	surface_heights: Array[int],
	carved_tiles: Array[Vector2i],
	filled_tiles: Array[Vector2i]
) -> bool:
	if not surface_heights.is_empty():
		if surface_heights.size() != grid_width:
			return false
		for surface_y in surface_heights:
			if surface_y < 0 or surface_y >= grid_height:
				return false
		map.use_surface(grid_height, surface_heights)
		_gold_tiles.clear()
		_reset_terrain_runtime_state()
		_populate_terrain_tiles()
	for tile in carved_tiles:
		if not is_tile_in_bounds(tile) or is_bedrock_tile(tile):
			continue
		tile_map.erase_cell(TERRAIN_LAYER, tile)
		tile_map.erase_cell(RESOURCE_LAYER, tile)
		_set_excavation_background(tile)
		_gold_tiles.erase(tile)
		_tile_health.erase(tile)
		_ore_health.erase(tile)
		_depleted_ore_tiles.erase(tile)
	for tile in filled_tiles:
		if not is_tile_in_bounds(tile) or is_bedrock_tile(tile):
			continue
		var atlas_coords := TerrainTiles.GRASS if tile.y == _get_surface_height(tile.x) else TerrainTiles.DIRT
		tile_map.set_cell(TERRAIN_LAYER, tile, 0, atlas_coords)
		tile_map.erase_cell(RESOURCE_LAYER, tile)
		tile_map.erase_cell(UNDERGROUND_LAYER, tile)
		tile_map.erase_cell(LADDER_LAYER, tile)
		_ladder_tiles.erase(tile)
		_gold_tiles.erase(tile)
		_tile_health[tile] = TILE_HEALTH_DEFAULT
		_ore_health.erase(tile)
		_depleted_ore_tiles.erase(tile)
		for team in _revealed_ore_tiles_by_team.keys():
			var team_lookup: Dictionary = _revealed_ore_tiles_by_team.get(team, {})
			team_lookup.erase(tile)
			_revealed_ore_tiles_by_team[team] = team_lookup
	fog.forget_terrain()
	_invalidate_miner_navigation()
	mining_overlay.clear()
	fog.rebuild()
	terrain_rebuilt.emit()
	return true

func place_test_ore(tile: Vector2i) -> void:
	if not is_mineable_terrain_tile(tile):
		return
	_gold_tiles[tile] = true
	_ore_health[tile] = ORE_HEALTH_DEFAULT
	tile_map.set_cell(RESOURCE_LAYER, tile, 0, _tiles.pick(TerrainTiles.GOLD, tile, 11))

func apply_ore_damage(tile_pos: Vector2i, amount: int) -> bool:
	if amount <= 0 or not is_ore_tile(tile_pos):
		return false
	var remaining_health: int = max(0, get_ore_health(tile_pos) - amount)
	if remaining_health <= 0:
		deplete_ore_tile(tile_pos)
		return true
	_ore_health[tile_pos] = remaining_health
	return false

func deplete_ore_tile(tile_pos: Vector2i) -> void:
	if not is_ore_tile(tile_pos) or is_bedrock_tile(tile_pos):
		return
	tile_map.erase_cell(TERRAIN_LAYER, tile_pos)
	tile_map.erase_cell(RESOURCE_LAYER, tile_pos)
	_set_excavation_background(tile_pos)
	_gold_tiles.erase(tile_pos)
	_ore_health.erase(tile_pos)
	_tile_health.erase(tile_pos)
	_depleted_ore_tiles[tile_pos] = true
	for team in _revealed_ore_tiles_by_team.keys():
		var team_lookup: Dictionary = _revealed_ore_tiles_by_team.get(team, {})
		team_lookup.erase(tile_pos)
		_revealed_ore_tiles_by_team[team] = team_lookup
	fog.forget_terrain()
	if not _miner_navigator_stale:
		_miner_navigator.open_tile(tile_pos)
	_ladder_upkeep.note_change(tile_pos)
	ore_depleted.emit(tile_pos)
	fog.refresh_around(tile_pos)

func reveal_ore_from_exposed_tile(tile_pos: Vector2i, team: int) -> Array[Vector2i]:
	var newly_revealed: Array[Vector2i] = []
	var team_lookup: Dictionary = _revealed_ore_tiles_by_team.get(team, {})
	for neighbor in get_orthogonal_neighbors(tile_pos):
		if not is_ore_tile(neighbor):
			continue
		if team_lookup.has(neighbor):
			continue
		team_lookup[neighbor] = true
		newly_revealed.append(neighbor)
	_revealed_ore_tiles_by_team[team] = team_lookup
	if not newly_revealed.is_empty():
		DebugConsole.log_msg("OreReveal: team=%d tiles=%s" % [team, str(newly_revealed)])
		ore_revealed_for_team.emit(team, newly_revealed.duplicate())
	return newly_revealed

func reveal_ore_tiles_for_team(team: int, tiles: Array) -> void:
	var team_lookup: Dictionary = _revealed_ore_tiles_by_team.get(team, {})
	for tile in tiles:
		if tile is Vector2i and is_ore_tile(tile):
			team_lookup[tile] = true
	_revealed_ore_tiles_by_team[team] = team_lookup

func get_base_anchor_world(team: int) -> Vector2:
	var flat_width: int = map.get_flat_width()
	var center_x: int = 0
	match team:
		GameState.Team.RIGHT:
			center_x = grid_width - 1 - int(floor(flat_width / 2.0))
		_:
			center_x = int(floor(flat_width / 2.0))
	var surface_y: int = _get_surface_height(center_x)
	var camera_tile := Vector2i(center_x, clamp(surface_y - 2, 0, grid_height - 1))
	return tile_to_world_center(camera_tile)

func get_base_troop_stand_tile(team: int, width_tiles: int, height_tiles: int) -> Vector2i:
	var base_anchor := get_base_anchor_world(team)
	var surface_y := get_surface_tile_y_at_x(base_anchor.x)
	var surface_world := Vector2(base_anchor.x, float(surface_y * tile_size))
	return get_troop_standable_tile_for_world_position(
		surface_world,
		width_tiles,
		height_tiles
	)

func get_world_pixel_rect() -> Rect2:
	var width: float = grid_width * tile_size
	var height: float = grid_height * tile_size
	return Rect2(0.0, 0.0, width, height)

func get_surface_tile_y_at_x(world_x: float) -> int:
	var tile_x: int = int(clamp(int(floor(world_x / tile_size)), 0, grid_width - 1))
	return _get_surface_height(tile_x)

func get_surface_world_y_at_x(world_x: float, unit_half_height: float) -> float:
	var surface_tile_y: int = get_surface_tile_y_at_x(world_x)
	return (surface_tile_y * tile_size) - unit_half_height

func _get_team_bounds(team: int) -> Rect2i:
	var left_width: int = int(max(1, int(round(grid_width * left_territory_ratio))))
	var right_width: int = int(max(1, int(round(grid_width * right_territory_ratio))))
	match team:
		GameState.Team.LEFT:
			return Rect2i(0, 0, left_width, grid_height)
		GameState.Team.RIGHT:
			return Rect2i(grid_width - right_width, 0, right_width, grid_height)
		_:
			return Rect2i(0, 0, 0, 0)

func _build_terrain() -> void:
	var noise := TerrainNoise.new(_resolve_terrain_seed())
	_tiles = TerrainTiles.new(noise)
	map.generate(grid_width, grid_height, noise)
	_gold_tiles = map.gold_tiles.duplicate()
	_reset_terrain_runtime_state()
	_populate_terrain_tiles()
	fog.forget_terrain()
	_invalidate_miner_navigation()
	mining_overlay.clear()
	fog.rebuild()
	terrain_rebuilt.emit()

func _reset_terrain_runtime_state() -> void:
	_rebuild_hall_foundations()
	_tile_health.clear()
	_ore_health.clear()
	_depleted_ore_tiles.clear()
	_ladder_tiles.clear()
	_revealed_ore_tiles_by_team = {
		GameState.Team.LEFT: {},
		GameState.Team.RIGHT: {},
	}
	fog.reset()
	tile_map.clear()

func _populate_terrain_tiles() -> void:
	for x in range(grid_width):
		var surface_y: int = _get_surface_height(x)
		for y in range(surface_y, grid_height - 1):
			var tile := Vector2i(x, y)
			if map.cave_tiles.has(tile):
				map.cave_background_tiles[tile] = true
				continue
			var atlas_coords := TerrainTiles.DIRT
			if y == surface_y:
				atlas_coords = _tiles.pick(TerrainTiles.GRASS, tile, 3)
			else:
				atlas_coords = _tiles.pick_dirt(tile, surface_y)
			tile_map.set_cell(TERRAIN_LAYER, tile, 0, atlas_coords)
			_tile_health[tile] = TILE_HEALTH_DEFAULT
		var bedrock := Vector2i(x, grid_height - 1)
		var rock_variant := _tiles.pick(TerrainTiles.STONE_DIRT, bedrock, 29)
		tile_map.set_cell(TERRAIN_LAYER, bedrock, 0, rock_variant, TerrainTiles.BEDROCK_ALTERNATIVE)
	for raw_tile in map.overhang_tiles.keys():
		var tile: Vector2i = raw_tile
		if not is_tile_in_bounds(tile):
			continue
		tile_map.set_cell(TERRAIN_LAYER, tile, 0, _tiles.pick_overhang(tile, not map.overhang_tiles.has(tile + Vector2i.UP)))
		_tile_health[tile] = TILE_HEALTH_DEFAULT
	for raw_tile in map.cave_background_tiles.keys():
		var tile: Vector2i = raw_tile
		if not is_tile_in_bounds(tile) or has_ground_at_tile(tile):
			continue
		tile_map.set_cell(
			UNDERGROUND_LAYER,
			tile,
			0,
			_tiles.pick(TerrainTiles.UNDERGROUND, tile, 5)
		)
	for raw_tile in map.overhang_background_tiles.keys():
		var tile: Vector2i = raw_tile
		if not is_tile_in_bounds(tile) or has_ground_at_tile(tile):
			continue
		tile_map.set_cell(
			UNDERGROUND_LAYER,
			tile,
			0,
			_tiles.pick(TerrainTiles.DIRT_DARK, tile, 17)
		)
	for raw_tile in _gold_tiles.keys():
		var tile: Vector2i = raw_tile
		tile_map.set_cell(RESOURCE_LAYER, tile, 0, _tiles.pick(TerrainTiles.GOLD, tile, 11))
		_ore_health[tile] = ORE_HEALTH_DEFAULT

func _get_surface_height(x: int) -> int:
	return map.surface[x]

func _resolve_terrain_seed() -> int:
	if terrain_seed != 0:
		return terrain_seed
	if GameState.map_seed != GameState.DEFAULT_MAP_SEED:
		return GameState.map_seed
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	return rng.randi()

func _ensure_tilemap_layers() -> void:
	tile_map.z_as_relative = false
	tile_map.z_index = 0
	while tile_map.get_layers_count() <= LADDER_LAYER:
		tile_map.add_layer(tile_map.get_layers_count())
	tile_map.set_layer_z_index(TERRAIN_LAYER, TERRAIN_RENDER_Z_INDEX)
	tile_map.set_layer_z_index(RESOURCE_LAYER, RESOURCE_RENDER_Z_INDEX)
	tile_map.set_layer_z_index(UNDERGROUND_LAYER, UNDERGROUND_RENDER_Z_INDEX)
	tile_map.set_layer_modulate(UNDERGROUND_LAYER, UNDERGROUND_LAYER_MODULATE)
	tile_map.set_layer_z_index(LADDER_LAYER, LADDER_RENDER_Z_INDEX)

func _apply_world_settings() -> void:
	grid_width = GameState.map_width
	grid_height = GameState.map_height
	terrain_seed = GameState.map_seed

func _on_world_settings_updated(_map_width: int, _map_height: int, _map_seed: int) -> void:
	_apply_world_settings()
	_build_terrain()

func _get_air_connected_selected_tiles(selected_tiles: Dictionary, team: int = GameState.Team.NONE) -> Dictionary:
	# Hidden cave air must behave exactly like unexplored solid terrain here:
	# selected hidden air counts as diggable, and unselected hidden air must not
	# seed connectivity, or the valid/invalid overlay would leak the cave layout.
	var connected: Dictionary = {}
	var frontier: Array[Vector2i] = []
	for raw_tile in selected_tiles.keys():
		var tile: Vector2i = raw_tile
		if not is_dig_selectable_tile(tile, team):
			continue
		for neighbor in get_orthogonal_neighbors(tile):
			if is_walkable_air_tile(neighbor) and not is_hidden_cave_air_tile_for_team(neighbor, team):
				connected[tile] = true
				frontier.append(tile)
				break
	var frontier_index := 0
	while frontier_index < frontier.size():
		var current: Vector2i = frontier[frontier_index]
		frontier_index += 1
		for neighbor in get_orthogonal_neighbors(current):
			if not selected_tiles.has(neighbor) or not is_dig_selectable_tile(neighbor, team):
				continue
			if connected.has(neighbor):
				continue
			connected[neighbor] = true
			frontier.append(neighbor)
	return connected

func _reconstruct_path(previous: Dictionary, start_tile: Vector2i, goal_tile: Vector2i) -> Array[Vector2i]:
	var path: Array[Vector2i] = [goal_tile]
	var cursor := goal_tile
	while cursor != start_tile and previous.has(cursor):
		cursor = previous[cursor]
		path.push_front(cursor)
	return path

func _deterministic_tile_distance(a: Vector2i, b: Vector2i) -> int:
	return absi(a.x - b.x) + absi(a.y - b.y)

func _is_tile_before(a: Vector2i, b: Vector2i) -> bool:
	if a.y == b.y:
		return a.x < b.x
	return a.y < b.y
