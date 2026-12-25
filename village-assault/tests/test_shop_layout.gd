## Feature: shop-layout
## Expanded shop rows must not overlap: cards are taller than category buttons.
extends GdUnitTestSuite

const GAME := preload("res://scenes/game.tscn")

func after_test() -> void:
	NetworkManager.shutdown()
	GameState.reset_all()

func test_expanded_shop_rows_never_overlap() -> void:
	NetworkManager.shutdown()
	GameState.reset_all()
	var game: Node = GAME.instantiate()
	get_tree().root.add_child(game)
	get_tree().current_scene = game
	var shop: Control = game.get_node("CanvasLayer/UI/ShopMenu")
	shop._open_shop()
	for i in range(shop._category_buttons.size()):
		shop._expand_category(i)
	await get_tree().process_frame
	var rects: Array[Rect2] = [shop._origin_button.get_global_rect()]
	for i in range(shop._category_buttons.size()):
		rects.append(shop._category_buttons[i].get_global_rect())
		for card in shop._item_buttons[i]:
			rects.append((card as Control).get_global_rect())
	for a in range(rects.size()):
		for b in range(a + 1, rects.size()):
			assert_bool(rects[a].intersects(rects[b])).override_failure_message(
				"shop controls overlap: %s and %s" % [rects[a], rects[b]]
			).is_false()
	game.free()
