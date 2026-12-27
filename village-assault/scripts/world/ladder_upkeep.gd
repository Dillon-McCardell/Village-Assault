class_name LadderUpkeep
extends RefCounted

## Finds ladders that no longer lead anywhere, so finished digs don't stay
## cluttered. A ladder earns its place on the shortest climb between two levels of
## walkable ground, as a bridge over a gap, on the way to ore still to be mined, or
## when it stands on the ground against terrain, like one in an unfinished shaft.
## Anything else falls apart once it has been unused for a moment.

const CHECK_INTERVAL_SEC: float = 0.5
const GRACE_SEC: float = 2.0
## Ground this many rows apart needs a ladder. One row is only a step.
const LEVEL_ROWS: int = 2

var _territory: TerritoryManager
var _since_check: float = 0.0
## Tiles whose terrain, ore or ladder changed since the last check. Only ladders
## near them are looked at again, so a big mine costs no more than a small one.
var _changed: Dictionary = {}
var _loose: Dictionary = {}
## Groups of touching loose ladders, each a Dictionary used as a tile set.
var _loose_groups: Array[Dictionary] = []
var _loose_sec: Dictionary = {}

func _init(territory: TerritoryManager) -> void:
	_territory = territory

func note_change(tile: Vector2i) -> void:
	_changed[tile] = true
	_loose.erase(tile)

func reset() -> void:
	_changed.clear()
	_loose.clear()
	for ladder in _territory.get_ladder_tiles():
		_changed[ladder] = true

## Returns the ladders that fall now. Troops keep the ones they are on standing.
func advance(delta: float, troops: Array[Node]) -> Array[Vector2i]:
	var fallen: Array[Vector2i] = []
	_since_check += delta
	if _since_check < CHECK_INTERVAL_SEC:
		return fallen
	var elapsed := _since_check
	_since_check = 0.0
	if not _changed.is_empty():
		var nearby := _get_ladders_near_changes()
		_changed.clear()
		for ladder: Vector2i in nearby:
			_loose.erase(ladder)
		_loose.merge(find_loose_ladders(nearby.keys()))
		_loose_groups = _group(_loose)
	var loose_sec: Dictionary = {}
	if not _loose_groups.is_empty():
		var used := _get_tiles_in_use(troops)
		for group in _loose_groups:
			if group.keys().any(func(tile: Vector2i) -> bool: return used.has(tile)):
				continue
			for tile: Vector2i in group:
				loose_sec[tile] = float(_loose_sec.get(tile, 0.0)) + elapsed
				if loose_sec[tile] > GRACE_SEC:
					fallen.append(tile)
	_loose_sec = loose_sec
	return fallen

## `ladders` must include every ladder that touches one of them.
func find_loose_ladders(ladders: Array) -> Dictionary:
	var loose: Dictionary = {}
	# Every spot a troop can only hold because of a ladder: in it or on top of it.
	var spots: Dictionary = {}
	for ladder: Vector2i in ladders:
		loose[ladder] = true
	for ladder: Vector2i in ladders:
		if _is_ground(ladder):
			for anchored in _get_anchored_column(ladder):
				loose.erase(anchored)
	for ladder: Vector2i in ladders:
		for spot in [ladder, ladder + Vector2i.UP]:
			if _territory.is_walkable_air_tile(spot):
				spots[spot] = _get_landing_rows(spot)
	var ore_climbs: Dictionary = {}
	var climbs: Array[Array] = []
	for spot: Vector2i in spots:
		var rows: PackedInt32Array = spots[spot]
		# The top of a useful climb steps off onto ground beside or above it.
		if not rows.is_empty() and rows[0] <= spot.y and not _is_ground(spot):
			climbs.append(_find_climb(spot, spots, rows[0] + LEVEL_ROWS))
			if _is_ground(spot + Vector2i.LEFT):
				climbs.append(_find_bridge(spot, spots))
		# One way up is enough for each ore, however many spots it can be mined from.
		for ore in _get_known_ore_in_reach(spot):
			var climb := _find_climb(spot, spots, 0)
			if not climb.is_empty() and (not ore_climbs.has(ore) or climb.size() < ore_climbs[ore].size()):
				ore_climbs[ore] = climb
	climbs.append_array(ore_climbs.values())
	for climb in climbs:
		for step: Vector2i in climb:
			loose.erase(step if _territory.has_ladder(step) else step + Vector2i.DOWN)
		# Keep the bottom rung, though the ground is already within a step.
		if not climb.is_empty():
			loose.erase(climb[0] + Vector2i.DOWN)
	return loose

## The unbroken ladders standing on a ground tile, if any above the lowest touches
## terrain at its side. Otherwise nothing.
func _get_anchored_column(lowest: Vector2i) -> Array[Vector2i]:
	var column: Array[Vector2i] = [lowest]
	var touches_terrain := false
	var ladder := lowest + Vector2i.UP
	while _territory.has_ladder(ladder):
		column.append(ladder)
		touches_terrain = touches_terrain or _territory.has_ground_at_tile(ladder + Vector2i.LEFT) \
			or _territory.has_ground_at_tile(ladder + Vector2i.RIGHT)
		ladder += Vector2i.UP
	if not touches_terrain:
		column.clear()
	return column

## Straight across a gap from ground on the left of `start` to ground on the right.
func _find_bridge(start: Vector2i, spots: Dictionary) -> Array[Vector2i]:
	var bridge: Array[Vector2i] = []
	var spot := start
	while spots.has(spot) and not _is_ground(spot):
		bridge.append(spot)
		spot += Vector2i.RIGHT
	if not _is_ground(spot):
		bridge.clear()
	return bridge

## Shortest way over ladders from `start` to ground at `lowest_row` or below,
## listed from the bottom up.
func _find_climb(start: Vector2i, spots: Dictionary, lowest_row: int) -> Array[Vector2i]:
	var frontier: Array[Vector2i] = [start]
	var previous: Dictionary = {start: start}
	var index := 0
	while index < frontier.size():
		var spot := frontier[index]
		index += 1
		var rows: PackedInt32Array = spots[spot]
		if not rows.is_empty() and rows[-1] >= lowest_row:
			var climb: Array[Vector2i] = [spot]
			while spot != start:
				spot = previous[spot]
				climb.append(spot)
			return climb
		for offset: Vector2i in [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]:
			var next := spot + offset
			if not spots.has(next) or previous.has(next) or _is_ground(next):
				continue
			previous[next] = spot
			frontier.append(next)
	return []

## Rows of the ground within one step of a spot, lowest number (highest) first.
func _get_landing_rows(spot: Vector2i) -> PackedInt32Array:
	var rows := PackedInt32Array()
	for tile in [spot, spot + Vector2i.DOWN]:
		if _is_ground(tile):
			rows.append(tile.y)
	for side: Vector2i in [spot + Vector2i.LEFT, spot + Vector2i.RIGHT]:
		if _territory.is_walkable_air_tile(side):
			for tile in [side, side + Vector2i.DOWN]:
				if _is_ground(tile):
					rows.append(tile.y)
		elif _is_ground(side + Vector2i.UP) and _territory.is_walkable_air_tile(spot + Vector2i.UP):
			rows.append(side.y - 1)
	rows.sort()
	return rows

func _is_ground(tile: Vector2i) -> bool:
	return _territory.is_walkable_air_tile(tile) and _territory.has_ground_at_tile(tile + Vector2i.DOWN)

func _get_known_ore_in_reach(spot: Vector2i) -> Array[Vector2i]:
	var found: Array[Vector2i] = []
	for x in range(-1, 2):
		for y in range(-1, 2):
			var ore := spot + Vector2i(x, y)
			if _territory.is_ore_tile(ore) and (_territory.is_ore_revealed_to_team(ore, GameState.Team.LEFT) \
					or _territory.is_ore_revealed_to_team(ore, GameState.Team.RIGHT)) \
					and _territory.get_miner_attack_tiles(ore).has(spot):
				found.append(ore)
	return found

func _get_ladders_near_changes() -> Dictionary:
	var found: Dictionary = {}
	var frontier: Array[Vector2i] = []
	for changed: Vector2i in _changed:
		for x in range(-2, 3):
			for y in range(-3, 4):
				var tile := changed + Vector2i(x, y)
				if _territory.has_ladder(tile) and not found.has(tile):
					found[tile] = true
					frontier.append(tile)
	while not frontier.is_empty():
		var ladder: Vector2i = frontier.pop_back()
		for x in range(-1, 2):
			for y in range(-2, 3):
				var tile := ladder + Vector2i(x, y)
				if _territory.has_ladder(tile) and not found.has(tile):
					found[tile] = true
					frontier.append(tile)
	return found

func _group(tiles: Dictionary) -> Array[Dictionary]:
	var groups: Array[Dictionary] = []
	var left := tiles.duplicate()
	while not left.is_empty():
		var frontier: Array[Vector2i] = [left.keys()[0]]
		var group: Dictionary = {}
		left.erase(frontier[0])
		while not frontier.is_empty():
			var tile: Vector2i = frontier.pop_back()
			group[tile] = true
			for x in range(-1, 2):
				for y in range(-2, 3):
					var near := tile + Vector2i(x, y)
					if left.erase(near):
						frontier.append(near)
		groups.append(group)
	return groups

## Ladder tiles troops hang from or stand on. Walking past one doesn't count.
func _get_tiles_in_use(troops: Array[Node]) -> Dictionary:
	var used: Dictionary = {}
	for troop: Node2D in troops:
		var half_width := float(troop._troop_occupancy_width_tiles * _territory.tile_size) * 0.5 - 1.0
		var first := _territory.world_to_tile(troop.position + Vector2(-half_width, -1.0))
		var last_x := _territory.world_to_tile(troop.position + Vector2(half_width, -1.0)).x
		var on_ground := is_zero_approx(fposmod(troop.position.y, _territory.tile_size)) \
			and range(first.x, last_x + 1).any(func(x: int) -> bool: return _is_ground(Vector2i(x, first.y)))
		if on_ground:
			continue
		for x in range(first.x, last_x + 1):
			for y in range(first.y - 1, first.y + 2):
				used[Vector2i(x, y)] = true
	return used
