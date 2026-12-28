class_name EnemyIndex
extends RefCounted

## Finds enemies near a place quickly, by keeping troops in columns `BUCKET_WIDTH` wide.
## Asking every troop about every other one took most of the frame at 200 troops.
##
## Only who exists and which column they are in is remembered, for one physics frame.
## Distance and health are always read live, and troops report every column they cross
## through move(), so the answer is the same as checking everyone. Works on any peer.

const BUCKET_WIDTH: float = 64.0
## Half the widest troop, since a body can reach into the next column.
const BUCKET_MARGIN: float = 16.0

var _units_root: Node
var _frame: int = -1
## Per team, its enemies in scene order. That order settles ties, so it must be stable.
var _enemies: Dictionary = {}
## Per team, column -> indices into its enemies, ascending.
var _buckets: Dictionary = {}
## Per team, troop -> [index, column].
var _places: Dictionary = {}

func _init(units_root: Node) -> void:
	_units_root = units_root

## Call when a troop appears, leaves or changes team.
func forget() -> void:
	_frame = -1

## The first living enemy of `team`, in scene order, within `attack_range` of `world_pos`.
## Wide troops can be reached from a little further away. With a `pursuit_radius` the enemy
## must also be that close to `pursuit_anchor`.
func find_in_range(
	team: int,
	world_pos: Vector2,
	attack_range: float,
	pursuit_anchor: Vector2 = Vector2.ZERO,
	pursuit_radius: float = -1.0
) -> Node2D:
	_refresh(team)
	var enemies: Array[Node2D] = _enemies[team]
	var buckets: Dictionary = _buckets[team]
	var best := -1
	for bucket in _columns(world_pos.x - attack_range, world_pos.x + attack_range):
		for index: int in buckets.get(bucket, PackedInt32Array()):
			if best != -1 and index >= best:
				break
			var enemy := enemies[index]
			if not is_instance_valid(enemy):
				continue
			if world_pos.distance_to(enemy.position) > attack_range + enemy.body_reach:
				continue
			if pursuit_radius >= 0.0 and pursuit_anchor.distance_to(enemy.position) > pursuit_radius:
				continue
			if enemy.is_alive():
				best = index
				break
	return enemies[best] if best != -1 else null

## Every living enemy of `team` within `attack_range`, nearest first, then in scene order.
func find_all_in_range(team: int, world_pos: Vector2, attack_range: float) -> Array[Node2D]:
	_refresh(team)
	var enemies: Array[Node2D] = _enemies[team]
	var buckets: Dictionary = _buckets[team]
	# Vector2i sorts by x then y: squared distance, then scene order.
	var keys: Array[Vector2i] = []
	for bucket in _columns(world_pos.x - attack_range, world_pos.x + attack_range):
		for index: int in buckets.get(bucket, PackedInt32Array()):
			var enemy := enemies[index]
			if not is_instance_valid(enemy) or not enemy.is_alive():
				continue
			var distance_squared := world_pos.distance_squared_to(enemy.position)
			var reach: float = attack_range + enemy.body_reach
			if distance_squared <= reach * reach:
				keys.append(Vector2i(int(distance_squared), index))
	keys.sort()
	var found: Array[Node2D] = []
	for key in keys:
		found.append(enemies[key.y])
	return found

## The living enemy of `team` whose body the line enters first.
func find_on_segment(team: int, from: Vector2, to: Vector2) -> Node2D:
	_refresh(team)
	var enemies: Array[Node2D] = _enemies[team]
	var buckets: Dictionary = _buckets[team]
	var low := from.min(to)
	var high := from.max(to)
	var best: Node2D = null
	var best_entry := INF
	for bucket in _columns(low.x, high.x):
		for index: int in buckets.get(bucket, PackedInt32Array()):
			var enemy := enemies[index]
			if not is_instance_valid(enemy):
				continue
			# Cheap rejection first: most enemies in a column are nowhere near.
			var feet := enemy.position
			if feet.y < low.y or feet.x + BUCKET_MARGIN < low.x or feet.x - BUCKET_MARGIN > high.x:
				continue
			if not enemy.is_alive():
				continue
			var entry := Ballistics.segment_rect_entry(from, to, enemy.get_hit_rect())
			if entry < best_entry:
				best_entry = entry
				best = enemy
	return best

static func get_bucket(x: float) -> int:
	return floori(x / BUCKET_WIDTH)

## Troops call this when they cross into another column, even in the middle of a frame.
func move(troop: Node2D, bucket: int) -> void:
	for team: int in _places:
		var place: Array = _places[team].get(troop, [])
		if place.is_empty() or place[1] == bucket:
			continue
		var index: int = place[0]
		var buckets: Dictionary = _buckets[team]
		var old_indices: PackedInt32Array = buckets[place[1]]
		old_indices.remove_at(old_indices.bsearch(index))
		buckets[place[1]] = old_indices
		var new_indices: PackedInt32Array = buckets.get(bucket, PackedInt32Array())
		new_indices.insert(new_indices.bsearch(index), index)
		buckets[bucket] = new_indices
		place[1] = bucket

func _columns(from_x: float, to_x: float) -> Array:
	return range(get_bucket(from_x - BUCKET_MARGIN), get_bucket(to_x + BUCKET_MARGIN) + 1)

func _refresh(team: int) -> void:
	var frame := Engine.get_physics_frames()
	if _frame != frame:
		_frame = frame
		_enemies.clear()
		_buckets.clear()
		_places.clear()
	if _enemies.has(team):
		return
	var enemies: Array[Node2D] = []
	var buckets: Dictionary = {}
	var places: Dictionary = {}
	for troop: Node2D in _units_root.get_children():
		if troop.team == team:
			continue
		var bucket := get_bucket(troop.position.x)
		places[troop] = [enemies.size(), bucket]
		if not buckets.has(bucket):
			buckets[bucket] = PackedInt32Array()
		buckets[bucket].append(enemies.size())
		enemies.append(troop)
	_enemies[team] = enemies
	_buckets[team] = buckets
	_places[team] = places
