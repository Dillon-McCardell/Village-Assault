class_name TeamVision
extends RefCounted

## Turns troops into sight: explores fog for both teams, keeps this player's current view
## fresh, answers whether a team can see a troop, and fades enemies in and out.
## How far a troop sees is in its VisionComponent. How light spreads is in FogOfWar.

const EXPLORE_INTERVAL_SEC: float = 0.15
const LOOK_INTERVAL_SEC: float = 0.05
const FADE_SEC: float = 0.2
## An enemy counts as seen once it is at least half faded in.
const SEEN_ALPHA: float = 0.5

var _fog: FogOfWar
var _game: Node
var _units_root: Node
var _explore_wait: float = 0.0
var _look_wait: float = 0.0
## Each team's sources for one physics frame, for the host's sight checks.
var _sources: Dictionary = {}
var _sources_frame: int = -1

func _init(fog: FogOfWar, game: Node, units_root: Node) -> void:
	_fog = fog
	_game = game
	_units_root = units_root

## Call when a troop appears, leaves or changes team.
func forget() -> void:
	_sources_frame = -1

## Host-only. Explores what every troop sees now, for its own team.
func explore(delta: float) -> void:
	if not GameState.fog_of_war_enabled:
		return
	_explore_wait -= delta
	if _explore_wait > 0.0:
		return
	_explore_wait = EXPLORE_INTERVAL_SEC
	for troop in _units_root.get_children():
		if troop.is_alive() and troop.team != GameState.Team.NONE:
			_fog.reveal_fog_from_source_for_team(troop.team, _get_source(troop))

## Updates what this player sees.
func look(delta: float) -> void:
	if GameState.fog_of_war_enabled:
		_look_wait -= delta
		if _look_wait > 0.0:
			return
		_look_wait = LOOK_INTERVAL_SEC
	_fog.set_current_fog_vision_sources_for_team(
		GameState.local_team,
		get_sources(GameState.local_team) if GameState.fog_of_war_enabled else []
	)

## Fades enemies toward how well this player sees them.
func fade_enemies(delta: float) -> void:
	for troop: Node2D in _units_root.get_children():
		var target := get_alpha_at(get_sample_position(troop), troop.team)
		if target > 0.0:
			troop.visible = true
		troop.modulate.a = move_toward(troop.modulate.a, target, delta / FADE_SEC)
		if troop.modulate.a <= 0.001 and target <= 0.0:
			troop.visible = false

## Skips the waiting and the fade, after a change of team or settings.
func refresh_now() -> void:
	_look_wait = 0.0
	look(0.0)
	fade_enemies(FADE_SEC)

## Whether `team`'s player can see `troop` through the fog. The host can ask for either
## team, whichever side it plays.
func can_see(team: int, troop: Node2D) -> bool:
	if not GameState.fog_of_war_enabled:
		return true
	var frame := Engine.get_physics_frames()
	if _sources_frame != frame:
		_sources_frame = frame
		_sources.clear()
	if not _sources.has(team):
		_sources[team] = _fog.normalize_fog_sources(get_sources(team))
	return _to_alpha(
		_fog.get_fog_visibility_from_sources(get_sample_position(troop), _sources[team])
	) >= SEEN_ALPHA

## How solid something of `team` at `world_pos` looks on this player's screen.
func get_alpha_at(world_pos: Vector2, team: int) -> float:
	var local_team := GameState.local_team
	if not GameState.fog_of_war_enabled or local_team == GameState.Team.NONE or team == local_team:
		return 1.0
	return _to_alpha(_fog.get_current_fog_visibility_at_world_position(world_pos, local_team))

## Everything that sees for `team`: any living thing in the game with a VisionComponent.
func get_sources(team: int) -> Array:
	var sources: Array = []
	if team == GameState.Team.NONE:
		return sources
	for node in _game.get_tree().get_nodes_in_group(VisionComponent.VISION_SOURCE_GROUP):
		if _game.is_ancestor_of(node) and node.team == team and node.is_alive():
			var source := _get_source(node)
			if not source.is_empty():
				sources.append(source)
	return sources

## The middle of a troop's body, which is what others see of it.
func get_sample_position(troop: Node2D) -> Vector2:
	return troop.position - Vector2(0.0, troop.unit_height * 0.5)

func _get_source(node: Node) -> Dictionary:
	return (node.get_node("VisionComponent") as VisionComponent).get_vision_source()

func _to_alpha(visibility: float) -> float:
	return smoothstep(0.15, 0.6, visibility)
