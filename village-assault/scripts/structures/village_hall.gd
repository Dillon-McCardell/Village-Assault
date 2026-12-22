extends "res://scripts/structures/structure.gd"

const INK := Color("241f31")
const TIMBER := Color("62382c")
const STONE := Color("aaa4a0")
const LIGHT := Color("f4d7a0")
const GOLD := Color("ffba49")

var _hit_flash: Tween

func _ready() -> void:
	super._ready()
	health_changed.connect(_refresh_damage)

func _refresh_damage() -> void:
	queue_redraw()
	if _hit_flash != null:
		_hit_flash.kill()
	modulate = Color.WHITE
	if is_alive() and current_health < max_health:
		modulate = Color(1.7, 1.45, 1.25)
		_hit_flash = create_tween()
		_hit_flash.tween_property(self, "modulate", Color.WHITE, 0.16)

func place(foundation: Rect2i, tile_size: int) -> void:
	var width := float(foundation.size.x * tile_size)
	position = Vector2(foundation.position * tile_size) + Vector2(width * 0.5, 0)
	scale = Vector2(width / 48.0, tile_size / 16.0)
	# The flag and roof ornament are decorative. Attack the inhabited floors.
	attack_rect = Rect2(position - Vector2(width * 0.5, tile_size * 2), Vector2(width, tile_size * 2))

func team_color() -> Color:
	return Color("57caff") if team == GameState.Team.LEFT else Color("ff8066")

# Pixel coordinates relative to the center of the foundation, positive y upward.
func _block(x: int, y: int, w: int, h: int, color: Color) -> void:
	draw_rect(Rect2(x, -y - h, w, h), color)

func _draw() -> void:
	var roof := Color("28569b") if team == GameState.Team.LEFT else Color("ab3841")
	var trim := team_color()
	_block(-24, 0, 48, 4, INK)
	_block(-23, 1, 46, 2, STONE)
	if not is_alive():
		for x in [-21, -16, -12, -6, 1, 6, 12, 16]:
			var h: int = 3 + absi(x * 7) % 6
			_block(x, 2, 6, h, INK)
			_block(x + 1, 3, 4, h - 2, STONE if x < 0 else TIMBER)
		_block(-4, 3, 9, 2, roof)
		return

	# Stone plinth, timber wings and shuttered windows.
	_block(-22, 3, 44, 18, INK)
	_block(-21, 4, 42, 15, TIMBER)
	for x in [-20, 10]:
		_block(x, 6, 10, 11, LIGHT)
		_block(x, 4, 10, 2, STONE)
		_block(x + 2, 8, 6, 8, INK)
		for pane in [x + 3, x + 6]:
			_block(pane, 9, 1, 5, GOLD)
		_block(x + 1, 7, 8, 1, TIMBER)
	# Slate eaves with team-colored courses.
	_block(-24, 17, 48, 3, INK)
	for i in range(5):
		var edge := 24 - i * 2
		_block(-edge, 20 + i * 2, edge * 2, 2, INK)
		_block(1 - edge, 20 + i * 2, edge * 2 - 2, 2, roof)
		_block(1 - edge, 21 + i * 2, edge * 2 - 2, 1, trim.darkened(0.24))
	_block(-16, 30, 32, 2, INK)
	_block(-15, 30, 30, 1, trim)
	# Gatehouse and recessed doors.
	_block(-10, 2, 20, 28, INK)
	_block(-9, 3, 18, 25, TIMBER)
	_block(-7, 3, 14, 24, LIGHT)
	_block(-6, 3, 12, 13, INK)
	_block(-4, 16, 8, 2, INK)
	for x in [-5, 1]:
		_block(x, 3, 4, 12, TIMBER)
		_block(x, 3, 1, 12, Color("a5663e"))
		_block(x, 5, 4, 1, INK)
	_block(-2, 8, 1, 2, GOLD)
	_block(1, 8, 1, 2, GOLD)
	_block(-7, 1, 14, 2, STONE)
	_block(-6, 3, 12, 1, LIGHT)
	_block(-4, 19, 8, 8, INK)
	_block(-3, 20, 6, 6, roof)
	_block(-1, 21, 2, 4, GOLD)
	_block(-2, 22, 4, 2, GOLD)
	# Central gable, pole and notched pennant.
	_block(-1, 37, 2, 16, INK)
	_block(-1, 52, 2, 2, GOLD)
	for i in range(7):
		var length := 13 - mini(i, 6 - i)
		_block(1, 44 + i, length, 1, INK)
		if i > 0 and i < 6:
			_block(1, 44 + i, length - 1, 1, trim if i >= 3 else roof)
	for i in range(7):
		var edge := 13 - i * 2
		_block(-edge, 27 + i * 2, edge * 2, 3, INK)
		if edge > 1:
			_block(2 - edge, 28 + i * 2, edge * 2 - 4, 2, roof)
			_block(1 - edge, 29 + i * 2, 2, 1, trim)
	if current_health < max_health:
		_block(-22, 57, 44, 5, INK)
		_block(-21, 58, roundi(42.0 * current_health / max_health), 3, trim)
