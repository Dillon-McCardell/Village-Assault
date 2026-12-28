class_name MapGenerator
extends RefCounted

## Makes a new map from its size and seed: ground height, caves, overhangs and gold.
## The host sends only the seed, and both players build the same map from it, so nothing
## here may depend on anything else. test_map_generator.gd holds maps to compare against.
##
## This is the map as it starts. TerritoryManager keeps what digging does to it.

const GOLD_SEED_SALT: int = 7919

var base_flat_width: int = 10
var base_surface_height: int = 8
var min_surface_height: int = 3
var max_surface_height: int = 12
var roughness: float = 0.6
var max_step: int = 2
var smooth_passes: int = 1
var cave_density: float = 0.6
var overhang_density: float = 0.55
var gold_min_depth_below_surface: int = 3
var gold_window_size: int = 10
var gold_max_per_window: int = 2
var gold_target_ratio: float = 0.03

var width: int = 0
var height: int = 0
## The row of the grass in each column.
var surface: Array[int] = []
## The rest are Dictionaries used as sets of tiles.
var cave_tiles: Dictionary = {}
var overhang_tiles: Dictionary = {}
var gold_tiles: Dictionary = {}
## Rock seen behind open air: inside caves, and in the hollow under an overhang.
var cave_background_tiles: Dictionary = {}
var overhang_background_tiles: Dictionary = {}
var _noise: TerrainNoise

func generate(map_width: int, map_height: int, noise: TerrainNoise) -> void:
	_start(map_width, map_height)
	_noise = noise
	surface = _make_heights()
	_make_features()
	gold_tiles = _make_gold()

## A bare map with exactly this surface, for tests and scripted scenarios.
func use_surface(map_height: int, surface_heights: Array[int]) -> void:
	_start(surface_heights.size(), map_height)
	surface = surface_heights.duplicate()

func _start(map_width: int, map_height: int) -> void:
	width = map_width
	height = map_height
	surface = []
	for tiles: Dictionary in [cave_tiles, overhang_tiles, gold_tiles, cave_background_tiles, overhang_background_tiles]:
		tiles.clear()

# Ground height

func _make_heights() -> Array[int]:
	var heights: Array[int] = []
	heights.resize(width)
	var base_height: int = int(clamp(base_surface_height, min_surface_height, max_surface_height))
	var flat_width: int = get_flat_width()
	var rise_range: float = float(maxi(0, base_height - min_surface_height))
	var sink_range: float = float(maxi(0, max_surface_height - base_height))
	var rough: float = clampf(roughness, 0.0, 1.0)
	for x in range(width):
		if _is_in_flat_pad(x, flat_width):
			heights[x] = base_height
			continue
		# Elevation above the base pads: rolling hills plus occasional ridged
		# mountains where a slow mask allows them.
		var broad: float = _noise.smooth_1d(x, 401, 22)
		var rolling: float = _noise.smooth_1d(x, 409, 9) * 0.55 + _noise.smooth_1d(x, 419, 4) * 0.3 * rough
		var ridge: float = 1.0 - absf(_noise.smooth_1d(x, 431, 13))
		var mountain_mask: float = clampf((_noise.smooth_1d(x, 433, 27) + 0.2) * 1.5, 0.0, 1.0)
		var elevation: float = ridge * ridge * mountain_mask * 1.1 + broad * 0.4 + rolling * 0.5
		var offset: float = elevation * (rise_range if elevation > 0.0 else sink_range)
		heights[x] = int(clamp(int(round(base_height - offset)), min_surface_height, max_surface_height))
	var passes: int = int(max(0, smooth_passes))
	for pass_index in range(passes):
		heights = _smooth_heights(heights)
	_apply_flat_pads(heights, base_height, flat_width)
	_limit_surface_slope(heights, base_height, flat_width, get_step_limit())
	return heights

## Clamp every column to within `step` of its neighbors, ramping out of the flat
## pads. The pad-distance cap keeps the constraint satisfiable, so the forward
## and backward passes settle quickly.
func _limit_surface_slope(heights: Array[int], base_height: int, flat_width: int, step: int) -> void:
	for x in range(width):
		if _is_in_flat_pad(x, flat_width):
			continue
		var pad_distance: int = mini(x - (flat_width - 1), (width - flat_width) - x)
		heights[x] = clampi(heights[x], base_height - step * pad_distance, base_height + step * pad_distance)
	for _pass in range(8):
		var changed := false
		for x in range(1, width):
			if _is_in_flat_pad(x, flat_width):
				continue
			var limited: int = clampi(heights[x], heights[x - 1] - step, heights[x - 1] + step)
			changed = changed or limited != heights[x]
			heights[x] = limited
		for x in range(width - 2, -1, -1):
			if _is_in_flat_pad(x, flat_width):
				continue
			var limited: int = clampi(heights[x], heights[x + 1] - step, heights[x + 1] + step)
			changed = changed or limited != heights[x]
			heights[x] = limited
		if not changed:
			break

func _smooth_heights(source: Array[int]) -> Array[int]:
	var smoothed: Array[int] = []
	smoothed.resize(width)
	var flat_width: int = get_flat_width()
	for x in range(width):
		if _is_in_flat_pad(x, flat_width):
			smoothed[x] = source[x]
			continue
		var left_index: int = int(clamp(x - 1, 0, width - 1))
		var right_index: int = int(clamp(x + 1, 0, width - 1))
		var left: int = source[left_index]
		var center: int = source[x]
		var right: int = source[right_index]
		var avg: int = int(round((left + center + right) / 3.0))
		smoothed[x] = int(clamp(avg, min_surface_height, max_surface_height))
	return smoothed

func _apply_flat_pads(heights: Array[int], base_height: int, flat_width: int) -> void:
	for i in range(flat_width):
		var left_index: int = i
		var right_index: int = width - 1 - i
		heights[left_index] = base_height
		heights[right_index] = base_height

func _is_in_flat_pad(x: int, flat_width: int) -> bool:
	return x < flat_width or x >= width - flat_width

func get_flat_width() -> int:
	var max_width: int = int(max(1.0, floor(width / 2.0)))
	return int(clamp(base_flat_width, 1, max_width))

func get_surface_height(x: int) -> int:
	return surface[x]

## Largest surface step every troop in TerritoryManager.TROOP_FOOTPRINTS can both climb and
## drop, so the generated surface never strands a footprint between bases.
func get_step_limit() -> int:
	var limit: int = maxi(0, max_step)
	for footprint in TerritoryManager.TROOP_FOOTPRINTS:
		limit = mini(limit, mini(
			TerritoryManager.get_troop_max_climb_tiles(footprint.y),
			TerritoryManager.get_troop_max_drop_tiles(footprint.y)
		))
	return limit

# Caves and overhangs

func _make_features() -> void:
	if width < 20 or height < 14:
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = _noise.map_seed + 15485863
	var flat_width: int = get_flat_width()
	var min_x: int = flat_width + 2
	var max_x: int = width - flat_width - 3
	if min_x >= max_x:
		return
	_make_caves(rng, min_x, max_x)
	_make_overhangs(rng, min_x, max_x)

func _make_caves(rng: RandomNumberGenerator, min_x: int, max_x: int) -> void:
	var usable_depth: int = max(1, height - max_surface_height)
	var depth_scale: float = max(1.0, float(usable_depth) / 24.0)
	var cave_count: int = int(ceil(float(width) / 42.0 * depth_scale * cave_density))
	var max_cave_count: int = max(
		1,
		floori(float(width) / 20.0) + floori(float(usable_depth) / 24.0)
	)
	cave_count = int(clamp(cave_count, 0, max_cave_count))
	for cave_index in range(cave_count):
		var direction: int = -1 if rng.randf() < 0.5 else 1
		var center := Vector2i(rng.randi_range(min_x, max_x), 0)
		var surface_y: int = get_surface_height(center.x)
		var min_y: int = surface_y + 6
		var max_y: int = height - 3
		if min_y > max_y:
			continue
		var depth_progress: float = (
			float(cave_index) + rng.randf_range(0.2, 0.8)
		) / float(max(1, cave_count))
		center.y = int(round(lerp(float(min_y), float(max_y), depth_progress)))
		var segment_count: int = rng.randi_range(4, 7) + floori(float(height) / 36.0)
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
			var next_min_y: int = get_surface_height(center.x) + 6
			center.y = int(clamp(center.y + rng.randi_range(-1, 1), next_min_y, height - 3))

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
		var column_surface_y: int = get_surface_height(x)
		for y in range(center.y - radius_y, center.y + radius_y + 1):
			if y < column_surface_y + 5 or y >= height - 1:
				continue
			var nx: float = float(x - center.x) / float(max(1, radius_x))
			var ny: float = float(y - center.y) / float(max(1, radius_y))
			var edge_noise: float = float(_noise.hash_tile(Vector2i(x, y), 31) % 100) / 100.0
			if nx * nx + ny * ny > 1.0 + edge_noise * 0.22:
				continue
			var tile := Vector2i(x, y)
			cave_tiles[tile] = true
			cave_background_tiles[tile] = true

## Lowest row a solid overhang tile may occupy in column x while every troop in
## TerritoryManager.TROOP_FOOTPRINTS can still walk, climb and drop beneath it. A body overlapping
## column x stands on a column within width - 1 tiles of it. A drop in
## get_troop_walk_target() first tests the body one column ahead at the height
## it is leaving, so the window widens by one more column on each side. The
## highest surface in that window bounds how high a troop's head can reach.
func get_overhang_clearance_floor_y(x: int) -> int:
	var floor_y: int = height
	for footprint in TerritoryManager.TROOP_FOOTPRINTS:
		var highest_surface_y: int = height
		var reach: int = footprint.x
		for neighbor_x in range(x - reach, x + reach + 1):
			if neighbor_x < 0 or neighbor_x >= width:
				continue
			highest_surface_y = mini(highest_surface_y, get_surface_height(neighbor_x))
		floor_y = mini(floor_y, highest_surface_y - footprint.y - 1)
	return floor_y

## Overhangs read as the roof of a rock shelter: an organic solid cap whose
## underside hugs the troop clearance floor, with a background rock wall filling
## everything beneath it and sloping out past both ends to the ground. Nothing
## solid touches the walkway, so the passage stays open for every footprint.
func _make_overhangs(rng: RandomNumberGenerator, min_x: int, max_x: int) -> void:
	# Roughly one overhang per 24 columns at full density, never overlapping.
	var max_count: int = maxi(0, floori(float(max_x - min_x + 1) / 12.0))
	var overhang_count: int = int(round(float(width) / 24.0 * overhang_density * rng.randf_range(0.75, 1.35)))
	overhang_count = clampi(overhang_count, 0, mini(6, max_count))
	var claimed: Array[Vector2i] = []
	for _i in range(overhang_count):
		var span_width: int = rng.randi_range(7, 14)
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
			var candidate: int = rng.randi_range(min_x, max(min_x, max_x - span_width + 1))
			if _overhang_span_overlaps(claimed, candidate - 3, candidate + span_width + 2):
				continue
			var candidate_end: int = min(max_x, candidate + span_width - 1)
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
				if y < get_surface_height(x) - 1:
					overhang_tiles[Vector2i(x, y)] = true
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
		var underside_noise: float = _noise.smooth_1d(x, salt, 3) * 0.6
		var bottom_y: int = floor_y - int(round(maxf(0.0, envelope * float(params["arch_rise"]) + underside_noise)))
		bottom_y = clampi(bottom_y, mini(2, floor_y), floor_y)
		var top_noise: float = _noise.smooth_1d(x, salt + 1, 4) * 1.1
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
		for y in range(int(bottoms[x]) + 1, get_surface_height(x)):
			_add_overhang_background(Vector2i(x, y))
	for side in [-1, 1]:
		var edge_x: int = start_x if side < 0 else end_x
		var slope: float = params["left_slope"] if side < 0 else params["right_slope"]
		var start_row: float = float(bottoms[edge_x])
		for distance in range(1, width):
			var x: int = edge_x + side * distance
			if x < 0 or x >= width:
				break
			# Weathered, uneven talus rather than an even staircase.
			var jitter: float = _noise.smooth_1d(x, salt + 7, 2) * 1.2
			var top_y: int = int(round(start_row + float(distance) * slope + jitter))
			if top_y >= get_surface_height(x):
				break
			for y in range(top_y, get_surface_height(x)):
				_add_overhang_background(Vector2i(x, y))

func _add_overhang_background(tile: Vector2i) -> void:
	if not overhang_tiles.has(tile):
		overhang_background_tiles[tile] = true

# Gold

func _make_gold() -> Dictionary:
	var gold: Dictionary = {}
	var eligible_tiles: Array[Vector2i] = _get_eligible_gold_tiles()
	if eligible_tiles.is_empty():
		return gold
	var target_count: int = int(round(eligible_tiles.size() * gold_target_ratio))
	if gold_target_ratio > 0.0:
		target_count = max(target_count, 1)
	target_count = int(clamp(target_count, 0, eligible_tiles.size()))
	if target_count == 0:
		return gold
	var rng := RandomNumberGenerator.new()
	rng.seed = _noise.map_seed + GOLD_SEED_SALT
	_shuffle_tiles(eligible_tiles, rng)
	for tile in eligible_tiles:
		if gold.size() >= target_count:
			break
		if _can_place_gold_at(tile, gold):
			gold[tile] = true
	return gold

func _get_eligible_gold_tiles() -> Array[Vector2i]:
	var eligible_tiles: Array[Vector2i] = []
	var min_depth: int = max(0, gold_min_depth_below_surface)
	for x in range(width):
		var start_y: int = get_surface_height(x) + min_depth
		for y in range(start_y, height - 1):
			var tile := Vector2i(x, y)
			if cave_tiles.has(tile):
				continue
			eligible_tiles.append(tile)
	return eligible_tiles

func _shuffle_tiles(tiles: Array[Vector2i], rng: RandomNumberGenerator) -> void:
	for i in range(tiles.size() - 1, 0, -1):
		var swap_index: int = rng.randi_range(0, i)
		var tmp: Vector2i = tiles[i]
		tiles[i] = tiles[swap_index]
		tiles[swap_index] = tmp

func _can_place_gold_at(tile: Vector2i, gold: Dictionary) -> bool:
	var max_gold: int = max(0, gold_max_per_window)
	if max_gold <= 0:
		return false
	var window_width: int = min(max(1, gold_window_size), width)
	var window_height: int = min(max(1, gold_window_size), height)
	var min_window_x: int = max(0, tile.x - window_width + 1)
	var max_window_x: int = min(tile.x, width - window_width)
	var min_window_y: int = max(0, tile.y - window_height + 1)
	var max_window_y: int = min(tile.y, height - window_height)
	for window_x in range(min_window_x, max_window_x + 1):
		for window_y in range(min_window_y, max_window_y + 1):
			var count: int = 0
			for raw_existing_tile in gold.keys():
				var existing_tile: Vector2i = raw_existing_tile
				if existing_tile.x < window_x or existing_tile.x >= window_x + window_width:
					continue
				if existing_tile.y < window_y or existing_tile.y >= window_y + window_height:
					continue
				count += 1
				if count >= max_gold:
					return false
	return true
