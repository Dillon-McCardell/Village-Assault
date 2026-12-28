extends Node

const ROLE_HOST: String = "host"
const ROLE_CLIENT: String = "client"
const SCENE_BOOT: String = "boot_menu"
const SCENE_LOBBY: String = "lobby"
const SCENE_GAME: String = "game"
const SCENARIO_GAME_RECONNECT: String = "game_reconnect"
const SCENARIO_LOBBY_RECONNECT: String = "lobby_reconnect"
const SCENARIO_CUSTOM_SESSION: String = "custom_session"
const POST_RECONNECT_DEADLINE_MSEC: int = 5000
const GROUPED_MINING_ASSIGNMENT_HOLD_MSEC: int = 750
const MINER_JOB_IDLE: int = 0
const MINER_JOB_DIG: int = 1
const TACTICAL_ORDER_DEFEND: int = 2
const TROOP_STATUS_DEFENDING: int = 3
const TROOP_STATUS_MINING: int = 6
const TROOP_STATUS_MOVING_TO_DIG_SITE: int = 7
const TEST_SESSION_CONFIGURATOR: GDScript = preload(
	"res://scripts/testing/test_session_configurator.gd"
)

var _active: bool = false
var _role: String = ""
var _scenario: String = SCENARIO_GAME_RECONNECT
var _address: String = "127.0.0.1"
var _port: int = NetworkManager.DEFAULT_PORT
var _artifacts_dir: String = ""
var _run_id: String = ""
var _event_path: String = ""
var _event_file: FileAccess
var _session_config_path: String = ""
var _session_player_count: int = 1
var _session_config: Dictionary = {}
var _session_configurator: TestSessionConfigurator = null
var _custom_session_applied: bool = false
var _custom_session_ready: bool = false
var _screenshot_enabled: bool = false
var _custom_automation_command_sent: bool = false
var _custom_automation_assignment_observed: bool = false
var _custom_automation_progress_observed: bool = false
var _custom_automation_workers_released: bool = false
var _custom_automation_release_msec: int = -1
var _custom_automation_deadline_msec: int = -1
var _custom_automation_complete_sent: bool = false
var _lifecycle_game_id: int = 0
var _bench_stage: String = "spawn"
var _bench_stage_until_msec: int = 0
var _bench_last_usec: int = 0
var _bench_frame_ms: PackedFloat32Array = PackedFloat32Array()
const ARMY_BENCHMARK_KINDS: Array[String] = [
	"troop_grunt", "troop_brute", "troop_ranger", "troop_scout", "troop_grunt",
]
const ARMY_BENCHMARK_FIRST_UNIT_ID: int = 5000
var _arrow_log: Array[String] = []
const DIG_DELAY_SEC: float = 2.5
var _animation_stage: String = "watch"
## Where each arrival's smoke was drawn, before and after the reconnect.
var _smoke_seen: Dictionary = {}
var _smoke_before_return: Array = []
var _animation_saw_drop: bool = false
var _animations_before_return: Array = []
var _animations_seen: Dictionary = {}
## Ladders placed and fallen, in the order this peer saw them.
var _ladder_log: Array[String] = []
var _ladder_log_before_drop: Array[String] = []
var _ladder_stage: String = "start"
var _ladder_stage_msec: int = 0
var _ladder_target_money: int = 0
var _ladder_saw_cargo: bool = false
var _crowd_stage: String = "start"
var _crowd_settled_since_msec: int = 0
var _crowd_before_drop: Dictionary = {}
var _crowd_saw_drop: bool = false
var _lifecycle_match: int = 0
var _lifecycle_stage: String = ""
var _lifecycle_state: Dictionary = {}
var _lifecycle_finish_at_msec: int = 0

var _host_started: bool = false
var _join_started: bool = false
var _match_started: bool = false
var _spawn_requested: bool = false
var _spawned_unit_id: int = -1
var _control_command_count: int = 0
var _client_pre_disconnect_snapshot_sent: bool = false
var _client_disconnect_triggered: bool = false
var _client_reconnect_started: bool = false
var _client_reconnect_succeeded: bool = false
var _client_complete_sent: bool = false
var _host_complete_sent: bool = false
var _post_reconnect_deadline_msec: int = -1
var _client_lobby_complete_deadline_msec: int = -1

var _current_game: Node = null

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var raw_args := PackedStringArray()
	raw_args.append_array(OS.get_cmdline_args())
	raw_args.append_array(OS.get_cmdline_user_args())
	var args := _parse_args(raw_args)
	_active = args.has("test-mode")
	if not _active:
		return
	_role = String(args.get("test-role", ""))
	_scenario = String(args.get("test-scenario", SCENARIO_GAME_RECONNECT))
	_address = String(args.get("test-address", "127.0.0.1"))
	_port = int(args.get("test-port", NetworkManager.DEFAULT_PORT))
	_artifacts_dir = String(args.get("test-artifacts-dir", "user://test_harness"))
	_run_id = String(args.get("test-run-id", "manual"))
	_screenshot_enabled = args.has("test-screenshot")
	if _role != ROLE_HOST and _role != ROLE_CLIENT:
		push_error("TestHarness: invalid test role '%s'" % _role)
		_active = false
		return
	if _scenario not in [SCENARIO_GAME_RECONNECT, SCENARIO_LOBBY_RECONNECT, SCENARIO_CUSTOM_SESSION]:
		push_error("TestHarness: invalid test scenario '%s'" % _scenario)
		_active = false
		return
	if _scenario == SCENARIO_CUSTOM_SESSION:
		_session_config_path = String(args.get("test-session-config", ""))
		_session_player_count = clampi(int(args.get("test-session-players", 1)), 1, 2)
		_session_configurator = TEST_SESSION_CONFIGURATOR.new()
		_session_config = _session_configurator.load_scenario(_session_config_path)
		if _session_config.is_empty():
			push_error(
				"TestHarness: invalid custom session '%s': %s" % [
					_session_config_path,
					"; ".join(_session_configurator.errors),
				]
			)
			_active = false
			return
	if not _open_event_file():
		push_error("TestHarness: failed to open event file '%s'" % _event_path)
		_active = false
		return
	_connect_runtime_signals()
	_emit_event("harness_ready", {"run_id": _run_id, "role": _role, "port": _port})

func _process(_delta: float) -> void:
	if not _active:
		return
	if _scenario == SCENARIO_CUSTOM_SESSION:
		_poll_control_commands()
		_drive_custom_session_automation()
	elif _role == ROLE_CLIENT:
		match _scenario:
			SCENARIO_GAME_RECONNECT:
				_drive_client_game_scenario()
			SCENARIO_LOBBY_RECONNECT:
				_drive_client_lobby_scenario()

func is_active() -> bool:
	return _active

func on_boot_menu_ready(menu: BootMenu) -> void:
	if not _active:
		return
	_emit_event("boot_ready", {"scene": SCENE_BOOT})
	if _role == ROLE_HOST and not _host_started:
		_host_started = true
		if _scenario == SCENARIO_CUSTOM_SESSION:
			var settings := _session_configurator.get_world_settings(_session_config)
			menu.call_deferred(
				"start_custom_test_host",
				_port,
				int(settings["width"]),
				int(settings["height"]),
				int(settings["seed"])
			)
		else:
			menu.call_deferred("start_host_for_test", _port)
	elif _role == ROLE_CLIENT and not _join_started:
		_join_started = true
		menu.call_deferred("join_for_test", _address, _port)

func on_lobby_ready(lobby: Control) -> void:
	if not _active:
		return
	_emit_event("lobby_ready", {
		"scene": SCENE_LOBBY,
		"player_count": _get_lobby_player_count(lobby),
		"snapshot": _capture_scene_snapshot(),
	})
	on_lobby_state_changed(lobby)

func on_lobby_state_changed(lobby: Control) -> void:
	if not _active:
		return
	_emit_event("lobby_state_changed", {
		"scene": SCENE_LOBBY,
		"player_count": _get_lobby_player_count(lobby),
		"snapshot": _capture_scene_snapshot(),
	})
	if _role != ROLE_HOST or _match_started:
		return
	if _scenario == SCENARIO_CUSTOM_SESSION:
		if _get_lobby_player_count(lobby) < _session_player_count:
			return
		_match_started = true
		_emit_event("match_started", {
			"scene": SCENE_LOBBY,
			"session_players": _session_player_count,
		})
		lobby.call_deferred("start_game_for_test")
		return
	if _scenario != SCENARIO_GAME_RECONNECT:
		return
	if _get_lobby_player_count(lobby) < 2:
		return
	_match_started = true
	_emit_event("match_started", {"scene": SCENE_LOBBY})
	lobby.call_deferred("start_game_for_test")

func on_game_ready(game: Node) -> void:
	if not _active:
		return
	_current_game = game
	var spawned_callable := Callable(self, "_on_game_test_unit_spawned")
	if not game.is_connected("test_unit_spawned", spawned_callable):
		game.connect("test_unit_spawned", spawned_callable)
	_arrow_log.clear()
	game.arrows.arrow_launched.connect(_on_arrow_launched)
	game.arrows.arrow_landed.connect(_on_arrow_landed)
	_ladder_log.clear()
	game.territory_manager.ladder_placed.connect(func(tile: Vector2i) -> void:
		_ladder_log.append("place %d,%d" % [tile.x, tile.y])
		if _ladder_log.size() == 4:
			_capture_session_screenshot("ladder_down")
	)
	game.territory_manager.ladders_fell.connect(func(tiles: Array[Vector2i]) -> void:
		for tile in tiles:
			_ladder_log.append("fall %d,%d" % [tile.x, tile.y])
	)
	_emit_event("game_ready", {
		"scene": SCENE_GAME,
		"snapshot": game.call("get_test_snapshot"),
	})
	if _scenario == SCENARIO_CUSTOM_SESSION:
		call_deferred("_apply_custom_session", game)
		return
	if _role == ROLE_HOST and not _spawn_requested:
		_spawn_requested = true
		game.call_deferred("spawn_local_test_unit_for_test")

## Each peer logs the arrows it saw. The runner requires both logs to match.
func _on_arrow_launched(arrow_id: int, team: int, origin: Vector2, velocity: Vector2) -> void:
	if _arrow_log.is_empty() and _screenshot_enabled:
		_capture_arrow_in_flight()
	_arrow_log.append("launch %d team=%d from=%.1v velocity=%.1v" % [arrow_id, team, origin, velocity])

func _on_arrow_landed(arrow_id: int, landing: Vector2, hit_terrain: bool) -> void:
	_arrow_log.append("land %d at=%.1v terrain=%s" % [arrow_id, landing, hit_terrain])

func _capture_arrow_in_flight() -> void:
	await get_tree().create_timer(0.25).timeout
	_capture_session_screenshot("arrow")

func _apply_custom_session(game: Node) -> void:
	if _custom_session_applied or game == null or not is_instance_valid(game):
		return
	_custom_session_applied = true
	if not _session_configurator.apply_terrain(game, _session_config):
		_emit_event("failure", {
			"message": "Failed to apply custom terrain",
			"errors": Array(_session_configurator.errors),
		})
		return
	var spawned_ids: Array[int] = []
	if _role == ROLE_HOST:
		spawned_ids = _session_configurator.spawn_troops(game, _session_config)
	else:
		var expected_ids := _session_configurator.get_troop_unit_ids(_session_config)
		var replication_deadline := Time.get_ticks_msec() + POST_RECONNECT_DEADLINE_MSEC
		while not _game_has_units(game, expected_ids):
			if Time.get_ticks_msec() >= replication_deadline:
				_emit_event("failure", {
					"message": "Timed out waiting for custom session troops",
					"expected_unit_ids": expected_ids,
					"snapshot": game.call("get_test_snapshot"),
				})
				return
			await get_tree().process_frame
	_session_configurator.apply_camera(game, _session_config, _role)
	_custom_session_ready = true
	var automation: Dictionary = _session_config.get("automation", {})
	if not automation.is_empty():
		_custom_automation_deadline_msec = Time.get_ticks_msec() \
			+ int(float(automation.get("timeout_sec", 15.0)) * 1000.0)
	_emit_event("custom_session_ready", {
		"config": _session_config_path,
		"name": String(_session_config.get("name", _session_config_path.get_file())),
		"spawned_unit_ids": spawned_ids,
		"snapshot": game.call("get_test_snapshot"),
	})
	_capture_session_screenshot("ready")

## Saves a rendered frame of the current game viewport into the artifacts
## directory and emits its path, so automated runs can be inspected visually.
func _capture_session_screenshot(stage: String) -> void:
	if not _screenshot_enabled or DisplayServer.get_name() == "headless":
		return
	if _current_game == null or not is_instance_valid(_current_game):
		return
	await RenderingServer.frame_post_draw
	if _current_game == null or not is_instance_valid(_current_game):
		return
	var path := _artifacts_dir.path_join("%s_%s_%s.png" % [_run_id, _role, stage])
	var image := _current_game.get_viewport().get_texture().get_image()
	if image.save_png(path) != OK:
		_emit_event("failure", {"message": "Failed to save screenshot", "path": path})
		return
	_emit_event("screenshot_saved", {"stage": stage, "path": path})

## Local test-mode control channel. Never enabled in normal gameplay.
func _poll_control_commands() -> void:
	if not _custom_session_ready:
		return
	var path := _artifacts_dir.path_join("%s_%s.commands.json" % [_run_id, _role])
	if not FileAccess.file_exists(path):
		return
	var commands: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not commands is Array:
		return
	while _control_command_count < commands.size():
		var command: Dictionary = commands[_control_command_count]
		_control_command_count += 1
		var game := get_tree().current_scene
		match str(command.get("action", "snapshot")):
			"disconnect":
				NetworkManager.simulate_disconnect()
			"reconnect":
				NetworkManager.attempt_reconnect()
			"pause":
				game._request_pause()
			"resume":
				game._request_unpause()
			"freeze":
				for unit in game.units_root.get_children():
					unit.set_physics_process(false)
			"run":
				for unit in game.units_root.get_children():
					unit.set_physics_process(true)
			"prepare":
				if _role == ROLE_HOST:
					_prepare_stability_state(game)
		var snapshot: Dictionary = game.get_test_snapshot()
		if command.get("action") == "network_stats" and NetworkManager.peer != null:
			var connection: ENetConnection = NetworkManager.peer.host
			snapshot["network_stats"] = {
				"sent_bytes": int(connection.pop_statistic(ENetConnection.HOST_TOTAL_SENT_DATA)),
				"received_bytes": int(connection.pop_statistic(ENetConnection.HOST_TOTAL_RECEIVED_DATA)),
			}
		_emit_event("control_complete", {"command_id": command.get("id", 0), "snapshot": snapshot})

func _prepare_stability_state(game: Node) -> void:
	GameState._passive_income_timer.stop()
	game.halls[GameState.Team.LEFT].take_damage_from(GameState.Team.RIGHT, 12)
	game.halls[GameState.Team.RIGHT].take_damage_from(GameState.Team.LEFT, 27)
	var territory: TerritoryManager = game.territory_manager
	var ore_tiles: Array = territory.get_gold_tiles().keys()
	ore_tiles.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return a.y < b.y if a.y != b.y else a.x < b.x)
	if ore_tiles.size() >= 2:
		territory.reveal_ore_tiles_for_team(GameState.Team.RIGHT, [ore_tiles[0], ore_tiles[1]])
		territory.changed.emit({"revealed_ore": {GameState.Team.RIGHT: [ore_tiles[0], ore_tiles[1]]}}, GameState.Team.NONE)
		territory.apply_ore_damage(ore_tiles[1], 10000)
		var miner: Node = game.get_unit_by_id(201)
		var targets: Array[Vector2i] = [ore_tiles[0]]
		miner.set_miner_job(game.miner_jobs.make_harvest(201, targets))
		miner._runtime_snapshot["cargo_full"] = true
		miner._runtime_snapshot["ore_hits_since_last_deposit"] = 2
		miner._set_runtime_state(5)
		miner._refresh_runtime_snapshot()
	var tile := Vector2i(30, territory.get_surface_tile_y_at_x(30.0 * territory.tile_size))
	territory.destroy_tile(tile)
	territory.fog.reveal_fog_circle_for_team(GameState.Team.RIGHT, tile, 5.0)
	var left: Node2D = game.get_unit_by_id(101)
	var right: Node2D = game.get_unit_by_id(102)
	left.position = territory.get_base_anchor_world(0)
	right.position = left.position + Vector2(8, 0)
	left.initialize_runtime_state(100, 1, 0)
	right.initialize_runtime_state(100, 1, 0)
	var miner: Node = game.get_unit_by_id(201)
	miner.position = Vector2(20 * territory.tile_size, 0)
	miner._snap_to_ground()
	var digger: Node = game.get_unit_by_id(202)
	var dig_tile := Vector2i(40, territory.get_surface_tile_y_at_x(40.0 * territory.tile_size))
	var dig_targets: Array[Vector2i] = [dig_tile]
	digger.set_miner_job(game.miner_jobs.make_dig(202, dig_targets))

func _drive_custom_session_automation() -> void:
	if not _custom_session_ready or _custom_automation_complete_sent:
		return
	if _current_game == null or not is_instance_valid(_current_game):
		return
	var automation: Dictionary = _session_config.get("automation", {})
	if automation.is_empty():
		return
	if automation.get("type") == "match_lifecycle":
		_drive_match_lifecycle(_current_game, automation)
		return
	# Gameplay automation can only act once the host has started the match.
	if not GameState.is_match_active() and not _custom_automation_command_sent:
		return
	if automation.get("type") == "hall_assault":
		_drive_hall_assault(_current_game)
		return
	if automation.get("type") == "troop_animation":
		_drive_troop_animation(_current_game, automation)
		return
	if automation.get("type") == "miner_ladders":
		_drive_miner_ladders(_current_game, automation)
		return
	if automation.get("type") == "troop_crowd":
		_drive_troop_crowd(_current_game, automation)
		return
	if automation.get("type") == "army_benchmark":
		_drive_army_benchmark(_current_game, automation)
		return
	var unit_ids := _session_configurator.get_automation_unit_ids(_session_config)
	var tiles := _session_configurator.get_automation_tiles(_session_config)
	if _role == String(automation.get("command_role", "")) \
		and not _custom_automation_command_sent:
		_custom_automation_command_sent = true
		if not _issue_grouped_mining_command(_current_game, unit_ids, tiles):
			_fail_custom_automation("Failed to issue grouped mining command")
			return
	if not _custom_automation_assignment_observed \
		and _has_expected_grouped_mining_assignment(_current_game, unit_ids, tiles):
		_custom_automation_assignment_observed = true
		_emit_event("custom_session_assignment", {
			"state": _capture_grouped_mining_state(_current_game, unit_ids, tiles),
		})
		if _role == ROLE_HOST:
			_custom_automation_release_msec = Time.get_ticks_msec() \
				+ GROUPED_MINING_ASSIGNMENT_HOLD_MSEC
	if _role == ROLE_HOST \
		and _custom_automation_assignment_observed \
		and not _custom_automation_workers_released \
		and Time.get_ticks_msec() >= _custom_automation_release_msec:
		_custom_automation_workers_released = true
		_set_units_physics_processing(_current_game, unit_ids, true)
		_emit_event("custom_session_workers_released", {
			"state": _capture_grouped_mining_state(_current_game, unit_ids, tiles),
		})
	if _custom_automation_assignment_observed \
		and not _custom_automation_progress_observed \
		and _has_grouped_mining_progress(_current_game, unit_ids, tiles):
		_custom_automation_progress_observed = true
		_emit_event("custom_session_progress", {
			"state": _capture_grouped_mining_state(_current_game, unit_ids, tiles),
		})
	if _custom_automation_progress_observed \
		and _has_completed_grouped_mining(_current_game, unit_ids, tiles):
		_custom_automation_complete_sent = true
		_emit_event("custom_session_complete", {
			"state": _capture_grouped_mining_state(_current_game, unit_ids, tiles),
		})
		_capture_session_screenshot("complete")
		return
	if _custom_automation_deadline_msec > 0 \
		and Time.get_ticks_msec() >= _custom_automation_deadline_msec:
		_fail_custom_automation("Timed out waiting for grouped mining completion")

## Two matches with opposite winners. Match one damages the right Hall,
## disconnects the client, damages it again while the client is away, and
## verifies the restored health before finishing. Both peers then agree to a
## rematch, verify a fresh match, and play match two to the opposite result.
## Direct Hall damage keeps this lifecycle test independent of combat tuning.
func _drive_match_lifecycle(game: Node, automation: Dictionary) -> void:
	if _custom_automation_deadline_msec > 0 and Time.get_ticks_msec() >= _custom_automation_deadline_msec:
		_lifecycle_fail("Timed out in stage '%s' of match %d" % [_lifecycle_stage, _lifecycle_match])
		return
	if _lifecycle_game_id != game.get_instance_id():
		# A fresh scene after an agreed rematch starts the second match. Compare
		# instance ids: the previous scene is already freed at this point.
		if _lifecycle_game_id != 0 and _lifecycle_stage == "await_reload":
			_lifecycle_match = 1
			_lifecycle_stage = "await_active"
		_lifecycle_game_id = game.get_instance_id()
	if _lifecycle_stage.is_empty():
		_lifecycle_stage = "await_active"
	var max_health: int = game.halls[0].max_health
	var first_damage := int(automation.get("pre_disconnect_damage", 400))
	var away_damage := int(automation.get("disconnected_damage", 150))
	var loser: int = GameState.Team.RIGHT if _lifecycle_match == 0 else GameState.Team.LEFT
	match _lifecycle_stage:
		"await_active":
			if not GameState.is_match_active() or (_role == ROLE_HOST and multiplayer.get_peers().is_empty()):
				return
			if _lifecycle_match == 1:
				var fresh := _lifecycle_fresh_state(game)
				_lifecycle_state["fresh_rematch"] = fresh
				_emit_event("match_lifecycle_fresh", {"state": fresh})
			if _role == ROLE_HOST:
				if _lifecycle_match == 0:
					game.halls[loser].take_damage_from(1 - loser, first_damage)
					_lifecycle_stage = "await_client_disconnect"
				else:
					# Give the client time to record the fresh match before the
					# host ends it; otherwise both arrive in one client frame.
					_lifecycle_finish_at_msec = Time.get_ticks_msec() + 1000
					_lifecycle_stage = "finish"
			else:
				_lifecycle_stage = "await_damage" if _lifecycle_match == 0 else "await_result"
		"await_damage":
			if int(game.halls[loser].current_health) != max_health - first_damage:
				return
			_lifecycle_stage = "await_reconnect"
			NetworkManager.simulate_disconnect()
			NetworkManager.call_deferred("attempt_reconnect")
		"await_reconnect":
			if not _client_reconnect_succeeded or bool(game.get("_disconnect_suspended")) or get_tree().paused:
				return
			var restored: Array = [game.halls[0].current_health, game.halls[1].current_health]
			_lifecycle_state["restored_hall_health"] = restored
			_emit_event("match_lifecycle_restored", {"hall_health": restored})
			_lifecycle_stage = "await_result"
		"await_client_disconnect":
			if not bool(game.get("_disconnect_suspended")):
				return
			game.halls[loser].take_damage_from(1 - loser, away_damage)
			_lifecycle_stage = "await_restore"
		"await_restore":
			if bool(game.get("_disconnect_suspended")) or multiplayer.get_peers().is_empty() \
				or int(game.get("_pending_restore_peer")) != 0:
				return
			_lifecycle_state["restored_hall_health"] = [game.halls[0].current_health, game.halls[1].current_health]
			_lifecycle_finish_at_msec = Time.get_ticks_msec() + 500
			_lifecycle_stage = "finish"
		"finish":
			if Time.get_ticks_msec() < _lifecycle_finish_at_msec:
				return
			game.halls[loser].take_damage_from(1 - loser, max_health * 10)
			_lifecycle_stage = "await_result"
		"await_result":
			if not GameState.is_match_finished():
				return
			var results: Array = _lifecycle_state.get("results", [])
			var result := {
				"winner": GameState.match_winner_team,
				"outcome": game.get_local_match_outcome(),
				"title": game._result_panel.get_title_text(),
				"hall_health": [game.halls[0].current_health, game.halls[1].current_health],
			}
			results.append(result)
			_lifecycle_state["results"] = results
			_emit_event("match_lifecycle_result", {"match": _lifecycle_match, "result": result})
			_capture_session_screenshot("match_%d_result" % (_lifecycle_match + 1))
			if _lifecycle_match == 0:
				_lifecycle_stage = "await_reload"
				game._on_rematch_pressed()
			else:
				_lifecycle_stage = "done"
				_custom_automation_complete_sent = true
				_emit_event("custom_session_complete", {"state": _lifecycle_state})

func _lifecycle_fresh_state(game: Node) -> Dictionary:
	return {
		"hall_health": [game.halls[0].current_health, game.halls[1].current_health],
		"money": GameState.local_money,
		"unit_count": game.units_root.get_child_count(),
		"result_visible": game._result_panel.is_result_visible(),
		"rematch_votes": GameState.get_rematch_vote_teams(),
	}

func _lifecycle_fail(message: String) -> void:
	_custom_automation_complete_sent = true
	_emit_event("failure", {
		"message": message,
		"state": _lifecycle_state,
		"snapshot": _capture_scene_snapshot(),
	})

## Host spawns `per_side` troops for each team on Advance. Once each peer sees
## every troop, it waits `warmup_sec`, then records real frame times for
## `duration_sec` and reports them. The runner applies any frame budget.
func _drive_army_benchmark(game: Node, automation: Dictionary) -> void:
	if Time.get_ticks_msec() >= _custom_automation_deadline_msec:
		_custom_automation_complete_sent = true
		_emit_event("failure", {
			"message": "Army benchmark timed out in stage '%s'" % _bench_stage,
			"troops_seen": game.units_root.get_child_count(),
		})
		return
	var per_side := int(automation.get("per_side", 100))
	var expected := per_side * 2
	match _bench_stage:
		"spawn":
			if _role == ROLE_HOST:
				var territory: TerritoryManager = game.territory_manager
				var unit_id := ARMY_BENCHMARK_FIRST_UNIT_ID
				var ids: Array = []
				for team in [GameState.Team.LEFT, GameState.Team.RIGHT]:
					for i in range(per_side):
						var kind: String = ARMY_BENCHMARK_KINDS[i % ARMY_BENCHMARK_KINDS.size()]
						game.spawn_unit(
							territory.get_next_spawn_position_for_team(team), team, kind, unit_id,
							game.get_troop_spawn_payload(kind)
						)
						ids.append(unit_id)
						unit_id += 1
				game.issue_troop_order_for_units(ids, game.TacticalOrder.ADVANCE)
			_bench_stage = "wait_seen"
		"wait_seen":
			if game.units_root.get_child_count() >= expected:
				_bench_stage = "warmup"
				_bench_stage_until_msec = Time.get_ticks_msec() \
					+ int(float(automation.get("warmup_sec", 3.0)) * 1000.0)
		"warmup":
			if Time.get_ticks_msec() >= _bench_stage_until_msec:
				_bench_stage = "measure"
				_bench_stage_until_msec = Time.get_ticks_msec() \
					+ int(float(automation.get("duration_sec", 15.0)) * 1000.0)
				_bench_last_usec = Time.get_ticks_usec()
				_bench_frame_ms.clear()
		"measure":
			var now := Time.get_ticks_usec()
			_bench_frame_ms.append(float(now - _bench_last_usec) / 1000.0)
			_bench_last_usec = now
			if Time.get_ticks_msec() < _bench_stage_until_msec:
				return
			_bench_stage = "done"
			_custom_automation_complete_sent = true
			var sorted := _bench_frame_ms.duplicate()
			sorted.sort()
			var total := 0.0
			for frame_ms in sorted:
				total += frame_ms
			var count := maxi(1, sorted.size())
			_capture_session_screenshot("complete")
			_emit_event("custom_session_complete", {"state": {"benchmark": {
				"troops_seen": game.units_root.get_child_count(),
				"frames": sorted.size(),
				"avg_ms": total / count,
				"p95_ms": sorted[mini(sorted.size() - 1, int(count * 0.95))],
				"p99_ms": sorted[mini(sorted.size() - 1, int(count * 0.99))],
				"max_ms": sorted[sorted.size() - 1],
				"headless": DisplayServer.get_name() == "headless",
			}}})

## Both troops advance and fight. Each peer reports every animation it displayed,
## so a client that never sees a swing or a death fails.
func _drive_troop_animation(game: Node, automation: Dictionary) -> void:
	if Time.get_ticks_msec() >= _custom_automation_deadline_msec:
		_custom_automation_complete_sent = true
		_emit_event("failure", {"message": "Animations not all seen in %s" % _animation_stage, "seen": _animations_seen.keys()})
		return
	if not _custom_automation_command_sent:
		_custom_automation_command_sent = true
		if _role == ROLE_HOST:
			_start_troop_animation(game, automation)
		elif automation.has("client_auto_harvest"):
			# As the client's own click would, so the request has to reach the host.
			var chosen: Array = [int(automation["client_auto_harvest"])]
			game.troop_selection.select(chosen)
			game._on_role_toggle_requested("miner_auto_harvest", chosen, true)
	for unit in game.units_root.get_children():
		if unit.get("auto_harvest") == true:
			_note_animation("auto_harvest")
		var sprite: TroopSprite = unit.get_node("Sprite")
		if sprite.visible:
			var load := "loaded_" if sprite is MinerSprite and sprite.sheet == sprite.loaded_sheet else ""
			_note_animation("%s%s_%s" % [load, sprite.animation, "left" if sprite.flip_h else "right"])
	if game.get_node("DigEffects").get_sack_count() > 0:
		_note_animation("sack")
	if game.get_node("Remains").get_count() > 0:
		_note_animation("death")
	for puff in game.get_node("Smoke")._puffs:
		_smoke_seen[puff] = [roundi(puff.feet.x), roundi(puff.feet.y)]
	match _animation_stage:
		"watch":
			if not _has_seen_animations(automation["animations"]):
				return
			_animations_before_return = _animations_seen.keys()
			_smoke_before_return = _smoke_seen.values()
			_smoke_seen.clear()
			_animation_stage = "finale"
			if automation.get("reconnect", false):
				_animation_stage = "await_return"
				if _role == ROLE_CLIENT:
					# Late enough for the host to have seen everything too.
					await get_tree().create_timer(1.0).timeout
					NetworkManager.simulate_disconnect()
					NetworkManager.call_deferred("attempt_reconnect")
		"await_return":
			if _role == ROLE_HOST and not _animation_saw_drop:
				_animation_saw_drop = bool(game.get("_disconnect_suspended"))
				return
			if _role == ROLE_CLIENT and not _client_reconnect_succeeded:
				return
			if bool(game.get("_disconnect_suspended")) or get_tree().paused or game.units_root.get_child_count() == 0:
				return
			_animations_seen.clear()
			_animation_stage = "settle"
			# Time for anything that wrongly starts over to show up.
			await get_tree().create_timer(1.0).timeout
			_animation_stage = "finale"
			if _role == ROLE_HOST and automation.has("winner"):
				var winner := GameState.Team.LEFT if automation["winner"] == "left" else GameState.Team.RIGHT
				GameState.set_match_state(GameState.MatchPhase.FINISHED, winner)
		"finale":
			if not _has_seen_animations(automation.get("finale_animations", [])):
				return
			_custom_automation_complete_sent = true
			_animations_before_return.sort()
			var seen: Array = _animations_seen.keys()
			seen.sort()
			_emit_event("custom_session_complete", {"state": {"animations": _animations_before_return, "finale_animations": seen,
				"smoke": _smoke_before_return, "finale_smoke": _smoke_seen.values()}})
			_capture_session_screenshot("complete")

func _has_seen_animations(needed: Array) -> bool:
	return needed.all(func(animation_name: String) -> bool: return _animations_seen.has(animation_name))

## Host-only: sets off everything the scenario asks for.
func _start_troop_animation(game: Node, automation: Dictionary) -> void:
	for raw_tile in automation.get("ladders", []):
		game.territory_manager.place_ladder(Vector2i(raw_tile[0], raw_tile[1]))
	var targets: Dictionary = automation.get("move_to", {})
	var blows: Dictionary = automation.get("heavy_blows", {})
	var jobs: Dictionary = automation.get("jobs", {})
	for unit in game.units_root.get_children():
		var target: Array = targets.get(str(unit.unit_id), [])
		if target.is_empty() and jobs.has(str(unit.unit_id)):
			unit.issue_tactical_order(game.TacticalOrder.DEFEND)
		elif target.is_empty():
			unit.issue_tactical_order(game.TacticalOrder.ADVANCE)
		else:
			unit.issue_tactical_order(game.TacticalOrder.MOVE, Vector2i(target[0], target[1]))
		if blows.has(str(unit.unit_id)):
			unit.take_heavy_blow(1, float(blows[str(unit.unit_id)]))
	for side: String in automation.get("buy", []):
		var team := GameState.Team.LEFT if side == "left" else GameState.Team.RIGHT
		GameState.enqueue_spawn({"item_id": automation.get("buy_item", "troop_grunt"), "team": team})
	# Falls are short, so nothing else should be starting at the same time.
	await get_tree().create_timer(DIG_DELAY_SEC).timeout
	for raw_tile in automation.get("dig", []):
		game.territory_manager.apply_tile_damage(Vector2i(raw_tile[0], raw_tile[1]), 10000)
	for unit_id: String in jobs:
		var type := MinerJobs.Type.DIG if jobs[unit_id].has("dig") else MinerJobs.Type.HARVEST
		var tiles: Array[Vector2i] = []
		for raw_tile in jobs[unit_id].values()[0]:
			tiles.append(Vector2i(raw_tile[0], raw_tile[1]))
		var miner: Node = game.get_unit_by_id(int(unit_id))
		# Gold has to be found before anyone can ask for it or be stopped by it.
		game.territory_manager.reveal_ore_tiles_for_team(miner.team, game.territory_manager.get_gold_tiles().keys())
		if game.miner_jobs.assign_group([miner.unit_id], type, tiles, miner.team).is_empty():
			_emit_event("failure", {"message": "Miner %s was refused its job" % unit_id})

## The first troop harvests the scenario's ore and brings one load home. Then the
## client drops out, the host changes some ladders, and the client returns. Each
## peer reports what it saw, and the runner requires both reports to match.
func _drive_miner_ladders(game: Node, automation: Dictionary) -> void:
	if Time.get_ticks_msec() >= _custom_automation_deadline_msec:
		_custom_automation_complete_sent = true
		_emit_event("failure", {"message": "Ladder scenario stuck in %s" % _ladder_stage, "log": _ladder_log, "snapshot": game.get_test_snapshot()})
		return
	_custom_automation_command_sent = true
	var territory: TerritoryManager = game.territory_manager
	var miner: Node = game.get_unit_by_id(_session_configurator.get_troop_unit_ids(_session_config)[0])
	match _ladder_stage:
		"start":
			_ladder_stage = "await_deposit"
			if _role == ROLE_HOST:
				GameState._passive_income_timer.stop()
				var ore: Array[Vector2i] = []
				for raw_tile in _session_config["map"]["ore"]:
					ore.append(Vector2i(int(raw_tile[0]), int(raw_tile[1])))
				territory.reveal_ore_tiles_for_team(miner.team, ore)
				_ladder_target_money = GameState.get_money_for_peer(GameState.get_peer_id_for_team(miner.team)) + 20
				game.miner_jobs.assign_group([miner.unit_id], 2, ore, miner.team)
		"await_deposit":
			var deposited := false
			if _role == ROLE_HOST:
				deposited = GameState.get_money_for_peer(GameState.get_peer_id_for_team(miner.team)) >= _ladder_target_money
			else:
				var has_cargo := bool(miner.get_runtime_snapshot().get("cargo_full", false))
				_ladder_saw_cargo = _ladder_saw_cargo or has_cargo
				deposited = _ladder_saw_cargo and not has_cargo
			if not deposited:
				return
			miner.set_physics_process(false)
			_ladder_stage_msec = Time.get_ticks_msec() + 500
			_ladder_stage = "await_disconnect"
		"await_disconnect":
			if _role == ROLE_CLIENT:
				if Time.get_ticks_msec() < _ladder_stage_msec:
					return
				_ladder_log_before_drop = _ladder_log.duplicate()
				NetworkManager.simulate_disconnect()
				NetworkManager.call_deferred("attempt_reconnect")
			else:
				if not bool(game.get("_disconnect_suspended")):
					return
				_ladder_log_before_drop = _ladder_log.duplicate()
				for raw_tile in automation["ladders_while_away"]:
					territory.place_ladder(Vector2i(int(raw_tile[0]), int(raw_tile[1])))
				territory.remove_ladders([territory.get_ladder_tiles()[1]] as Array[Vector2i])
			_ladder_stage = "await_restore"
		"await_restore":
			if bool(game.get("_disconnect_suspended")) or get_tree().paused:
				return
			if _role == ROLE_CLIENT and not _client_reconnect_succeeded:
				return
			if _role == ROLE_HOST and (multiplayer.get_peers().is_empty() or int(game.get("_pending_restore_peer")) != 0):
				return
			_custom_automation_complete_sent = true
			var ladders := territory.get_ladder_tiles()
			ladders.sort()
			_emit_event("custom_session_complete", {"state": {
				"ladder_log": _ladder_log_before_drop,
				"ladders": _tile_array_for_json(ladders),
			}})
			_capture_session_screenshot("complete")

## Every troop goes to one tile. Once they have settled, the client drops out and
## returns. Each peer reports where it drew them before and after.
func _drive_troop_crowd(game: Node, automation: Dictionary) -> void:
	if Time.get_ticks_msec() >= _custom_automation_deadline_msec:
		_custom_automation_complete_sent = true
		_emit_event("failure", {"message": "Crowd scenario stuck in %s" % _crowd_stage, "snapshot": game.get_test_snapshot()})
		return
	_custom_automation_command_sent = true
	match _crowd_stage:
		"start":
			_crowd_stage = "await_crowd"
			if _role == ROLE_HOST:
				for unit in game.units_root.get_children():
					unit.issue_tactical_order(game.TacticalOrder.MOVE, Vector2i(automation["tile"][0], automation["tile"][1]))
		"await_crowd":
			if not _is_crowd_settled(game, automation):
				return
			_crowd_before_drop = _get_crowd_arrangement(game)
			_capture_session_screenshot("crowd")
			_crowd_settled_since_msec = 0
			_crowd_stage = "await_restore"
			if _role == ROLE_CLIENT:
				# Late enough for the host to have settled too.
				await get_tree().create_timer(1.0).timeout
				NetworkManager.simulate_disconnect()
				NetworkManager.call_deferred("attempt_reconnect")
		"await_restore":
			if _role == ROLE_HOST and not _crowd_saw_drop:
				_crowd_saw_drop = bool(game.get("_disconnect_suspended"))
				return
			if _role == ROLE_CLIENT and not _client_reconnect_succeeded:
				return
			if bool(game.get("_disconnect_suspended")) or get_tree().paused or not _is_crowd_settled(game, automation):
				return
			_custom_automation_complete_sent = true
			_emit_event("custom_session_complete", {"state": {
				"before_reconnect": _crowd_before_drop, "after_reconnect": _get_crowd_arrangement(game),
			}})
			_capture_session_screenshot("complete")

## True once nobody has moved for a second, for real or in the picture.
func _is_crowd_settled(game: Node, automation: Dictionary) -> bool:
	var units: Array = game.units_root.get_children()
	var goal_x: float = (float(automation["tile"][0]) + 0.5) * game.territory_manager.tile_size
	var settled := units.size() == (_session_config["troops"] as Array).size()
	for unit in units:
		settled = settled and unit.crowd_offset == unit._crowd_goal and absf(unit.position.x - goal_x) <= 8.0 \
			and unit.current_order == TACTICAL_ORDER_DEFEND
	if not settled:
		_crowd_settled_since_msec = 0
	elif _crowd_settled_since_msec == 0:
		_crowd_settled_since_msec = Time.get_ticks_msec()
	return settled and Time.get_ticks_msec() - _crowd_settled_since_msec >= 1000

func _get_crowd_arrangement(game: Node) -> Dictionary:
	var arrangement := {}
	for unit in game.units_root.get_children():
		var spot: Vector2 = unit.position + unit.get_drawn_crowd_offset()
		arrangement[str(unit.unit_id)] = [snappedf(spot.x, 0.1), snappedf(spot.y, 0.1), unit.z_index]
	return arrangement

func _note_animation(animation_name: String) -> void:
	if not _animations_seen.has(animation_name):
		_animations_seen[animation_name] = true
		_capture_session_screenshot(animation_name)

func _drive_hall_assault(game: Node) -> void:
	var left: Node = game.halls[GameState.Team.LEFT]
	var right: Node = game.halls[GameState.Team.RIGHT]
	if _session_player_count != 2 or Time.get_ticks_msec() >= _custom_automation_deadline_msec:
		_custom_automation_complete_sent = true
		_emit_event("failure", {"message": "Expected two Hall attacks", "snapshot": game.get_test_snapshot()})
		return
	# The client attacks first, so no hit can precede client scene readiness.
	if _role == ROLE_HOST and left.current_health == left.max_health:
		return
	var ids: Array = []
	for troop in game.units_root.get_children():
		if troop.team == GameState.local_team and troop.is_alive():
			ids.append(troop.unit_id)
	if not _custom_automation_command_sent:
		_custom_automation_command_sent = true
		game.issue_troop_order_for_units(ids, game.TacticalOrder.ADVANCE)
		return
	var target: Node = game.get_opposing_hall(GameState.local_team)
	if not _custom_automation_progress_observed and target.current_health < target.max_health:
		_custom_automation_progress_observed = true
		game.issue_troop_order_for_units(ids, game.TacticalOrder.DEFEND)
	if left.current_health == left.max_health or right.current_health == right.max_health:
		return
	for troop in game.units_root.get_children():
		if troop.current_order != TACTICAL_ORDER_DEFEND:
			return
	_custom_automation_complete_sent = true
	# Copied before the screenshot wait below, so later arrows can't differ.
	var arrow_log := _arrow_log.duplicate()
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		var path := _artifacts_dir.path_join("%s_%s.png" % [_run_id, _role])
		game.get_viewport().get_texture().get_image().save_png(path)
	_emit_event("custom_session_complete", {
		"state": {
			"hall_health": [left.current_health, right.current_health],
			"arrows": arrow_log,
		},
	})
	_capture_session_screenshot("complete")

func _issue_grouped_mining_command(
	game: Node,
	unit_ids: Array[int],
	tiles: Array[Vector2i]
) -> bool:
	game.troop_selection.select(unit_ids)
	if game.troop_selection.get_active_ids() != unit_ids:
		return false
	game.call("_on_role_action_requested", "miner_dig", unit_ids)
	for tile in tiles:
		if not bool(game.mining_selection.toggle_dig(tile)):
			return false
	game.call("confirm_mining_selection")
	_emit_event("custom_session_command_issued", {
		"unit_ids": unit_ids,
		"tiles": _tile_array_for_json(tiles),
	})
	return true

func _has_expected_grouped_mining_assignment(
	game: Node,
	unit_ids: Array[int],
	tiles: Array[Vector2i]
) -> bool:
	var expected: Dictionary = {}
	for tile in tiles:
		expected[tile] = true
	var assigned: Dictionary = {}
	for unit_id in unit_ids:
		var unit := game.call("get_unit_by_id", unit_id) as Node
		if unit == null or not unit.has_method("get_miner_job"):
			return false
		var job: Dictionary = unit.call("get_miner_job")
		if int(job.get("job_type", MINER_JOB_IDLE)) != MINER_JOB_DIG:
			return false
		var unit_tiles: Array = job.get("dig_tiles", [])
		if unit_tiles.is_empty():
			return false
		for raw_tile in unit_tiles:
			var tile: Vector2i = raw_tile
			if not expected.has(tile) or assigned.has(tile):
				return false
			assigned[tile] = true
	return assigned.size() == expected.size()

func _has_grouped_mining_progress(
	game: Node,
	unit_ids: Array[int],
	tiles: Array[Vector2i]
) -> bool:
	var territory := game.get_node_or_null("TerritoryManager") as TerritoryManager
	if territory == null:
		return false
	var destroyed_count := 0
	for tile in tiles:
		if not territory.is_mineable_terrain_tile(tile):
			destroyed_count += 1
	if destroyed_count <= 0 or destroyed_count >= tiles.size():
		return false
	for unit_id in unit_ids:
		var unit := game.call("get_unit_by_id", unit_id) as Node
		if unit == null:
			continue
		if int(unit.get("current_status")) in [
			TROOP_STATUS_MINING,
			TROOP_STATUS_MOVING_TO_DIG_SITE,
		]:
			return true
	return false

func _has_completed_grouped_mining(
	game: Node,
	unit_ids: Array[int],
	tiles: Array[Vector2i]
) -> bool:
	var territory := game.get_node_or_null("TerritoryManager") as TerritoryManager
	if territory == null:
		return false
	for tile in tiles:
		if territory.is_mineable_terrain_tile(tile):
			return false
	for unit_id in unit_ids:
		var unit := game.call("get_unit_by_id", unit_id) as Node2D
		if unit == null or not unit.has_method("get_miner_job"):
			return false
		var job: Dictionary = unit.call("get_miner_job")
		if int(job.get("job_type", -1)) != MINER_JOB_IDLE:
			return false
		if int(unit.get("current_order")) != TACTICAL_ORDER_DEFEND:
			return false
		if int(unit.get("current_status")) != TROOP_STATUS_DEFENDING:
			return false
		var stand_tile := territory.get_standable_tile_for_world_position(unit.position)
		if unit.get("defense_anchor_tile") != stand_tile:
			return false
	return true

func _capture_grouped_mining_state(
	game: Node,
	unit_ids: Array[int],
	tiles: Array[Vector2i]
) -> Dictionary:
	var territory := game.get_node_or_null("TerritoryManager") as TerritoryManager
	var unit_states: Array[Dictionary] = []
	var destroyed_count := 0
	for tile in tiles:
		if not territory.is_mineable_terrain_tile(tile):
			destroyed_count += 1
	for unit_id in unit_ids:
		var unit := game.call("get_unit_by_id", unit_id) as Node2D
		if unit == null:
			continue
		var job: Dictionary = unit.call("get_miner_job")
		unit_states.append({
			"unit_id": unit_id,
			"job_type": int(job.get("job_type", -1)),
			"dig_tiles": _tile_array_for_json(job.get("dig_tiles", [])),
			"current_order": int(unit.get("current_order")),
			"current_status": int(unit.get("current_status")),
			"defense_anchor": _tile_for_json(unit.get("defense_anchor_tile")),
			"stand_tile": _tile_for_json(
				territory.get_standable_tile_for_world_position(unit.position)
			),
		})
	return {
		"unit_states": unit_states,
		"target_tiles": _tile_array_for_json(tiles),
		"target_tiles_destroyed": destroyed_count == tiles.size(),
		"target_tiles_destroyed_count": destroyed_count,
	}

func _set_units_physics_processing(game: Node, unit_ids: Array[int], enabled: bool) -> void:
	for unit_id in unit_ids:
		var unit := game.call("get_unit_by_id", unit_id) as Node
		if unit != null:
			unit.set_physics_process(enabled)

func _fail_custom_automation(message: String) -> void:
	_custom_automation_complete_sent = true
	var payload := {
		"message": message,
		"snapshot": _capture_scene_snapshot(),
	}
	if _current_game != null and is_instance_valid(_current_game):
		var unit_ids := _session_configurator.get_automation_unit_ids(_session_config)
		var tiles := _session_configurator.get_automation_tiles(_session_config)
		payload["state"] = _capture_grouped_mining_state(_current_game, unit_ids, tiles)
	_emit_event("failure", payload)

func _tile_array_for_json(raw_tiles: Variant) -> Array[Array]:
	var result: Array[Array] = []
	for raw_tile in raw_tiles:
		result.append(_tile_for_json(raw_tile))
	return result

func _tile_for_json(raw_tile: Variant) -> Array:
	var tile: Vector2i = raw_tile
	return [tile.x, tile.y]

func _game_has_units(game: Node, unit_ids: Array[int]) -> bool:
	for unit_id in unit_ids:
		if game.call("get_unit_by_id", unit_id) == null:
			return false
	return true

func _connect_runtime_signals() -> void:
	NetworkManager.connection_failed.connect(func() -> void: _emit_event("connection_rejected"))
	NetworkManager.connected_to_server.connect(_on_connected_to_server)
	NetworkManager.local_disconnected.connect(_on_local_disconnected)
	NetworkManager.reconnect_attempted.connect(_on_reconnect_attempted)
	NetworkManager.reconnect_succeeded.connect(_on_reconnect_succeeded)
	GameState.peer_disconnected_graceful.connect(_on_peer_disconnected_graceful)
	GameState.peer_reconnected.connect(_on_peer_reconnected)

func _on_connected_to_server() -> void:
	_emit_event("connected", {
		"scene": GameState.current_scene,
		"peer_id": _safe_peer_id(),
	})

func _on_local_disconnected() -> void:
	call_deferred("_handle_local_disconnected_deferred")

func _on_reconnect_attempted() -> void:
	_emit_event("reconnect_started", {
		"scene": GameState.current_scene,
		"peer_id": _safe_peer_id(),
	})

func _on_reconnect_succeeded() -> void:
	call_deferred("_handle_reconnect_succeeded_deferred")

func _on_peer_disconnected_graceful(peer_id: int) -> void:
	if _role != ROLE_HOST:
		return
	call_deferred("_handle_peer_disconnected_deferred", peer_id)

func _on_peer_reconnected(peer_id: int) -> void:
	if _role != ROLE_HOST:
		return
	call_deferred("_handle_peer_reconnected_deferred", peer_id)

func _handle_local_disconnected_deferred() -> void:
	_emit_event("disconnected", {
		"reason": "local_disconnected",
		"snapshot": _capture_scene_snapshot(),
	})
	if _scenario != SCENARIO_CUSTOM_SESSION and _role == ROLE_CLIENT and not _client_reconnect_started:
		_client_reconnect_started = true
		NetworkManager.attempt_reconnect()

func _handle_reconnect_succeeded_deferred() -> void:
	_client_reconnect_succeeded = true
	_post_reconnect_deadline_msec = Time.get_ticks_msec() + POST_RECONNECT_DEADLINE_MSEC
	_emit_event("reconnect_succeeded", {
		"scene": GameState.current_scene,
		"peer_id": _safe_peer_id(),
		"snapshot": _capture_scene_snapshot(),
	})
	if _scenario == SCENARIO_LOBBY_RECONNECT:
		_client_lobby_complete_deadline_msec = Time.get_ticks_msec() + POST_RECONNECT_DEADLINE_MSEC

func _handle_peer_disconnected_deferred(peer_id: int) -> void:
	_emit_event("disconnected", {
		"reason": "peer_disconnected",
		"peer_id": peer_id,
		"snapshot": _capture_scene_snapshot(),
	})

func _handle_peer_reconnected_deferred(peer_id: int) -> void:
	var scene := get_tree().current_scene
	while is_instance_valid(scene) and scene.get("_disconnect_suspended") == true:
		await get_tree().process_frame
	_emit_event("snapshot", {
		"stage": "post_reconnect",
		"peer_id": peer_id,
		"snapshot": _capture_scene_snapshot(),
	})
	if not _host_complete_sent:
		_host_complete_sent = true
		_emit_event("complete", {
			"role": _role,
			"snapshot": _capture_scene_snapshot(),
		})

func _on_game_test_unit_spawned(unit_id: int) -> void:
	_spawned_unit_id = unit_id
	_emit_event("spawn_confirmed", {
		"unit_id": unit_id,
		"snapshot": _capture_scene_snapshot(),
	})

func _drive_client_game_scenario() -> void:
	if GameState.current_scene != SCENE_GAME:
		return
	var snapshot := _capture_scene_snapshot()
	if not _client_pre_disconnect_snapshot_sent:
		var unit_ids: Array = snapshot.get("visible_unit_ids", [])
		var has_replicated_unit := false
		for unit_id in unit_ids:
			if int(unit_id) > 0:
				has_replicated_unit = true
				break
		if not has_replicated_unit:
			return
		_client_pre_disconnect_snapshot_sent = true
		_emit_event("snapshot", {
			"stage": "pre_disconnect",
			"snapshot": snapshot,
		})
		if not _client_disconnect_triggered:
			_client_disconnect_triggered = true
			NetworkManager.simulate_disconnect()
		return
	if not _client_reconnect_succeeded:
		return
	var post_unit_ids: Array = snapshot.get("visible_unit_ids", [])
	if not post_unit_ids.is_empty() and not bool(snapshot.get("paused", true)):
		_emit_client_complete(snapshot)
		return
	if _post_reconnect_deadline_msec > 0 and Time.get_ticks_msec() >= _post_reconnect_deadline_msec:
		_emit_event("failure", {
			"message": "Timed out waiting for replicated unit after reconnect",
			"snapshot": snapshot,
		})
		_emit_client_complete(snapshot)

func _drive_client_lobby_scenario() -> void:
	if GameState.current_scene != SCENE_LOBBY:
		return
	var scene := get_tree().get_current_scene()
	if scene == null or not scene.has_method("get_player_count"):
		return
	var snapshot := _capture_scene_snapshot()
	if not _client_pre_disconnect_snapshot_sent:
		if int(scene.call("get_player_count")) < 2:
			return
		_client_pre_disconnect_snapshot_sent = true
		_emit_event("snapshot", {
			"stage": "pre_disconnect",
			"snapshot": snapshot,
		})
		if not _client_disconnect_triggered:
			_client_disconnect_triggered = true
			NetworkManager.simulate_disconnect()
		return
	if not _client_reconnect_succeeded:
		return
	if snapshot.get("scene", "") == SCENE_LOBBY and not bool(snapshot.get("disconnect_overlay_visible", true)):
		_emit_client_complete(snapshot)
		return
	if _client_lobby_complete_deadline_msec > 0 and Time.get_ticks_msec() >= _client_lobby_complete_deadline_msec:
		_emit_event("failure", {
			"message": "Timed out waiting for lobby restore after reconnect",
			"snapshot": snapshot,
		})
		_emit_client_complete(snapshot)

func _emit_client_complete(snapshot: Dictionary) -> void:
	if _client_complete_sent:
		return
	_client_complete_sent = true
	_emit_event("snapshot", {
		"stage": "post_reconnect",
		"snapshot": snapshot,
	})
	_emit_event("complete", {
		"role": _role,
		"snapshot": snapshot,
	})

func _capture_scene_snapshot() -> Dictionary:
	var scene := get_tree().get_current_scene()
	if scene != null and scene.has_method("get_test_snapshot"):
		return scene.call("get_test_snapshot")
	return {
		"scene": GameState.current_scene,
		"peer_id": _safe_peer_id(),
		"is_server": multiplayer.is_server(),
		"local_team": GameState.local_team,
		"local_money": GameState.local_money,
		"map_width": GameState.map_width,
		"map_height": GameState.map_height,
		"map_seed": GameState.map_seed,
		"paused": get_tree().paused,
		"disconnect_overlay_visible": false,
		"disconnect_overlay_message": "",
		"visible_unit_ids": [],
	}

func _get_lobby_player_count(lobby: Control) -> int:
	if lobby.has_method("get_player_count"):
		return int(lobby.call("get_player_count"))
	return 1

func _open_event_file() -> bool:
	_event_path = _build_event_path()
	var dir_path := _event_path.get_base_dir()
	var dir_result := DirAccess.make_dir_recursive_absolute(dir_path)
	if dir_result != OK and dir_result != ERR_ALREADY_EXISTS:
		return false
	_event_file = FileAccess.open(_event_path, FileAccess.WRITE)
	return _event_file != null

func _build_event_path() -> String:
	var base := _artifacts_dir
	if base.begins_with("user://"):
		base = ProjectSettings.globalize_path(base)
	return "%s/%s_%s.events.jsonl" % [base, _run_id, _role]

func _emit_event(event_name: String, payload: Dictionary = {}) -> void:
	if payload.get("snapshot") is Dictionary:
		var snapshot: Dictionary = payload["snapshot"].duplicate()
		var fog: Dictionary = snapshot.get("revealed_fog_snapshot", {}).duplicate(true)
		for team in fog:
			if fog[team] is Dictionary and fog[team].get("data") is PackedByteArray:
				var data: PackedByteArray = fog[team]["data"]
				fog[team]["data"] = data.hex_encode().sha256_text()
		snapshot["revealed_fog_snapshot"] = fog
		payload = payload.duplicate()
		payload["snapshot"] = snapshot
	if _event_file == null:
		return
	var event := {
		"timestamp_msec": Time.get_ticks_msec(),
		"event": event_name,
		"role": _role,
	}
	for key in payload.keys():
		event[key] = payload[key]
	_event_file.store_line(JSON.stringify(event))
	_event_file.flush()

func _parse_args(args: PackedStringArray) -> Dictionary:
	var parsed := {}
	var index := 0
	while index < args.size():
		var token := args[index]
		if not token.begins_with("--test-"):
			index += 1
			continue
		var key := token.trim_prefix("--")
		if index + 1 < args.size() and not args[index + 1].begins_with("--"):
			parsed[key] = args[index + 1]
			index += 2
		else:
			parsed[key] = true
			index += 1
	return parsed

func _safe_peer_id() -> int:
	if multiplayer.multiplayer_peer == null:
		return 0
	return multiplayer.get_unique_id()
