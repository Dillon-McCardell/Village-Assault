class_name TestSessionConfigurator
extends RefCounted

const VALID_TEAMS: Array[String] = ["left", "right"]

var errors: PackedStringArray = []

func load_scenario(path: String) -> Dictionary:
	errors.clear()
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		errors.append("Unable to open scenario: %s" % path)
		return {}
	var parser := JSON.new()
	var parse_result := parser.parse(file.get_as_text())
	if parse_result != OK:
		errors.append(
			"Invalid JSON at line %d: %s" % [parser.get_error_line(), parser.get_error_message()]
		)
		return {}
	if not parser.data is Dictionary:
		errors.append("Scenario root must be a JSON object")
		return {}
	var scenario: Dictionary = parser.data
	errors = validate_scenario(scenario)
	return scenario if errors.is_empty() else {}

func validate_scenario(scenario: Dictionary) -> PackedStringArray:
	var validation_errors := PackedStringArray()
	var map_value: Variant = scenario.get("map", null)
	if not map_value is Dictionary:
		validation_errors.append("map must be an object")
		return validation_errors
	var map_config: Dictionary = map_value
	var width := int(map_config.get("width", GameState.DEFAULT_MAP_WIDTH))
	var height := int(map_config.get("height", GameState.DEFAULT_MAP_HEIGHT))
	if width <= 0:
		validation_errors.append("map.width must be greater than zero")
	if height <= 1:
		validation_errors.append("map.height must be greater than one")
	_validate_surface(map_config, width, height, validation_errors)
	_validate_edit_group(map_config.get("carve", {}), "map.carve", width, height, validation_errors)
	_validate_edit_group(map_config.get("fill", {}), "map.fill", width, height, validation_errors)
	_validate_point_list(map_config.get("ore", []), "map.ore", width, height, validation_errors)
	_validate_explored(map_config.get("explored", []), width, height, validation_errors)
	_validate_troops(scenario.get("troops", []), width, height, validation_errors)
	_validate_camera(scenario.get("camera", {}), width, height, validation_errors)
	_validate_automation(scenario, width, height, validation_errors)
	return validation_errors

func get_world_settings(scenario: Dictionary) -> Dictionary:
	var map_config: Dictionary = scenario.get("map", {})
	return {
		"width": int(map_config.get("width", GameState.DEFAULT_MAP_WIDTH)),
		"height": int(map_config.get("height", GameState.DEFAULT_MAP_HEIGHT)),
		"seed": int(map_config.get("seed", GameState.DEFAULT_MAP_SEED)),
	}

func apply_terrain(game: Node, scenario: Dictionary) -> bool:
	var territory := game.get_node_or_null("TerritoryManager") as TerritoryManager
	if territory == null:
		errors = PackedStringArray(["Game scene has no TerritoryManager"])
		return false
	var map_config: Dictionary = scenario.get("map", {})
	var surface_heights := _build_surface_heights(map_config, territory.grid_width)
	var carved_tiles := _collect_edit_tiles(map_config.get("carve", {}), territory)
	var filled_tiles := _collect_edit_tiles(map_config.get("fill", {}), territory)
	if not territory.apply_test_terrain_layout(surface_heights, carved_tiles, filled_tiles):
		return false
	for raw_tile in map_config.get("ore", []):
		territory.place_test_ore(_vector2i_from_array(raw_tile))
	_apply_explored_fog(map_config.get("explored", []), territory)
	return true

## Pre-explores fog for a team so scenarios can model already-discovered
## terrain. Each entry pairs a team with the carve/fill edit-group format.
func _apply_explored_fog(raw_entries: Variant, territory: TerritoryManager) -> void:
	if not raw_entries is Array:
		return
	for raw_entry in raw_entries:
		if not raw_entry is Dictionary:
			continue
		var entry: Dictionary = raw_entry
		var team := _team_from_string(String(entry.get("team", "")))
		var tiles := _collect_edit_tiles(entry, territory)
		territory.fog.apply_revealed_fog_tiles_for_team(team, tiles)

func spawn_troops(game: Node, scenario: Dictionary) -> Array[int]:
	var spawned_ids: Array[int] = []
	var territory := game.get_node_or_null("TerritoryManager") as TerritoryManager
	if territory == null:
		return spawned_ids
	var unit_ids := get_troop_unit_ids(scenario)
	var troops: Array = scenario.get("troops", [])
	for index in range(troops.size()):
		var raw_troop: Variant = troops[index]
		var troop: Dictionary = raw_troop
		var item_id := String(troop.get("type", ""))
		var unit_id := unit_ids[index]
		var team := _team_from_string(String(troop.get("team", "")))
		var tile := _vector2i_from_array(troop.get("tile", []))
		var spawn_payload: Dictionary = game.call("get_troop_spawn_payload", item_id)
		var payload_overrides: Dictionary = troop.get("spawn_payload", {})
		spawn_payload.merge(payload_overrides, true)
		var initial_position := territory.troop_stand_tile_to_world_position(tile, 1)
		game.call("spawn_unit", initial_position, team, item_id, unit_id, spawn_payload)
		var unit := game.call("get_unit_by_id", unit_id) as Node2D
		if unit == null:
			continue
		var width_tiles := maxi(1, int(unit.get("_troop_occupancy_width_tiles")))
		unit.position = territory.troop_stand_tile_to_world_position(tile, width_tiles)
		if bool(troop.get("frozen", false)):
			unit.set_physics_process(false)
			unit.set_meta("test_session_frozen", true)
		spawned_ids.append(unit_id)
	return spawned_ids

func get_troop_unit_ids(scenario: Dictionary) -> Array[int]:
	var result: Array[int] = []
	var reserved_ids: Dictionary = {}
	var troops: Array = scenario.get("troops", [])
	for raw_troop in troops:
		var troop: Dictionary = raw_troop
		if troop.has("unit_id"):
			reserved_ids[int(troop["unit_id"])] = true
	var next_automatic_id := 10001
	for raw_troop in troops:
		var troop: Dictionary = raw_troop
		if troop.has("unit_id"):
			result.append(int(troop["unit_id"]))
			continue
		while reserved_ids.has(next_automatic_id):
			next_automatic_id += 1
		result.append(next_automatic_id)
		reserved_ids[next_automatic_id] = true
		next_automatic_id += 1
	return result

func get_automation_unit_ids(scenario: Dictionary) -> Array[int]:
	var result: Array[int] = []
	var automation: Dictionary = scenario.get("automation", {})
	for raw_unit_id in automation.get("unit_ids", []):
		result.append(int(raw_unit_id))
	return result

func get_automation_tiles(scenario: Dictionary) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	var automation: Dictionary = scenario.get("automation", {})
	for raw_tile in automation.get("tiles", []):
		result.append(_vector2i_from_array(raw_tile))
	return result

func apply_camera(game: Node, scenario: Dictionary, role: String) -> void:
	var camera := game.get_node_or_null("Camera2D") as Camera2D
	var territory := game.get_node_or_null("TerritoryManager") as TerritoryManager
	if camera == null or territory == null:
		return
	var camera_root: Dictionary = scenario.get("camera", {})
	var camera_config: Dictionary = camera_root.get("default", {})
	if camera_root.get(role) is Dictionary:
		camera_config = camera_config.duplicate(true)
		camera_config.merge(camera_root.get(role), true)
	if camera_config.has("tile"):
		camera.position = territory.tile_to_world_center(_vector2i_from_array(camera_config["tile"]))
	if camera_config.has("zoom"):
		var zoom_value := float(camera_config["zoom"])
		camera.zoom = Vector2(zoom_value, zoom_value)
	if game.has_method("_update_camera_limits"):
		game.call("_update_camera_limits")

func _validate_surface(
	map_config: Dictionary,
	width: int,
	height: int,
	validation_errors: PackedStringArray
) -> void:
	if map_config.has("surface_y") and map_config.has("surface_heights"):
		validation_errors.append("map may define surface_y or surface_heights, but not both")
	if map_config.has("surface_y"):
		var surface_y := int(map_config["surface_y"])
		if surface_y < 0 or surface_y >= height:
			validation_errors.append("map.surface_y must be inside the map")
	if not map_config.has("surface_heights"):
		return
	var heights: Variant = map_config["surface_heights"]
	if not heights is Array:
		validation_errors.append("map.surface_heights must be an array")
		return
	if heights.size() != width:
		validation_errors.append("map.surface_heights must contain exactly map.width entries")
	for index in range(heights.size()):
		var surface_y := int(heights[index])
		if surface_y < 0 or surface_y >= height:
			validation_errors.append("map.surface_heights[%d] must be inside the map" % index)

func _validate_explored(
	raw_entries: Variant,
	width: int,
	height: int,
	validation_errors: PackedStringArray
) -> void:
	if not raw_entries is Array:
		validation_errors.append("map.explored must be an array")
		return
	var entries: Array = raw_entries
	for index in range(entries.size()):
		var path := "map.explored[%d]" % index
		var raw_entry: Variant = entries[index]
		if not raw_entry is Dictionary:
			validation_errors.append("%s must be an object" % path)
			continue
		var entry: Dictionary = raw_entry
		if String(entry.get("team", "")).to_lower() not in VALID_TEAMS:
			validation_errors.append("%s.team must be one of %s" % [path, str(VALID_TEAMS)])
		_validate_edit_group(entry, path, width, height, validation_errors)

func _validate_edit_group(
	raw_group: Variant,
	path: String,
	width: int,
	height: int,
	validation_errors: PackedStringArray
) -> void:
	if not raw_group is Dictionary:
		validation_errors.append("%s must be an object" % path)
		return
	var group: Dictionary = raw_group
	_validate_point_list(group.get("tiles", []), "%s.tiles" % path, width, height, validation_errors)
	var rects: Variant = group.get("rects", [])
	if not rects is Array:
		validation_errors.append("%s.rects must be an array" % path)
	else:
		for index in range(rects.size()):
			var rect: Variant = rects[index]
			if not rect is Dictionary:
				validation_errors.append("%s.rects[%d] must be an object" % [path, index])
				continue
			_validate_point(
				rect.get("position", []),
				"%s.rects[%d].position" % [path, index],
				width,
				height,
				validation_errors
			)
			var size: Variant = rect.get("size", [])
			if not _is_number_pair(size) or int(size[0]) <= 0 or int(size[1]) <= 0:
				validation_errors.append("%s.rects[%d].size must contain two positive integers" % [path, index])
			elif _is_number_pair(rect.get("position", [])):
				var position := _vector2i_from_array(rect["position"])
				if position.x + int(size[0]) > width or position.y + int(size[1]) > height:
					validation_errors.append("%s.rects[%d] must fit inside the map" % [path, index])
	var lines: Variant = group.get("lines", [])
	if not lines is Array:
		validation_errors.append("%s.lines must be an array" % path)
	else:
		for index in range(lines.size()):
			var line: Variant = lines[index]
			if not line is Dictionary:
				validation_errors.append("%s.lines[%d] must be an object" % [path, index])
				continue
			_validate_point(
				line.get("from", []),
				"%s.lines[%d].from" % [path, index],
				width,
				height,
				validation_errors
			)
			_validate_point(
				line.get("to", []),
				"%s.lines[%d].to" % [path, index],
				width,
				height,
				validation_errors
			)
			if int(line.get("thickness", 1)) <= 0:
				validation_errors.append("%s.lines[%d].thickness must be positive" % [path, index])

func _validate_troops(
	raw_troops: Variant,
	width: int,
	height: int,
	validation_errors: PackedStringArray
) -> void:
	if not raw_troops is Array:
		validation_errors.append("troops must be an array")
		return
	var unit_ids: Dictionary = {}
	for index in range(raw_troops.size()):
		var raw_troop: Variant = raw_troops[index]
		if not raw_troop is Dictionary:
			validation_errors.append("troops[%d] must be an object" % index)
			continue
		var troop: Dictionary = raw_troop
		if String(troop.get("type", "")) not in TroopCatalog.get_ids():
			validation_errors.append("troops[%d].type is not a supported troop" % index)
		if String(troop.get("team", "")).to_lower() not in VALID_TEAMS:
			validation_errors.append("troops[%d].team must be left or right" % index)
		_validate_point(
			troop.get("tile", []),
			"troops[%d].tile" % index,
			width,
			height,
			validation_errors
		)
		if troop.has("unit_id"):
			var unit_id := int(troop["unit_id"])
			if unit_id <= 0:
				validation_errors.append("troops[%d].unit_id must be positive" % index)
			elif unit_ids.has(unit_id):
				validation_errors.append("troops[%d].unit_id duplicates %d" % [index, unit_id])
			unit_ids[unit_id] = true
		if troop.has("spawn_payload") and not troop["spawn_payload"] is Dictionary:
			validation_errors.append("troops[%d].spawn_payload must be an object" % index)

func _validate_camera(
	raw_camera: Variant,
	width: int,
	height: int,
	validation_errors: PackedStringArray
) -> void:
	if not raw_camera is Dictionary:
		validation_errors.append("camera must be an object")
		return
	var camera_root: Dictionary = raw_camera
	for role in ["default", "host", "client"]:
		if not camera_root.has(role):
			continue
		var raw_config: Variant = camera_root[role]
		if not raw_config is Dictionary:
			validation_errors.append("camera.%s must be an object" % role)
			continue
		var config: Dictionary = raw_config
		if config.has("tile"):
			_validate_point(config["tile"], "camera.%s.tile" % role, width, height, validation_errors)
		if config.has("zoom") and float(config["zoom"]) <= 0.0:
			validation_errors.append("camera.%s.zoom must be positive" % role)

func _validate_automation(
	scenario: Dictionary,
	width: int,
	height: int,
	validation_errors: PackedStringArray
) -> void:
	if not scenario.has("automation"):
		return
	var raw_automation: Variant = scenario.get("automation")
	if not raw_automation is Dictionary:
		validation_errors.append("automation must be an object")
		return
	var automation: Dictionary = raw_automation
	if float(automation.get("timeout_sec", 15.0)) <= 0.0:
		validation_errors.append("automation.timeout_sec must be positive")
	if automation.get("type") == "hall_assault":
		if not _is_number_pair(automation.get("expected_health")):
			validation_errors.append("automation.expected_health must contain both Hall HP values")
		if int(automation.get("expected_arrows", 0)) < 0:
			validation_errors.append("automation.expected_arrows must not be negative")
		return
	if automation.get("type") == "troop_animation":
		var animations: Variant = automation.get("animations")
		if not animations is Array or animations.is_empty():
			validation_errors.append("troop_animation needs the animations each peer must show")
		if automation.has("ladders"):
			_validate_point_list(automation["ladders"], "automation.ladders", width, height, validation_errors)
		if automation.has("dig"):
			_validate_point_list(automation["dig"], "automation.dig", width, height, validation_errors)
		for unit_id: String in automation.get("jobs", {}):
			var job: Dictionary = automation["jobs"][unit_id]
			if job.keys() != ["dig"] and job.keys() != ["harvest"]:
				validation_errors.append("automation.jobs must give each Miner either dig or harvest")
				continue
			_validate_point_list(job.values()[0], "automation.jobs", width, height, validation_errors)
		for side: Variant in automation.get("buy", []) + ([automation["winner"]] if automation.has("winner") else []):
			if side not in ["left", "right"]:
				validation_errors.append("troop_animation buy and winner must name left or right")
		return
	if automation.get("type") == "troop_crowd":
		if not _is_number_pair(automation.get("tile")):
			validation_errors.append("troop_crowd needs the tile everyone goes to")
		return
	if automation.get("type") == "miner_ladders":
		if get_troop_unit_ids(scenario).is_empty():
			validation_errors.append("miner_ladders needs a miner as its first troop")
		if (scenario["map"] as Dictionary).get("ore", []).is_empty():
			validation_errors.append("miner_ladders needs map.ore")
		_validate_point_list(automation.get("ladders_while_away"), "automation.ladders_while_away", width, height, validation_errors)
		return
	if automation.get("type") == "army_benchmark":
		if int(automation.get("per_side", 100)) <= 0:
			validation_errors.append("automation.per_side must be positive")
		if float(automation.get("duration_sec", 15.0)) <= 0.0:
			validation_errors.append("automation.duration_sec must be positive")
		if float(automation.get("warmup_sec", 3.0)) < 0.0:
			validation_errors.append("automation.warmup_sec must not be negative")
		for key in ["max_p99_ms", "max_avg_ms"]:
			if automation.has(key) and float(automation[key]) <= 0.0:
				validation_errors.append("automation.%s must be positive" % key)
		return
	if automation.get("type") == "match_lifecycle":
		for key in ["pre_disconnect_damage", "disconnected_damage"]:
			if automation.has(key) and int(automation[key]) <= 0:
				validation_errors.append("automation.%s must be positive" % key)
		return
	if String(automation.get("type", "")) != "grouped_mining":
		validation_errors.append(
			"automation.type must be grouped_mining, hall_assault, troop_animation, miner_ladders, troop_crowd, match_lifecycle or army_benchmark"
		)
	var command_role := String(automation.get("command_role", ""))
	if command_role not in ["host", "client"]:
		validation_errors.append("automation.command_role must be host or client")
	if String(automation.get("job", "")) != "dig":
		validation_errors.append("automation.job must be dig")
	var raw_unit_ids: Variant = automation.get("unit_ids", [])
	if not raw_unit_ids is Array or raw_unit_ids.is_empty():
		validation_errors.append("automation.unit_ids must be a non-empty array")
	else:
		var troop_ids := get_troop_unit_ids(scenario)
		var troops: Array = scenario.get("troops", [])
		var selected_ids: Dictionary = {}
		for raw_unit_id in raw_unit_ids:
			var unit_id := int(raw_unit_id)
			if selected_ids.has(unit_id):
				validation_errors.append("automation.unit_ids duplicates %d" % unit_id)
			selected_ids[unit_id] = true
			var troop_index := troop_ids.find(unit_id)
			if troop_index == -1:
				validation_errors.append("automation.unit_ids references unknown unit %d" % unit_id)
				continue
			var troop: Dictionary = troops[troop_index]
			if String(troop.get("type", "")) != "troop_miner":
				validation_errors.append("automation unit %d must be a troop_miner" % unit_id)
			var expected_team := "left" if command_role == "host" else "right"
			if command_role in ["host", "client"] \
				and String(troop.get("team", "")).to_lower() != expected_team:
				validation_errors.append(
					"automation unit %d must belong to the %s team" % [unit_id, expected_team]
				)
	var raw_tiles: Variant = automation.get("tiles", [])
	if not raw_tiles is Array or raw_tiles.is_empty():
		validation_errors.append("automation.tiles must be a non-empty array")
	else:
		_validate_point_list(raw_tiles, "automation.tiles", width, height, validation_errors)

func _validate_point_list(
	raw_points: Variant,
	path: String,
	width: int,
	height: int,
	validation_errors: PackedStringArray
) -> void:
	if not raw_points is Array:
		validation_errors.append("%s must be an array" % path)
		return
	for index in range(raw_points.size()):
		_validate_point(raw_points[index], "%s[%d]" % [path, index], width, height, validation_errors)

func _validate_point(
	raw_point: Variant,
	path: String,
	width: int,
	height: int,
	validation_errors: PackedStringArray
) -> void:
	if not _is_number_pair(raw_point):
		validation_errors.append("%s must contain two integers" % path)
		return
	var point := _vector2i_from_array(raw_point)
	if point.x < 0 or point.y < 0 or point.x >= width or point.y >= height:
		validation_errors.append("%s must be inside the map" % path)

func _build_surface_heights(map_config: Dictionary, width: int) -> Array[int]:
	var heights: Array[int] = []
	if map_config.has("surface_y"):
		heights.resize(width)
		heights.fill(int(map_config["surface_y"]))
	elif map_config.has("surface_heights"):
		for raw_height in map_config["surface_heights"]:
			heights.append(int(raw_height))
	return heights

func _collect_edit_tiles(raw_group: Variant, territory: TerritoryManager) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	var seen: Dictionary = {}
	if not raw_group is Dictionary:
		return result
	var group: Dictionary = raw_group
	for raw_tile in group.get("tiles", []):
		_append_tile_if_valid(_vector2i_from_array(raw_tile), territory, seen, result)
	for raw_rect in group.get("rects", []):
		var rect: Dictionary = raw_rect
		var position := _vector2i_from_array(rect.get("position", []))
		var size := _vector2i_from_array(rect.get("size", []))
		for y in range(position.y, position.y + size.y):
			for x in range(position.x, position.x + size.x):
				_append_tile_if_valid(Vector2i(x, y), territory, seen, result)
	for raw_line in group.get("lines", []):
		var line: Dictionary = raw_line
		var from := _vector2i_from_array(line.get("from", []))
		var to := _vector2i_from_array(line.get("to", []))
		var thickness := int(line.get("thickness", 1))
		var steps := maxi(absi(to.x - from.x), absi(to.y - from.y))
		for step in range(steps + 1):
			var ratio := float(step) / float(steps) if steps > 0 else 0.0
			var center := Vector2i(roundi(lerpf(from.x, to.x, ratio)), roundi(lerpf(from.y, to.y, ratio)))
			var start_offset := -int(floor((thickness - 1) / 2.0))
			for y_offset in range(start_offset, start_offset + thickness):
				for x_offset in range(start_offset, start_offset + thickness):
					_append_tile_if_valid(center + Vector2i(x_offset, y_offset), territory, seen, result)
	return result

func _append_tile_if_valid(
	tile: Vector2i,
	territory: TerritoryManager,
	seen: Dictionary,
	result: Array[Vector2i]
) -> void:
	if not territory.is_tile_in_bounds(tile) or seen.has(tile):
		return
	seen[tile] = true
	result.append(tile)

func _team_from_string(value: String) -> int:
	return GameState.Team.LEFT if value.to_lower() == "left" else GameState.Team.RIGHT

func _is_number_pair(value: Variant) -> bool:
	if not value is Array or value.size() != 2:
		return false
	for entry in value:
		if not entry is int and not entry is float:
			return false
		if float(entry) != float(int(entry)):
			return false
	return true

func _vector2i_from_array(value: Variant) -> Vector2i:
	if not value is Array or value.size() < 2:
		return Vector2i.ZERO
	return Vector2i(int(value[0]), int(value[1]))
