extends Node

signal team_assigned(peer_id: int, team: int)
signal money_updated(peer_id: int, money: int)
signal local_state_updated(team: int, money: int)
signal world_settings_updated(map_width: int, map_height: int, map_seed: int)
signal fog_settings_updated(fog_of_war_enabled: bool)
signal player_removed(peer_id: int)
signal peer_disconnected_graceful(peer_id: int)
signal peer_reconnected(peer_id: int)
## Host-owned match lifecycle. `winner_team` is Team.NONE for a draw.
signal match_state_updated(phase: int, winner_team: int)
signal rematch_votes_updated(teams: Array)

enum Team {
	NONE = -1,
	LEFT = 0,
	RIGHT = 1,
}

## PREPARING waits for every assigned team, ACTIVE simulates gameplay and
## FINISHED freezes it. Pause and disconnect suspension are separate states.
enum MatchPhase {
	PREPARING,
	ACTIVE,
	FINISHED,
}

const LOBBY_RESERVATION_TIMEOUT_MSEC: int = 60000
const STARTING_MONEY: int = 100
const PASSIVE_INCOME_INTERVAL_SEC: float = 10.0
const PASSIVE_INCOME_AMOUNT: int = 1
## Which scene the game is currently in, so reconnecting clients land in the right place.
## Set by scene scripts on _ready(). Values: "boot_menu", "lobby", "game"
var current_scene: String = "boot_menu"
const DEFAULT_MAP_WIDTH: int = 64
const DEFAULT_MAP_HEIGHT: int = 20
const DEFAULT_MAP_SEED: int = 0
const DEFAULT_FOG_OF_WAR_ENABLED: bool = true

var local_team: int = Team.NONE
var local_money: int = 0
var map_width: int = DEFAULT_MAP_WIDTH
var map_height: int = DEFAULT_MAP_HEIGHT
var map_seed: int = DEFAULT_MAP_SEED
var fog_of_war_enabled: bool = DEFAULT_FOG_OF_WAR_ENABLED

var _peer_team: Dictionary = {}
var _peer_money: Dictionary = {}
var _spawn_queue: Array[Dictionary] = []
var _inactive_peers: Dictionary = {}
var _disconnected_peer_id: int = -1
var _passive_income_timer: Timer = null
var match_phase: int = MatchPhase.PREPARING
var match_winner_team: int = Team.NONE
## Keyed by team so a reconnecting player keeps their seat, not their vote.
var _rematch_votes: Dictionary = {}

func _ready() -> void:
	_setup_passive_income_timer()
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	if NetworkManager:
		NetworkManager.host_started.connect(_on_host_started)
		NetworkManager.join_started.connect(_on_join_started)

func _on_host_started(_port: int) -> void:
	DebugConsole.log_msg("GS._on_host_started: is_server=%s peer_team=%s inactive=%s" % [str(multiplayer.is_server()), str(_peer_team.keys()), str(_inactive_peers.keys())])
	if multiplayer.multiplayer_peer == null or not multiplayer.is_server():
		return
	var is_rehost := _peer_team.has(1)
	_assign_team_to_peer(1)
	_update_passive_income_timer_state()
	if not is_rehost:
		if map_seed == DEFAULT_MAP_SEED:
			map_seed = _generate_seed()
		_send_world_settings_to_local()

func _on_join_started(_address: String, _port: int) -> void:
	_update_passive_income_timer_state()
	if not NetworkManager._is_reconnecting:
		_reset_local_state()
		_reset_world_settings()

func _on_peer_connected(peer_id: int) -> void:
	DebugConsole.log_msg("GS._on_peer_connected: peer=%d is_server=%s inactive=%s" % [peer_id, str(multiplayer.is_server()), str(_inactive_peers.keys())])
	if multiplayer.is_server():
		if not try_restore_peer(peer_id, NetworkManager.get_peer_token(peer_id)):
			_assign_team_to_peer(peer_id)
		_send_world_settings(peer_id)

func _on_peer_disconnected(peer_id: int) -> void:
	DebugConsole.log_msg("GS._on_peer_disconnected: peer=%d team=%d" % [peer_id, _peer_team.get(peer_id, Team.NONE)])
	var team: int = _peer_team.get(peer_id, Team.NONE)
	if team != Team.NONE:
		_inactive_peers[peer_id] = {
			"team": team,
			"money": _peer_money.get(peer_id, 0),
			"disconnect_time": Time.get_ticks_msec(),
			"reconnect_token": NetworkManager.get_peer_token(peer_id),
		}
		_disconnected_peer_id = peer_id
		peer_disconnected_graceful.emit(peer_id)
	NetworkManager._peer_tokens.erase(peer_id)
	_peer_team.erase(peer_id)
	_peer_money.erase(peer_id)
	# A departed player can no longer agree to a rematch. The waiting player's
	# vote stays so the rematch starts as soon as the opponent returns and agrees.
	if team != Team.NONE and _rematch_votes.has(team):
		_rematch_votes.erase(team)
		_broadcast_rematch_votes()
	player_removed.emit(peer_id)

func try_restore_peer(new_peer_id: int, token: String = "") -> bool:
	if _inactive_peers.is_empty():
		DebugConsole.log_msg("GS.try_restore_peer: no inactive peers")
		return false
	var old_peer_id: int = -1
	for candidate in _inactive_peers.keys():
		if not token.is_empty() and _inactive_peers[candidate].get("reconnect_token", "") == token:
			old_peer_id = candidate
			break
	if old_peer_id == -1:
		return false
	DebugConsole.log_msg("GS.try_restore_peer: restoring old=%d as new=%d" % [old_peer_id, new_peer_id])
	var record: Dictionary = _inactive_peers[old_peer_id]
	var team: int = record["team"]
	var money: int = record["money"]
	_peer_team[new_peer_id] = team
	_peer_money[new_peer_id] = money
	if new_peer_id == 1:
		_receive_player_state(team, money)
	else:
		_receive_player_state.rpc_id(new_peer_id, team, money)
		# Tell the reconnecting client which scene to load
		_receive_scene_redirect.rpc_id(new_peer_id, current_scene)
	clear_inactive_peer(old_peer_id)
	peer_reconnected.emit(new_peer_id)
	team_assigned.emit(new_peer_id, team)
	money_updated.emit(new_peer_id, money)
	return true

## A running match keeps its slot reserved until the host ends the session.
## A lobby may accept a new player after an abandoned reservation expires.
func expire_lobby_reservations() -> void:
	if current_scene != "lobby":
		return
	for peer_id in _inactive_peers.keys():
		var disconnected_at := int(_inactive_peers[peer_id].get("disconnect_time", Time.get_ticks_msec()))
		if Time.get_ticks_msec() - disconnected_at >= LOBBY_RESERVATION_TIMEOUT_MSEC:
			clear_inactive_peer(peer_id)

func clear_inactive_peer(peer_id: int) -> void:
	_inactive_peers.erase(peer_id)
	_disconnected_peer_id = -1

func _assign_team_to_peer(peer_id: int) -> void:
	if multiplayer.multiplayer_peer == null or not multiplayer.is_server():
		return
	if _peer_team.has(peer_id):
		return
	if _peer_team.size() + _inactive_peers.size() >= 2:
		return
	var left_count := _count_team(Team.LEFT)
	var right_count := _count_team(Team.RIGHT)
	var team := Team.LEFT if left_count <= right_count else Team.RIGHT
	_peer_team[peer_id] = team
	_peer_money[peer_id] = STARTING_MONEY
	team_assigned.emit(peer_id, team)
	money_updated.emit(peer_id, STARTING_MONEY)
	if peer_id == 1:
		_receive_player_state(team, STARTING_MONEY)
	else:
		_receive_player_state.rpc_id(peer_id, team, STARTING_MONEY)

func set_world_settings(
	width: int,
	height: int,
	map_seed_val: int,
	fog_enabled: bool = DEFAULT_FOG_OF_WAR_ENABLED
) -> void:
	map_width = width
	map_height = height
	map_seed = map_seed_val
	fog_of_war_enabled = fog_enabled
	world_settings_updated.emit(map_width, map_height, map_seed)
	fog_settings_updated.emit(fog_of_war_enabled)
	if multiplayer.multiplayer_peer != null and multiplayer.is_server():
		_broadcast_world_settings()

func set_world_size(width: int, height: int) -> void:
	set_world_settings(width, height, map_seed, fog_of_war_enabled)

func _count_team(team: int) -> int:
	var count := 0
	for assigned_team in _peer_team.values():
		if assigned_team == team:
			count += 1
	for record in _inactive_peers.values():
		if record["team"] == team:
			count += 1
	return count

@rpc("authority", "reliable")
func _receive_player_state(team: int, money: int) -> void:
	local_team = team
	local_money = money
	local_state_updated.emit(team, money)

## Called by the host to tell a reconnecting client which scene to load.
@rpc("authority", "reliable")
func _receive_scene_redirect(scene_name: String) -> void:
	# Skip if we're already on the correct scene
	if current_scene == scene_name:
		return
	var scene_path: String = ""
	match scene_name:
		"game":
			scene_path = "res://scenes/game.tscn"
		"lobby":
			scene_path = "res://scenes/lobby.tscn"
		_:
			scene_path = "res://scenes/boot_menu.tscn"
	get_tree().change_scene_to_file(scene_path)

@rpc("any_peer", "reliable")
func request_current_scene() -> void:
	if multiplayer.multiplayer_peer == null or not multiplayer.is_server():
		return
	var sender := multiplayer.get_remote_sender_id()
	if get_team_for_peer(sender) != Team.NONE:
		_send_world_settings(sender)
		_receive_scene_redirect.rpc_id(sender, current_scene)

func get_team_for_peer(peer_id: int) -> int:
	return _peer_team.get(peer_id, Team.NONE)

func get_peer_id_for_team(team: int) -> int:
	for raw_peer_id in _peer_team.keys():
		var peer_id := int(raw_peer_id)
		if int(_peer_team[peer_id]) == team:
			return peer_id
	return -1

func get_money_for_peer(peer_id: int) -> int:
	return _peer_money.get(peer_id, 0)

func set_current_scene(scene_name: String) -> void:
	current_scene = scene_name
	_update_passive_income_timer_state()

func set_money_for_peer(peer_id: int, money: int) -> void:
	if multiplayer.multiplayer_peer == null or not multiplayer.is_server():
		return
	_peer_money[peer_id] = money
	money_updated.emit(peer_id, money)
	if peer_id == 1:
		_receive_player_state(_peer_team.get(peer_id, Team.NONE), money)
	elif multiplayer.get_peers().has(peer_id):
		_receive_player_state.rpc_id(peer_id, _peer_team.get(peer_id, Team.NONE), money)

func enqueue_spawn(request: Dictionary) -> void:
	if multiplayer.multiplayer_peer == null or not multiplayer.is_server():
		return
	_spawn_queue.append(request)

func dequeue_spawn() -> Dictionary:
	if _spawn_queue.is_empty():
		return {}
	return _spawn_queue.pop_front()

func _reset_local_state() -> void:
	local_team = Team.NONE
	local_money = 0
	local_state_updated.emit(local_team, local_money)

func _reset_world_settings() -> void:
	map_width = DEFAULT_MAP_WIDTH
	map_height = DEFAULT_MAP_HEIGHT
	map_seed = DEFAULT_MAP_SEED
	fog_of_war_enabled = DEFAULT_FOG_OF_WAR_ENABLED
	world_settings_updated.emit(map_width, map_height, map_seed)
	fog_settings_updated.emit(fog_of_war_enabled)

## Clears all session data. Call when starting a brand new game session.
func reset_all() -> void:
	_peer_team.clear()
	_peer_money.clear()
	_inactive_peers.clear()
	_disconnected_peer_id = -1
	_spawn_queue.clear()
	match_phase = MatchPhase.PREPARING
	match_winner_team = Team.NONE
	_rematch_votes.clear()
	if _passive_income_timer != null:
		_passive_income_timer.stop()
	_reset_local_state()
	_reset_world_settings()

func _broadcast_world_settings() -> void:
	_send_world_settings_to_local()
	for peer_id in _peer_team.keys():
		if peer_id != 1:
			_send_world_settings(peer_id)

func _send_world_settings(peer_id: int) -> void:
	_receive_world_settings.rpc_id(
		peer_id,
		map_width,
		map_height,
		map_seed,
		fog_of_war_enabled
	)

func _send_world_settings_to_local() -> void:
	_receive_world_settings(map_width, map_height, map_seed, fog_of_war_enabled)

@rpc("authority", "reliable")
func _receive_world_settings(
	width: int,
	height: int,
	map_seed_val: int,
	fog_enabled: bool = DEFAULT_FOG_OF_WAR_ENABLED
) -> void:
	map_width = width
	map_height = height
	map_seed = map_seed_val
	fog_of_war_enabled = fog_enabled
	world_settings_updated.emit(map_width, map_height, map_seed)
	fog_settings_updated.emit(fog_of_war_enabled)

func _generate_seed() -> int:
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	return rng.randi()

func _setup_passive_income_timer() -> void:
	if _passive_income_timer != null:
		return
	_passive_income_timer = Timer.new()
	_passive_income_timer.wait_time = PASSIVE_INCOME_INTERVAL_SEC
	_passive_income_timer.one_shot = false
	_passive_income_timer.timeout.connect(_on_passive_income_timer_timeout)
	add_child(_passive_income_timer)

func _update_passive_income_timer_state() -> void:
	if _passive_income_timer == null:
		return
	var should_run := multiplayer.multiplayer_peer != null \
		and multiplayer.is_server() \
		and current_scene == "game" \
		and is_match_active()
	if should_run:
		if _passive_income_timer.is_stopped():
			_passive_income_timer.start()
	else:
		_passive_income_timer.stop()

func _on_passive_income_timer_timeout() -> void:
	if multiplayer.multiplayer_peer == null or not multiplayer.is_server():
		return
	if current_scene != "game" or not is_match_active():
		return
	for raw_peer_id in _peer_money.keys():
		var peer_id := int(raw_peer_id)
		var current_money := get_money_for_peer(peer_id)
		set_money_for_peer(peer_id, current_money + PASSIVE_INCOME_AMOUNT)

# --- Match lifecycle ---

func is_match_active() -> bool:
	return match_phase == MatchPhase.ACTIVE

func is_match_finished() -> bool:
	return match_phase == MatchPhase.FINISHED

func _has_match_authority() -> bool:
	return multiplayer.multiplayer_peer == null or multiplayer.is_server()

## Host-only. Resets each seat's economy and returns the match to PREPARING.
## Called whenever the host loads a fresh game scene, including rematches.
func begin_match_preparation() -> void:
	if not _has_match_authority():
		return
	_spawn_queue.clear()
	_rematch_votes.clear()
	for raw_peer_id in _peer_team.keys():
		set_money_for_peer(int(raw_peer_id), STARTING_MONEY)
	for record in _inactive_peers.values():
		record["money"] = STARTING_MONEY
	set_match_state(MatchPhase.PREPARING, Team.NONE)
	_broadcast_rematch_votes()

## Host-only. Moving to FINISHED is permanent until the next preparation, so
## duplicate or late transitions can never revive or re-resolve a match.
func set_match_state(phase: int, winner_team: int = Team.NONE) -> bool:
	if not _has_match_authority():
		return false
	if match_phase == MatchPhase.FINISHED and phase == MatchPhase.ACTIVE:
		return false
	if phase == match_phase and winner_team == match_winner_team:
		return false
	if phase == MatchPhase.FINISHED:
		_spawn_queue.clear()
	_apply_match_state(phase, winner_team)
	if multiplayer.multiplayer_peer != null:
		for peer_id in multiplayer.get_peers():
			_receive_match_state.rpc_id(peer_id, phase, winner_team)
	return true

func send_match_state_to(peer_id: int) -> void:
	if multiplayer.multiplayer_peer == null or not multiplayer.is_server() or peer_id <= 1:
		return
	_receive_match_state.rpc_id(peer_id, match_phase, match_winner_team)
	_receive_rematch_votes.rpc_id(peer_id, get_rematch_vote_teams())

## Client-only. A freshly loaded scene waits for the host's authoritative state.
func reset_local_match_state() -> void:
	if _has_match_authority():
		return
	_rematch_votes.clear()
	_apply_match_state(MatchPhase.PREPARING, Team.NONE)

@rpc("authority", "reliable")
func _receive_match_state(phase: int, winner_team: int) -> void:
	_apply_match_state(phase, winner_team)

func _apply_match_state(phase: int, winner_team: int) -> void:
	match_phase = phase
	match_winner_team = winner_team if phase == MatchPhase.FINISHED else Team.NONE
	_update_passive_income_timer_state()
	match_state_updated.emit(match_phase, match_winner_team)

## Host-only. The host loads the next scene first, then its fresh scene calls
## flush_pending_client_scene_reload() so clients can never report readiness
## to the previous, finished scene.
var _pending_client_scene_reload: String = ""

func queue_client_scene_reload(scene_path: String) -> void:
	if multiplayer.multiplayer_peer != null and multiplayer.is_server():
		_pending_client_scene_reload = scene_path

func flush_pending_client_scene_reload() -> void:
	if _pending_client_scene_reload.is_empty():
		return
	var scene_path := _pending_client_scene_reload
	_pending_client_scene_reload = ""
	if multiplayer.multiplayer_peer == null or not multiplayer.is_server():
		return
	for peer_id in multiplayer.get_peers():
		_receive_scene_reload.rpc_id(peer_id, scene_path)

@rpc("authority", "reliable")
func _receive_scene_reload(scene_path: String) -> void:
	if scene_path != "res://scenes/game.tscn":
		return
	get_tree().paused = false
	get_tree().change_scene_to_file(scene_path)

## Host-only. Records a finished-match rematch vote for the requesting seat.
## Returns true when every assigned team has agreed.
func record_rematch_vote(peer_id: int) -> bool:
	if not _has_match_authority() or not is_match_finished():
		return false
	var team := get_team_for_peer(peer_id) if multiplayer.multiplayer_peer != null else local_team
	if team == Team.NONE or _rematch_votes.has(team):
		return false
	_rematch_votes[team] = true
	_broadcast_rematch_votes()
	return has_rematch_agreement()

func has_rematch_agreement() -> bool:
	if not _inactive_peers.is_empty() or _peer_team.is_empty():
		return false
	for team in _peer_team.values():
		if not _rematch_votes.has(team):
			return false
	return true

func get_rematch_vote_teams() -> Array:
	var teams := _rematch_votes.keys()
	teams.sort()
	return teams

func _broadcast_rematch_votes() -> void:
	var teams := get_rematch_vote_teams()
	rematch_votes_updated.emit(teams)
	if multiplayer.multiplayer_peer != null and multiplayer.is_server():
		for peer_id in multiplayer.get_peers():
			_receive_rematch_votes.rpc_id(peer_id, teams)

@rpc("authority", "reliable")
func _receive_rematch_votes(teams: Array) -> void:
	_rematch_votes.clear()
	for team in teams:
		_rematch_votes[int(team)] = true
	rematch_votes_updated.emit(get_rematch_vote_teams())

func get_team_name(team: int) -> String:
	match team:
		Team.LEFT:
			return "Left"
		Team.RIGHT:
			return "Right"
		_:
			return "Unassigned"
