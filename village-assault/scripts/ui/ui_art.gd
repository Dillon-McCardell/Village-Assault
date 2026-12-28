extends RefCounted

## Pixel art UI icons. `scripts/tools/generate_ui_art.gd` paints them into
## `ui_icons.png` in ICON_NAMES order, one ICON_SIZE cell each, left to right.

const ICONS_PATH: String = "res://assets/ui/ui_icons.png"
const ICON_SIZE: int = 24
const ICON_NAMES: Array[String] = [
	"move", "advance", "defend", "retreat", "role",
	"grunt", "ranger", "brute", "scout", "miner",
	"coin", "health", "attack", "armor", "mining",
	"turret", "defense", "troops", "shop", "chevron_down",
	"confirm", "cancel", "dig", "harvest", "close",
]

## Icons for shop categories. Each troop names its own in TroopCatalog.
const CATEGORY_ICONS: Dictionary = {
	"Troops": "troops",
	"Defense": "defense",
	"Turret": "turret",
}

static var _cache: Dictionary = {}

static func icon(icon_name: String) -> Texture2D:
	if _cache.has(icon_name):
		return _cache[icon_name]
	var index := ICON_NAMES.find(icon_name)
	if index < 0:
		push_warning("UiArt: unknown icon '%s'" % icon_name)
		return null
	var atlas := AtlasTexture.new()
	atlas.atlas = load(ICONS_PATH) as Texture2D
	atlas.region = Rect2(index * ICON_SIZE, 0, ICON_SIZE, ICON_SIZE)
	_cache[icon_name] = atlas
	return atlas

static func item_icon(key: String) -> Texture2D:
	var icon_name: String = CATEGORY_ICONS.get(key, TroopCatalog.get_icon_name(key))
	return icon(icon_name) if not icon_name.is_empty() else null
