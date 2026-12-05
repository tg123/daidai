extends RefCounted
class_name DaiDaiPlayer

## Per-worm state. Single-player uses one instance; versus mode uses two that
## share the pond, beans, gold beans and shed skin owned by DaiDaiGame.

const NAMES: Array[String] = ["P1", "P2"]
const HEAD_COLORS: Array[Color] = [Color(0.93, 0.93, 0.88), Color(1.0, 0.36, 0.6)]
const BODY_COLORS: Array[Color] = [Color(0.85, 0.85, 0.78), Color(1.0, 0.42, 0.64)]
const SKIN_COLORS: Array[Color] = [Color(0.62, 0.62, 0.58), Color(0.78, 0.36, 0.52)]
const UI_COLORS: Array[Color] = [Color8(240, 240, 225), Color8(255, 120, 170)]

var index := 0
var snake: DaiDaiSnake
var score := 0
var beans_eaten := 0
var alive := true
var accumulator_ms := 0.0
var speed_ms := 150.0
var base_speed_ms := 150.0
var growth_pending := 0
var combo_color := -1
var combo_count := 0
## Last eaten colors (oldest first) and what each scored, for mixed-color chains.
var color_history: Array[int] = []
var history_points: Array[int] = []
var boost_active := false
var boost_multiplier := 1
var boost_deadline_ms := 0.0
var is_raining := false
var rain_generation := 0


func _init(player_index: int, player_snake: DaiDaiSnake) -> void:
	index = player_index
	snake = player_snake


## Versus is keyboard/gamepad only; touch-first platforms stay single-player.
static func versus_supported() -> bool:
	if OS.has_feature("mobile"):
		return false
	return not (OS.has_feature("web") and DaiDaiWebQuality.has_coarse_pointer())


func display_name() -> String:
	return NAMES[index]


func reset_round(base_speed: float) -> void:
	alive = true
	accumulator_ms = 0.0
	speed_ms = base_speed
	base_speed_ms = base_speed
	growth_pending = 0
	combo_color = -1
	combo_count = 0
	color_history.clear()
	history_points.clear()
	boost_active = false
	boost_multiplier = 1
	boost_deadline_ms = 0.0
	is_raining = false
	rain_generation += 1
