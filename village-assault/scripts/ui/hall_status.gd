extends Control

const Hall = preload("res://scripts/structures/village_hall.gd")
var _halls: Array[Hall] = []

func track(hall: Hall) -> void:
	_halls.append(hall)
	hall.health_changed.connect(queue_redraw)
	queue_redraw()

func _draw() -> void:
	var font := ThemeDB.fallback_font
	var panel := StyleBoxFlat.new()
	panel.bg_color = Color("111a29f2")
	panel.set_corner_radius_all(6)
	draw_style_box(panel, Rect2(Vector2.ZERO, size))
	for i in range(_halls.size()):
		var hall := _halls[i]
		var y := 8 + i * 44
		var tint := hall.team_color() if hall.is_alive() else Color("a3a9b1")
		var title := GameState.get_team_name(hall.team) + " Hall"
		var hp := "%d / %d" % [hall.current_health, hall.max_health] if hall.is_alive() else "Destroyed"
		draw_string(font, Vector2(12, y + 16), title, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, tint)
		draw_string(font, Vector2(12, y + 16), hp, HORIZONTAL_ALIGNMENT_RIGHT, size.x - 24, 14)
		var bar := Rect2(12, y + 23, size.x - 24, 7)
		draw_rect(bar, Color("394359"))
		bar.size.x *= float(hall.current_health) / hall.max_health
		draw_rect(bar, tint)
