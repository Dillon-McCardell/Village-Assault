class_name MinerJobs
extends RefCounted

## The rules for Miners' jobs: what a job looks like, whether a player may order it, and
## how a group shares the work. The host assigns jobs. Each Miner keeps its own job and
## replicates it, so nothing is stored here.
##
## Choosing Miners and marking tiles comes before this, in MiningSelection.

enum Type { IDLE, DIG, HARVEST }

const UNREACHABLE_WORK_COST: int = 1000000

var _territory: TerritoryManager
var _units_root: Node

func _init(territory: TerritoryManager, units_root: Node) -> void:
	_territory = territory
	_units_root = units_root

## `team`'s living Miners in unit id order: `unit_id`, `status` and `node`.
func get_miners(team: int) -> Array[Dictionary]:
	var miners: Array[Dictionary] = []
	for unit in _units_root.get_children():
		if not _is_miner(unit) or unit.team != team or not unit.is_alive():
			continue
		miners.append({
			"unit_id": unit.unit_id,
			"status": unit.get_passive_status_text(),
			"node": unit,
		})
	miners.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["unit_id"] < b["unit_id"])
	return miners

func has_work(team: int) -> bool:
	return get_miners(team).any(
		func(miner: Dictionary) -> bool: return miner["node"].get_miner_job()["job_type"] != Type.IDLE
	)

## The tiles each of `team`'s digging Miners was given, by unit id, each used as a set.
func get_assigned_dig_tiles(team: int) -> Dictionary:
	var assigned: Dictionary = {}
	for miner in get_miners(team):
		var job: Dictionary = miner["node"].get_miner_job()
		if job["job_type"] != Type.DIG:
			continue
		var tiles: Dictionary = {}
		for tile in to_tiles(job["dig_tiles"]):
			tiles[tile] = true
		assigned[miner["unit_id"]] = tiles
	return assigned

func make_idle(unit_id: int) -> Dictionary:
	return _make(unit_id, Type.IDLE, [], [])

func make_dig(unit_id: int, tiles: Array[Vector2i]) -> Dictionary:
	return _make(unit_id, Type.IDLE if tiles.is_empty() else Type.DIG, tiles, [])

func make_harvest(unit_id: int, ore: Array[Vector2i]) -> Dictionary:
	return _make(unit_id, Type.IDLE if ore.is_empty() else Type.HARVEST, [], ore)

## Whether `team` may order this. Players only ask for tiles they know about, so a
## request that names anything else is refused.
func is_allowed(job: Dictionary, team: int) -> bool:
	match int(job.get("job_type", Type.IDLE)):
		Type.DIG:
			return to_tiles(job.get("dig_tiles", [])).all(
				# Gold found since the player marked it is no reason to refuse the rest.
				func(tile: Vector2i) -> bool:
					return _territory.is_dig_selectable_tile(tile, team) or _territory.is_ore_revealed_to_team(tile, team)
			)
		Type.HARVEST:
			return to_tiles(job.get("assigned_ore_tiles", [])).all(
				func(tile: Vector2i) -> bool: return _territory.is_ore_revealed_to_team(tile, team)
			)
	return true

## Host-only. A Miner given work drops the order it had.
func assign(unit_id: int, job: Dictionary) -> void:
	var miner := _get_miner(unit_id)
	if miner == null:
		return
	if int(job.get("job_type", Type.IDLE)) != Type.IDLE:
		miner.issue_tactical_order(miner.TacticalOrder.DEFEND)
	miner.set_miner_job(job)

## Host-only. Shares `tiles` between Miners and gives each its part. Returns the tiles by
## unit id, or nothing if any part of the request is refused.
func assign_group(unit_ids: Array, type: int, tiles: Array[Vector2i], team: int) -> Dictionary:
	var miners := _get_owned(unit_ids, team)
	if miners.is_empty():
		return {}
	var make := func(unit_id: int, part: Array[Vector2i]) -> Dictionary:
		return make_dig(unit_id, part) if type == Type.DIG else make_harvest(unit_id, part)
	if not is_allowed(make.call(miners[0], tiles), team):
		return {}
	var shares := _share_out(miners, tiles)
	for unit_id in miners:
		assign(unit_id, make.call(unit_id, shares[unit_id]))
	return shares

## Host-only. While it is on, a Miner digging turns to the first gold he uncovers, or to
## gold that blocks the rest of his job. Returns whether the request was accepted.
func set_auto_harvest(unit_ids: Array, is_on: bool, team: int) -> bool:
	var miners := _get_owned(unit_ids, team)
	for unit_id in miners:
		_get_miner(unit_id).auto_harvest = is_on
	return not miners.is_empty()

static func to_tiles(raw_tiles: Variant) -> Array[Vector2i]:
	var tiles: Array[Vector2i] = []
	if raw_tiles is Array:
		tiles.assign(raw_tiles)
	return tiles

## The Miners a request names, in order. Empty if any of them isn't `team`'s, or the match
## isn't being played.
func _get_owned(unit_ids: Array, team: int) -> Array[int]:
	var miners: Array[int] = []
	if team == GameState.Team.NONE:
		return miners
	if not GameState.is_match_active():
		DebugConsole.log_msg("MiningRPC: reject request reason=match_not_active")
		return miners
	for raw_unit_id in unit_ids:
		var miner := _get_miner(int(raw_unit_id))
		if miner == null or miner.team != team:
			return []
		miners.append(miner.unit_id)
	miners.sort()
	return miners

## Each tile goes to the Miner with the shortest way there, counting the tiles it already
## has. Ties go to the one with less to do, then the lower id, so it never depends on luck.
func _share_out(unit_ids: Array[int], tiles: Array[Vector2i]) -> Dictionary:
	var shares: Dictionary = {}
	var travel_costs: Dictionary = {}
	for unit_id in unit_ids:
		var miner := _get_miner(unit_id)
		var start := _territory.get_standable_tile_for_world_position(miner.position)
		travel_costs[unit_id] = _territory.get_miner_work_costs(start, tiles, miner.team)
		shares[unit_id] = [] as Array[Vector2i]
	for tile in tiles:
		var best: Array = []
		for unit_id in unit_ids:
			var workload: int = shares[unit_id].size()
			var cost: int = int(travel_costs[unit_id].get(tile, UNREACHABLE_WORK_COST)) + workload
			var rank := [cost, workload, unit_id]
			if best.is_empty() or rank < best:
				best = rank
		shares[best[2]].append(tile)
	return shares

func _make(unit_id: int, type: Type, dig: Array[Vector2i], ore: Array[Vector2i]) -> Dictionary:
	return {
		"unit_id": unit_id,
		"job_type": type,
		"dig_tiles": dig.duplicate(),
		"dig_tiles_lookup": _to_set(dig),
		"assigned_ore_tiles": ore.duplicate(),
		"assigned_ore_lookup": _to_set(ore),
		"active_ore_index": 0,
	}

func _to_set(tiles: Array[Vector2i]) -> Dictionary:
	var tile_set: Dictionary = {}
	for tile in tiles:
		tile_set[tile] = true
	return tile_set

func _get_miner(unit_id: int) -> Node2D:
	var unit := _units_root.get_node_or_null("Troop_%d" % unit_id) as Node2D
	return unit if unit != null and _is_miner(unit) else null

func _is_miner(unit: Node) -> bool:
	return unit.get("item_id") == "troop_miner"
