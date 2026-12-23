extends CanvasLayer

## End-of-match result and rematch controls. Built in code so the game scene
## needs no extra nodes. Runs while the tree is paused so the controls stay
## usable behind a disconnect notice.
signal rematch_pressed
signal lobby_pressed
signal main_menu_pressed

const RESULT_LAYER: int = 10
const TITLES := {
	"victory": "Victory",
	"defeat": "Defeat",
	"draw": "Draw",
}
const SUBTITLES := {
	"victory": "The enemy Village Hall has fallen.",
	"defeat": "Your Village Hall has fallen.",
	"draw": "Both Village Halls fell at the same moment.",
}
const TITLE_COLORS := {
	"victory": Color("ffd166"),
	"defeat": Color("ef6f6c"),
	"draw": Color("c9d1d9"),
}

var _root: Control
var _title_label: Label
var _subtitle_label: Label
var _vote_label: Label
var _rematch_button: Button
var _lobby_button: Button
var _main_menu_button: Button
var _outcome: String = ""
var _local_voted: bool = false
var _opponent_voted: bool = false
var _rematch_enabled: bool = true
var _lobby_enabled: bool = true

func _ready() -> void:
	layer = RESULT_LAYER
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build()
	hide_result()

func _build() -> void:
	_root = Control.new()
	_root.name = "ResultRoot"
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)

	var panel := PanelContainer.new()
	panel.name = "ResultPanel"
	panel.anchor_left = 0.5
	panel.anchor_right = 0.5
	panel.offset_left = -220.0
	panel.offset_right = 220.0
	panel.offset_top = 120.0
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	var style := StyleBoxFlat.new()
	style.bg_color = Color("111a29f2")
	style.set_corner_radius_all(8)
	style.set_content_margin_all(20)
	panel.add_theme_stylebox_override("panel", style)
	_root.add_child(panel)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 10)
	panel.add_child(column)

	_title_label = Label.new()
	_title_label.name = "TitleLabel"
	_title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title_label.add_theme_font_size_override("font_size", 40)
	column.add_child(_title_label)

	_subtitle_label = Label.new()
	_subtitle_label.name = "SubtitleLabel"
	_subtitle_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(_subtitle_label)

	_vote_label = Label.new()
	_vote_label.name = "VoteLabel"
	_vote_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_vote_label.add_theme_color_override("font_color", Color("9fb3c8"))
	column.add_child(_vote_label)

	var buttons := HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	buttons.add_theme_constant_override("separation", 10)
	column.add_child(buttons)
	_rematch_button = _make_button("RematchButton", "Rematch", func() -> void: rematch_pressed.emit())
	_lobby_button = _make_button("LobbyButton", "Return to Lobby", func() -> void: lobby_pressed.emit())
	_main_menu_button = _make_button("MainMenuButton", "Main Menu", func() -> void: main_menu_pressed.emit())
	for button in [_rematch_button, _lobby_button, _main_menu_button]:
		buttons.add_child(button)

func _make_button(node_name: String, text: String, callback: Callable) -> Button:
	var button := Button.new()
	button.name = node_name
	button.text = text
	button.custom_minimum_size = Vector2(124, 36)
	button.focus_mode = Control.FOCUS_NONE
	button.pressed.connect(callback)
	return button

func show_result(outcome: String, vote_teams: Array) -> void:
	_outcome = outcome
	_title_label.text = TITLES.get(outcome, "Match Over")
	_title_label.add_theme_color_override("font_color", TITLE_COLORS.get(outcome, Color.WHITE))
	_subtitle_label.text = SUBTITLES.get(outcome, "")
	_root.visible = true
	set_rematch_votes(vote_teams, GameState.local_team)

func hide_result() -> void:
	_outcome = ""
	_local_voted = false
	_opponent_voted = false
	if _root != null:
		_root.visible = false

func set_rematch_votes(vote_teams: Array, local_team: int) -> void:
	_local_voted = false
	_opponent_voted = false
	for team in vote_teams:
		if int(team) == local_team:
			_local_voted = true
		else:
			_opponent_voted = true
	_refresh()

## Rematch needs the opponent present; returning to the lobby needs a host.
func set_controls_enabled(rematch_enabled: bool, lobby_enabled: bool) -> void:
	_rematch_enabled = rematch_enabled
	_lobby_enabled = lobby_enabled
	_refresh()

func _refresh() -> void:
	_rematch_button.text = "Rematch Requested" if _local_voted else "Rematch"
	_rematch_button.disabled = _local_voted or not _rematch_enabled
	_lobby_button.disabled = not _lobby_enabled
	if not _rematch_enabled:
		_vote_label.text = "Your opponent is not connected."
	elif _local_voted and _opponent_voted:
		_vote_label.text = "Starting rematch..."
	elif _local_voted:
		_vote_label.text = "Waiting for your opponent to agree..."
	elif _opponent_voted:
		_vote_label.text = "Your opponent wants a rematch."
	else:
		_vote_label.text = ""

func is_result_visible() -> bool:
	return _root != null and _root.visible

func get_title_text() -> String:
	return _title_label.text

func get_vote_text() -> String:
	return _vote_label.text

func get_rematch_button() -> Button:
	return _rematch_button

func get_lobby_button() -> Button:
	return _lobby_button

func get_main_menu_button() -> Button:
	return _main_menu_button
