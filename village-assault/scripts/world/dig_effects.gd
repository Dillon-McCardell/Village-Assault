class_name DigEffects
extends Node2D

## Draws the ground as Miners work it: tiles that are partly dug or partly used up, chips
## and gold flying off with each hit, tiles falling to pieces, and the sack a Miner leaves
## at the Hall. Every peer draws its own from what TerritoryManager and the Miners report.
## Nothing here affects the game. Loose pieces fall on the ground that is really there, so
## they roll off ledges and drop down shafts.
##
## The marks belong to the ground and lie under the fog. Loose pieces are in front of the
## troops, so they are only made where this player can see.

const TEXTURE: Texture2D = preload("res://assets/effects/dig_effects.png")
const CELL: int = 16
## Rows of the texture: marks for a tile hit from its side and from its corner, then sacks
## from full to empty, then the coin turning.
enum Row { SIDE, CORNER, SACK, COIN }
const SACK_STAGES: int = 3
const COIN_FRAMES: int = 4
## Ore changes its look at these shares of what it started with, instead of every hit.
const ORE_STAGES: Array[float] = [0.75, 0.5, 0.25]

const GRAVITY: float = 260.0
const MAX_FALL_SPEED: float = 190.0
const STEP_SEC: float = 0.01
const CHIPS_PER_HIT: int = 14
const GOLD_PER_HIT: int = 7
## With every Miner digging at once, new pieces wait until older ones are gone.
const MAX_BITS: int = 600
const FLASH_SEC: float = 0.06
const GOLD_COLORS: Array[Color] = [Color("ffd966"), Color("ffba49"), Color("f8fbff"), Color("b8752a")]
const PALE: Color = Color("fff4dc")
const FLASH_COLOR: Color = Color("f8fbff")

## The sack lies still, then sinks as its coins fly to the door one after another.
const SACK_FULL_SEC: float = 0.3
const SACK_EMPTY_SEC: float = 0.8
const COINS_PER_SACK: int = 8
const COIN_GAP_SEC: float = 0.05
const COIN_FLIGHT_SEC: float = 0.42
const SACK_LIFE_SEC: float = SACK_FULL_SEC + COINS_PER_SACK * COIN_GAP_SEC + COIN_FLIGHT_SEC

## One chip or one piece of a broken tile.
class Bit:
	var place: Vector2
	var speed: Vector2
	var color: Color
	## Pieces keep their part of the tile. Chips have none.
	var source: Rect2
	var size: int = 1
	## Counts up to zero before it starts to fall.
	var age: float = 0.0
	var rested: float = 0.0
	var stay: float = 0.3

class Sack:
	var feet: Vector2
	var door: Vector2
	var age: float = 0.0

var _bits: Array[Bit] = []
var _sacks: Array[Sack] = []
## Where a pickaxe just struck, and for how much longer it shows.
var _flashes: Dictionary = {}
var _leftover: float = 0.0
var _soil: Image
var _rng := RandomNumberGenerator.new()
var _marks: Node2D

@onready var _game: Node = get_parent()
@onready var _territory: TerritoryManager = _game.get_node("TerritoryManager")

func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_soil = TerrainTiles.TERRAIN_TEXTURE.get_image()
	if _soil.is_compressed():
		_soil.decompress()
	_marks = $Marks
	_marks.draw.connect(_draw_marks)
	_territory.tile_hit.connect(_on_tile_hit)
	_territory.dig_marks_changed.connect(_marks.queue_redraw)
	_territory.terrain_rebuilt.connect(clear)

func clear() -> void:
	_bits.clear()
	_sacks.clear()
	_flashes.clear()
	_marks.queue_redraw()
	queue_redraw()

func get_bit_count() -> int:
	return _bits.size()

func get_sack_count() -> int:
	return _sacks.size()

## A Miner of `team` was paid for his load at `feet`. The sack stays behind and empties
## itself into the Hall.
func leave_sack(feet: Vector2, team: int) -> void:
	if not _can_see(feet, team):
		return
	var sack := Sack.new()
	sack.feet = feet
	var hall := _territory.get_hall_foundation(team)
	sack.door = Vector2((hall.position.x + hall.size.x * 0.5) * _territory.tile_size, feet.y - 8.0)
	_sacks.append(sack)
	queue_redraw()

func _can_see(place: Vector2, team: int) -> bool:
	return _game.team_vision.get_alpha_at(place, team) > 0.5

## `from` is a step to one of the eight tiles around this one.
func _on_tile_hit(tile: Vector2i, from: Vector2i, left: float) -> void:
	# Seen from his side: the tile itself may still be dark.
	if not _can_see(_territory.tile_to_world_center(tile + from), GameState.Team.NONE):
		return
	var look := _territory.tile_map.get_cell_atlas_coords(TerritoryManager.TERRAIN_LAYER, tile)
	if look.x < 0:
		return
	var struck := _get_struck_place(tile, from)
	_flashes[struck] = FLASH_SEC
	var ore := _territory.is_ore_tile(tile)
	_throw_chips(struck, Vector2(from), look, ore)
	if left <= 0.0:
		_break_apart(tile, look)
	queue_redraw()

## The middle of the struck edge, or just inside the struck corner.
func _get_struck_place(tile: Vector2i, from: Vector2i) -> Vector2:
	var reach := 6.0 if from.x == 0 or from.y == 0 else 5.0
	return _territory.tile_to_world_center(tile) + Vector2(from) * reach

func _throw_chips(struck: Vector2, from: Vector2, look: Vector2i, ore: bool) -> void:
	var away := from.normalized()
	for index in range(CHIPS_PER_HIT + (GOLD_PER_HIT if ore else 0)):
		if _bits.size() >= MAX_BITS:
			return
		var bit := Bit.new()
		bit.place = struck + away * 4.0 + Vector2(0.0, _rng.randf_range(-1.5, 1.5))
		bit.speed = away.rotated(_rng.randf_range(-0.95, 0.95)) * _rng.randf_range(37.0, 97.0) - Vector2(0.0, 15.0)
		bit.stay = _rng.randf_range(0.12, 0.42)
		bit.size = 2 if index % 3 == 0 else 1
		bit.color = GOLD_COLORS[index % GOLD_COLORS.size()] if index >= CHIPS_PER_HIT else _pick_soil(look)
		_bits.append(bit)

func _pick_soil(look: Vector2i) -> Color:
	var pixel := look * CELL + Vector2i(_rng.randi_range(0, CELL - 1), _rng.randi_range(CELL / 2, CELL - 1))
	return _soil.get_pixelv(pixel).lerp(PALE, 0.22)

## Its lowest pieces drop first. They keep their pixels, so any soil works.
func _break_apart(tile: Vector2i, look: Vector2i) -> void:
	for index in range(16):
		if _bits.size() >= MAX_BITS:
			return
		var corner := Vector2(index % 4, index / 4) * 4.0
		var bit := Bit.new()
		bit.source = Rect2(Vector2(look * CELL) + corner, Vector2(4, 4))
		bit.place = Vector2(tile * _territory.tile_size) + corner + Vector2(1.5 + _rng.randf_range(-1.0, 1.0), 2.0)
		bit.speed = Vector2(_rng.randf_range(-7.0, 7.0), 0.0)
		bit.size = 4
		bit.age = -((3 - index / 4) * 0.045 + _rng.randf_range(0.0, 0.05))
		bit.stay = _rng.randf_range(0.3, 0.55)
		_bits.append(bit)

func _process(delta: float) -> void:
	if _bits.is_empty() and _sacks.is_empty() and _flashes.is_empty():
		return
	for place: Vector2 in _flashes.keys():
		_flashes[place] -= delta
		if _flashes[place] <= 0.0:
			_flashes.erase(place)
	for sack in _sacks:
		sack.age += delta
	_sacks = _sacks.filter(func(sack: Sack) -> bool: return sack.age < SACK_LIFE_SEC)
	_leftover = minf(_leftover + delta, 0.1)
	while _leftover >= STEP_SEC:
		_leftover -= STEP_SEC
		for bit in _bits:
			_move(bit)
	_bits = _bits.filter(func(bit: Bit) -> bool: return bit.rested <= bit.stay)
	queue_redraw()

func _move(bit: Bit) -> void:
	if bit.age < 0.0:
		bit.age += STEP_SEC
		return
	# Most pieces lie still, until the ground under them is dug away.
	if bit.rested > 0.0 and absf(bit.speed.x) < 2.0 and _is_ground(bit.place + Vector2.DOWN):
		bit.rested += STEP_SEC
		return
	bit.speed.y = minf(bit.speed.y + GRAVITY * STEP_SEC, MAX_FALL_SPEED)
	var beside := bit.place + Vector2(bit.speed.x * STEP_SEC, 0.0)
	if _is_ground(beside):
		bit.speed.x *= -0.3
	else:
		bit.place = beside
	var next := bit.place + Vector2(0.0, bit.speed.y * STEP_SEC)
	if not _is_ground(next):
		bit.place = next
		if bit.speed.y > 20.0:
			bit.rested = 0.0
	elif bit.speed.y > 0.0:
		bit.speed = Vector2(bit.speed.x * 0.5, bit.speed.y * -0.3)
		if absf(bit.speed.y) < 16.0:
			bit.speed.y = 0.0
			bit.rested += STEP_SEC
	else:
		bit.speed.y = 0.0

func _is_ground(place: Vector2) -> bool:
	var tile := _territory.world_to_tile(place)
	return tile.y >= 0 and (_territory.has_ground_at_tile(tile) or not _territory.is_tile_in_bounds(tile))

func _draw() -> void:
	for sack in _sacks:
		_draw_sack(sack)
	# Pieces that fall into the dark must not show how far down it goes.
	var seen := {}
	for bit in _bits:
		var tile := _territory.world_to_tile(bit.place)
		if not seen.has(tile):
			seen[tile] = _can_see(_territory.tile_to_world_center(tile), GameState.Team.NONE)
		if not seen[tile]:
			continue
		if bit.source.size == Vector2.ZERO:
			var size := bit.size if bit.rested == 0.0 else 1
			draw_rect(Rect2(bit.place.floor() - Vector2(0, size - 1), Vector2(size, size)), bit.color)
			continue
		# Pieces shrink away once they lie still.
		var worn := bit.rested / bit.stay
		var size := 1 if worn > 0.75 else (2 if worn > 0.4 else (3 if worn > 0.05 else 4))
		var corner := (bit.place + Vector2(-1.5, 2.0 - size)).floor()
		draw_texture_rect_region(
			TerrainTiles.TERRAIN_TEXTURE, Rect2(corner, Vector2(size, size)),
			Rect2(bit.source.position, Vector2(size, size)), Color(1.25, 1.22, 1.18)
		)
		if size > 2:
			var edge := Color(0, 0, 0, 0.45)
			draw_rect(Rect2(corner + Vector2(0, size - 1), Vector2(size, 1)), edge)
			draw_rect(Rect2(corner + Vector2(size - 1, 0), Vector2(1, size - 1)), edge)
	for place: Vector2 in _flashes:
		draw_rect(Rect2(place.floor() + Vector2(0, -4), Vector2(1, 9)), FLASH_COLOR)
		draw_rect(Rect2(place.floor() + Vector2(-3, 0), Vector2(7, 1)), FLASH_COLOR)
		draw_rect(Rect2(place.floor() + Vector2(-1, -1), Vector2(3, 3)), FLASH_COLOR)

func _draw_sack(sack: Sack) -> void:
	if sack.age < SACK_EMPTY_SEC:
		var emptied := maxf(0.0, (sack.age - SACK_FULL_SEC) / (SACK_EMPTY_SEC - SACK_FULL_SEC))
		draw_texture_rect_region(
			TEXTURE, Rect2(sack.feet.round() - Vector2(8, CELL), Vector2(CELL, CELL)),
			_get_cell(int(emptied * SACK_STAGES), Row.SACK)
		)
	for index in range(COINS_PER_SACK):
		var flown := (sack.age - SACK_FULL_SEC - index * COIN_GAP_SEC) / COIN_FLIGHT_SEC
		if flown <= 0.0 or flown >= 1.0:
			continue
		# Up in an arc, fanned out, and down again to the door.
		var place := (sack.feet - Vector2(0, 12)).lerp(sack.door, flown)
		place += Vector2((index - 3.5) * 4.0, -22.0) * sin(flown * PI)
		var turn := (int(sack.age * 18.0) + index) % COIN_FRAMES
		draw_texture_rect_region(TEXTURE, Rect2(place.round() - Vector2(8, 8), Vector2(CELL, CELL)), _get_cell(turn, Row.COIN))

func _get_cell(column: int, row: Row) -> Rect2:
	return Rect2(column * CELL, row * CELL, CELL, CELL)

## Which picture of a mark a tile gets, or -1 when it still looks whole.
func get_mark_stage(tile: Vector2i, left: float) -> int:
	if not _territory.is_ore_tile(tile):
		return 0
	var stage := -1
	for index in range(ORE_STAGES.size()):
		if left <= ORE_STAGES[index]:
			stage = index + 1
	return stage

func _draw_marks() -> void:
	var marks := _territory.get_dig_marks()
	for tile: Vector2i in marks:
		var from: Vector2i = marks[tile][0]
		var stage := get_mark_stage(tile, marks[tile][1])
		if stage < 0:
			continue
		# Drawn for a hit from the left or the top left, then turned or mirrored to fit.
		var is_corner := from.x != 0 and from.y != 0
		var across := Vector2.RIGHT
		var down := Vector2.DOWN
		if is_corner:
			across = Vector2(-signf(from.x), 0)
			down = Vector2(0, -signf(from.y))
		elif from.y != 0:
			across = Vector2(0, -signf(from.y))
			down = Vector2.RIGHT if (tile.x + tile.y) % 2 == 0 else Vector2.LEFT
		else:
			across = Vector2(-signf(from.x), 0)
			down = Vector2.DOWN if (tile.x + tile.y) % 2 == 0 else Vector2.UP
		_marks.draw_set_transform_matrix(Transform2D(across, down, _territory.tile_to_world_center(tile)))
		_marks.draw_texture_rect_region(
			TEXTURE, Rect2(-CELL * 0.5, -CELL * 0.5, CELL, CELL), _get_cell(stage, Row.CORNER if is_corner else Row.SIDE)
		)
	_marks.draw_set_transform_matrix(Transform2D.IDENTITY)
