class_name BootMenu
extends Control

## Optional status message set by other scenes before returning to boot menu.
## For example: BootMenu.return_status_message = "Host unavailable"
static var return_status_message: String = ""

const MENU_BACKDROP: GDScript = preload("res://scripts/ui/menu_backdrop.gd")
const UI_FRAME: GDScript = preload("res://scripts/ui/ui_frame.gd")

@onready var main_panel: Control = $MainPanel
@onready var host_panel: Control = $HostPanel
@onready var join_panel: Control = $JoinPanel
@onready var settings_panel: Control = $SettingsPanel
@onready var credits_panel: Control = $CreditsPanel
@onready var version_label: Label = $VersionLabel
@onready var update_button: Button = $MainPanel/MainVBox/UpdateButton
@onready var status_label: Label = $StatusLabel

@onready var join_address_input: LineEdit = $JoinPanel/JoinVBox/JoinAddressInput
@onready var map_size_slider: HSlider = $HostPanel/HostVBox/MapSizeSlider
@onready var map_size_value: Label = $HostPanel/HostVBox/MapSizeValue
@onready var fog_of_war_toggle: CheckBox = $HostPanel/HostVBox/FogOfWarToggle

const DEFAULT_ADDRESS: String = "127.0.0.1"
const LOBBY_SCENE: String = "res://scenes/lobby.tscn"

func _ready() -> void:
	_dress_menu()
	GameState.set_current_scene("boot_menu")
	NetworkManager.connected_to_server.connect(_on_connected_to_server)
	NetworkManager.connection_failed.connect(_on_connection_failed)
	NetworkManager.server_disconnected.connect(_on_server_disconnected)
	map_size_slider.value_changed.connect(_on_map_size_changed)
	_show_panel(main_panel)

	if return_status_message != "":
		_set_status(return_status_message)
		return_status_message = ""
	else:
		_set_status("Idle")

	_update_map_size_label(map_size_slider.value)
	version_label.text = "Version %s" % BuildInfo.get_version()
	if TestHarness.is_active():
		TestHarness.on_boot_menu_ready(self)

func _on_host_pressed() -> void:
	start_host_for_test(NetworkManager.DEFAULT_PORT)

func _on_join_pressed() -> void:
	var address := join_address_input.text.strip_edges()
	if address.is_empty():
		address = DEFAULT_ADDRESS
	join_for_test(address, NetworkManager.DEFAULT_PORT)

func _on_connected_to_server() -> void:
	if NetworkManager._is_reconnecting:
		# Don't navigate — the host will send a scene redirect via RPC
		_set_status("Reconnected")
		return
	_set_status("Connected")
	get_tree().change_scene_to_file(LOBBY_SCENE)

func _on_connection_failed() -> void:
	_set_status("Connection failed")
	_show_panel(join_panel)

func _on_server_disconnected() -> void:
	_set_status("Disconnected")
	_show_panel(main_panel)

func _on_main_host_pressed() -> void:
	_show_panel(host_panel)

func _on_main_join_pressed() -> void:
	_show_panel(join_panel)

func _on_main_settings_pressed() -> void:
	_show_panel(settings_panel)

func _on_main_credits_pressed() -> void:
	_show_panel(credits_panel)

func _on_update_found(version: String) -> void:
	update_button.text = "Download version %s" % version
	update_button.show()

func _on_update_pressed() -> void:
	OS.shell_open(UpdateChecker.DOWNLOAD_PAGE_URL)

func _on_back_pressed() -> void:
	# Going back gives up on a connection that is still being made.
	NetworkManager.shutdown()
	_show_panel(main_panel)
	_set_status("Idle")

func _show_panel(panel: Control) -> void:
	main_panel.visible = panel == main_panel
	host_panel.visible = panel == host_panel
	join_panel.visible = panel == join_panel
	settings_panel.visible = panel == settings_panel
	credits_panel.visible = panel == credits_panel

func _set_status(text: String) -> void:
	status_label.text = "Status: %s" % text

func _on_map_size_changed(_value: float) -> void:
	_update_map_size_label(map_size_slider.value)

func _get_map_size_from_slider() -> Vector2i:
	var base_width: int = GameState.DEFAULT_MAP_WIDTH
	var base_height: int = GameState.DEFAULT_MAP_HEIGHT
	var t: float = map_size_slider.value
	var width_scale: float = 1.0 + t
	var height_scale: float = 1.0 + (t * 2.0)
	var width: int = int(round(base_width * width_scale))
	var height: int = int(round(base_height * height_scale))
	return Vector2i(width, height)

func _update_map_size_label(value: float) -> void:
	var map_size := _get_map_size_from_slider()
	map_size_value.text = "Size: %d x %d (%.0f%%)" % [map_size.x, map_size.y, 100.0 + (value * 100.0)]

func _generate_seed() -> int:
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	return rng.randi()

func start_host_for_test(port: int) -> void:
	var map_size := _get_map_size_from_slider()
	var map_seed_val: int = _generate_seed()
	start_custom_test_host(
		port,
		map_size.x,
		map_size.y,
		map_seed_val,
		fog_of_war_toggle.button_pressed
	)

func start_custom_test_host(
	port: int,
	map_width: int,
	map_height: int,
	map_seed_val: int,
	fog_enabled: bool = GameState.DEFAULT_FOG_OF_WAR_ENABLED
) -> void:
	GameState.reset_all()
	var result := NetworkManager.host(port)
	if result != OK:
		_set_status("Unable to host: %s" % error_string(result))
		return
	GameState.set_world_settings(map_width, map_height, map_seed_val, fog_enabled)
	_set_status("Hosting...")
	get_tree().change_scene_to_file(LOBBY_SCENE)

func join_for_test(address: String, port: int) -> void:
	var result := NetworkManager.join(address, port)
	if result != OK:
		_set_status("Unable to connect: %s" % error_string(result))
		return
	_set_status("Connecting to %s..." % address)

## Pixel art backdrop and wooden frames behind each menu column.
func _dress_menu() -> void:
	var backdrop := MENU_BACKDROP.new() as Control
	backdrop.name = "Backdrop"
	add_child(backdrop)
	move_child(backdrop, 0)
	for column in [$MainPanel/MainVBox, $HostPanel/HostVBox, $JoinPanel/JoinVBox, $SettingsPanel/SettingsVBox, $CreditsPanel/CreditsVBox]:
		UI_FRAME.frame_behind(column)
	($MainPanel/MainVBox/Title as Label).add_theme_font_size_override("font_size", 40)
