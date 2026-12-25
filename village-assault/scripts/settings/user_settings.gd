extends Node

## Player preferences that persist across sessions.

signal debug_overlay_changed(enabled: bool)
signal fullscreen_changed(enabled: bool)

const SETTINGS_PATH: String = "user://settings.cfg"
const DEBUG_SECTION: String = "debug"
const DEBUG_OVERLAY_KEY: String = "overlay"
const DISPLAY_SECTION: String = "display"
const FULLSCREEN_KEY: String = "fullscreen"

var debug_overlay_enabled: bool = false
var fullscreen_enabled: bool = false

func _ready() -> void:
	load_settings()
	get_tree().root.size_changed.connect(_update_font_rendering)
	_update_font_rendering.call_deferred()
	# Deferred so later autoloads (TestHarness) have decided whether this is an
	# automated run before the window mode changes.
	_apply_window_mode.call_deferred()

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F11:
		set_fullscreen_enabled(not fullscreen_enabled)
		get_viewport().set_input_as_handled()

func load_settings(path: String = SETTINGS_PATH) -> void:
	var config := ConfigFile.new()
	if config.load(path) != OK:
		debug_overlay_enabled = false
		fullscreen_enabled = false
		return
	debug_overlay_enabled = bool(config.get_value(DEBUG_SECTION, DEBUG_OVERLAY_KEY, false))
	fullscreen_enabled = bool(config.get_value(DISPLAY_SECTION, FULLSCREEN_KEY, false))

## Pass persist = false from tests so they never touch the player's file.
func set_debug_overlay_enabled(enabled: bool, persist: bool = true, path: String = SETTINGS_PATH) -> void:
	if debug_overlay_enabled == enabled:
		return
	debug_overlay_enabled = enabled
	if persist:
		save_settings(path)
	debug_overlay_changed.emit(enabled)

## Pass persist = false from tests so they never touch the player's file.
func set_fullscreen_enabled(enabled: bool, persist: bool = true, path: String = SETTINGS_PATH) -> void:
	if fullscreen_enabled == enabled:
		return
	fullscreen_enabled = enabled
	if persist:
		save_settings(path)
	_apply_window_mode()
	fullscreen_changed.emit(enabled)

func save_settings(path: String = SETTINGS_PATH) -> void:
	var config := ConfigFile.new()
	config.load(path)
	config.set_value(DEBUG_SECTION, DEBUG_OVERLAY_KEY, debug_overlay_enabled)
	config.set_value(DISPLAY_SECTION, FULLSCREEN_KEY, fullscreen_enabled)
	config.save(path)

## Pixel fonts are sharpest rasterized once at their design size and scaled
## up with nearest filtering, like the terrain tiles. Below 1x that drops pixel
## rows and garbles glyphs, so small windows fall back to MSDF outlines.
func _update_font_rendering() -> void:
	var theme := ThemeDB.get_project_theme()
	var font: Font = theme.default_font if theme != null else null
	if font is FontVariation:
		font = (font as FontVariation).base_font
	var file := font as FontFile
	if file == null:
		return
	var crisp: bool = get_tree().root.get_final_transform().get_scale().x >= 0.999
	if file.multichannel_signed_distance_field == (not crisp):
		return
	file.multichannel_signed_distance_field = not crisp
	file.antialiasing = TextServer.FONT_ANTIALIASING_GRAY if not crisp else TextServer.FONT_ANTIALIASING_NONE
	file.oversampling = 0.0 if not crisp else 1.0

## Automated runs keep their configured window: headless sessions, test
## harness peers and GdUnit suites never switch to full screen.
func can_change_window_mode() -> bool:
	if DisplayServer.get_name() == "headless" or TestHarness.is_active():
		return false
	for arg in OS.get_cmdline_args():
		if arg.contains("gdUnit4"):
			return false
	return true

func _apply_window_mode() -> void:
	if not can_change_window_mode():
		return
	var mode := DisplayServer.WINDOW_MODE_FULLSCREEN if fullscreen_enabled \
		else DisplayServer.WINDOW_MODE_WINDOWED
	if DisplayServer.window_get_mode() != mode:
		DisplayServer.window_set_mode(mode)
