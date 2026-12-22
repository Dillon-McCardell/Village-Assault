extends Node2D

const DURATION := 0.72
const ACCEPT_COLOR := Color("57ff96")
const REJECT_COLOR := Color("ff6266")
const INK := Color("101b29", 0.94)

var accepted := false
var _elapsed := 0.0

func _ready() -> void:
	hide()
	set_process(false)

func play(center: Vector2, success: bool) -> void:
	global_position = center
	accepted = success
	_elapsed = 0.0
	show()
	set_process(true)
	queue_redraw()

func _process(delta: float) -> void:
	_elapsed += delta
	if _elapsed >= DURATION:
		hide()
		set_process(false)
		return
	queue_redraw()

func _draw() -> void:
	# Follow the tile as the camera pans, keeping the glyph legible at any zoom.
	var t := _elapsed / DURATION
	var fade := 1.0 - smoothstep(0.6, 1.0, t)
	var pop := 0.8 + 0.2 * smoothstep(0.0, 0.12, t) + 0.12 * sin(PI * minf(t / 0.32, 1.0))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE * pop / get_canvas_transform().get_scale())
	var tint := ACCEPT_COLOR if accepted else REJECT_COLOR
	var ripple := Color(tint, 0.85 * (1.0 - t))
	draw_arc(Vector2.ZERO, 12.0 + 14.0 * (1.0 - (1.0 - t) ** 2), 0, TAU, 48, ripple, 2.0, true)
	tint.a = fade
	draw_circle(Vector2.ZERO, 13.0, Color(INK, INK.a * fade), true, -1.0, true)
	draw_arc(Vector2.ZERO, 11.0, 0, TAU, 48, tint, 2.0, true)
	if accepted:
		draw_polyline(PackedVector2Array([Vector2(-6, 0), Vector2(-2, 4), Vector2(6, -5)]), tint, 3.0, true)
	else:
		draw_line(Vector2(-4, -4), Vector2(4, 4), tint, 3.0, true)
		draw_line(Vector2(-4, 4), Vector2(4, -4), tint, 3.0, true)
