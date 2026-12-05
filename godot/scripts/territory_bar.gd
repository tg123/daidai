extends Control
class_name DaiDaiTerritoryBar

## Tug-of-war bar for the territory mode: P1's share of the pond fills from the
## left, P2's from the right, and the unclaimed rest stays dark in between.

const HEIGHT := 10.0

var shares: Array[float] = [0.0, 0.0]


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(0.0, HEIGHT)


func set_shares(p1_percent: float, p2_percent: float) -> void:
	var next: Array[float] = [clampf(p1_percent, 0.0, 100.0), clampf(p2_percent, 0.0, 100.0)]
	if next == shares:
		return
	shares = next
	queue_redraw()


func _draw() -> void:
	var bounds := Rect2(Vector2.ZERO, size)
	draw_rect(bounds, Color(0.0, 0.0, 0.0, 0.6))
	var p1_width := size.x * shares[0] / 100.0
	var p2_width := size.x * shares[1] / 100.0
	draw_rect(Rect2(0.0, 0.0, p1_width, size.y), DaiDaiTerritoryMap.COLORS[0])
	draw_rect(Rect2(size.x - p2_width, 0.0, p2_width, size.y), DaiDaiTerritoryMap.COLORS[1])
	# The halfway mark: owning more than this guarantees the win.
	draw_line(
		Vector2(size.x / 2.0, -2.0), Vector2(size.x / 2.0, size.y + 2.0),
		Color(1.0, 0.87, 0.34), 2.0,
	)
	draw_rect(bounds, Color(1.0, 1.0, 1.0, 0.5), false, 1.0)
