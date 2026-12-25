extends CanvasLayer

const UI_FRAME: GDScript = preload("res://scripts/ui/ui_frame.gd")

signal settings_pressed
signal main_menu_pressed
signal back_pressed

@onready var _background: ColorRect = $Background
@onready var _message_label: Label = $Background/CenterContainer/VBoxContainer/MessageLabel
@onready var _settings_button: Button = $Background/CenterContainer/VBoxContainer/ButtonContainer/SettingsButton
@onready var _main_menu_button: Button = $Background/CenterContainer/VBoxContainer/ButtonContainer/MainMenuButton
@onready var _back_button: Button = $Background/CenterContainer/VBoxContainer/ButtonContainer/BackButton
@onready var _button_container: VBoxContainer = $Background/CenterContainer/VBoxContainer/ButtonContainer

const SETTINGS_FORM: GDScript = preload("res://scripts/ui/settings_form.gd")

var settings_view: VBoxContainer

var _is_local_pauser: bool = false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_frame_contents()
	_build_settings_view()
	_settings_button.pressed.connect(func() -> void:
		show_settings_view(true)
		settings_pressed.emit()
	)
	_main_menu_button.pressed.connect(func() -> void: main_menu_pressed.emit())
	_back_button.pressed.connect(func() -> void: back_pressed.emit())
	hide_menu()


func _unhandled_input(event: InputEvent) -> void:
	if not _background.visible:
		return
	if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		if settings_view.visible:
			show_settings_view(false)
			get_viewport().set_input_as_handled()
			return
		if _is_local_pauser:
			back_pressed.emit()
			get_viewport().set_input_as_handled()


func _build_settings_view() -> void:
	settings_view = VBoxContainer.new()
	settings_view.name = "SettingsView"
	settings_view.visible = false
	settings_view.add_child(SETTINGS_FORM.new())
	var settings_back := Button.new()
	settings_back.name = "SettingsBackButton"
	settings_back.text = "Back"
	settings_back.custom_minimum_size = Vector2(200, 40)
	settings_back.pressed.connect(func() -> void: show_settings_view(false))
	settings_view.add_child(settings_back)
	_button_container.get_parent().add_child(settings_view)

func show_settings_view(visible_now: bool) -> void:
	settings_view.visible = visible_now
	_button_container.visible = not visible_now
	_message_label.text = "Settings" if visible_now else "Game Paused"


func show_pause_menu() -> void:
	show_settings_view(false)
	_background.visible = true
	_message_label.text = "Game Paused"
	_settings_button.visible = true
	_main_menu_button.visible = true
	_back_button.visible = true
	_is_local_pauser = true


func show_remote_paused() -> void:
	show_settings_view(false)
	_background.visible = true
	_message_label.text = "The other player has paused the game."
	_settings_button.visible = false
	_main_menu_button.visible = false
	_back_button.visible = false
	_is_local_pauser = false


func hide_menu() -> void:
	if settings_view != null:
		show_settings_view(false)
	_background.visible = false
	_is_local_pauser = false

func _frame_contents() -> void:
	UI_FRAME.frame_behind(_message_label.get_parent() as Control)
	_message_label.add_theme_font_size_override("font_size", 30)
