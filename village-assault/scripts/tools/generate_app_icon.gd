extends SceneTree

## Draws the application icon from the Grunt's own sprite, so it follows his art.
##
##   /Applications/Godot.app/Contents/MacOS/Godot --headless --path village-assault \
##       --script res://scripts/tools/generate_app_icon.gd

const SHEET_PATH: String = "res://assets/troops/grunt_lvl1.png"
const ICON_PATH: String = "res://assets/app_icon.png"
## All of him in the first idle frame, with his feet on the bottom edge.
const GRUNT := Rect2i(5, 13, 22, 19)
## The icon is drawn on a coarse grid and scaled up, to keep the pixels chunky.
const UNITS: int = 64
const PIXELS_PER_UNIT: int = 16
## macOS icons leave this margin around a rounded square.
const MARGIN: int = 6
const CORNER: int = 11
const GROUND_Y: int = 47
const SKY := Color8(79, 143, 202)
const GRASS := Color8(98, 178, 62)
const GRASS_DARK := Color8(58, 122, 38)
const SOIL := Color8(107, 66, 38)
const OUTLINE := Color8(36, 21, 9)

func _init() -> void:
	var icon := Image.create(UNITS, UNITS, false, Image.FORMAT_RGBA8)
	for y in range(UNITS):
		for x in range(UNITS):
			var depth := _depth_inside(x, y)
			if depth >= 0:
				icon.set_pixel(x, y, OUTLINE if depth < 2 else _backdrop(x, y))
	var sheet := Image.load_from_file(ProjectSettings.globalize_path(SHEET_PATH))
	var grunt := sheet.get_region(GRUNT)
	grunt.resize(GRUNT.size.x * 2, GRUNT.size.y * 2, Image.INTERPOLATE_NEAREST)
	icon.blend_rect(
		grunt, Rect2i(Vector2i.ZERO, grunt.get_size()),
		Vector2i((UNITS - grunt.get_width()) / 2, GROUND_Y + 1 - grunt.get_height())
	)
	icon.resize(UNITS * PIXELS_PER_UNIT, UNITS * PIXELS_PER_UNIT, Image.INTERPOLATE_NEAREST)
	icon.save_png(ProjectSettings.globalize_path(ICON_PATH))
	quit()

## Units between a pixel and the edge of the rounded square, negative outside it.
func _depth_inside(x: int, y: int) -> int:
	var edge := mini(mini(x, UNITS - 1 - x), mini(y, UNITS - 1 - y)) - MARGIN
	var low := MARGIN + CORNER
	var high := UNITS - 1 - low
	var corner := Vector2(x - clampi(x, low, high), y - clampi(y, low, high))
	if corner.x != 0 and corner.y != 0:
		return floori(CORNER + 0.5 - corner.length())
	return edge

func _backdrop(x: int, y: int) -> Color:
	var blade := (x * 7 + x / 3) % 3
	if y < GROUND_Y:
		return SKY
	if y < GROUND_Y + 3:
		return GRASS
	return GRASS_DARK if y < GROUND_Y + 4 + blade else SOIL
