extends Node3D
class_name DaiDaiCatfishBoss

## The Catfish King: a pond boss that visits every few minutes of active play.
## It runs on the game clock (frozen while paused) and only in single-player.
##   - A growing shadow telegraphs the landing spot; it never lands on the worm
##     and hovers until the worm has room to steer clear.
##   - Between waves it swims to a new spot nearby, stopping whenever the
##     worm is in its way, then rears up for the next wave.
##   - Each wave swallows the beans around it and spits a row of orange beans
##     straight out of its mouth, so eating the row toward it aims the laser.
##   - Its rows cycle 🟠 → 🔵 → 🟠 → 🔴, so each wave offers a different attack:
##       🟠 laser: 1 damage, a 2-damage critical hit while it rears up or is stunned;
##       🔵 rain: lightning strikes it for 1 damage and stuns it (no swimming or waves);
##       🔴 boost: ramming it while boosted deals 1 damage instead of costing a life.
##   - HP damage drives it off and it drops a pile of gold beans.
##     Otherwise it swims off after its stay, with no penalty.
##   - Bumping into it costs a life, like a turtle, and so does being inside a
##     wave it raises after rearing up (the red ring telegraphs it).
##   - Each hit enrages it: waves come faster and it swims faster.

signal incoming(cell: Vector2)
signal arrived(cell: Vector2)
signal wave_raised(cell: Vector2, swallowed: int)
## A telegraphed wave crashed; the game hurts a worm whose head is within radius.
signal wave_crashed(cell: Vector2, radius: float)
signal hit_taken(hits: int, hp: int)
signal defeated(cell: Vector2, gold_cells: Array[Vector2])
signal departed(cell: Vector2)

const RED := 0
const BLUE := 1
const ORANGE := 3
const HP := 5
## Row colors by wave number; each color's five-of-a-kind magic is an attack.
const ROW_CYCLE: Array[int] = [ORANGE, BLUE, ORANGE, RED]
const CRIT_DAMAGE := 2
const STUN_TIME := 4.0
## After a ram the worm passes through it while it reels.
const RAM_STAGGER := 1.0
const GOLD_PILE := 10
const SHADOW_TIME := 3.0
const SURFACE_TIME := 1.0
const SURFACE_FROM_Y := 6.5
const REAR_TIME := 1.2
## Each hit multiplies the wave interval by this and speeds up its swimming.
const ENRAGE_WAVE := 0.85
const ENRAGE_SWIM := 0.35
## A swim target is at least this far beyond the wave radius from the worm head.
const SWIM_HEAD_MARGIN := 2.5
const WAVE_SHOW_TIME := 0.6
const DEFEAT_TIME := 1.4
const LEAVE_TIME := 1.5
const HURT_TIME := 0.4
const MODEL_SCALE := 1.2
const WARN_BEFORE_LEAVE := 8.0
## Worm contact radius around the catfish's cell.
const HIT_RADIUS := 1.2
const LASER_RADIUS := 1.6
## The worm must be this far away (and not heading in close) before it lands.
const LANDING_CLEAR_RADIUS := 3.2
const LANDING_HEAD_RADIUS := 5.0
const SPOT_WORM_DISTANCE := 6.0
const SPOT_HEAD_DISTANCE := 9.0
const SPOT_MARGIN := 3
const SPOT_ATTEMPTS := 24
## The spat row runs LINE_START..LINE_START+LINE_LENGTH-1 cells from the catfish.
const LINE_START := 6
const LINE_LENGTH := 5
const LANE_RADIUS := 0.9
const GOLD_RADIUS := 3.5
const RETRY_DELAY := 4.0
## Midway between waves it swims SWIM_MIN..SWIM_MAX cells to a new spot.
const SWIM_AT := 0.45
const SWIM_SPEED := 2.2
const SWIM_MIN := 4.0
const SWIM_MAX := 8.0
const SWIM_ATTEMPTS := 16
## Its swim path keeps this far from the worm; it stops when the worm comes close.
const SWIM_PATH_CLEAR := 3.0
const SWIM_WAIT_RADIUS := 2.2
## After a swim it holds its rear-up this long while the head is within the wave
## radius plus SWIM_REAR_MARGIN of its new spot.
const SWIM_REAR_HOLD := 2.0
const SWIM_REAR_MARGIN := 1.0
const SCHEDULE_JITTER := 12.0
const LANES: Array[Vector2i] = [Vector2i.RIGHT, Vector2i.LEFT, Vector2i.DOWN, Vector2i.UP]
## Seconds of active play; "stay" is how long it waits to be driven off.
const DIFFICULTY := {
	"daidai": {"first": 120.0, "repeat": 180.0, "stay": 90.0, "wave_every": 11.0, "radius": 3.0},
	"normal": {"first": 180.0, "repeat": 180.0, "stay": 60.0, "wave_every": 9.0, "radius": 3.5},
	"hard": {"first": 150.0, "repeat": 150.0, "stay": 45.0, "wave_every": 7.0, "radius": 4.0},
}

var enabled := true
var auto_spawn := true
var difficulty := "normal"
var cols := 40
var rows := 30
var clock := 0.0
var next_spawn := 0.0
## "" while absent, then shadow → surface → up → swim → rear → up … → defeated | leave.
var state := ""
## Where the catfish settles (wave and spat row origin); pos is where it is now.
var cell := Vector2i.ZERO
var pos := Vector2.ZERO
var swim_target := Vector2i.ZERO
var swim_tried := false
var swim_waiting := false
## True from arriving at a swim target until the next rear-up starts.
var swam := false
var wake := 0.0
var lane := Vector2i.RIGHT
var hits := 0
var stun := 0.0
var stagger := 0.0
var row_color := ORANGE
var t := 0.0
var stay := 0.0
var wave_timer := 0.0
var hurt := 0.0
var wave_flash := -1.0
var waves := 0
## Orange beans spat by the latest wave; the next wave takes back uneaten ones.
## Row beans carry "catfish_row", so eating or gilding them never adds a
## permanent replacement bean.
var spat: Array[Dictionary] = []
var rng := RandomNumberGenerator.new()
var schedule_rng := RandomNumberGenerator.new()
var reduced_quality := false
var snake: DaiDaiSnake
var spawner: DaiDaiBeanSpawner
var effects: DaiDaiEffects
var audio: DaiDaiAudio
var hud: DaiDaiHUD
var creatures: DaiDaiPondCreatures
var is_blocked: Callable
## is_hazard(from, to): true when a worm moving from -> to hits something lethal
## (shed skin); rows avoid lanes whose approach crosses it.
var is_hazard: Callable
## Like is_blocked but ignoring beans, which the wave swallows before spitting.
var is_blocked_ignoring_beans: Callable
var visuals := {}
var materials := {}
var sphere_mesh: SphereMesh


func _ready() -> void:
	reduced_quality = DaiDaiWebQuality.use_reduced_quality()


func setup(
	new_snake: DaiDaiSnake,
	new_spawner: DaiDaiBeanSpawner,
	new_effects: DaiDaiEffects,
	new_audio: DaiDaiAudio,
	new_hud: DaiDaiHUD,
	new_creatures: DaiDaiPondCreatures,
	blocked_check: Callable,
) -> void:
	snake = new_snake
	spawner = new_spawner
	effects = new_effects
	audio = new_audio
	hud = new_hud
	creatures = new_creatures
	is_blocked = blocked_check


## level is a DaiDaiGame mode; seeds of 0 draw from a randomized stream (classic).
func configure(level: String, spot_seed: int = 0, schedule_seed: int = 0) -> void:
	difficulty = level if DIFFICULTY.has(level) else "normal"
	if spot_seed != 0:
		rng.seed = spot_seed
	else:
		rng.randomize()
	if schedule_seed != 0:
		schedule_rng.seed = schedule_seed
	else:
		schedule_rng.randomize()


func params() -> Dictionary:
	return DIFFICULTY[difficulty]


func reset(new_cols: int, new_rows: int) -> void:
	cols = new_cols
	rows = new_rows
	_clear()
	clock = 0.0
	next_spawn = _scheduled_delay("first")


func is_active() -> bool:
	return not state.is_empty()


## Lethal and laser-hittable only once it has settled on the pond bed.
func is_solid() -> bool:
	return state in ["up", "swim", "rear"]


## True when a worm head moving from -> to runs into the catfish.
func blocks_movement(from: Vector2, to: Vector2) -> bool:
	if not is_solid() or stagger > 0.0:
		return false
	return DaiDaiRules.movement_hits(from, to, pos, HIT_RADIUS, cols, rows)


## The catfish's wave zone stays clear of new beans while it is around.
func reserves_cell(at: Vector2) -> bool:
	if state not in ["shadow", "surface", "up", "swim", "rear"]:
		return false
	return DaiDaiRules.wrapped_delta(pos, at, cols, rows).length() <= float(params()["radius"])


## True while a laser would land a critical hit (belly exposed or dazed).
func is_vulnerable() -> bool:
	return state == "rear" or stun > 0.0


## Called for each laser step; returns true when the laser struck the catfish.
func take_laser_hit(point: Vector2) -> bool:
	if not is_solid() or point.distance_to(pos) > LASER_RADIUS:
		return false
	if is_vulnerable():
		# A crit interrupts the rear-up, so that wave never crashes.
		if state == "rear":
			_cancel_rear()
		_damage(CRIT_DAMAGE, "fx.catfishCrit", Color(1.0, 0.85, 0.2))
	else:
		_damage(1, "fx.catfishHit", Color(1.0, 0.6, 0.15))
	return true


## 🔵 rain magic: lightning strikes it wherever it is and stuns it.
func strike_lightning() -> bool:
	if not is_solid():
		return false
	if state == "swim":
		cell = Vector2i(pos.round())
		pos = Vector2(cell)
		_set_state("up")
	elif state == "rear":
		_cancel_rear()
	stun = STUN_TIME
	_damage(1, "fx.catfishStun", Color(0.75, 0.9, 1.0))
	return true


## 🔴 boost: a boosted worm head moving from -> to rams it for damage.
func try_ram(from: Vector2, to: Vector2) -> bool:
	if not blocks_movement(from, to):
		return false
	stagger = RAM_STAGGER
	_damage(1, "fx.catfishRam", Color(1.0, 0.3, 0.25))
	return true


func _damage(amount: int, message: String, color: Color) -> void:
	hits = mini(HP, hits + amount)
	hurt = HURT_TIME
	if effects != null:
		effects.spawn_particles(Vector3(pos.x, 0.8, pos.y), color, 14)
		effects.spawn_ripple(Vector3(pos.x, 0.0, pos.y), 3.0, 0.7, 1.0)
	_refresh_pips()
	hit_taken.emit(hits, HP)
	if hits >= HP:
		_defeat()
	else:
		_play("catfish_hit")
		_announce(message, {"hits": hits, "hp": HP})


func _cancel_rear() -> void:
	wave_timer = 0.0
	swim_tried = false
	_set_state("up")


func advance(delta: float) -> void:
	clock += delta
	if state.is_empty():
		if enabled and auto_spawn and clock >= next_spawn:
			if not spawn():
				next_spawn = clock + RETRY_DELAY
		return
	t += delta
	hurt = maxf(0.0, hurt - delta)
	stagger = maxf(0.0, stagger - delta)
	if stun > 0.0 and state == "up":
		# Dazed: no swimming, waves or leaving until it shakes it off.
		stun = maxf(0.0, stun - delta)
		_animate()
		return
	match state:
		"shadow":
			if t >= SHADOW_TIME and _landing_clear():
				_set_state("surface")
				(visuals["body"] as Node3D).visible = true
		"surface":
			# Hover until the worm has room, so it never lands on or beside it.
			if not _landing_clear():
				t -= delta
			if t >= SURFACE_TIME:
				_land()
		"up":
			stay += delta
			wave_timer += delta
			var wave_every := wave_interval()
			if stay >= float(params()["stay"]):
				_leave()
			elif not swim_tried and wave_timer >= wave_every * SWIM_AT:
				swim_tried = true
				swim_target = _pick_swim_target()
				if swim_target.x >= 0:
					_set_state("swim")
			elif wave_timer >= wave_every and not _holding_rear():
				swam = false
				_start_rear()
		"swim":
			stay += delta
			# The wave clock keeps running while it swims, so it rears on schedule.
			wave_timer += delta
			if stay >= float(params()["stay"]):
				_leave()
			elif _swim(delta):
				cell = swim_target
				pos = Vector2(cell)
				swam = true
				_set_state("up")
		"rear":
			stay += delta
			if t >= REAR_TIME:
				_raise_wave(true)
				_set_state("up")
		"defeated":
			if t >= DEFEAT_TIME:
				_finish()
				return
		"leave":
			if t >= LEAVE_TIME:
				_finish()
				return
	if wave_flash >= 0.0:
		wave_flash += delta
		if wave_flash >= WAVE_SHOW_TIME:
			wave_flash = -1.0
	_animate()


## Starts the shadow telegraph at `at`, or at a spot picked away from the worm.
func spawn(at: Vector2i = Vector2i(-1, -1)) -> bool:
	if is_active() or spawner == null:
		return false
	if at.x < 0:
		at = _pick_spot()
	if at.x < 0:
		return false
	cell = at
	pos = Vector2(at)
	stun = 0.0
	stagger = 0.0
	swim_tried = false
	swim_waiting = false
	swam = false
	hits = 0
	stay = 0.0
	wave_timer = 0.0
	waves = 0
	hurt = 0.0
	wave_flash = -1.0
	spat.clear()
	_choose_lane()
	_build_visuals()
	_set_state("shadow")
	# Only the shadow and warning ring show until it starts to come down.
	(visuals["body"] as Node3D).visible = false
	_animate()
	_play("catfish_warn")
	_announce("fx.catfishIncoming")
	incoming.emit(Vector2(cell))
	return true


# ── Lifecycle ────────────────────────────────────────────────────────────────

func _set_state(value: String) -> void:
	state = value
	t = 0.0


func _start_rear() -> void:
	wave_timer = 0.0
	swim_tried = false
	_choose_lane()
	_set_state("rear")


## Moves toward swim_target; returns true on arrival. It holds still while the
## worm is close to its next step or the head is about to cross it.
func _swim(delta: float) -> bool:
	var to_target := Vector2(swim_target) - pos
	var distance := to_target.length()
	if distance <= 0.001:
		return true
	var speed := SWIM_SPEED * (1.0 + ENRAGE_SWIM * hits)
	var step := to_target / distance * minf(distance, speed * delta)
	swim_waiting = (
		_worm_distance(pos + step) < SWIM_WAIT_RADIUS
		or _in_head_path(pos + step, HIT_RADIUS + 0.3)
	)
	if swim_waiting:
		return false
	pos += step
	if effects != null and not reduced_quality:
		wake -= delta
		if wake <= 0.0:
			wake = 0.35
			effects.spawn_ripple(Vector3(pos.x, 0.0, pos.y), 2.2, 0.7, 0.7)
	return pos.distance_to(Vector2(swim_target)) <= 0.001


## Just after a swim it holds its rear-up (up to SWIM_REAR_HOLD seconds) while
## the head is already inside the wave zone, so it never surfaces onto the worm.
func _holding_rear() -> bool:
	return (
		swam and t < SWIM_REAR_HOLD
		and _head_distance(Vector2(cell)) < float(params()["radius"]) + SWIM_REAR_MARGIN
	)


func _pick_swim_target() -> Vector2i:
	for _attempt in range(SWIM_ATTEMPTS):
		var angle := rng.randf_range(0.0, TAU)
		var reach := rng.randf_range(SWIM_MIN, SWIM_MAX)
		var at := Vector2i((pos + Vector2(cos(angle), sin(angle)) * reach).round())
		if (
			at.x < SPOT_MARGIN or at.y < SPOT_MARGIN
			or at.x > cols - 1 - SPOT_MARGIN or at.y > rows - 1 - SPOT_MARGIN
		):
			continue
		if lane_directions(at).is_empty():
			continue
		if creatures != null and creatures._turtle_near(Vector2(at), 4.0):
			continue
		if _path_worm_distance(pos, Vector2(at)) < SWIM_PATH_CLEAR:
			continue
		# It may swim near the worm, but never surface with the head already in its wave.
		if _head_distance(Vector2(at)) < float(params()["radius"]) + SWIM_HEAD_MARGIN:
			continue
		return at
	return Vector2i(-1, -1)


func _land() -> void:
	_set_state("up")
	_raise_wave()
	_announce("fx.catfishArrive", {"hp": HP})
	arrived.emit(Vector2(cell))


func _defeat() -> void:
	# A catfish beaten mid-swim drops its gold where it is.
	cell = Vector2i(pos.round())
	_set_state("defeated")
	wave_flash = -1.0
	_play("catfish_defeat")
	_announce("fx.catfishDefeated")
	if effects != null:
		var count := 10 if reduced_quality else 24
		effects.spawn_particles(Vector3(pos.x, 0.8, pos.y), Color.GOLD, count)
		effects.spawn_ripple(Vector3(pos.x, 0.0, pos.y), 6.0, 1.2, 1.2)
	defeated.emit(Vector2(cell), _gold_cells())


func _leave() -> void:
	_set_state("leave")
	_announce("fx.catfishLeave")
	_play("plop")


func _finish() -> void:
	var at := pos
	_clear()
	next_spawn = clock + _scheduled_delay("repeat")
	departed.emit(at)


func _clear() -> void:
	state = ""
	t = 0.0
	hits = 0
	# Its last row leaves with it, so rows never pile up across visits.
	if spawner != null:
		for bean in spat:
			var index := _bean_index(bean)
			if index >= 0:
				spawner.remove_at(index)
	spat.clear()
	wave_flash = -1.0
	_clear_visuals()


func _scheduled_delay(key: String) -> float:
	return float(params()[key]) + schedule_rng.randf_range(-SCHEDULE_JITTER, SCHEDULE_JITTER)


func _landing_clear() -> bool:
	var center := Vector2(cell)
	if _worm_distance(center) < LANDING_CLEAR_RADIUS:
		return false
	if snake == null or snake.cells.is_empty():
		return true
	var offset := DaiDaiRules.wrapped_delta(snake.cells[0], center, cols, rows)
	var heading := snake.next_direction.normalized()
	return offset.length() >= LANDING_HEAD_RADIUS or offset.dot(heading) <= 0.0


# ── Waves ────────────────────────────────────────────────────────────────────

## Seconds between waves; every hit makes it angrier and faster.
func wave_interval() -> float:
	return float(params()["wave_every"]) * pow(ENRAGE_WAVE, hits)


## harmful is false for the landing splash, which has no red-ring warning.
func _raise_wave(harmful: bool = false) -> void:
	var center := Vector2(cell)
	var radius := float(params()["radius"])
	# Uneaten orange beans from the last wave wash back so the pond never floods.
	for bean in spat:
		var index := _bean_index(bean)
		if index >= 0:
			spawner.remove_at(index)
	spat.clear()
	row_color = ROW_CYCLE[waves % ROW_CYCLE.size()]
	# Things may have moved into the telegraphed lane since it reared up.
	_choose_lane(true)
	var lane_from := center + Vector2(lane) * radius
	var lane_to := center + Vector2(lane) * (LINE_START + LINE_LENGTH - 0.5)
	var swallowed := 0
	for i in range(spawner.beans.size() - 1, -1, -1):
		var bean := spawner.beans[i]
		var at := Vector2(float(bean["x"]), float(bean["y"]))
		var in_wave := DaiDaiRules.wrapped_delta(center, at, cols, rows).length() <= radius
		var in_lane := (
			Geometry2D.get_closest_point_to_segment(at, lane_from, lane_to).distance_to(at)
			<= LANE_RADIUS
		)
		if in_wave or in_lane:
			if not bean.has("catfish_row"):
				swallowed += 1
			spawner.remove_at(i)
	for step in range(LINE_LENGTH):
		var target := Vector2(cell + lane * (LINE_START + step))
		if is_blocked.is_valid() and bool(is_blocked.call(target)):
			continue
		spawner.add_bean(target, row_color, true)
		var row_bean := spawner.beans[spawner.beans.size() - 1]
		row_bean["catfish_row"] = true
		spat.append(row_bean)
	for _i in range(swallowed):
		spawner.spawn_bean()
	waves += 1
	wave_flash = 0.0
	if row_color == BLUE:
		_announce("fx.catfishRowBlue")
	elif row_color == RED:
		_announce("fx.catfishRowRed")
	_play("catfish_wave")
	if effects != null:
		effects.spawn_ripple(Vector3(center.x, 0.0, center.y), radius * 2.4, 1.0, 1.3)
		if not reduced_quality:
			for i in range(6):
				var angle := TAU * i / 6.0
				var ring := center + Vector2(cos(angle), sin(angle)) * radius * 0.7
				effects.spawn_ripple(Vector3(ring.x, 0.0, ring.y), 1.8, 0.8, 0.8)
		effects.spawn_particles(Vector3(center.x, 0.6, center.y), Color(0.75, 0.95, 1.0), 12)
	wave_raised.emit(center, swallowed)
	if harmful:
		wave_crashed.emit(center, radius)


func lane_directions(at: Vector2i) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	for direction in LANES:
		var end := at + direction * (LINE_START + LINE_LENGTH - 1)
		if end.x >= 0 and end.y >= 0 and end.x < cols and end.y < rows:
			result.append(direction)
	return result


## Picks a lane whose whole row can be spat with no shed skin between the row
## and the catfish; failing that, the clearest one, so a wave is never held up.
## keep_current holds the telegraphed lane while it is still among the best.
func _choose_lane(keep_current: bool = false) -> void:
	var best: Array[Vector2i] = []
	var best_score := -1
	for direction in lane_directions(cell):
		var score := _lane_score(direction)
		if score > best_score:
			best_score = score
			best.clear()
		if score == best_score:
			best.append(direction)
	if best.is_empty() or (keep_current and lane in best):
		return
	lane = best[rng.randi_range(0, best.size() - 1)]


## Row cells the wave can fill (beans it swallows don't count against it),
## with a large bonus when the path back to the catfish has no shed skin.
func _lane_score(direction: Vector2i) -> int:
	var score := 0
	for step in range(LINE_LENGTH):
		var target := Vector2(cell + direction * (LINE_START + step))
		var check := is_blocked_ignoring_beans if is_blocked_ignoring_beans.is_valid() else is_blocked
		if not check.is_valid() or not bool(check.call(target)):
			score += 1
	# The worm eats the row toward the catfish, so sweep that whole approach in
	# one-cell steps: a long segment would wrap the short way round the pond.
	if is_hazard.is_valid():
		for step in range(1, LINE_START + LINE_LENGTH - 1):
			if bool(is_hazard.call(Vector2(cell + direction * step), Vector2(cell + direction * (step + 1)))):
				return score
	return score + LINE_LENGTH + 1


## A gilded row bean that turns back joins the current row (so the next wave
## recalls it); returns false once the catfish is gone and the bean should vanish.
func adopt_row_bean(bean: Dictionary) -> bool:
	if not is_active():
		return false
	bean["catfish_row"] = true
	spat.append(bean)
	return true


func _pick_spot() -> Vector2i:
	var best := Vector2i(-1, -1)
	var best_score := -INF
	for _attempt in range(SPOT_ATTEMPTS):
		var at := Vector2i(
			rng.randi_range(SPOT_MARGIN, maxi(SPOT_MARGIN, cols - 1 - SPOT_MARGIN)),
			rng.randi_range(SPOT_MARGIN, maxi(SPOT_MARGIN, rows - 1 - SPOT_MARGIN)),
		)
		if lane_directions(at).is_empty():
			continue
		if creatures != null and creatures._turtle_near(Vector2(at), 4.0):
			continue
		var worm := _worm_distance(Vector2(at))
		var head := _head_distance(Vector2(at))
		if worm >= SPOT_WORM_DISTANCE and head >= SPOT_HEAD_DISTANCE:
			return at
		var score := minf(worm, head * 0.7)
		if worm >= LANDING_CLEAR_RADIUS and score > best_score:
			best_score = score
			best = at
	return best


func _gold_cells() -> Array[Vector2]:
	var result: Array[Vector2] = []
	var reach := ceili(GOLD_RADIUS)
	for dy in range(-reach, reach + 1):
		for dx in range(-reach, reach + 1):
			var at := cell + Vector2i(dx, dy)
			if at.x < 0 or at.y < 0 or at.x >= cols or at.y >= rows:
				continue
			if Vector2(dx, dy).length() <= GOLD_RADIUS:
				result.append(Vector2(at))
	var center := Vector2(cell)
	# Nearest first, with a seeded shuffle inside each ring so the pile looks scattered.
	var order := {}
	for at in result:
		order[at] = rng.randf()
	result.sort_custom(
		func(a: Vector2, b: Vector2) -> bool:
			var ring_a := roundi(a.distance_to(center))
			var ring_b := roundi(b.distance_to(center))
			if ring_a != ring_b:
				return ring_a < ring_b
			return float(order[a]) < float(order[b])
	)
	return result


# ── Helpers ──────────────────────────────────────────────────────────────────

func _bean_index(bean: Dictionary) -> int:
	for i in range(spawner.beans.size()):
		if is_same(spawner.beans[i], bean):
			return i
	return -1


func _worm_distance(at: Vector2) -> float:
	if snake == null:
		return INF
	var best := INF
	for segment in snake.cells:
		best = minf(best, DaiDaiRules.wrapped_delta(at, segment, cols, rows).length())
	return best


## Closest any worm segment comes to the straight path from -> to.
func _path_worm_distance(from: Vector2, to: Vector2) -> float:
	if snake == null:
		return INF
	var best := INF
	for segment in snake.cells:
		var offset := DaiDaiRules.wrapped_delta(from, segment, cols, rows)
		var closest := Geometry2D.get_closest_point_to_segment(offset, Vector2.ZERO, to - from)
		best = minf(best, closest.distance_to(offset))
	return best


func _in_head_path(at: Vector2, radius: float) -> bool:
	if snake == null or snake.cells.is_empty():
		return false
	var head := snake.cells[0]
	var next := DaiDaiRules.wrap_position(head + snake.next_direction.normalized(), cols, rows)
	return DaiDaiRules.movement_hits(head, next, at, radius, cols, rows)


func _head_distance(at: Vector2) -> float:
	if snake == null or snake.cells.is_empty():
		return INF
	return DaiDaiRules.wrapped_delta(at, snake.cells[0], cols, rows).length()


func _play(sound: String) -> void:
	if audio != null:
		audio.play(sound)


func _announce(key: String, values: Dictionary = {}) -> void:
	if hud != null:
		hud.show_effect(hud.translate(key, values))


# ── Visuals ──────────────────────────────────────────────────────────────────

func _animate() -> void:
	if visuals.is_empty():
		return
	var root := visuals["root"] as Node3D
	var body := visuals["body"] as Node3D
	var shadow := visuals["shadow"] as Node3D
	var shadow_material := visuals["shadow_material"] as StandardMaterial3D
	var marker := visuals["marker"] as Node3D
	var marker_material := visuals["marker_material"] as StandardMaterial3D
	var ring := visuals["ring"] as Node3D
	var ring_material := visuals["ring_material"] as StandardMaterial3D
	var radius := float(params()["radius"])
	var time := clock
	# It faces where it swims, then turns to spit its row down the lane.
	var facing := Vector2(lane)
	if state == "swim":
		facing = Vector2(swim_target) - pos
	if facing.length_squared() > 0.0001:
		body.rotation.y = lerp_angle(body.rotation.y, atan2(facing.x, facing.y), 0.12)
	var lift := 0.0
	var tilt := 0.0
	var fade := 1.0
	match state:
		"shadow":
			var grow := clampf(t / SHADOW_TIME, 0.0, 1.0)
			shadow.scale = Vector3(1.0, 1.0, 1.0) * lerpf(0.35, 1.0, grow)
			shadow_material.albedo_color.a = lerpf(0.12, 0.5, grow)
		"surface":
			var progress := clampf(t / SURFACE_TIME, 0.0, 1.0)
			lift = lerpf(SURFACE_FROM_Y, 0.0, 1.0 - pow(1.0 - progress, 2.0))
			shadow_material.albedo_color.a = lerpf(0.5, 0.35, progress)
		"rear":
			var progress := clampf(t / REAR_TIME, 0.0, 1.0)
			lift = sin(progress * PI) * 0.5
			tilt = -sin(progress * PI) * 0.35
		"defeated":
			var progress := clampf(t / DEFEAT_TIME, 0.0, 1.0)
			lift = progress * progress * 5.0
			body.rotation.z = sin(t * 30.0) * 0.4 * (1.0 - progress)
			fade = 1.0 - progress
		"leave":
			var progress := clampf(t / LEAVE_TIME, 0.0, 1.0)
			lift = progress * progress * SURFACE_FROM_Y
			fade = 1.0 - progress
		"up":
			if stun > 0.0:
				body.rotation.z = sin(time * 14.0) * 0.18
			elif stagger > 0.0:
				body.rotation.z = sin(stagger * 30.0) * 0.25
		"swim":
			if not swim_waiting:
				body.rotation.z = sin(time * 6.0) * 0.08
	if state not in ["swim", "defeated"] and stun <= 0.0 and stagger <= 0.0:
		body.rotation.z = lerpf(body.rotation.z, 0.0, 0.2)
	var settled := is_solid()
	shadow.visible = state == "shadow" or state == "surface"
	marker.visible = state == "shadow" or state == "surface"
	if marker.visible:
		marker_material.albedo_color.a = 0.45 + sin(time * 9.0) * 0.35
		marker.scale = Vector3(1.0, 0.15, 1.0) * (1.0 + sin(time * 9.0) * 0.08)
	if settled:
		lift += sin(time * 2.0) * 0.05
	if hurt > 0.0:
		var squash := sin(hurt * 40.0) * 0.12
		body.scale = Vector3(1.0 + squash, 1.0 - squash, 1.0 + squash)
	else:
		body.scale = Vector3.ONE * maxf(0.2, fade)
	body.position.y = lift
	body.rotation.x = tilt
	var tail := visuals["tail"] as Node3D
	var beat := 3.0
	if state == "rear" or (state == "swim" and not swim_waiting):
		beat = 9.0
	tail.rotation.y = sin(time * beat) * 0.45
	var whiskers := visuals["whiskers"] as Array
	for i in range(whiskers.size()):
		var whisker := whiskers[i] as Node3D
		whisker.rotation.x = sin(time * 2.6 + i) * 0.18
	# Wave zone: pulses while it rears up to strike, then sweeps outward.
	ring.visible = state == "rear" or wave_flash >= 0.0
	if state == "rear":
		ring.scale = Vector3(radius, 1.0, radius)
		ring_material.albedo_color = Color(1.0, 0.3, 0.22, 0.45 + sin(t * 14.0) * 0.3)
	elif wave_flash >= 0.0:
		var sweep := clampf(wave_flash / WAVE_SHOW_TIME, 0.0, 1.0)
		var size := lerpf(radius * 0.3, radius * 1.15, sweep)
		ring.scale = Vector3(size, 1.0, size)
		ring_material.albedo_color = Color(0.7, 0.95, 1.0, 0.75 * (1.0 - sweep))
	var pips := visuals["pips"] as Node3D
	pips.visible = settled
	if settled and float(params()["stay"]) - stay <= WARN_BEFORE_LEAVE:
		pips.visible = sin(time * 12.0) > -0.3
	pips.position.y = 2.5 + lift + sin(time * 3.0) * 0.06
	# The HP lights pulse while a laser would crit.
	pips.scale = Vector3.ONE * (1.0 + 0.3 * absf(sin(time * 10.0)) if is_vulnerable() else 1.0)
	root.position = Vector3(pos.x, 0.0, pos.y)


func _refresh_pips() -> void:
	if visuals.is_empty():
		return
	var full := _material(Color(1.0, 0.55, 0.1), 0.3, 0.9)
	var spent := _material(Color(0.3, 0.3, 0.32), 0.6)
	var pip_nodes := visuals["pip_nodes"] as Array
	for i in range(pip_nodes.size()):
		var pip := pip_nodes[i] as MeshInstance3D
		var remaining := i < HP - hits
		pip.material_override = full if remaining else spent
		pip.scale = Vector3.ONE * (0.36 if remaining else 0.24)


func _build_visuals() -> void:
	_clear_visuals()
	visuals = build_model()
	add_child(visuals["root"] as Node3D)
	_refresh_pips()


## Builds the catfish nodes without adding them to the tree (game.gd also draws
## one during shader warmup so the first visit does not hitch).
func build_model() -> Dictionary:
	var root := Node3D.new()
	root.name = "CatfishKing"
	var body := Node3D.new()
	root.add_child(body)
	var model := Node3D.new()
	model.scale = Vector3.ONE * MODEL_SCALE
	body.add_child(model)
	var skin := _material(Color(0.36, 0.33, 0.26), 0.55, 0.04)
	var dark := _material(Color(0.22, 0.2, 0.16), 0.6)
	var belly := _material(Color(0.86, 0.82, 0.68), 0.5)
	var gold := _material(Color(1.0, 0.8, 0.22), 0.2, 0.6)
	_part(model, skin, Vector3(1.45, 0.8, 2.3), Vector3(0.0, 0.45, -0.15), true)
	_part(model, belly, Vector3(1.15, 0.45, 1.9), Vector3(0.0, 0.28, -0.05))
	_part(model, skin, Vector3(1.6, 0.72, 1.15), Vector3(0.0, 0.48, 0.75), true)
	_part(model, dark, Vector3(1.0, 0.14, 0.3), Vector3(0.0, 0.36, 1.28))
	_part(model, dark, Vector3(0.12, 0.42, 0.9), Vector3(0.0, 0.92, -0.3))
	for side in [-1.0, 1.0]:
		var base := Vector3(side * 0.5, 0.72, 0.95)
		_part(model, _material(Color(0.98, 0.96, 0.85), 0.3), Vector3.ONE * 0.2, base)
		_part(
			model, _material(Color(0.07, 0.07, 0.07), 0.4), Vector3.ONE * 0.11,
			base + Vector3(side * 0.03, 0.03, 0.08),
		)
	var whiskers: Array[Node3D] = []
	for data in [[-1.0, 1.4], [1.0, 1.4], [-1.0, 0.9], [1.0, 0.9]]:
		var side := float(data[0])
		var whisker := Node3D.new()
		whisker.position = Vector3(side * 0.48, 0.38, 1.25)
		whisker.rotation.y = side * (0.75 if float(data[1]) > 1.0 else 1.15)
		model.add_child(whisker)
		var length := float(data[1])
		_part(whisker, dark, Vector3(0.07, 0.07, length), Vector3(0.0, -0.05, length / 2.0))
		whiskers.append(whisker)
	var tail := Node3D.new()
	tail.position = Vector3(0.0, 0.45, -1.25)
	model.add_child(tail)
	_part(tail, _material(Color(0.3, 0.27, 0.21, 0.9), 0.4), Vector3(0.1, 0.7, 0.8), Vector3(0.0, 0.0, -0.35))
	# A little gold crown marks the king.
	_part(model, gold, Vector3(0.62, 0.12, 0.5), Vector3(0.0, 0.88, 0.7))
	for x in [-0.22, 0.0, 0.22]:
		var spike := MeshInstance3D.new()
		var prism := PrismMesh.new()
		prism.size = Vector3(0.18, 0.3, 0.12)
		spike.mesh = prism
		spike.material_override = gold
		spike.position = Vector3(x, 1.06 + (0.05 if x == 0.0 else 0.0), 0.7)
		spike.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		model.add_child(spike)

	var shadow_material := _overlay_material(Color(0.02, 0.04, 0.05, 0.12))
	var shadow := Node3D.new()
	shadow.rotation.y = atan2(float(lane.x), float(lane.y))
	root.add_child(shadow)
	_part(shadow, shadow_material, Vector3(1.9, 0.02, 3.0), Vector3(0.0, 0.03, 0.0))
	var marker_material := _overlay_material(Color(1.0, 0.55, 0.15, 0.6))
	var marker := _torus(root, marker_material, 1.25, 1.45)
	marker.position.y = 0.06
	var ring_material := _overlay_material(Color(0.7, 0.95, 1.0, 0.0))
	var ring := _torus(root, ring_material, 0.9, 1.0)
	ring.position.y = 0.08
	ring.visible = false

	var pips := Node3D.new()
	root.add_child(pips)
	var pip_nodes: Array[MeshInstance3D] = []
	for i in range(HP):
		var pip := _part(pips, _material(Color(1.0, 0.55, 0.1), 0.3, 0.9), Vector3.ONE * 0.3)
		pip.position = Vector3((i - (HP - 1) / 2.0) * 0.55, 0.0, 0.0)
		pip_nodes.append(pip)
	body.rotation.y = atan2(float(lane.x), float(lane.y))
	return {
		"root": root,
		"body": body,
		"tail": tail,
		"whiskers": whiskers,
		"shadow": shadow,
		"shadow_material": shadow_material,
		"marker": marker,
		"marker_material": marker_material,
		"ring": ring,
		"ring_material": ring_material,
		"pips": pips,
		"pip_nodes": pip_nodes,
	}


func _clear_visuals() -> void:
	var root = visuals.get("root")
	if is_instance_valid(root):
		(root as Node).free()
	visuals.clear()


func _material(color: Color, roughness: float = 0.5, emission: float = 0.0) -> StandardMaterial3D:
	var key := "%s|%.2f|%.2f" % [color.to_html(), roughness, emission]
	if materials.has(key):
		return materials[key]
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = roughness
	if color.a < 1.0:
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	if emission > 0.0:
		material.emission_enabled = true
		material.emission = color
		material.emission_energy_multiplier = emission
	materials[key] = material
	return material


func _overlay_material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	return material


func _part(
	parent: Node3D,
	material: Material,
	size: Vector3,
	offset: Vector3 = Vector3.ZERO,
	casts_shadow: bool = false,
) -> MeshInstance3D:
	if sphere_mesh == null:
		sphere_mesh = SphereMesh.new()
		sphere_mesh.radius = 0.5
		sphere_mesh.height = 1.0
		sphere_mesh.radial_segments = 10 if reduced_quality else 18
		sphere_mesh.rings = 6 if reduced_quality else 12
	var instance := MeshInstance3D.new()
	instance.mesh = sphere_mesh
	instance.material_override = material
	instance.scale = size
	instance.position = offset
	instance.cast_shadow = (
		GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		if casts_shadow and not reduced_quality
		else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	)
	parent.add_child(instance)
	return instance


func _torus(parent: Node3D, material: Material, inner: float, outer: float) -> MeshInstance3D:
	var torus := TorusMesh.new()
	torus.inner_radius = inner
	torus.outer_radius = outer
	torus.rings = 16 if reduced_quality else 40
	torus.ring_segments = 4 if reduced_quality else 6
	var instance := MeshInstance3D.new()
	instance.mesh = torus
	instance.material_override = material
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(instance)
	return instance
