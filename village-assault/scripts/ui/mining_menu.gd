class_name MiningMenu
extends Control

## The Confirm and Cancel buttons shown while a player marks tiles for Miners.

const HUD_LAYOUT: GDScript = preload("res://scripts/ui/hud_layout.gd")
const UI_ART: GDScript = preload("res://scripts/ui/ui_art.gd")

signal confirm_pressed
signal cancel_pressed

@export var button_size: Vector2 = Vector2(140, 44)
@export var spacing: Vector2 = Vector2(8, 8)
@export var margin: Vector2 = Vector2(16, 16)

const CONFIRM_FONT_COLOR: Color = Color8(170, 230, 120)

var _confirm_button: Button
var _cancel_button: Button

func _ready() -> void:
	_confirm_button = _make_button("confirm", confirm_pressed)
	_confirm_button.name = "ConfirmButton"
	_confirm_button.text = "Confirm"
	_confirm_button.add_theme_color_override("font_color", CONFIRM_FONT_COLOR)
	_cancel_button = _make_button("cancel", cancel_pressed)
	_cancel_button.name = "CancelButton"
	_cancel_button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_cancel_button.tooltip_text = "Cancel"
	_layout_buttons()
	hide_buttons()
	HUD_LAYOUT.watch(self, _layout_buttons)

func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		_layout_buttons()

func show_buttons() -> void:
	_set_shown(true)

func hide_buttons() -> void:
	_set_shown(false)

func get_confirm_button() -> Button:
	return _confirm_button

func get_cancel_button() -> Button:
	return _cancel_button

func _set_shown(shown: bool) -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP if shown else Control.MOUSE_FILTER_IGNORE
	_confirm_button.visible = shown
	_cancel_button.visible = shown

func _layout_buttons() -> void:
	if _confirm_button == null or _cancel_button == null:
		return
	var corner: Vector2 = HUD_LAYOUT.get_play_area_size(self) - margin - button_size
	_confirm_button.position = corner
	_confirm_button.size = button_size
	_cancel_button.position = corner - Vector2(0.0, button_size.y + spacing.y)
	_cancel_button.size = button_size

func _make_button(icon_name: String, pressed_signal: Signal) -> Button:
	var button := Button.new()
	button.icon = UI_ART.icon(icon_name)
	button.focus_mode = Control.FOCUS_NONE
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.pressed.connect(pressed_signal.emit)
	add_child(button)
	return button
