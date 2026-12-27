class_name BuildInfo
extends RefCounted

## What this copy of the game is. tools/build_release.py writes the released
## version into the project setting; a checkout always says "0.0.0-dev".

const VERSION_SETTING: String = "application/config/version"
## Like 0.1.0, 0.1.0-alpha or 0.1.0-beta.2.
const VERSION_FORMAT: String = "^v?(\\d{1,4})\\.(\\d{1,4})\\.(\\d{1,4})(?:-(alpha|beta)(?:\\.(\\d{1,4}))?)?$"

static func get_version() -> String:
	return str(ProjectSettings.get_setting(VERSION_SETTING, "0.0.0-dev"))

## True only for a build made for players, not for the editor or test runs.
static func is_release() -> bool:
	return OS.has_feature("template") and not OS.is_debug_build()

## True when `candidate` is a later release than `current`. An alpha comes before
## its beta, and both before the finished version. Anything else is never newer.
static func is_newer(candidate: String, current: String) -> bool:
	var candidate_order := _get_order(candidate)
	var current_order := _get_order(current)
	if candidate_order.is_empty() or current_order.is_empty():
		return false
	for index in range(candidate_order.size()):
		if candidate_order[index] != current_order[index]:
			return candidate_order[index] > current_order[index]
	return false

static func _get_order(version: String) -> PackedInt32Array:
	var found := RegEx.create_from_string(VERSION_FORMAT).search(version)
	if found == null:
		return PackedInt32Array()
	var stage: int = {"alpha": 0, "beta": 1, "": 2}[found.get_string(4)]
	return PackedInt32Array([
		found.get_string(1).to_int(), found.get_string(2).to_int(), found.get_string(3).to_int(),
		stage, found.get_string(5).to_int(),
	])
