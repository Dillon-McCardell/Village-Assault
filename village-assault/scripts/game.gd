extends Node2D

signal village_hall_destroyed(team: int)
## Emitted once per match on every peer. `winner_team` is Team.NONE for a draw.
signal match_finished(winner_team: int)
signal test_unit_spawned(unit_id: int)
signal mining_selection_confirmed(payload: Dictionary)

enum MiningSelectionState {
	INACTIVE,
	PICKING_MINER,
	JOB_PROMPT,
	SELECTING_DIG,
	SELECTING_HARVEST,
	CONFIRMED,
}

enum MinerJobType {
	IDLE,
	DIG,
	HARVEST,
}

enum TacticalOrder {
	MOVE,
	ADVANCE,
	DEFEND,
	RETREAT,
}

const Hall = preload("res://scripts/structures/village_hall.gd")
@onready var halls: Array[Hall] = [$LeftHall, $RightHall]
@onready var units_root: Node2D = $Units
@onready var arrows: ArrowVolley = $Arrows
@onready var troop_spawner: MultiplayerSpawner = $TroopSpawner
@onready var spawn_button: Button = $CanvasLayer/UI/SpawnButton
@onready var status_label: Label = $CanvasLayer/UI/StatusLabel
@onready var territory_manager: TerritoryManager = $TerritoryManager
@onready var move_feedback: Node2D = $MoveFeedback
var _last_move_click_world: Variant = null
@onready var camera: Camera2D = $Camera2D
@onready var debug_overlay: TextEdit = $DebugLayer/DebugOverlay
@onready var debug_panel: ColorRect = $DebugLayer/DebugPanel
@onready var debug_info_label: Label = $DebugLayer/DebugInfoLabel
const DEBUG_INFO_REFRESH_INTERVAL_SEC: float = 0.25
var _debug_info_refresh_remaining: float = 0.0
@onready var mining_menu: Control = $CanvasLayer/UI/MiningMenu
@onready var troop_command_ui: TroopCommandUI = $CanvasLayer/UI/TroopCommandUI
const MINER_SCRIPT: GDScript = preload("res://scripts/troops/troop_miner.gd")

var _test_unit_scene: PackedScene = preload("res://scenes/test_unit.tscn")
var _disconnect_overlay_scene: PackedScene = preload("res://scenes/ui/disconnect_overlay.tscn")
var _disconnect_overlay: CanvasLayer
var _pause_menu_scene: PackedScene = preload("res://scenes/ui/pause_menu.tscn")
var _pause_menu: CanvasLayer
var _manual_pauser_id: int = 0
var _manual_pauser_team: int = GameState.Team.NONE
var _disconnect_suspended: bool = false
var _pending_restore_peer: int = 0
var _combat_cache_frame: int = -1
var _mining_visuals_signature: int = 0
var _mining_visuals_revision: int = -1
var _combat_nodes: Array[Node] = []
## Per-team fog vision sources, rebuilt at most once per physics frame.
var _team_vision_frame: int = -1
var _team_vision_sources: Dictionary = {}
var _combat_candidates_by_team: Dictionary = {}
## Per-frame spatial index of enemies: team -> {column bucket -> Array[Node]}.
var _combat_buckets_by_team: Dictionary = {}
var _combat_order_by_team: Dictionary = {}
## team -> {node -> bucket it is filed under}
var _combat_node_bucket_by_team: Dictionary = {}
const COMBAT_BUCKET_WIDTH: float = 64.0
## Troops move a few pixels per tick, so pad queries past a bucket edge.
const COMBAT_BUCKET_MARGIN: float = 16.0
var _local_paused: bool = false
var _camera_anchor_initialized: bool = false
var _anchored_team: int = GameState.Team.NONE
## Set to true when the remote peer sent a "leaving" RPC before disconnecting
var _peer_left_intentionally: bool = false

## Explicit opt-in for free test spawns outside a TestHarness session (GdUnit).
var test_spawns_enabled: bool = false
## Test seam: record scene transitions instead of performing them.
var suppress_scene_changes_for_test: bool = false
var last_requested_scene_change: String = ""
const GAME_SCENE_PATH: String = "res://scenes/game.tscn"
const LOBBY_SCENE_PATH: String = "res://scenes/lobby.tscn"
const MATCH_RESULT_PANEL_SCRIPT: GDScript = preload("res://scripts/ui/match_result_panel.gd")
var _result_panel: CanvasLayer
var _match_ready_peers: Dictionary = {}
var _hall_resolution_pending: bool = false
var _match_finished_emitted: bool = false
var _awaiting_match_start: bool = false
var _match_ready_retry_remaining: float = 0.0
const MATCH_READY_RETRY_INTERVAL_SEC: float = 0.5

const TROOP_CATEGORY: String = "Troops"
## item_id -> Vector2i, filled in as they are bought.
var _troop_sizes: Dictionary = {}
var _troop_scenes: Dictionary = {
	"troop_grunt":  preload("res://scenes/troops/troop_grunt.tscn"),
	"troop_ranger": preload("res://scenes/troops/troop_ranger.tscn"),
	"troop_brute":  preload("res://scenes/troops/troop_brute.tscn"),
	"troop_scout":  preload("res://scenes/troops/troop_scout.tscn"),
	"troop_miner":  preload("res://scenes/troops/troop_miner.tscn"),
}
var _troop_items: Dictionary = {
	"troop_grunt": preload("res://scripts/shop/troops/troop_grunt.gd").new(),
	"troop_ranger": preload("res://scripts/shop/troops/troop_ranger.gd").new(),
	"troop_brute": preload("res://scripts/shop/troops/troop_brute.gd").new(),
	"troop_scout": preload("res://scripts/shop/troops/troop_scout.gd").new(),
	"troop_miner": preload("res://scripts/shop/troops/troop_miner.gd").new(),
}
var _next_unit_id: int = 1
var _mining_selection_state: int = MiningSelectionState.INACTIVE
var _selected_miner_unit_id: int = -1
var _selected_miner_unit_ids: Array[int] = []
var _draft_mining_tiles: Dictionary = {}
var _draft_mining_order: Array[Vector2i] = []
var _invalid_draft_mining_tiles: Dictionary = {}
var _draft_harvest_order: Array[Vector2i] = []
var _draft_harvest_lookup: Dictionary = {}
var _draft_auto_harvest_first_ore: bool = false
var _miner_colors: Dictionary = {}
var _stroke_toggled_tiles: Dictionary = {}
var _selection_drag_active: bool = false
var _stroke_select_mode: Variant = null
var _fog_reveal_scan_remaining: float = 0.0
var _fog_vision_refresh_remaining: float = 0.0
var _selection_cohort_ids: Array[int] = []
var _active_selection_ids: Dictionary = {}
var _troop_selection_drag_active: bool = false
var _troop_selection_drag_start: Vector2 = Vector2.ZERO
var _troop_selection_drag_current: Vector2 = Vector2.ZERO
var _troop_command_right_pressed: bool = false
var _troop_command_right_start: Vector2 = Vector2.ZERO
var _troop_command_right_dragged: bool = false
var _selected_tactical_order: int = TacticalOrder.MOVE
var _troop_command_ui_refresh_remaining: float = 0.0

const MAX_MINERS_PER_PLAYER: int = 6
const FOG_REVEAL_SCAN_INTERVAL_SEC: float = 0.15
const FOG_VISION_REFRESH_INTERVAL_SEC: float = 0.05
const TROOP_VISIBILITY_FADE_DURATION_SEC: float = 0.2
## An enemy counts as seen once it is at least half faded in.
const TROOP_SEEN_ALPHA: float = 0.5
const TROOP_SELECTION_DRAG_THRESHOLD: float = 6.0
const TROOP_COMMAND_UI_REFRESH_INTERVAL_SEC: float = 0.1
const MINER_COLOR_PALETTE: Array[Color] = [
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

func _has_active_multiplayer_peer() -> bool:
	return multiplayer.multiplayer_peer != null

func _is_multiplayer_server() -> bool:
	return _has_active_multiplayer_peer() and multiplayer.is_server()

func _get_local_peer_id_or_default(default_value: int = 0) -> int:
	if not _has_active_multiplayer_peer():
		return default_value
	return multiplayer.get_unique_id()

func _physics_process(delta: float) -> void:
	# The game root runs before its troops, so Hall deaths from the previous tick
	# resolve together here, before anyone acts in the new tick.
	_resolve_pending_hall_destruction()
	_retry_match_ready_report(delta)
	_process_spawn_queue()
	_prune_dead_miner_state()
	_prune_troop_selection()
	_process_loose_ladders(delta)
	_refresh_troop_command_ui(delta)
	_process_troop_fog_reveal(delta)
	_refresh_local_fog_vision(delta)
	_refresh_troop_fog_visibility(delta)

func _ready() -> void:
	GameState.set_current_scene("game")
	units_root.z_as_relative = false
	units_root.z_index = 30
	territory_manager.terrain_rebuilt.connect(_place_halls)
	_place_halls()
	for hall in halls:
		hall.destroyed.connect(village_hall_destroyed.emit)
		hall.destroyed.connect(_on_hall_destroyed)
		$CanvasLayer/UI/HallStatus.track(hall)
	_configure_troop_spawner()
	units_root.child_entered_tree.connect(_invalidate_combat_cache)
	units_root.child_exiting_tree.connect(_invalidate_combat_cache)

	_disconnect_overlay = _disconnect_overlay_scene.instantiate()
	add_child(_disconnect_overlay)

	_pause_menu = _pause_menu_scene.instantiate()
	add_child(_pause_menu)
	_pause_menu.back_pressed.connect(_on_pause_back)
	_pause_menu.main_menu_pressed.connect(_on_pause_main_menu)

	_result_panel = MATCH_RESULT_PANEL_SCRIPT.new()
	add_child(_result_panel)
	_result_panel.rematch_pressed.connect(_on_rematch_pressed)
	_result_panel.lobby_pressed.connect(_on_return_to_lobby_pressed)
	_result_panel.main_menu_pressed.connect(_on_pause_main_menu)
	GameState.match_state_updated.connect(_on_match_state_updated)
	GameState.rematch_votes_updated.connect(_on_rematch_votes_updated)
	GameState.player_removed.connect(_on_match_player_removed)

	GameState.peer_disconnected_graceful.connect(_on_peer_disconnected_graceful)
	GameState.peer_reconnected.connect(_on_peer_reconnected)
	territory_manager.tile_destroyed.connect(_on_territory_tile_destroyed)
	territory_manager.ladder_placed.connect(_on_territory_ladder_placed)
	territory_manager.ladders_fell.connect(_on_territory_ladders_fell)
	territory_manager.ore_revealed_for_team.connect(_on_ore_revealed_for_team)
	territory_manager.ore_depleted.connect(_on_ore_depleted)
	territory_manager.fog_revealed_for_team.connect(_on_fog_revealed_for_team)

	NetworkManager.server_disconnected.connect(_on_server_disconnected_game)
	NetworkManager.reconnect_succeeded.connect(_on_reconnect_succeeded_game)
	NetworkManager.local_disconnected.connect(_on_local_disconnected_game)

	_disconnect_overlay.return_to_menu_pressed.connect(_on_disconnect_return_to_menu)

	spawn_button.pressed.connect(_on_spawn_pressed)
	if mining_menu.has_signal("confirm_pressed"):
		mining_menu.confirm_pressed.connect(confirm_mining_selection)
	if mining_menu.has_signal("cancel_pressed"):
		mining_menu.cancel_pressed.connect(cancel_mining_selection)
	if mining_menu.has_signal("miner_selected"):
		mining_menu.miner_selected.connect(select_miner_for_mining)
	if mining_menu.has_signal("dig_job_requested"):
		mining_menu.dig_job_requested.connect(_on_dig_job_requested)
	if mining_menu.has_signal("harvest_job_requested"):
		mining_menu.harvest_job_requested.connect(_on_harvest_job_requested)
	if troop_command_ui != null:
		troop_command_ui.order_requested.connect(_on_tactical_order_requested)
		troop_command_ui.restore_all_requested.connect(restore_full_troop_selection)
		troop_command_ui.type_filter_requested.connect(filter_troop_selection_to_type)
		troop_command_ui.roster_selection_requested.connect(set_troop_selection_active)
		troop_command_ui.roster_type_selection_requested.connect(set_troop_type_active)
		troop_command_ui.role_action_requested.connect(_on_role_action_requested)
	_connect_picker_cancel_buttons()
	GameState.local_state_updated.connect(_on_local_state_updated)
	GameState.world_settings_updated.connect(_on_world_settings_updated)
	GameState.fog_settings_updated.connect(_on_fog_settings_updated)
	if camera.has_signal("zoom_changed"):
		camera.zoom_changed.connect(_on_camera_zoom_changed)
	_update_status()
	_update_camera_limits()
	territory_manager.set_fog_of_war_enabled(GameState.fog_of_war_enabled)
	territory_manager.set_fog_local_team(GameState.local_team)
	_refresh_mining_selection_visuals()
	_use_monospace_console_font()
	DebugConsole.set_label(debug_overlay)
	UserSettings.debug_overlay_changed.connect(_apply_debug_overlay_setting)
	_apply_debug_overlay_setting(UserSettings.debug_overlay_enabled)
	DebugConsole.log_msg("Game ready. is_server=%s" % str(_is_multiplayer_server()))
	spawn_button.visible = are_test_spawns_allowed()
	if _has_active_multiplayer_peer() and not _is_multiplayer_server():
		GameState.reset_local_match_state()
		_awaiting_match_start = true
		_match_ready_retry_remaining = MATCH_READY_RETRY_INTERVAL_SEC
		call_deferred("_request_world_ready")
	else:
		# Every host scene load is a fresh match. The host's own seat is ready
		# once its scene and Halls exist; clients report in via world-ready.
		GameState.begin_match_preparation()
		GameState.flush_pending_client_scene_reload()
		_mark_peer_match_ready(_get_local_peer_id_or_default(1))
	_on_match_state_updated(GameState.match_phase, GameState.match_winner_team)
	if TestHarness.is_active():
		TestHarness.on_game_ready(self)

func _place_halls() -> void:
	for hall in halls:
		hall.place(territory_manager.get_hall_foundation(hall.team), territory_manager.tile_size)

# --- Match lifecycle (host-owned) ---

## Host-only. Play starts once every assigned seat has a ready scene and no
## seat is waiting on a reconnect. Offline scenes have no seats to wait for.
func _mark_peer_match_ready(peer_id: int) -> void:
	if _has_active_multiplayer_peer() and not _is_multiplayer_server():
		return
	if GameState.match_phase != GameState.MatchPhase.PREPARING:
		return
	_match_ready_peers[peer_id] = true
	_try_start_match()

func _try_start_match() -> void:
	if GameState.match_phase != GameState.MatchPhase.PREPARING:
		return
	if _has_active_multiplayer_peer():
		if not GameState._inactive_peers.is_empty():
			return
		for raw_peer_id in GameState._peer_team.keys():
			if not _match_ready_peers.has(int(raw_peer_id)):
				return
	for hall in halls:
		if hall.attack_rect.size == Vector2.ZERO:
			return
	DebugConsole.log_msg("Match: active ready=%s" % str(_match_ready_peers.keys()))
	GameState.set_match_state(GameState.MatchPhase.ACTIVE)

func _on_hall_destroyed(_team: int) -> void:
	if _has_active_multiplayer_peer() and not _is_multiplayer_server():
		return
	_hall_resolution_pending = true

## Deterministic rule: a lone fallen Hall loses; both Halls falling within one
## simulation tick is a draw. Duplicate destruction events resolve only once.
func _resolve_pending_hall_destruction() -> void:
	if not _hall_resolution_pending:
		return
	_hall_resolution_pending = false
	if not GameState.is_match_active():
		return
	var left_alive: bool = halls[GameState.Team.LEFT].is_alive()
	var right_alive: bool = halls[GameState.Team.RIGHT].is_alive()
	if left_alive and right_alive:
		return
	var winner := GameState.Team.NONE
	if left_alive:
		winner = GameState.Team.LEFT
	elif right_alive:
		winner = GameState.Team.RIGHT
	DebugConsole.log_msg("Match: finished winner=%d" % winner)
	GameState.set_match_state(GameState.MatchPhase.FINISHED, winner)

func _on_match_state_updated(phase: int, winner_team: int) -> void:
	if phase != GameState.MatchPhase.ACTIVE:
		arrows.clear()
	if phase != GameState.MatchPhase.PREPARING:
		_awaiting_match_start = false
	if phase != GameState.MatchPhase.FINISHED:
		_match_finished_emitted = false
		_result_panel.hide_result()
		return
	if _mining_selection_state != MiningSelectionState.INACTIVE:
		cancel_mining_selection()
	clear_troop_selection()
	_troop_selection_drag_active = false
	_troop_command_right_pressed = false
	_result_panel.show_result(get_local_match_outcome(), GameState.get_rematch_vote_teams())
	_refresh_result_controls()
	if not _match_finished_emitted:
		_match_finished_emitted = true
		match_finished.emit(winner_team)

## "victory", "defeat" or "draw" from the local seat's perspective.
func get_local_match_outcome() -> String:
	if not GameState.is_match_finished():
		return ""
	if GameState.match_winner_team == GameState.Team.NONE:
		return "draw"
	return "victory" if GameState.match_winner_team == GameState.local_team else "defeat"

func _on_rematch_votes_updated(teams: Array) -> void:
	if GameState.is_match_finished():
		_result_panel.set_rematch_votes(teams, GameState.local_team)
		_refresh_result_controls()

func _on_match_player_removed(_peer_id: int) -> void:
	_refresh_result_controls()

## Rematch needs the opponent present. The host can always take the session
## back to the lobby; a client needs the host connected to ask for it.
func _refresh_result_controls() -> void:
	if _result_panel == null or not GameState.is_match_finished():
		return
	var connected := _has_active_multiplayer_peer()
	var opponent_present := connected and not multiplayer.get_peers().is_empty()
	if connected and _is_multiplayer_server():
		opponent_present = opponent_present and GameState._inactive_peers.is_empty()
	_result_panel.set_controls_enabled(opponent_present, connected and (_is_multiplayer_server() or opponent_present))

func _on_rematch_pressed() -> void:
	if not GameState.is_match_finished():
		return
	if _is_multiplayer_server() or not _has_active_multiplayer_peer():
		_apply_rematch_request(_get_local_peer_id_or_default(1))
	else:
		_request_rematch.rpc_id(1)

@rpc("any_peer", "reliable")
func _request_rematch() -> void:
	if not _is_multiplayer_server():
		return
	_apply_rematch_request(multiplayer.get_remote_sender_id())

func _apply_rematch_request(peer_id: int) -> bool:
	if not GameState.record_rematch_vote(peer_id):
		return false
	DebugConsole.log_msg("Match: rematch agreed")
	# Host reloads first; its fresh scene then tells clients to follow.
	GameState.queue_client_scene_reload(GAME_SCENE_PATH)
	_change_local_scene(GAME_SCENE_PATH)
	return true

func _on_return_to_lobby_pressed() -> void:
	if not GameState.is_match_finished():
		return
	if _is_multiplayer_server():
		_apply_return_to_lobby_request(1)
	elif _has_active_multiplayer_peer():
		_request_return_to_lobby.rpc_id(1)

@rpc("any_peer", "reliable")
func _request_return_to_lobby() -> void:
	if not _is_multiplayer_server():
		return
	_apply_return_to_lobby_request(multiplayer.get_remote_sender_id())

## Either seat may decline a rematch; the host then moves the session to the
## lobby, where it can start a fresh match once both players are present.
func _apply_return_to_lobby_request(peer_id: int) -> bool:
	if not _is_multiplayer_server() or not GameState.is_match_finished():
		return false
	if GameState.get_team_for_peer(peer_id) == GameState.Team.NONE:
		return false
	DebugConsole.log_msg("Match: return to lobby requested by peer=%d" % peer_id)
	GameState.set_match_state(GameState.MatchPhase.PREPARING)
	_load_scene_for_session.rpc(LOBBY_SCENE_PATH)
	return true

@rpc("authority", "reliable", "call_local")
func _load_scene_for_session(scene_path: String) -> void:
	if scene_path not in [GAME_SCENE_PATH, LOBBY_SCENE_PATH]:
		return
	_change_local_scene(scene_path)

func _change_local_scene(scene_path: String) -> void:
	last_requested_scene_change = scene_path
	if suppress_scene_changes_for_test:
		return
	get_tree().paused = false
	get_tree().change_scene_to_file(scene_path)

## Client-only. A report sent while the host is still swapping scenes is
## dropped, so a fresh scene keeps reporting until the host starts the match.
func _retry_match_ready_report(delta: float) -> void:
	if not _awaiting_match_start:
		return
	if not _has_active_multiplayer_peer() or _is_multiplayer_server() or _disconnect_suspended:
		return
	if GameState.match_phase != GameState.MatchPhase.PREPARING:
		_awaiting_match_start = false
		return
	_match_ready_retry_remaining -= delta
	if _match_ready_retry_remaining > 0.0:
		return
	_match_ready_retry_remaining = MATCH_READY_RETRY_INTERVAL_SEC
	_request_world_ready()

func get_opposing_hall(team: int) -> Hall:
	if team == GameState.Team.LEFT:
		return $RightHall
	if team == GameState.Team.RIGHT:
		return $LeftHall
	return null

func _input(event: InputEvent) -> void:
	# After a result only the result controls accept input.
	if GameState.is_match_finished():
		return
	if event is InputEventMouseButton or event is InputEventMouseMotion:
		_handle_mining_selection_input(event)
		if _is_mining_interaction_active():
			return
		_handle_troop_selection_input(event)

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		if multiplayer.multiplayer_peer == null:
			return
		if _local_paused:
			# Unpause is handled by pause_menu's own ESC handler
			return
		if GameState.is_match_finished():
			return
		_request_pause()

func _on_spawn_pressed() -> void:
	if multiplayer.multiplayer_peer == null:
		push_warning("Not connected. Host or join before spawning.")
		return
	if _is_multiplayer_server():
		request_spawn_test_unit()
	else:
		request_spawn_test_unit.rpc_id(1)

## The normal HUD shows only money. Connection and team details live in the
## debug overlay.
func _update_status() -> void:
	status_label.text = "$%d" % GameState.local_money if GameState.local_team != GameState.Team.NONE else ""
	_refresh_debug_info()

func get_connection_status_text() -> String:
	if multiplayer.multiplayer_peer == null:
		return "Status: Offline"
	if _is_multiplayer_server():
		return "Status: Hosting"
	return "Status: Connected"

## Console logs read best in a normal system monospace font, smoothed and
## linearly filtered, rather than the pixel UI font.
func _use_monospace_console_font() -> void:
	var mono := SystemFont.new()
	mono.font_names = PackedStringArray(["Menlo", "SF Mono", "Consolas", "DejaVu Sans Mono", "Liberation Mono", "monospace"])
	mono.antialiasing = TextServer.FONT_ANTIALIASING_GRAY
	debug_overlay.add_theme_font_override("font", mono)
	debug_overlay.add_theme_font_size_override("font_size", 13)
	debug_overlay.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR

func _apply_debug_overlay_setting(enabled: bool) -> void:
	debug_panel.visible = enabled
	debug_overlay.visible = enabled
	debug_info_label.visible = enabled
	if enabled:
		DebugConsole.refresh_console()
		_refresh_debug_info()

func _process(delta: float) -> void:
	if not UserSettings.debug_overlay_enabled:
		return
	_debug_info_refresh_remaining -= delta
	if _debug_info_refresh_remaining > 0.0:
		return
	_debug_info_refresh_remaining = DEBUG_INFO_REFRESH_INTERVAL_SEC
	_refresh_debug_info()

func _refresh_debug_info() -> void:
	if debug_info_label == null or not UserSettings.debug_overlay_enabled:
		return
	var parts: PackedStringArray = [
		"FPS: %d" % Engine.get_frames_per_second(),
		get_connection_status_text(),
	]
	if GameState.local_team != GameState.Team.NONE:
		parts.append("Team: %s" % GameState.get_team_name(GameState.local_team))
	if units_root != null:
		parts.append("Troops: %d" % units_root.get_child_count())
	# One item per line in the left margin, clear of the centered action bar.
	debug_info_label.text = "\n".join(parts)

func _on_local_state_updated(_team: int, _money: int) -> void:
	_update_status()
	territory_manager.set_fog_local_team(_team)
	_fog_vision_refresh_remaining = 0.0
	_refresh_local_fog_vision(FOG_VISION_REFRESH_INTERVAL_SEC)
	_refresh_troop_fog_visibility(TROOP_VISIBILITY_FADE_DURATION_SEC)
	if _team != GameState.Team.NONE and (not _camera_anchor_initialized or _team != _anchored_team):
		_update_camera_anchor()

func _on_world_settings_updated(_map_width: int, _map_height: int, _map_seed: int) -> void:
	_update_camera_limits()
	territory_manager.set_fog_of_war_enabled(GameState.fog_of_war_enabled)
	territory_manager.set_fog_local_team(GameState.local_team)
	if GameState.local_team != GameState.Team.NONE and not _camera_anchor_initialized:
		_update_camera_anchor()
	_refresh_mining_selection_visuals()

func _on_fog_settings_updated(fog_enabled: bool) -> void:
	territory_manager.set_fog_of_war_enabled(fog_enabled)
	_fog_vision_refresh_remaining = 0.0
	_refresh_local_fog_vision(FOG_VISION_REFRESH_INTERVAL_SEC)
	_refresh_troop_fog_visibility(TROOP_VISIBILITY_FADE_DURATION_SEC)

func _on_camera_zoom_changed() -> void:
	_update_camera_limits()

func _update_camera_anchor() -> void:
	if GameState.local_team == GameState.Team.NONE:
		return
	camera.position = territory_manager.get_base_anchor_world(GameState.local_team)
	_camera_anchor_initialized = true
	_anchored_team = GameState.local_team

## The camera controller clamps its own center to the map plus a margin, so
## disable Camera2D's built-in edge limits and hand it the world rect.
func _update_camera_limits() -> void:
	camera.limit_left = -1000000
	camera.limit_right = 1000000
	camera.limit_top = -1000000
	camera.limit_bottom = 1000000
	if camera.has_method("set_world_rect"):
		camera.set_world_rect(territory_manager.get_world_pixel_rect())

func _process_spawn_queue() -> void:
	if not _is_multiplayer_server():
		return
	# Purchases only enqueue during active play and FINISHED clears the queue.
	# The gate keeps a stale request from spawning outside a live match.
	if not GameState.is_match_active():
		return
	var request := GameState.dequeue_spawn()
	if request.is_empty():
		return
	DebugConsole.log_msg("Processing spawn: %s" % str(request))
	if request.get("team", GameState.Team.NONE) == GameState.Team.NONE:
		_refund_spawn_request(request)
		DebugConsole.log_msg("DISCARD: team is NONE")
		return
	var team: int = request["team"]
	var pos := _choose_arrival_position(team, request.get("item_id", ""))
	if not territory_manager.is_world_pos_in_team_territory(pos, team):
		_refund_spawn_request(request)
		DebugConsole.log_msg("DISCARD: pos %s not in territory for team %d" % [str(pos), team])
		return
	var scene: PackedScene = _troop_scenes.get(request.get("item_id", ""))
	if scene == null:
		_refund_spawn_request(request)
		DebugConsole.log_msg("DISCARD: no scene for item_id '%s'" % request.get("item_id", ""))
		return
	var spawn_payload: Dictionary = get_troop_spawn_payload(request["item_id"])
	if spawn_payload.is_empty():
		_refund_spawn_request(request)
		DebugConsole.log_msg("DISCARD: no spawn payload for item_id '%s'" % request.get("item_id", ""))
		return
	if request["item_id"] == "troop_miner":
		spawn_payload["miner_top_color"] = _generate_miner_top_color()
	DebugConsole.log_msg("Spawning %s at %s team %d" % [request["item_id"], str(pos), team])
	spawn_unit(pos, team, request["item_id"], _next_available_unit_id(), spawn_payload, true)

## Troops from the shop are summoned behind their own Hall.
func _choose_arrival_position(team: int, item_id: String) -> Vector2:
	var taken: Array[Vector2] = []
	for troop in units_root.get_children():
		if troop is Node2D and not troop.is_queued_for_deletion():
			taken.append(troop.position)
	var size := _get_troop_size_tiles(item_id)
	var spot := territory_manager.get_arrival_position(team, size.x, size.y, taken)
	# If there is nowhere left to stand, it drops in wherever its column has ground.
	return spot if spot.is_finite() else territory_manager.get_next_spawn_position_for_team(team)

## Tiles a kind of troop takes up, from its scene's Body polygon.
func _get_troop_size_tiles(item_id: String) -> Vector2i:
	if not _troop_sizes.has(item_id):
		var scene: PackedScene = _troop_scenes.get(item_id)
		if scene == null:
			return Vector2i.ONE
		var troop := scene.instantiate()
		var bounds := Rect2()
		for point in (troop.get_node("Body") as Polygon2D).polygon:
			bounds = bounds.expand(point)
		troop.free()
		_troop_sizes[item_id] = Vector2i((bounds.size / territory_manager.tile_size).ceil()).max(Vector2i.ONE)
	return _troop_sizes[item_id]

func _refund_spawn_request(request: Dictionary) -> void:
	var peer_id := int(request.get("peer_id", 0))
	var price := maxi(0, int(request.get("price", 0)))
	if price > 0 and GameState.get_team_for_peer(peer_id) != GameState.Team.NONE:
		GameState.set_money_for_peer(peer_id, GameState.get_money_for_peer(peer_id) + price)

## `summoned` troops appear in a puff of smoke and stay exactly where they are put.
func spawn_unit(
	pos: Vector2, team: int, item_id: String, unit_id: int, spawn_payload: Dictionary, summoned: bool = false
) -> void:
	var scene: PackedScene = _troop_scenes.get(item_id)
	if scene == null:
		return
	var unit := scene.instantiate() as Node2D
	_initialize_spawned_unit(unit, pos, team, item_id, unit_id, spawn_payload)
	if summoned:
		unit.arrive(_get_troop_size_tiles(item_id))
	units_root.add_child(unit)
	if unit.has_method("_snap_to_ground"):
		unit._snap_to_ground()
	if item_id == "troop_miner":
		_register_spawned_miner(unit_id, unit, spawn_payload)

func get_troop_spawn_payload(item_id: String) -> Dictionary:
	var item = _troop_items.get(item_id)
	if item == null:
		return {}
	return item.get_spawn_payload()

func get_unit_by_id(unit_id: int) -> Node2D:
	return units_root.get_node_or_null("Troop_%d" % unit_id) as Node2D

func _invalidate_combat_cache(_node: Node = null) -> void:
	_combat_cache_frame = -1
	_team_vision_frame = -1

## Cache membership, never positions or health. Every query still uses live
## range/alive checks, so moving and dying targets retain their exact behavior.
func get_enemy_candidates_for_team(team: int) -> Array[Node]:
	var frame := Engine.get_physics_frames()
	if _combat_cache_frame != frame:
		_combat_cache_frame = frame
		_combat_nodes = get_tree().get_nodes_in_group("troops")
		_combat_candidates_by_team.clear()
		_combat_buckets_by_team.clear()
		_combat_order_by_team.clear()
		_combat_node_bucket_by_team.clear()
	if not _combat_candidates_by_team.has(team):
		var enemies: Array[Node] = []
		for node in _combat_nodes:
			if is_instance_valid(node) and node.has_method("get_team") and int(node.get_team()) != team:
				enemies.append(node)
		_combat_candidates_by_team[team] = enemies
	return _combat_candidates_by_team[team]

func _get_combat_buckets(team: int) -> Dictionary:
	var enemies := get_enemy_candidates_for_team(team)
	if not _combat_buckets_by_team.has(team):
		# Buckets hold enemy indices in ascending order, so a scan can stop at
		# the first match and still honor the stable group-order tie-break.
		var buckets: Dictionary = {}
		var node_buckets: Dictionary = {}
		var order: Dictionary = {}
		for index in range(enemies.size()):
			var node := enemies[index] as Node2D
			if node == null:
				continue
			var bucket := floori(node.position.x / COMBAT_BUCKET_WIDTH)
			order[node] = index
			node_buckets[node] = bucket
			if not buckets.has(bucket):
				buckets[bucket] = PackedInt32Array()
			buckets[bucket].append(index)
		_combat_buckets_by_team[team] = buckets
		_combat_order_by_team[team] = order
		_combat_node_bucket_by_team[team] = node_buckets
	return _combat_buckets_by_team[team]

## First live enemy of `team`, in stable group order, within `attack_range` of
## `world_pos`. Wide troops can be reached from a little further away. When
## pursuit_radius >= 0 the enemy must also lie within that radius of pursuit_anchor. Uses the spatial index; checks are all live.
func find_enemy_in_range(
	team: int,
	world_pos: Vector2,
	attack_range: float,
	pursuit_anchor: Vector2 = Vector2.ZERO,
	pursuit_radius: float = -1.0
) -> Node2D:
	var buckets := _get_combat_buckets(team)
	var enemies: Array[Node] = _combat_candidates_by_team[team]
	var reach := attack_range + COMBAT_BUCKET_MARGIN
	var best_index := -1
	for bucket in range(floori((world_pos.x - reach) / COMBAT_BUCKET_WIDTH), floori((world_pos.x + reach) / COMBAT_BUCKET_WIDTH) + 1):
		var indices: PackedInt32Array = buckets.get(bucket, PackedInt32Array())
		for index in indices:
			if best_index != -1 and index >= best_index:
				break
			var node := enemies[index] as Node2D
			if not is_instance_valid(node):
				continue
			if world_pos.distance_to(node.position) > attack_range + node.body_reach:
				continue
			if pursuit_radius >= 0.0 and pursuit_anchor.distance_to(node.position) > pursuit_radius:
				continue
			if not node.has_method("is_alive") or not node.is_alive():
				continue
			best_index = index
			break
	return enemies[best_index] as Node2D if best_index != -1 else null

## Every live enemy of `team` within `attack_range`, nearest first. Ties keep the
## stable group order.
func get_enemies_in_range(team: int, world_pos: Vector2, attack_range: float) -> Array[Node2D]:
	var buckets := _get_combat_buckets(team)
	var enemies: Array[Node] = _combat_candidates_by_team[team]
	var reach := attack_range + COMBAT_BUCKET_MARGIN
	# Vector2i sorts by x then y: squared distance, then group order.
	var keys: Array[Vector2i] = []
	for bucket in range(
		floori((world_pos.x - reach) / COMBAT_BUCKET_WIDTH),
		floori((world_pos.x + reach) / COMBAT_BUCKET_WIDTH) + 1
	):
		for index in buckets.get(bucket, PackedInt32Array()):
			var node := enemies[index] as Node2D
			if not is_instance_valid(node) or not node.is_alive():
				continue
			var distance_squared := world_pos.distance_squared_to(node.position)
			var node_reach: float = attack_range + node.body_reach
			if distance_squared <= node_reach * node_reach:
				keys.append(Vector2i(int(distance_squared), index))
	keys.sort()
	var result: Array[Node2D] = []
	for key in keys:
		result.append(enemies[key.y] as Node2D)
	return result

## The live enemy of `team` whose body the segment enters first.
func find_enemy_on_segment(team: int, from: Vector2, to: Vector2) -> Node2D:
	var buckets := _get_combat_buckets(team)
	var enemies: Array[Node] = _combat_candidates_by_team[team]
	var low := from.min(to)
	var high := from.max(to)
	var best: Node2D = null
	var best_entry := INF
	for bucket in range(
		floori((low.x - COMBAT_BUCKET_MARGIN) / COMBAT_BUCKET_WIDTH),
		floori((high.x + COMBAT_BUCKET_MARGIN) / COMBAT_BUCKET_WIDTH) + 1
	):
		for index in buckets.get(bucket, PackedInt32Array()):
			var node := enemies[index] as Node2D
			if not is_instance_valid(node):
				continue
			# Cheap rejection first: most enemies in a bucket are nowhere near.
			var feet := node.position
			if feet.y < low.y or feet.x + COMBAT_BUCKET_MARGIN < low.x or feet.x - COMBAT_BUCKET_MARGIN > high.x:
				continue
			if not node.is_alive():
				continue
			var entry := Ballistics.segment_rect_entry(from, to, node.get_hit_rect())
			if entry < best_entry:
				best_entry = entry
				best = node
	return best

## Called by troops whenever their position crosses into another bucket, so
## the index stays exact even when troops move or teleport mid-frame.
func on_troop_combat_bucket_changed(node: Node2D, bucket: int) -> void:
	for team in _combat_node_bucket_by_team.keys():
		var node_buckets: Dictionary = _combat_node_bucket_by_team[team]
		if not node_buckets.has(node):
			continue
		var old_bucket: int = node_buckets[node]
		if old_bucket == bucket:
			continue
		var index: int = _combat_order_by_team[team][node]
		var buckets: Dictionary = _combat_buckets_by_team[team]
		var old_indices: PackedInt32Array = buckets[old_bucket]
		old_indices.remove_at(old_indices.bsearch(index))
		buckets[old_bucket] = old_indices
		var new_indices: PackedInt32Array = buckets.get(bucket, PackedInt32Array())
		new_indices.insert(new_indices.bsearch(index), index)
		buckets[bucket] = new_indices
		node_buckets[node] = bucket

func get_local_miners() -> Array:
	var miners: Array = []
	for child in _get_fog_vision_source_nodes():
		if child == null or not is_instance_valid(child):
			continue
		if not child.has_method("get_unit_id") or not child.has_method("get_team"):
			continue
		if str(child.item_id) != "troop_miner":
			continue
		if child.get_team() != GameState.local_team:
			continue
		if child.has_method("is_alive") and not child.is_alive():
			continue
		var unit_id := int(child.get_unit_id())
		var miner_color: Color = _miner_colors.get(unit_id, Color(0.9, 0.78, 0.24, 1.0))
		if child.has_method("get_miner_top_color"):
			miner_color = child.get_miner_top_color()
			_miner_colors[unit_id] = miner_color
		var status_text := "Idle"
		if child.has_method("get_passive_status_text"):
			status_text = child.get_passive_status_text()
		miners.append({
			"unit_id": unit_id,
			"color": miner_color,
			"status": status_text,
			"node": child,
		})
	miners.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a["unit_id"]) < int(b["unit_id"])
	)
	return miners

func get_local_troops() -> Array:
	var troops: Array = []
	for child in _get_fog_vision_source_nodes():
		if child == null or not is_instance_valid(child):
			continue
		if not child.has_method("get_unit_id") or not child.has_method("get_team"):
			continue
		if child.get_team() != GameState.local_team:
			continue
		if child.has_method("is_alive") and not child.is_alive():
			continue
		troops.append({
			"unit_id": int(child.get_unit_id()),
			"item_id": String(child.get("item_id")),
			"current_health": int(child.get("current_health")),
			"max_health": int(child.get("max_health")),
			"current_status": int(child.get("current_status")),
			"portrait_color": _get_troop_portrait_color(child),
			"role_actions": child.get_role_actions() if child.has_method("get_role_actions") else [],
			"node": child,
		})
	troops.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a["unit_id"]) < int(b["unit_id"])
	)
	return troops

func get_troop_selection_cohort_ids() -> Array[int]:
	return _selection_cohort_ids.duplicate()

func get_active_troop_selection_ids() -> Array[int]:
	var result: Array[int] = []
	for unit_id in _selection_cohort_ids:
		if _active_selection_ids.has(unit_id):
			result.append(unit_id)
	return result

func select_troops_by_ids(unit_ids: Array, additive: bool = false) -> void:
	var local_lookup: Dictionary = {}
	for entry in get_local_troops():
		local_lookup[int(entry.get("unit_id", -1))] = true
	if not additive:
		_selection_cohort_ids.clear()
	for raw_unit_id in unit_ids:
		var unit_id := int(raw_unit_id)
		if not local_lookup.has(unit_id):
			continue
		if additive and _selection_cohort_ids.has(unit_id):
			_selection_cohort_ids.erase(unit_id)
		else:
			_selection_cohort_ids.append(unit_id)
	_selection_cohort_ids.sort()
	_active_selection_ids.clear()
	for unit_id in _selection_cohort_ids:
		_active_selection_ids[unit_id] = true
	_selected_tactical_order = TacticalOrder.MOVE
	_refresh_troop_selection_state()

func clear_troop_selection() -> void:
	_selection_cohort_ids.clear()
	_active_selection_ids.clear()
	_selected_tactical_order = TacticalOrder.MOVE
	_refresh_troop_selection_state()

func restore_full_troop_selection() -> void:
	_active_selection_ids.clear()
	for unit_id in _selection_cohort_ids:
		_active_selection_ids[unit_id] = true
	_refresh_troop_selection_state()

func set_troop_selection_active(unit_ids: Array, active: bool) -> void:
	for raw_unit_id in unit_ids:
		var unit_id := int(raw_unit_id)
		if not _selection_cohort_ids.has(unit_id):
			continue
		if active:
			_active_selection_ids[unit_id] = true
		else:
			_active_selection_ids.erase(unit_id)
	_refresh_troop_selection_state()

func set_troop_type_active(item_id: String, active: bool) -> void:
	var unit_ids: Array[int] = []
	for unit_id in _selection_cohort_ids:
		var troop := get_unit_by_id(unit_id)
		if troop != null and String(troop.get("item_id")) == item_id:
			unit_ids.append(unit_id)
	set_troop_selection_active(unit_ids, active)

func filter_troop_selection_to_type(item_id: String, additive: bool = false) -> void:
	var matching_ids: Array[int] = []
	for unit_id in _selection_cohort_ids:
		var troop := get_unit_by_id(unit_id)
		if troop != null and String(troop.get("item_id")) == item_id:
			matching_ids.append(unit_id)
	if not additive:
		_active_selection_ids.clear()
		for unit_id in matching_ids:
			_active_selection_ids[unit_id] = true
	else:
		var remove_type := not matching_ids.is_empty()
		for unit_id in matching_ids:
			if not _active_selection_ids.has(unit_id):
				remove_type = false
				break
		for unit_id in matching_ids:
			if remove_type:
				_active_selection_ids.erase(unit_id)
			else:
				_active_selection_ids[unit_id] = true
	_refresh_troop_selection_state()

func _refresh_troop_selection_state() -> void:
	var cohort_lookup: Dictionary = {}
	for unit_id in _selection_cohort_ids:
		cohort_lookup[unit_id] = true
	for entry in get_local_troops():
		var unit_id := int(entry.get("unit_id", -1))
		var troop: Variant = entry.get("node")
		if troop != null and troop.has_method("set_selection_visual"):
			troop.set_selection_visual(cohort_lookup.has(unit_id), _active_selection_ids.has(unit_id))
	if troop_command_ui != null:
		troop_command_ui.update_selection(
			_get_selection_cohort_entries(),
			_active_selection_ids,
			_selected_tactical_order
		)

func _get_selection_cohort_entries() -> Array[Dictionary]:
	var local_entries: Dictionary = {}
	for entry in get_local_troops():
		local_entries[int(entry.get("unit_id", -1))] = entry
	var result: Array[Dictionary] = []
	for unit_id in _selection_cohort_ids:
		if local_entries.has(unit_id):
			result.append(local_entries[unit_id])
	return result

func _prune_troop_selection() -> void:
	if _selection_cohort_ids.is_empty():
		return
	var local_lookup: Dictionary = {}
	for entry in get_local_troops():
		local_lookup[int(entry.get("unit_id", -1))] = true
	var changed := false
	for unit_id in _selection_cohort_ids.duplicate():
		if local_lookup.has(unit_id):
			continue
		_selection_cohort_ids.erase(unit_id)
		_active_selection_ids.erase(unit_id)
		changed = true
	if changed:
		_refresh_troop_selection_state()

func _refresh_troop_command_ui(delta: float) -> void:
	if troop_command_ui == null or _selection_cohort_ids.is_empty():
		_troop_command_ui_refresh_remaining = 0.0
		return
	_troop_command_ui_refresh_remaining -= delta
	if _troop_command_ui_refresh_remaining > 0.0:
		return
	_troop_command_ui_refresh_remaining = TROOP_COMMAND_UI_REFRESH_INTERVAL_SEC
	troop_command_ui.update_selection(
		_get_selection_cohort_entries(),
		_active_selection_ids,
		_selected_tactical_order
	)

func _get_troop_portrait_color(troop: Node) -> Color:
	var portrait := troop.get_node_or_null("TopBody") as Polygon2D
	if portrait == null:
		portrait = troop.get_node_or_null("Body") as Polygon2D
	return portrait.color if portrait != null else Color(0.65, 0.68, 0.72, 1.0)

func issue_troop_order_for_units(unit_ids: Array, order: int, target_world: Variant = null) -> bool:
	var target_tile := Vector2i(-1, -1)
	if target_world is Vector2 and territory_manager != null:
		target_tile = territory_manager.world_to_tile(target_world)
		# The server answers with the tile only; keep the exact click locally so
		# the Move marker lands on the point the player clicked.
		_last_move_click_world = target_world
	if not _has_active_multiplayer_peer() or _is_multiplayer_server():
		return _apply_troop_order_request(unit_ids, order, target_tile, GameState.local_team)
	_request_issue_troop_order.rpc_id(1, unit_ids, order, target_tile)
	return true

func get_selected_miner_unit_id() -> int:
	return _selected_miner_unit_id

func get_selected_miner_unit_ids() -> Array[int]:
	return _selected_miner_unit_ids.duplicate()

func get_current_invalid_mining_tiles() -> Dictionary:
	return _invalid_draft_mining_tiles.duplicate(true)

func get_all_committed_mining_tiles() -> Dictionary:
	var assignments: Dictionary = {}
	for miner in get_local_miners():
		var node: Variant = miner.get("node")
		if node == null or not node.has_method("get_miner_job"):
			continue
		var job: Dictionary = node.get_miner_job()
		if int(job.get("job_type", MinerJobType.IDLE)) != MinerJobType.DIG:
			continue
		var committed_tiles: Dictionary = {}
		for tile in _typed_tile_array(job.get("dig_tiles", [])):
			committed_tiles[tile] = true
		assignments[int(miner["unit_id"])] = committed_tiles
	return assignments

func get_all_committed_harvest_orders() -> Dictionary:
	var assignments: Dictionary = {}
	for miner in get_local_miners():
		var node: Variant = miner.get("node")
		if node == null or not node.has_method("get_miner_job"):
			continue
		var job: Dictionary = node.get_miner_job()
		if int(job.get("job_type", MinerJobType.IDLE)) != MinerJobType.HARVEST:
			continue
		assignments[int(miner["unit_id"])] = _typed_tile_array(job.get("assigned_ore_tiles", []))
	return assignments

func _register_spawned_miner(unit_id: int, unit: Node2D, spawn_payload: Dictionary) -> void:
	var top_color: Color = spawn_payload.get("miner_top_color", Color(0.9, 0.78, 0.24, 1.0))
	_miner_colors[unit_id] = top_color
	if unit.has_method("set_miner_top_color"):
		unit.set_miner_top_color(top_color)
	if unit.has_method("set_miner_job"):
		unit.set_miner_job(_make_idle_job(unit_id, top_color))

func _prune_dead_miner_state() -> void:
	var live_miner_ids: Dictionary = {}
	for miner in get_local_miners():
		var unit_id := int(miner["unit_id"])
		live_miner_ids[unit_id] = true
		if not _miner_colors.has(unit_id):
			_miner_colors[unit_id] = miner.get("color", Color(0.9, 0.78, 0.24, 1.0))
	for unit_id in _selected_miner_unit_ids.duplicate():
		if not live_miner_ids.has(unit_id):
			_selected_miner_unit_ids.erase(unit_id)
	if not _selected_miner_unit_ids.is_empty():
		_selected_miner_unit_id = _selected_miner_unit_ids[0]
	elif _selected_miner_unit_id != -1 and not live_miner_ids.has(_selected_miner_unit_id):
		cancel_mining_selection()
	_refresh_mining_selection_visuals()

func _generate_miner_top_color() -> Color:
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var used_palette_indices: Dictionary = {}
	for child in units_root.get_children():
		if child == null or not is_instance_valid(child):
			continue
		if str(child.get("item_id")) != "troop_miner":
			continue
		var miner_color: Color = Color.WHITE
		if child.has_method("get_miner_top_color"):
			miner_color = child.get_miner_top_color()
		for i in range(MINER_COLOR_PALETTE.size()):
			if MINER_COLOR_PALETTE[i].is_equal_approx(miner_color):
				used_palette_indices[i] = true
				break
	var available_indices: Array[int] = []
	for i in range(MINER_COLOR_PALETTE.size()):
		if not used_palette_indices.has(i):
			available_indices.append(i)
	if available_indices.is_empty():
		return MINER_COLOR_PALETTE[0]
	return MINER_COLOR_PALETTE[available_indices[rng.randi_range(0, available_indices.size() - 1)]]

func _get_selected_miner_color() -> Color:
	return _miner_colors.get(_selected_miner_unit_id, Color(1, 1, 1, TerritoryManager.MINING_DRAFT_ALPHA))

func _get_miner_job(unit_id: int) -> Dictionary:
	var miner := get_unit_by_id(unit_id)
	if miner == null or not is_instance_valid(miner) or not miner.has_method("get_miner_job"):
		return {}
	return miner.get_miner_job()

func _make_idle_job(unit_id: int, miner_color: Color = Color.WHITE) -> Dictionary:
	return {
		"unit_id": unit_id,
		"job_type": MinerJobType.IDLE,
		"dig_auto_harvest_first_ore": false,
		"dig_tiles": [],
		"dig_tiles_lookup": {},
		"assigned_ore_tiles": [],
		"assigned_ore_lookup": {},
		"active_ore_index": 0,
		"miner_color": miner_color,
	}

func _build_dig_job(unit_id: int, tile_order: Array[Vector2i], auto_harvest: bool) -> Dictionary:
	var tile_lookup: Dictionary = {}
	for tile in tile_order:
		tile_lookup[tile] = true
	return {
		"unit_id": unit_id,
		"job_type": MinerJobType.DIG if not tile_order.is_empty() else MinerJobType.IDLE,
		"dig_auto_harvest_first_ore": auto_harvest,
		"dig_tiles": tile_order.duplicate(),
		"dig_tiles_lookup": tile_lookup,
		"assigned_ore_tiles": [],
		"assigned_ore_lookup": {},
		"active_ore_index": 0,
		"miner_color": _miner_colors.get(unit_id, Color.WHITE),
	}

func _build_harvest_job(unit_id: int, ore_order: Array[Vector2i]) -> Dictionary:
	var ore_lookup: Dictionary = {}
	for tile in ore_order:
		ore_lookup[tile] = true
	return {
		"unit_id": unit_id,
		"job_type": MinerJobType.HARVEST if not ore_order.is_empty() else MinerJobType.IDLE,
		"dig_auto_harvest_first_ore": false,
		"dig_tiles": [],
		"dig_tiles_lookup": {},
		"assigned_ore_tiles": ore_order.duplicate(),
		"assigned_ore_lookup": ore_lookup,
		"active_ore_index": 0,
		"miner_color": _miner_colors.get(unit_id, Color.WHITE),
	}

func _apply_miner_job(unit_id: int, job_payload: Dictionary) -> void:
	var miner := get_unit_by_id(unit_id)
	if miner == null or not is_instance_valid(miner) or not miner.has_method("set_miner_job"):
		return
	if int(job_payload.get("job_type", MinerJobType.IDLE)) != MinerJobType.IDLE \
		and miner.has_method("issue_tactical_order"):
		miner.issue_tactical_order(TacticalOrder.DEFEND)
	miner.set_miner_job(job_payload)

func _on_territory_tile_destroyed(tile_pos: Vector2i) -> void:
	if not _is_multiplayer_server():
		return
	_sync_destroyed_tile.rpc(tile_pos.x, tile_pos.y)

func _on_territory_ladder_placed(tile_pos: Vector2i) -> void:
	if not _is_multiplayer_server():
		return
	_sync_placed_ladder.rpc(tile_pos)

func _on_territory_ladders_fell(tiles: Array[Vector2i]) -> void:
	if _is_multiplayer_server():
		_sync_fallen_ladders.rpc(tiles)

func _process_loose_ladders(delta: float) -> void:
	if GameState.is_match_active() and (multiplayer.multiplayer_peer == null or _is_multiplayer_server()):
		territory_manager.update_loose_ladders(delta, units_root.get_children())

func _on_ore_revealed_for_team(team: int, tiles: Array) -> void:
	if not _is_multiplayer_server():
		return
	_sync_revealed_ore.rpc(team, tiles)

func _on_ore_depleted(tile_pos: Vector2i) -> void:
	if not _is_multiplayer_server():
		return
	_sync_depleted_ore.rpc(tile_pos.x, tile_pos.y)

func _on_fog_revealed_for_team(team: int, tiles: Array, circles: Array = []) -> void:
	_prune_explored_air_from_draft_mining(team)
	if not _is_multiplayer_server():
		return
	var peer_id := GameState.get_peer_id_for_team(team)
	if peer_id <= 0:
		return
	if peer_id == _get_local_peer_id_or_default(1):
		return
	_sync_revealed_fog.rpc_id(peer_id, team, tiles, circles)

func _sync_world_state_to_peer(peer_id: int) -> void:
	if not _is_multiplayer_server() or territory_manager == null or peer_id <= 0:
		return
	for hall in halls:
		hall.send_state_to(peer_id)
	# Hall health first, then the phase, so a restored result never shows
	# alongside stale full-health Halls.
	GameState.send_match_state_to(peer_id)
	arrows.send_state_to(peer_id)
	var destroyed_tiles := territory_manager.get_destroyed_terrain_tiles()
	var depleted_ore_tiles := territory_manager.get_depleted_ore_tiles()
	var revealed_snapshot := territory_manager.get_revealed_ore_snapshot()
	var revealed_fog_snapshot := territory_manager.get_revealed_fog_snapshot_for_team(
		GameState.get_team_for_peer(peer_id)
	)
	DebugConsole.log_msg("MiningRPC: replay_world_state peer=%d destroyed=%d depleted_ore=%d" % [
		peer_id,
		destroyed_tiles.size(),
		depleted_ore_tiles.size(),
	])
	_sync_world_state_snapshot.rpc_id(
		peer_id,
		destroyed_tiles,
		depleted_ore_tiles,
		revealed_snapshot,
		revealed_fog_snapshot,
		territory_manager.get_ladder_tiles()
	)

@rpc("authority", "reliable")
func _sync_placed_ladder(tile_pos: Vector2i) -> void:
	if territory_manager != null:
		territory_manager.apply_ladder(tile_pos)

@rpc("authority", "reliable")
func _sync_fallen_ladders(tiles: Array) -> void:
	if territory_manager != null:
		territory_manager.remove_ladders(_typed_tile_array(tiles))

@rpc("authority", "reliable", "call_local")
func _sync_destroyed_tile(tile_x: int, tile_y: int) -> void:
	if territory_manager == null:
		return
	territory_manager.destroy_tile(Vector2i(tile_x, tile_y))

@rpc("authority", "reliable", "call_local")
func _sync_revealed_ore(team: int, tiles: Array) -> void:
	if territory_manager == null:
		return
	territory_manager.reveal_ore_tiles_for_team(team, _typed_tile_array(tiles))

@rpc("authority", "reliable", "call_local")
func _sync_revealed_fog(team: int, tiles: Array, circles: Array = []) -> void:
	if territory_manager == null:
		return
	territory_manager.apply_revealed_fog_delta_for_team(team, _typed_tile_array(tiles), circles)
	_prune_explored_air_from_draft_mining(team)

@rpc("authority", "reliable", "call_local")
func _sync_depleted_ore(tile_x: int, tile_y: int) -> void:
	if territory_manager == null:
		return
	territory_manager.deplete_ore_tile(Vector2i(tile_x, tile_y))

@rpc("authority", "reliable")
func _sync_world_state_snapshot(
	destroyed_tiles: Array,
	depleted_ore_tiles: Array,
	revealed_snapshot: Dictionary,
	revealed_fog_snapshot: Dictionary = {},
	ladder_tiles: Array = []
) -> void:
	if territory_manager == null:
		return
	territory_manager.apply_world_state_snapshot(
		destroyed_tiles,
		depleted_ore_tiles,
		revealed_snapshot,
		revealed_fog_snapshot,
		ladder_tiles
	)

@rpc("any_peer", "reliable")
func _request_assign_miner_job(unit_id: int, job_payload: Dictionary) -> void:
	if not _is_multiplayer_server():
		return
	var requester_id := multiplayer.get_remote_sender_id()
	if requester_id == 0:
		requester_id = 1
	var requester_team := GameState.get_team_for_peer(requester_id)
	if not GameState.is_match_active():
		DebugConsole.log_msg("MiningRPC: reject miner=%d reason=match_not_active" % unit_id)
		return
	var miner := get_unit_by_id(unit_id)
	if miner == null or not is_instance_valid(miner):
		return
	if str(miner.get("item_id")) != "troop_miner":
		return
	if int(miner.get("team")) != requester_team:
		return
	if not _validate_requested_miner_job(job_payload, requester_team):
		DebugConsole.log_msg("MiningRPC: reject miner=%d payload=%s" % [unit_id, str(job_payload)])
		return
	DebugConsole.log_msg("MiningRPC: accept miner=%d payload=%s" % [unit_id, str(job_payload)])
	_apply_miner_job(unit_id, job_payload)

@rpc("any_peer", "reliable")
func _request_assign_miner_group_job(
	unit_ids: Array,
	job_type: int,
	tile_order: Array,
	auto_harvest: bool
) -> void:
	if not _is_multiplayer_server():
		return
	var requester_id := multiplayer.get_remote_sender_id()
	if requester_id == 0:
		requester_id = 1
	_apply_miner_group_job_request(
		unit_ids,
		job_type,
		_typed_tile_array(tile_order),
		auto_harvest,
		GameState.get_team_for_peer(requester_id)
	)

func _apply_miner_group_job_request(
	unit_ids: Array,
	job_type: int,
	tile_order: Array[Vector2i],
	auto_harvest: bool,
	requester_team: int
) -> Dictionary:
	if requester_team == GameState.Team.NONE:
		return {}
	if not GameState.is_match_active():
		DebugConsole.log_msg("MiningRPC: reject group job reason=match_not_active")
		return {}
	var action_id := "miner_dig" if job_type == MinerJobType.DIG else "miner_harvest"
	var typed_unit_ids: Array[int] = []
	for raw_unit_id in unit_ids:
		var unit_id := int(raw_unit_id)
		var miner := get_unit_by_id(unit_id)
		if miner == null or not is_instance_valid(miner):
			return {}
		if int(miner.get("team")) != requester_team:
			return {}
		if not _troop_supports_role_action(miner, action_id):
			return {}
		typed_unit_ids.append(unit_id)
	if typed_unit_ids.is_empty():
		return {}
	typed_unit_ids.sort()
	var validation_job := (
		_build_dig_job(typed_unit_ids[0], tile_order, auto_harvest)
		if job_type == MinerJobType.DIG
		else _build_harvest_job(typed_unit_ids[0], tile_order)
	)
	if not _validate_requested_miner_job(validation_job, requester_team):
		return {}
	var assignments := _partition_miner_work(typed_unit_ids, tile_order)
	for unit_id in typed_unit_ids:
		var assigned_tiles: Array[Vector2i] = assignments.get(unit_id, [])
		var job := (
			_build_dig_job(unit_id, assigned_tiles, auto_harvest)
			if job_type == MinerJobType.DIG
			else _build_harvest_job(unit_id, assigned_tiles)
		)
		_apply_miner_job(unit_id, job)
	return assignments

const UNREACHABLE_WORK_COST: int = 1000000

func _partition_miner_work(unit_ids: Array[int], tile_order: Array[Vector2i]) -> Dictionary:
	var ordered_unit_ids := unit_ids.duplicate()
	ordered_unit_ids.sort()
	var assignments: Dictionary = {}
	var travel_costs: Dictionary = {}
	for unit_id in ordered_unit_ids:
		var miner := get_unit_by_id(unit_id)
		var start := territory_manager.get_standable_tile_for_world_position(miner.position)
		travel_costs[unit_id] = territory_manager.get_miner_work_costs(start, tile_order)
		assignments[unit_id] = [] as Array[Vector2i]
	for tile in tile_order:
		var best_unit_id := -1
		var best_score := INF
		var best_workload := 0
		for unit_id in ordered_unit_ids:
			var assigned_tiles: Array[Vector2i] = assignments[unit_id]
			var workload := assigned_tiles.size()
			var score := float(int(travel_costs[unit_id].get(tile, UNREACHABLE_WORK_COST)) + workload)
			if best_unit_id == -1 \
				or score < best_score \
				or (is_equal_approx(score, best_score) and workload < best_workload) \
				or (is_equal_approx(score, best_score) and workload == best_workload and unit_id < best_unit_id):
				best_unit_id = unit_id
				best_score = score
				best_workload = workload
		(assignments[best_unit_id] as Array[Vector2i]).append(tile)
	return assignments

func _troop_supports_role_action(troop: Node, action_id: String) -> bool:
	if not troop.has_method("get_role_actions"):
		return false
	for action in troop.get_role_actions():
		if String(action.get("id", "")) == action_id:
			return true
	return false

@rpc("any_peer", "reliable")
func _request_issue_troop_order(unit_ids: Array, order: int, target_tile: Vector2i) -> void:
	if not _is_multiplayer_server():
		return
	var requester_id := multiplayer.get_remote_sender_id()
	if requester_id == 0:
		requester_id = 1
	var requester_team := GameState.get_team_for_peer(requester_id)
	_apply_troop_order_request(unit_ids, order, target_tile, requester_team, requester_id)

func _apply_troop_order_request(
	unit_ids: Array, order: int, clicked: Vector2i, requester_team: int, requester_id: int = 0
) -> bool:
	var target := territory_manager.get_move_target_tile(clicked) if order == TacticalOrder.MOVE else clicked
	var rejection := _troop_order_rejection(unit_ids, order, target, requester_team)
	if rejection.is_empty():
		for unit_id in unit_ids:
			get_unit_by_id(int(unit_id)).issue_tactical_order(order, target)
	DebugConsole.log_msg("TroopCommand: %s order=%d team=%d click=%s target=%s units=%s" % [
		"accepted" if rejection.is_empty() else rejection, order, requester_team, clicked, target, unit_ids,
	])
	if order == TacticalOrder.MOVE:
		if requester_id > 1:
			_show_move_result.rpc_id(requester_id, clicked, rejection)
		else:
			_show_move_result(clicked, rejection)
	return rejection.is_empty()

@rpc("authority", "reliable")
func _show_move_result(clicked: Vector2i, rejection: String) -> void:
	var point := territory_manager.tile_to_world_center(clicked)
	if _last_move_click_world is Vector2 and territory_manager.world_to_tile(_last_move_click_world) == clicked:
		point = _last_move_click_world
	move_feedback.play(point, rejection.is_empty())
	if _has_active_multiplayer_peer() and not _is_multiplayer_server():
		DebugConsole.log_msg("TroopCommand: Move click=%s %s" % [
			clicked, "accepted" if rejection.is_empty() else rejection,
		])

func _troop_order_rejection(unit_ids: Array, order: int, target: Vector2i, requester_team: int) -> String:
	if not GameState.is_match_active():
		return "match not active"
	if requester_team == GameState.Team.NONE or unit_ids.is_empty():
		return "no active troops"
	if order == TacticalOrder.MOVE:
		if not territory_manager.is_tile_in_bounds(target):
			return "blocked or outside map"
		if territory_manager.move_target_requires_exploration(target) \
			and not territory_manager.is_fog_revealed_to_team(target, requester_team):
			return "unexplored tunnel"
	for raw_id in unit_ids:
		var troop := get_unit_by_id(int(raw_id))
		if not is_instance_valid(troop) or not troop.has_method("issue_tactical_order") \
			or int(troop.get("team")) != requester_team:
			return "invalid troop selection"
		if order != TacticalOrder.MOVE:
			continue
		var start_tile := territory_manager.get_troop_standable_tile_for_world_position(
			troop.position,
			maxi(1, int(troop.get("_troop_occupancy_width_tiles"))),
			maxi(1, int(troop.get("_troop_occupancy_height_tiles")))
		)
		if start_tile == Vector2i(-1, -1):
			return "troop has no footing"
	return ""

func _validate_requested_miner_job(job_payload: Dictionary, requester_team: int) -> bool:
	var job_type := int(job_payload.get("job_type", MinerJobType.IDLE))
	match job_type:
		MinerJobType.DIG:
			for tile in _typed_tile_array(job_payload.get("dig_tiles", [])):
				if not territory_manager.is_dig_selectable_tile(tile, requester_team):
					return false
			return true
		MinerJobType.HARVEST:
			for tile in _typed_tile_array(job_payload.get("assigned_ore_tiles", [])):
				if not territory_manager.is_ore_tile(tile):
					return false
				if not territory_manager.is_ore_revealed_to_team(tile, requester_team):
					return false
			return true
		_:
			return true

func _typed_tile_array(raw_tiles: Variant) -> Array[Vector2i]:
	var typed_tiles: Array[Vector2i] = []
	if raw_tiles is Array:
		for raw_tile in raw_tiles:
			typed_tiles.append(raw_tile)
	return typed_tiles

func _has_any_committed_mining_assignments() -> bool:
	for miner in get_local_miners():
		var node: Variant = miner.get("node")
		if node == null or not node.has_method("get_miner_job"):
			continue
		var job: Dictionary = node.get_miner_job()
		if int(job.get("job_type", MinerJobType.IDLE)) != MinerJobType.IDLE:
			return true
	return false

func _process_troop_fog_reveal(delta: float) -> void:
	if not GameState.fog_of_war_enabled or not _is_multiplayer_server() or territory_manager == null:
		return
	_fog_reveal_scan_remaining -= delta
	if _fog_reveal_scan_remaining > 0.0:
		return
	_fog_reveal_scan_remaining = FOG_REVEAL_SCAN_INTERVAL_SEC
	for child in units_root.get_children():
		if child == null or not is_instance_valid(child):
			continue
		if not child is Node2D:
			continue
		if not child.has_method("get_team"):
			continue
		if child.has_method("is_alive") and not child.is_alive():
			continue
		var team := int(child.get_team())
		if team == GameState.Team.NONE:
			continue
		var source := _get_troop_vision_source(child)
		if source.is_empty():
			continue
		territory_manager.reveal_fog_from_source_for_team(team, source)

func _refresh_local_fog_vision(delta: float) -> void:
	if territory_manager == null or units_root == null:
		return
	if not GameState.fog_of_war_enabled:
		territory_manager.set_current_fog_vision_sources_for_team(GameState.local_team, [])
		return
	_fog_vision_refresh_remaining -= delta
	if _fog_vision_refresh_remaining > 0.0:
		return
	_fog_vision_refresh_remaining = FOG_VISION_REFRESH_INTERVAL_SEC
	var local_team := GameState.local_team
	territory_manager.set_current_fog_vision_sources_for_team(local_team, _collect_vision_sources(local_team))

func _collect_vision_sources(team: int) -> Array:
	var sources: Array = []
	if team == GameState.Team.NONE:
		return sources
	for child in _get_fog_vision_source_nodes():
		if child == null or not is_instance_valid(child):
			continue
		if not child.has_method("get_team") or int(child.get_team()) != team:
			continue
		if child.has_method("is_alive") and not child.is_alive():
			continue
		var source := _get_troop_vision_source(child)
		if not source.is_empty():
			sources.append(source)
	return sources

## Whether `team`'s player can currently see `troop` through the fog. Works for
## either team on the host, whichever side the host plays.
func is_troop_visible_to_team(troop: Node2D, team: int) -> bool:
	if not GameState.fog_of_war_enabled:
		return true
	var frame := Engine.get_physics_frames()
	if _team_vision_frame != frame:
		_team_vision_frame = frame
		_team_vision_sources.clear()
	if not _team_vision_sources.has(team):
		_team_vision_sources[team] = territory_manager.normalize_fog_sources(_collect_vision_sources(team))
	return _troop_fog_alpha(territory_manager.get_fog_visibility_from_sources(
		_troop_fog_sample_position(troop), _team_vision_sources[team]
	)) >= TROOP_SEEN_ALPHA

func _troop_fog_sample_position(troop: Node2D) -> Vector2:
	var raw_height: Variant = troop.get("unit_height")
	var height := maxf(0.0, float(raw_height)) if raw_height != null else 0.0
	return troop.position - Vector2(0.0, height * 0.5)

## Opacity for something of `team` drawn at `world_pos` on this peer's screen.
func get_fog_alpha_at(world_pos: Vector2, team: int) -> float:
	var local_team := GameState.local_team
	if not GameState.fog_of_war_enabled or local_team == GameState.Team.NONE or team == local_team:
		return 1.0
	return _troop_fog_alpha(territory_manager.get_current_fog_visibility_at_world_position(world_pos, local_team))

## Opacity an enemy troop fades toward at a given fog visibility.
func _troop_fog_alpha(visibility: float) -> float:
	return smoothstep(0.15, 0.6, visibility)

func _get_fog_vision_source_nodes() -> Array[Node]:
	var source_nodes: Array[Node] = []
	var seen: Dictionary = {}
	for raw_node in get_tree().get_nodes_in_group(VisionComponent.VISION_SOURCE_GROUP):
		var source_node := raw_node as Node
		if source_node != null and is_ancestor_of(source_node):
			source_nodes.append(source_node)
			seen[source_node] = true
	for child in units_root.get_children():
		if child is Node and not seen.has(child):
			source_nodes.append(child)
	return source_nodes

func _get_troop_vision_source(troop: Node) -> Dictionary:
	if troop == null:
		return {}
	var vision_component := troop.get_node_or_null("VisionComponent") as VisionComponent
	if vision_component != null:
		return vision_component.get_vision_source()
	if troop.has_method("get_vision_source"):
		var source: Variant = troop.get_vision_source()
		return source if source is Dictionary else {}
	return {}

func _refresh_troop_fog_visibility(delta: float) -> void:
	if territory_manager == null or units_root == null:
		return
	var local_team := GameState.local_team
	for child in units_root.get_children():
		if child == null or not is_instance_valid(child):
			continue
		if not child is Node2D:
			continue
		if not child.has_method("get_team"):
			continue
		var troop_team := int(child.get_team())
		var target_alpha := 1.0
		if GameState.fog_of_war_enabled and local_team != GameState.Team.NONE and troop_team != local_team:
			target_alpha = _troop_fog_alpha(territory_manager.get_current_fog_visibility_at_world_position(
				_troop_fog_sample_position(child as Node2D),
				local_team
			))
		if target_alpha > 0.0:
			child.visible = true
		var fade_step := delta / TROOP_VISIBILITY_FADE_DURATION_SEC
		var child_modulate: Color = child.modulate
		child_modulate.a = move_toward(child_modulate.a, target_alpha, fade_step)
		child.modulate = child_modulate
		if child_modulate.a <= 0.001 and target_alpha <= 0.0:
			child.visible = false

## Free spawns exist only for explicit test sessions. Ordinary matches must
## recruit through the shop, so the host rejects this request otherwise.
func are_test_spawns_allowed() -> bool:
	return test_spawns_enabled or TestHarness.is_active()

@rpc("any_peer", "reliable")
func request_spawn_test_unit() -> void:
	if not _is_multiplayer_server():
		return
	var requester_id := multiplayer.get_remote_sender_id()
	if requester_id == 0:
		requester_id = 1
	if not are_test_spawns_allowed():
		DebugConsole.log_msg("TestSpawn: rejected peer=%d reason=not_test_session" % requester_id)
		return
	if GameState.is_match_finished():
		DebugConsole.log_msg("TestSpawn: rejected peer=%d reason=match_finished" % requester_id)
		return
	var team := GameState.get_team_for_peer(requester_id)
	if team == GameState.Team.NONE:
		return
	var spawn_pos: Vector2 = territory_manager.get_next_spawn_position_for_team(team)
	if not territory_manager.is_world_pos_in_team_territory(spawn_pos, team):
		return
	var spawn_payload: Dictionary = get_troop_spawn_payload("troop_grunt")
	spawn_test_unit(spawn_pos, team, _next_available_unit_id(), spawn_payload)

func spawn_test_unit(spawn_pos: Vector2, team: int, unit_id: int, spawn_payload: Dictionary) -> void:
	var unit := _test_unit_scene.instantiate() as Node2D
	_initialize_spawned_unit(unit, spawn_pos, team, "troop_grunt", unit_id, spawn_payload)
	units_root.add_child(unit)
	DebugConsole.log_msg("spawn_test_unit: pos=%s team=%d unit_id=%d" % [str(unit.position), team, unit_id])
	test_unit_spawned.emit(unit_id)

func _configure_troop_spawner() -> void:
	troop_spawner.spawn_path = NodePath("../Units")
	troop_spawner.clear_spawnable_scenes()
	troop_spawner.add_spawnable_scene("res://scenes/test_unit.tscn")
	for item_id in _troop_scenes.keys():
		var scene := _troop_scenes[item_id] as PackedScene
		if scene == null:
			continue
		troop_spawner.add_spawnable_scene(scene.resource_path)

func _initialize_spawned_unit(
	unit: Node2D,
	pos: Vector2,
	team: int,
	item_id: String,
	unit_id: int,
	spawn_payload: Dictionary
) -> void:
	unit.name = "Troop_%d" % unit_id
	unit.position = pos
	if unit.has_method("prepare_for_network_spawn"):
		unit.prepare_for_network_spawn()
	if multiplayer.multiplayer_peer != null:
		unit.set_multiplayer_authority(1, true)
	if unit.has_method("set_team"):
		unit.set_team(team)
	if unit.has_method("set_item_id"):
		unit.set_item_id(item_id)
	if unit.has_method("set_unit_id"):
		unit.set_unit_id(unit_id)
	if unit.has_method("initialize_runtime_state"):
		unit.initialize_runtime_state(
			int(spawn_payload.get("health", 1)),
			int(spawn_payload.get("damage", 0)),
			int(spawn_payload.get("defense", 0)),
			int(spawn_payload.get("tile_damage", 0))
		)
	elif unit.has_method("initialize_from_spawn_payload"):
		unit.initialize_from_spawn_payload(spawn_payload)
	var vision_component := unit.get_node_or_null("VisionComponent") as VisionComponent
	if vision_component != null:
		vision_component.configure_from_spawn_payload(spawn_payload)

func _next_available_unit_id() -> int:
	var unit_id := _next_unit_id
	_next_unit_id += 1
	return unit_id


# --- Disconnect handling ---

func _on_peer_disconnected_graceful(_peer_id: int) -> void:
	DebugConsole.log_msg("peer_disconnected_graceful: peer_id=%d, intentional=%s" % [_peer_id, str(_peer_left_intentionally)])
	# Host side: client disconnected or left
	_disconnect_suspended = true
	_pause_menu.hide_menu()
	_local_paused = false
	get_tree().paused = true
	if _peer_left_intentionally:
		_peer_left_intentionally = false
		_disconnect_overlay.show_client_left()
	else:
		_disconnect_overlay.show_client_disconnected()

func _on_peer_reconnected(peer_id: int) -> void:
	if _is_multiplayer_server():
		_pending_restore_peer = peer_id
		if _manual_pauser_team == GameState.get_team_for_peer(peer_id):
			_manual_pauser_id = peer_id
	_refresh_result_controls()

func _request_world_ready() -> void:
	if _has_active_multiplayer_peer() and not _is_multiplayer_server():
		_request_world_ready_from_client.rpc_id(1)

@rpc("any_peer", "reliable")
func _request_world_ready_from_client() -> void:
	if not _is_multiplayer_server():
		return
	var sender := multiplayer.get_remote_sender_id()
	if GameState.get_team_for_peer(sender) == GameState.Team.NONE:
		return
	# Readiness retries during preparation need no second world snapshot.
	if GameState.match_phase == GameState.MatchPhase.PREPARING \
		and _match_ready_peers.has(sender) and sender != _pending_restore_peer:
		return
	_sync_world_state_to_peer(sender)
	_world_snapshot_delivered.rpc_id(sender)
	_mark_peer_match_ready(sender)

@rpc("authority", "reliable")
func _world_snapshot_delivered() -> void:
	_world_snapshot_acknowledged.rpc_id(1)

@rpc("any_peer", "reliable")
func _world_snapshot_acknowledged() -> void:
	_finish_world_restore(multiplayer.get_remote_sender_id())

func _finish_world_restore(peer_id: int) -> bool:
	if not _is_multiplayer_server() or peer_id == 0 or peer_id != _pending_restore_peer:
		return false
	_pending_restore_peer = 0
	_restore_session_pause.rpc(_manual_pauser_id != 0, _manual_pauser_id)
	return true

@rpc("authority", "reliable", "call_local")
func _restore_session_pause(paused: bool, pauser_id: int) -> void:
	_disconnect_suspended = false
	_disconnect_overlay.hide_overlay()
	_set_paused(paused, pauser_id)

func _on_server_disconnected_game() -> void:
	# Client side: host disconnected or left
	_disconnect_suspended = true
	_pause_menu.hide_menu()
	_local_paused = false
	get_tree().paused = true
	if _peer_left_intentionally:
		_peer_left_intentionally = false
		_disconnect_overlay.show_host_left()
	else:
		_disconnect_overlay.show_host_disconnected()
		NetworkManager.start_auto_reconnect()
	_refresh_result_controls()

func _on_reconnect_succeeded_game() -> void:
	# Transport recovery precedes scene/world readiness. Stay suspended until ACK.
	_request_world_ready()
	_refresh_result_controls()

func _on_local_disconnected_game() -> void:
	DebugConsole.log_msg("local_disconnected: pausing and showing self-disconnect overlay")
	_disconnect_suspended = true
	# Local side pressed F9 — show "you disconnected" and pause
	_pause_menu.hide_menu()
	_local_paused = false
	get_tree().paused = true
	_disconnect_overlay.show_self_disconnected()

func _on_disconnect_return_to_menu() -> void:
	NetworkManager.stop_auto_reconnect()
	NetworkManager.shutdown()
	get_tree().paused = false
	get_tree().change_scene_to_file("res://scenes/boot_menu.tscn")


# --- Pause menu ---

func _request_pause() -> void:
	if _is_multiplayer_server():
		_apply_pause_request(1, true)
	else:
		_request_pause_from_client.rpc_id(1)

func _request_unpause() -> void:
	if _is_multiplayer_server():
		_apply_pause_request(1, false)
	else:
		_request_unpause_from_client.rpc_id(1)

@rpc("any_peer", "reliable")
func _request_pause_from_client() -> void:
	if not _is_multiplayer_server():
		return
	var requester := multiplayer.get_remote_sender_id()
	_apply_pause_request(requester, true)

@rpc("any_peer", "reliable")
func _request_unpause_from_client() -> void:
	if not _is_multiplayer_server():
		return
	_apply_pause_request(multiplayer.get_remote_sender_id(), false)

func _apply_pause_request(requester: int, paused: bool) -> bool:
	if not _is_multiplayer_server() or _disconnect_suspended:
		return false
	# A finished match has nothing to pause, and the pause overlay would cover
	# the result controls. Unpausing stays allowed so no one gets stuck.
	if paused and GameState.is_match_finished():
		return false
	if GameState.get_team_for_peer(requester) == GameState.Team.NONE:
		return false
	if paused and _manual_pauser_id != 0:
		return false
	if not paused and _manual_pauser_id != requester:
		return false
	_manual_pauser_id = requester if paused else 0
	_manual_pauser_team = GameState.get_team_for_peer(requester) if paused else GameState.Team.NONE
	_set_paused.rpc(paused, _manual_pauser_id)
	return true

@rpc("authority", "reliable", "call_local")
func _set_paused(paused: bool, pauser_id: int = 0) -> void:
	_manual_pauser_id = pauser_id if paused else 0
	if not paused:
		_disconnect_suspended = false
		_disconnect_overlay.hide_overlay()
	get_tree().paused = paused
	if paused:
		var my_id := _get_local_peer_id_or_default()
		if pauser_id == my_id:
			_local_paused = true
			_pause_menu.show_pause_menu()
		else:
			_local_paused = false
			_pause_menu.show_remote_paused()
	else:
		_local_paused = false
		_pause_menu.hide_menu()

func _on_pause_back() -> void:
	_request_unpause()

func _on_pause_main_menu() -> void:
	# Tell the other player we're leaving intentionally, then disconnect
	if multiplayer.multiplayer_peer != null:
		_notify_leaving.rpc()
	# Small delay so the RPC has time to send before we kill the peer
	await get_tree().create_timer(0.1).timeout
	NetworkManager.forget_session()
	NetworkManager.shutdown()
	get_tree().paused = false
	get_tree().change_scene_to_file("res://scenes/boot_menu.tscn")

## Sent by a player right before they intentionally leave via Main Menu.
## The receiving side uses this to show "left" instead of "disconnected".
@rpc("any_peer", "reliable", "call_local")
func _notify_leaving() -> void:
	var sender_id := multiplayer.get_remote_sender_id()
	if sender_id == 0:
		return  # Ignore local call
	_peer_left_intentionally = true
	if _is_multiplayer_server():
		NetworkManager._peer_tokens.erase(sender_id)

func spawn_local_test_unit_for_test() -> void:
	if not _is_multiplayer_server():
		return
	request_spawn_test_unit()

func get_test_snapshot() -> Dictionary:
	var unit_ids: Array[int] = []
	for child in units_root.get_children():
		if child != null and child.has_method("get_unit_id"):
			unit_ids.append(int(child.get_unit_id()))
	unit_ids.sort()
	var unit_states: Array[Dictionary] = []
	for unit_id in unit_ids:
		var unit := get_unit_by_id(unit_id)
		var state := {"id": unit_id, "health": int(unit.current_health), "order": int(unit.current_order), "target": str(unit.command_target_tile), "status": int(unit.current_status), "position": [snappedf(unit.position.x, 0.01), snappedf(unit.position.y, 0.01)]}
		if unit.has_method("get_miner_job"):
			state["job"] = unit.miner_job_serialized
			var runtime: Dictionary = unit.get_runtime_snapshot()
			state["cargo_full"] = bool(runtime.get("cargo_full", false))
			state["ore_hits"] = int(runtime.get("ore_hits_since_last_deposit", 0))
		unit_states.append(state)
	return {
		"scene": GameState.current_scene,
		"peer_id": _get_local_peer_id_or_default(),
		"is_server": _is_multiplayer_server(),
		"local_team": GameState.local_team,
		"local_money": GameState.local_money,
		"map_width": GameState.map_width,
		"map_height": GameState.map_height,
		"map_seed": GameState.map_seed,
		"fog_of_war_enabled": GameState.fog_of_war_enabled,
		"paused": get_tree().paused,
		"disconnect_overlay_visible": _disconnect_overlay.is_overlay_visible(),
		"disconnect_overlay_message": _disconnect_overlay.get_message_text(),
		"visible_unit_ids": unit_ids,
		"unit_states": unit_states,
		"hall_health": [halls[0].current_health, halls[1].current_health],
		"match_phase": GameState.match_phase,
		"match_winner_team": GameState.match_winner_team,
		"match_outcome": get_local_match_outcome(),
		"rematch_votes": GameState.get_rematch_vote_teams(),
		"result_visible": _result_panel.is_result_visible(),
		"result_title": _result_panel.get_title_text() if _result_panel.is_result_visible() else "",
		"destroyed_terrain_tiles": territory_manager.get_destroyed_terrain_tiles() if territory_manager != null else [],
		"depleted_ore_tiles": territory_manager.get_depleted_ore_tiles() if territory_manager != null else [],
		"ladder_tiles": territory_manager.get_ladder_tiles() if territory_manager != null else [],
		"revealed_ore_snapshot": territory_manager.get_revealed_ore_snapshot() if territory_manager != null else {},
		"revealed_fog_snapshot": territory_manager.get_revealed_fog_snapshot() if territory_manager != null else {},
	}

func open_miner_picker(eligible_miners: Variant = null) -> void:
	_prune_dead_miner_state()
	_selected_miner_unit_id = -1
	_selected_miner_unit_ids.clear()
	_draft_mining_tiles.clear()
	_draft_mining_order.clear()
	_draft_harvest_order.clear()
	_draft_harvest_lookup.clear()
	_invalid_draft_mining_tiles.clear()
	_draft_auto_harvest_first_ore = false
	_mining_selection_state = MiningSelectionState.PICKING_MINER
	_selection_drag_active = false
	_stroke_toggled_tiles.clear()
	_stroke_select_mode = null
	territory_manager.clear_harvest_queue_overlay()
	if mining_menu.has_method("show_pickaxe_state"):
		mining_menu.show_pickaxe_state()
	if mining_menu.has_method("show_miner_picker"):
		var miners: Array = eligible_miners if eligible_miners is Array else get_local_miners()
		mining_menu.show_miner_picker(miners)
	_refresh_mining_selection_visuals()

func enter_mining_mode() -> void:
	open_miner_picker()

func _connect_picker_cancel_buttons() -> void:
	var confirm_button := mining_menu.get_origin_button() as Button if mining_menu.has_method("get_origin_button") else null
	var cancel_button := mining_menu.get_cancel_button() as Button if mining_menu.has_method("get_cancel_button") else null
	for node in $CanvasLayer/UI.find_children("", "Button", true, false):
		var button := node as Button
		if button == null:
			continue
		if mining_menu.is_ancestor_of(button):
			continue
		if troop_command_ui != null and troop_command_ui.is_ancestor_of(button):
			continue
		if button == confirm_button or button == cancel_button:
			continue
		if button.pressed.is_connected(_on_non_mining_button_pressed):
			continue
		button.pressed.connect(_on_non_mining_button_pressed)

func _on_non_mining_button_pressed() -> void:
	if _mining_selection_state != MiningSelectionState.INACTIVE:
		cancel_mining_selection()
	if troop_command_ui != null:
		troop_command_ui.close_roster()
		troop_command_ui.close_role_menu()

func select_miner_for_mining(unit_id: int) -> void:
	var committed_job := _get_miner_job(unit_id)
	_selected_miner_unit_id = unit_id
	_selected_miner_unit_ids = [unit_id]
	_draft_mining_tiles.clear()
	_draft_mining_order.clear()
	_draft_harvest_order.clear()
	_draft_harvest_lookup.clear()
	_invalid_draft_mining_tiles.clear()
	if int(committed_job.get("job_type", MinerJobType.IDLE)) == MinerJobType.DIG:
		_draft_mining_order = _typed_tile_array(committed_job.get("dig_tiles", []))
		for tile in _draft_mining_order:
			_draft_mining_tiles[tile] = true
		_draft_auto_harvest_first_ore = bool(committed_job.get("dig_auto_harvest_first_ore", false))
	elif int(committed_job.get("job_type", MinerJobType.IDLE)) == MinerJobType.HARVEST:
		_draft_harvest_order = _typed_tile_array(committed_job.get("assigned_ore_tiles", []))
		for tile in _draft_harvest_order:
			_draft_harvest_lookup[tile] = true
	_invalid_draft_mining_tiles = territory_manager.get_invalid_mining_selection_tiles(_draft_mining_tiles, GameState.local_team)
	_mining_selection_state = MiningSelectionState.JOB_PROMPT
	_selection_drag_active = false
	_stroke_toggled_tiles.clear()
	_stroke_select_mode = null
	if mining_menu.has_method("show_job_prompt"):
		mining_menu.show_job_prompt(_draft_auto_harvest_first_ore)
	territory_manager.clear_harvest_queue_overlay()
	_refresh_mining_selection_visuals()

func _on_dig_job_requested(auto_harvest_first_ore: bool) -> void:
	if _selected_miner_unit_ids.is_empty():
		return
	_draft_auto_harvest_first_ore = auto_harvest_first_ore
	_invalid_draft_mining_tiles = territory_manager.get_invalid_mining_selection_tiles(_draft_mining_tiles, GameState.local_team)
	_mining_selection_state = MiningSelectionState.SELECTING_DIG
	if mining_menu.has_method("show_confirm_state"):
		mining_menu.show_confirm_state()
	territory_manager.clear_harvest_queue_overlay()
	_refresh_mining_selection_visuals()

func _on_harvest_job_requested() -> void:
	if _selected_miner_unit_ids.is_empty():
		return
	_mining_selection_state = MiningSelectionState.SELECTING_HARVEST
	if mining_menu.has_method("show_confirm_state"):
		mining_menu.show_confirm_state()
	territory_manager.set_harvest_queue_overlay(_draft_harvest_order)
	_refresh_mining_selection_visuals()

func cancel_mining_selection() -> void:
	_draft_mining_tiles.clear()
	_draft_mining_order.clear()
	_draft_harvest_order.clear()
	_draft_harvest_lookup.clear()
	_invalid_draft_mining_tiles.clear()
	_draft_auto_harvest_first_ore = false
	_selection_drag_active = false
	_stroke_toggled_tiles.clear()
	_stroke_select_mode = null
	_selected_miner_unit_id = -1
	_selected_miner_unit_ids.clear()
	territory_manager.clear_harvest_queue_overlay()
	if not _has_any_committed_mining_assignments():
		_mining_selection_state = MiningSelectionState.INACTIVE
	else:
		_mining_selection_state = MiningSelectionState.CONFIRMED
	if mining_menu.has_method("show_pickaxe_state"):
		mining_menu.show_pickaxe_state()
	_refresh_mining_selection_visuals()

func confirm_mining_selection() -> void:
	var selected_unit_ids := _selected_miner_unit_ids.duplicate()
	if selected_unit_ids.is_empty() and _selected_miner_unit_id != -1:
		selected_unit_ids.append(_selected_miner_unit_id)
	if selected_unit_ids.is_empty():
		cancel_mining_selection()
		return
	selected_unit_ids.sort()
	var job_type := MinerJobType.IDLE
	var work_order: Array[Vector2i] = []
	if _mining_selection_state == MiningSelectionState.SELECTING_DIG:
		for raw_tile in _invalid_draft_mining_tiles.keys():
			var tile: Vector2i = raw_tile
			_draft_mining_tiles.erase(tile)
			_draft_mining_order.erase(tile)
		job_type = MinerJobType.DIG
		work_order = _draft_mining_order.duplicate()
	elif _mining_selection_state == MiningSelectionState.SELECTING_HARVEST:
		job_type = MinerJobType.HARVEST
		work_order = _draft_harvest_order.duplicate()
	DebugConsole.log_msg("MiningJob: confirm miners=%s type=%d tiles=%s" % [
		str(selected_unit_ids),
		job_type,
		str(work_order),
	])
	var assignments: Dictionary = {}
	if not _has_active_multiplayer_peer() or _is_multiplayer_server():
		assignments = _apply_miner_group_job_request(
			selected_unit_ids,
			job_type,
			work_order,
			_draft_auto_harvest_first_ore,
			GameState.local_team
		)
	else:
		_request_assign_miner_group_job.rpc_id(
			1,
			selected_unit_ids,
			job_type,
			work_order,
			_draft_auto_harvest_first_ore
		)
	_draft_mining_tiles.clear()
	_draft_mining_order.clear()
	_draft_harvest_order.clear()
	_draft_harvest_lookup.clear()
	_invalid_draft_mining_tiles.clear()
	_draft_auto_harvest_first_ore = false
	_selection_drag_active = false
	_stroke_toggled_tiles.clear()
	_stroke_select_mode = null
	_mining_selection_state = MiningSelectionState.CONFIRMED
	territory_manager.clear_harvest_queue_overlay()
	_selected_miner_unit_id = -1
	_selected_miner_unit_ids.clear()
	if mining_menu.has_method("show_pickaxe_state"):
		mining_menu.show_pickaxe_state()
	_refresh_mining_selection_visuals()
	mining_selection_confirmed.emit({
		"unit_id": selected_unit_ids[0],
		"unit_ids": selected_unit_ids,
		"job_type": job_type,
		"tiles": work_order if job_type == MinerJobType.DIG else [],
		"tile_order": work_order if job_type == MinerJobType.DIG else [],
		"ore_order": work_order if job_type == MinerJobType.HARVEST else [],
		"assignments": assignments,
	})

func toggle_draft_tile(tile: Vector2i) -> bool:
	if _mining_selection_state != MiningSelectionState.SELECTING_DIG:
		return false
	if not territory_manager.is_dig_selectable_tile(tile, GameState.local_team) \
		and not territory_manager.is_protected_terrain_tile(tile):
		return false
	if _draft_mining_tiles.has(tile):
		_draft_mining_tiles.erase(tile)
		_draft_mining_order.erase(tile)
		_invalid_draft_mining_tiles = territory_manager.get_invalid_mining_selection_tiles(_draft_mining_tiles, GameState.local_team)
		_refresh_mining_selection_visuals()
		return false
	_draft_mining_tiles[tile] = true
	if not _draft_mining_order.has(tile):
		_draft_mining_order.append(tile)
	_invalid_draft_mining_tiles = territory_manager.get_invalid_mining_selection_tiles(_draft_mining_tiles, GameState.local_team)
	_refresh_mining_selection_visuals()
	return true

## Discovery pruning: once hidden cave air becomes explored for the local team it
## behaves like ordinary air again, so drop it from the draft dig selection.
## Only the fog delta for the local team can change local selections.
func _prune_explored_air_from_draft_mining(team: int) -> void:
	if team != GameState.local_team or territory_manager == null:
		return
	if _mining_selection_state != MiningSelectionState.SELECTING_DIG or _draft_mining_tiles.is_empty():
		return
	var removed := false
	for raw_tile in _draft_mining_tiles.keys():
		var tile: Vector2i = raw_tile
		if territory_manager.is_dig_selectable_tile(tile, team) \
			or territory_manager.is_protected_terrain_tile(tile) \
			or territory_manager.has_ground_at_tile(tile):
			continue
		_draft_mining_tiles.erase(tile)
		_draft_mining_order.erase(tile)
		removed = true
	if not removed:
		return
	_invalid_draft_mining_tiles = territory_manager.get_invalid_mining_selection_tiles(_draft_mining_tiles, team)
	_refresh_mining_selection_visuals()

func toggle_draft_ore_tile(tile: Vector2i) -> bool:
	if _mining_selection_state != MiningSelectionState.SELECTING_HARVEST:
		return false
	if not territory_manager.is_ore_tile(tile):
		DebugConsole.log_msg("MiningJob: reject harvest tile=%s reason=not_ore" % str(tile))
		return false
	if not territory_manager.is_ore_revealed_to_team(tile, GameState.local_team):
		DebugConsole.log_msg("MiningJob: reject harvest tile=%s reason=hidden" % str(tile))
		return false
	if _draft_harvest_lookup.has(tile):
		_draft_harvest_lookup.erase(tile)
		_draft_harvest_order.erase(tile)
	else:
		_draft_harvest_lookup[tile] = true
		_draft_harvest_order.append(tile)
	territory_manager.set_harvest_queue_overlay(_draft_harvest_order)
	return true

func get_committed_mining_tiles() -> Dictionary:
	if _selected_miner_unit_id != -1:
		var job := _get_miner_job(_selected_miner_unit_id)
		var committed: Dictionary = {}
		for tile in _typed_tile_array(job.get("dig_tiles", [])):
			committed[tile] = true
		return committed
	return {}

func get_draft_mining_tiles() -> Dictionary:
	return _draft_mining_tiles.duplicate(true)

func get_draft_harvest_tiles() -> Array[Vector2i]:
	return _draft_harvest_order.duplicate()

func get_mining_selection_state() -> int:
	return _mining_selection_state

func world_to_screen_position(world_pos: Vector2) -> Vector2:
	return get_viewport().get_canvas_transform() * world_pos

func _is_mining_interaction_active() -> bool:
	return _mining_selection_state in [
		MiningSelectionState.PICKING_MINER,
		MiningSelectionState.JOB_PROMPT,
		MiningSelectionState.SELECTING_DIG,
		MiningSelectionState.SELECTING_HARVEST,
	]

func _handle_troop_selection_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			if _is_pointer_over_blocking_ui():
				return
			_troop_selection_drag_active = true
			_troop_selection_drag_start = event.position
			_troop_selection_drag_current = event.position
		else:
			if not _troop_selection_drag_active:
				return
			_troop_selection_drag_active = false
			_troop_selection_drag_current = event.position
			if troop_command_ui != null:
				troop_command_ui.hide_selection_rect()
			_finalize_troop_world_selection(event.shift_pressed)
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT:
		if event.pressed:
			if _is_pointer_over_blocking_ui() or _selection_cohort_ids.is_empty():
				return
			_troop_command_right_pressed = true
			_troop_command_right_start = event.position
			_troop_command_right_dragged = false
		else:
			if not _troop_command_right_pressed:
				return
			_troop_command_right_pressed = false
			if _troop_command_right_dragged or _is_pointer_over_blocking_ui():
				return
			if _selected_tactical_order == TacticalOrder.MOVE:
				_issue_active_move_to_screen_position(event.position)
		return
	if not event is InputEventMouseMotion:
		return
	if _troop_selection_drag_active:
		_troop_selection_drag_current = event.position
		var rect := _normalized_screen_rect(_troop_selection_drag_start, _troop_selection_drag_current)
		if rect.size.length() >= TROOP_SELECTION_DRAG_THRESHOLD and troop_command_ui != null:
			troop_command_ui.show_selection_rect(rect)
	if _troop_command_right_pressed \
		and event.position.distance_to(_troop_command_right_start) >= TROOP_SELECTION_DRAG_THRESHOLD:
		_troop_command_right_dragged = true

func _finalize_troop_world_selection(additive: bool) -> void:
	var selection_rect := _normalized_screen_rect(
		_troop_selection_drag_start,
		_troop_selection_drag_current
	)
	var is_drag := selection_rect.size.length() >= TROOP_SELECTION_DRAG_THRESHOLD
	var captured_ids := _get_troops_in_screen_rect(selection_rect, not is_drag)
	if captured_ids.is_empty() and not additive:
		clear_troop_selection()
		return
	select_troops_by_ids(captured_ids, additive)

func _get_troops_in_screen_rect(selection_rect: Rect2, single_pick: bool) -> Array[int]:
	var matches: Array[Dictionary] = []
	var pick_point := selection_rect.position + selection_rect.size * 0.5
	for entry in get_local_troops():
		var troop: Node2D = entry.get("node") as Node2D
		if troop == null or not troop.visible or not troop.has_method("get_selection_world_rect"):
			continue
		var world_rect: Rect2 = troop.get_selection_world_rect()
		var screen_start := world_to_screen_position(world_rect.position)
		var screen_end := world_to_screen_position(world_rect.end)
		var troop_screen_rect := _normalized_screen_rect(screen_start, screen_end)
		if single_pick:
			if not troop_screen_rect.has_point(pick_point):
				continue
		else:
			if not selection_rect.intersects(troop_screen_rect, true):
				continue
		matches.append({
			"unit_id": int(entry.get("unit_id", -1)),
			"distance": pick_point.distance_squared_to(world_to_screen_position(troop.global_position + troop.get_drawn_crowd_offset())),
		})
	if single_pick and matches.size() > 1:
		matches.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			if not is_equal_approx(float(a["distance"]), float(b["distance"])):
				return float(a["distance"]) < float(b["distance"])
			return int(a["unit_id"]) < int(b["unit_id"])
		)
		matches.resize(1)
	var result: Array[int] = []
	for match_entry in matches:
		result.append(int(match_entry["unit_id"]))
	return result

func _normalized_screen_rect(start: Vector2, finish: Vector2) -> Rect2:
	var min_point := Vector2(minf(start.x, finish.x), minf(start.y, finish.y))
	var max_point := Vector2(maxf(start.x, finish.x), maxf(start.y, finish.y))
	var size := max_point - min_point
	if size.x < 1.0:
		min_point.x -= 1.0
		size.x = 2.0
	if size.y < 1.0:
		min_point.y -= 1.0
		size.y = 2.0
	return Rect2(min_point, size)

func _on_tactical_order_requested(order: int) -> void:
	if get_active_troop_selection_ids().is_empty():
		return
	if _is_mining_interaction_active():
		cancel_mining_selection()
	_selected_tactical_order = order
	if order != TacticalOrder.MOVE:
		issue_troop_order_for_units(get_active_troop_selection_ids(), order)
	_refresh_troop_selection_state()

func _issue_active_move_to_screen_position(screen_position: Vector2) -> bool:
	var active_ids := get_active_troop_selection_ids()
	if active_ids.is_empty():
		return false
	var target_world := _screen_to_world_position(screen_position)
	return issue_troop_order_for_units(active_ids, TacticalOrder.MOVE, target_world)

func _on_role_action_requested(action_id: String, unit_ids: Array) -> void:
	var eligible_unit_ids: Array[int] = []
	for raw_unit_id in unit_ids:
		var unit_id := int(raw_unit_id)
		if not _active_selection_ids.has(unit_id):
			continue
		var troop := get_unit_by_id(unit_id)
		if troop != null and _troop_supports_role_action(troop, action_id):
			eligible_unit_ids.append(unit_id)
	eligible_unit_ids.sort()
	if eligible_unit_ids.is_empty():
		return
	match action_id:
		"miner_dig":
			_begin_miner_role_targeting(eligible_unit_ids, MiningSelectionState.SELECTING_DIG)
		"miner_harvest":
			_begin_miner_role_targeting(eligible_unit_ids, MiningSelectionState.SELECTING_HARVEST)

func _begin_miner_role_targeting(unit_ids: Array[int], selection_state: int) -> void:
	_draft_mining_tiles.clear()
	_draft_mining_order.clear()
	_draft_harvest_order.clear()
	_draft_harvest_lookup.clear()
	_invalid_draft_mining_tiles.clear()
	_draft_auto_harvest_first_ore = false
	_selection_drag_active = false
	_stroke_toggled_tiles.clear()
	_stroke_select_mode = null
	_selected_miner_unit_ids = unit_ids.duplicate()
	_selected_miner_unit_id = unit_ids[0]
	_mining_selection_state = selection_state
	if mining_menu.has_method("show_confirm_state"):
		mining_menu.show_confirm_state()
	if selection_state == MiningSelectionState.SELECTING_HARVEST:
		territory_manager.set_harvest_queue_overlay(_draft_harvest_order)
	else:
		territory_manager.clear_harvest_queue_overlay()
	_refresh_mining_selection_visuals()

func _handle_mining_selection_input(event: InputEvent) -> void:
	if _mining_selection_state == MiningSelectionState.PICKING_MINER:
		_handle_miner_picker_input(event)
		return
	if _mining_selection_state != MiningSelectionState.SELECTING_DIG and _mining_selection_state != MiningSelectionState.SELECTING_HARVEST:
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			if _is_pointer_over_blocking_ui():
				return
			_selection_drag_active = true
			_stroke_toggled_tiles.clear()
			_stroke_select_mode = null
			_apply_drag_tile_from_screen_position(event.position)
		else:
			_selection_drag_active = false
			_stroke_toggled_tiles.clear()
			_stroke_select_mode = null
		return
	if event is InputEventMouseMotion and _selection_drag_active:
		if _is_pointer_over_blocking_ui():
			return
		if (event.button_mask & (1 << (MOUSE_BUTTON_LEFT - 1))) == 0:
			return
		_apply_drag_tile_from_screen_position(event.position)

func _apply_drag_tile_from_screen_position(screen_pos: Vector2) -> void:
	var world_pos := _screen_to_world_position(screen_pos)
	var tile := territory_manager.world_to_tile(world_pos)
	if _stroke_toggled_tiles.has(tile):
		return
	_stroke_toggled_tiles[tile] = true
	if _mining_selection_state == MiningSelectionState.SELECTING_HARVEST:
		toggle_draft_ore_tile(tile)
		return
	if not territory_manager.is_dig_selectable_tile(tile, GameState.local_team) \
		and not territory_manager.is_protected_terrain_tile(tile):
		return
	if _stroke_select_mode == null:
		_stroke_select_mode = toggle_draft_tile(tile)
		return
	if _stroke_select_mode:
		if _draft_mining_tiles.has(tile):
			return
		_draft_mining_tiles[tile] = true
		if not _draft_mining_order.has(tile):
			_draft_mining_order.append(tile)
	else:
		if not _draft_mining_tiles.has(tile):
			return
		_draft_mining_tiles.erase(tile)
		_draft_mining_order.erase(tile)
	_invalid_draft_mining_tiles = territory_manager.get_invalid_mining_selection_tiles(_draft_mining_tiles, GameState.local_team)
	_refresh_mining_selection_visuals()

func _screen_to_world_position(screen_pos: Vector2) -> Vector2:
	return get_viewport().get_canvas_transform().affine_inverse() * screen_pos

func _is_pointer_over_blocking_ui() -> bool:
	var hovered := get_viewport().gui_get_hovered_control()
	if hovered == null:
		return false
	if not hovered.is_visible_in_tree():
		return false
	if hovered.name == "UI":
		return false
	if hovered is Button or hovered is LineEdit or hovered is OptionButton or hovered is CheckBox:
		return true
	return hovered.mouse_filter == Control.MOUSE_FILTER_STOP

func _handle_miner_picker_input(_event: InputEvent) -> void:
	return

func _refresh_mining_selection_visuals() -> void:
	if territory_manager == null:
		return
	var passive_assignments := get_all_committed_mining_tiles()
	var active_color := _get_selected_miner_color()
	# This runs every physics tick. Rebuilding TileMap overlay layers is costly,
	# so skip when neither the inputs nor the layers have changed since.
	var signature := hash([
		_mining_selection_state, _draft_mining_tiles, _invalid_draft_mining_tiles,
		passive_assignments, _miner_colors, _draft_harvest_order, active_color,
	])
	if signature == _mining_visuals_signature \
			and territory_manager.mining_overlay_revision == _mining_visuals_revision:
		return
	match _mining_selection_state:
		MiningSelectionState.SELECTING_DIG:
			territory_manager.clear_mining_selection_visuals()
			territory_manager.set_mining_draft_tiles(
				_draft_mining_tiles,
				Color(active_color.r, active_color.g, active_color.b, territory_manager.MINING_DRAFT_ALPHA)
			)
			territory_manager.set_mining_invalid_tiles(_invalid_draft_mining_tiles)
			territory_manager.clear_harvest_queue_overlay()
		MiningSelectionState.SELECTING_HARVEST:
			territory_manager.set_mining_draft_tiles({})
			territory_manager.set_mining_invalid_tiles({})
			territory_manager.set_passive_mining_assignments(passive_assignments, _miner_colors)
			territory_manager.set_harvest_queue_overlay(_draft_harvest_order)
		MiningSelectionState.CONFIRMED, MiningSelectionState.PICKING_MINER, MiningSelectionState.JOB_PROMPT:
			territory_manager.set_mining_draft_tiles({})
			territory_manager.set_mining_invalid_tiles({})
			territory_manager.set_passive_mining_assignments(passive_assignments, _miner_colors)
			territory_manager.clear_harvest_queue_overlay()
		_:
			territory_manager.clear_mining_selection_visuals()
			territory_manager.clear_harvest_queue_overlay()
	_mining_visuals_signature = signature
	_mining_visuals_revision = territory_manager.mining_overlay_revision
