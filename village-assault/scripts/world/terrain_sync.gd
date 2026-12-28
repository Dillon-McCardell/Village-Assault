extends Node
class_name TerrainSync

## Keeps the other player's terrain the same as the host's. The host sends every change
## TerritoryManager reports, and the whole state after a reconnect, in one format: see
## TerritoryManager.apply_changes(). A new kind of change needs nothing new here.

@onready var _territory: TerritoryManager = get_parent().get_node("TerritoryManager")

func _ready() -> void:
	_territory.changed.connect(_on_terrain_changed)

func send_state_to(peer_id: int) -> void:
	_receive.rpc_id(peer_id, _territory.get_state(GameState.get_team_for_peer(peer_id)))

## `team` is Team.NONE for everyone, or the only team whose player should know.
func _on_terrain_changed(changes: Dictionary, team: int) -> void:
	if multiplayer.multiplayer_peer == null or not multiplayer.is_server():
		return
	if team == GameState.Team.NONE:
		_receive.rpc(changes)
		return
	var peer_id := GameState.get_peer_id_for_team(team)
	if peer_id > 0 and peer_id != multiplayer.get_unique_id():
		_receive.rpc_id(peer_id, changes)

@rpc("authority", "reliable")
func _receive(changes: Dictionary) -> void:
	_territory.apply_changes(changes)
