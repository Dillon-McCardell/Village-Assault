class_name MinerNavigator
extends RefCounted

## Route planning for one-tile troops that can build ladders. Every search
## prefers the fewest new ladders, then the fewest steps.
##
## Ladders run flush from the floor to the ledge they lead to: a miner only climbs
## from inside a ladder, and never hops the last block onto or off one.
##
## Works on a flat copy of the map with a one-tile border, because reading the
## TileMap for each step is too slow to search a whole map within a frame.
## TerritoryManager reports every terrain and ladder change to it.

const INVALID_TILE := Vector2i(-1, -1)
const AIR: int = 0
const SOLID: int = 1
const LADDER: int = 2
const OUTSIDE: int = 3 ## Like SOLID, odd: nothing passes. Holds up no ladder.

## How a searched tile is held up. A planned ladder isn't in the map yet, so the
## search remembers it as part of its state.
const HELD_BY_MAP: int = 0
const ON_PLANNED_LADDER: int = 1
const IN_PLANNED_LADDER: int = 2
const STATES_PER_CELL: int = 3

const GOAL: int = 1
const BELOW_RAISED_GOAL: int = 2

const CLIMB_UNKNOWN: int = 0
const CLIMB_POINTLESS: int = 1
const CLIMB_USEFUL: int = 2

## A new ladder takes about as long as walking this many tiles.
const LADDER_STEP_COST: int = 2

var search_count: int = 0
var _width: int = 0
var _height: int = 0
var _stride: int = 0
var _cells := PackedByteArray()
## Union-find over connected air. A miner with ladders can reach any air that
## touches its own, so this answers "is there any route?" without a search.
var _air_parent := PackedInt32Array()
## Whether building upward from a cell can lead anywhere, worked out on demand.
var _climb := PackedByteArray()

var _goals := PackedByteArray()
var _best_ladders := PackedInt32Array()
var _previous := PackedInt32Array()
var _steps := PackedInt32Array()

func rebuild(size: Vector2i, solid_tiles: Array[Vector2i], ladder_tiles: Array) -> void:
	_width = size.x
	_height = size.y
	_stride = _width + 2
	_cells.resize(_stride * (_height + 2))
	_cells.fill(OUTSIDE)
	for y in range(_height):
		var row := _to_cell(Vector2i(0, y))
		for cell in range(row, row + _width):
			_cells[cell] = AIR
	for tile in solid_tiles:
		if _is_in_bounds(tile):
			_cells[_to_cell(tile)] = SOLID
	for tile: Vector2i in ladder_tiles:
		_cells[_to_cell(tile)] = LADDER
	_climb.resize(_cells.size())
	_climb.fill(CLIMB_UNKNOWN)
	_air_parent.resize(_cells.size())
	for cell in range(_cells.size()):
		_air_parent[cell] = cell
	for y in range(_height):
		var row := _to_cell(Vector2i(0, y))
		for cell in range(row, row + _width):
			if _cells[cell] & 1:
				continue
			if not _cells[cell - 1] & 1:
				_join_air(cell, cell - 1)
			if not _cells[cell - _stride] & 1:
				_join_air(cell, cell - _stride)

func open_tile(tile: Vector2i) -> void:
	var cell := _to_cell(tile)
	if not _cells[cell] & 1:
		return
	_cells[cell] = AIR
	for neighbor in [cell - 1, cell + 1, cell - _stride, cell + _stride]:
		if not _cells[neighbor] & 1:
			_join_air(cell, neighbor)
	_forget_climbs_near(tile.x)

func set_ladder(tile: Vector2i, present: bool) -> void:
	_cells[_to_cell(tile)] = LADDER if present else AIR
	_forget_climbs_near(tile.x)

func is_connected_air(from: Vector2i, to: Vector2i) -> bool:
	if not _is_open(from) or not _is_open(to):
		return false
	return _find_air(_to_cell(from)) == _find_air(_to_cell(to))

## Stand tiles from start to the cheapest goal, both included, or empty. A goal
## can hang in the air: the route then ends on a new ladder.
func find_path(start: Vector2i, goals: Array[Vector2i]) -> Array[Vector2i]:
	search_count += 1
	var reached := _search(start, _connected_goals(start, goals))
	return _path_to(-1 if reached.is_empty() else reached[0])

## `stands` maps each stand tile to the work tiles it reaches. Equally cheap work
## is chosen top to bottom, then left to right, so every peer would agree.
func find_nearest_work(start: Vector2i, stands: Dictionary) -> Dictionary:
	search_count += 1
	var best := INVALID_TILE
	var best_state := -1
	for state in _search(start, _connected_goals(start, stands.keys())):
		for target: Vector2i in stands[_to_tile(state / STATES_PER_CELL)]:
			if best_state == -1 or target.y < best.y or (target.y == best.y and target.x < best.x):
				best = target
				best_state = state
	if best_state == -1:
		return {}
	return {"tile": best, "path": _path_to(best_state)}

## Travel cost to each work tile in `stands`, leaving out any without a route.
func find_work_costs(start: Vector2i, stands: Dictionary) -> Dictionary:
	search_count += 1
	var costs: Dictionary = {}
	for state in _search(start, _connected_goals(start, stands.keys()), stands):
		var cell := state / STATES_PER_CELL
		var cost := _steps[state] + 1 + _best_ladders[cell] * LADDER_STEP_COST
		for target: Vector2i in stands[_to_tile(cell)]:
			if not costs.has(target):
				costs[target] = cost
	return costs

func _connected_goals(start: Vector2i, goals: Array) -> PackedInt32Array:
	var cells := PackedInt32Array()
	if not _is_open(start) or not _is_standable(_to_cell(start)):
		return cells
	for goal: Vector2i in goals:
		if is_connected_air(start, goal):
			cells.append(_to_cell(goal))
	return cells

## Explores in order of new ladders, then steps. Returns the goal states tied for
## cheapest. Given `stands`, it goes on until every work tile in it is reached.
func _search(start: Vector2i, goals: PackedInt32Array, stands: Dictionary = {}) -> PackedInt32Array:
	var reached := PackedInt32Array()
	if goals.is_empty():
		return reached
	var count := _cells.size()
	_goals.resize(count)
	_goals.fill(0)
	var work_left: Dictionary = {}
	for goal in goals:
		_goals[goal] |= GOAL
		for target: Vector2i in stands.get(_to_tile(goal), []):
			work_left[target] = true
		if not _is_standable(goal):
			var below := goal + _stride
			while not _cells[below] & 1:
				_goals[below] |= BELOW_RAISED_GOAL
				below += _stride
	_best_ladders.resize(count)
	_best_ladders.fill(-1)
	_steps.resize(count * STATES_PER_CELL)
	_steps.fill(-1)
	_previous.resize(count * STATES_PER_CELL)

	# States reached without another ladder go to `queue`, the rest wait in
	# `next`. Both fill in step order, so merging them needs no sorting.
	var stride := _stride
	var ladders := 0
	var waiting := PackedInt32Array([_to_cell(start) * STATES_PER_CELL])
	var waiting_from := PackedInt32Array([-1])
	while not waiting.is_empty():
		var next := PackedInt32Array()
		var next_from := PackedInt32Array()
		var queue := PackedInt32Array()
		var queue_from := PackedInt32Array()
		var waiting_index := 0
		var queue_index := 0
		var last_step := -1
		while true:
			var state := -1
			var from := -1
			if waiting_index < waiting.size() and (queue_index >= queue.size() \
					or waiting_from[waiting_index] == -1 \
					or _steps[waiting_from[waiting_index]] <= _steps[queue_from[queue_index]]):
				state = waiting[waiting_index]
				from = waiting_from[waiting_index]
				waiting_index += 1
			elif queue_index < queue.size():
				state = queue[queue_index]
				from = queue_from[queue_index]
				queue_index += 1
			else:
				break
			if _steps[state] != -1:
				continue
			var cell := state / STATES_PER_CELL
			var first_visit := _best_ladders[cell] == -1
			# Anything a planned ladder allows here, one more ladder allows later.
			if not first_visit and _best_ladders[cell] < ladders:
				continue
			var step := _steps[from] + 1 if from != -1 else 0
			if last_step != -1 and step > last_step:
				return reached
			_best_ladders[cell] = ladders
			_steps[state] = step
			_previous[state] = from
			if first_visit and _goals[cell] & GOAL:
				reached.append(state)
				if stands.is_empty():
					last_step = step
				else:
					for target: Vector2i in stands[_to_tile(cell)]:
						work_left.erase(target)
					if work_left.is_empty():
						return reached
			var held := state % STATES_PER_CELL
			var up := cell - stride
			var down := cell + stride
			var up_open := not _cells[up] & 1
			for direction in [-1, 1]:
				var side: int = cell + direction
				var side_kind := _cells[side]
				if side_kind & 1:
					# Rise first, then cross onto the block.
					if side_kind == SOLID and _cells[down] == SOLID and up_open and not _cells[side - stride] & 1:
						queue.append((side - stride) * STATES_PER_CELL)
						queue_from.append(state)
					continue
				var below := side + stride
				var below_kind := _cells[below]
				if side_kind == LADDER or below_kind == SOLID or below_kind == LADDER:
					queue.append(side * STATES_PER_CELL)
					queue_from.append(state)
				elif below_kind == AIR:
					var floor_kind := _cells[below + stride]
					if floor_kind == SOLID:
						# From a ladder it goes down that one to the floor instead.
						if _cells[down] == SOLID:
							queue.append(below * STATES_PER_CELL)
							queue_from.append(state)
					elif floor_kind == LADDER or _cells[down] == SOLID \
							or _cells[below + direction] == SOLID:
						next.append(side * STATES_PER_CELL + ON_PLANNED_LADDER)
						next_from.append(state)
			if up_open:
				if _cells[cell] == LADDER:
					queue.append(up * STATES_PER_CELL)
					queue_from.append(state)
				elif held == IN_PLANNED_LADDER:
					queue.append(up * STATES_PER_CELL + ON_PLANNED_LADDER)
					queue_from.append(state)
				elif _goals[cell] & BELOW_RAISED_GOAL or _is_climb_useful(cell):
					next.append(up * STATES_PER_CELL + ON_PLANNED_LADDER)
					next_from.append(state)
			if not _cells[down] & 1:
				if _cells[down] == LADDER:
					queue.append(down * STATES_PER_CELL)
					queue_from.append(state)
				elif held == ON_PLANNED_LADDER:
					queue.append(down * STATES_PER_CELL + IN_PLANNED_LADDER)
					queue_from.append(state)
				else:
					next.append(down * STATES_PER_CELL + IN_PLANNED_LADDER)
					next_from.append(state)
		if last_step != -1:
			return reached
		waiting = next
		waiting_from = next_from
		ladders += 1
	return reached

func _path_to(state: int) -> Array[Vector2i]:
	var path: Array[Vector2i] = []
	while state != -1:
		path.append(_to_tile(state / STATES_PER_CELL))
		state = _previous[state]
	path.reverse()
	return path

## Towers into empty sky lead nowhere. Only build up when a ledge or an existing
## ladder is higher in this column. Raised goals are marked per search instead.
func _is_climb_useful(cell: int) -> bool:
	if _climb[cell] == CLIMB_UNKNOWN:
		var top := cell
		while not _cells[top - _stride] & 1:
			top -= _stride
		var useful := false
		while top <= cell:
			_climb[top] = CLIMB_USEFUL if useful else CLIMB_POINTLESS
			useful = useful or _has_exit(top)
			top += _stride
	return _climb[cell] == CLIMB_USEFUL

func _has_exit(cell: int) -> bool:
	if _cells[cell] == LADDER:
		return true
	for direction in [-1, 1]:
		var side: int = cell + direction
		if _is_standable(side):
			return true
	return false

func _forget_climbs_near(x: int) -> void:
	for column in range(maxi(0, x - 1), mini(_width, x + 2)):
		for cell in range(column + 1, _climb.size(), _stride):
			_climb[cell] = CLIMB_UNKNOWN

func _find_air(cell: int) -> int:
	while _air_parent[cell] != cell:
		_air_parent[cell] = _air_parent[_air_parent[cell]]
		cell = _air_parent[cell]
	return cell

func _join_air(a: int, b: int) -> void:
	_air_parent[_find_air(a)] = _find_air(b)

func _is_standable(cell: int) -> bool:
	if _cells[cell] & 1:
		return false
	var below := _cells[cell + _stride]
	return _cells[cell] == LADDER or below == SOLID or below == LADDER

func _is_open(tile: Vector2i) -> bool:
	return _is_in_bounds(tile) and not _cells[_to_cell(tile)] & 1

func _is_in_bounds(tile: Vector2i) -> bool:
	return tile.x >= 0 and tile.y >= 0 and tile.x < _width and tile.y < _height

func _to_cell(tile: Vector2i) -> int:
	return (tile.y + 1) * _stride + tile.x + 1

func _to_tile(cell: int) -> Vector2i:
	return Vector2i(cell % _stride - 1, cell / _stride - 1)
