extends Node

## Player preferences that persist across sessions.

signal debug_overlay_changed(enabled: bool)

const SETTINGS_PATH: String = "user://settings.cfg"
const DEBUG_SECTION: String = "debug"
const DEBUG_OVERLAY_KEY: String = "overlay"

var debug_overlay_enabled: bool = false

func _ready() -> void:
	load_settings()

func load_settings(path: String = SETTINGS_PATH) -> void:
	var config := ConfigFile.new()
	if config.load(path) != OK:
		debug_overlay_enabled = false
		return
	debug_overlay_enabled = bool(config.get_value(DEBUG_SECTION, DEBUG_OVERLAY_KEY, false))

## Pass persist = false from tests so they never touch the player's file.
func set_debug_overlay_enabled(enabled: bool, persist: bool = true, path: String = SETTINGS_PATH) -> void:
	if debug_overlay_enabled == enabled:
		return
	debug_overlay_enabled = enabled
	if persist:
		save_settings(path)
	debug_overlay_changed.emit(enabled)

func save_settings(path: String = SETTINGS_PATH) -> void:
	var config := ConfigFile.new()
	config.load(path)
	config.set_value(DEBUG_SECTION, DEBUG_OVERLAY_KEY, debug_overlay_enabled)
	config.save(path)
