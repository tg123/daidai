extends Node3D
class_name DaiDaiPondCreatures

## Ambient pond wildlife. Creatures run on the game clock (they freeze while
## paused) and stay in plain field coordinates; worm-facing checks use the
## torus distance so they agree with the worm's edge wrapping.
##   - Fish swim across and bump beans somewhere else.
##   - Dragonflies perch on a bean; eating that bean pays a bonus.
##   - Frogs pop out of the water and snatch a bean with their tongue.
##   - Turtles crawl across after a telegraphed warning; bumping one is fatal.

signal fish_bumped_bean(cell: Vector2)
signal dragonfly_bonus(cell: Vector2, bonus: int)
signal frog_snatched_bean(cell: Vector2)
signal frog_scared(pos: Vector2)
signal turtle_incoming(entry: Vector2)

enum Kind { FISH, DRAGONFLY, FROG, TURTLE }

const DRAGONFLY_BONUS := 20
const OFFSCREEN_MARGIN := 2.5

const FISH_SPEED := 3.2
const FISH_Y := 1.15
const FISH_BUMP_RADIUS := 0.95
const FISH_MAX_BUMPS := 3

const DRAGONFLY_ARRIVE_TIME := 1.4
const DRAGONFLY_PERCH_TIME := 14.0
const DRAGONFLY_LEAVE_TIME := 1.3
const DRAGONFLY_PERCH_HEIGHT := 0.5

const FROG_ENTER_TIME := 0.7
const FROG_AIM_TIME := 1.1
const FROG_TONGUE_OUT_TIME := 0.2
const FROG_TONGUE_IN_TIME := 0.25
const FROG_GULP_TIME := 0.55
const FROG_LEAVE_TIME := 0.7
const FROG_REACH := 4.5
const FROG_SCARE_RADIUS := 2.2
const FROG_MOUTH := Vector3(0.0, 0.34, 0.46)
const FROG_SAC_SIZE := 0.26

const TURTLE_SPEED := 1.1
const TURTLE_WARNING_TIME := 2.6
const TURTLE_HIT_RADIUS := 1.0
const TURTLE_WAIT_RADIUS := 1.15

const BEAN_SLIDE_TIME := 0.45

## [first min, first max, repeat min, repeat max] in seconds of active play.
const SCHEDULE := {
	Kind.FISH: [8.0, 14.0, 14.0, 26.0],
	Kind.DRAGONFLY: [16.0, 26.0, 22.0, 36.0],
	Kind.FROG: [28.0, 42.0, 30.0, 48.0],
	Kind.TURTLE: [45.0, 70.0, 50.0, 80.0],
}
const RETRY_DELAY := 4.0

var cols := 40
var rows := 30
var auto_spawn := true
var clock := 0.0
var next_spawn := {}
var creatures: Array[Dictionary] = []
var slides: Array[Dictionary] = []
var rng := RandomNumberGenerator.new()
## Daily challenge timing seed; 0 draws spawn timing from rng (classic).
var schedule_seed := 0
## One timing stream per kind so one creature's retries never shift another's.
var schedule_rngs := {}
## Multiplies every spawn delay; below 1.0 creatures visit more often.
var schedule_scale := 1.0
## Per-kind multipliers on top of schedule_scale (the dragonfly lure upgrade).
var kind_scale := {}
## Frogs still come but their tongues slip off the beans (frog guard upgrade).
var frog_guard := false
var reduced_quality := false
var snake: DaiDaiSnake
var spawner: DaiDaiBeanSpawner
var effects: DaiDaiEffects
var audio: DaiDaiAudio
var hud: DaiDaiHUD
var is_blocked: Callable
var materials := {}
var sphere_meshes := {}
var bean_shader: Shader
var bean_meshes: Array[ArrayMesh] = []
var bean_materials: Array[ShaderMaterial] = []
var halo_texture: GradientTexture2D


func _ready() -> void:
	rng.randomize()
	reduced_quality = DaiDaiWebQuality.use_reduced_quality()
	bean_shader = DaiDaiBeanVisuals.create_shader()
	for color_index in range(DaiDaiRules.COLORS.size()):
		bean_meshes.append(DaiDaiBeanVisuals.create_mesh(color_index, true))
		bean_materials.append(DaiDaiBeanVisuals.create_material(color_index, bean_shader))
	if not reduced_quality:
		var gradient := Gradient.new()
		gradient.offsets = PackedFloat32Array([0.0, 0.45, 1.0])
		gradient.colors = PackedColorArray([
			Color(0.75, 1.0, 0.95, 0.4),
			Color(0.35, 0.9, 1.0, 0.14),
			Color(0.35, 0.9, 1.0, 0.0),
		])
		halo_texture = GradientTexture2D.new()
		halo_texture.width = 64
		halo_texture.height = 64
		halo_texture.gradient = gradient
		halo_texture.fill = GradientTexture2D.FILL_RADIAL
		halo_texture.fill_from = Vector2(0.5, 0.5)
		halo_texture.fill_to = Vector2(1.0, 0.5)


func setup(
	new_snake: DaiDaiSnake,
	new_spawner: DaiDaiBeanSpawner,
	new_effects: DaiDaiEffects,
	new_audio: DaiDaiAudio,
	new_hud: DaiDaiHUD,
	blocked_check: Callable,
) -> void:
	snake = new_snake
	spawner = new_spawner
	effects = new_effects
	audio = new_audio
	hud = new_hud
	is_blocked = blocked_check


func reset(new_cols: int, new_rows: int) -> void:
	cols = new_cols
	rows = new_rows
	for creature in creatures:
		_free_creature(creature)
	creatures.clear()
	slides.clear()
	clock = 0.0
	kind_scale.clear()
	frog_guard = false
	schedule_rngs.clear()
	for kind in SCHEDULE:
		if schedule_seed != 0:
			var stream := RandomNumberGenerator.new()
			stream.seed = hash([schedule_seed, kind])
			schedule_rngs[kind] = stream
		var timing: Array = SCHEDULE[kind]
		next_spawn[kind] = _schedule_source(kind).randf_range(
			float(timing[0]), float(timing[1])
		) * schedule_scale


## Advance every creature by delta seconds of active play.
func advance(delta: float) -> void:
	clock += delta
	if auto_spawn:
		_update_schedule()
	_update_slides(delta)
	for i in range(creatures.size() - 1, -1, -1):
		var creature := creatures[i]
		var finished := false
		match int(creature["kind"]):
			Kind.FISH:
				finished = _update_fish(creature, delta)
			Kind.DRAGONFLY:
				finished = _update_dragonfly(creature, delta)
			Kind.FROG:
				finished = _update_frog(creature, delta)
			Kind.TURTLE:
				finished = _update_turtle(creature, delta)
		if finished:
			_free_creature(creature)
			creatures.remove_at(i)


## True when a worm head moving from -> to runs into a crawling turtle.
func blocks_movement(from: Vector2, to: Vector2) -> bool:
	for creature in creatures:
		if int(creature["kind"]) != Kind.TURTLE or creature["state"] != "crawl":
			continue
		var position := creature["pos"] as Vector2
		if not _inside_field(position):
			continue
		if DaiDaiRules.movement_hits(from, to, position, TURTLE_HIT_RADIUS, cols, rows):
			return true
	return false


## Called for every bean the worm eats; returns the extra score it earned.
func claim_bean_bonus(bean: Dictionary) -> int:
	for creature in creatures:
		if int(creature["kind"]) != Kind.DRAGONFLY or creature["state"] != "perch":
			continue
		if not is_same(creature["bean"], bean):
			continue
		var cell := Vector2(bean["x"], bean["y"])
		_dragonfly_take_off(creature)
		if effects != null:
			effects.spawn_particles(Vector3(cell.x, 0.4, cell.y), Color(0.4, 0.95, 1.0), 10)
		if audio != null:
			audio.play("gold")
		if hud != null:
			hud.show_effect(hud.translate("fx.dragonfly", {"bonus": DRAGONFLY_BONUS}))
		dragonfly_bonus.emit(cell, DRAGONFLY_BONUS)
		return DRAGONFLY_BONUS
	return 0


func count(kind: int) -> int:
	var total := 0
	for creature in creatures:
		if int(creature["kind"]) == kind:
			total += 1
	return total


func find_first(kind: int) -> Dictionary:
	for creature in creatures:
		if int(creature["kind"]) == kind:
			return creature
	return {}


# ── Spawning ─────────────────────────────────────────────────────────────────

func spawn_fish(start: Vector2 = Vector2.INF, heading: Vector2 = Vector2.ZERO) -> bool:
	if start == Vector2.INF or heading.is_zero_approx():
		var side := rng.randi_range(0, 3)
		var inward: Vector2 = [Vector2.RIGHT, Vector2.LEFT, Vector2.DOWN, Vector2.UP][side]
		heading = inward.rotated(rng.randf_range(-0.4, 0.4))
		match side:
			0:
				start = Vector2(-OFFSCREEN_MARGIN, rng.randf_range(1.0, rows - 2.0))
			1:
				start = Vector2(cols - 1.0 + OFFSCREEN_MARGIN, rng.randf_range(1.0, rows - 2.0))
			2:
				start = Vector2(rng.randf_range(1.0, cols - 2.0), -OFFSCREEN_MARGIN)
			_:
				start = Vector2(rng.randf_range(1.0, cols - 2.0), rows - 1.0 + OFFSCREEN_MARGIN)
	var palette: Array[Color] = [
		Color(1.0, 0.48, 0.12),
		Color(1.0, 0.76, 0.2),
		Color(0.92, 0.22, 0.14),
	]
	var visuals := _build_fish(palette[rng.randi_range(0, palette.size() - 1)])
	add_child(visuals["node"] as Node3D)
	var creature := {
		"kind": Kind.FISH,
		"state": "swim",
		"pos": start,
		"heading": heading.normalized(),
		"remaining": _offscreen_exit_distance(start, heading.normalized()),
		"t": 0.0,
		"phase": rng.randf_range(0.0, TAU),
		"bumps": 0,
		"bumped": {},
		"wake": 0.0,
	}
	creature.merge(visuals)
	creatures.append(creature)
	_update_fish(creature, 0.0)
	return true


func spawn_dragonfly(target: Dictionary = {}) -> bool:
	if target.is_empty():
		target = _pick_bean(4.0, true)
	if target.is_empty() or not _bean_alive(target):
		return false
	var visuals := _build_dragonfly()
	add_child(visuals["node"] as Node3D)
	var creature := {
		"kind": Kind.DRAGONFLY,
		"state": "arrive",
		"bean": target,
		"t": 0.0,
		"from": _offscreen_air_point(),
		"to": Vector3.ZERO,
		"phase": rng.randf_range(0.0, TAU),
	}
	creature.merge(visuals)
	creatures.append(creature)
	_update_dragonfly(creature, 0.0)
	return true


func spawn_frog(target: Dictionary = {}, perch: Vector2 = Vector2.INF) -> bool:
	var candidates: Array[Dictionary] = []
	if target.is_empty():
		for bean in spawner.beans:
			if _is_landed(bean) and not _is_sliding(bean) and _worm_distance(_bean_cell(bean)) >= 3.5:
				candidates.append(bean)
		_shuffle(candidates)
	elif _bean_alive(target):
		candidates.append(target)
	for bean in candidates.slice(0, 6):
		var spot := perch if perch != Vector2.INF else _pick_frog_perch(_bean_cell(bean))
		if spot == Vector2.INF:
			continue
		var visuals := _build_frog()
		add_child(visuals["node"] as Node3D)
		var outward := (spot - _bean_cell(bean)).normalized()
		if outward.is_zero_approx():
			outward = Vector2.DOWN
		var creature := {
			"kind": Kind.FROG,
			"state": "enter",
			"bean": bean,
			"pos": spot,
			"t": 0.0,
			"from": Vector3(spot.x + outward.x * 1.4, -0.9, spot.y + outward.y * 1.4),
			"to": Vector3(spot.x, 0.0, spot.y),
			"tongue_target": Vector3.ZERO,
			"held": false,
		}
		creature.merge(visuals)
		(creature["node"] as Node3D).rotation.y = atan2(-outward.x, -outward.y)
		creatures.append(creature)
		_update_frog(creature, 0.0)
		return true
	return false


## side: 0 enters from the left, 1 right, 2 top, 3 bottom. lane is the row/column.
func spawn_turtle(side: int = -1, lane: float = -1.0) -> bool:
	if side < 0:
		var sides: Array[int] = []
		if cols <= rows * 1.3:
			sides.append_array([0, 1])
		if rows <= cols * 1.3:
			sides.append_array([2, 3])
		side = sides[rng.randi_range(0, sides.size() - 1)]
	var horizontal := side < 2
	var lane_span := rows if horizontal else cols
	var travel_span := cols if horizontal else rows
	if lane < 0.0:
		lane = _pick_turtle_lane(lane_span, horizontal)
	var heading: Vector2 = [Vector2.RIGHT, Vector2.LEFT, Vector2.DOWN, Vector2.UP][side]
	var start: Vector2
	var entry: Vector2
	match side:
		0:
			start = Vector2(-OFFSCREEN_MARGIN, lane)
			entry = Vector2(0.3, lane)
		1:
			start = Vector2(cols - 1.0 + OFFSCREEN_MARGIN, lane)
			entry = Vector2(cols - 1.3, lane)
		2:
			start = Vector2(lane, -OFFSCREEN_MARGIN)
			entry = Vector2(lane, 0.3)
		_:
			start = Vector2(lane, rows - 1.0 + OFFSCREEN_MARGIN)
			entry = Vector2(lane, rows - 1.3)
	var visuals := _build_turtle()
	var node := visuals["node"] as Node3D
	node.visible = false
	add_child(node)
	var marker := _build_warning_marker()
	(marker["marker"] as Node3D).position = Vector3(entry.x, 0.06, entry.y)
	(marker["marker"] as Node3D).rotation.y = atan2(heading.x, heading.y)
	add_child(marker["marker"] as Node3D)
	var creature := {
		"kind": Kind.TURTLE,
		"state": "warning",
		"pos": start,
		"heading": heading,
		"remaining": float(travel_span) - 1.0 + OFFSCREEN_MARGIN * 2.0,
		"t": 0.0,
		"waiting": false,
		"retract": 0.0,
		"stride": 0.0,
	}
	creature.merge(visuals)
	creature.merge(marker)
	creatures.append(creature)
	_update_turtle(creature, 0.0)
	if hud != null:
		hud.show_effect(hud.translate("fx.turtle"))
	if audio != null:
		audio.play("plop")
	turtle_incoming.emit(entry)
	return true


func _update_schedule() -> void:
	for kind in SCHEDULE:
		if clock < float(next_spawn[kind]):
			continue
		var spawned := false
		if count(kind) == 0:
			match kind:
				Kind.FISH:
					spawned = spawn_fish()
				Kind.DRAGONFLY:
					spawned = spawn_dragonfly()
				Kind.FROG:
					spawned = spawn_frog()
				Kind.TURTLE:
					spawned = spawn_turtle()
		var timing: Array = SCHEDULE[kind]
		var source := _schedule_source(kind)
		if not spawned and source == rng:
			next_spawn[kind] = clock + RETRY_DELAY
			continue
		# Seeded streams draw on every decision so their sequence never depends on the route.
		var delay := source.randf_range(float(timing[2]), float(timing[3])) * schedule_scale
		delay *= float(kind_scale.get(kind, 1.0))
		next_spawn[kind] = clock + (delay if spawned else RETRY_DELAY)


## Rescales `kind`'s spawn delays; the visit already scheduled moves too.
func set_kind_scale(kind: int, scale: float) -> void:
	var previous := float(kind_scale.get(kind, 1.0))
	kind_scale[kind] = scale
	if next_spawn.has(kind) and float(next_spawn[kind]) > clock:
		next_spawn[kind] = clock + (float(next_spawn[kind]) - clock) * scale / previous


func _schedule_source(kind: int) -> RandomNumberGenerator:
	return schedule_rngs.get(kind, rng)


## Fisher-Yates driven by rng so seeded runs pick the same targets.
func _shuffle(items: Array) -> void:
	for i in range(items.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var swap: Variant = items[i]
		items[i] = items[j]
		items[j] = swap


# ── Fish ─────────────────────────────────────────────────────────────────────

func _update_fish(creature: Dictionary, delta: float) -> bool:
	var t := float(creature["t"]) + delta
	creature["t"] = t
	var heading := creature["heading"] as Vector2
	var position := (creature["pos"] as Vector2) + heading * FISH_SPEED * delta
	creature["pos"] = position
	creature["remaining"] = float(creature["remaining"]) - FISH_SPEED * delta
	var phase := float(creature["phase"])
	var side := Vector2(-heading.y, heading.x)
	var visual := position + side * sin(t * 2.2 + phase) * 0.35
	var facing := (heading * FISH_SPEED + side * cos(t * 2.2 + phase) * 0.77).normalized()
	var node := creature["node"] as Node3D
	node.position = Vector3(visual.x, FISH_Y + sin(t * 1.7 + phase) * 0.08, visual.y)
	node.rotation.y = atan2(facing.x, facing.y)
	(creature["tail"] as Node3D).rotation.y = sin(t * 11.0 + phase) * 0.5
	for i in range((creature["fins"] as Array).size()):
		var fin := (creature["fins"] as Array)[i] as Node3D
		fin.rotation.z = (1.0 if i == 0 else -1.0) * (0.25 + sin(t * 7.0 + phase) * 0.25)

	if spawner != null and int(creature["bumps"]) < FISH_MAX_BUMPS:
		var bumped := creature["bumped"] as Dictionary
		for bean in spawner.beans:
			if int(creature["bumps"]) >= FISH_MAX_BUMPS:
				break
			var id := (bean["node"] as Node).get_instance_id()
			if bumped.has(id) or not _is_landed(bean) or _is_sliding(bean):
				continue
			if _bean_cell(bean).distance_to(visual) > FISH_BUMP_RADIUS:
				continue
			bumped[id] = true
			if _push_bean(bean, facing, rng.randf_range(2.0, 3.2)):
				creature["bumps"] = int(creature["bumps"]) + 1
				# Lets the "eat a fish-bumped bean" mission recognise it later.
				bean["fish_bumped"] = true
				fish_bumped_bean.emit(_bean_cell(bean))
				if audio != null:
					audio.play("plop")

	if effects != null and not reduced_quality and _inside_field(position):
		creature["wake"] = float(creature["wake"]) - delta
		if float(creature["wake"]) <= 0.0:
			creature["wake"] = 0.4
			effects.spawn_ripple(Vector3(visual.x, 0.0, visual.y), 1.2, 0.6, 0.45)
	return float(creature["remaining"]) <= 0.0


# ── Dragonfly ────────────────────────────────────────────────────────────────

func _update_dragonfly(creature: Dictionary, delta: float) -> bool:
	var t := float(creature["t"]) + delta
	creature["t"] = t
	var node := creature["node"] as Node3D
	var bean := creature["bean"] as Dictionary
	var phase := float(creature["phase"])
	var state := String(creature["state"])
	var flying := true
	if state != "leave" and not _bean_alive(bean):
		_dragonfly_take_off(creature)
		state = "leave"
		t = 0.0
	match state:
		"arrive":
			var perch := _dragonfly_perch(bean)
			var progress := clampf(t / DRAGONFLY_ARRIVE_TIME, 0.0, 1.0)
			var eased := 1.0 - pow(1.0 - progress, 2.0)
			var from := creature["from"] as Vector3
			var control := from.lerp(perch, 0.5) + Vector3.UP * 2.5
			var previous := node.position
			node.position = _bezier(from, control, perch, eased)
			_face_motion(node, node.position - previous, delta)
			if progress >= 1.0:
				creature["state"] = "perch"
				creature["t"] = 0.0
				if effects != null:
					effects.spawn_ripple(Vector3(perch.x, 0.0, perch.z), 1.4, 0.7, 0.6)
		"perch":
			flying = false
			node.position = _dragonfly_perch(bean) + Vector3.UP * sin(t * 3.0 + phase) * 0.03
			node.rotation.y += delta * 0.35 * sin(t * 0.6 + phase)
			if t >= DRAGONFLY_PERCH_TIME:
				_dragonfly_take_off(creature)
		"leave":
			var progress := clampf(t / DRAGONFLY_LEAVE_TIME, 0.0, 1.0)
			var from := creature["from"] as Vector3
			var to := creature["to"] as Vector3
			var previous := node.position
			node.position = _bezier(from, from + Vector3.UP * 2.5, to, progress * progress)
			_face_motion(node, node.position - previous, delta)
			if progress >= 1.0:
				return true
	var wings := creature["wings"] as Array
	for i in range(wings.size()):
		var wing := wings[i] as Node3D
		var side := 1.0 if i % 2 == 0 else -1.0
		var flap := 0.0
		if flying:
			flap = sin(t * 55.0 + i * 1.3) * 0.65
		else:
			flap = 0.12 + maxf(0.0, sin(t * 1.6 + phase + i)) * 0.15
		wing.rotation.z = side * flap
	var halo = creature.get("halo")
	if halo is Sprite3D:
		(halo as Sprite3D).visible = not flying
		(halo as Sprite3D).modulate.a = 0.75 + sin(t * 4.0) * 0.25
	return false


func _dragonfly_take_off(creature: Dictionary) -> void:
	var node := creature["node"] as Node3D
	creature["state"] = "leave"
	creature["t"] = 0.0
	creature["from"] = node.position
	creature["to"] = _offscreen_air_point()


func _dragonfly_perch(bean: Dictionary) -> Vector3:
	var height := 0.4
	var bean_node = bean.get("node")
	if is_instance_valid(bean_node):
		height = (bean_node as Node3D).position.y
	return Vector3(float(bean["x"]), height + DRAGONFLY_PERCH_HEIGHT, float(bean["y"]))


# ── Frog ─────────────────────────────────────────────────────────────────────

func _update_frog(creature: Dictionary, delta: float) -> bool:
	var t := float(creature["t"]) + delta
	creature["t"] = t
	var node := creature["node"] as Node3D
	var bean := creature["bean"] as Dictionary
	var sac := creature["sac"] as Node3D
	var body := creature["body"] as Node3D
	var state := String(creature["state"])
	match state:
		"enter":
			var progress := clampf(t / FROG_ENTER_TIME, 0.0, 1.0)
			_frog_arc(creature, progress, 1.8)
			node.scale = Vector3.ONE * lerpf(0.35, 1.0, minf(1.0, progress * 2.0))
			if progress >= 1.0:
				_set_frog_state(creature, "aim")
				node.scale = Vector3.ONE
				if effects != null:
					effects.spawn_ripple(node.position, 2.4, 0.8, 0.9)
				if audio != null:
					audio.play("plop")
		"aim":
			if not _bean_alive(bean):
				_frog_leave(creature)
			elif _worm_distance(creature["pos"] as Vector2) < FROG_SCARE_RADIUS:
				frog_scared.emit(creature["pos"] as Vector2)
				_frog_leave(creature)
			else:
				var target := _bean_cell(bean)
				var to_bean := target - (creature["pos"] as Vector2)
				node.rotation.y = lerp_angle(
					node.rotation.y, atan2(to_bean.x, to_bean.y), 1.0 - exp(-10.0 * delta),
				)
				sac.scale = Vector3.ONE * FROG_SAC_SIZE * (1.0 + absf(sin(t * 9.0)) * 0.7)
				if t >= FROG_AIM_TIME:
					if to_bean.length() > FROG_REACH:
						_frog_leave(creature)
					else:
						node.rotation.y = atan2(to_bean.x, to_bean.y)
						sac.scale = Vector3.ONE * FROG_SAC_SIZE
						_set_frog_state(creature, "tongue_out")
		"tongue_out":
			var progress := clampf(t / FROG_TONGUE_OUT_TIME, 0.0, 1.0)
			if _bean_alive(bean):
				# Fish and turtles can slide the bean mid-lick; keep the tongue on it.
				var to_live := _bean_cell(bean) - (creature["pos"] as Vector2)
				if to_live.length_squared() > 0.0001:
					node.rotation.y = atan2(to_live.x, to_live.y)
			var reach := _frog_tongue_length(creature, bean)
			_set_tongue(creature, reach * progress)
			if progress >= 1.0:
				if _bean_alive(bean) and reach <= FROG_REACH + 1.0:
					if frog_guard:
						_frog_slip(bean)
					else:
						_frog_snatch(creature, bean)
				_set_frog_state(creature, "tongue_in")
				creature["reach"] = reach
		"tongue_in":
			var progress := clampf(t / FROG_TONGUE_IN_TIME, 0.0, 1.0)
			_set_tongue(creature, float(creature.get("reach", 0.0)) * (1.0 - progress))
			if progress >= 1.0:
				_set_tongue(creature, 0.0)
				(creature["held_bean"] as Node3D).visible = false
				_set_frog_state(creature, "gulp" if bool(creature["held"]) else "sulk")
		"gulp", "sulk":
			var progress := clampf(t / FROG_GULP_TIME, 0.0, 1.0)
			var squash := sin(progress * PI * (3.0 if state == "gulp" else 1.0)) * 0.12
			body.scale = Vector3(1.0 + squash, 1.0 - squash, 1.0 + squash)
			if progress >= 1.0:
				body.scale = Vector3.ONE
				_frog_leave(creature)
		"leave":
			var progress := clampf(t / FROG_LEAVE_TIME, 0.0, 1.0)
			_frog_arc(creature, progress, 1.6)
			node.scale = Vector3.ONE * lerpf(1.0, 0.3, maxf(0.0, progress * 2.0 - 1.0))
			if progress >= 1.0:
				if effects != null:
					effects.spawn_ripple(node.position, 2.0, 0.7, 0.7)
				return true
	var legs := creature["legs"] as Array
	var airborne := state == "enter" or state == "leave"
	for i in range(legs.size()):
		var leg := legs[i] as Node3D
		leg.rotation.x = -0.9 if airborne and i >= 2 else 0.0
	return false


func _set_frog_state(creature: Dictionary, state: String) -> void:
	creature["state"] = state
	creature["t"] = 0.0


func _frog_arc(creature: Dictionary, progress: float, height: float) -> void:
	var node := creature["node"] as Node3D
	var from := creature["from"] as Vector3
	var to := creature["to"] as Vector3
	node.position = from.lerp(to, progress) + Vector3.UP * sin(progress * PI) * height
	var stretch := sin(progress * PI) * 0.18
	(creature["body"] as Node3D).scale = Vector3(1.0 - stretch, 1.0 + stretch, 1.0 + stretch)


func _frog_leave(creature: Dictionary) -> void:
	var node := creature["node"] as Node3D
	var perch := creature["pos"] as Vector2
	var away := Vector2.ZERO
	if snake != null and not snake.cells.is_empty():
		away = -DaiDaiRules.wrapped_delta(perch, snake.cells[0], cols, rows)
	if away.length_squared() < 0.01:
		away = Vector2(sin(node.rotation.y), cos(node.rotation.y)) * -1.0
	away = away.normalized()
	creature["from"] = node.position
	creature["to"] = Vector3(perch.x + away.x * 2.2, -0.9, perch.y + away.y * 2.2)
	node.rotation.y = atan2(away.x, away.y)
	_set_tongue(creature, 0.0)
	(creature["sac"] as Node3D).scale = Vector3.ONE * FROG_SAC_SIZE
	_set_frog_state(creature, "leave")


func _frog_tongue_length(creature: Dictionary, bean: Dictionary) -> float:
	var node := creature["node"] as Node3D
	var mouth := node.to_global(FROG_MOUTH)
	if _bean_alive(bean):
		creature["tongue_target"] = Vector3(float(bean["x"]), mouth.y, float(bean["y"]))
	var target := creature["tongue_target"] as Vector3
	if target == Vector3.ZERO:
		return FROG_REACH
	return Vector2(target.x - mouth.x, target.z - mouth.z).length()


func _frog_snatch(creature: Dictionary, bean: Dictionary) -> void:
	var cell := _bean_cell(bean)
	var index := _bean_index(bean)
	if index < 0:
		return
	var held := creature["held_bean"] as MeshInstance3D
	var color_index := int(bean["color"])
	held.mesh = bean_meshes[color_index]
	held.material_override = bean_materials[color_index]
	held.visible = true
	creature["held"] = true
	spawner.remove_at(index)
	if not bean.has("catfish_row"):
		spawner.spawn_bean()
	if effects != null:
		effects.spawn_ripple(Vector3(cell.x, 0.0, cell.y), 1.6, 0.6, 0.8)
	if audio != null:
		audio.play("grow")
	if hud != null:
		hud.show_effect(hud.translate("fx.frog"))
	frog_snatched_bean.emit(cell)


## Frog guard: the tongue slides off and the frog leaves empty-mouthed.
func _frog_slip(bean: Dictionary) -> void:
	var cell := _bean_cell(bean)
	if effects != null:
		effects.spawn_ripple(Vector3(cell.x, 0.0, cell.y), 1.2, 0.5, 0.6)
	if audio != null:
		audio.play("plop")
	if hud != null:
		hud.show_effect(hud.translate("fx.frogGuard"))


func _set_tongue(creature: Dictionary, length: float) -> void:
	var stick := creature["tongue"] as Node3D
	var tip := creature["tongue_tip"] as Node3D
	stick.visible = length > 0.05
	tip.visible = stick.visible
	stick.scale = Vector3(1.0, maxf(0.001, length), 1.0)
	stick.position = FROG_MOUTH + Vector3(0.0, 0.0, length / 2.0)
	tip.position = FROG_MOUTH + Vector3(0.0, 0.0, length)


func _pick_frog_perch(bean_cell: Vector2) -> Vector2:
	for _attempt in range(14):
		var angle := rng.randf_range(0.0, TAU)
		var spot := bean_cell + Vector2(cos(angle), sin(angle)) * rng.randf_range(2.4, 3.4)
		if spot.x < 1.0 or spot.y < 1.0 or spot.x > cols - 2.0 or spot.y > rows - 2.0:
			continue
		if _worm_distance(spot) < 3.0 or _turtle_near(spot, 2.2):
			continue
		return spot
	return Vector2.INF


# ── Turtle ───────────────────────────────────────────────────────────────────

func _update_turtle(creature: Dictionary, delta: float) -> bool:
	var t := float(creature["t"]) + delta
	creature["t"] = t
	var node := creature["node"] as Node3D
	var marker := creature["marker"] as Node3D
	var heading := creature["heading"] as Vector2
	var state := String(creature["state"])
	if state == "warning":
		_pulse_marker(creature, t, 1.0)
		if t >= TURTLE_WARNING_TIME:
			creature["state"] = "crawl"
			creature["t"] = 0.0
			node.visible = true
		_place_turtle(creature)
		return false

	var fade := clampf(1.0 - t / 1.5, 0.0, 1.0)
	marker.visible = fade > 0.0
	if marker.visible:
		_pulse_marker(creature, t, fade)
	var position := creature["pos"] as Vector2
	var step := heading * TURTLE_SPEED * delta
	var waiting := (
		_worm_distance(position + step) < TURTLE_WAIT_RADIUS
		or _in_head_path(position + step, TURTLE_HIT_RADIUS + 0.15)
	)
	creature["waiting"] = waiting
	if not waiting:
		position += step
		creature["pos"] = position
		creature["remaining"] = float(creature["remaining"]) - step.length()
		creature["stride"] = float(creature["stride"]) + delta
		_nudge_beans_ahead(position, heading)
	var retract := float(creature["retract"])
	retract = move_toward(retract, 1.0 if waiting else 0.0, delta * 4.0)
	creature["retract"] = retract
	_place_turtle(creature)
	return float(creature["remaining"]) <= 0.0


func _place_turtle(creature: Dictionary) -> void:
	var node := creature["node"] as Node3D
	var position := creature["pos"] as Vector2
	var heading := creature["heading"] as Vector2
	var stride := float(creature["stride"])
	var retract := float(creature["retract"])
	node.position = Vector3(position.x, absf(sin(stride * 4.0)) * 0.04, position.y)
	node.rotation.y = atan2(heading.x, heading.y)
	node.rotation.z = sin(stride * 4.0) * 0.04
	var head := creature["head"] as Node3D
	head.position = Vector3(0.0, 0.28, lerpf(0.98, 0.62, retract))
	head.scale = Vector3.ONE * lerpf(1.0, 0.7, retract)
	var flippers := creature["flippers"] as Array
	for i in range(flippers.size()):
		var flipper := flippers[i] as Node3D
		var swing := sin(stride * 4.0 + (PI if i % 3 == 0 else 0.0)) * 0.45
		flipper.rotation.y = swing * (1.0 - retract)
		flipper.scale = Vector3.ONE * lerpf(1.0, 0.55, retract)


func _pulse_marker(creature: Dictionary, t: float, strength: float) -> void:
	var ring_material := creature["ring_material"] as StandardMaterial3D
	ring_material.albedo_color.a = (0.45 + sin(t * 9.0) * 0.35) * strength
	var ring := creature["ring"] as Node3D
	ring.scale = Vector3.ONE * (1.0 + sin(t * 9.0) * 0.08)
	var chevrons := creature["chevron_materials"] as Array
	for i in range(chevrons.size()):
		var material := chevrons[i] as StandardMaterial3D
		var wave := fposmod(t * 1.6 - i * 0.25, 1.0)
		material.albedo_color.a = (1.0 - wave) * 0.8 * strength


func _nudge_beans_ahead(position: Vector2, heading: Vector2) -> void:
	if spawner == null:
		return
	var side := Vector2(-heading.y, heading.x)
	for bean in spawner.beans:
		if not _is_landed(bean) or _is_sliding(bean):
			continue
		var relative := _bean_cell(bean) - position
		if relative.length() > 1.25 or relative.dot(heading) < -0.2:
			continue
		var direction := side if relative.dot(side) >= 0.0 else -side
		if not _push_bean(bean, direction, 1.7):
			_push_bean(bean, -direction, 1.7)


func _pick_turtle_lane(lane_span: int, horizontal: bool) -> float:
	var head_lane := -1.0
	if snake != null and not snake.cells.is_empty():
		head_lane = snake.cells[0].y if horizontal else snake.cells[0].x
	var best := rng.randf_range(1.5, lane_span - 2.5)
	var best_gap := -1.0
	for _attempt in range(10):
		var lane := rng.randf_range(1.5, maxf(1.5, lane_span - 2.5))
		if head_lane < 0.0:
			return lane
		var gap := absf(fposmod(lane - head_lane + lane_span / 2.0, lane_span) - lane_span / 2.0)
		if gap >= 5.0:
			return lane
		if gap > best_gap:
			best_gap = gap
			best = lane
	return best


# ── Bean helpers ─────────────────────────────────────────────────────────────

func _push_bean(bean: Dictionary, direction: Vector2, distance: float) -> bool:
	var from := _bean_cell(bean)
	var direction_n := direction.normalized()
	var side := Vector2(-direction_n.y, direction_n.x)
	for attempt in range(4):
		var to := from + direction_n * distance * (1.0 - attempt * 0.2)
		to += side * rng.randf_range(-0.6, 0.6)
		to = Vector2(clampf(to.x, 0.0, cols - 1.0), clampf(to.y, 0.0, rows - 1.0))
		if to.distance_to(from) < 0.9:
			continue
		if is_blocked.is_valid() and bool(is_blocked.call(to)):
			continue
		if _turtle_near(to, TURTLE_WAIT_RADIUS + 0.3):
			continue
		slides.append({"bean": bean, "from": from, "to": to, "t": 0.0})
		if effects != null:
			effects.spawn_ripple(Vector3(from.x, 0.0, from.y), 1.4, 0.55, 0.7)
		return true
	return false


## True when a bean is sliding toward cell, so nothing else may claim it until the slide ends.
func reserves_cell(cell: Vector2) -> bool:
	for slide in slides:
		if not _bean_alive(slide["bean"] as Dictionary):
			continue
		var to := slide["to"] as Vector2
		if DaiDaiRules.movement_hits(cell, cell, to, DaiDaiRules.PICKUP_RADIUS, cols, rows):
			return true
	return false


func _update_slides(delta: float) -> void:
	for i in range(slides.size() - 1, -1, -1):
		var slide := slides[i]
		var bean := slide["bean"] as Dictionary
		if not _bean_alive(bean):
			slides.remove_at(i)
			continue
		slide["t"] = float(slide["t"]) + delta
		var progress := clampf(float(slide["t"]) / BEAN_SLIDE_TIME, 0.0, 1.0)
		var eased := 1.0 - pow(1.0 - progress, 3.0)
		var at := (slide["from"] as Vector2).lerp(slide["to"] as Vector2, eased)
		bean["x"] = at.x
		bean["y"] = at.y
		if progress >= 1.0:
			slides.remove_at(i)


func _pick_bean(min_worm_distance: float, avoid_reserved: bool) -> Dictionary:
	if spawner == null:
		return {}
	var candidates: Array[Dictionary] = []
	for bean in spawner.beans:
		if not _is_landed(bean) or _is_sliding(bean):
			continue
		if avoid_reserved and _is_reserved(bean):
			continue
		if _worm_distance(_bean_cell(bean)) < min_worm_distance:
			continue
		candidates.append(bean)
	if candidates.is_empty():
		return {}
	return candidates[rng.randi_range(0, candidates.size() - 1)]


func _is_reserved(bean: Dictionary) -> bool:
	for creature in creatures:
		if creature.has("bean") and is_same(creature["bean"], bean):
			return true
	return false


func _is_sliding(bean: Dictionary) -> bool:
	for slide in slides:
		if is_same(slide["bean"], bean):
			return true
	return false


func _is_landed(bean: Dictionary) -> bool:
	return float(bean.get("drop_phase", 0.0)) <= 0.0


func _bean_alive(bean: Dictionary) -> bool:
	return _bean_index(bean) >= 0


func _bean_index(bean: Dictionary) -> int:
	if spawner == null or bean.is_empty():
		return -1
	for i in range(spawner.beans.size()):
		if is_same(spawner.beans[i], bean):
			return i
	return -1


func _bean_cell(bean: Dictionary) -> Vector2:
	return Vector2(float(bean["x"]), float(bean["y"]))


# ── Geometry helpers ─────────────────────────────────────────────────────────

func _worm_distance(cell: Vector2) -> float:
	if snake == null:
		return INF
	var best := INF
	for segment in snake.cells:
		best = minf(best, DaiDaiRules.wrapped_delta(cell, segment, cols, rows).length())
	return best


## True when cell lies on the step the worm head has already committed to next tick.
func _in_head_path(cell: Vector2, radius: float) -> bool:
	if snake == null or snake.cells.is_empty():
		return false
	var head := snake.cells[0]
	var next := DaiDaiRules.wrap_position(head + snake.next_direction.normalized(), cols, rows)
	return DaiDaiRules.movement_hits(head, next, cell, radius, cols, rows)


func _turtle_near(cell: Vector2, radius: float) -> bool:
	for creature in creatures:
		if int(creature["kind"]) == Kind.TURTLE and creature["state"] == "crawl":
			var offset := DaiDaiRules.wrapped_delta(cell, creature["pos"] as Vector2, cols, rows)
			if offset.length() < radius:
				return true
	return false


func _inside_field(cell: Vector2) -> bool:
	return cell.x >= -0.5 and cell.y >= -0.5 and cell.x <= cols - 0.5 and cell.y <= rows - 0.5


## Distance along heading until start leaves the pond plus the off-screen margin.
func _offscreen_exit_distance(start: Vector2, heading: Vector2) -> float:
	var low := -OFFSCREEN_MARGIN
	var high := Vector2(cols, rows) - Vector2.ONE + Vector2.ONE * OFFSCREEN_MARGIN
	var distance := INF
	for axis in [0, 1]:
		var speed := heading[axis]
		if absf(speed) < 1.0e-4:
			continue
		var bound := high[axis] if speed > 0.0 else low
		distance = minf(distance, (bound - start[axis]) / speed)
	return maxf(0.0, distance) if distance != INF else 0.0


func _offscreen_air_point() -> Vector3:
	var angle := rng.randf_range(0.0, TAU)
	var center := Vector2((cols - 1) / 2.0, (rows - 1) / 2.0)
	var radius := Vector2(cols, rows).length() / 2.0 + OFFSCREEN_MARGIN
	var point := center + Vector2(cos(angle), sin(angle)) * radius
	return Vector3(point.x, 5.5, point.y)


func _bezier(a: Vector3, b: Vector3, c: Vector3, t: float) -> Vector3:
	return a.lerp(b, t).lerp(b.lerp(c, t), t)


func _face_motion(node: Node3D, motion: Vector3, delta: float) -> void:
	if Vector2(motion.x, motion.z).length_squared() < 1.0e-6:
		return
	var target := atan2(motion.x, motion.z)
	node.rotation.y = lerp_angle(node.rotation.y, target, 1.0 - exp(-12.0 * maxf(delta, 0.016)))


func _free_creature(creature: Dictionary) -> void:
	for key in ["node", "marker"]:
		var node = creature.get(key)
		if is_instance_valid(node):
			(node as Node).free()


# ── Visuals ──────────────────────────────────────────────────────────────────

func _material(color: Color, roughness: float = 0.5, emission: float = 0.0) -> StandardMaterial3D:
	var key := "%s|%.2f|%.2f" % [color.to_html(), roughness, emission]
	if materials.has(key):
		return materials[key]
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = roughness
	material.metallic = 0.05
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
	var key := "q" if reduced_quality else "h"
	if not sphere_meshes.has(key):
		var sphere := SphereMesh.new()
		sphere.radius = 0.5
		sphere.height = 1.0
		sphere.radial_segments = 10 if reduced_quality else 18
		sphere.rings = 6 if reduced_quality else 12
		sphere_meshes[key] = sphere
	var instance := MeshInstance3D.new()
	instance.mesh = sphere_meshes[key]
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


func _add_eyes(
	parent: Node3D, spread: float, position: Vector3, size: float, ring: Color,
) -> void:
	var white := _material(Color(0.98, 0.98, 0.95), 0.25)
	var pupil := _material(Color(0.067, 0.067, 0.067), 0.4)
	for side in [-1.0, 1.0]:
		var base := Vector3(position.x + side * spread, position.y, position.z)
		_part(parent, _material(ring, 0.4), Vector3.ONE * size * 1.25, base)
		_part(parent, white, Vector3.ONE * size, base + Vector3(0.0, size * 0.18, size * 0.22))
		_part(
			parent, pupil, Vector3.ONE * size * 0.5,
			base + Vector3(0.0, size * 0.25, size * 0.52),
		)


func _build_fish(color: Color) -> Dictionary:
	var root := Node3D.new()
	root.name = "Fish"
	var body_material := _material(color, 0.32, 0.08)
	var white := _material(Color(0.98, 0.96, 0.9), 0.35)
	_part(root, body_material, Vector3(0.55, 0.5, 1.05), Vector3.ZERO, true)
	_part(root, white, Vector3(0.42, 0.32, 0.75), Vector3(0.0, -0.1, 0.06))
	_part(root, white, Vector3(0.3, 0.16, 0.34), Vector3(0.06, 0.2, 0.12))
	_part(root, body_material, Vector3(0.06, 0.26, 0.4), Vector3(0.0, 0.25, -0.05))
	_add_eyes(root, 0.19, Vector3(0.0, 0.07, 0.33), 0.11, color.darkened(0.2))
	var tail := Node3D.new()
	tail.position = Vector3(0.0, 0.0, -0.45)
	root.add_child(tail)
	var fin_material := _material(Color(color.r, color.g, color.b, 0.78), 0.3, 0.12)
	_part(tail, fin_material, Vector3(0.06, 0.55, 0.42), Vector3(0.0, 0.0, -0.18))
	var fins: Array[Node3D] = []
	for side in [-1.0, 1.0]:
		var fin := Node3D.new()
		fin.position = Vector3(side * 0.24, -0.08, 0.12)
		root.add_child(fin)
		_part(fin, fin_material, Vector3(0.32, 0.04, 0.2), Vector3(side * 0.14, 0.0, -0.04))
		fins.append(fin)
	return {"node": root, "tail": tail, "fins": fins}


func _build_dragonfly() -> Dictionary:
	var root := Node3D.new()
	root.name = "Dragonfly"
	root.scale = Vector3.ONE * 1.5
	var thorax := _material(Color(0.1, 0.62, 0.58), 0.25, 0.1)
	var abdomen := _material(Color(0.16, 0.42, 0.98), 0.25, 0.15)
	_part(root, thorax, Vector3(0.22, 0.2, 0.26), Vector3.ZERO, true)
	_part(root, thorax, Vector3(0.18, 0.17, 0.17), Vector3(0.0, 0.01, 0.17))
	var eye := _material(Color(0.25, 0.9, 0.45), 0.15, 0.25)
	for side in [-1.0, 1.0]:
		_part(root, eye, Vector3.ONE * 0.14, Vector3(side * 0.075, 0.04, 0.22))
	for i in range(6):
		var radius := lerpf(0.11, 0.06, i / 5.0)
		_part(root, abdomen, Vector3(radius, radius, 0.16), Vector3(0.0, 0.0, -0.17 - i * 0.12), true)
	var wing_material := _material(Color(0.82, 0.95, 1.0, 0.42), 0.08, 0.3)
	var wings: Array[Node3D] = []
	for z in [0.05, -0.07]:
		for side in [1.0, -1.0]:
			var pivot := Node3D.new()
			pivot.position = Vector3(side * 0.06, 0.09, z)
			root.add_child(pivot)
			_part(pivot, wing_material, Vector3(0.62, 0.015, 0.13), Vector3(side * 0.32, 0.0, 0.0))
			wings.append(pivot)
	var result := {"node": root, "wings": wings}
	if halo_texture != null:
		var halo := Sprite3D.new()
		halo.texture = halo_texture
		halo.pixel_size = 0.025
		halo.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		halo.shaded = false
		halo.visible = false
		root.add_child(halo)
		result["halo"] = halo
	return result


func _build_frog() -> Dictionary:
	var root := Node3D.new()
	root.name = "Frog"
	var body := Node3D.new()
	root.add_child(body)
	var skin := _material(Color(0.36, 0.74, 0.26), 0.45, 0.05)
	var dark := _material(Color(0.2, 0.5, 0.18), 0.5)
	var belly := _material(Color(0.88, 0.94, 0.6), 0.5)
	_part(body, skin, Vector3(0.9, 0.58, 1.0), Vector3(0.0, 0.3, 0.0), true)
	_part(body, belly, Vector3(0.66, 0.4, 0.74), Vector3(0.0, 0.22, 0.12))
	_part(body, dark, Vector3(0.22, 0.08, 0.22), Vector3(0.16, 0.57, -0.12))
	_part(body, dark, Vector3(0.16, 0.07, 0.16), Vector3(-0.2, 0.55, 0.05))
	_add_eyes(body, 0.22, Vector3(0.0, 0.6, 0.24), 0.2, Color(0.36, 0.74, 0.26))
	var sac := _part(
		body, _material(Color(0.95, 0.92, 0.62), 0.4), Vector3.ONE * FROG_SAC_SIZE,
		Vector3(0.0, 0.18, 0.4),
	)
	var legs: Array[Node3D] = []
	for data in [
		[-0.3, 0.32, Vector3(0.2, 0.12, 0.26)],
		[0.3, 0.32, Vector3(0.2, 0.12, 0.26)],
		[-0.42, -0.22, Vector3(0.3, 0.2, 0.5)],
		[0.42, -0.22, Vector3(0.3, 0.2, 0.5)],
	]:
		var leg := Node3D.new()
		leg.position = Vector3(float(data[0]), 0.12, float(data[1]))
		body.add_child(leg)
		_part(leg, skin, data[2] as Vector3)
		legs.append(leg)
	var tongue_material := _material(Color(0.95, 0.42, 0.52), 0.35)
	var tongue := MeshInstance3D.new()
	var cylinder := CylinderMesh.new()
	cylinder.top_radius = 0.045
	cylinder.bottom_radius = 0.045
	cylinder.height = 1.0
	cylinder.radial_segments = 6 if reduced_quality else 10
	cylinder.rings = 1
	tongue.mesh = cylinder
	tongue.material_override = tongue_material
	tongue.rotation.x = PI / 2.0
	tongue.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	tongue.visible = false
	root.add_child(tongue)
	var tip := Node3D.new()
	tip.visible = false
	root.add_child(tip)
	_part(tip, tongue_material, Vector3.ONE * 0.16)
	var held := MeshInstance3D.new()
	held.scale = Vector3.ONE * DaiDaiBeanVisuals.VISUAL_SCALE * 0.75
	held.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	held.visible = false
	tip.add_child(held)
	return {
		"node": root,
		"body": body,
		"sac": sac,
		"legs": legs,
		"tongue": tongue,
		"tongue_tip": tip,
		"held_bean": held,
	}


func _build_turtle() -> Dictionary:
	var root := Node3D.new()
	root.name = "Turtle"
	var shell := _material(Color(0.34, 0.5, 0.22), 0.55, 0.04)
	var plate := _material(Color(0.52, 0.66, 0.3), 0.5, 0.04)
	var rim := _material(Color(0.25, 0.37, 0.16), 0.6)
	var skin := _material(Color(0.58, 0.76, 0.4), 0.45, 0.04)
	_part(root, rim, Vector3(1.55, 0.2, 1.8), Vector3(0.0, 0.16, 0.0), true)
	_part(root, shell, Vector3(1.4, 0.95, 1.65), Vector3(0.0, 0.2, 0.0), true)
	_part(root, plate, Vector3(0.5, 0.12, 0.55), Vector3(0.0, 0.66, 0.0))
	for offset in [Vector2(0.38, 0.38), Vector2(-0.38, 0.38), Vector2(0.38, -0.38), Vector2(-0.38, -0.38)]:
		_part(root, plate, Vector3(0.36, 0.1, 0.4), Vector3(offset.x, 0.53, offset.y))
	var head := Node3D.new()
	root.add_child(head)
	_part(head, skin, Vector3(0.48, 0.42, 0.52), Vector3.ZERO, true)
	_add_eyes(head, 0.12, Vector3(0.0, 0.09, 0.14), 0.13, Color(0.58, 0.76, 0.4))
	_part(head, _material(Color(0.25, 0.12, 0.08), 0.6), Vector3(0.18, 0.03, 0.05), Vector3(0.0, -0.06, 0.25))
	var flippers: Array[Node3D] = []
	for offset in [Vector2(0.7, 0.55), Vector2(-0.7, 0.55), Vector2(0.65, -0.55), Vector2(-0.65, -0.55)]:
		var flipper := Node3D.new()
		flipper.position = Vector3(offset.x, 0.12, offset.y)
		root.add_child(flipper)
		_part(flipper, skin, Vector3(0.44, 0.12, 0.26), Vector3(signf(offset.x) * 0.12, 0.0, 0.0))
		flippers.append(flipper)
	_part(root, skin, Vector3(0.16, 0.12, 0.26), Vector3(0.0, 0.14, -0.92))
	return {"node": root, "head": head, "flippers": flippers}


func _build_warning_marker() -> Dictionary:
	var root := Node3D.new()
	root.name = "TurtleWarning"
	var ring_material := _overlay_material(Color(1.0, 0.55, 0.15, 0.6))
	var ring := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 0.82
	torus.outer_radius = 1.02
	torus.rings = 12 if reduced_quality else 24
	torus.ring_segments = 4 if reduced_quality else 6
	ring.mesh = torus
	ring.material_override = ring_material
	ring.scale = Vector3(1.0, 0.15, 1.0)
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(ring)
	var chevron_materials: Array[StandardMaterial3D] = []
	var prism := PrismMesh.new()
	prism.size = Vector3(0.7, 0.45, 0.04)
	for i in range(3):
		var material := _overlay_material(Color(1.0, 0.7, 0.2, 0.0))
		var chevron := MeshInstance3D.new()
		chevron.mesh = prism
		chevron.material_override = material
		chevron.rotation.x = PI / 2.0
		chevron.position = Vector3(0.0, 0.02, 1.4 + i * 0.75)
		chevron.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(chevron)
		chevron_materials.append(material)
	return {
		"marker": root,
		"ring": ring,
		"ring_material": ring_material,
		"chevron_materials": chevron_materials,
	}
