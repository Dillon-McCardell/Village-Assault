extends SceneTree

## Regenerates the pixel art UI: frame atlas, icon strip and project Theme.
##
##   /Applications/Godot.app/Contents/MacOS/Godot --headless --path village-assault \
##       --script res://scripts/tools/generate_ui_art.gd
##
## Art is authored on a unit grid and written at SCALE pixels per unit so 9-slice
## borders stay crisp at the game's UI size. Colors follow the terrain tiles.

const UI_ART: GDScript = preload("res://scripts/ui/ui_art.gd")
const SCALE: int = 2
const FRAME_UNITS: int = 16
const ICON_UNITS: int = 12
const FRAMES_PATH: String = "res://assets/ui/ui_frames.png"
const THEME_PATH: String = "res://assets/ui/ui_theme.tres"
const FONT_PATH: String = "res://assets/ui/fonts/Jersey10-Regular.ttf"

const PALETTE := {
	"o": Color8(36, 21, 9),
	"B": Color8(107, 66, 38),
	"n": Color8(138, 90, 50),
	"b": Color8(168, 112, 60),
	"s": Color8(214, 218, 226),
	"S": Color8(154, 162, 178),
	"d": Color8(94, 102, 120),
	"g": Color8(232, 172, 28),
	"G": Color8(255, 216, 72),
	"y": Color8(168, 112, 14),
	"r": Color8(200, 70, 58),
	"R": Color8(130, 38, 31),
	"e": Color8(98, 178, 62),
	"E": Color8(58, 122, 38),
	"w": Color8(244, 236, 216),
	"W": Color8(200, 188, 156),
	"u": Color8(74, 134, 208),
	"U": Color8(44, 90, 152),
	"k": Color8(58, 42, 30),
	"t": Color8(184, 162, 122),
	"T": Color8(138, 118, 86),
	# Troop sprite colors, from tools/art/draw_grunt.lua.
	"1": Color8(201, 210, 222),
	"2": Color8(248, 251, 255),
	"3": Color8(146, 157, 176),
	"4": Color8(91, 100, 120),
	"5": Color8(255, 186, 73),
	"6": Color8(184, 117, 42),
	"7": Color8(247, 207, 163),
	"8": Color8(196, 104, 47),
	"9": Color8(239, 143, 124),
	# The Brute's beard, from tools/art/draw_brute.lua.
	"h": Color8(139, 129, 120),
	"j": Color8(94, 86, 80),
	"J": Color8(61, 56, 55),
	# The Ranger's hair, skin and fur, from tools/art/draw_ranger.lua.
	"q": Color8(141, 79, 53),
	"a": Color8(223, 162, 119),
	"l": Color8(201, 142, 84),
	"L": Color8(224, 196, 147),
	"v": Color8(165, 102, 62),
	"V": Color8(98, 56, 44),
}

const TEXT := Color8(246, 231, 193)
const TEXT_HOVER := Color8(255, 243, 208)
const TEXT_PRESSED := Color8(255, 216, 72)
const TEXT_DISABLED := Color8(154, 144, 136)
const TEXT_DARK := Color8(42, 26, 16)
const OUTLINE := Color8(36, 21, 9)

## Frame recipes: fill, light rim (top/left), dark rim (bottom/right), outline.
const FRAMES := {
	"panel": {"fill": Color8(58, 38, 24, 240), "light": Color8(176, 124, 72), "dark": Color8(91, 58, 34), "border": 4, "rivets": true},
	"button_normal": {"fill": Color8(138, 90, 50), "light": Color8(201, 154, 94), "dark": Color8(91, 58, 34), "border": 3},
	"button_hover": {"fill": Color8(160, 108, 62), "light": Color8(224, 176, 112), "dark": Color8(107, 70, 40), "border": 3},
	"button_pressed": {"fill": Color8(104, 66, 38), "light": Color8(74, 46, 26), "dark": Color8(150, 104, 58), "border": 3, "gold": true},
	"button_disabled": {"fill": Color8(92, 86, 80), "light": Color8(122, 116, 108), "dark": Color8(66, 62, 58), "border": 3},
	"parchment": {"fill": Color8(232, 211, 162), "light": Color8(246, 231, 193), "dark": Color8(196, 168, 112), "border": 3},
	"inset": {"fill": Color8(42, 28, 18), "light": Color8(74, 46, 26), "dark": Color8(150, 104, 58), "border": 3},
	"grabber": {"fill": Color8(232, 172, 28), "light": Color8(255, 216, 72), "dark": Color8(168, 112, 14), "border": 2},
	# Near-white so a modulate tint (e.g. health color) reads through.
	"bar_fill": {"fill": Color8(232, 226, 214), "light": Color8(255, 255, 255), "dark": Color8(180, 172, 158), "border": 2},
}
const FRAME_ORDER: Array[String] = [
	"panel", "button_normal", "button_hover", "button_pressed", "button_disabled",
	"parchment", "inset", "grabber", "bar_fill",
]

const ICONS := {
	"move": [
		"............",
		"....bbbb....",
		"....bnnb....",
		"....bnnb....",
		"....bnnb....",
		"....bnnb....",
		"....bnnbb...",
		"....bnnnnbb.",
		"...bnnnnnnnb",
		"...bnnnnnnnb",
		"...BBBBBBBBB",
		"............",
	],
	"advance": [
		"..........ss",
		".........sSs",
		"........sSs.",
		".......sSs..",
		"......sSs...",
		".....sSs....",
		"..g.sSs.....",
		"..ggSs......",
		"...gg.......",
		"..nnyg......",
		".nn..g......",
		"bn..........",
	],
	"defend": [
		"..dddddddd..",
		".dsssssSSSd.",
		".dsuuuuuuSd.",
		".dsuuGGuuSd.",
		".dsuGGGGuSd.",
		".dsuuGGuuSd.",
		".dsuuGGuuSd.",
		"..dsuuuuSd..",
		"..dsuuuuSd..",
		"...dsuuSd...",
		"....dssd....",
		".....dd.....",
	],
	"retreat": [
		"............",
		".nwwwwwww...",
		".nwwwwwwwW..",
		".nwwwwwwwwW.",
		".nwwwwwwwW..",
		".nwwwwwww...",
		".n..........",
		".n..........",
		".n..........",
		".n..........",
		".n..........",
		"nnn.........",
	],
	"role": [
		"....SSSS....",
		"..S.SSSS.S..",
		".SSSSddSSSS.",
		"..SSd..dSS..",
		".SSd....dSS.",
		"SSSd....dSSS",
		"SSSd....dSSS",
		".SSd....dSS.",
		"..SSd..dSS..",
		".SSSSddSSSS.",
		"..S.SSSS.S..",
		"....SSSS....",
	],
	# The level 1 Grunt's head, copied pixel for pixel from grunt_lvl1.aseprite.
	"grunt": [
		"............",
		"............",
		"....1133....",
		"..11155333..",
		".1221553333.",
		".1211553334.",
		"655555555556",
		".872o73372o.",
		".872o73372o.",
		"..977o2o79..",
		"............",
		"............",
	],
	# The level 1 Ranger's head and fur collar, after ranger_lvl1.aseprite.
	"ranger": [
		"...888888...",
		".88ll88888q.",
		"88l88888888q",
		"88887777888q",
		"88788878888q",
		"87772o772o7q",
		"87772o772o7a",
		"87777779777a",
		"877777qq77a.",
		"88a777777a..",
		"llLlllLlvVV.",
		"llvvllvvvVV.",
	],
	# The level 1 Brute's helm and beard, from brute_lvl1.aseprite.
	"brute": [
		"....1133....",
		"..11113333..",
		".1121133334.",
		".12111338344",
		"311111338334",
		"843434334844",
		".oooooo3ooo.",
		".oooooo4ooo.",
		".hhjJjjJjjJ.",
		".hjJjjJjjJj.",
		"..jjjJjjJj..",
		"....jJjjJ...",
	],
	"scout": [
		"..........ww",
		"........wwwW",
		".......wwwW.",
		"......wwwW..",
		".....wwwW...",
		"....wwwW....",
		"...wwwW.....",
		"..wwwW......",
		"..wWW.......",
		".n..........",
		"n...........",
		"............",
	],
	# The level 1 Miner's face under his hat, after miner_lvl1.aseprite.
	"miner": [
		"...bbbbBB...",
		"...uuuuUU...",
		"...uuuuUU...",
		"bbbbbbbbbBBB",
		".B72277777B.",
		"..72o77oo7..",
		".2227999722.",
		".2222992221.",
		".222oooo221.",
		".1222oo2221.",
		"..12222211..",
		"...112211...",
	],
	"mining": [
		"...SSSSSS...",
		".SSddddddSS.",
		"SS...nn...SS",
		"S....nn....S",
		".....nn.....",
		".....nn.....",
		".....nn.....",
		".....nn.....",
		".....nn.....",
		".....nn.....",
		".....BB.....",
		"............",
	],
	"health": [
		"............",
		"..rrr..rrr..",
		".rwrrrrrrrr.",
		".rwrrrrrrrr.",
		".rrrrrrrrrR.",
		"..rrrrrrrR..",
		"...rrrrrR...",
		"....rrrR....",
		".....rR.....",
		"............",
		"............",
		"............",
	],
	"turret": [
		"..T.T..T.T..",
		"..tttttttt..",
		"..tTttttTt..",
		"...tttttt...",
		"...tTkktt...",
		"...ttkktt...",
		"...tttttt...",
		"...tTttTt...",
		"...tttttt...",
		"..tttttttt..",
		".tTttttttTt.",
		"............",
	],
	"defense": [
		".tt.tt.tt.t.",
		".tttttttttt.",
		".tTtttTtttt.",
		".ttttTttttT.",
		".tTtttttTtt.",
		".ttttTttttt.",
		".TtttttTttt.",
		".tttTttttTt.",
		".tTttttTttt.",
		".tttttttttt.",
		"............",
		"............",
	],
	"troops": [
		".n..........",
		".nrrrrrrr...",
		".nrrGrrrr...",
		".nrGGGrrr...",
		".nrrGrrrr...",
		".nrrrrrrr...",
		".nrrr.rrr...",
		".nrr...rr...",
		".n..........",
		".n..........",
		".n..........",
		"nnn.........",
	],
	"shop": [
		"....nnn.....",
		".....n......",
		"....nnn.....",
		"...nbbbn....",
		"..nbbbbbn...",
		".nbbbGbbbn..",
		".nbbGGGbbn..",
		".nbbbGbbbn..",
		".nbbbbbbbn..",
		"..nnnnnnn...",
		"............",
		"............",
	],
	"chevron_down": [
		"............",
		"............",
		"............",
		".ww......ww.",
		"..ww....ww..",
		"...ww..ww...",
		"....wwww....",
		".....ww.....",
		"............",
		"............",
		"............",
		"............",
	],
	"confirm": [
		"............",
		"..........ee",
		".........ee.",
		"........ee..",
		".......ee...",
		"ee....ee....",
		".ee..ee.....",
		"..eeee......",
		"...ee.......",
		"............",
		"............",
		"............",
	],
	"cancel": [
		"............",
		".rr......rr.",
		"..rr....rr..",
		"...rr..rr...",
		"....rrrr....",
		".....rr.....",
		"....rrrr....",
		"...rr..rr...",
		"..rr....rr..",
		".rr......rr.",
		"............",
		"............",
	],
	"dig": [
		".........nn.",
		"........nn..",
		".......nn...",
		"......nn....",
		".....nn.....",
		"...dnn......",
		"..dSSd......",
		".dSsSSd.....",
		".dSSSSd.....",
		"..dSSd......",
		"...dd.......",
		"............",
	],
	"harvest": [
		"............",
		"............",
		"....gGG.....",
		"...gGGGg....",
		"..ggGgggy...",
		".gggggggyy..",
		".ygggggyyy..",
		"..yyyyyyy...",
		"............",
		"............",
		"............",
		"............",
	],
}
## Icons that reuse another icon's pixels.
const ICON_ALIASES := {"attack": "advance", "armor": "defend"}

## Pass `-- theme` after the PNGs have been imported to rebuild the Theme.
func _init() -> void:
	if OS.get_cmdline_user_args().has("theme"):
		var error := ResourceSaver.save(_build_theme(), THEME_PATH)
		print("saved %s (error %d)" % [THEME_PATH, error])
		quit(error)
		return
	_paint_frames().save_png(ProjectSettings.globalize_path(FRAMES_PATH))
	_paint_icons().save_png(ProjectSettings.globalize_path(UI_ART.ICONS_PATH))
	print("painted %s and %s" % [FRAMES_PATH, UI_ART.ICONS_PATH])
	quit()

func _frame_box(frame_name: String, content_margin: float = -1.0) -> StyleBoxTexture:
	var cell := FRAME_UNITS * SCALE
	var box := StyleBoxTexture.new()
	box.texture = load(FRAMES_PATH) as Texture2D
	box.region_rect = Rect2(FRAME_ORDER.find(frame_name) * cell, 0, cell, cell)
	var margin := float(int(FRAMES[frame_name]["border"]) * SCALE)
	box.texture_margin_left = margin
	box.texture_margin_top = margin
	box.texture_margin_right = margin
	box.texture_margin_bottom = margin
	box.set_content_margin_all(margin + 4.0 if content_margin < 0.0 else content_margin)
	return box

func _build_theme() -> Theme:
	var theme := Theme.new()
	# One design pixel (2 px at size 20) of extra tracking leaves room for the
	# outline, so neighbouring letters' outlines don't fuse.
	var font := FontVariation.new()
	font.base_font = load(FONT_PATH) as Font
	font.spacing_glyph = 2
	theme.default_font = font
	## Jersey 10 sits on a 10 px grid: sizes that are multiples of 10 stay crisp.
	theme.default_font_size = 20

	var panel := _frame_box("panel", 12.0)
	for type_name in ["PanelContainer", "Panel"]:
		theme.set_stylebox("panel", type_name, panel)
	theme.set_stylebox("panel", "PopupPanel", panel)

	for type_name in ["Button", "OptionButton", "MenuButton"]:
		theme.set_stylebox("normal", type_name, _frame_box("button_normal", 8.0))
		theme.set_stylebox("hover", type_name, _frame_box("button_hover", 8.0))
		theme.set_stylebox("pressed", type_name, _frame_box("button_pressed", 8.0))
		theme.set_stylebox("hover_pressed", type_name, _frame_box("button_pressed", 8.0))
		theme.set_stylebox("disabled", type_name, _frame_box("button_disabled", 8.0))
		theme.set_stylebox("focus", type_name, StyleBoxEmpty.new())
		theme.set_color("font_color", type_name, TEXT)
		theme.set_color("font_hover_color", type_name, TEXT_HOVER)
		theme.set_color("font_pressed_color", type_name, TEXT_PRESSED)
		theme.set_color("font_hover_pressed_color", type_name, TEXT_PRESSED)
		theme.set_color("font_focus_color", type_name, TEXT)
		theme.set_color("font_disabled_color", type_name, TEXT_DISABLED)
		theme.set_color("font_outline_color", type_name, OUTLINE)
		theme.set_constant("outline_size", type_name, 2)
		theme.set_constant("h_separation", type_name, 6)

	# Check boxes keep a plain row; only their box is pixel art.
	theme.set_icon("unchecked", "CheckBox", _check_icon(false))
	theme.set_icon("checked", "CheckBox", _check_icon(true))
	for state in ["normal", "hover", "pressed", "hover_pressed", "disabled", "focus"]:
		theme.set_stylebox(state, "CheckBox", StyleBoxEmpty.new())
	theme.set_color("font_color", "CheckBox", TEXT)
	theme.set_color("font_hover_color", "CheckBox", TEXT_HOVER)
	theme.set_color("font_pressed_color", "CheckBox", TEXT)
	theme.set_color("font_hover_pressed_color", "CheckBox", TEXT_HOVER)
	theme.set_color("font_outline_color", "CheckBox", OUTLINE)
	theme.set_constant("outline_size", "CheckBox", 2)

	theme.set_color("font_color", "Label", TEXT)
	theme.set_color("font_outline_color", "Label", OUTLINE)
	theme.set_constant("outline_size", "Label", 2)

	theme.set_stylebox("normal", "LineEdit", _frame_box("inset", 8.0))
	theme.set_stylebox("focus", "LineEdit", _frame_box("button_pressed", 8.0))
	theme.set_stylebox("read_only", "LineEdit", _frame_box("inset", 8.0))
	theme.set_color("font_color", "LineEdit", TEXT)
	theme.set_color("caret_color", "LineEdit", PALETTE["G"])
	theme.set_stylebox("normal", "TextEdit", _frame_box("inset", 6.0))
	theme.set_stylebox("read_only", "TextEdit", _frame_box("inset", 6.0))
	theme.set_stylebox("focus", "TextEdit", _frame_box("inset", 6.0))
	theme.set_color("font_color", "TextEdit", TEXT)
	theme.set_color("font_readonly_color", "TextEdit", TEXT.darkened(0.15))

	var track := _frame_box("inset", 0.0)
	track.content_margin_top = 4.0
	track.content_margin_bottom = 4.0
	theme.set_stylebox("slider", "HSlider", track)
	theme.set_stylebox("grabber_area", "HSlider", _frame_box("grabber", 0.0))
	theme.set_stylebox("grabber_area_highlight", "HSlider", _frame_box("grabber", 0.0))
	theme.set_icon("grabber", "HSlider", _knob_icon(false))
	theme.set_icon("grabber_highlight", "HSlider", _knob_icon(true))

	for type_name in ["VScrollBar", "HScrollBar"]:
		theme.set_stylebox("scroll", type_name, _frame_box("inset", 2.0))
		theme.set_stylebox("grabber", type_name, _frame_box("button_normal", 2.0))
		theme.set_stylebox("grabber_highlight", type_name, _frame_box("button_hover", 2.0))
		theme.set_stylebox("grabber_pressed", type_name, _frame_box("button_pressed", 2.0))

	for type_name in ["VSeparator", "HSeparator"]:
		var line := StyleBoxLine.new()
		line.color = FRAMES["panel"]["light"]
		line.thickness = 2
		line.vertical = type_name == "VSeparator"
		theme.set_stylebox("separator", type_name, line)

	theme.set_stylebox("background", "ProgressBar", _frame_box("inset", 0.0))
	theme.set_stylebox("fill", "ProgressBar", _frame_box("bar_fill", 0.0))
	theme.set_color("font_color", "ProgressBar", TEXT)

	theme.set_stylebox("panel", "TooltipPanel", _frame_box("parchment", 8.0))
	theme.set_color("font_color", "TooltipLabel", TEXT_DARK)
	theme.set_color("font_outline_color", "TooltipLabel", Color(0, 0, 0, 0))
	return theme

func _check_icon(checked: bool) -> ImageTexture:
	var units := 9
	var image := Image.create(units * SCALE, units * SCALE, false, Image.FORMAT_RGBA8)
	image.fill(Color(0, 0, 0, 0))
	for x in range(units):
		for y in range(units):
			var edge := mini(mini(x, y), mini(units - 1 - x, units - 1 - y))
			var color: Color = OUTLINE if edge == 0 else FRAMES["inset"]["fill"]
			if edge == 1:
				color = FRAMES["panel"]["dark"]
			_fill_unit(image, Vector2i.ZERO, Vector2i(x, y), color)
	if checked:
		for unit in [Vector2i(2, 4), Vector2i(3, 5), Vector2i(4, 6), Vector2i(5, 5), Vector2i(6, 4), Vector2i(6, 3), Vector2i(7, 2), Vector2i(3, 4), Vector2i(4, 5), Vector2i(5, 4)]:
			_fill_unit(image, Vector2i.ZERO, unit, PALETTE["G"])
	return ImageTexture.create_from_image(image)

func _knob_icon(highlight: bool) -> ImageTexture:
	var units := 8
	var image := Image.create(units * SCALE, units * SCALE, false, Image.FORMAT_RGBA8)
	image.fill(Color(0, 0, 0, 0))
	var center := Vector2(3.5, 3.5)
	for x in range(units):
		for y in range(units):
			var distance := (Vector2(x, y) - center).length()
			if distance > 3.9:
				continue
			var color: Color = OUTLINE if distance > 2.9 else (PALETTE["G"] if highlight else PALETTE["g"])
			_fill_unit(image, Vector2i.ZERO, Vector2i(x, y), color)
	return ImageTexture.create_from_image(image)

func _fill_unit(image: Image, origin: Vector2i, unit: Vector2i, color: Color) -> void:
	for dx in range(SCALE):
		for dy in range(SCALE):
			image.set_pixel(origin.x + unit.x * SCALE + dx, origin.y + unit.y * SCALE + dy, color)

func _paint_frames() -> Image:
	var cell := FRAME_UNITS * SCALE
	var image := Image.create(cell * FRAME_ORDER.size(), cell, false, Image.FORMAT_RGBA8)
	image.fill(Color(0, 0, 0, 0))
	for index in range(FRAME_ORDER.size()):
		_paint_frame(image, Vector2i(index * cell, 0), FRAMES[FRAME_ORDER[index]])
	return image

func _paint_frame(image: Image, origin: Vector2i, recipe: Dictionary) -> void:
	var last := FRAME_UNITS - 1
	var border: int = recipe["border"]
	for x in range(FRAME_UNITS):
		for y in range(FRAME_UNITS):
			# Rounded corners: skip the outermost corner unit.
			if (x == 0 or x == last) and (y == 0 or y == last):
				continue
			var color: Color = recipe["fill"]
			var edge: int = mini(mini(x, y), mini(last - x, last - y))
			if edge == 0:
				color = OUTLINE
			elif edge < border - 1:
				# Bevel: light where the nearest side is top or left.
				var nearest_light: bool = mini(x, y) <= mini(last - x, last - y)
				color = recipe["light"] if nearest_light else recipe["dark"]
			elif edge == border - 1:
				color = OUTLINE.lerp(recipe["fill"], 0.45)
			if recipe.get("gold", false) and edge == 1:
				color = PALETTE["g"]
			_fill_unit(image, origin, Vector2i(x, y), color)
	if recipe.get("rivets", false):
		for corner in [Vector2i(2, 2), Vector2i(last - 2, 2), Vector2i(2, last - 2), Vector2i(last - 2, last - 2)]:
			_fill_unit(image, origin, corner, PALETTE["G"])

func _paint_icons() -> Image:
	var names: Array[String] = UI_ART.ICON_NAMES
	var image := Image.create(UI_ART.ICON_SIZE * names.size(), UI_ART.ICON_SIZE, false, Image.FORMAT_RGBA8)
	image.fill(Color(0, 0, 0, 0))
	for index in range(names.size()):
		var icon_name: String = names[index]
		var origin := Vector2i(index * UI_ART.ICON_SIZE, 0)
		if icon_name == "coin":
			_paint_icon_grid(image, origin, _coin_grid())
			continue
		var source: String = ICON_ALIASES.get(icon_name, icon_name)
		if icon_name == "close":
			source = "cancel"
		var rows: Array = ICONS[source]
		var grid := _grid_from_rows(rows)
		if icon_name == "close":
			grid = _recolor(grid, "r", "w")
		_paint_icon_grid(image, origin, grid)
	return image

func _grid_from_rows(rows: Array) -> Array:
	assert(rows.size() == ICON_UNITS)
	var grid: Array = []
	for row in rows:
		assert(String(row).length() == ICON_UNITS, "icon row '%s'" % row)
		grid.append(Array(String(row).split("")))
	return grid

func _recolor(grid: Array, from: String, to: String) -> Array:
	var result: Array = []
	for row in grid:
		var new_row: Array = []
		for key in row:
			new_row.append(to if key == from else key)
		result.append(new_row)
	return result

func _coin_grid() -> Array:
	var grid: Array = []
	var center := Vector2(5.5, 5.5)
	for y in range(ICON_UNITS):
		var row: Array = []
		for x in range(ICON_UNITS):
			var offset := Vector2(x, y) - center
			var key := "."
			if offset.length() <= 5.0:
				key = "g"
				if offset.x + offset.y < -3.5:
					key = "G"
				elif offset.x + offset.y > 3.5:
					key = "y"
				if offset.length() <= 2.6 and offset.length() > 1.6:
					key = "y"
			row.append(key)
		grid.append(row)
	return grid

## Paints the grid with a dark outline around every filled unit.
func _paint_icon_grid(image: Image, origin: Vector2i, grid: Array) -> void:
	for y in range(ICON_UNITS):
		for x in range(ICON_UNITS):
			if grid[y][x] != ".":
				continue
			for dy in range(-1, 2):
				for dx in range(-1, 2):
					var nx := x + dx
					var ny := y + dy
					if nx >= 0 and ny >= 0 and nx < ICON_UNITS and ny < ICON_UNITS and grid[ny][nx] != ".":
						_fill_unit(image, origin, Vector2i(x, y), OUTLINE)
	for y in range(ICON_UNITS):
		for x in range(ICON_UNITS):
			var key: String = grid[y][x]
			if key != ".":
				_fill_unit(image, origin, Vector2i(x, y), PALETTE[key])
