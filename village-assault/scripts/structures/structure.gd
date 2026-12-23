extends Node2D

## Shared host-owned combat state for scene structures. Peers only display snapshots.
signal health_changed
signal destroyed(team: int)

@export_enum("Left", "Right") var team: int = GameState.Team.LEFT
@export_range(1, 1000000) var max_health: int = 1000
var current_health: int
var attack_rect: Rect2

func _ready() -> void:
	current_health = max_health

func is_alive() -> bool:
	return current_health > 0

func take_damage_from(attacker_team: int, amount: int) -> void:
	if multiplayer.multiplayer_peer == null or not multiplayer.is_server():
		return
	if attacker_team not in [GameState.Team.LEFT, GameState.Team.RIGHT] or attacker_team == team:
		return
	if not is_alive() or amount <= 0:
		return
	# Damage counts only while a match is being played. A finished match keeps
	# its final Hall health even if a late hit arrives.
	if not GameState.is_match_active():
		return
	current_health = maxi(0, current_health - amount)
	if not multiplayer.get_peers().is_empty():
		_receive_health.rpc(current_health, max_health)
	health_changed.emit()
	if not is_alive():
		destroyed.emit(team)

func send_state_to(peer_id: int) -> void:
	if multiplayer.multiplayer_peer != null and multiplayer.is_server():
		_receive_health.rpc_id(peer_id, current_health, max_health)

@rpc("authority", "reliable")
func _receive_health(remaining: int, maximum: int) -> void:
	max_health = maximum
	current_health = remaining
	health_changed.emit()
