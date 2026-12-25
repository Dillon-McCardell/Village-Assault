class_name Ballistics
extends RefCounted

## Projectile math in world space (y points down). Pure functions, so the host,
## clients and tests all agree on where an arrow is at a given time.

## Terrain checks along an arc use straight chords this long. At arrow gravity a
## chord strays from the true curve by well under a tenth of a pixel.
const ARC_STEP_SEC: float = 1.0 / 30.0

static func position_at(origin: Vector2, velocity: Vector2, gravity: float, time: float) -> Vector2:
	return origin + velocity * time + Vector2(0.0, 0.5 * gravity * time * time)

static func velocity_at(velocity: Vector2, gravity: float, time: float) -> Vector2:
	return velocity + Vector2(0.0, gravity * time)

## Flight times that carry a projectile across `offset` at exactly `speed`,
## flat arc first, then the lob. Empty when the target is out of reach.
static func flight_times(offset: Vector2, speed: float, gravity: float) -> PackedFloat32Array:
	# |offset - g t^2 / 2| = speed * t is a quadratic in t^2.
	var distance_squared := offset.length_squared()
	if distance_squared < 0.0001 or speed <= 0.0 or gravity <= 0.0:
		return PackedFloat32Array()
	var b := speed * speed + gravity * offset.y
	var discriminant := b * b - gravity * gravity * distance_squared
	if b <= 0.0 or discriminant < 0.0:
		return PackedFloat32Array()
	var root := sqrt(discriminant)
	return PackedFloat32Array([
		sqrt(2.0 * distance_squared / (b + root)),
		sqrt(2.0 * (b + root)) / gravity,
	])

static func launch_velocity(offset: Vector2, gravity: float, time: float) -> Vector2:
	return offset / time - Vector2(0.0, 0.5 * gravity * time)

static func is_arc_clear(
	territory: TerritoryManager, origin: Vector2, velocity: Vector2, gravity: float, duration: float
) -> bool:
	var from := origin
	var time := 0.0
	while time < duration:
		time = minf(time + ARC_STEP_SEC, duration)
		var to := position_at(origin, velocity, gravity, time)
		if territory.find_ground_on_segment(from, to) != INF:
			return false
		from = to
	return true

## Fraction of the way from `from` to `to` where the segment enters `rect`, 0
## when it starts inside, or INF when it misses.
static func segment_rect_entry(from: Vector2, to: Vector2, rect: Rect2) -> float:
	var entry := 0.0
	var exit := 1.0
	var delta := to - from
	for axis in range(2):
		var low: float = rect.position[axis] - from[axis]
		var high: float = rect.end[axis] - from[axis]
		if absf(delta[axis]) < 0.00001:
			if low > 0.0 or high < 0.0:
				return INF
			continue
		var first: float = low / delta[axis]
		var second: float = high / delta[axis]
		entry = maxf(entry, minf(first, second))
		exit = minf(exit, maxf(first, second))
	return entry if entry <= exit else INF
