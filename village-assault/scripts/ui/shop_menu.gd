extends Control

const HUD_LAYOUT: GDScript = preload("res://scripts/ui/hud_layout.gd")
const UI_ART: GDScript = preload("res://scripts/ui/ui_art.gd")


signal item_purchased(item_id: String, price: int)

@export var button_size: Vector2 = Vector2(140, 44)
## Item cards are larger than category buttons so name, price and stats fit.
@export var card_size: Vector2 = Vector2(188, 64)
@export var spacing: Vector2 = Vector2(8, 8)
@export var margin: Vector2 = Vector2(16, 16)

const ITEM_SCRIPTS: Array = [
	preload("res://scripts/shop/troops/troop_grunt.gd"),
	preload("res://scripts/shop/troops/troop_ranger.gd"),
	preload("res://scripts/shop/troops/troop_brute.gd"),
	preload("res://scripts/shop/troops/troop_scout.gd"),
	preload("res://scripts/shop/troops/troop_miner.gd"),
	preload("res://scripts/shop/defense/defense_gate.gd"),
	preload("res://scripts/shop/defense/defense_stairs.gd"),
	preload("res://scripts/shop/defense/defense_tower.gd"),
	preload("res://scripts/shop/defense/defense_wall.gd"),
	preload("res://scripts/shop/turrets/turret_archer.gd"),
	preload("res://scripts/shop/turrets/turret_ballista.gd"),
	preload("res://scripts/shop/turrets/turret_cannon.gd"),
	preload("res://scripts/shop/turrets/turret_laser.gd"),
]

var _origin_button: Button
var _category_buttons: Array[Button] = []
var _item_buttons: Array = []
var _category_expanded: Array[bool] = []
var _shop_open: bool = false
var _shop_data: Array = []

func _has_active_multiplayer_peer() -> bool:
	return multiplayer.multiplayer_peer != null

func _is_multiplayer_server() -> bool:
	return _has_active_multiplayer_peer() and multiplayer.is_server()

func _get_local_peer_id_or_default(default_value: int = 0) -> int:
	if not _has_active_multiplayer_peer():
		return default_value
	return multiplayer.get_unique_id()

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	_build_shop_data()
	_build_buttons()
	_layout_buttons()
	_collapse_all()
	HUD_LAYOUT.watch(self, _layout_buttons)

func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		_layout_buttons()

func _unhandled_input(event: InputEvent) -> void:
	if not _shop_open:
		return
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		if not _is_point_on_visible_button(event.position):
			_collapse_all()

func _build_shop_data() -> void:
	_shop_data.clear()
	var categories: Dictionary = {}
	for script in ITEM_SCRIPTS:
		var item := (script as GDScript).new() as ShopItem
		if item == null:
			continue
		if not categories.has(item.category):
			categories[item.category] = []
		categories[item.category].append(item)
	for category_label in categories.keys():
		var items: Array = categories[category_label]
		_shop_data.append({
			"id": category_label.to_lower(),
			"label": category_label,
			"items": items,
		})

func _build_buttons() -> void:
	_origin_button = _make_button("Shop", _on_origin_pressed)
	_origin_button.icon = UI_ART.icon("shop")
	add_child(_origin_button)
	_origin_button.visible = true

	_category_buttons.clear()
	_item_buttons.clear()
	_category_expanded.clear()

	for i in range(_shop_data.size()):
		var category: Dictionary = _shop_data[i]
		var category_button := _make_button(category["label"], func() -> void:
			_on_category_pressed(i)
		)
		category_button.icon = UI_ART.item_icon(String(category["label"]))
		add_child(category_button)
		_category_buttons.append(category_button)
		_category_expanded.append(false)

		var item_row: Array = []
		var items: Array = category["items"]
		for j in range(items.size()):
			var item: ShopItem = items[j]
			var item_button := _make_button("", func() -> void:
				_on_item_pressed(i, j)
			)
			item_button.name = "%sCard" % item.label
			item_button.tooltip_text = "%s: $%d\nHealth %d, Attack %d, Armor %d, Mining %d" % [
				item.label, item.price, item.health, item.damage, item.defense, item.tile_damage
			]
			item_button.add_child(_build_item_card(item))
			item_button.disabled = item.category != "Troops"
			if item_button.disabled:
				item_button.tooltip_text = "%s: unavailable" % item.label
				item_button.modulate = Color(1, 1, 1, 0.55)
			add_child(item_button)
			item_row.append(item_button)
		_item_buttons.append(item_row)

func _layout_buttons() -> void:
	var viewport_size: Vector2 = HUD_LAYOUT.get_play_area_size(self)
	var origin_pos := Vector2(margin.x, viewport_size.y - margin.y - button_size.y)
	_origin_button.position = origin_pos
	_origin_button.size = button_size

	# Each category row is as tall as its tallest control, so rows of item
	# cards never overlap the row above.
	var row_height := maxf(button_size.y, card_size.y)
	for i in range(_category_buttons.size()):
		var row_top := origin_pos.y - spacing.y - (i + 1) * row_height - i * spacing.y
		var category_pos := Vector2(origin_pos.x, row_top + (row_height - button_size.y) * 0.5)
		_category_buttons[i].position = category_pos
		_category_buttons[i].size = button_size

		for j in range(_item_buttons[i].size()):
			var item_pos := Vector2(
				category_pos.x + button_size.x + spacing.x + j * (card_size.x + spacing.x),
				row_top + (row_height - card_size.y) * 0.5
			)
			_item_buttons[i][j].position = item_pos
			_item_buttons[i][j].size = card_size

func _on_origin_pressed() -> void:
	if _shop_open:
		_collapse_all()
		return
	_open_shop()

func _on_category_pressed(index: int) -> void:
	if index < 0 or index >= _category_buttons.size():
		return
	if _category_expanded[index]:
		_collapse_category(index)
		return
	_expand_category(index)

func _on_item_pressed(category_index: int, item_index: int) -> void:
	var item := _get_item(category_index, item_index)
	if item == null:
		return
	if _is_multiplayer_server():
		_process_purchase_request(_get_local_peer_id_or_default(1), item)
	else:
		if not _has_active_multiplayer_peer():
			return
		_request_purchase.rpc_id(1, category_index, item_index)

func _open_shop() -> void:
	_shop_open = true
	for button in _category_buttons:
		button.visible = true

func _collapse_all() -> void:
	_shop_open = false
	for i in range(_category_buttons.size()):
		_category_buttons[i].visible = false
		_category_expanded[i] = false
		for item_button in _item_buttons[i]:
			item_button.visible = false

func _expand_category(index: int) -> void:
	_category_expanded[index] = true
	for item_button in _item_buttons[index]:
		item_button.visible = true

func _collapse_category(index: int) -> void:
	_category_expanded[index] = false
	for item_button in _item_buttons[index]:
		item_button.visible = false

func _is_point_on_visible_button(point: Vector2) -> bool:
	if _origin_button.visible and _origin_button.get_global_rect().has_point(point):
		return true
	for i in range(_category_buttons.size()):
		var category_button := _category_buttons[i]
		if category_button.visible and category_button.get_global_rect().has_point(point):
			return true
		for item_button in _item_buttons[i]:
			if item_button.visible and item_button.get_global_rect().has_point(point):
				return true
	return false

func _make_button(label: String, pressed_callback: Callable) -> Button:
	var button := Button.new()
	button.text = label
	button.pressed.connect(pressed_callback)
	button.visible = false
	button.focus_mode = Control.FOCUS_NONE
	return button

## Card layout: icon on the left; name and coin price, then stat icons.
func _build_item_card(item: ShopItem) -> Control:
	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for side in ["margin_left", "margin_right"]:
		margin.add_theme_constant_override(side, 8)
	for side in ["margin_top", "margin_bottom"]:
		margin.add_theme_constant_override(side, 6)
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 6)
	margin.add_child(row)
	var portrait := TextureRect.new()
	# Items without their own art (turrets, defenses) use their category icon.
	var portrait_icon: Texture2D = UI_ART.item_icon(item.id)
	portrait.texture = portrait_icon if portrait_icon != null else UI_ART.item_icon(item.category)
	portrait.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	portrait.custom_minimum_size = Vector2(24, 24)
	portrait.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(portrait)
	var details := VBoxContainer.new()
	details.mouse_filter = Control.MOUSE_FILTER_IGNORE
	details.add_theme_constant_override("separation", 0)
	details.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(details)
	var header := HBoxContainer.new()
	header.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header.add_theme_constant_override("separation", 2)
	details.add_child(header)
	var name_label := _card_label(item.label, 20)
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(name_label)
	header.add_child(_card_icon("coin", 16))
	header.add_child(_card_label(str(item.price), 20))
	var stats := HBoxContainer.new()
	stats.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stats.add_theme_constant_override("separation", 0)
	details.add_child(stats)
	for stat in [["health", item.health], ["attack", item.damage], ["armor", item.defense], ["mining", item.tile_damage]]:
		stats.add_child(_card_icon(stat[0], 12))
		var value := _card_label(str(stat[1]), 20)
		value.custom_minimum_size.x = 22
		stats.add_child(value)
	return margin

func _card_icon(icon_name: String, size_px: int) -> TextureRect:
	var icon := TextureRect.new()
	icon.texture = UI_ART.icon(icon_name)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.custom_minimum_size = Vector2(size_px, size_px)
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return icon

func _card_label(text: String, font_size: int) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", font_size)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label

func _get_item(category_index: int, item_index: int) -> ShopItem:
	if category_index < 0 or category_index >= _shop_data.size():
		return null
	var category: Dictionary = _shop_data[category_index]
	var items: Array = category["items"]
	if item_index < 0 or item_index >= items.size():
		return null
	return items[item_index]

@rpc("any_peer", "reliable")
func _request_purchase(category_index: int, item_index: int) -> void:
	if not _is_multiplayer_server():
		return
	var peer_id := multiplayer.get_remote_sender_id()
	if peer_id == 0:
		peer_id = 1
	var item := _get_item(category_index, item_index)
	if item == null:
		return
	_process_purchase_request(peer_id, item)

func _process_purchase_request(peer_id: int, item: ShopItem) -> void:
	if not _is_multiplayer_server() or item == null or item.category != "Troops":
		return
	if not GameState.is_match_active():
		DebugConsole.log_msg("Purchase rejected: peer=%d item=%s match not active" % [peer_id, item.id])
		return
	if GameState.get_team_for_peer(peer_id) == GameState.Team.NONE:
		return
	var price: int = item.price
	var current_money := GameState.get_money_for_peer(peer_id)
	if current_money < price:
		return
	if item.id == "troop_miner" and not _can_purchase_miner(peer_id):
		return
	GameState.set_money_for_peer(peer_id, current_money - price)
	item_purchased.emit(item.id, price)
	if item.category == "Troops":
		var team := GameState.get_team_for_peer(peer_id)
		DebugConsole.log_msg("Enqueuing spawn: peer=%d item=%s team=%d" % [peer_id, item.id, team])
		GameState.enqueue_spawn({ "peer_id": peer_id, "item_id": item.id, "team": team, "price": price })

func _can_purchase_miner(peer_id: int) -> bool:
	var team := GameState.get_team_for_peer(peer_id)
	var miner_count := 0
	var scene := get_tree().get_current_scene()
	if scene != null:
		var units_root := scene.get_node_or_null("Units") as Node2D
		if units_root != null:
			for child in units_root.get_children():
				if child == null or not is_instance_valid(child):
					continue
				if str(child.get("item_id")) != "troop_miner":
					continue
				if int(child.get("team")) != team:
					continue
				if child.has_method("is_alive") and not child.is_alive():
					continue
				miner_count += 1
	for request in GameState._spawn_queue:
		if request.get("item_id", "") != "troop_miner":
			continue
		if int(request.get("team", GameState.Team.NONE)) != team:
			continue
		miner_count += 1
	return miner_count < 6
