class_name MinerJobs
extends RefCounted

## The rules for Miners' jobs: what a job looks like, whether a player may order it, and
## how a group shares the work. The host assigns jobs. Each Miner keeps its own job and
## replicates it, so nothing is stored here.
##
## Choosing Miners and marking tiles comes before this, in MiningSelection.

enum Type { IDLE, DIG, HARVEST }

const UNREACHABLE_WORK_COST: int = 1000000
const COLORS: Array[Color] = [
	Color(0.20, 0.70, 0.90, 1.0),
	Color(0.95, 0.45, 0.75, 1.0),
	Color(0.90, 0.72, 0.20, 1.0),
	Color(0.30, 0.82, 0.46, 1.0),
	Color(0.98, 0.56, 0.24, 1.0),
	Color(0.42, 0.62, 0.96, 1.0),
	Color(0.18, 0.78, 0.72, 1.0),
	Color(0.86, 0.38, 0.52, 1.0),
	Color(0.62, 0.52, 0.92, 1.0),
	Color(0.78, 0.84, 0.28, 1.0),
	Color(0.94, 0.62, 0.86, 1.0),
	Color(0.34, 0.88, 0.58, 1.0),
]

var _territory: TerritoryManager
var _units_root: Node

func _init(territory: TerritoryManager, units_root: Node) -> void:
	_territory = territory
	_units_root = units_root

## `team`'s living Miners in unit id order: `unit_id`, `color`, `status` and `node`.
func get_miners(team: int) -> Array[Dictionary]:
	var miners: Array[Dictionary] = []
	for unit in _units_root.get_children():
		if not _is_miner(unit) or unit.team != team or not unit.is_alive():
			continue
		miners.append({
			"unit_id": unit.unit_id,
			"color": unit.get_miner_top_color(),
			"status": unit.get_passive_status_text(),
			"node": unit,
		})
	miners.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["unit_id"] < b["unit_id"])
	return miners

func has_work(team: int) -> bool:
	return get_miners(team).any(
		func(miner: Dictionary) -> bool: return miner["node"].get_miner_job()["job_type"] != Type.IDLE
	)

func get_job(unit_id: int) -> Dictionary:
	var miner := _get_miner(unit_id)
	return miner.get_miner_job() if miner != null else {}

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
	return _make(unit_id, Type.IDLE, [], [], false)

func make_dig(unit_id: int, tiles: Array[Vector2i], auto_harvest: bool) -> Dictionary:
	return _make(unit_id, Type.IDLE if tiles.is_empty() else Type.DIG, tiles, [], auto_harvest)

func make_harvest(unit_id: int, ore: Array[Vector2i]) -> Dictionary:
	return _make(unit_id, Type.IDLE if ore.is_empty() else Type.HARVEST, [], ore, false)

## Whether `team` may order this. Players only ask for tiles they know about, so a
## request that names anything else is refused.
func is_allowed(job: Dictionary, team: int) -> bool:
	match int(job.get("job_type", Type.IDLE)):
		Type.DIG:
			return to_tiles(job.get("dig_tiles", [])).all(
				func(tile: Vector2i) -> bool: return _territory.is_dig_selectable_tile(tile, team)
			)
		Type.HARVEST:
			return to_tiles(job.get("assigned_ore_tiles", [])).all(
				func(tile: Vector2i) -> bool:
					return _territory.is_ore_tile(tile) and _territory.is_ore_revealed_to_team(tile, team)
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
func assign_group(
	unit_ids: Array, type: int, tiles: Array[Vector2i], auto_harvest: bool, team: int
) -> Dictionary:
	if team == GameState.Team.NONE:
		return {}
	if not GameState.is_match_active():
		DebugConsole.log_msg("MiningRPC: reject group job reason=match_not_active")
		return {}
	var miners: Array[int] = []
	for raw_unit_id in unit_ids:
		var miner := _get_miner(int(raw_unit_id))
		if miner == null or miner.team != team:
			return {}
		miners.append(miner.unit_id)
	if miners.is_empty():
		return {}
	miners.sort()
	var make := func(unit_id: int, part: Array[Vector2i]) -> Dictionary:
		return make_dig(unit_id, part, auto_harvest) if type == Type.DIG else make_harvest(unit_id, part)
	if not is_allowed(make.call(miners[0], tiles), team):
		return {}
	var shares := _share_out(miners, tiles)
	for unit_id in miners:
		assign(unit_id, make.call(unit_id, shares[unit_id]))
	return shares

## A color no living Miner has, or the first one when they are all taken.
func pick_color() -> Color:
	var free := COLORS.duplicate()
	for unit in _units_root.get_children():
		if _is_miner(unit):
			free = free.filter(func(color: Color) -> bool: return not color.is_equal_approx(unit.get_miner_top_color()))
	return free.pick_random() if not free.is_empty() else COLORS[0]

static func to_tiles(raw_tiles: Variant) -> Array[Vector2i]:
	var tiles: Array[Vector2i] = []
	if raw_tiles is Array:
		tiles.assign(raw_tiles)
	return tiles

## Each tile goes to the Miner with the shortest way there, counting the tiles it already
## has. Ties go to the one with less to do, then the lower id, so it never depends on luck.
func _share_out(unit_ids: Array[int], tiles: Array[Vector2i]) -> Dictionary:
	var shares: Dictionary = {}
	var travel_costs: Dictionary = {}
	for unit_id in unit_ids:
		var start := _territory.get_standable_tile_for_world_position(_get_miner(unit_id).position)
		travel_costs[unit_id] = _territory.get_miner_work_costs(start, tiles)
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

func _make(
	unit_id: int, type: Type, dig: Array[Vector2i], ore: Array[Vector2i], auto_harvest: bool
) -> Dictionary:
	var miner := _get_miner(unit_id)
	return {
		"unit_id": unit_id,
		"job_type": type,
		"dig_auto_harvest_first_ore": auto_harvest,
		"dig_tiles": dig.duplicate(),
		"dig_tiles_lookup": _to_set(dig),
		"assigned_ore_tiles": ore.duplicate(),
		"assigned_ore_lookup": _to_set(ore),
		"active_ore_index": 0,
		"miner_color": miner.get_miner_top_color() if miner != null else Color.WHITE,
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
