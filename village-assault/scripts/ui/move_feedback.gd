extends Node2D

const DURATION := 0.72
# Match the Hall's dark outline, gold fittings, and warm highlights.
const INK := Color("241f31")
const LIGHT := Color("f4d7a0")
const GOLD := Color("ffba49")
const BRONZE := Color("a5663e")
const SHIELD_ROW_WIDTHS := [11, 15, 17, 17, 17, 17, 17, 17, 17, 15, 15, 13, 11, 9, 7, 5, 3]
const CHECK := [
	".......##",
	"......###",
	".....###.",
	"##..###..",
	"#######..",
	".#####...",
	"..###....",
]
const CROSS := [
	"##.....##",
	"###...###",
	".###.###.",
	"...###...",
	".###.###.",
	"###...###",
	"##.....##",
]
const SPARK_DIRECTIONS := [Vector2(-1, -1), Vector2(1, -1), Vector2(-1, 1), Vector2(1, 1)]
## The shield's art spans rows -8..8; lifting it 9 art pixels puts the bottom
## edge of its tip exactly on the node's position, the clicked point.
const TIP_LIFT := 9.0

var accepted := false
var _elapsed := 0.0

func _ready() -> void:
	hide()
	set_process(false)

## Plays the marker with the shield's bottom tip on `point`.
func play(point: Vector2, success: bool) -> void:
	global_position = point
	accepted = success
	_elapsed = 0.0
	modulate.a = 1.0
	show()
	set_process(true)
	queue_redraw()

func _process(delta: float) -> void:
	_elapsed += delta
	if _elapsed >= DURATION:
		hide()
		set_process(false)
		return
	modulate.a = 1.0 - smoothstep(0.5, DURATION, _elapsed)
	queue_redraw()

func _draw() -> void:
	# Keep whole screen pixels at each zoom, with the shield's tip on the click.
	var canvas_scale := get_canvas_transform().get_scale()
	var pixel_size := clampf(roundf(canvas_scale.x), 2.0, 3.0)
	var hop := 2.0 if _elapsed < 0.06 else (1.0 if _elapsed < 0.13 else 0.0)
	draw_set_transform(Vector2(0, -(hop + TIP_LIFT) * pixel_size / canvas_scale.y), 0.0,
		Vector2.ONE * pixel_size / canvas_scale)
	var enamel := Color("397557") if accepted else Color("ab3841")
	var shadow := enamel.darkened(0.34)
	for row in range(SHIELD_ROW_WIDTHS.size()):
		var width: int = SHIELD_ROW_WIDTHS[row]
		var x := -(width >> 1)
		var y := row - 8
		draw_rect(Rect2(x, y, width, 1), INK)
		if row == 0 or row == SHIELD_ROW_WIDTHS.size() - 1:
			continue
		draw_rect(Rect2(x + 1, y, width - 2, 1), GOLD if row < 9 else BRONZE)
		if row >= 2 and width > 5:
			draw_rect(Rect2(x + 2, y, width - 4, 1), enamel if row < 10 else shadow)
	draw_rect(Rect2(-5, -7, 11, 1), LIGHT)
	var glyph := CHECK if accepted else CROSS
	_draw_glyph(glyph, Vector2(0, 1), INK)
	_draw_glyph(glyph, Vector2.ZERO, Color("bce982") if accepted else Color("ffd2b8"))
	_draw_sparks()

func _draw_glyph(glyph: Array, offset: Vector2, color: Color) -> void:
	for y in range(glyph.size()):
		var row: String = glyph[y]
		for x in range(row.length()):
			if row[x] == "#":
				draw_rect(Rect2(Vector2(x - 4, y - 4) + offset, Vector2.ONE), color)

func _draw_sparks() -> void:
	if _elapsed >= 0.32:
		return
	var distance := 10.0 + floorf(_elapsed * 16.0)
	for direction in SPARK_DIRECTIONS:
		var corner: Vector2 = direction * distance
		draw_rect(Rect2(corner + Vector2(-1, 0), Vector2(3, 1)), GOLD)
		draw_rect(Rect2(corner + Vector2(0, -1), Vector2(1, 3)), LIGHT)
