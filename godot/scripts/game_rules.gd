extends RefCounted
class_name DaiDaiRules

const CELL := 1.0
const START_LENGTH := 5
const BEAN_COUNT := 15
const COMBO_THRESHOLD := 5
const PICKUP_RADIUS := 0.7
const COLORS: Array[Color] = [
	Color8(255, 51, 51),
	Color8(34, 102, 255),
	Color8(34, 238, 34),
	Color8(255, 170, 0),
	Color8(221, 85, 255),
]


static func wrap_position(cell: Vector2, cols: int, rows: int) -> Vector2:
	return Vector2(fposmod(cell.x, cols), fposmod(cell.y, rows))


static func is_opposite(current: Vector2, next: Vector2) -> bool:
	return is_equal_approx(current.normalized().dot(next.normalized()), -1.0)


static func classify_delta(delta: Vector2) -> Vector2:
	return delta.normalized()


static func wrapped_delta(from: Vector2, to: Vector2, cols: int, rows: int) -> Vector2:
	return Vector2(
		fposmod(to.x - from.x + cols / 2.0, cols) - cols / 2.0,
		fposmod(to.y - from.y + rows / 2.0, rows) - rows / 2.0,
	)


static func movement_hits(
	from: Vector2,
	to: Vector2,
	target: Vector2,
	radius: float,
	cols: int,
	rows: int,
) -> bool:
	var relative_target := wrapped_delta(from, target, cols, rows)
	var movement := wrapped_delta(from, to, cols, rows)
	var closest := Geometry2D.get_closest_point_to_segment(relative_target, Vector2.ZERO, movement)
	return closest.distance_squared_to(relative_target) <= radius * radius


static func eat_score(is_raining: bool, boost_multiplier: int, god_mode: bool) -> int:
	var points := 15 if is_raining else 5
	points *= maxi(1, boost_multiplier)
	if god_mode:
		points *= 10
	return points
