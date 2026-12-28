extends "res://scripts/test_unit.gd"

const INVALID_TILE: Vector2i = Vector2i(-1, -1)
const ORE_HITS_PER_DEPOSIT: int = 2
const ORE_DEPOSIT_GOLD: int = 20
const NAVIGATION_RETRY_INTERVAL_SEC: float = 0.5
const FALL_ACCELERATION: float = 900.0
const MAX_FALL_SPEED: float = 400.0
## Shortest time between two ladders built by the same miner.
const LADDER_INTERVAL_SEC: float = 1.0

enum MinerRuntimeState {
	IDLE,
	MOVING_TO_DIG_TARGET,
	DIGGING,
	MOVING_TO_ORE,
	HARVESTING,
	RETURNING_TO_BASE,
	## No way to any of the tiles left in his job.
	BLOCKED,
	## Only gold he could reach keeps him from finishing. The player has to decide about that.
	NEEDS_ATTENTION,
}

var _miner_job_serialized: String = ""
@export var miner_job_serialized: String = "":
	set(value):
		_miner_job_serialized = value
		_apply_deserialized_job(_deserialize_payload(value))
	get:
		return _miner_job_serialized

var _miner_runtime_serialized: String = ""
@export var miner_runtime_serialized: String = "":
	set(value):
		_miner_runtime_serialized = value
		_runtime_snapshot = _deserialize_payload(value)
	get:
		return _miner_runtime_serialized

## Set by his player. It stays on through any number of jobs.
@export var auto_harvest: bool = false

var _job_payload: Dictionary = _make_idle_job()
var _runtime_snapshot: Dictionary = _make_runtime_snapshot()
var _path_tiles: Array[Vector2i] = []
var _path_index: int = 0
var _current_target_tile: Vector2i = INVALID_TILE
var _current_target_path_goal: Vector2i = INVALID_TILE
var _path_retry_remaining: float = 0.0
var snapshot_serialization_count: int = 0
var _last_runtime_snapshot: Dictionary = {}
var _fall_velocity: float = 0.0
var _ladder_cooldown: float = 0.0

func _ready() -> void:
	super._ready()
	set_body_polygon(_body_polygon())
	if _territory_manager != null:
		_territory_manager.tile_destroyed.connect(_on_navigation_changed)
		_territory_manager.ore_depleted.connect(_on_navigation_changed)
		_territory_manager.ladder_placed.connect(_on_ladder_placed)
	_refresh_runtime_snapshot()

## Digging only opens routes, so a miner on its way keeps going unless the tile
## was holding up its route. A blocked miner looks again at once.
func _on_navigation_changed(tile: Vector2i) -> void:
	if _path_tiles.is_empty() or _path_tiles.find(tile + Vector2i.UP, _path_index) != -1:
		_clear_movement_path()

func _on_ladder_placed(_tile: Vector2i) -> void:
	if _path_tiles.is_empty():
		_clear_movement_path()

func _configure_synchronizer() -> void:
	super._configure_synchronizer()
	if synchronizer == null or synchronizer.replication_config == null:
		return
	var config: SceneReplicationConfig = synchronizer.replication_config
	if not config.has_property(NodePath(":miner_job_serialized")):
		_add_replicated_property(config, NodePath(":miner_job_serialized"), true, SceneReplicationConfig.REPLICATION_MODE_ON_CHANGE)
	if not config.has_property(NodePath(":miner_runtime_serialized")):
		_add_replicated_property(config, NodePath(":miner_runtime_serialized"), true, SceneReplicationConfig.REPLICATION_MODE_ON_CHANGE)
	if not config.has_property(NodePath(":auto_harvest")):
		_add_replicated_property(config, NodePath(":auto_harvest"), true, SceneReplicationConfig.REPLICATION_MODE_ON_CHANGE)
	synchronizer.replication_config = config

func _physics_process(delta: float) -> void:
	if not _has_mining_authority():
		return
	# Worker jobs pause with the rest of the simulation outside active play.
	if not GameState.is_match_active():
		return
	_path_retry_remaining = maxf(0.0, _path_retry_remaining - delta)
	_ladder_cooldown = maxf(0.0, _ladder_cooldown - delta)
	_runtime_snapshot["waits_to_build"] = false
	if int(_job_payload.get("job_type", MinerJobs.Type.IDLE)) == MinerJobs.Type.IDLE:
		super._physics_process(delta)
		_refresh_runtime_snapshot()
		return
	if not _has_mining_authority():
		return
	if not is_alive():
		return
	_attack_cooldown = maxf(_attack_cooldown - delta, 0.0)
	if _process_knockdown(delta):
		_refresh_runtime_snapshot()
		return
	_arrival_spot = Vector2.INF
	if _territory_manager == null:
		_refresh_runtime_snapshot()
		return
	_runtime_snapshot["home_base_world"] = _territory_manager.get_base_anchor_world(team)
	var current_stand_tile := _get_exact_stand_tile_from_position()
	if _path_index >= _path_tiles.size() and _apply_fall_if_unsupported(delta, current_stand_tile):
		_refresh_runtime_snapshot()
		return
	if current_stand_tile == INVALID_TILE:
		current_stand_tile = _territory_manager.get_standable_tile_for_world_position(position)
	var start_x := position.x
	match int(_job_payload.get("job_type", MinerJobs.Type.IDLE)):
		MinerJobs.Type.DIG:
			_process_dig_job(delta, current_stand_tile)
		MinerJobs.Type.HARVEST:
			_process_harvest_job(delta, current_stand_tile)
		_:
			_set_runtime_state(MinerRuntimeState.IDLE)
			_clear_movement_path()
	_face_along_path(position.x - start_x)
	_refresh_runtime_snapshot()

## Going straight up a ledge, he already faces the way he will step off.
func _face_along_path(moved: float) -> void:
	if absf(moved) > 0.01:
		_face_toward(moved)
	elif _path_index < _path_tiles.size():
		_face_toward(_territory_manager.stand_tile_to_world_position(_path_tiles[_path_index]).x - position.x)

func _has_mining_authority() -> bool:
	return multiplayer.multiplayer_peer == null or multiplayer.is_server()

func initialize_from_spawn_payload(spawn_payload: Dictionary) -> void:
	super.initialize_from_spawn_payload(spawn_payload)
	set_miner_job(_make_idle_job())

func get_miner_job() -> Dictionary:
	return _job_payload.duplicate(true)

func get_runtime_snapshot() -> Dictionary:
	return _runtime_snapshot.duplicate(true)

## The same without a copy, for drawing him. Don't change it.
func get_runtime_snapshot_view() -> Dictionary:
	return _runtime_snapshot

func has_job() -> bool:
	return int(_job_payload.get("job_type", MinerJobs.Type.IDLE)) != MinerJobs.Type.IDLE

func is_blocked() -> bool:
	return has_job() and int(_runtime_snapshot["runtime_state"]) == MinerRuntimeState.BLOCKED

func needs_attention() -> bool:
	return has_job() and int(_runtime_snapshot["runtime_state"]) == MinerRuntimeState.NEEDS_ATTENTION

func set_miner_job(job_payload: Dictionary) -> void:
	_apply_deserialized_job(_sanitize_job_payload(job_payload))
	_miner_job_serialized = var_to_str(_job_payload)

func get_passive_status_text() -> String:
	var runtime_state := int(_runtime_snapshot.get("runtime_state", MinerRuntimeState.IDLE))
	match runtime_state:
		MinerRuntimeState.RETURNING_TO_BASE:
			return "Returning"
		MinerRuntimeState.BLOCKED:
			return "Blocked"
		MinerRuntimeState.NEEDS_ATTENTION:
			return "Gold in the way"
	var job_type := int(_job_payload.get("job_type", MinerJobs.Type.IDLE))
	match job_type:
		MinerJobs.Type.DIG:
			if auto_harvest:
				return "Dig + Auto"
			return "Dig"
		MinerJobs.Type.HARVEST:
			return "Harvest"
		_:
			return "Idle"

func get_role_actions() -> Array[Dictionary]:
	return [
		{
			"id": "miner_dig",
			"label": "Dig",
			"tooltip": "Assign selected miners to dig exposed underground terrain.",
			"targeting_mode": "dig",
		},
		{
			"id": "miner_harvest",
			"label": "Harvest",
			"tooltip": "Assign selected miners to harvest discovered ore.",
			"targeting_mode": "harvest",
		},
		{
			"id": "miner_auto_harvest",
			"label": "Auto-harvest gold",
			"tooltip": "While digging, harvest the first gold uncovered.",
			"is_on": auto_harvest,
		},
	]

func _on_knocked_down() -> void:
	_fall_velocity = 0.0
	_clear_movement_path()

func _on_tactical_order_replaced() -> void:
	set_miner_job(_make_idle_job())

func _process_dig_job(delta: float, current_stand_tile: Vector2i) -> void:
	_prune_completed_dig_tiles()
	var dig_tiles: Array[Vector2i] = _typed_vector_array(_job_payload.get("dig_tiles", []))
	if dig_tiles.is_empty():
		_complete_role_job()
		return
	if current_stand_tile == INVALID_TILE:
		_set_runtime_state(MinerRuntimeState.IDLE)
		return
	if _path_retry_remaining > 0.0:
		return
	var next_target: Dictionary = {}
	if _current_target_tile in dig_tiles and _can_dig(_current_target_tile) and not _path_tiles.is_empty():
		next_target = {"tile": _current_target_tile, "path": _path_tiles}
	else:
		next_target = _choose_reachable_dig_target(current_stand_tile, dig_tiles.filter(_can_dig))
	if next_target.is_empty():
		_path_retry_remaining = NAVIGATION_RETRY_INTERVAL_SEC
		var gold := _find_gold_in_the_way(current_stand_tile, dig_tiles)
		if gold == INVALID_TILE:
			_set_runtime_state(MinerRuntimeState.BLOCKED)
		elif auto_harvest:
			_convert_to_harvest(gold)
		else:
			_set_runtime_state(MinerRuntimeState.NEEDS_ATTENTION)
		return
	var target_tile: Vector2i = next_target["tile"]
	var target_path: Array[Vector2i] = next_target["path"]
	if _follow_or_prepare_path(target_tile, target_path, delta, MinerRuntimeState.MOVING_TO_DIG_TARGET):
		return
	if _territory_manager.is_ore_tile(target_tile):
		# He was told to dig this in the dark. Up close he sees that it's gold.
		_territory_manager.reveal_ore([target_tile], team)
		_clear_movement_path()
		return
	if _attack_cooldown > 0.0 or tile_damage <= 0 or _must_hold_last_hit(
		target_tile, _territory_manager.get_tile_health(target_tile) <= tile_damage
	):
		_set_runtime_state(MinerRuntimeState.DIGGING)
		return
	var needs_ladder := _is_floor_over_drop(target_tile)
	_strike(target_tile, current_stand_tile)
	var was_destroyed := _territory_manager.apply_tile_damage(target_tile, tile_damage, current_stand_tile - target_tile)
	_attack_cooldown = attack_interval
	_set_runtime_state(MinerRuntimeState.DIGGING)
	if not was_destroyed:
		return
	if needs_ladder:
		_build_ladder(target_tile)
	_clear_movement_path()
	var revealed_tiles := _territory_manager.reveal_ore_from_exposed_tile(target_tile, team)
	if auto_harvest and _try_auto_convert_to_harvest(revealed_tiles):
		return
	_remove_dig_tile(target_tile)

## Counts like an attack, so both players see the swing land.
func _strike(tile: Vector2i, stand_tile: Vector2i) -> void:
	_runtime_snapshot["strike"] = tile - stand_tile
	_face_toward(float(tile.x - stand_tile.x))
	attack_count += 1

func _can_dig(tile: Vector2i) -> bool:
	return not _territory_manager.is_ore_revealed_to_team(tile, team)

## The nearest gold that keeps him from finishing his job, if he can reach any: gold his
## team knows about, among what is left to dig, touching it, or more of the same gold.
func _find_gold_in_the_way(stand_tile: Vector2i, dig_tiles: Array[Vector2i]) -> Vector2i:
	var gold: Array[Vector2i] = dig_tiles.filter(func(tile: Vector2i) -> bool: return not _can_dig(tile))
	var seen := _build_lookup(dig_tiles)
	var open: Array[Vector2i] = dig_tiles.duplicate()
	var next := 0
	while next < open.size():
		for neighbor in _territory_manager.get_orthogonal_neighbors(open[next]):
			if not seen.has(neighbor) and _territory_manager.is_ore_tile(neighbor) \
					and _territory_manager.is_ore_revealed_to_team(neighbor, team):
				seen[neighbor] = true
				gold.append(neighbor)
				open.append(neighbor)
		next += 1
	if gold.is_empty():
		return INVALID_TILE
	return _territory_manager.find_nearest_miner_work(stand_tile, gold).get("tile", INVALID_TILE)

func _process_harvest_job(delta: float, current_stand_tile: Vector2i) -> void:
	var ore_queue: Array[Vector2i] = _typed_vector_array(_job_payload.get("assigned_ore_tiles", []))
	var active_ore_index: int = int(_job_payload.get("active_ore_index", 0))
	if bool(_runtime_snapshot.get("cargo_full", false)):
		if current_stand_tile == INVALID_TILE:
			_set_runtime_state(MinerRuntimeState.RETURNING_TO_BASE)
			return
		var base_target := _territory_manager.get_base_troop_stand_tile(team, 1, 1)
		if base_target == INVALID_TILE:
			_set_runtime_state(MinerRuntimeState.RETURNING_TO_BASE)
			return
		if current_stand_tile == base_target and position.distance_to(_territory_manager.stand_tile_to_world_position(base_target)) <= 0.01:
			_deposit_ore_and_continue()
			return
		var return_path := _cached_or_find_path(base_target, current_stand_tile, [base_target])
		if _follow_or_prepare_path(base_target, return_path, delta, MinerRuntimeState.RETURNING_TO_BASE):
			return
		_deposit_ore_and_continue()
		return
	if ore_queue.is_empty() or active_ore_index >= ore_queue.size():
		_complete_role_job()
		return
	var ore_tile := ore_queue[active_ore_index]
	if not _territory_manager.is_ore_tile(ore_tile):
		_advance_or_finish_harvest_queue(active_ore_index)
		return
	if current_stand_tile == INVALID_TILE:
		_set_runtime_state(MinerRuntimeState.MOVING_TO_ORE)
		return
	var ore_path := _cached_or_find_path(
		ore_tile, current_stand_tile, _territory_manager.get_miner_attack_tiles(ore_tile)
	)
	if _follow_or_prepare_path(ore_tile, ore_path, delta, MinerRuntimeState.MOVING_TO_ORE):
		return
	if _attack_cooldown > 0.0 or damage <= 0 or _must_hold_last_hit(
		ore_tile, _territory_manager.get_ore_health(ore_tile) <= damage
	):
		_set_runtime_state(MinerRuntimeState.HARVESTING)
		return
	var needs_ladder := _is_floor_over_drop(ore_tile)
	_strike(ore_tile, current_stand_tile)
	var ore_depleted := _territory_manager.apply_ore_damage(ore_tile, damage, current_stand_tile - ore_tile)
	_attack_cooldown = attack_interval
	_set_runtime_state(MinerRuntimeState.HARVESTING)
	var ore_hits: int = int(_runtime_snapshot.get("ore_hits_since_last_deposit", 0)) + 1
	_runtime_snapshot["ore_hits_since_last_deposit"] = ore_hits
	if ore_hits >= ORE_HITS_PER_DEPOSIT:
		_runtime_snapshot["cargo_full"] = true
	if ore_depleted:
		if needs_ladder:
			_build_ladder(ore_tile)
		if bool(_runtime_snapshot.get("cargo_full", false)):
			_remove_ore_from_queue(active_ore_index)
		else:
			_advance_or_finish_harvest_queue(active_ore_index)

func _cached_or_find_path(target: Vector2i, start: Vector2i, goals: Array[Vector2i]) -> Array[Vector2i]:
	if _current_target_tile == target:
		if not _path_tiles.is_empty() or _path_retry_remaining > 0.0:
			return _path_tiles
	return _territory_manager.find_miner_path(start, goals)

## True means movement is unfinished, including blocked navigation. Only exact
## arrival at a valid attack stand tile permits the caller to apply damage.
func _follow_or_prepare_path(
	target_tile: Vector2i,
	target_path: Array[Vector2i],
	delta: float,
	runtime_state: int
) -> bool:
	if _current_target_tile != target_tile or _path_tiles.is_empty():
		_current_target_tile = target_tile
		_current_target_path_goal = _get_path_goal_tile(target_path)
		_path_tiles = target_path.duplicate()
		_path_index = 0
	if _path_tiles.is_empty():
		if _path_retry_remaining <= 0.0:
			_path_retry_remaining = NAVIGATION_RETRY_INTERVAL_SEC
		_set_runtime_state(MinerRuntimeState.BLOCKED)
		return true
	while _path_index < _path_tiles.size():
		var path_tile := _path_tiles[_path_index]
		if _path_index > 0 and not _is_ladder_ready_for_step(_path_tiles[_path_index - 1], path_tile):
			_set_runtime_state(runtime_state)
			return true
		if not _territory_manager.is_standable_tile(path_tile):
			_clear_movement_path()
			return true
		var path_world := _territory_manager.stand_tile_to_world_position(path_tile)
		if position.distance_to(path_world) <= 0.01:
			position = path_world
			_path_index += 1
			continue
		_set_runtime_state(runtime_state)
		_move_to_mining_waypoint(path_world, speed * delta)
		return true
	var goal_world := _territory_manager.stand_tile_to_world_position(_current_target_path_goal)
	if not _territory_manager.is_standable_tile(_current_target_path_goal) or position.distance_to(goal_world) > 0.01:
		_clear_movement_path()
		return true
	return false

## Builds the ladder this step needs. False while the miner has to wait for it.
func _is_ladder_ready_for_step(from_tile: Vector2i, to_tile: Vector2i) -> bool:
	var ladder_tile := _territory_manager.get_ladder_needed_for_step(from_tile, to_tile)
	if ladder_tile == INVALID_TILE:
		return true
	if _ladder_cooldown > 0.0:
		_runtime_snapshot["waits_to_build"] = true
		return false
	if _build_ladder(ladder_tile):
		return true
	# The terrain changed since this route was planned.
	_clear_movement_path()
	_clear_troop_path()
	return false

func _build_ladder(tile: Vector2i) -> bool:
	if not _territory_manager.place_ladder(tile):
		return false
	_ladder_cooldown = LADDER_INTERVAL_SEC
	_runtime_snapshot["ladders_built"] += 1
	DebugConsole.log_msg("MiningJob: miner=%d ladder=%s" % [unit_id, str(tile)])
	return true

## Digging through the floor into a cave, a miner hangs a ladder in the gap rather
## than fall. It delays the hit that breaks through until it can build one.
func _must_hold_last_hit(target_tile: Vector2i, breaks_target: bool) -> bool:
	return breaks_target and _ladder_cooldown > 0.0 and _is_floor_over_drop(target_tile)

func _is_floor_over_drop(tile: Vector2i) -> bool:
	return tile + Vector2i.UP == _get_exact_stand_tile_from_position() \
		and not _territory_manager.has_ladder(tile + Vector2i.UP) \
		and _territory_manager.is_walkable_air_tile(tile + Vector2i.DOWN) \
		and not _territory_manager.has_ladder(tile + Vector2i.DOWN)

## A miner that is ordered somewhere builds its way there, like it does for a job.
## Holding a position never makes it build.
func _plan_troop_path(current_tile: Vector2i) -> Array[Vector2i]:
	if current_order == TacticalOrder.DEFEND:
		return super._plan_troop_path(current_tile)
	var goal := command_target_tile
	while _territory_manager.is_walkable_air_tile(goal) and not _territory_manager.is_standable_tile(goal):
		goal += Vector2i.DOWN
	var path := _territory_manager.find_miner_path(current_tile, [goal])
	return path if not path.is_empty() else super._plan_troop_path(current_tile)

func _is_ready_for_troop_step(from_tile: Vector2i, to_tile: Vector2i) -> bool:
	return current_order == TacticalOrder.DEFEND or _is_ladder_ready_for_step(from_tile, to_tile)

func _move_to_mining_waypoint(goal: Vector2, distance: float) -> void:
	# Clear a ledge before crossing it, even if the path is cancelled mid-step.
	var corner := Vector2(position.x, goal.y) if goal.y < position.y else Vector2(goal.x, position.y)
	var to_corner := position.distance_to(corner)
	if distance < to_corner:
		position = position.move_toward(corner, distance)
	else:
		position = corner.move_toward(goal, distance - to_corner)

func _get_exact_stand_tile_from_position() -> Vector2i:
	if _territory_manager == null:
		return INVALID_TILE
	var tile := _territory_manager.world_to_tile(position) + Vector2i.UP
	if _territory_manager.is_standable_tile(tile) and is_equal_approx(
		position.y, _territory_manager.stand_tile_to_world_position(tile).y
	):
		return tile
	return INVALID_TILE

func _apply_fall_if_unsupported(delta: float, current_stand_tile: Vector2i) -> bool:
	if current_stand_tile != INVALID_TILE:
		_fall_velocity = 0.0
		return false
	if _fall_velocity == 0.0:
		_clear_movement_path()
	_debug_fall_started_if_needed()
	_fall_velocity = minf(_fall_velocity + FALL_ACCELERATION * delta, MAX_FALL_SPEED)
	var distance := _fall_velocity * delta
	var landed_tile := _territory_manager.get_miner_landing_tile(position, distance)
	if landed_tile == INVALID_TILE:
		position.y += distance
	else:
		position = _territory_manager.stand_tile_to_world_position(landed_tile)
		_fall_velocity = 0.0
	return true

func _debug_fall_started_if_needed() -> void:
	if _fall_velocity > 0.0:
		return
	DebugConsole.log_msg("MiningJob: miner=%d runtime=falling" % unit_id)

func _prune_completed_dig_tiles() -> void:
	# Keep hidden cave air queued like ordinary work; drop it the moment the
	# owning team explores it, so the miner continues with the remaining tiles.
	# Gold stays, because he has to do something about it at the end.
	var remaining: Array[Vector2i] = []
	for tile in _typed_vector_array(_job_payload.get("dig_tiles", [])):
		if _territory_manager != null and (
			_territory_manager.is_dig_selectable_tile(tile, team) or not _can_dig(tile)
		):
			remaining.append(tile)
	if remaining.size() == _typed_vector_array(_job_payload.get("dig_tiles", [])).size():
		return
	_job_payload["dig_tiles"] = remaining
	_job_payload["dig_tiles_lookup"] = _build_lookup(remaining)
	_miner_job_serialized = var_to_str(_job_payload)

func _choose_reachable_dig_target(start_stand_tile: Vector2i, dig_tiles: Array[Vector2i]) -> Dictionary:
	return _territory_manager.find_nearest_miner_work(start_stand_tile, dig_tiles)

func _try_auto_convert_to_harvest(revealed_tiles: Array[Vector2i]) -> bool:
	# The dig may have taken the floor. Search from where the miner will land.
	var start_tile := _territory_manager.get_miner_landing_tile(position, _territory_manager.tile_size)
	var work := _territory_manager.find_nearest_miner_work(start_tile, revealed_tiles)
	if work.is_empty():
		return false
	_convert_to_harvest(work["tile"])
	return true

func _convert_to_harvest(best_tile: Vector2i) -> void:
	DebugConsole.log_msg("MiningJob: miner=%d auto_convert ore=%s" % [unit_id, str(best_tile)])
	set_miner_job({
		"unit_id": unit_id,
		"job_type": MinerJobs.Type.HARVEST,
		"dig_tiles": [],
		"dig_tiles_lookup": {},
		"assigned_ore_tiles": [best_tile],
		"assigned_ore_lookup": _build_lookup([best_tile]),
		"active_ore_index": 0,
	})
	_clear_movement_path()

func _deposit_ore_and_continue() -> void:
	_runtime_snapshot["cargo_full"] = false
	_runtime_snapshot["ore_hits_since_last_deposit"] = 0
	var team_peer_id := GameState.get_peer_id_for_team(team)
	if team_peer_id != -1:
		var current_money := GameState.get_money_for_peer(team_peer_id)
		GameState.set_money_for_peer(team_peer_id, current_money + ORE_DEPOSIT_GOLD)
		DebugConsole.log_msg("HarvestLoop: miner=%d deposit=%d peer=%d" % [unit_id, ORE_DEPOSIT_GOLD, team_peer_id])
	var active_ore_index: int = int(_job_payload.get("active_ore_index", 0))
	var ore_queue: Array[Vector2i] = _typed_vector_array(_job_payload.get("assigned_ore_tiles", []))
	if active_ore_index >= ore_queue.size() or not _territory_manager.is_ore_tile(ore_queue[active_ore_index]):
		_advance_or_finish_harvest_queue(active_ore_index)
		return
	_clear_movement_path()

func _advance_or_finish_harvest_queue(active_index: int) -> void:
	_remove_ore_from_queue(active_index)
	var ore_queue: Array[Vector2i] = _typed_vector_array(_job_payload.get("assigned_ore_tiles", []))
	if ore_queue.is_empty():
		_complete_role_job()
		return
	_job_payload["active_ore_index"] = mini(active_index, ore_queue.size() - 1)
	_miner_job_serialized = var_to_str(_job_payload)
	_clear_movement_path()

func _remove_ore_from_queue(index: int) -> void:
	var ore_queue: Array[Vector2i] = _typed_vector_array(_job_payload.get("assigned_ore_tiles", []))
	if index < 0 or index >= ore_queue.size():
		return
	ore_queue.remove_at(index)
	_job_payload["assigned_ore_tiles"] = ore_queue
	_job_payload["assigned_ore_lookup"] = _build_lookup(ore_queue)
	_job_payload["active_ore_index"] = maxi(0, mini(index, ore_queue.size() - 1))
	_miner_job_serialized = var_to_str(_job_payload)

func _remove_dig_tile(tile: Vector2i) -> void:
	var dig_tiles: Array[Vector2i] = _typed_vector_array(_job_payload.get("dig_tiles", []))
	dig_tiles.erase(tile)
	if dig_tiles.is_empty():
		_complete_role_job()
		return
	_job_payload["dig_tiles"] = dig_tiles
	_job_payload["dig_tiles_lookup"] = _build_lookup(dig_tiles)
	_miner_job_serialized = var_to_str(_job_payload)

func _set_runtime_state(new_state: int) -> void:
	if int(_runtime_snapshot.get("runtime_state", MinerRuntimeState.IDLE)) == new_state:
		return
	_runtime_snapshot["runtime_state"] = new_state
	current_status = _status_for_runtime_state(new_state)
	DebugConsole.log_msg("MiningJob: miner=%d runtime=%s" % [unit_id, str(new_state)])

func _complete_role_job() -> void:
	var completion_tile := _get_exact_stand_tile_from_position()
	if completion_tile == INVALID_TILE and _territory_manager != null:
		completion_tile = _territory_manager.get_standable_tile_for_world_position(position)
	set_miner_job(_make_idle_job())
	issue_tactical_order(TacticalOrder.DEFEND)
	if completion_tile != INVALID_TILE:
		defense_anchor_tile = completion_tile
	_set_runtime_state(MinerRuntimeState.IDLE)

func _refresh_runtime_snapshot() -> void:
	if _runtime_snapshot.get("path_tiles", []) != _path_tiles:
		_runtime_snapshot["path_tiles"] = _path_tiles.duplicate()
	_runtime_snapshot["path_index"] = _path_index
	_runtime_snapshot["current_target_tile"] = _current_target_tile
	_runtime_snapshot["home_base_world"] = _territory_manager.get_base_anchor_world(team) if _territory_manager != null else Vector2.ZERO
	if _runtime_snapshot != _last_runtime_snapshot:
		_last_runtime_snapshot = _runtime_snapshot.duplicate(true)
		_miner_runtime_serialized = var_to_str(_runtime_snapshot)
		snapshot_serialization_count += 1

func _clear_movement_path() -> void:
	_path_retry_remaining = 0.0
	_path_tiles.clear()
	_path_index = 0
	_current_target_tile = INVALID_TILE
	_current_target_path_goal = INVALID_TILE

func _get_path_goal_tile(path: Array[Vector2i]) -> Vector2i:
	if path.is_empty():
		return INVALID_TILE
	return path[path.size() - 1]

func _apply_deserialized_job(job_payload: Dictionary) -> void:
	_job_payload = _sanitize_job_payload(job_payload)
	_clear_movement_path()

func _sanitize_job_payload(job_payload: Dictionary) -> Dictionary:
	var sanitized := _make_idle_job()
	if job_payload.is_empty():
		return sanitized
	sanitized["unit_id"] = int(job_payload.get("unit_id", unit_id))
	sanitized["job_type"] = int(job_payload.get("job_type", MinerJobs.Type.IDLE))
	sanitized["dig_tiles"] = _typed_vector_array(job_payload.get("dig_tiles", []))
	sanitized["dig_tiles_lookup"] = _build_lookup(sanitized["dig_tiles"])
	sanitized["assigned_ore_tiles"] = _typed_vector_array(job_payload.get("assigned_ore_tiles", []))
	sanitized["assigned_ore_lookup"] = _build_lookup(sanitized["assigned_ore_tiles"])
	sanitized["active_ore_index"] = maxi(0, int(job_payload.get("active_ore_index", 0)))
	if sanitized["job_type"] == MinerJobs.Type.DIG and (sanitized["dig_tiles"] as Array[Vector2i]).is_empty():
		sanitized["job_type"] = MinerJobs.Type.IDLE
	if sanitized["job_type"] == MinerJobs.Type.HARVEST and (sanitized["assigned_ore_tiles"] as Array[Vector2i]).is_empty():
		sanitized["job_type"] = MinerJobs.Type.IDLE
	return sanitized

func _make_idle_job() -> Dictionary:
	return {
		"unit_id": unit_id,
		"job_type": MinerJobs.Type.IDLE,
		"dig_tiles": [],
		"dig_tiles_lookup": {},
		"assigned_ore_tiles": [],
		"assigned_ore_lookup": {},
		"active_ore_index": 0,
	}

func _make_runtime_snapshot() -> Dictionary:
	return {
		"runtime_state": MinerRuntimeState.IDLE,
		"path_tiles": [],
		"path_index": 0,
		"current_target_tile": INVALID_TILE,
		"ore_hits_since_last_deposit": 0,
		"cargo_full": false,
		## Which way his last hit went, from the tile he stood in.
		"strike": Vector2i.DOWN,
		"ladders_built": 0,
		## Holding the next piece of ladder until he may place it.
		"waits_to_build": false,
		"home_base_world": Vector2.ZERO,
	}

func _status_for_runtime_state(runtime_state: int) -> int:
	match runtime_state:
		MinerRuntimeState.MOVING_TO_DIG_TARGET:
			return TroopStatus.MOVING_TO_DIG_SITE
		MinerRuntimeState.DIGGING:
			return TroopStatus.MINING
		MinerRuntimeState.MOVING_TO_ORE:
			return TroopStatus.MOVING
		MinerRuntimeState.HARVESTING:
			return TroopStatus.HARVESTING_ORE
		MinerRuntimeState.RETURNING_TO_BASE:
			return TroopStatus.RETURNING_ORE_TO_BASE
		_:
			match current_order:
				TacticalOrder.MOVE:
					return TroopStatus.MOVING
				TacticalOrder.ADVANCE:
					return TroopStatus.ADVANCING
				TacticalOrder.RETREAT:
					return TroopStatus.RETREATING
				_:
					return TroopStatus.DEFENDING

func _deserialize_payload(payload_text: String) -> Dictionary:
	if payload_text.is_empty():
		return {}
	var value: Variant = str_to_var(payload_text)
	if value is Dictionary:
		return value
	return {}

func _typed_vector_array(raw_tiles: Variant) -> Array[Vector2i]:
	var typed_tiles: Array[Vector2i] = []
	if raw_tiles is Array:
		for raw_tile in raw_tiles:
			if raw_tile is Vector2i:
				typed_tiles.append(raw_tile)
	return typed_tiles

func _build_lookup(tiles: Array[Vector2i]) -> Dictionary:
	var lookup: Dictionary = {}
	for tile in tiles:
		lookup[tile] = true
	return lookup

func _body_polygon() -> PackedVector2Array:
	return PackedVector2Array([
		Vector2(-8, -8),
		Vector2(8, -8),
		Vector2(8, 8),
		Vector2(-8, 8),
	])
