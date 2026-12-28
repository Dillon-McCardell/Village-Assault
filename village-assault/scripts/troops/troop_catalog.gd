class_name TroopCatalog
extends RefCounted

## Every troop in the game, in shop order. To add one, write its shop item and scene,
## then add it here: the shop, spawning, command bar and test sessions all read this.
## Name, price and stats come from the shop item.

const TROOPS: Array[Dictionary] = [
	{
		"item": preload("res://scripts/shop/troops/troop_grunt.gd"),
		"scene": "res://scenes/troops/troop_grunt.tscn",
		"icon": "grunt",
	},
	{
		"item": preload("res://scripts/shop/troops/troop_ranger.gd"),
		"scene": "res://scenes/troops/troop_ranger.tscn",
		"icon": "ranger",
	},
	{
		"item": preload("res://scripts/shop/troops/troop_brute.gd"),
		"scene": "res://scenes/troops/troop_brute.tscn",
		"icon": "brute",
	},
	{
		"item": preload("res://scripts/shop/troops/troop_scout.gd"),
		"scene": "res://scenes/troops/troop_scout.tscn",
		"icon": "scout",
	},
	{
		"item": preload("res://scripts/shop/troops/troop_miner.gd"),
		"scene": "res://scenes/troops/troop_miner.tscn",
		"icon": "miner",
	},
]

static var _labels: Dictionary = {}
static var _icons: Dictionary = {}

static func get_ids() -> Array[String]:
	_read_names()
	var ids: Array[String] = []
	ids.assign(_labels.keys())
	return ids

## Icon name in `ui_art.gd`, or "" when `item_id` isn't a troop.
static func get_icon_name(item_id: String) -> String:
	_read_names()
	return _icons.get(item_id, "")

## Display name. Troops that aren't sold, like the test unit, get one from their id.
static func get_label(item_id: String) -> String:
	_read_names()
	return _labels.get(item_id, item_id.trim_prefix("troop_").capitalize())

## New shop items by troop id.
static func create_items() -> Dictionary:
	var items: Dictionary = {}
	for troop in TROOPS:
		var item := (troop["item"] as GDScript).new() as ShopItem
		items[item.id] = item
	return items

## Loaded scenes by troop id. Scenes are named by path here, not preloaded, because the
## UI reads this file too and troop scripts can lead back to the UI.
static func load_scenes() -> Dictionary:
	var scenes: Dictionary = {}
	for troop in TROOPS:
		var item := (troop["item"] as GDScript).new() as ShopItem
		scenes[item.id] = load(troop["scene"]) as PackedScene
	return scenes

static func _read_names() -> void:
	if not _labels.is_empty():
		return
	for troop in TROOPS:
		var item := (troop["item"] as GDScript).new() as ShopItem
		_labels[item.id] = item.label
		_icons[item.id] = troop["icon"]
