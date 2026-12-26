class_name BuildInfo
extends RefCounted

## What this copy of the game is. tools/build_release.py writes the released
## version into the project setting; a checkout always says "0.0.0-dev".

const VERSION_SETTING: String = "application/config/version"

static func get_version() -> String:
	return str(ProjectSettings.get_setting(VERSION_SETTING, "0.0.0-dev"))

## True only for a build made for players, not for the editor or test runs.
static func is_release() -> bool:
	return OS.has_feature("template") and not OS.is_debug_build()

## True when `candidate` is a later release than `current`. Anything that isn't
## three numbers, with or without a leading "v", is never newer.
static func is_newer(candidate: String, current: String) -> bool:
	var candidate_parts := _parse(candidate)
	var current_parts := _parse(current)
	if candidate_parts.is_empty() or current_parts.is_empty():
		return false
	for index in range(3):
		if candidate_parts[index] != current_parts[index]:
			return candidate_parts[index] > current_parts[index]
	return false

static func _parse(version: String) -> PackedInt32Array:
	var parts := version.trim_prefix("v").split(".")
	var numbers := PackedInt32Array()
	if parts.size() != 3:
		return numbers
	for part in parts:
		if not part.is_valid_int() or part.length() > 6 or part.to_int() < 0:
			return PackedInt32Array()
		numbers.append(part.to_int())
	return numbers
