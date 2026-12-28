class_name MiningSelection
extends RefCounted

## What a player is marking before they confirm a mining order: the chosen Miners, the
## tiles to dig or ore to harvest, and which step they are on.
##
## All of it belongs to this player's own peer. Nothing here is sent or replicated. On
## confirm, `game.gd` sends what take_order() returns to the host, and MinerJobs checks it.
## Call draw() whenever `changed` is emitted, and once per tick for the Miners' own jobs.

signal changed

enum State { INACTIVE, PICKING_MINER, JOB_PROMPT, SELECTING_DIG, SELECTING_HARVEST, CONFIRMED }

## Read these freely, but change them only through the functions below.
var state: State = State.INACTIVE
var unit_ids: Array[int] = []
## Tiles to dig and ore to harvest, each a Dictionary used as a set in the order marked.
var dig_tiles: Dictionary = {}
var ore_tiles: Dictionary = {}
## The `dig_tiles` no Miner could reach. Shown in red, and left out of the order.
var unreachable_tiles: Dictionary = {}
var auto_harvest: bool = false

var _territory: TerritoryManager
var _menu: MiningMenu
var _stroke_active: bool = false
## Tiles this stroke already passed, so that going back over one doesn't undo it.
var _stroke_tiles: Dictionary = {}
## Whether this stroke marks or unmarks. Its first tile decides.
var _stroke_marks: Variant = null
var _drawn_signature: int = 0
var _drawn_revision: int = -1

func _init(territory: TerritoryManager, menu: MiningMenu) -> void:
	_territory = territory
	_menu = menu

## Whether the player is choosing a Miner, a job or tiles, so clicks belong to this.
func is_active() -> bool:
	return state != State.INACTIVE and state != State.CONFIRMED

func is_marking() -> bool:
	return state == State.SELECTING_DIG or state == State.SELECTING_HARVEST

## Lets the player pick one of `miners`, as listed by MinerJobs.get_miners().
func pick_from(miners: Array) -> void:
	_clear()
	_menu.show_pickaxe_state()
	_menu.show_miner_picker(miners)
	_enter(State.PICKING_MINER)

## Asks what this Miner should do, starting from the job it has.
func edit(unit_id: int, job: Dictionary) -> void:
	var had_auto_harvest := auto_harvest
	_clear()
	unit_ids = [unit_id]
	# A job of another kind leaves the checkbox as the player last set it.
	auto_harvest = had_auto_harvest
	match int(job.get("job_type", MinerJobs.Type.IDLE)):
		MinerJobs.Type.DIG:
			auto_harvest = job["dig_auto_harvest_first_ore"]
			for tile in MinerJobs.to_tiles(job["dig_tiles"]):
				dig_tiles[tile] = true
		MinerJobs.Type.HARVEST:
			for tile in MinerJobs.to_tiles(job["assigned_ore_tiles"]):
				ore_tiles[tile] = true
	_find_unreachable()
	_menu.show_job_prompt(auto_harvest)
	_enter(State.JOB_PROMPT)

## Starts marking for Miners chosen on the map, with nothing marked yet.
func begin(chosen_unit_ids: Array[int], marking_state: State) -> void:
	_clear()
	unit_ids = chosen_unit_ids.duplicate()
	_menu.show_confirm_state()
	_enter(marking_state)

func choose_dig(harvest_first_ore: bool) -> void:
	if unit_ids.is_empty():
		return
	auto_harvest = harvest_first_ore
	_find_unreachable()
	_menu.show_confirm_state()
	_enter(State.SELECTING_DIG)

func choose_harvest() -> void:
	if unit_ids.is_empty():
		return
	_menu.show_confirm_state()
	_enter(State.SELECTING_HARVEST)

## `has_work` is whether any of the player's Miners has a job, which stays on show.
func cancel(has_work: bool) -> void:
	_clear()
	_menu.show_pickaxe_state()
	_enter(State.CONFIRMED if has_work else State.INACTIVE)

## Ends the selection and returns what was ordered: `unit_ids`, `job_type`, `tiles` and
## `auto_harvest`. Empty when no Miner is chosen.
func take_order() -> Dictionary:
	if unit_ids.is_empty():
		return {}
	var order := {
		"unit_ids": unit_ids.duplicate(),
		"job_type": MinerJobs.Type.IDLE,
		"tiles": [] as Array[Vector2i],
		"auto_harvest": auto_harvest,
	}
	order["unit_ids"].sort()
	if state == State.SELECTING_DIG:
		order["job_type"] = MinerJobs.Type.DIG
		order["tiles"].assign(dig_tiles.keys().filter(
			func(tile: Vector2i) -> bool: return not unreachable_tiles.has(tile)
		))
	elif state == State.SELECTING_HARVEST:
		order["job_type"] = MinerJobs.Type.HARVEST
		order["tiles"].assign(ore_tiles.keys())
	_clear()
	_menu.show_pickaxe_state()
	_enter(State.CONFIRMED)
	return order

## Forgets chosen Miners that died. Losing the last one cancels the selection.
func keep_only(living_unit_ids: Dictionary, has_work: bool) -> void:
	if unit_ids.is_empty():
		return
	unit_ids = unit_ids.filter(func(unit_id: int) -> bool: return living_unit_ids.has(unit_id))
	if unit_ids.is_empty():
		cancel(has_work)

## Marks or unmarks one tile to dig. Returns whether it is marked now.
func toggle_dig(tile: Vector2i) -> bool:
	if state != State.SELECTING_DIG or not _can_mark(tile):
		return false
	_mark_dig(tile, not dig_tiles.has(tile))
	return dig_tiles.has(tile)

## Adds ore to the end of the queue or takes it out. Returns whether that was possible.
func toggle_ore(tile: Vector2i) -> bool:
	if state != State.SELECTING_HARVEST:
		return false
	if not _territory.is_ore_tile(tile):
		DebugConsole.log_msg("MiningJob: reject harvest tile=%s reason=not_ore" % str(tile))
		return false
	if not _territory.is_ore_revealed_to_team(tile, GameState.local_team):
		DebugConsole.log_msg("MiningJob: reject harvest tile=%s reason=hidden" % str(tile))
		return false
	if not ore_tiles.erase(tile):
		ore_tiles[tile] = true
	changed.emit()
	return true

func begin_stroke(tile: Vector2i) -> void:
	end_stroke()
	_stroke_active = true
	drag_to(tile)

## Marks or unmarks tiles as the pointer passes them, all the same way as the first.
func drag_to(tile: Vector2i) -> void:
	if not _stroke_active or _stroke_tiles.has(tile):
		return
	_stroke_tiles[tile] = true
	if state == State.SELECTING_HARVEST:
		toggle_ore(tile)
	elif _can_mark(tile):
		if _stroke_marks == null:
			_stroke_marks = not dig_tiles.has(tile)
		if dig_tiles.has(tile) != _stroke_marks:
			_mark_dig(tile, _stroke_marks)

func end_stroke() -> void:
	_stroke_active = false
	_stroke_tiles.clear()
	_stroke_marks = null

## A hidden cave can be marked like solid ground, so that clicking doesn't give it away.
## Once the player has explored it, it is ordinary air and there is nothing to dig.
func drop_explored_caves() -> void:
	if state != State.SELECTING_DIG:
		return
	var explored := dig_tiles.keys().filter(
		func(tile: Vector2i) -> bool: return not _can_mark(tile) and not _territory.has_ground_at_tile(tile)
	)
	if explored.is_empty():
		return
	for tile: Vector2i in explored:
		dig_tiles.erase(tile)
	_find_unreachable()
	changed.emit()

## Shows the marks, or the jobs Miners already have when nothing is being dug up.
## `assigned` holds dig tiles and `colors` a color, both by unit id.
func draw(assigned: Dictionary, colors: Dictionary) -> void:
	var color: Color = colors.get(unit_ids[0], Color.WHITE) if not unit_ids.is_empty() else Color.WHITE
	# This runs every tick and rebuilding the overlay layers is slow, so only do it when
	# something changed here or someone else changed the layers.
	var signature := hash([state, dig_tiles, unreachable_tiles, ore_tiles.keys(), assigned, colors, color])
	if signature == _drawn_signature and _territory.mining_overlay_revision == _drawn_revision:
		return
	_territory.clear_mining_selection_visuals()
	if state == State.SELECTING_DIG:
		_territory.set_mining_draft_tiles(dig_tiles, Color(color, TerritoryManager.MINING_DRAFT_ALPHA))
		_territory.set_mining_invalid_tiles(unreachable_tiles)
	elif state != State.INACTIVE:
		_territory.set_passive_mining_assignments(assigned, colors)
	if state == State.SELECTING_HARVEST:
		_territory.set_harvest_queue_overlay(ore_tiles.keys())
	else:
		_territory.clear_harvest_queue_overlay()
	_drawn_signature = signature
	_drawn_revision = _territory.mining_overlay_revision

func _enter(new_state: State) -> void:
	state = new_state
	changed.emit()

func _clear() -> void:
	unit_ids.clear()
	dig_tiles.clear()
	ore_tiles.clear()
	unreachable_tiles.clear()
	auto_harvest = false
	end_stroke()

## Protected ground can be marked too. It turns red, which says why it can't be dug.
func _can_mark(tile: Vector2i) -> bool:
	return _territory.is_dig_selectable_tile(tile, GameState.local_team) or _territory.is_protected_terrain_tile(tile)

func _mark_dig(tile: Vector2i, marked: bool) -> void:
	if marked:
		dig_tiles[tile] = true
	else:
		dig_tiles.erase(tile)
	_find_unreachable()
	changed.emit()

func _find_unreachable() -> void:
	unreachable_tiles = _territory.get_invalid_mining_selection_tiles(dig_tiles, GameState.local_team)
