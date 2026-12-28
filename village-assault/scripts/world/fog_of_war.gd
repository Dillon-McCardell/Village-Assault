class_name FogOfWar
extends RefCounted

## Everything about fog of war: what each team has explored, what it sees now, and
## the mask drawn over the ground. Only underground tiles are ever fogged.
##
## Who owns what:
## - Explored: the host, for both teams. A client only holds its own team's copy,
##   applied from the host's reports and snapshots.
## - Seen now: worked out by each peer from the troops it knows. The host can ask for
##   either team, because hits and targets depend on it.
## - Mask and fade: each peer for its own screen. Nothing in the game reads them.
##
## Terrain stays in TerritoryManager. This only asks it questions, and is told about
## changes through reset(), forget_terrain() and refresh_around().
## See docs/architecture.md. Tests are in test_fog_of_war.gd.

## Someone explored new ground. Never emitted when applying the host's reports.
signal fog_revealed_for_team(team: int, tiles: Array, circles: Array)

const FOG_OVERLAY_SCRIPT: GDScript = preload("res://scripts/world/fog_of_war_overlay.gd")
const FOG_EXPLORED_OPACITY: float = 0.7
const FOG_VISION_APPEAR_SEC: float = 0.2
const FOG_VISION_RECEDE_SEC: float = 0.4
const FOG_REVEAL_RADIUS_TILES: int = 3
const FOG_MASK_PIXELS_PER_TILE: int = 4
const FOG_TRANSITION_UPDATE_INTERVAL_SEC: float = 0.05
const FOG_AIR_CACHE_LIMIT: int = 8192

var _territory: TerritoryManager
var _fog_of_war_enabled: bool = true
var _fog_local_team: int = GameState.Team.NONE
var _fog_exploration_images_by_team: Dictionary = {}
var _fog_current_sources_by_team: Dictionary = {}
## Underground air each vision circle reaches, keyed by snapped center and
## radius. Terrain changes clear it, since they change air connectivity.
var _fog_underground_air_cache: Dictionary = {}
## Exploration stamps already applied per team since the last terrain change.
## Exploration only ever grows, so re-stamping one of these is a no-op.
var _fog_stamped_exploration_by_team: Dictionary = {}
var _fog_current_source_signature: String = ""
var _fog_current_target_image: Image = null
## Mask-pixel rect covered by the current-vision target's stamps.
var _fog_current_target_bounds: Rect2i = Rect2i()
var _fog_current_display_image: Image = null
var _fog_transition_pixels: Array[Vector2i] = []
var _fog_transition_accumulator: float = 0.0
var _fog_overlay: CanvasItem = null
var _fog_mask_image: Image = null
var _fog_mask_texture: ImageTexture = null
var _fog_mask_texture_dirty: bool = false
## Bumped by every full mask rebuild. Ordinary movement must never move it.
var fog_mask_full_rebuild_count: int = 0

func _init(territory: TerritoryManager) -> void:
	_territory = territory

## Call every frame. The fade itself runs at a fixed, slower pace.
func advance(delta: float) -> void:
	_flush_fog_mask_texture()
	_fog_transition_accumulator += delta
	if _fog_transition_accumulator < FOG_TRANSITION_UPDATE_INTERVAL_SEC:
		return
	var transition_delta := _fog_transition_accumulator
	_fog_transition_accumulator = 0.0
	_update_fog_vision_transition(transition_delta)

## Forgets everything both teams know, for a new map.
func reset() -> void:
	_fog_transition_pixels.clear()
	_fog_current_target_bounds = Rect2i()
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

## Drops what was worked out from the old terrain. Call it whenever tiles open or
## close, or troops keep seeing the ground as it was.
func forget_terrain() -> void:
	_fog_underground_air_cache.clear()
	_fog_stamped_exploration_by_team.clear()

## Updates current vision and redraws the mask around one changed tile.
func refresh_around(tile: Vector2i) -> void:
	_rebuild_current_fog_vision_target()
	_refresh_fog_mask_region(_fog_tile_region(tile, 1))

## Redraws everything. Slow: only for a new layout, never while troops move.
func rebuild() -> void:
	_rebuild_current_fog_vision_target()
	_rebuild_fog_mask()

# What a player can see now. Gameplay reads these, so they never wait for the fade.

func get_current_fog_visibility_at_world_position(world_pos: Vector2, team: int) -> float:
	if not _fog_of_war_enabled:
		return 1.0
	if team == GameState.Team.NONE:
		return 0.0
	if not _is_underground_fog_candidate(_territory.world_to_tile(world_pos)):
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
	var tile := _territory.world_to_tile(world_pos)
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

func get_fog_alpha_at_world_position(world_pos: Vector2, team: int) -> float:
	if not _fog_of_war_enabled:
		return 0.0
	if team == GameState.Team.NONE:
		return 0.0
	if not _is_underground_fog_candidate(_territory.world_to_tile(world_pos)):
		return 0.0
	var explored := _sample_fog_strength_image(
		_fog_exploration_images_by_team.get(team) as Image,
		world_pos
	)
	var current := get_current_fog_visibility_at_world_position(world_pos, team)
	return _compose_fog_alpha(explored, current)

## Ground this team hasn't explored. Orders must treat every hidden tile alike, or a
## player could find gold and caves by clicking in the dark.
func is_hidden_from_team(tile_pos: Vector2i, team: int) -> bool:
	return _fog_of_war_enabled and team != GameState.Team.NONE \
		and _is_underground_fog_candidate(tile_pos) and not is_fog_revealed_to_team(tile_pos, team)

## Underground air the team has not explored yet.
func is_hidden_cave_air_tile_for_team(tile_pos: Vector2i, team: int) -> bool:
	if not _fog_of_war_enabled or team == GameState.Team.NONE:
		return false
	return _is_underground_air_fog_candidate(tile_pos) \
		and not is_fog_revealed_to_team(tile_pos, team)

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

func normalize_fog_sources(sources: Array) -> Array:
	var normalized: Array = []
	for raw_source in sources:
		if raw_source is Dictionary:
			var source := _normalize_fog_source(raw_source as Dictionary)
			if not source.is_empty():
				normalized.append(source)
	return normalized

# What each team has explored. The host decides it and sends it to that team's client.

func is_fog_revealed_to_team(tile_pos: Vector2i, team: int) -> bool:
	if not _territory.is_tile_in_bounds(tile_pos):
		return false
	if not _fog_of_war_enabled:
		return true
	return _sample_fog_strength_image(
		_fog_exploration_images_by_team.get(team) as Image,
		_territory.tile_to_world_center(tile_pos)
	) > 0.01

func reveal_fog_circle_for_team(
	team: int,
	center_tile: Vector2i,
	radius_tiles: float = FOG_REVEAL_RADIUS_TILES
) -> Array[Vector2i]:
	return reveal_fog_circle_at_world_for_team(
		team,
		_territory.tile_to_world_center(center_tile),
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
			source_dict["radius_tiles"] = float(source_dict.get("radius", 0.0)) / float(_territory.tile_size)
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
	if width != _territory.grid_width * FOG_MASK_PIXELS_PER_TILE \
			or height != _territory.grid_height * FOG_MASK_PIXELS_PER_TILE:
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
		image.fill_rect(rect, Color(1, 0, 0, 1))
		newly_revealed.append(tile)
	if refresh_if_local and team == _fog_local_team:
		for tile in newly_revealed:
			_refresh_fog_mask_region(_fog_tile_region(tile))
	return newly_revealed

func _get_or_create_fog_exploration_image(team: int) -> Image:
	var image := _fog_exploration_images_by_team.get(team) as Image
	var expected_size := Vector2i(
		maxi(1, _territory.grid_width * FOG_MASK_PIXELS_PER_TILE),
		maxi(1, _territory.grid_height * FOG_MASK_PIXELS_PER_TILE)
	)
	if image == null or image.get_size() != expected_size:
		image = _create_fog_strength_image()
		_fog_exploration_images_by_team[team] = image
	return image

# How far one troop sees: a circle of connected underground air, plus the face of
# the walls around it.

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
		var spacing_world := spacing_tiles * float(_territory.tile_size)
		center = center.snapped(Vector2(spacing_world, spacing_world))
	return {
		"center": center,
		"radius_tiles": radius_tiles,
		"wall_feather_tiles": maxf(0.0, float(raw_source.get("wall_feather_tiles", 1.0))),
		"edge_feather_tiles": maxf(0.0, float(raw_source.get("edge_feather_tiles", 1.0))),
		"stamp_spacing_tiles": spacing_tiles,
	}

## Underground air tiles connected to the source's center within its circle.
## Cached: most troops stand on the surface, where this is empty.
func _get_connected_air_lookup_for_source(source: Dictionary) -> Dictionary:
	var mask_step := float(_territory.tile_size) / float(FOG_MASK_PIXELS_PER_TILE)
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

func _find_connected_air_for_circle(center: Vector2, source: Dictionary) -> Dictionary:
	var radius_world := (
		float(source["radius_tiles"]) + float(source["edge_feather_tiles"]) * 0.5
	) * float(_territory.tile_size)
	var center_tile := _territory.world_to_tile(center)
	var start_tile := center_tile
	if not _territory.is_walkable_air_tile(start_tile):
		var nearest_distance := INF
		for x_offset in range(-1, 2):
			for y_offset in range(-1, 2):
				var candidate := center_tile + Vector2i(x_offset, y_offset)
				if not _territory.is_walkable_air_tile(candidate):
					continue
				var distance := center.distance_squared_to(_territory.tile_to_world_center(candidate))
				if distance < nearest_distance:
					nearest_distance = distance
					start_tile = candidate
	if not _territory.is_walkable_air_tile(start_tile):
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
			if _territory.is_walkable_air_tile(neighbor) \
					and _does_tile_intersect_fog_circle(neighbor, center, radius_world):
				frontier.append(neighbor)
	return connected

func _does_tile_intersect_fog_circle(
	tile_pos: Vector2i,
	center_world: Vector2,
	radius_world: float
) -> bool:
	var rect := Rect2(Vector2(tile_pos * _territory.tile_size), Vector2(_territory.tile_size, _territory.tile_size))
	var closest := Vector2(
		clampf(center_world.x, rect.position.x, rect.end.x),
		clampf(center_world.y, rect.position.y, rect.end.y)
	)
	return center_world.distance_squared_to(closest) <= radius_world * radius_world

func _get_fog_source_circle_strength(world_pos: Vector2, source: Dictionary) -> float:
	var center: Vector2 = source["center"]
	var radius := float(source["radius_tiles"]) * float(_territory.tile_size)
	var feather := maxf(1.0, float(source["edge_feather_tiles"]) * float(_territory.tile_size))
	return 1.0 - smoothstep(radius - feather * 0.5, radius + feather * 0.5, world_pos.distance_to(center))

func _get_fog_wall_strength(
	world_pos: Vector2,
	source: Dictionary,
	connected_air: Dictionary
) -> float:
	var wall_width := maxf(1.0, float(source["wall_feather_tiles"]) * float(_territory.tile_size))
	var nearest := INF
	# Only air tiles within the feather radius can contribute nonzero strength.
	# Avoid scanning the entire connected component for every mask pixel.
	var minimum := _territory.world_to_tile(world_pos - Vector2.ONE * wall_width)
	var maximum := _territory.world_to_tile(world_pos + Vector2.ONE * wall_width)
	for x in range(minimum.x, maximum.x + 1):
		for y in range(minimum.y, maximum.y + 1):
			var tile := Vector2i(x, y)
			if not connected_air.has(tile) or not _is_underground_air_fog_candidate(tile):
				continue
			var rect := Rect2(Vector2(tile * _territory.tile_size), Vector2(_territory.tile_size, _territory.tile_size))
			var closest := Vector2(
				clampf(world_pos.x, rect.position.x, rect.end.x),
				clampf(world_pos.y, rect.position.y, rect.end.y)
			)
			nearest = minf(nearest, world_pos.distance_to(closest))
	if nearest == INF:
		return 0.0
	var wall_strength := 1.0 - smoothstep(0.0, wall_width, nearest)
	return wall_strength * _get_fog_source_circle_strength(world_pos, source)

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
	var radius_world := float(source["radius_tiles"]) * float(_territory.tile_size)
	var edge_world := float(source["edge_feather_tiles"]) * float(_territory.tile_size)
	var wall_world := float(source["wall_feather_tiles"]) * float(_territory.tile_size)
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
	var reach: int = ceili(wall_width / float(_territory.tile_size))
	for tile_x in range(min_pixel.x / FOG_MASK_PIXELS_PER_TILE, max_pixel.x / FOG_MASK_PIXELS_PER_TILE + 1):
		for tile_y in range(min_pixel.y / FOG_MASK_PIXELS_PER_TILE, max_pixel.y / FOG_MASK_PIXELS_PER_TILE + 1):
			var tile := Vector2i(tile_x, tile_y)
			if not _is_underground_fog_candidate(tile):
				continue
			if underground_air.has(tile):
				tile_kind[tile] = 1
				continue
			if not _territory.has_ground_at_tile(tile):
				continue
			var rects: Array[Rect2] = []
			for dx in range(-reach, reach + 1):
				for dy in range(-reach, reach + 1):
					var neighbor := tile + Vector2i(dx, dy)
					if underground_air.has(neighbor):
						rects.append(Rect2(Vector2(neighbor * _territory.tile_size), Vector2(_territory.tile_size, _territory.tile_size)))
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

func _is_underground_fog_candidate(tile_pos: Vector2i) -> bool:
	if not _territory.is_tile_in_bounds(tile_pos):
		return false
	if tile_pos.y <= _territory._get_surface_height(tile_pos.x):
		return false
	return _territory.has_ground_at_tile(tile_pos) or _territory.is_underground_tile(tile_pos)

func _is_underground_air_fog_candidate(tile_pos: Vector2i) -> bool:
	if not _territory.is_tile_in_bounds(tile_pos):
		return false
	if tile_pos.y <= _territory._get_surface_height(tile_pos.x):
		return false
	return not _territory.has_ground_at_tile(tile_pos) and _territory.is_underground_tile(tile_pos)

func _is_fog_reveal_candidate(tile_pos: Vector2i) -> bool:
	return _is_underground_fog_candidate(tile_pos) or _territory.is_underground_tile(tile_pos)

# The picture on this peer's screen: a mask that fades toward what the local team sees.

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
		var duration := FOG_VISION_APPEAR_SEC if target > current \
			else FOG_VISION_RECEDE_SEC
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
	var inactive_alpha := lerpf(1.0, FOG_EXPLORED_OPACITY, clampf(explored, 0.0, 1.0))
	return inactive_alpha * (1.0 - clampf(current, 0.0, 1.0))

func _write_fog_mask_pixel(pixel: Vector2i, exploration: Image) -> void:
	var tile := pixel / FOG_MASK_PIXELS_PER_TILE
	if not _is_underground_fog_candidate(tile):
		return
	var sample_pixel := pixel
	if _territory.is_bedrock_tile(tile):
		# Bedrock is the floor of every deep dig. Light the whole row from the
		# tile above it so an exposed bottom reads clearly instead of fading to
		# black within its own tile. This is display-only, like the grass fade.
		sample_pixel.y = tile.y * FOG_MASK_PIXELS_PER_TILE - 1
	var alpha := _compose_fog_alpha(
		exploration.get_pixelv(sample_pixel).r, _fog_current_display_image.get_pixelv(sample_pixel).r
	)
	# Fade into the soil below the grass and around steps in the surface.
	# This is display-only. Never brighten ore or alter team vision.
	var depth := tile.y - _territory._get_surface_height(tile.x)
	if depth <= 2 and not _territory.is_ore_tile(tile):
		var local := _fog_mask_pixel_to_world(pixel) / float(_territory.tile_size) - Vector2(tile)
		var below_grass := float(depth - 1) + local.y
		var distance := below_grass
		for side in [-1, 1]:
			var x: int = tile.x + side
			if x < 0 or x >= _territory.grid_width:
				continue
			var dx := local.x if side < 0 else 1.0 - local.x
			var dy := maxf(0.0, tile.y + local.y - (_territory._get_surface_height(x) + 1))
			distance = minf(distance, Vector2(dx * 1.5, dy).length())
		# Return to full shadow before deeper strata and ore begin.
		alpha *= smoothstep(0.0, 1.5, maxf(distance, below_grass - 0.5))
	_fog_mask_image.set_pixelv(pixel, Color(0, 0, 0, alpha))
	# Incremental vision transitions only rewrite changed pixels, so refresh the
	# bedrock pixels that mirror this one whenever their source row updates.
	var bedrock_top := (_territory.grid_height - 1) * FOG_MASK_PIXELS_PER_TILE
	if pixel.y == bedrock_top - 1:
		for offset in range(FOG_MASK_PIXELS_PER_TILE):
			_write_fog_mask_pixel(Vector2i(pixel.x, bedrock_top + offset), exploration)

## Rewrites only the mask pixels inside `region`. Falls back to a full rebuild
## when the mask doesn't exist yet or no longer matches the map size.
func _refresh_fog_mask_region(region: Rect2i) -> void:
	var expected_size := Vector2i(
		maxi(1, _territory.grid_width * FOG_MASK_PIXELS_PER_TILE),
		maxi(1, _territory.grid_height * FOG_MASK_PIXELS_PER_TILE)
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

func _rebuild_fog_mask() -> void:
	fog_mask_full_rebuild_count += 1
	_fog_mask_texture_dirty = false
	_ensure_fog_overlay()
	var image_width: int = maxi(1, _territory.grid_width * FOG_MASK_PIXELS_PER_TILE)
	var image_height: int = maxi(1, _territory.grid_height * FOG_MASK_PIXELS_PER_TILE)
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

func _flush_fog_mask_texture() -> void:
	if not _fog_mask_texture_dirty or _fog_mask_image == null:
		return
	_fog_mask_texture_dirty = false
	if _fog_mask_texture == null or _fog_mask_texture.get_size() != Vector2(_fog_mask_image.get_size()):
		_fog_mask_texture = ImageTexture.create_from_image(_fog_mask_image)
	else:
		_fog_mask_texture.update(_fog_mask_image)
	_update_fog_overlay_visibility()

func _ensure_fog_overlay() -> void:
	if _fog_overlay != null and is_instance_valid(_fog_overlay):
		return
	_fog_overlay = _territory.get_node_or_null("FogOfWarOverlay") as CanvasItem
	if _fog_overlay == null:
		_fog_overlay = FOG_OVERLAY_SCRIPT.new() as CanvasItem
		_fog_overlay.name = "FogOfWarOverlay"
		_territory.add_child(_fog_overlay)
	_fog_overlay.z_as_relative = false
	_fog_overlay.z_index = TerritoryManager.FOG_OVERLAY_Z_INDEX

func _update_fog_overlay_visibility() -> void:
	_ensure_fog_overlay()
	var should_show: bool = _fog_of_war_enabled and _fog_local_team != GameState.Team.NONE
	if _fog_overlay.has_method("set_fog_texture"):
		_fog_overlay.set_fog_texture(_fog_mask_texture, _territory.get_world_pixel_rect(), should_show)

# Images and the mask grid.

func _create_fog_strength_image() -> Image:
	var image_width: int = maxi(1, _territory.grid_width * FOG_MASK_PIXELS_PER_TILE)
	var image_height: int = maxi(1, _territory.grid_height * FOG_MASK_PIXELS_PER_TILE)
	var image := Image.create(image_width, image_height, false, Image.FORMAT_R8)
	image.fill(Color(0, 0, 0, 1))
	return image

func _sample_fog_strength_image(image: Image, world_pos: Vector2) -> float:
	if image == null:
		return 0.0
	var mask_scale := float(FOG_MASK_PIXELS_PER_TILE) / float(_territory.tile_size)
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

func _world_to_fog_mask_pixel(world_pos: Vector2) -> Vector2i:
	var mask_scale := float(FOG_MASK_PIXELS_PER_TILE) / float(_territory.tile_size)
	return Vector2i(floor(world_pos.x * mask_scale), floor(world_pos.y * mask_scale))

func _fog_mask_pixel_to_world(pixel_pos: Vector2i) -> Vector2:
	var world_pixels_per_mask_pixel := float(_territory.tile_size) / float(FOG_MASK_PIXELS_PER_TILE)
	return (Vector2(pixel_pos) + Vector2(0.5, 0.5)) * world_pixels_per_mask_pixel

func _get_fog_mask_alpha_at_world(world_pos: Vector2) -> float:
	if _fog_mask_image == null:
		return 0.0
	var mask_scale := float(FOG_MASK_PIXELS_PER_TILE) / float(_territory.tile_size)
	var pixel_pos := Vector2i(floor(world_pos.x * mask_scale), floor(world_pos.y * mask_scale))
	pixel_pos.x = clampi(pixel_pos.x, 0, _fog_mask_image.get_width() - 1)
	pixel_pos.y = clampi(pixel_pos.y, 0, _fog_mask_image.get_height() - 1)
	return _fog_mask_image.get_pixelv(pixel_pos).a
