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


const COLOR_EMOJI: Array[String] = ["🔴", "🔵", "🟢", "🟠", "🟣"]
const SEQUENCE_LENGTH := 5
const RAINBOW_DURATION_MS := 10000.0
const SEQUENCE_STRENGTH := 0.5
const MIX_BONUS := 20
const RECIPE_TOTALS := {"rainbow": 1, "duet": 10, "mix": 20}


## Match the most recent eaten colors (oldest first) against sequence recipes.
## Returns {} when nothing matches, otherwise {"kind": String, "colors": Array[int]}:
##   rainbow — five different colors in any order
##   duet    — A B A B A alternation; colors = [A, B]
##   mix     — A A A B B; colors = [A, B]
## Every sequence recipe needs at least two colors, so it can never coincide
## with the five-of-a-kind trigger on the same bean.
static func match_sequence(history: Array[int]) -> Dictionary:
	if history.size() < SEQUENCE_LENGTH:
		return {}
	var tail: Array[int] = history.slice(history.size() - SEQUENCE_LENGTH)
	var distinct := {}
	for color_index in tail:
		distinct[color_index] = true
	if distinct.size() == SEQUENCE_LENGTH:
		return {"kind": "rainbow", "colors": []}
	var a: int = tail[0]
	var b: int = tail[1]
	if a != b and tail[2] == a and tail[3] == b and tail[4] == a:
		return {"kind": "duet", "colors": [a, b]}
	b = tail[3]
	if a != b and tail[1] == a and tail[2] == a and tail[4] == b:
		return {"kind": "mix", "colors": [a, b]}
	return {}


## Stable identifier used to persist discovered recipes.
## Duets are symmetric (A B A B A and B A B A B share one entry).
static func recipe_id(combo: Dictionary) -> String:
	var kind := String(combo.get("kind", ""))
	var colors: Array = combo.get("colors", [])
	match kind:
		"duet":
			return "duet:%d-%d" % [mini(colors[0], colors[1]), maxi(colors[0], colors[1])]
		"mix":
			return "mix:%d-%d" % [colors[0], colors[1]]
	return kind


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


## How far along the move from `from` to `to` the head first comes within
## `radius` of `target` (negative when it already touches at the start).
static func contact_distance(
	from: Vector2,
	to: Vector2,
	target: Vector2,
	radius: float,
	cols: int,
	rows: int,
) -> float:
	var direction := wrapped_delta(from, to, cols, rows).normalized()
	var offset := wrapped_delta(from, target, cols, rows)
	var along := offset.dot(direction)
	var side_squared := offset.length_squared() - along * along
	return along - sqrt(maxf(0.0, radius * radius - side_squared))


## extra_points is added to the bean's base value before multipliers (sweet tooth).
static func eat_score(
	is_raining: bool, boost_multiplier: int, god_mode: bool, extra_points: int = 0,
) -> int:
	var points := (15 if is_raining else 5) + extra_points
	points *= maxi(1, boost_multiplier)
	if god_mode:
		points *= 10
	return points
