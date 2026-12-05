extends Node3D
class_name DaiDaiTimedMode

## Time Attack (限时模式): score as much as possible before a two-minute
## countdown runs out. Everything runs on the game clock, so pausing (or losing
## window focus) stops the countdown.
##   - ⏰ clock beans add CLOCK_BONUS_MS but score nothing, so players trade a
##     detour for time.
##   - Crashing never ends the run; it costs HIT_PENALTY_MS instead.
##   - The final score earns an S/A/B/C rank and feeds its own high score.
## The game owns collisions and scoring; this node owns the countdown, the clock
## bean schedule and the clock bean visuals.

const HI_SCORE_KEY := "hi_score_timed"
const TIME_LIMIT_MS := 120000.0
const CLOCK_BONUS_MS := 5000.0
const HIT_PENALTY_MS := 10000.0
const WARNING_MS := 10000.0
const FIRST_CLOCK_MS := 8000.0
const CLOCK_GAP_MIN_MS := 12000.0
const CLOCK_GAP_MAX_MS := 18000.0
const CLOCK_LIFE_MS := 10000.0
const CLOCK_BLINK_MS := 3000.0
const MAX_CLOCKS := 1
## Rank thresholds, best first. Calibrated with a greedy nearest-bean bot, which
## eats ~90 beans in two minutes and usually lands in A; S needs deliberate
## combos, rainbow gold and clock detours.
const RANKS: Array[Dictionary] = [
	{"rank": "S", "score": 2000},
	{"rank": "A", "score": 1200},
	{"rank": "B", "score": 600},
	{"rank": "C", "score": 0},
]
const CLOCK_HEIGHT := 0.55
const CLOCK_SCALE := 1.25
const CLOCK_TILT := 0.94

var active := false
var deadline_ms := TIME_LIMIT_MS
var next_clock_ms := FIRST_CLOCK_MS
## Each clock: {"x": float, "y": float, "expires_ms": float}.
var clocks: Array[Dictionary] = []
var clocks_eaten := 0
var time_added_ms := 0.0
var time_lost_ms := 0.0
## Last whole second the low-time warning ticked for, so each second ticks once.
var last_warning_second := -1
var rng := RandomNumberGenerator.new()
var reduced_quality := false
var _clock_nodes: Array[Node3D] = []
var _hand_nodes: Array[Node3D] = []
var _rim_material: StandardMaterial3D
var _face_material: StandardMaterial3D
var _hand_material: StandardMaterial3D
var _now_ms := 0.0


func _ready() -> void:
	name = "TimedMode"
	rng.randomize()
	reduced_quality = DaiDaiWebQuality.use_reduced_quality()


static func rank_for(score: int) -> String:
	for entry in RANKS:
		if score >= int(entry["score"]):
			return String(entry["rank"])
	return String(RANKS.back()["rank"])


func reset() -> void:
	deadline_ms = TIME_LIMIT_MS
	next_clock_ms = FIRST_CLOCK_MS
	clocks.clear()
	clocks_eaten = 0
	time_added_ms = 0.0
	time_lost_ms = 0.0
	last_warning_second = -1
	_now_ms = 0.0
	sync_visuals()


func time_left_ms(now_ms: float) -> float:
	return maxf(0.0, deadline_ms - now_ms)


## Whole seconds shown on the countdown (rounded up so 0 only shows at the end).
func seconds_left(now_ms: float) -> int:
	return ceili(time_left_ms(now_ms) / 1000.0)


func is_over(now_ms: float) -> bool:
	return active and now_ms >= deadline_ms


func is_warning(now_ms: float) -> bool:
	return active and time_left_ms(now_ms) <= WARNING_MS


func add_clock_time() -> void:
	deadline_ms += CLOCK_BONUS_MS
	time_added_ms += CLOCK_BONUS_MS
	clocks_eaten += 1


func apply_hit_penalty(now_ms: float) -> void:
	var lost := minf(HIT_PENALTY_MS, time_left_ms(now_ms))
	deadline_ms -= lost
	time_lost_ms += lost


## Returns true when the countdown just crossed into a new low-time second.
func take_warning_tick(now_ms: float) -> bool:
	if not is_warning(now_ms) or is_over(now_ms):
		# A clock bean that lifts the countdown out of the warning re-arms it.
		last_warning_second = -1
		return false
	var second := seconds_left(now_ms)
	if second == last_warning_second:
		return false
	last_warning_second = second
	return true


## Drops expired clocks and returns true when a new clock should spawn now.
func update_schedule(now_ms: float) -> bool:
	_now_ms = now_ms
	var changed := false
	for i in range(clocks.size() - 1, -1, -1):
		if now_ms >= float(clocks[i]["expires_ms"]):
			clocks.remove_at(i)
			_schedule_next(now_ms)
			changed = true
	if changed:
		sync_visuals()
	return active and clocks.size() < MAX_CLOCKS and now_ms >= next_clock_ms


func place_clock(cell: Vector2, now_ms: float) -> void:
	clocks.append({"x": cell.x, "y": cell.y, "expires_ms": now_ms + CLOCK_LIFE_MS})
	_schedule_next(now_ms)
	sync_visuals()


## No free cell for a due clock: try again shortly.
func retry_spawn(now_ms: float) -> void:
	next_clock_ms = now_ms + 1000.0


## Removes and returns the clocks the head sweeps over moving from `from` to `to`.
func take_clocks_along(
	from: Vector2, to: Vector2, cols: int, rows: int, now_ms: float,
) -> Array[Dictionary]:
	_now_ms = now_ms
	var taken: Array[Dictionary] = []
	for i in range(clocks.size() - 1, -1, -1):
		var clock := clocks[i]
		if DaiDaiRules.movement_hits(
			from, to, Vector2(clock["x"], clock["y"]), DaiDaiRules.PICKUP_RADIUS, cols, rows,
		):
			taken.append(clock)
			clocks.remove_at(i)
			_schedule_next(now_ms)
	if not taken.is_empty():
		sync_visuals()
	return taken


func has_cell(cell: Vector2) -> bool:
	for clock in clocks:
		if Vector2(clock["x"], clock["y"]).distance_squared_to(cell) < 0.25:
			return true
	return false


func _schedule_next(now_ms: float) -> void:
	next_clock_ms = maxf(
		next_clock_ms, now_ms + rng.randf_range(CLOCK_GAP_MIN_MS, CLOCK_GAP_MAX_MS),
	)


func _process(_delta: float) -> void:
	if _clock_nodes.is_empty():
		return
	var now := Time.get_ticks_msec() * 0.001
	for i in range(_clock_nodes.size()):
		var node := _clock_nodes[i]
		node.position.y = CLOCK_HEIGHT + sin(now * 4.0 + i) * 0.08
		if not reduced_quality:
			node.rotation.z = sin(now * 9.0 + i) * 0.12
			_hand_nodes[i].rotation.z = -now * PI
		var left := float(clocks[i]["expires_ms"]) - _now_ms
		node.visible = left > CLOCK_BLINK_MS or int(now * 8.0) % 2 == 0


func sync_visuals() -> void:
	while _clock_nodes.size() < clocks.size():
		var node := _make_clock()
		add_child(node)
		_clock_nodes.append(node)
	while _clock_nodes.size() > clocks.size():
		_clock_nodes.pop_back().free()
		_hand_nodes.pop_back()
	for i in range(clocks.size()):
		var node := _clock_nodes[i]
		node.position.x = float(clocks[i]["x"])
		node.position.z = float(clocks[i]["y"])


func _make_clock() -> Node3D:
	if _rim_material == null:
		_rim_material = _emissive(Color(0.25, 0.85, 1.0), 0.9)
		_face_material = _emissive(Color(1.0, 0.98, 0.9), 0.35)
		_hand_material = _emissive(Color(0.12, 0.1, 0.18), 0.0)
	var segments := 12 if reduced_quality else 24
	var root := Node3D.new()
	root.name = "ClockBean"
	root.position.y = CLOCK_HEIGHT
	root.scale = Vector3.ONE * CLOCK_SCALE
	# The dial faces the camera, which looks down at the pond from the front.
	var dial := Node3D.new()
	dial.rotation.x = CLOCK_TILT
	root.add_child(dial)
	var face := MeshInstance3D.new()
	var face_mesh := CylinderMesh.new()
	face_mesh.top_radius = 0.36
	face_mesh.bottom_radius = 0.36
	face_mesh.height = 0.08
	face_mesh.radial_segments = segments
	face_mesh.rings = 1
	face.mesh = face_mesh
	face.material_override = _face_material
	dial.add_child(face)
	var rim := MeshInstance3D.new()
	var rim_mesh := TorusMesh.new()
	rim_mesh.inner_radius = 0.33
	rim_mesh.outer_radius = 0.45
	rim_mesh.rings = segments
	rim_mesh.ring_segments = 6 if reduced_quality else 10
	rim.mesh = rim_mesh
	rim.material_override = _rim_material
	dial.add_child(rim)
	var bell := MeshInstance3D.new()
	var bell_mesh := SphereMesh.new()
	bell_mesh.radius = 0.11
	bell_mesh.height = 0.22
	bell_mesh.radial_segments = 8
	bell_mesh.rings = 4
	bell.mesh = bell_mesh
	bell.material_override = _rim_material
	bell.position = Vector3(0.0, 0.0, -0.5)
	dial.add_child(bell)
	var hands := Node3D.new()
	hands.position.y = 0.05
	hands.rotation.x = -PI / 2.0
	dial.add_child(hands)
	var short_hand := _hand(Vector3(0.05, 0.16, 0.02))
	short_hand.rotation.z = PI / 2.0
	hands.add_child(short_hand)
	var spinner := Node3D.new()
	hands.add_child(spinner)
	spinner.add_child(_hand(Vector3(0.04, 0.26, 0.02)))
	_hand_nodes.append(spinner)
	for child in [face, rim, bell]:
		(child as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return root


func _hand(size: Vector3) -> MeshInstance3D:
	var hand := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	hand.mesh = mesh
	hand.material_override = _hand_material
	hand.position.y = size.y / 2.0
	hand.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return hand


func _emissive(color: Color, energy: float) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	if energy > 0.0:
		material.emission_enabled = true
		material.emission = color
		material.emission_energy_multiplier = energy
	return material
