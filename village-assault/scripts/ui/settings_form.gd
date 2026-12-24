class_name SettingsForm
extends VBoxContainer

## Player settings controls, shared by the main menu and the pause menu.

var debug_overlay_checkbox: CheckBox

func _ready() -> void:
	debug_overlay_checkbox = CheckBox.new()
	debug_overlay_checkbox.name = "DebugOverlayCheckBox"
	debug_overlay_checkbox.text = "Debug overlay"
	debug_overlay_checkbox.tooltip_text = "Show FPS, connection details and the debug console."
	debug_overlay_checkbox.button_pressed = UserSettings.debug_overlay_enabled
	debug_overlay_checkbox.toggled.connect(_on_debug_overlay_toggled)
	add_child(debug_overlay_checkbox)
	UserSettings.debug_overlay_changed.connect(_on_debug_overlay_changed)

func _on_debug_overlay_toggled(enabled: bool) -> void:
	UserSettings.set_debug_overlay_enabled(enabled)

func _on_debug_overlay_changed(enabled: bool) -> void:
	debug_overlay_checkbox.set_pressed_no_signal(enabled)
