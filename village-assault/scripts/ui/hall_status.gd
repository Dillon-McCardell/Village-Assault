extends Control

const Hall = preload("res://scripts/structures/village_hall.gd")
var _halls: Array[Hall] = []

func track(hall: Hall) -> void:
	_halls.append(hall)
	hall.health_changed.connect(queue_redraw)
	queue_redraw()

## Drawn with the project theme: the wooden panel, pixel font and inset bars.
func _draw() -> void:
	var font := get_theme_font("font", "Label")
	draw_style_box(get_theme_stylebox("panel", "PanelContainer"), Rect2(Vector2.ZERO, size))
	var track := get_theme_stylebox("normal", "LineEdit")
	var outline := get_theme_color("font_outline_color", "Label")
	for i in range(_halls.size()):
		var hall := _halls[i]
		var y := 10 + i * 44
		var tint := hall.team_color() if hall.is_alive() else Color("a3a9b1")
		var title := GameState.get_team_name(hall.team) + " Hall"
		var hp := "%d / %d" % [hall.current_health, hall.max_health] if hall.is_alive() else "Destroyed"
		draw_string_outline(font, Vector2(14, y + 18), title, HORIZONTAL_ALIGNMENT_LEFT, -1, 20, 2, outline)
		draw_string(font, Vector2(14, y + 18), title, HORIZONTAL_ALIGNMENT_LEFT, -1, 20, tint)
		draw_string_outline(font, Vector2(14, y + 18), hp, HORIZONTAL_ALIGNMENT_RIGHT, size.x - 28, 20, 2, outline)
		draw_string(font, Vector2(14, y + 18), hp, HORIZONTAL_ALIGNMENT_RIGHT, size.x - 28, 20, get_theme_color("font_color", "Label"))
		var bar := Rect2(12, y + 24, size.x - 24, 14)
		draw_style_box(track, bar)
		var fill := bar.grow(-4)
		fill.size.x *= float(hall.current_health) / hall.max_health
		if fill.size.x > 0.0:
			draw_rect(fill, tint)
			draw_rect(Rect2(fill.position, Vector2(fill.size.x, 2)), tint.lightened(0.35))
