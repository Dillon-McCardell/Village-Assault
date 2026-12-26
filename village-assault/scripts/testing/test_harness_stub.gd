extends Node

## Takes the place of test_harness.gd in builds for players, which ship none of
## the automation. tools/build_release.py swaps it in. It needs every method the
## game calls on TestHarness.

func is_active() -> bool:
	return false

func on_boot_menu_ready(_menu: BootMenu) -> void:
	pass

func on_lobby_ready(_lobby: Control) -> void:
	pass

func on_lobby_state_changed(_lobby: Control) -> void:
	pass

func on_game_ready(_game: Node) -> void:
	pass
