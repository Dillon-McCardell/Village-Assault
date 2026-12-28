## Feature: troop-catalog
## Every troop is described once, and everything that lists troops agrees.
extends GdUnitTestSuite

const UI_ART: GDScript = preload("res://scripts/ui/ui_art.gd")
const SHOP_MENU: GDScript = preload("res://scripts/ui/shop_menu.gd")
const SCENE_DIR := "res://scenes/troops"

func test_every_troop_is_complete() -> void:
	var items := TroopCatalog.create_items()
	var scenes := TroopCatalog.load_scenes()
	assert_int(items.size()).is_equal(TroopCatalog.TROOPS.size())
	assert_array(items.keys()).is_equal(TroopCatalog.get_ids())
	assert_array(scenes.keys()).is_equal(TroopCatalog.get_ids())
	for id in TroopCatalog.get_ids():
		var item: ShopItem = items[id]
		assert_str(item.category).is_equal("Troops")
		assert_int(item.price).is_greater(0)
		assert_str(item.label).is_not_empty()
		assert_str(TroopCatalog.get_label(id)).is_equal(item.label)
		assert_object(scenes[id]).is_not_null()
		assert_array(UI_ART.ICON_NAMES).contains([TroopCatalog.get_icon_name(id)])
		assert_object(UI_ART.item_icon(id)).is_not_null()

## A scene that nobody listed would be a troop nobody can buy.
func test_every_troop_scene_is_listed_once() -> void:
	var listed: Array[String] = []
	for troop in TroopCatalog.TROOPS:
		listed.append(troop["scene"])
	var found: Array[String] = []
	for file in DirAccess.get_files_at(SCENE_DIR):
		found.append(SCENE_DIR.path_join(file))
	listed.sort()
	found.sort()
	assert_array(listed).is_equal(found)

func test_the_shop_sells_every_troop_in_order() -> void:
	var menu: Control = auto_free(SHOP_MENU.new())
	menu._build_shop_data()
	assert_array(menu._shop_data.map(func(entry: Dictionary) -> String: return entry["label"])) \
		.is_equal(["Troops", "Defense", "Turret"])
	var sold: Array = menu._shop_data[0]["items"].map(func(item: ShopItem) -> String: return item.id)
	assert_array(sold).is_equal(["troop_grunt", "troop_ranger", "troop_brute", "troop_scout", "troop_miner"])

func test_names_and_icons_of_things_that_are_not_troops() -> void:
	assert_str(TroopCatalog.get_label("troop_unknown_kind")).is_equal("Unknown Kind")
	assert_str(TroopCatalog.get_icon_name("troop_unknown_kind")).is_empty()
	assert_object(UI_ART.item_icon("troop_unknown_kind")).is_null()
	assert_object(UI_ART.item_icon("Troops")).is_not_null()

## Speeds are chosen against the Grunt's, so no troop may drift away from them.
func test_brutes_walk_a_fifth_slower_than_everyone_else() -> void:
	var scenes := TroopCatalog.load_scenes()
	for id in TroopCatalog.get_ids():
		var troop: Node2D = scenes[id].instantiate()
		assert_float(troop.speed).override_failure_message("%s walks at %s" % [id, troop.speed]) \
			.is_equal_approx(25.6 if id == "troop_brute" else 32.0, 0.001)
		troop.free()
