class_name TroopCrowd
extends Node

## Makes troops that gather in one spot look like a crowd. Their real positions
## may coincide, so that as many can fight at once as reach the enemy; this only
## decides where each one is drawn. Both peers work it out from replicated
## positions and unit ids, so they agree without sending anything.
##
## Walking troops are really spaced out: the host slows whoever is too close
## behind another, so a group takes steps and ladders one after the other.

## Distance between neighbors who are walking or standing.
@export_range(0.0, 32.0, 0.5) var gap: float = 6.0
## Bigger groups stand closer together rather than spreading wider than this.
@export_range(0.0, 256.0, 1.0) var max_width: float = 60.0
## In a fight a group bunches up behind its front troop instead, so nobody is seen
## hitting an enemy from further away than a weapon could reach. The last one is at
## most `fight_width` behind the first: less than one Grunt.
@export_range(0.0, 32.0, 0.5) var fight_gap: float = 4.0
@export_range(0.0, 64.0, 1.0) var fight_width: float = 12.0
## They start bunching up when an enemy is this close.
@export_range(0.0, 256.0, 1.0) var brace_range: float = 48.0
@export_range(0.02, 1.0, 0.01) var update_interval: float = 0.1

## Troops further apart than this don't affect each other.
const SPLIT_DISTANCE: float = 32.0
## Someone this close makes a troop part of a crowd, with a place in its depth.
const NEIGHBOR_DISTANCE: float = 12.0
## How far a body may reach over a wall's edge, and the feet toward a ledge's.
const WALL_OVERLAP: float = 2.0
const LEDGE_MARGIN: float = 4.0
## Rows of depth by unit id: pixels lower on screen, and drawing order. Troops
## bought together have consecutive ids, so neighbors rarely share a row.
const DEPTH_Y: Array[float] = [0.0, 1.0, 3.0, 0.0, 2.0]
const DEPTH_Z: Array[int] = [0, 2, 4, 1, 3]
## On a step or ladder there is no room to spread, so troops in exactly the same
## spot only shift by this much, by unit id.
const NUDGE_X: Array[float] = [0.0, 2.0, -2.0, 1.0, -1.0]
const NUDGE_DISTANCE: float = 2.0
## Each troop bunched up behind another walks this much slower than the one ahead.
const PACE_STEP: float = 0.1
const MIN_PACE: float = 0.4

var _remaining: float = 0.0

@onready var _game: Node = get_parent()

func _physics_process(delta: float) -> void:
	_remaining -= delta
	if _remaining <= 0.0:
		_remaining = update_interval
		update()

func update() -> void:
	var territory: TerritoryManager = _game.territory_manager
	var troops: Array[Node] = _game.units_root.get_children()
	# Sorting by level, x and unit id puts neighbors side by side in a stable order.
	var keys := PackedVector4Array()
	var fixed := PackedVector4Array()
	for index in range(troops.size()):
		var troop: Node2D = troops[index]
		if troop.is_queued_for_deletion() or not troop.is_alive():
			continue
		troop.march_pace = 1.0
		if not troop.can_stand_aside():
			fixed.append(Vector4(roundf(troop.position.x) * 4.0 + troop.team, troop.position.y, troop.unit_id, index))
			continue
		var level: float = roundf(troop.position.y / territory.tile_size) * 4.0 + troop.team
		keys.append(Vector4(level, troop.position.x, troop.unit_id, index))
	keys.sort()
	var first := 0
	while first < keys.size():
		first = _arrange_from(keys, first, troops, territory)
	fixed.sort()
	for index in range(fixed.size()):
		var spot := fixed[index]
		var stacked := (index > 0 and _is_stacked(spot, fixed[index - 1])) \
			or (index + 1 < fixed.size() and _is_stacked(spot, fixed[index + 1]))
		var nudge := NUDGE_X[posmod(int(spot.z), NUDGE_X.size())] if stacked else 0.0
		(troops[int(spot.w)] as Node2D).set_crowd_goal(nudge, 0.0, 0)

func _is_stacked(spot: Vector4, other: Vector4) -> bool:
	return spot.x == other.x and absf(spot.y - other.y) < NUDGE_DISTANCE

## Places the crowd starting at `first` and returns where the next one starts.
func _arrange_from(keys: PackedVector4Array, first: int, troops: Array[Node], territory: TerritoryManager) -> int:
	var last := first
	while last + 1 < keys.size() and keys[last + 1].x == keys[first].x \
			and keys[last + 1].y - keys[last].y <= SPLIT_DISTANCE:
		last += 1
	if last == first:
		(troops[int(keys[first].w)] as Node2D).set_crowd_goal(0.0, 0.0, 0)
		return last + 1
	var crowd: Array[Node2D] = []
	var height := 1
	for index in range(first, last + 1):
		var troop: Node2D = troops[int(keys[index].w)]
		crowd.append(troop)
		height = maxi(height, troop._troop_occupancy_height_tiles)
	var ground := _find_ground(crowd, height, territory)
	# A wall or a gap in the ground separates whoever is beyond it.
	while crowd.size() > 1 and crowd[-1].position.x > ground.z:
		crowd.pop_back()
	_place(crowd, ground.x, ground.y)
	_set_paces(crowd)
	return first + crowd.size()

## Where the feet may be drawn: left limit, right limit, and how far the level
## ground beneath the first troop really reaches.
func _find_ground(crowd: Array[Node2D], height: int, territory: TerritoryManager) -> Vector3:
	var size := float(territory.tile_size)
	var start := territory.world_to_tile(crowd[0].position - Vector2(0.0, 1.0))
	var reach := ceili(max_width / size)
	var left := start
	while start.x - left.x < reach and _is_floor(left + Vector2i.LEFT, height, territory):
		left.x -= 1
	var right := start
	var end := floori(crowd[-1].position.x / size) + reach
	while right.x < end and _is_floor(right + Vector2i.RIGHT, height, territory):
		right.x += 1
	return Vector3(
		left.x * size + _get_edge_margin(left + Vector2i.LEFT, height, territory),
		(right.x + 1) * size - _get_edge_margin(right + Vector2i.RIGHT, height, territory),
		(right.x + 1) * size
	)

func _is_floor(tile: Vector2i, height: int, territory: TerritoryManager) -> bool:
	return territory.has_ground_at_tile(tile + Vector2i.DOWN) and _is_open(tile, height, territory)

func _is_open(tile: Vector2i, height: int, territory: TerritoryManager) -> bool:
	for y in range(height):
		var body := tile + Vector2i(0, -y)
		if territory.has_ground_at_tile(body) or body.x < 0 or body.x >= territory.grid_width:
			return false
	return true

func _get_edge_margin(beyond: Vector2i, height: int, territory: TerritoryManager) -> float:
	return LEDGE_MARGIN if _is_open(beyond, height, territory) \
		else territory.tile_size * 0.5 - WALL_OVERLAP

func _place(crowd: Array[Node2D], low: float, high: float) -> void:
	var count := crowd.size()
	var real := PackedFloat32Array()
	for troop in crowd:
		real.append(troop.position.x)
	var front := _get_front(crowd)
	var drawn: PackedFloat32Array
	if front == 0:
		var spread := maxf(max_width, real[-1] - real[0]) / float(count - 1)
		drawn = _space_evenly(real, minf(minf(gap, spread), (high - low) / float(count - 1)), low, high)
	else:
		# Only those with a short reach have to squeeze in.
		var fights_up_close := crowd.any(func(troop: Node2D) -> bool: return troop.attack_range <= brace_range)
		var width := fight_width if fights_up_close else max_width
		drawn = _line_up(real, minf(fight_gap, width / float(count - 1)), front, low if front > 0 else high)
	for index in range(count):
		var troop := crowd[index]
		var x := real[index]
		var crowded := (index > 0 and x - real[index - 1] <= NEIGHBOR_DISTANCE) \
			or (index + 1 < count and real[index + 1] - x <= NEIGHBOR_DISTANCE)
		if not crowded:
			troop.set_crowd_goal(drawn[index] - x, 0.0, 0)
			continue
		# Big troops go at the back, where they don't hide the others.
		var row := posmod(troop.unit_id, DEPTH_Y.size())
		var layer := 0
		if troop._troop_occupancy_width_tiles == 1:
			layer = 1 if troop._troop_occupancy_height_tiles > 1 else 2
		troop.set_crowd_goal(drawn[index] - x, DEPTH_Y[row], layer * DEPTH_Z.size() + DEPTH_Z[row])

## The side a group faces while it fights or is about to: 1 right, -1 left, or 0
## when nobody is near.
func _get_front(crowd: Array[Node2D]) -> int:
	var middle := (crowd[0].position + crowd[-1].position) * 0.5
	var reach := brace_range + (crowd[-1].position.x - crowd[0].position.x) * 0.5
	var enemy: Node2D = _game.enemies.find_in_range(crowd[0].team, middle, reach)
	if enemy != null and absf(enemy.position.x - middle.x) > LEDGE_MARGIN:
		return 1 if enemy.position.x > middle.x else -1
	for troop in crowd:
		# Attacking a Hall, which isn't a troop.
		if troop.current_status == troop.TroopStatus.ENGAGING_ENEMY and troop.attack_range <= brace_range:
			return troop.get_facing()
	return 0

## The closest positions to the real ones that are at least `spacing` apart, so
## troops that are already spaced out don't move.
func _space_evenly(real: PackedFloat32Array, spacing: float, low: float, high: float) -> PackedFloat32Array:
	# Neighbors that are too close merge into a block around their average.
	var totals := PackedFloat32Array()
	var sizes := PackedInt32Array()
	for index in range(real.size()):
		var total := real[index] - index * spacing
		var size := 1
		while not totals.is_empty() and totals[-1] / sizes[-1] > total / size:
			total += totals[-1]
			size += sizes[-1]
			totals.remove_at(totals.size() - 1)
			sizes.remove_at(sizes.size() - 1)
		totals.append(total)
		sizes.append(size)
	var result := PackedFloat32Array()
	var limit := maxf(low, high - (real.size() - 1) * spacing)
	for block in range(totals.size()):
		var start := clampf(totals[block] / sizes[block], low, limit)
		for _member in range(sizes[block]):
			result.append(start + result.size() * spacing)
	return result

## The front troop stays where it is and the others line up behind it.
func _line_up(real: PackedFloat32Array, spacing: float, front: int, back: float) -> PackedFloat32Array:
	var count := real.size()
	var result := real.duplicate()
	var lead := count - 1 if front > 0 else 0
	var room := absf(real[lead] - back) / float(count - 1)
	spacing = minf(spacing, room)
	for step in range(1, count):
		var index := lead - step * front
		var limit := result[index + front] - spacing * front
		result[index] = minf(real[index], limit) if front > 0 else maxf(real[index], limit)
	return result

func _set_paces(crowd: Array[Node2D]) -> void:
	var spacing := minf(gap, max_width / float(crowd.size() - 1)) - 0.5
	for direction in [1, -1]:
		# Speed -> the position of the last troop seen at that speed, and how many
		# are bunched up in front. Faster troops aren't held up by slower ones.
		var ahead: Dictionary = {}
		for step in range(crowd.size()):
			var troop := crowd[crowd.size() - 1 - step if direction > 0 else step]
			if not troop.is_marching() or troop.get_facing() != direction:
				continue
			var leader: Vector2 = ahead.get(troop.speed, Vector2(INF, 0.0))
			var bunched: float = leader.y + 1.0 if absf(leader.x - troop.position.x) < spacing else 0.0
			troop.march_pace = maxf(MIN_PACE, 1.0 - PACE_STEP * bunched)
			ahead[troop.speed] = Vector2(troop.position.x, bunched)
