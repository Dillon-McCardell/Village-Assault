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

@export var base_flat_width: int = 10
@export var base_surface_height: int = 8
@export var min_surface_height: int = 3
@export var max_surface_height: int = 12
@export_range(0.0, 1.0, 0.05) var roughness: float = 0.6
@export var max_step: int = 2
@export var smooth_passes: int = 1
@export var terrain_seed: int = 0
@export_range(0.0, 1.0, 0.05) var cave_density: float = 0.6
@export_range(0.0, 1.0, 0.05) var overhang_density: float = 0.55
@export var gold_min_depth_below_surface: int = 3
@export var gold_window_size: int = 10
@export var gold_max_per_window: int = 2
@export_range(0.0, 1.0, 0.01) var gold_target_ratio: float = 0.03
@export_range(0.0, 1.0, 0.05) var fog_explored_opacity: float = 0.7
@export_range(0.05, 1.0, 0.05) var fog_vision_appear_duration_sec: float = 0.2
@export_range(0.05, 1.0, 0.05) var fog_vision_recede_duration_sec: float = 0.4

@onready var tile_map: TileMap = $WorldTileMap

const FOG_OVERLAY_SCRIPT: GDScript = preload("res://scripts/world/fog_of_war_overlay.gd")
const TERRAIN_TILESET_TEXTURE: Texture2D = preload("res://assets/terrain/terrain_tiles.png")
const LADDER_TEXTURE: Texture2D = preload("res://assets/terrain/ladder.png")
## Every troop occupancy footprint (width, height) in tiles. Terrain generation
## guarantees clearance for these; a test fails if a troop scene adds a new one.
const TROOP_FOOTPRINTS: Array[Vector2i] = [Vector2i(1, 1), Vector2i(1, 2), Vector2i(2, 2)]

var _spawn_offsets: Dictionary = {
	GameState.Team.LEFT: 0,
	GameState.Team.RIGHT: 0,
}

var _hall_foundations: Array[Rect2i] = []
var _heightmap: Array[int] = []
var _gold_tiles: Dictionary = {}
var _natural_air_tiles: Dictionary = {}
var _overhang_tiles: Dictionary = {}
var _natural_background_tiles: Dictionary = {}
var _overhang_background_tiles: Dictionary = {}
var _tile_health: Dictionary = {}
var _ore_health: Dictionary = {}
var _depleted_ore_tiles: Dictionary = {}
## Placed ladders, in the order they were placed. Their tiles are still air for
## everything except standing, climbing and drawing.
var _ladder_tiles: Dictionary = {}
var _ladder_upkeep := LadderUpkeep.new(self)
var _miner_navigator := MinerNavigator.new()
var _miner_navigator_stale: bool = true
var _revealed_ore_tiles_by_team: Dictionary = {}
var _fog_exploration_images_by_team: Dictionary = {}
var _fog_current_sources_by_team: Dictionary = {}
var _resolved_terrain_seed: int = 0
var _exact_surface_profile_active: bool = false
var _harvest_queue_overlay_tiles: Array[Vector2i] = []
var _harvest_queue_overlay_visible: bool = false
var _fog_overlay: CanvasItem = null
var _fog_transition_pixels: Array[Vector2i] = []
var _fog_mask_image: Image = null
var _fog_mask_texture: ImageTexture = null
var _fog_mask_texture_dirty: bool = false
## Bumped by every full mask rebuild. Ordinary movement must never move it.
var fog_mask_full_rebuild_count: int = 0
## Mask-pixel rect covered by the current-vision target's stamps.
var _fog_current_target_bounds: Rect2i = Rect2i()
## Underground air each vision circle reaches, keyed by snapped center and
## radius. Terrain changes clear it, since they change air connectivity.
var _fog_underground_air_cache: Dictionary = {}
const FOG_AIR_CACHE_LIMIT: int = 8192
## Exploration stamps already applied per team since the last terrain change.
## Exploration only ever grows, so re-stamping one of these is a no-op.
var _fog_stamped_exploration_by_team: Dictionary = {}
var _fog_local_team: int = GameState.Team.NONE
var _fog_of_war_enabled: bool = true
var _fog_current_target_image: Image = null
var _fog_current_display_image: Image = null
var _fog_current_source_signature: String = ""
var _fog_transition_accumulator: float = 0.0

const MAX_MINER_OVERLAY_LAYERS: int = 6
const FOG_REVEAL_RADIUS_TILES: int = 3
const FOG_MASK_PIXELS_PER_TILE: int = 4
const FOG_TRANSITION_UPDATE_INTERVAL_SEC: float = 0.05
const TILE_HEALTH_DEFAULT: int = 2
const TERRAIN_LAYER: int = 0
const RESOURCE_LAYER: int = 1
const UNDERGROUND_LAYER: int = 2
const MINING_DRAFT_LAYER: int = 3
const MINING_INVALID_LAYER: int = 4
const MINING_COMMITTED_LAYER_START: int = 5
const MINING_COMMITTED_LAYER: int = MINING_COMMITTED_LAYER_START
const MINING_COMMITTED_LAYER_END: int = MINING_COMMITTED_LAYER_START + MAX_MINER_OVERLAY_LAYERS - 1
const LADDER_LAYER: int = MINING_COMMITTED_LAYER_END + 1
const TERRAIN_RENDER_Z_INDEX: int = 0
const RESOURCE_RENDER_Z_INDEX: int = 1
const UNDERGROUND_RENDER_Z_INDEX: int = 2
const LADDER_RENDER_Z_INDEX: int = 3
const FOG_OVERLAY_Z_INDEX: int = 8
const MINING_OVERLAY_Z_INDEX: int = 10
const GOLD_SEED_SALT: int = 7919
const TERRAIN_TILE_VARIANT_COUNT: int = 4
const TERRAIN_MATERIAL_COUNT: int = 10
const TERRAIN_TEXTURE_TILE_SIZE: int = 16
const TILE_DIRT: Vector2i = Vector2i(0, 0)
const TILE_GRASS: Vector2i = Vector2i(0, 1)
const TILE_UNDERGROUND: Vector2i = Vector2i(0, 2)
const TILE_DIRT_LIGHT: Vector2i = Vector2i(0, 3)
const TILE_DIRT_DARK: Vector2i = Vector2i(0, 4)
const TILE_CLAY: Vector2i = Vector2i(0, 5)
const TILE_SILT: Vector2i = Vector2i(0, 6)
const TILE_STONE_DIRT: Vector2i = Vector2i(0, 7)
const TILE_GRASS_DARK: Vector2i = Vector2i(0, 8)
const TILE_GOLD: Vector2i = Vector2i(0, 9)
enum MiningMask { DRAFT, INVALID, COMMITTED }
const MINING_OVERLAY_SOURCE: int = 1
const LADDER_SOURCE: int = 2
const MINING_DRAFT_ALPHA: float = 1.0
const MINING_COMMITTED_ALPHA: float = 0.75
const MINING_INVALID_COLOR: Color = Color(1.0, 0.23, 0.23)
const OPEN_SKY_ALTERNATIVE: int = 1
const BEDROCK_ALTERNATIVE: int = 1
const UNDERGROUND_LAYER_MODULATE: Color = Color(0.62, 0.62, 0.62, 1.0)
const ORE_HEALTH_DEFAULT: int = 100
const HARVEST_QUEUE_TEXT_COLOR: Color = Color(1, 1, 1, 1)
const HARVEST_QUEUE_OUTLINE_COLOR: Color = Color(0, 0, 0, 1)
const HARVEST_QUEUE_HIGHLIGHT_COLOR: Color = Color(1.0, 0.86, 0.3, 1.0)
const HARVEST_QUEUE_FONT_SIZE: int = 12
## Queued ore markers draw above the ore, fog and every mining overlay layer.
const HARVEST_QUEUE_Z_INDEX: int = MINING_OVERLAY_Z_INDEX + 2 + MAX_MINER_OVERLAY_LAYERS

var _harvest_queue_overlay: Node2D = null
## Bumped whenever a mining overlay layer or the harvest queue is redrawn or
## cleared, so callers can tell when their cached overlay state went stale.
var mining_overlay_revision: int = 0

func _ready() -> void:
	GameState.world_settings_updated.connect(_on_world_settings_updated)
	_apply_world_settings()
	_ensure_tilemap_layers()
	_ensure_tileset()
	_ensure_fog_overlay()
	_ensure_harvest_queue_overlay()
	_build_terrain()

func _process(delta: float) -> void:
	_flush_fog_mask_texture()
	_fog_transition_accumulator += delta
	if _fog_transition_accumulator < FOG_TRANSITION_UPDATE_INTERVAL_SEC:
		return
	var transition_delta := _fog_transition_accumulator
	_fog_transition_accumulator = 0.0
	_update_fog_vision_transition(transition_delta)

func _ensure_harvest_queue_overlay() -> void:
	if _harvest_queue_overlay != null and is_instance_valid(_harvest_queue_overlay):
		return
	_harvest_queue_overlay = Node2D.new()
	_harvest_queue_overlay.name = "HarvestQueueOverlay"
	_harvest_queue_overlay.z_as_relative = false
	_harvest_queue_overlay.z_index = HARVEST_QUEUE_Z_INDEX
	_harvest_queue_overlay.draw.connect(_draw_harvest_queue)
	add_child(_harvest_queue_overlay)

func _redraw_harvest_queue() -> void:
	_ensure_harvest_queue_overlay()
	_harvest_queue_overlay.queue_redraw()

func _draw_harvest_queue() -> void:
	if not _harvest_queue_overlay_visible:
		return
	var font: Font = ThemeDB.fallback_font
	for i in range(_harvest_queue_overlay_tiles.size()):
		var tile := _harvest_queue_overlay_tiles[i]
		var rect := Rect2(Vector2(tile * tile_size), Vector2(tile_size, tile_size))
		_harvest_queue_overlay.draw_rect(rect.grow(-0.5), HARVEST_QUEUE_HIGHLIGHT_COLOR, false, 1.0)
		if font == null:
			continue
		var baseline := tile_to_world_center(tile) + Vector2(-tile_size * 0.5, HARVEST_QUEUE_FONT_SIZE * 0.35)
		var label := str(i + 1)
		_harvest_queue_overlay.draw_string_outline(
			font, baseline, label, HORIZONTAL_ALIGNMENT_CENTER, tile_size,
			HARVEST_QUEUE_FONT_SIZE, 3, HARVEST_QUEUE_OUTLINE_COLOR
		)
		_harvest_queue_overlay.draw_string(
			font, baseline, label, HORIZONTAL_ALIGNMENT_CENTER, tile_size,
			HARVEST_QUEUE_FONT_SIZE, HARVEST_QUEUE_TEXT_COLOR
		)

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

## Underground air the team has not explored yet. Dig selection must treat these
## tiles exactly like mineable terrain so probing clicks cannot map hidden caves.
func is_hidden_cave_air_tile_for_team(tile_pos: Vector2i, team: int) -> bool:
	if not _fog_of_war_enabled or team == GameState.Team.NONE:
		return false
	return _is_underground_air_fog_candidate(tile_pos) \
		and not is_fog_revealed_to_team(tile_pos, team)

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
	var width := mini(3, _get_flat_width())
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

func is_fog_revealed_to_team(tile_pos: Vector2i, team: int) -> bool:
	if not is_tile_in_bounds(tile_pos):
		return false
	if not _fog_of_war_enabled:
		return true
	return _sample_fog_strength_image(
		_fog_exploration_images_by_team.get(team) as Image,
		tile_to_world_center(tile_pos)
	) > 0.01

func get_fog_alpha_at_world_position(world_pos: Vector2, team: int) -> float:
	if not _fog_of_war_enabled:
		return 0.0
	if team == GameState.Team.NONE:
		return 0.0
	if not _is_underground_fog_candidate(world_to_tile(world_pos)):
		return 0.0
	var explored := _sample_fog_strength_image(
		_fog_exploration_images_by_team.get(team) as Image,
		world_pos
	)
	var current := get_current_fog_visibility_at_world_position(world_pos, team)
	return _compose_fog_alpha(explored, current)

func get_current_fog_visibility_at_world_position(world_pos: Vector2, team: int) -> float:
	if not _fog_of_war_enabled:
		return 1.0
	if team == GameState.Team.NONE:
		return 0.0
	if not _is_underground_fog_candidate(world_to_tile(world_pos)):
		return 1.0
	if team == _fog_local_team:
		return _sample_fog_strength_image(_fog_current_target_image, world_pos)
	var source_image: Image = _build_fog_vision_image(_fog_current_sources_by_team.get(team, []))["image"]
	return _sample_fog_strength_image(source_image, world_pos)

## Fog visibility at one point from normalized `sources`, without building a
## vision image. The host uses this for either team; it follows the same
## circle, connected-air and wall-feather rules as the rendered fog.
func get_fog_visibility_from_sources(world_pos: Vector2, sources: Array) -> float:
	if not _fog_of_war_enabled:
		return 1.0
	var tile := world_to_tile(world_pos)
	if not _is_underground_fog_candidate(tile):
		return 1.0
	var is_air := _is_underground_air_fog_candidate(tile)
	var visibility := 0.0
	for source: Dictionary in sources:
		if _get_fog_source_circle_strength(world_pos, source) <= visibility:
			continue
		var connected_air := _get_connected_air_lookup_for_source(source)
		if not is_air:
			visibility = maxf(visibility, _get_fog_wall_strength(world_pos, source, connected_air))
		elif connected_air.has(tile):
			visibility = _get_fog_source_circle_strength(world_pos, source)
	return visibility

func normalize_fog_sources(sources: Array) -> Array:
	var normalized: Array = []
	for raw_source in sources:
		if raw_source is Dictionary:
			var source := _normalize_fog_source(raw_source as Dictionary)
			if not source.is_empty():
				normalized.append(source)
	return normalized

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
		LADDER_LAYER, tile_pos, LADDER_SOURCE, _get_tile_variant(Vector2i.ZERO, tile_pos, 41)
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

func get_revealed_fog_snapshot() -> Dictionary:
	var snapshot: Dictionary = {}
	for team in [GameState.Team.LEFT, GameState.Team.RIGHT]:
		snapshot[team] = _build_fog_exploration_snapshot(team)
	return snapshot

func get_revealed_fog_snapshot_for_team(team: int) -> Dictionary:
	if team == GameState.Team.NONE:
		return {}
	return {
		team: _build_fog_exploration_snapshot(team),
	}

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
		apply_revealed_fog_snapshot_for_team(team, revealed_fog_snapshot.get(raw_team, []))

func set_fog_local_team(team: int) -> void:
	if _fog_local_team == team:
		_update_fog_overlay_visibility()
		return
	_fog_local_team = team
	_fog_current_source_signature = ""
	_fog_current_target_image = _create_fog_strength_image()
	_fog_current_display_image = _create_fog_strength_image()
	_rebuild_current_fog_vision_target()
	_rebuild_fog_mask()

func set_fog_of_war_enabled(enabled: bool) -> void:
	if _fog_of_war_enabled == enabled:
		_update_fog_overlay_visibility()
		return
	_fog_of_war_enabled = enabled
	_rebuild_fog_mask()

func set_current_fog_vision_sources_for_team(team: int, sources: Array) -> void:
	if team == GameState.Team.NONE:
		return
	var normalized_sources := normalize_fog_sources(sources)
	_fog_current_sources_by_team[team] = normalized_sources
	if team != _fog_local_team:
		return
	var signature := str(hash(normalized_sources))
	if signature == _fog_current_source_signature:
		return
	_fog_current_source_signature = signature
	_rebuild_current_fog_vision_target()

func reveal_fog_circle_for_team(
	team: int,
	center_tile: Vector2i,
	radius_tiles: float = FOG_REVEAL_RADIUS_TILES
) -> Array[Vector2i]:
	return reveal_fog_circle_at_world_for_team(
		team,
		tile_to_world_center(center_tile),
		radius_tiles
	)

func reveal_fog_circle_at_world_for_team(
	team: int,
	center_world: Vector2,
	radius_tiles: float = FOG_REVEAL_RADIUS_TILES,
	wall_feather_tiles: float = 1.0,
	edge_feather_tiles: float = 1.0,
	stamp_spacing_tiles: float = 0.25
) -> Array[Vector2i]:
	return reveal_fog_from_source_for_team(team, {
		"center": center_world,
		"radius_tiles": radius_tiles,
		"wall_feather_tiles": wall_feather_tiles,
		"edge_feather_tiles": edge_feather_tiles,
		"stamp_spacing_tiles": stamp_spacing_tiles,
	})

func reveal_fog_from_source_for_team(team: int, raw_source: Dictionary) -> Array[Vector2i]:
	if team == GameState.Team.NONE:
		return []
	var source := _normalize_fog_source(raw_source, true)
	if source.is_empty():
		return []
	var stamped: Dictionary = _fog_stamped_exploration_by_team.get(team, {})
	var stamp_key := hash(source)
	if stamped.has(stamp_key):
		return []
	stamped[stamp_key] = true
	_fog_stamped_exploration_by_team[team] = stamped
	var exploration_image := _get_or_create_fog_exploration_image(team)
	var connected_air := _get_connected_air_lookup_for_source(source)
	var changed_rect := _stamp_fog_vision_image(exploration_image, source, connected_air)
	if not changed_rect.has_area():
		return []
	if team == _fog_local_team:
		_refresh_fog_mask_region(changed_rect)
	var explored_tiles: Array[Vector2i] = []
	for raw_tile in connected_air.keys():
		var tile: Vector2i = raw_tile
		if _is_underground_air_fog_candidate(tile):
			explored_tiles.append(tile)
	fog_revealed_for_team.emit(team, explored_tiles.duplicate(), [source])
	return explored_tiles

func reveal_fog_circle_tiles_for_team(
	team: int,
	center_tile: Vector2i,
	radius_tiles: int,
	_tiles: Array
) -> Array[Vector2i]:
	return reveal_fog_circle_for_team(team, center_tile, radius_tiles)

func reveal_fog_tiles_for_team(team: int, tiles: Array) -> Array[Vector2i]:
	var newly_revealed := _apply_revealed_fog_tiles_for_team(team, tiles)
	if not newly_revealed.is_empty():
		fog_revealed_for_team.emit(team, newly_revealed.duplicate(), [])
	return newly_revealed

func apply_revealed_fog_tiles_for_team(team: int, tiles: Array) -> Array[Vector2i]:
	return _apply_revealed_fog_tiles_for_team(team, tiles)

func apply_revealed_fog_delta_for_team(team: int, tiles: Array, circles: Array = []) -> Array[Vector2i]:
	# Circle deltas already describe feathered pixel strength. Stamping their
	# accompanying tile list at full strength over-reveals fog on clients.
	var newly_revealed: Array[Vector2i] = []
	if circles.is_empty():
		newly_revealed = _apply_revealed_fog_tiles_for_team(team, tiles)
	else:
		for tile in tiles:
			if tile is Vector2i and not is_fog_revealed_to_team(tile, team):
				newly_revealed.append(tile)
	var changed_rect := Rect2i()
	for raw_source in circles:
		if not raw_source is Dictionary:
			continue
		var source_dict := raw_source as Dictionary
		if source_dict.has("radius") and not source_dict.has("radius_tiles"):
			source_dict = source_dict.duplicate(true)
			source_dict["radius_tiles"] = float(source_dict.get("radius", 0.0)) / float(tile_size)
		var source := _normalize_fog_source(source_dict)
		if source.is_empty():
			continue
		changed_rect = _merge_fog_rect(changed_rect, _stamp_fog_vision_image(
			_get_or_create_fog_exploration_image(team),
			source,
			_get_connected_air_lookup_for_source(source)
		))
	if changed_rect.has_area() and team == _fog_local_team:
		_refresh_fog_mask_region(changed_rect)
	return newly_revealed

func apply_revealed_fog_snapshot_for_team(team: int, snapshot: Variant) -> Array[Vector2i]:
	if snapshot is Dictionary:
		var snapshot_dict := snapshot as Dictionary
		if snapshot_dict.has("data"):
			_apply_fog_exploration_snapshot(team, snapshot_dict)
			return []
		return apply_revealed_fog_delta_for_team(
			team,
			snapshot_dict.get("tiles", []),
			snapshot_dict.get("circles", [])
		)
	if snapshot is Array:
		return apply_revealed_fog_delta_for_team(team, snapshot, [])
	return []

func set_harvest_queue_overlay(ordered_tiles: Array) -> void:
	mining_overlay_revision += 1
	_harvest_queue_overlay_tiles = []
	for tile in ordered_tiles:
		if tile is Vector2i:
			_harvest_queue_overlay_tiles.append(tile)
	_harvest_queue_overlay_visible = not _harvest_queue_overlay_tiles.is_empty()
	_redraw_harvest_queue()

func clear_harvest_queue_overlay() -> void:
	if _harvest_queue_overlay_tiles.is_empty() and not _harvest_queue_overlay_visible:
		return
	mining_overlay_revision += 1
	_harvest_queue_overlay_tiles.clear()
	_harvest_queue_overlay_visible = false
	_redraw_harvest_queue()

func set_mining_draft_tiles(tiles: Dictionary, color: Color = Color(1, 1, 1, MINING_DRAFT_ALPHA)) -> void:
	_rebuild_overlay_layer(MINING_DRAFT_LAYER, tiles, color)

func set_mining_invalid_tiles(tiles: Dictionary) -> void:
	_rebuild_overlay_layer(MINING_INVALID_LAYER, tiles, MINING_INVALID_COLOR)

func set_mining_committed_tiles(tiles: Dictionary, color: Color = Color(1, 1, 1, MINING_COMMITTED_ALPHA)) -> void:
	_rebuild_overlay_layer(MINING_COMMITTED_LAYER_START, tiles, color)

func set_passive_mining_assignments(assignments: Dictionary, colors: Dictionary) -> void:
	mining_overlay_revision += 1
	for layer in range(MINING_COMMITTED_LAYER_START, MINING_COMMITTED_LAYER_END + 1):
		_clear_layer_cells(layer)
	var unit_ids: Array[int] = []
	for raw_unit_id in assignments.keys():
		unit_ids.append(int(raw_unit_id))
	unit_ids.sort()
	for i in range(min(unit_ids.size(), MAX_MINER_OVERLAY_LAYERS)):
		var unit_id := unit_ids[i]
		var tiles: Dictionary = assignments.get(unit_id, {})
		var base_color: Color = colors.get(unit_id, Color(1, 1, 1, 1))
		var color := Color(base_color.r, base_color.g, base_color.b, MINING_COMMITTED_ALPHA)
		_rebuild_overlay_layer(MINING_COMMITTED_LAYER_START + i, tiles, color)

func clear_mining_selection_visuals() -> void:
	mining_overlay_revision += 1
	_clear_layer_cells(MINING_DRAFT_LAYER)
	_clear_layer_cells(MINING_INVALID_LAYER)
	for layer in range(MINING_COMMITTED_LAYER_START, MINING_COMMITTED_LAYER_END + 1):
		_clear_layer_cells(layer)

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

func _get_troop_max_drop_tiles(height_tiles: int) -> int:
	return 2 if maxi(1, height_tiles) >= 2 else 1

func _get_troop_max_climb_tiles(height_tiles: int) -> int:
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
	var max_climb := _get_troop_max_climb_tiles(height_tiles)
	for climb_distance in range(1, max_climb + 1):
		var climb := tile_pos + Vector2i(direction_x, -climb_distance)
		if is_troop_standable_tile(climb, width_tiles, height_tiles):
			return climb
	var max_drop := _get_troop_max_drop_tiles(height_tiles)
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
	_invalidate_fog_terrain_caches()
	if not _miner_navigator_stale:
		_miner_navigator.open_tile(tile_pos)
	_ladder_upkeep.note_change(tile_pos)
	tile_destroyed.emit(tile_pos)
	_rebuild_current_fog_vision_target()
	_refresh_fog_mask_region(_fog_tile_region(tile_pos, 1))

func _set_excavation_background(tile: Vector2i) -> void:
	# Keep the excavation in snapshots, but don't leave floating cave walls in the
	# sky. A surface tile only opens to the sky when the tile above it already
	# shows sky; under an overhang or its background it stays an excavation.
	var open_sky := tile.y <= _get_surface_height(tile.x) and _shows_open_sky(tile + Vector2i.UP)
	var alternative := OPEN_SKY_ALTERNATIVE if open_sky else 0
	tile_map.set_cell(UNDERGROUND_LAYER, tile, 0, TILE_UNDERGROUND, alternative)

## True when the sky backdrop is visible at this tile: no ground and no opaque
## background. Above the top of the map counts as open sky.
func _shows_open_sky(tile: Vector2i) -> bool:
	if not is_tile_in_bounds(tile):
		return tile.y < 0
	if has_ground_at_tile(tile):
		return false
	if tile_map.get_cell_source_id(UNDERGROUND_LAYER, tile) == -1:
		return true
	return tile_map.get_cell_alternative_tile(UNDERGROUND_LAYER, tile) == OPEN_SKY_ALTERNATIVE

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
		_heightmap = surface_heights.duplicate()
		_exact_surface_profile_active = true
		_gold_tiles.clear()
		_natural_air_tiles.clear()
		_overhang_tiles.clear()
		_natural_background_tiles.clear()
		_overhang_background_tiles.clear()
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
		var atlas_coords := TILE_GRASS if tile.y == _get_surface_height(tile.x) else TILE_DIRT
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
	_invalidate_fog_terrain_caches()
	_invalidate_miner_navigation()
	clear_mining_selection_visuals()
	clear_harvest_queue_overlay()
	_rebuild_current_fog_vision_target()
	_rebuild_fog_mask()
	terrain_rebuilt.emit()
	return true

func place_test_ore(tile: Vector2i) -> void:
	if not is_mineable_terrain_tile(tile):
		return
	_gold_tiles[tile] = true
	_ore_health[tile] = ORE_HEALTH_DEFAULT
	tile_map.set_cell(RESOURCE_LAYER, tile, 0, _get_tile_variant(TILE_GOLD, tile, 11))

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
	if not _miner_navigator_stale:
		_miner_navigator.open_tile(tile_pos)
	_ladder_upkeep.note_change(tile_pos)
	ore_depleted.emit(tile_pos)
	_rebuild_current_fog_vision_target()
	_refresh_fog_mask_region(_fog_tile_region(tile_pos, 1))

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
	var flat_width: int = _get_flat_width()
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
	_resolved_terrain_seed = _resolve_terrain_seed()
	_exact_surface_profile_active = false
	_heightmap = _generate_heightmap(_resolved_terrain_seed)
	_generate_natural_terrain_features(_resolved_terrain_seed)
	_gold_tiles = _generate_gold_tiles(_resolved_terrain_seed)
	_reset_terrain_runtime_state()
	_populate_terrain_tiles()
	_invalidate_fog_terrain_caches()
	_invalidate_miner_navigation()
	clear_mining_selection_visuals()
	clear_harvest_queue_overlay()
	_rebuild_fog_mask()
	terrain_rebuilt.emit()

func _reset_terrain_runtime_state() -> void:
	_rebuild_hall_foundations()
	_fog_transition_pixels.clear()
	_fog_current_target_bounds = Rect2i()
	_tile_health.clear()
	_ore_health.clear()
	_depleted_ore_tiles.clear()
	_ladder_tiles.clear()
	_revealed_ore_tiles_by_team = {
		GameState.Team.LEFT: {},
		GameState.Team.RIGHT: {},
	}
	_fog_exploration_images_by_team = {
		GameState.Team.LEFT: _create_fog_strength_image(),
		GameState.Team.RIGHT: _create_fog_strength_image(),
	}
	_fog_current_sources_by_team = {
		GameState.Team.LEFT: [],
		GameState.Team.RIGHT: [],
	}
	_fog_current_target_image = _create_fog_strength_image()
	_fog_current_display_image = _create_fog_strength_image()
	_fog_current_source_signature = ""
	tile_map.clear()

func _populate_terrain_tiles() -> void:
	for x in range(grid_width):
		var surface_y: int = _get_surface_height(x)
		for y in range(surface_y, grid_height - 1):
			var tile := Vector2i(x, y)
			if _natural_air_tiles.has(tile):
				_natural_background_tiles[tile] = true
				continue
			var atlas_coords := TILE_DIRT
			if y == surface_y:
				atlas_coords = _get_tile_variant(TILE_GRASS, tile, 3)
			else:
				atlas_coords = _get_dirt_atlas_coords(tile, surface_y)
			tile_map.set_cell(TERRAIN_LAYER, tile, 0, atlas_coords)
			_tile_health[tile] = TILE_HEALTH_DEFAULT
		var bedrock := Vector2i(x, grid_height - 1)
		var rock_variant := _get_tile_variant(TILE_STONE_DIRT, bedrock, 29)
		tile_map.set_cell(TERRAIN_LAYER, bedrock, 0, rock_variant, BEDROCK_ALTERNATIVE)
	for raw_tile in _overhang_tiles.keys():
		var tile: Vector2i = raw_tile
		if not is_tile_in_bounds(tile):
			continue
		tile_map.set_cell(TERRAIN_LAYER, tile, 0, _get_overhang_atlas_coords(tile))
		_tile_health[tile] = TILE_HEALTH_DEFAULT
	for raw_tile in _natural_background_tiles.keys():
		var tile: Vector2i = raw_tile
		if not is_tile_in_bounds(tile) or has_ground_at_tile(tile):
			continue
		tile_map.set_cell(
			UNDERGROUND_LAYER,
			tile,
			0,
			_get_tile_variant(TILE_UNDERGROUND, tile, 5)
		)
	for raw_tile in _overhang_background_tiles.keys():
		var tile: Vector2i = raw_tile
		if not is_tile_in_bounds(tile) or has_ground_at_tile(tile):
			continue
		tile_map.set_cell(
			UNDERGROUND_LAYER,
			tile,
			0,
			_get_tile_variant(TILE_DIRT_DARK, tile, 17)
		)
	for raw_tile in _gold_tiles.keys():
		var tile: Vector2i = raw_tile
		tile_map.set_cell(RESOURCE_LAYER, tile, 0, _get_tile_variant(TILE_GOLD, tile, 11))
		_ore_health[tile] = ORE_HEALTH_DEFAULT

## Largest surface step every troop in TROOP_FOOTPRINTS can both climb and
## drop, so the generated surface never strands a footprint between bases.
func get_surface_step_limit() -> int:
	var limit: int = maxi(0, max_step)
	for footprint in TROOP_FOOTPRINTS:
		limit = mini(limit, mini(
			_get_troop_max_climb_tiles(footprint.y),
			_get_troop_max_drop_tiles(footprint.y)
		))
	return limit

func _generate_heightmap(_terrain_seed_value: int) -> Array[int]:
	var heights: Array[int] = []
	heights.resize(grid_width)
	var base_height: int = int(clamp(base_surface_height, min_surface_height, max_surface_height))
	var flat_width: int = _get_flat_width()
	var rise_range: float = float(maxi(0, base_height - min_surface_height))
	var sink_range: float = float(maxi(0, max_surface_height - base_height))
	var rough: float = clampf(roughness, 0.0, 1.0)
	for x in range(grid_width):
		if _is_in_flat_pad(x, flat_width):
			heights[x] = base_height
			continue
		# Elevation above the base pads: rolling hills plus occasional ridged
		# mountains where a slow mask allows them.
		var broad: float = _smooth_noise_1d(x, 401, 22)
		var rolling: float = _smooth_noise_1d(x, 409, 9) * 0.55 + _smooth_noise_1d(x, 419, 4) * 0.3 * rough
		var ridge: float = 1.0 - absf(_smooth_noise_1d(x, 431, 13))
		var mountain_mask: float = clampf((_smooth_noise_1d(x, 433, 27) + 0.2) * 1.5, 0.0, 1.0)
		var elevation: float = ridge * ridge * mountain_mask * 1.1 + broad * 0.4 + rolling * 0.5
		var offset: float = elevation * (rise_range if elevation > 0.0 else sink_range)
		heights[x] = int(clamp(int(round(base_height - offset)), min_surface_height, max_surface_height))
	var passes: int = int(max(0, smooth_passes))
	for pass_index in range(passes):
		heights = _smooth_heights(heights)
	_apply_flat_pads(heights, base_height, flat_width)
	_limit_surface_slope(heights, base_height, flat_width, get_surface_step_limit())
	return heights

## Clamp every column to within `step` of its neighbors, ramping out of the flat
## pads. The pad-distance cap keeps the constraint satisfiable, so the forward
## and backward passes settle quickly.
func _limit_surface_slope(heights: Array[int], base_height: int, flat_width: int, step: int) -> void:
	for x in range(grid_width):
		if _is_in_flat_pad(x, flat_width):
			continue
		var pad_distance: int = mini(x - (flat_width - 1), (grid_width - flat_width) - x)
		heights[x] = clampi(heights[x], base_height - step * pad_distance, base_height + step * pad_distance)
	for _pass in range(8):
		var changed := false
		for x in range(1, grid_width):
			if _is_in_flat_pad(x, flat_width):
				continue
			var limited: int = clampi(heights[x], heights[x - 1] - step, heights[x - 1] + step)
			changed = changed or limited != heights[x]
			heights[x] = limited
		for x in range(grid_width - 2, -1, -1):
			if _is_in_flat_pad(x, flat_width):
				continue
			var limited: int = clampi(heights[x], heights[x + 1] - step, heights[x + 1] + step)
			changed = changed or limited != heights[x]
			heights[x] = limited
		if not changed:
			break

func _smooth_heights(source: Array[int]) -> Array[int]:
	var smoothed: Array[int] = []
	smoothed.resize(grid_width)
	var flat_width: int = _get_flat_width()
	for x in range(grid_width):
		if _is_in_flat_pad(x, flat_width):
			smoothed[x] = source[x]
			continue
		var left_index: int = int(clamp(x - 1, 0, grid_width - 1))
		var right_index: int = int(clamp(x + 1, 0, grid_width - 1))
		var left: int = source[left_index]
		var center: int = source[x]
		var right: int = source[right_index]
		var avg: int = int(round((left + center + right) / 3.0))
		smoothed[x] = int(clamp(avg, min_surface_height, max_surface_height))
	return smoothed

func _generate_natural_terrain_features(terrain_seed_value: int) -> void:
	_natural_air_tiles.clear()
	_overhang_tiles.clear()
	_natural_background_tiles.clear()
	_overhang_background_tiles.clear()
	if grid_width < 20 or grid_height < 14:
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = terrain_seed_value + 15485863
	var flat_width: int = _get_flat_width()
	var min_x: int = flat_width + 2
	var max_x: int = grid_width - flat_width - 3
	if min_x >= max_x:
		return
	_generate_cave_pockets(rng, min_x, max_x)
	_generate_overhangs(rng, min_x, max_x)

func _generate_cave_pockets(rng: RandomNumberGenerator, min_x: int, max_x: int) -> void:
	var usable_depth: int = max(1, grid_height - max_surface_height)
	var depth_scale: float = max(1.0, float(usable_depth) / 24.0)
	var cave_count: int = int(ceil(float(grid_width) / 42.0 * depth_scale * cave_density))
	var max_cave_count: int = max(
		1,
		floori(float(grid_width) / 20.0) + floori(float(usable_depth) / 24.0)
	)
	cave_count = int(clamp(cave_count, 0, max_cave_count))
	for cave_index in range(cave_count):
		var direction: int = -1 if rng.randf() < 0.5 else 1
		var center := Vector2i(rng.randi_range(min_x, max_x), 0)
		var surface_y: int = _get_surface_height(center.x)
		var min_y: int = surface_y + 6
		var max_y: int = grid_height - 3
		if min_y > max_y:
			continue
		var depth_progress: float = (
			float(cave_index) + rng.randf_range(0.2, 0.8)
		) / float(max(1, cave_count))
		center.y = int(round(lerp(float(min_y), float(max_y), depth_progress)))
		var segment_count: int = rng.randi_range(4, 7) + floori(float(grid_height) / 36.0)
		for segment in range(segment_count):
			var radius_x: int = rng.randi_range(2, 4)
			var radius_y: int = rng.randi_range(1, 2)
			if segment > 0 and segment < segment_count - 1 and rng.randf() < 0.3:
				radius_y += 1
			_carve_cave_chamber(center, radius_x, radius_y, min_x, max_x)
			center.x += direction * rng.randi_range(2, 4)
			if center.x <= min_x or center.x >= max_x:
				direction *= -1
				center.x = int(clamp(center.x, min_x, max_x))
			var next_min_y: int = _get_surface_height(center.x) + 6
			center.y = int(clamp(center.y + rng.randi_range(-1, 1), next_min_y, grid_height - 3))

func _carve_cave_chamber(
	center: Vector2i,
	radius_x: int,
	radius_y: int,
	min_x: int,
	max_x: int
) -> void:
	for x in range(center.x - radius_x, center.x + radius_x + 1):
		if x < min_x or x > max_x:
			continue
		var column_surface_y: int = _get_surface_height(x)
		for y in range(center.y - radius_y, center.y + radius_y + 1):
			if y < column_surface_y + 5 or y >= grid_height - 1:
				continue
			var nx: float = float(x - center.x) / float(max(1, radius_x))
			var ny: float = float(y - center.y) / float(max(1, radius_y))
			var edge_noise: float = float(_hash_tile(Vector2i(x, y), 31) % 100) / 100.0
			if nx * nx + ny * ny > 1.0 + edge_noise * 0.22:
				continue
			var tile := Vector2i(x, y)
			_natural_air_tiles[tile] = true
			_natural_background_tiles[tile] = true

## Lowest row a solid overhang tile may occupy in column x while every troop in
## TROOP_FOOTPRINTS can still walk, climb and drop beneath it. A body overlapping
## column x stands on a column within width - 1 tiles of it. A drop in
## get_troop_walk_target() first tests the body one column ahead at the height
## it is leaving, so the window widens by one more column on each side. The
## highest surface in that window bounds how high a troop's head can reach.
func get_overhang_clearance_floor_y(x: int) -> int:
	var floor_y: int = grid_height
	for footprint in TROOP_FOOTPRINTS:
		var highest_surface_y: int = grid_height
		var reach: int = footprint.x
		for neighbor_x in range(x - reach, x + reach + 1):
			if neighbor_x < 0 or neighbor_x >= grid_width:
				continue
			highest_surface_y = mini(highest_surface_y, _get_surface_height(neighbor_x))
		floor_y = mini(floor_y, highest_surface_y - footprint.y - 1)
	return floor_y

## Overhangs read as the roof of a rock shelter: an organic solid cap whose
## underside hugs the troop clearance floor, with a background rock wall filling
## everything beneath it and sloping out past both ends to the ground. Nothing
## solid touches the walkway, so the passage stays open for every footprint.
func _generate_overhangs(rng: RandomNumberGenerator, min_x: int, max_x: int) -> void:
	# Roughly one overhang per 24 columns at full density, never overlapping.
	var max_count: int = maxi(0, floori(float(max_x - min_x + 1) / 12.0))
	var overhang_count: int = int(round(float(grid_width) / 24.0 * overhang_density * rng.randf_range(0.75, 1.35)))
	overhang_count = clampi(overhang_count, 0, mini(6, max_count))
	var claimed: Array[Vector2i] = []
	for _i in range(overhang_count):
		var width: int = rng.randi_range(7, 14)
		var params := {
			"peak_t": 0.5 + rng.randf_range(-0.3, 0.3),
			"thickness": float(rng.randi_range(2, 4)),
			"arch_rise": rng.randf_range(0.0, 1.5),
			"salt": rng.randi_range(0, 99999),
			"left_slope": rng.randf_range(0.7, 1.5),
			"right_slope": rng.randf_range(0.7, 1.5),
		}
		# Retry spans that overlap another overhang or sit too high for headroom.
		var start_x: int = -1
		var end_x: int = -1
		var profile: Dictionary = {}
		for _attempt in range(10):
			var candidate: int = rng.randi_range(min_x, max(min_x, max_x - width + 1))
			if _overhang_span_overlaps(claimed, candidate - 3, candidate + width + 2):
				continue
			var candidate_end: int = min(max_x, candidate + width - 1)
			profile = _build_overhang_profile(params, candidate, candidate_end)
			if not profile.is_empty():
				start_x = candidate
				end_x = candidate_end
				break
		if start_x < 0:
			continue
		claimed.append(Vector2i(start_x, end_x))
		var bottoms: Dictionary = profile["bottoms"]
		var tops: Dictionary = profile["tops"]
		for x in range(start_x, end_x + 1):
			for y in range(maxi(1, int(tops[x])), int(bottoms[x]) + 1):
				if y < _get_surface_height(x) - 1:
					_overhang_tiles[Vector2i(x, y)] = true
		_add_overhang_back_wall(params, bottoms, start_x, end_x)

func _overhang_span_overlaps(claimed: Array[Vector2i], from_x: int, to_x: int) -> bool:
	for span in claimed:
		if from_x <= span.y and to_x >= span.x:
			return true
	return false

## Asymmetric rounded envelope: 0 at both ends, 1 at peak_t.
func _overhang_envelope(t: float, peak_t: float) -> float:
	var e: float = t / peak_t if t < peak_t else (1.0 - t) / (1.0 - peak_t)
	e = clampf(e, 0.0, 1.0)
	return e * e * (3.0 - 2.0 * e)

## Per-column solid spans. Bottoms never drop below the troop clearance floor.
func _build_overhang_profile(params: Dictionary, start_x: int, end_x: int) -> Dictionary:
	var span: float = float(maxi(1, end_x - start_x))
	var salt: int = params["salt"]
	var bottoms: Dictionary = {}
	var tops: Dictionary = {}
	for x in range(start_x, end_x + 1):
		# Follow the ground loosely: the lowest floor within a column of x.
		var floor_y: int = get_overhang_clearance_floor_y(x)
		for neighbor_x in [x - 1, x + 1]:
			if neighbor_x >= start_x and neighbor_x <= end_x:
				floor_y = mini(floor_y, get_overhang_clearance_floor_y(neighbor_x) + 1)
		if floor_y < 2:
			return {}
		var t: float = float(x - start_x) / span
		var envelope: float = _overhang_envelope(t, params["peak_t"])
		var underside_noise: float = _smooth_noise_1d(x, salt, 3) * 0.6
		var bottom_y: int = floor_y - int(round(maxf(0.0, envelope * float(params["arch_rise"]) + underside_noise)))
		bottom_y = clampi(bottom_y, mini(2, floor_y), floor_y)
		var top_noise: float = _smooth_noise_1d(x, salt + 1, 4) * 1.1
		var thickness: float = 1.0 + sqrt(envelope) * float(params["thickness"]) + top_noise
		bottoms[x] = bottom_y
		tops[x] = bottom_y - maxi(1, int(round(thickness))) + 1
	# Flatten one-column spikes and notches so the top reads as weathered rock.
	for x in range(start_x + 1, end_x):
		tops[x] = maxi(tops[x], mini(tops[x - 1], tops[x + 1]))
		tops[x] = mini(tops[x], maxi(tops[x - 1], tops[x + 1]))
	for x in range(start_x, end_x + 1):
		tops[x] = mini(tops[x], bottoms[x])
	# Neighboring columns must share an edge so the overhang stays one piece.
	for x in range(start_x + 1, end_x + 1):
		tops[x] = mini(tops[x], bottoms[x - 1])
		tops[x - 1] = mini(tops[x - 1], bottoms[x])
	return {"bottoms": bottoms, "tops": tops}

## Background rock behind the shelter: fills under the cap, then slopes from
## each end of the cap down to the ground like a talus mound.
func _add_overhang_back_wall(params: Dictionary, bottoms: Dictionary, start_x: int, end_x: int) -> void:
	var salt: int = params["salt"]
	for x in range(start_x, end_x + 1):
		for y in range(int(bottoms[x]) + 1, _get_surface_height(x)):
			_add_overhang_background(Vector2i(x, y))
	for side in [-1, 1]:
		var edge_x: int = start_x if side < 0 else end_x
		var slope: float = params["left_slope"] if side < 0 else params["right_slope"]
		var start_row: float = float(bottoms[edge_x])
		for distance in range(1, grid_width):
			var x: int = edge_x + side * distance
			if x < 0 or x >= grid_width:
				break
			# Weathered, uneven talus rather than an even staircase.
			var jitter: float = _smooth_noise_1d(x, salt + 7, 2) * 1.2
			var top_y: int = int(round(start_row + float(distance) * slope + jitter))
			if top_y >= _get_surface_height(x):
				break
			for y in range(top_y, _get_surface_height(x)):
				_add_overhang_background(Vector2i(x, y))

func _add_overhang_background(tile: Vector2i) -> void:
	if not _overhang_tiles.has(tile):
		_overhang_background_tiles[tile] = true

func _get_surface_height(x: int) -> int:
	if _heightmap.is_empty():
		return int(clamp(base_surface_height, min_surface_height, max_surface_height))
	if _exact_surface_profile_active:
		return int(clamp(_heightmap[x], 0, grid_height - 1))
	return int(clamp(_heightmap[x], min_surface_height, max_surface_height))

func _get_flat_width() -> int:
	var max_width: int = int(max(1.0, floor(grid_width / 2.0)))
	return int(clamp(base_flat_width, 1, max_width))

func _is_in_flat_pad(x: int, flat_width: int) -> bool:
	return x < flat_width or x >= grid_width - flat_width

func _apply_flat_pads(heights: Array[int], base_height: int, flat_width: int) -> void:
	for i in range(flat_width):
		var left_index: int = i
		var right_index: int = grid_width - 1 - i
		heights[left_index] = base_height
		heights[right_index] = base_height

func _get_dirt_atlas_coords(tile: Vector2i, surface_y: int) -> Vector2i:
	var depth: int = max(1, tile.y - surface_y)
	if depth <= 2:
		var topsoil := TILE_DIRT_LIGHT if depth == 2 and _smooth_noise_1d(tile.x, 457, 13) > 0.35 else TILE_DIRT
		return _get_tile_variant(topsoil, tile, 7)
	var strata_warp: int = int(round(
		_smooth_noise_1d(tile.x, 461, 19) * 2.5
		+ _smooth_noise_1d(tile.x, 463, 8)
	))
	var warped_depth: int = depth + strata_warp
	var material_tile := TILE_DIRT_DARK
	if warped_depth > 15:
		material_tile = TILE_STONE_DIRT
	elif warped_depth > 10:
		material_tile = TILE_SILT
	elif warped_depth > 5:
		material_tile = TILE_CLAY
	var lens_noise: float = _smooth_noise_2d(tile, 467, 11)
	if warped_depth >= 7 and warped_depth <= 14 and lens_noise > 0.58:
		material_tile = TILE_SILT
	elif warped_depth >= 11 and lens_noise < -0.62:
		material_tile = TILE_CLAY
	if warped_depth >= 13 and _smooth_noise_2d(tile, 479, 14) > 0.55:
		material_tile = TILE_STONE_DIRT
	return _get_tile_variant(material_tile, tile, 7)

func _get_overhang_atlas_coords(tile: Vector2i) -> Vector2i:
	# Match the surface topsoil so a cap reads as part of the same hillside.
	# Never use TILE_DIRT_DARK: that is the back-wall material, and solid tiles
	# drawn with it look like part of the hollow behind the cap.
	if not _overhang_tiles.has(tile + Vector2i.UP):
		return _get_tile_variant(TILE_GRASS, tile, 3)
	return _get_tile_variant(TILE_DIRT, tile, 7)

func _is_dirt_atlas_coords(atlas_coords: Vector2i) -> bool:
	for material_tile in [
		TILE_DIRT,
		TILE_DIRT_LIGHT,
		TILE_DIRT_DARK,
		TILE_CLAY,
		TILE_SILT,
		TILE_STONE_DIRT,
		TILE_GRASS_DARK,
	]:
		if _is_material_atlas_coords(atlas_coords, material_tile):
			return true
	return false

func _is_material_atlas_coords(atlas_coords: Vector2i, material_tile: Vector2i) -> bool:
	return (
		atlas_coords.y == material_tile.y
		and atlas_coords.x >= 0
		and atlas_coords.x < TERRAIN_TILE_VARIANT_COUNT
	)

func _get_tile_variant(material_tile: Vector2i, tile: Vector2i, salt: int) -> Vector2i:
	var value: int = (
		tile.x * 374761393
		+ tile.y * 668265263
		+ salt * 1442695041
		+ _resolved_terrain_seed * 69069
	) & 0x7fffffff
	value = ((value ^ (value >> 13)) * 1274126177) & 0x7fffffff
	value = value ^ (value >> 16)
	return Vector2i(value % TERRAIN_TILE_VARIANT_COUNT, material_tile.y)

func _smooth_noise_1d(x: int, salt: int, cell_size: int) -> float:
	var safe_cell_size: int = max(1, cell_size)
	var left_cell: int = int(floor(float(x) / float(safe_cell_size)))
	var local_t: float = float(x - left_cell * safe_cell_size) / float(safe_cell_size)
	var smooth_t: float = local_t * local_t * (3.0 - 2.0 * local_t)
	return lerpf(
		_noise_value(Vector2i(left_cell, 0), salt),
		_noise_value(Vector2i(left_cell + 1, 0), salt),
		smooth_t
	)

func _smooth_noise_2d(tile: Vector2i, salt: int, cell_size: int) -> float:
	var safe_cell_size: int = max(1, cell_size)
	var cell_x: int = int(floor(float(tile.x) / float(safe_cell_size)))
	var cell_y: int = int(floor(float(tile.y) / float(safe_cell_size)))
	var local_x: float = float(tile.x - cell_x * safe_cell_size) / float(safe_cell_size)
	var local_y: float = float(tile.y - cell_y * safe_cell_size) / float(safe_cell_size)
	var smooth_x: float = local_x * local_x * (3.0 - 2.0 * local_x)
	var smooth_y: float = local_y * local_y * (3.0 - 2.0 * local_y)
	var top: float = lerpf(
		_noise_value(Vector2i(cell_x, cell_y), salt),
		_noise_value(Vector2i(cell_x + 1, cell_y), salt),
		smooth_x
	)
	var bottom: float = lerpf(
		_noise_value(Vector2i(cell_x, cell_y + 1), salt),
		_noise_value(Vector2i(cell_x + 1, cell_y + 1), salt),
		smooth_x
	)
	return lerpf(top, bottom, smooth_y)

func _noise_value(cell: Vector2i, salt: int) -> float:
	return float(_hash_tile(cell, salt) % 2001) / 1000.0 - 1.0

func _hash_tile(tile: Vector2i, salt: int) -> int:
	var value: int = (
		tile.x * 928371
		+ tile.y * 364479
		+ salt * 15731
		+ _resolved_terrain_seed
	)
	value = int(abs((value * 1103515245 + 12345) % 2147483647))
	return value

func _resolve_terrain_seed() -> int:
	if terrain_seed != 0:
		return terrain_seed
	if GameState.map_seed != GameState.DEFAULT_MAP_SEED:
		return GameState.map_seed
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	return rng.randi()

func _generate_gold_tiles(terrain_seed_value: int) -> Dictionary:
	var gold_tiles: Dictionary = {}
	var eligible_tiles: Array[Vector2i] = _get_eligible_gold_tiles()
	if eligible_tiles.is_empty():
		return gold_tiles
	var target_count: int = int(round(eligible_tiles.size() * gold_target_ratio))
	if gold_target_ratio > 0.0:
		target_count = max(target_count, 1)
	target_count = int(clamp(target_count, 0, eligible_tiles.size()))
	if target_count == 0:
		return gold_tiles
	var rng := RandomNumberGenerator.new()
	rng.seed = terrain_seed_value + GOLD_SEED_SALT
	_shuffle_tiles(eligible_tiles, rng)
	for tile in eligible_tiles:
		if gold_tiles.size() >= target_count:
			break
		if _can_place_gold_at(tile, gold_tiles):
			gold_tiles[tile] = true
	return gold_tiles

func _get_eligible_gold_tiles() -> Array[Vector2i]:
	var eligible_tiles: Array[Vector2i] = []
	var min_depth: int = max(0, gold_min_depth_below_surface)
	for x in range(grid_width):
		var start_y: int = _get_surface_height(x) + min_depth
		for y in range(start_y, grid_height - 1):
			var tile := Vector2i(x, y)
			if _natural_air_tiles.has(tile):
				continue
			eligible_tiles.append(tile)
	return eligible_tiles

func _shuffle_tiles(tiles: Array[Vector2i], rng: RandomNumberGenerator) -> void:
	for i in range(tiles.size() - 1, 0, -1):
		var swap_index: int = rng.randi_range(0, i)
		var tmp: Vector2i = tiles[i]
		tiles[i] = tiles[swap_index]
		tiles[swap_index] = tmp

func _can_place_gold_at(tile: Vector2i, gold_tiles: Dictionary) -> bool:
	var max_gold: int = max(0, gold_max_per_window)
	if max_gold <= 0:
		return false
	var window_width: int = min(max(1, gold_window_size), grid_width)
	var window_height: int = min(max(1, gold_window_size), grid_height)
	var min_window_x: int = max(0, tile.x - window_width + 1)
	var max_window_x: int = min(tile.x, grid_width - window_width)
	var min_window_y: int = max(0, tile.y - window_height + 1)
	var max_window_y: int = min(tile.y, grid_height - window_height)
	for window_x in range(min_window_x, max_window_x + 1):
		for window_y in range(min_window_y, max_window_y + 1):
			var count: int = 0
			for raw_existing_tile in gold_tiles.keys():
				var existing_tile: Vector2i = raw_existing_tile
				if existing_tile.x < window_x or existing_tile.x >= window_x + window_width:
					continue
				if existing_tile.y < window_y or existing_tile.y >= window_y + window_height:
					continue
				count += 1
				if count >= max_gold:
					return false
	return true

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
	tile_map.set_layer_z_index(MINING_DRAFT_LAYER, MINING_OVERLAY_Z_INDEX)
	tile_map.set_layer_z_index(MINING_INVALID_LAYER, MINING_OVERLAY_Z_INDEX + 1)
	for i in range(MAX_MINER_OVERLAY_LAYERS):
		tile_map.set_layer_z_index(MINING_COMMITTED_LAYER_START + i, MINING_OVERLAY_Z_INDEX + 2 + i)
	tile_map.set_layer_modulate(MINING_DRAFT_LAYER, Color(1, 1, 1, MINING_DRAFT_ALPHA))
	tile_map.set_layer_modulate(MINING_INVALID_LAYER, MINING_INVALID_COLOR)
	for i in range(MAX_MINER_OVERLAY_LAYERS):
		tile_map.set_layer_modulate(
			MINING_COMMITTED_LAYER_START + i,
			Color(1, 1, 1, MINING_COMMITTED_ALPHA)
		)

func _ensure_tileset() -> void:
	if tile_map.tile_set != null:
		return
	var tileset := TileSet.new()
	tileset.tile_size = Vector2i(tile_size, tile_size)
	var source := TileSetAtlasSource.new()
	source.texture = TERRAIN_TILESET_TEXTURE
	source.texture_region_size = Vector2i(TERRAIN_TEXTURE_TILE_SIZE, TERRAIN_TEXTURE_TILE_SIZE)
	var _source_id := tileset.add_source(source)
	for material_index in range(TERRAIN_MATERIAL_COUNT):
		for variant_index in range(TERRAIN_TILE_VARIANT_COUNT):
			source.create_tile(Vector2i(variant_index, material_index))
	for variant_index in range(TERRAIN_TILE_VARIANT_COUNT):
		var coords := Vector2i(variant_index, TILE_STONE_DIRT.y)
		source.create_alternative_tile(coords, BEDROCK_ALTERNATIVE)
		source.get_tile_data(coords, BEDROCK_ALTERNATIVE).modulate = Color("858fb4")
	source.create_alternative_tile(TILE_UNDERGROUND, OPEN_SKY_ALTERNATIVE)
	source.get_tile_data(TILE_UNDERGROUND, OPEN_SKY_ALTERNATIVE).modulate = Color.TRANSPARENT
	tileset.add_source(_create_mining_overlay_source(), MINING_OVERLAY_SOURCE)
	var ladders := TileSetAtlasSource.new()
	ladders.texture = LADDER_TEXTURE
	ladders.texture_region_size = source.texture_region_size
	for variant_index in range(TERRAIN_TILE_VARIANT_COUNT):
		ladders.create_tile(Vector2i(variant_index, 0))
	tileset.add_source(ladders, LADDER_SOURCE)
	tile_map.tile_set = tileset
	tile_map.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST

func _create_mining_overlay_source() -> TileSetAtlasSource:
	# White masks pick up each miner's color from the layer. Keep the border
	# opaque even on unexplored black tiles, with terrain visible through the fill.
	var size := TERRAIN_TEXTURE_TILE_SIZE
	var image := Image.create(size * MiningMask.size(), size, false, Image.FORMAT_RGBA8)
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
			var committed := Color(1, 1, 1, rim if corner else 0.30)
			image.set_pixel(x + size * MiningMask.DRAFT, y, draft)
			image.set_pixel(x + size * MiningMask.INVALID, y, invalid)
			image.set_pixel(x + size * MiningMask.COMMITTED, y, committed)
	var source := TileSetAtlasSource.new()
	source.texture = ImageTexture.create_from_image(image)
	source.texture_region_size = Vector2i(size, size)
	for i in range(MiningMask.size()):
		source.create_tile(Vector2i(i, 0))
	return source

func _apply_world_settings() -> void:
	grid_width = GameState.map_width
	grid_height = GameState.map_height
	terrain_seed = GameState.map_seed

func _on_world_settings_updated(_map_width: int, _map_height: int, _map_seed: int) -> void:
	_apply_world_settings()
	_build_terrain()

func _fill_rect(image: Image, rect: Rect2i, color: Color) -> void:
	for x in range(rect.position.x, rect.position.x + rect.size.x):
		for y in range(rect.position.y, rect.position.y + rect.size.y):
			image.set_pixel(x, y, color)

func _rebuild_overlay_layer(layer: int, tiles: Dictionary, color: Color) -> void:
	mining_overlay_revision += 1
	_clear_layer_cells(layer)
	tile_map.set_layer_modulate(layer, color)
	var mask := MiningMask.COMMITTED
	if layer == MINING_DRAFT_LAYER:
		mask = MiningMask.DRAFT
	elif layer == MINING_INVALID_LAYER:
		mask = MiningMask.INVALID
	for raw_tile in tiles.keys():
		var tile: Vector2i = raw_tile
		if not has_ground_at_tile(tile):
			continue
		tile_map.set_cell(layer, tile, MINING_OVERLAY_SOURCE, Vector2i(mask, 0))

func _clear_layer_cells(layer: int) -> void:
	tile_map.clear_layer(layer)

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

func _ensure_fog_overlay() -> void:
	if _fog_overlay != null and is_instance_valid(_fog_overlay):
		return
	_fog_overlay = get_node_or_null("FogOfWarOverlay") as CanvasItem
	if _fog_overlay == null:
		_fog_overlay = FOG_OVERLAY_SCRIPT.new() as CanvasItem
		_fog_overlay.name = "FogOfWarOverlay"
		add_child(_fog_overlay)
	_fog_overlay.z_as_relative = false
	_fog_overlay.z_index = FOG_OVERLAY_Z_INDEX

func _update_fog_overlay_visibility() -> void:
	_ensure_fog_overlay()
	var should_show: bool = _fog_of_war_enabled and _fog_local_team != GameState.Team.NONE
	if _fog_overlay.has_method("set_fog_texture"):
		_fog_overlay.set_fog_texture(_fog_mask_texture, get_world_pixel_rect(), should_show)

func _create_fog_strength_image() -> Image:
	var image_width: int = maxi(1, grid_width * FOG_MASK_PIXELS_PER_TILE)
	var image_height: int = maxi(1, grid_height * FOG_MASK_PIXELS_PER_TILE)
	var image := Image.create(image_width, image_height, false, Image.FORMAT_R8)
	image.fill(Color(0, 0, 0, 1))
	return image

func _get_or_create_fog_exploration_image(team: int) -> Image:
	var image := _fog_exploration_images_by_team.get(team) as Image
	var expected_size := Vector2i(
		maxi(1, grid_width * FOG_MASK_PIXELS_PER_TILE),
		maxi(1, grid_height * FOG_MASK_PIXELS_PER_TILE)
	)
	if image == null or image.get_size() != expected_size:
		image = _create_fog_strength_image()
		_fog_exploration_images_by_team[team] = image
	return image

func _normalize_fog_source(raw_source: Dictionary, quantize_center: bool = false) -> Dictionary:
	var center_value: Variant = raw_source.get("center", null)
	if not center_value is Vector2:
		return {}
	var radius_tiles := maxf(0.0, float(raw_source.get("radius_tiles", 0.0)))
	if radius_tiles <= 0.0:
		return {}
	var spacing_tiles := maxf(0.05, float(raw_source.get("stamp_spacing_tiles", 0.25)))
	var center := center_value as Vector2
	if quantize_center:
		var spacing_world := spacing_tiles * float(tile_size)
		center = center.snapped(Vector2(spacing_world, spacing_world))
	return {
		"center": center,
		"radius_tiles": radius_tiles,
		"wall_feather_tiles": maxf(0.0, float(raw_source.get("wall_feather_tiles", 1.0))),
		"edge_feather_tiles": maxf(0.0, float(raw_source.get("edge_feather_tiles", 1.0))),
		"stamp_spacing_tiles": spacing_tiles,
	}

func _build_fog_exploration_snapshot(team: int) -> Dictionary:
	var image := _get_or_create_fog_exploration_image(team)
	return {
		"width": image.get_width(),
		"height": image.get_height(),
		"data": image.get_data(),
	}

func _apply_fog_exploration_snapshot(team: int, snapshot: Dictionary) -> void:
	var width := int(snapshot.get("width", 0))
	var height := int(snapshot.get("height", 0))
	var raw_data: Variant = snapshot.get("data", PackedByteArray())
	if width <= 0 or height <= 0 or not raw_data is PackedByteArray:
		return
	if width != grid_width * FOG_MASK_PIXELS_PER_TILE \
			or height != grid_height * FOG_MASK_PIXELS_PER_TILE:
		return
	var data := raw_data as PackedByteArray
	if data.size() != width * height:
		return
	_fog_exploration_images_by_team[team] = Image.create_from_data(
		width,
		height,
		false,
		Image.FORMAT_R8,
		data
	)
	if team == _fog_local_team:
		_rebuild_fog_mask()

func _rebuild_current_fog_vision_target() -> void:
	var previous_pending := _fog_transition_pixels.duplicate()
	_fog_transition_pixels.clear()
	if _fog_local_team == GameState.Team.NONE:
		_fog_current_target_image = _create_fog_strength_image()
		_fog_current_target_bounds = Rect2i()
		return
	var previous_bounds := _fog_current_target_bounds
	var result := _build_fog_vision_image(_fog_current_sources_by_team.get(_fog_local_team, []))
	_fog_current_target_image = result["image"]
	_fog_current_target_bounds = result["bounds"]
	if _fog_current_display_image == null or _fog_current_display_image.get_size() != _fog_current_target_image.get_size():
		_fog_current_display_image = _create_fog_strength_image()
		previous_bounds = Rect2i(Vector2i.ZERO, _fog_current_target_image.get_size())
	# The target only differs from the display inside the old and new stamp
	# bounds, plus pixels still mid-transition from earlier updates.
	var image_rect := Rect2i(Vector2i.ZERO, _fog_current_target_image.get_size())
	var pending: Dictionary = {}
	for pixel in previous_pending:
		if image_rect.has_point(pixel):
			pending[pixel] = true
	var region := _merge_fog_rect(previous_bounds, _fog_current_target_bounds).intersection(
		Rect2i(Vector2i.ZERO, _fog_current_target_image.get_size())
	)
	for x in range(region.position.x, region.end.x):
		for y in range(region.position.y, region.end.y):
			var pixel := Vector2i(x, y)
			if _fog_current_target_image.get_pixelv(pixel).r != _fog_current_display_image.get_pixelv(pixel).r:
				pending[pixel] = true
	for raw_pixel in pending.keys():
		_fog_transition_pixels.append(raw_pixel)

func _build_fog_vision_image(sources: Array) -> Dictionary:
	var image := _create_fog_strength_image()
	var bounds := Rect2i()
	for raw_source in sources:
		if not raw_source is Dictionary:
			continue
		var source := _normalize_fog_source(raw_source as Dictionary)
		if source.is_empty():
			continue
		bounds = _merge_fog_rect(bounds, _stamp_fog_vision_image(
			image, source, _get_connected_air_lookup_for_source(source)
		))
	return {"image": image, "bounds": bounds}

## Raises `image` to this source's strength and returns the mask-pixel rect it
## changed (no area when nothing changed). Tiles are classified once so the
## per-pixel loop only does distance math.
func _stamp_fog_vision_image(
	image: Image,
	source: Dictionary,
	connected_air: Dictionary
) -> Rect2i:
	if image == null or connected_air.is_empty():
		return Rect2i()
	var underground_air: Dictionary = {}
	for tile in connected_air:
		if _is_underground_air_fog_candidate(tile):
			underground_air[tile] = true
	if underground_air.is_empty():
		return Rect2i()
	var center: Vector2 = source["center"]
	var radius_world := float(source["radius_tiles"]) * float(tile_size)
	var edge_world := float(source["edge_feather_tiles"]) * float(tile_size)
	var wall_world := float(source["wall_feather_tiles"]) * float(tile_size)
	var feather := maxf(1.0, edge_world)
	var inner := radius_world - feather * 0.5
	var outer := radius_world + feather * 0.5
	var wall_width := maxf(1.0, wall_world)
	var extent := radius_world + edge_world * 0.5 + wall_world
	var min_pixel := _world_to_fog_mask_pixel(center - Vector2.ONE * extent)
	var max_pixel := _world_to_fog_mask_pixel(center + Vector2.ONE * extent)
	min_pixel.x = clampi(min_pixel.x, 0, image.get_width() - 1)
	min_pixel.y = clampi(min_pixel.y, 0, image.get_height() - 1)
	max_pixel.x = clampi(max_pixel.x, 0, image.get_width() - 1)
	max_pixel.y = clampi(max_pixel.y, 0, image.get_height() - 1)
	# 1 = lit air, 2 = wall with nearby lit air (rects in wall_rects).
	var tile_kind: Dictionary = {}
	var wall_rects: Dictionary = {}
	var reach: int = ceili(wall_width / float(tile_size))
	for tile_x in range(min_pixel.x / FOG_MASK_PIXELS_PER_TILE, max_pixel.x / FOG_MASK_PIXELS_PER_TILE + 1):
		for tile_y in range(min_pixel.y / FOG_MASK_PIXELS_PER_TILE, max_pixel.y / FOG_MASK_PIXELS_PER_TILE + 1):
			var tile := Vector2i(tile_x, tile_y)
			if not _is_underground_fog_candidate(tile):
				continue
			if underground_air.has(tile):
				tile_kind[tile] = 1
				continue
			if not has_ground_at_tile(tile):
				continue
			var rects: Array[Rect2] = []
			for dx in range(-reach, reach + 1):
				for dy in range(-reach, reach + 1):
					var neighbor := tile + Vector2i(dx, dy)
					if underground_air.has(neighbor):
						rects.append(Rect2(Vector2(neighbor * tile_size), Vector2(tile_size, tile_size)))
			if not rects.is_empty():
				tile_kind[tile] = 2
				wall_rects[tile] = rects
	var changed_min := Vector2i(image.get_width(), image.get_height())
	var changed_max := Vector2i(-1, -1)
	for pixel_x in range(min_pixel.x, max_pixel.x + 1):
		for pixel_y in range(min_pixel.y, max_pixel.y + 1):
			var pixel := Vector2i(pixel_x, pixel_y)
			var tile := pixel / FOG_MASK_PIXELS_PER_TILE
			var kind: int = tile_kind.get(tile, 0)
			if kind == 0:
				continue
			var world_pos := _fog_mask_pixel_to_world(pixel)
			var distance := world_pos.distance_to(center)
			if distance >= outer:
				continue
			var existing := image.get_pixelv(pixel).r
			var strength := 1.0 - smoothstep(inner, outer, distance)
			if strength <= existing + 0.001:
				continue
			if kind == 2:
				var nearest := INF
				for rect: Rect2 in wall_rects[tile]:
					var closest := Vector2(
						clampf(world_pos.x, rect.position.x, rect.end.x),
						clampf(world_pos.y, rect.position.y, rect.end.y)
					)
					nearest = minf(nearest, world_pos.distance_to(closest))
				strength *= 1.0 - smoothstep(0.0, wall_width, nearest)
				if strength <= existing + 0.001:
					continue
			image.set_pixelv(pixel, Color(strength, 0, 0, 1))
			changed_min = changed_min.min(pixel)
			changed_max = changed_max.max(pixel)
	if changed_max.x < 0:
		return Rect2i()
	return Rect2i(changed_min, changed_max - changed_min + Vector2i.ONE)

func _merge_fog_rect(a: Rect2i, b: Rect2i) -> Rect2i:
	if not a.has_area():
		return b
	if not b.has_area():
		return a
	return a.merge(b)

## Mask-pixel rect of a tile grown by `padding_tiles` on every side.
func _fog_tile_region(tile: Vector2i, padding_tiles: int = 0) -> Rect2i:
	var size := FOG_MASK_PIXELS_PER_TILE * (1 + padding_tiles * 2)
	return Rect2i((tile - Vector2i.ONE * padding_tiles) * FOG_MASK_PIXELS_PER_TILE, Vector2i(size, size))

## Rewrites only the mask pixels inside `region`. Falls back to a full rebuild
## when the mask doesn't exist yet or no longer matches the map size.
func _refresh_fog_mask_region(region: Rect2i) -> void:
	var expected_size := Vector2i(
		maxi(1, grid_width * FOG_MASK_PIXELS_PER_TILE),
		maxi(1, grid_height * FOG_MASK_PIXELS_PER_TILE)
	)
	if _fog_mask_image == null or _fog_mask_image.get_size() != expected_size \
			or _fog_current_display_image == null:
		_rebuild_fog_mask()
		return
	if not _fog_of_war_enabled or _fog_local_team == GameState.Team.NONE:
		return
	var bounds := region.intersection(Rect2i(Vector2i.ZERO, expected_size))
	if not bounds.has_area():
		return
	var exploration := _get_or_create_fog_exploration_image(_fog_local_team)
	for pixel_x in range(bounds.position.x, bounds.end.x):
		for pixel_y in range(bounds.position.y, bounds.end.y):
			_write_fog_mask_pixel(Vector2i(pixel_x, pixel_y), exploration)
	_fog_mask_texture_dirty = true

func _flush_fog_mask_texture() -> void:
	if not _fog_mask_texture_dirty or _fog_mask_image == null:
		return
	_fog_mask_texture_dirty = false
	if _fog_mask_texture == null or _fog_mask_texture.get_size() != Vector2(_fog_mask_image.get_size()):
		_fog_mask_texture = ImageTexture.create_from_image(_fog_mask_image)
	else:
		_fog_mask_texture.update(_fog_mask_image)
	_update_fog_overlay_visibility()

func _get_fog_source_circle_strength(world_pos: Vector2, source: Dictionary) -> float:
	var center: Vector2 = source["center"]
	var radius := float(source["radius_tiles"]) * float(tile_size)
	var feather := maxf(1.0, float(source["edge_feather_tiles"]) * float(tile_size))
	return 1.0 - smoothstep(radius - feather * 0.5, radius + feather * 0.5, world_pos.distance_to(center))

func _get_fog_wall_strength(
	world_pos: Vector2,
	source: Dictionary,
	connected_air: Dictionary
) -> float:
	var wall_width := maxf(1.0, float(source["wall_feather_tiles"]) * float(tile_size))
	var nearest := INF
	# Only air tiles within the feather radius can contribute nonzero strength.
	# Avoid scanning the entire connected component for every mask pixel.
	var minimum := world_to_tile(world_pos - Vector2.ONE * wall_width)
	var maximum := world_to_tile(world_pos + Vector2.ONE * wall_width)
	for x in range(minimum.x, maximum.x + 1):
		for y in range(minimum.y, maximum.y + 1):
			var tile := Vector2i(x, y)
			if not connected_air.has(tile) or not _is_underground_air_fog_candidate(tile):
				continue
			var rect := Rect2(Vector2(tile * tile_size), Vector2(tile_size, tile_size))
			var closest := Vector2(
				clampf(world_pos.x, rect.position.x, rect.end.x),
				clampf(world_pos.y, rect.position.y, rect.end.y)
			)
			nearest = minf(nearest, world_pos.distance_to(closest))
	if nearest == INF:
		return 0.0
	var wall_strength := 1.0 - smoothstep(0.0, wall_width, nearest)
	return wall_strength * _get_fog_source_circle_strength(world_pos, source)

## Underground air tiles connected to the source's center within its circle.
## Cached: most troops stand on the surface, where this is empty.
func _get_connected_air_lookup_for_source(source: Dictionary) -> Dictionary:
	var mask_step := float(tile_size) / float(FOG_MASK_PIXELS_PER_TILE)
	var snapped_center: Vector2 = (source["center"] as Vector2).snapped(Vector2(mask_step, mask_step))
	var key := [snapped_center, source["radius_tiles"], source["edge_feather_tiles"]]
	var cached: Variant = _fog_underground_air_cache.get(key)
	if cached != null:
		return cached
	if _fog_underground_air_cache.size() >= FOG_AIR_CACHE_LIMIT:
		_fog_underground_air_cache.clear()
	var underground_air: Dictionary = {}
	for raw_tile in _find_connected_air_for_circle(snapped_center, source).keys():
		if _is_underground_air_fog_candidate(raw_tile):
			underground_air[raw_tile] = true
	_fog_underground_air_cache[key] = underground_air
	return underground_air

func _invalidate_fog_terrain_caches() -> void:
	_fog_underground_air_cache.clear()
	_fog_stamped_exploration_by_team.clear()

func _find_connected_air_for_circle(center: Vector2, source: Dictionary) -> Dictionary:
	var radius_world := (
		float(source["radius_tiles"]) + float(source["edge_feather_tiles"]) * 0.5
	) * float(tile_size)
	var center_tile := world_to_tile(center)
	var start_tile := center_tile
	if not _is_air_tile(start_tile):
		var nearest_distance := INF
		for x_offset in range(-1, 2):
			for y_offset in range(-1, 2):
				var candidate := center_tile + Vector2i(x_offset, y_offset)
				if not _is_air_tile(candidate):
					continue
				var distance := center.distance_squared_to(tile_to_world_center(candidate))
				if distance < nearest_distance:
					nearest_distance = distance
					start_tile = candidate
	if not _is_air_tile(start_tile):
		return {}
	var connected: Dictionary = {}
	var frontier: Array[Vector2i] = [start_tile]
	var visited: Dictionary = {start_tile: true}
	var frontier_index := 0
	while frontier_index < frontier.size():
		var current: Vector2i = frontier[frontier_index]
		frontier_index += 1
		if not _does_tile_intersect_fog_circle(current, center, radius_world):
			continue
		connected[current] = true
		for direction in [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]:
			var neighbor: Vector2i = current + direction
			if visited.has(neighbor):
				continue
			visited[neighbor] = true
			if _is_air_tile(neighbor) \
					and _does_tile_intersect_fog_circle(neighbor, center, radius_world):
				frontier.append(neighbor)
	return connected

func _update_fog_vision_transition(delta: float) -> void:
	if not _fog_of_war_enabled \
			or _fog_local_team == GameState.Team.NONE \
			or _fog_current_target_image == null \
			or _fog_current_display_image == null:
		_update_fog_overlay_visibility()
		return
	if _fog_mask_image == null \
			or _fog_mask_image.get_size() != _fog_current_display_image.get_size():
		_rebuild_fog_mask()
	var exploration := _get_or_create_fog_exploration_image(_fog_local_team)
	var changed := false
	var pending: Array[Vector2i] = []
	for pixel in _fog_transition_pixels:
		var current := _fog_current_display_image.get_pixelv(pixel).r
		var target := _fog_current_target_image.get_pixelv(pixel).r
		if is_equal_approx(current, target):
			continue
		var duration := fog_vision_appear_duration_sec if target > current \
			else fog_vision_recede_duration_sec
		var next_value := move_toward(current, target, delta / maxf(0.01, duration))
		_fog_current_display_image.set_pixelv(pixel, Color(next_value, 0, 0, 1))
		_write_fog_mask_pixel(pixel, exploration)
		if not is_equal_approx(_fog_current_display_image.get_pixelv(pixel).r, target):
			pending.append(pixel)
		changed = true
	_fog_transition_pixels = pending
	if changed:
		_fog_mask_texture_dirty = true
		_flush_fog_mask_texture()

func _compose_fog_alpha(explored: float, current: float) -> float:
	var inactive_alpha := lerpf(1.0, fog_explored_opacity, clampf(explored, 0.0, 1.0))
	return inactive_alpha * (1.0 - clampf(current, 0.0, 1.0))

func _write_fog_mask_pixel(pixel: Vector2i, exploration: Image) -> void:
	var tile := pixel / FOG_MASK_PIXELS_PER_TILE
	if not _is_underground_fog_candidate(tile):
		return
	var sample_pixel := pixel
	if is_bedrock_tile(tile):
		# Bedrock is the floor of every deep dig. Light the whole row from the
		# tile above it so an exposed bottom reads clearly instead of fading to
		# black within its own tile. This is display-only, like the grass fade.
		sample_pixel.y = tile.y * FOG_MASK_PIXELS_PER_TILE - 1
	var alpha := _compose_fog_alpha(
		exploration.get_pixelv(sample_pixel).r, _fog_current_display_image.get_pixelv(sample_pixel).r
	)
	# Fade into the soil below the grass and around steps in the surface.
	# This is display-only. Never brighten ore or alter team vision.
	var depth := tile.y - _get_surface_height(tile.x)
	if depth <= 2 and not is_ore_tile(tile):
		var local := _fog_mask_pixel_to_world(pixel) / float(tile_size) - Vector2(tile)
		var below_grass := float(depth - 1) + local.y
		var distance := below_grass
		for side in [-1, 1]:
			var x: int = tile.x + side
			if x < 0 or x >= grid_width:
				continue
			var dx := local.x if side < 0 else 1.0 - local.x
			var dy := maxf(0.0, tile.y + local.y - (_get_surface_height(x) + 1))
			distance = minf(distance, Vector2(dx * 1.5, dy).length())
		# Return to full shadow before deeper strata and ore begin.
		alpha *= smoothstep(0.0, 1.5, maxf(distance, below_grass - 0.5))
	_fog_mask_image.set_pixelv(pixel, Color(0, 0, 0, alpha))
	# Incremental vision transitions only rewrite changed pixels, so refresh the
	# bedrock pixels that mirror this one whenever their source row updates.
	var bedrock_top := (grid_height - 1) * FOG_MASK_PIXELS_PER_TILE
	if pixel.y == bedrock_top - 1:
		for offset in range(FOG_MASK_PIXELS_PER_TILE):
			_write_fog_mask_pixel(Vector2i(pixel.x, bedrock_top + offset), exploration)

func _sample_fog_strength_image(image: Image, world_pos: Vector2) -> float:
	if image == null:
		return 0.0
	var mask_scale := float(FOG_MASK_PIXELS_PER_TILE) / float(tile_size)
	var sample_pos := world_pos * mask_scale - Vector2(0.5, 0.5)
	var pixel_min := Vector2i(floor(sample_pos.x), floor(sample_pos.y))
	var blend := Vector2(sample_pos.x - pixel_min.x, sample_pos.y - pixel_min.y)
	var pixel_max := pixel_min + Vector2i.ONE
	pixel_min.x = clampi(pixel_min.x, 0, image.get_width() - 1)
	pixel_min.y = clampi(pixel_min.y, 0, image.get_height() - 1)
	pixel_max.x = clampi(pixel_max.x, 0, image.get_width() - 1)
	pixel_max.y = clampi(pixel_max.y, 0, image.get_height() - 1)
	var top := lerpf(
		image.get_pixelv(pixel_min).r,
		image.get_pixel(pixel_max.x, pixel_min.y).r,
		blend.x
	)
	var bottom := lerpf(
		image.get_pixel(pixel_min.x, pixel_max.y).r,
		image.get_pixelv(pixel_max).r,
		blend.x
	)
	return lerpf(top, bottom, blend.y)

func _world_to_fog_mask_pixel(world_pos: Vector2) -> Vector2i:
	var mask_scale := float(FOG_MASK_PIXELS_PER_TILE) / float(tile_size)
	return Vector2i(floor(world_pos.x * mask_scale), floor(world_pos.y * mask_scale))

func _rebuild_fog_mask() -> void:
	fog_mask_full_rebuild_count += 1
	_fog_mask_texture_dirty = false
	_ensure_fog_overlay()
	var image_width: int = maxi(1, grid_width * FOG_MASK_PIXELS_PER_TILE)
	var image_height: int = maxi(1, grid_height * FOG_MASK_PIXELS_PER_TILE)
	_fog_mask_image = Image.create(image_width, image_height, false, Image.FORMAT_RGBA8)
	_fog_mask_image.fill(Color(0, 0, 0, 0))
	if _fog_of_war_enabled and _fog_local_team != GameState.Team.NONE:
		var exploration := _get_or_create_fog_exploration_image(_fog_local_team)
		if _fog_current_display_image == null:
			_fog_current_display_image = _create_fog_strength_image()
		for pixel_x in range(image_width):
			for pixel_y in range(image_height):
				_write_fog_mask_pixel(Vector2i(pixel_x, pixel_y), exploration)
	if _fog_mask_texture == null \
			or _fog_mask_texture.get_width() != image_width \
			or _fog_mask_texture.get_height() != image_height:
		_fog_mask_texture = ImageTexture.create_from_image(_fog_mask_image)
	else:
		_fog_mask_texture.update(_fog_mask_image)
	_update_fog_overlay_visibility()

func _fog_mask_pixel_to_world(pixel_pos: Vector2i) -> Vector2:
	var world_pixels_per_mask_pixel := float(tile_size) / float(FOG_MASK_PIXELS_PER_TILE)
	return (Vector2(pixel_pos) + Vector2(0.5, 0.5)) * world_pixels_per_mask_pixel

func _get_fog_mask_alpha_at_world(world_pos: Vector2) -> float:
	if _fog_mask_image == null:
		return 0.0
	var mask_scale := float(FOG_MASK_PIXELS_PER_TILE) / float(tile_size)
	var pixel_pos := Vector2i(floor(world_pos.x * mask_scale), floor(world_pos.y * mask_scale))
	pixel_pos.x = clampi(pixel_pos.x, 0, _fog_mask_image.get_width() - 1)
	pixel_pos.y = clampi(pixel_pos.y, 0, _fog_mask_image.get_height() - 1)
	return _fog_mask_image.get_pixelv(pixel_pos).a

func _apply_revealed_fog_tiles_for_team(
	team: int,
	tiles: Array,
	refresh_if_local: bool = true
) -> Array[Vector2i]:
	if team == GameState.Team.NONE:
		return []
	var image := _get_or_create_fog_exploration_image(team)
	var newly_revealed: Array[Vector2i] = []
	for raw_tile in tiles:
		if not raw_tile is Vector2i:
			continue
		var tile: Vector2i = raw_tile
		if not _is_fog_reveal_candidate(tile):
			continue
		if is_fog_revealed_to_team(tile, team):
			continue
		var rect := Rect2i(
			tile * FOG_MASK_PIXELS_PER_TILE,
			Vector2i(FOG_MASK_PIXELS_PER_TILE, FOG_MASK_PIXELS_PER_TILE)
		)
		_fill_rect(image, rect, Color(1, 0, 0, 1))
		newly_revealed.append(tile)
	if refresh_if_local and team == _fog_local_team:
		for tile in newly_revealed:
			_refresh_fog_mask_region(_fog_tile_region(tile))
	return newly_revealed

func _does_tile_intersect_fog_circle(
	tile_pos: Vector2i,
	center_world: Vector2,
	radius_world: float
) -> bool:
	var rect := Rect2(Vector2(tile_pos * tile_size), Vector2(tile_size, tile_size))
	var closest := Vector2(
		clampf(center_world.x, rect.position.x, rect.end.x),
		clampf(center_world.y, rect.position.y, rect.end.y)
	)
	return center_world.distance_squared_to(closest) <= radius_world * radius_world

func _is_underground_fog_candidate(tile_pos: Vector2i) -> bool:
	if not is_tile_in_bounds(tile_pos):
		return false
	if tile_pos.y <= _get_surface_height(tile_pos.x):
		return false
	return has_ground_at_tile(tile_pos) or is_underground_tile(tile_pos)

func _is_underground_air_fog_candidate(tile_pos: Vector2i) -> bool:
	if not is_tile_in_bounds(tile_pos):
		return false
	if tile_pos.y <= _get_surface_height(tile_pos.x):
		return false
	return not has_ground_at_tile(tile_pos) and is_underground_tile(tile_pos)

func _is_air_tile(tile_pos: Vector2i) -> bool:
	return is_tile_in_bounds(tile_pos) and not has_ground_at_tile(tile_pos)

func _is_fog_reveal_candidate(tile_pos: Vector2i) -> bool:
	return _is_underground_fog_candidate(tile_pos) or is_underground_tile(tile_pos)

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
