extends Node3D
class_name DaiDaiHazards

## Hazard beans: rare, short-lived special beans that are never one of the five
## colors. They do not count as eaten beans, never feed same-color combos or
## mixed-color recipes, and pond creatures leave them alone (they only occupy
## their cell so fish never push beans onto them).
##   ⚫ Poison  — grow POISON_GROWTH segments at once and wipe all combo progress.
##   🧊 Ice     — slow down for ICE_MS; freezes (cancels) an active red speed-up.
##   💣 Bomb    — counts down BOMB_FUSE_MS then explodes, clearing shed skin in
##                BOMB_RADIUS; a worm head inside the blast takes a crash.
##                Eating it first defuses it for BOMB_DEFUSE_POINTS.
##   🔄 Reverse — inverts steering for REVERSE_MS.
## Everything runs on the game clock, so hazards freeze while paused. They get
## more frequent as the run's progress (score, or play time in the daily
## challenge) rises.

enum Kind { POISON, ICE, BOMB, REVERSE }

const ICONS: Array[String] = ["⚫", "🧊", "💣", "🔄"]
const LIFETIME_MS := 8000.0
const BLINK_MS := 2500.0
const POISON_GROWTH := 3
const ICE_MS := 5000.0
const ICE_SLOWDOWN := 1.6
const REVERSE_MS := 3000.0
const BOMB_FUSE_MS := 6000.0
const BOMB_COUNTDOWN_MS := 3000.0
const BOMB_RADIUS := 2.5
const BOMB_DEFUSE_POINTS := 10
const HEAD_CLEARANCE := 4.0
const BOMB_HEAD_CLEARANCE := 6.0
const CANDIDATE_CELLS := 12
const RETRY_MS := 2000.0
const TICK_EPSILON_MS := 0.001
## Daily runs ramp on play time instead of score so every player's hazard pace
## matches; this converts seconds into score-like progress.
const DAILY_PROGRESS_PER_SECOND := 2.5
## Roll weights per Kind.
const WEIGHTS: Array[float] = [3.0, 3.0, 2.0, 2.0]
## Progress beyond "start" at which each Kind joins the pool.
const UNLOCK: Array[float] = [0.0, 0.0, 60.0, 250.0]
## Per difficulty: hazards begin at "start" progress, the gap between spawns
## shrinks from interval[0] to interval[1] ms over "ramp" more progress, and at
## most "max" hazards share the pond.
const TUNING := {
	"daidai": {"start": 150.0, "ramp": 900.0, "interval": [28000.0, 16000.0], "max": 1},
	"normal": {"start": 100.0, "ramp": 700.0, "interval": [22000.0, 10000.0], "max": 2},
	"hard": {"start": 50.0, "ramp": 500.0, "interval": [16000.0, 7000.0], "max": 3},
}

var game: DaiDaiGame
var hazards: Array[Dictionary] = []
var rng := RandomNumberGenerator.new()
var next_spawn_ms := -1.0
## Per player index: game-clock deadlines of the ice slow-down and reversed controls.
var slow_until: Array[float] = [0.0, 0.0]
var reverse_until: Array[float] = [0.0, 0.0]
var status_rings: Array[Dictionary] = [{}, {}]
var reduced_quality := false
var materials := {}
var meshes := {}


func _ready() -> void:
	rng.randomize()
	reduced_quality = DaiDaiWebQuality.use_reduced_quality()
	_prepare_resources()


func setup(new_game: DaiDaiGame) -> void:
	game = new_game


## Clears the pond and reseeds: daily runs draw from the day's own stream so
## hazard rolls never consume the other seeded streams (beans and drops still
## route around hazards like any other occupant).
func reset() -> void:
	for hazard in hazards:
		_free_node(hazard)
	hazards.clear()
	next_spawn_ms = -1.0
	slow_until = [0.0, 0.0]
	reverse_until = [0.0, 0.0]
	for ring in status_rings:
		for node in ring.values():
			(node as Node3D).visible = false
	if game != null and game.daily != null:
		rng.seed = game.daily.seed_for("hazards")
		# Daily pace follows play time, so the first spawn is known up front.
		var tune := tuning()
		var start := float(tune["start"])
		next_spawn_ms = _first_spawn_ms(
			start / DAILY_PROGRESS_PER_SECOND * 1000.0, spawn_interval_ms(tune, start),
		)
	else:
		rng.randomize()


# ── Tuning ───────────────────────────────────────────────────────────────────

## Daily, Time Attack and versus use Normal tuning so scores stay comparable.
func tuning() -> Dictionary:
	if game.daily != null or game.versus or game.is_timed():
		return TUNING[DaiDaiGame.MODE_NORMAL]
	return TUNING.get(game.mode, TUNING[DaiDaiGame.MODE_NORMAL])


func progress(now: float) -> float:
	if game.daily != null:
		return now / 1000.0 * DAILY_PROGRESS_PER_SECOND
	var best := 0
	for player in game.players:
		best = maxi(best, player.score)
	return float(best)


## Milliseconds between spawns at `level` progress, or INF before hazards begin.
static func spawn_interval_ms(tune: Dictionary, level: float) -> float:
	var start := float(tune["start"])
	if level < start:
		return INF
	var interval: Array = tune["interval"]
	var t := clampf((level - start) / float(tune["ramp"]), 0.0, 1.0)
	return lerpf(float(interval[0]), float(interval[1]), t)


static func unlocked_kinds(tune: Dictionary, level: float) -> Array[int]:
	var kinds: Array[int] = []
	for kind in range(UNLOCK.size()):
		if level >= float(tune["start"]) + UNLOCK[kind]:
			kinds.append(kind)
	return kinds


# ── Simulation ───────────────────────────────────────────────────────────────

## Advances timers, explosions and spawning to the current game clock.
func advance() -> void:
	if game == null or game.game_over:
		return
	var now := game.game_clock_ms
	_update_player_effects(now)
	_update_hazards(now)
	if game.game_over or not game.hazards_enabled:
		return
	if next_spawn_ms < 0.0:
		_update_schedule(now)
	elif now >= next_spawn_ms:
		_update_schedule(next_spawn_ms)


## Resolves the earliest spawn, fuse, expiry or timer that runs out before the next
## event, with the game clock at that deadline, and returns whether there was
## one. The next event fell due `overshoot_ms` before `frame_end_ms`; when it is
## still ahead (negative), deadlines up to the end of the frame are due. A
## deadline that ties with an event waits, as if the frame ended right there.
func resolve_due(frame_end_ms: float, overshoot_ms: float) -> bool:
	if game == null or game.game_over:
		return false
	var limit := (
		frame_end_ms - overshoot_ms - TICK_EPSILON_MS
		if overshoot_ms > -TICK_EPSILON_MS
		else frame_end_ms + TICK_EPSILON_MS
	)
	var due := INF
	for hazard in hazards:
		due = minf(due, float(hazard["expires_ms"]))
	for player in game.players:
		if reverse_until[player.index] > 0.0:
			due = minf(due, reverse_until[player.index])
	if game.hazards_enabled and next_spawn_ms >= 0.0:
		due = minf(due, next_spawn_ms)
	if due >= limit:
		return false
	game.game_clock_ms = maxf(game.game_clock_ms, due)
	_update_player_effects(due)
	_update_hazards(due)
	if not game.game_over and game.hazards_enabled and next_spawn_ms >= 0.0 and due >= next_spawn_ms:
		_update_schedule(due)
	return true


func _first_spawn_ms(start_ms: float, interval: float) -> float:
	return start_ms + interval * rng.randf_range(0.3, 0.6)


## Starts the schedule, or handles the spawn due at `now`. Timed from that due
## moment rather than the frame that noticed it, so frame rates never shift it.
func _update_schedule(now: float) -> void:
	var tune := tuning()
	var level := progress(now)
	var interval := spawn_interval_ms(tune, level)
	if interval == INF:
		next_spawn_ms = -1.0
		return
	if next_spawn_ms < 0.0:
		next_spawn_ms = _first_spawn_ms(now, interval)
		return
	if hazards.size() >= int(tune["max"]):
		next_spawn_ms = now + RETRY_MS
		return
	next_spawn_ms = now + interval * rng.randf_range(0.75, 1.25)
	# Draw the kind and every candidate cell up front so occupancy never shifts the stream.
	var kind := _roll_kind(unlocked_kinds(tune, level))
	var candidates: Array[Vector2] = []
	for _i in range(CANDIDATE_CELLS):
		candidates.append(
			Vector2(rng.randi_range(0, game.cols - 1), rng.randi_range(0, game.rows - 1)),
		)
	for cell in candidates:
		if can_place(kind, cell):
			spawn(kind, cell)
			return


func _roll_kind(kinds: Array[int]) -> int:
	var total := 0.0
	for kind in kinds:
		total += WEIGHTS[kind]
	var roll := rng.randf() * total
	for kind in kinds:
		roll -= WEIGHTS[kind]
		if roll < 0.0:
			return kind
	return kinds.back()


## Free cells away from every worm head; bombs keep a wider berth.
func can_place(kind: int, cell: Vector2) -> bool:
	if game._is_occupied(cell):
		return false
	var clearance := BOMB_HEAD_CLEARANCE if kind == Kind.BOMB else HEAD_CLEARANCE
	for player in game.players:
		if not player.alive or player.snake.cells.is_empty():
			continue
		if _distance(cell, player.snake.cells[0]) < clearance:
			return false
	return true


func spawn(kind: int, cell: Vector2) -> Dictionary:
	var now := game.game_clock_ms
	var hazard := {
		"kind": kind,
		"x": cell.x,
		"y": cell.y,
		"born_ms": now,
		"expires_ms": now + (BOMB_FUSE_MS if kind == Kind.BOMB else LIFETIME_MS),
		"node": _build_node(kind),
	}
	(hazard["node"] as Node3D).position = Vector3(cell.x, 0.4, cell.y)
	if kind == Kind.BOMB:
		_mirror_blast_ring(hazard["node"], cell)
	hazards.append(hazard)
	game._play_audio("plop")
	game.effects.spawn_ripple(Vector3(cell.x, 0.0, cell.y), 1.6, 0.6, 0.8)
	if kind == Kind.BOMB:
		game._show_effect(game._t("fx.bomb"))
	return hazard


## Debug helper: drops `kind` on the first fair cell this stream finds.
func spawn_anywhere(kind: int) -> bool:
	for _i in range(60):
		var cell := Vector2(rng.randi_range(0, game.cols - 1), rng.randi_range(0, game.rows - 1))
		if can_place(kind, cell):
			spawn(kind, cell)
			return true
	return false


func has_cell(cell: Vector2) -> bool:
	for hazard in hazards:
		if DaiDaiRules.movement_hits(
			cell, cell, _cell(hazard), DaiDaiRules.PICKUP_RADIUS, game.cols, game.rows,
		):
			return true
	return false


## Whether a head moving from `from` to `to` would eat a hazard that grows the worm.
func grows_along(from: Vector2, to: Vector2) -> bool:
	for hazard in hazards:
		if int(hazard["kind"]) == Kind.POISON and DaiDaiRules.movement_hits(
			from, to, _cell(hazard), DaiDaiRules.PICKUP_RADIUS, game.cols, game.rows,
		):
			return true
	return false


func count(kind: int) -> int:
	var total := 0
	for hazard in hazards:
		if int(hazard["kind"]) == kind:
			total += 1
	return total


func _update_hazards(now: float) -> void:
	for i in range(hazards.size() - 1, -1, -1):
		if i >= hazards.size():
			continue
		var hazard := hazards[i]
		if now < float(hazard["expires_ms"]):
			continue
		hazards.remove_at(i)
		_free_node(hazard)
		if int(hazard["kind"]) == Kind.BOMB:
			_explode(hazard)
			if game.game_over:
				return
		else:
			game.effects.spawn_ripple(Vector3(hazard["x"], 0.0, hazard["y"]), 1.0, 0.5, 0.5)


func _explode(hazard: Dictionary) -> void:
	var center := _cell(hazard)
	var cleared := 0
	for i in range(game.shed_skin.size() - 1, -1, -1):
		var skin := game.shed_skin[i]
		if _distance(center, Vector2(skin["x"], skin["y"])) <= BOMB_RADIUS:
			game.shed_skin.remove_at(i)
			game._spawn_particles(Vector2(skin["x"], skin["y"]), Color(0.75, 0.75, 0.7), 3)
			cleared += 1
	game._sync_effect_entities()
	game._play_audio("boom")
	game._spawn_particles(center, Color(1.0, 0.55, 0.1), 18 if not reduced_quality else 8)
	game.effects.spawn_ripple(Vector3(center.x, 0.0, center.y), BOMB_RADIUS * 1.6, 0.9, 1.0)
	game._show_effect(
		game._t("fx.boom", {"count": cleared}) if cleared > 0 else game._t("fx.boomEmpty"),
	)
	var victims: Array[DaiDaiPlayer] = []
	for player in game.players:
		if not player.alive or player.snake.cells.is_empty():
			continue
		if _distance(center, player.snake.cells[0]) <= BOMB_RADIUS:
			victims.append(player)
	game.hit_by_hazard(victims, center)


## Eats every hazard the head sweeps over on its way from `from` to `to`.
func collect_along(player: DaiDaiPlayer, from: Vector2, to: Vector2) -> void:
	eat_reached(take_along(from, to), player)


## Lifts every hazard the head sweeps over from `from` to `to` off the board,
## in the order the head reaches them, tagged with that path-contact distance.
func take_along(from: Vector2, to: Vector2) -> Array[Dictionary]:
	var taken: Array[Dictionary] = []
	for i in range(hazards.size() - 1, -1, -1):
		var hazard := hazards[i]
		if not DaiDaiRules.movement_hits(
			from, to, _cell(hazard), DaiDaiRules.PICKUP_RADIUS, game.cols, game.rows,
		):
			continue
		hazards.remove_at(i)
		_free_node(hazard)
		hazard["hit"] = DaiDaiRules.contact_distance(
			from, to, _cell(hazard), DaiDaiRules.PICKUP_RADIUS, game.cols, game.rows,
		)
		hazard["order"] = i
		taken.append(hazard)
	taken.sort_custom(
		func(a: Dictionary, b: Dictionary) -> bool:
			if a["hit"] != b["hit"]:
				return a["hit"] < b["hit"]
			return a["order"] < b["order"]
	)
	return taken


## Applies the taken hazards the head reaches before path distance `before`;
## beans reached at the same distance go first.
func eat_reached(taken: Array[Dictionary], player: DaiDaiPlayer, before: float = INF) -> void:
	while not taken.is_empty() and float(taken[0]["hit"]) < before:
		var hazard: Dictionary = taken.pop_front()
		_apply(int(hazard["kind"]), player, _cell(hazard))


func _apply(kind: int, player: DaiDaiPlayer, at: Vector2) -> void:
	var now := game.game_clock_ms
	match kind:
		Kind.POISON:
			player.growth_pending += POISON_GROWTH
			game._check_shed(player)
			game._clear_combo_progress(player)
			game._play_audio("poison")
			game._spawn_particles(at, Color(0.45, 0.1, 0.55), 12)
			game._show_player_effect(player, game._t("fx.poison", {"grow": POISON_GROWTH}))
		Kind.ICE:
			var froze_boost := player.boost_active
			if froze_boost:
				player.boost_active = false
				player.boost_multiplier = 1
				player.boost_deadline_ms = 0.0
			slow_until[player.index] = now + ICE_MS
			player.speed_ms = player.base_speed_ms * ICE_SLOWDOWN
			game._play_audio("ice")
			game._spawn_particles(at, Color(0.6, 0.9, 1.0), 12)
			game._show_player_effect(
				player,
				game._t("fx.iceBoost" if froze_boost else "fx.ice", {"seconds": int(ICE_MS / 1000.0)}),
			)
		Kind.REVERSE:
			reverse_until[player.index] = now + REVERSE_MS
			game._play_audio("reverse")
			game._spawn_particles(at, Color(1.0, 0.3, 0.85), 12)
			game._show_player_effect(
				player, game._t("fx.reverse", {"seconds": int(REVERSE_MS / 1000.0)}),
			)
		Kind.BOMB:
			player.score += BOMB_DEFUSE_POINTS
			game._play_audio("gold")
			game._spawn_particles(at, Color(1.0, 0.8, 0.3), 10)
			game._show_player_effect(player, game._t("fx.defuse", {"bonus": BOMB_DEFUSE_POINTS}))


func is_slowed(player: DaiDaiPlayer) -> bool:
	return game.game_clock_ms < slow_until[player.index]


func is_reversed(player: DaiDaiPlayer) -> bool:
	return game.game_clock_ms < reverse_until[player.index]


## Steering input after the reverse bean: every device (keys, stick, swipe and
## mouse) is mirrored through the worm, so "toward" becomes "away from".
func steer(player: DaiDaiPlayer, next: Vector2) -> Vector2:
	return -next if is_reversed(player) else next


func _is_iced(player: DaiDaiPlayer) -> bool:
	return is_equal_approx(player.speed_ms, player.base_speed_ms * ICE_SLOWDOWN)


## Ends an expired slow-down as `player` ticks. Like the red speed-up, ice only
## changes the speed on a tick, so the glide under way (and its recording in the
## daily ghost) keeps one speed throughout.
func melt_ice(player: DaiDaiPlayer, now: float) -> void:
	var index := player.index
	if slow_until[index] <= 0.0 or now < slow_until[index]:
		return
	slow_until[index] = 0.0
	if _is_iced(player):
		player.speed_ms = player.base_speed_ms


func _update_player_effects(now: float) -> void:
	for player in game.players:
		var index := player.index
		# Anything else that resets the speed (a red speed-up, shedding) thaws the ice early.
		if slow_until[index] > 0.0 and not _is_iced(player):
			slow_until[index] = 0.0
		if reverse_until[index] > 0.0 and now >= reverse_until[index]:
			reverse_until[index] = 0.0
			game._show_player_effect(player, game._t("fx.reverseEnd"))


# ── Visuals ──────────────────────────────────────────────────────────────────

func _process(_delta: float) -> void:
	if game == null:
		return
	var now := game.game_clock_ms
	var wall := Time.get_ticks_msec() * 0.001
	for hazard in hazards:
		_animate(hazard, now, wall)
	for player in game.players:
		_animate_status(player, wall)


func _animate(hazard: Dictionary, now: float, wall: float) -> void:
	var node := hazard["node"] as Node3D
	if node == null:
		return
	var kind := int(hazard["kind"])
	var age := now - float(hazard["born_ms"])
	var remaining := float(hazard["expires_ms"]) - now
	var pop := clampf(age / 250.0, 0.0, 1.0)
	var body := node.get_node("Body") as Node3D
	body.scale = Vector3.ONE * (1.0 - pow(1.0 - pop, 3.0))
	body.position.y = sin(wall * 2.4 + float(hazard["x"])) * 0.08
	match kind:
		Kind.ICE:
			body.rotation.y = wall * 0.8
		Kind.REVERSE:
			body.rotation.y = -wall * 3.0
		Kind.POISON:
			body.rotation.y = wall * 0.5
	if kind == Kind.BOMB:
		_animate_bomb(node, remaining, wall)
		return
	# The last BLINK_MS blinks faster and faster before the hazard fades away.
	if remaining < BLINK_MS:
		var period := lerpf(90.0, 260.0, remaining / BLINK_MS)
		body.visible = int(remaining / period) % 2 == 0
	else:
		body.visible = true


func _animate_bomb(node: Node3D, remaining: float, wall: float) -> void:
	var fuse := clampf(1.0 - remaining / BOMB_FUSE_MS, 0.0, 1.0)
	# The blast ring shows the danger zone from the start and pulses faster as the fuse burns.
	var ring := node.get_node("Ring") as MeshInstance3D
	var pulse := 0.5 + 0.5 * sin(wall * lerpf(4.0, 22.0, fuse))
	var ring_material := ring.material_override as StandardMaterial3D
	ring_material.albedo_color.a = lerpf(0.25, 0.75, fuse) * (0.6 + 0.4 * pulse)
	var spark := node.get_node("Body/Spark") as MeshInstance3D
	spark.visible = pulse > 0.35
	var label := node.get_node("Countdown") as Label3D
	label.visible = remaining <= BOMB_COUNTDOWN_MS
	label.text = str(maxi(1, ceili(remaining / 1000.0)))
	var body := node.get_node("Body") as Node3D
	if remaining < 1500.0:
		body.scale *= 1.0 + 0.12 * pulse


func _animate_status(player: DaiDaiPlayer, wall: float) -> void:
	var slowed := is_slowed(player)
	var reversed := is_reversed(player)
	if not slowed and not reversed and status_rings[player.index].is_empty():
		return
	var rings := _status_rings_for(player.index)
	var head := player.snake.head_node
	var at := head.global_position if head != null else Vector3.ZERO
	var ice := rings["ice"] as MeshInstance3D
	ice.visible = slowed and player.snake.visible
	ice.position = at + Vector3(0.0, -0.25, 0.0)
	ice.rotation.y = wall * 0.6
	var spin := rings["reverse"] as MeshInstance3D
	spin.visible = reversed and player.snake.visible
	spin.position = at + Vector3(0.0, 0.75, 0.0)
	spin.rotation = Vector3(0.0, -wall * 5.0, 0.0)


func _status_rings_for(index: int) -> Dictionary:
	if not status_rings[index].is_empty():
		return status_rings[index]
	var ice := _mesh_node(meshes["status_ice"], materials["status_ice"])
	var spin := _mesh_node(meshes["status_reverse"], materials["reverse"])
	for node in [ice, spin]:
		node.visible = false
		add_child(node)
	status_rings[index] = {"ice": ice, "reverse": spin}
	return status_rings[index]


func _prepare_resources() -> void:
	var segments := 10 if reduced_quality else 20
	var rings := 5 if reduced_quality else 10
	materials["poison"] = _material(Color(0.12, 0.05, 0.16), Color(0.35, 0.05, 0.45), 0.9, 0.35)
	materials["poison_aura"] = _material(Color(0.55, 1.0, 0.3, 0.75), Color(0.45, 1.0, 0.2), 1.4, 0.5, true)
	materials["ice"] = _material(Color(0.55, 0.9, 1.0, 0.9), Color(0.35, 0.8, 1.0), 1.1, 0.05, true)
	materials["status_ice"] = _material(Color(0.6, 0.9, 1.0, 0.55), Color(0.5, 0.85, 1.0), 1.0, 0.1, true)
	materials["bomb"] = _material(Color(0.07, 0.07, 0.09), Color(0.0, 0.0, 0.0), 0.0, 0.25)
	materials["fuse"] = _material(Color(0.75, 0.6, 0.4), Color(0.0, 0.0, 0.0), 0.0, 0.8)
	materials["spark"] = _material(Color(1.0, 0.75, 0.2), Color(1.0, 0.55, 0.1), 3.0, 0.5)
	materials["reverse"] = _material(Color(1.0, 0.35, 0.85), Color(1.0, 0.25, 0.8), 1.2, 0.3)
	materials["reverse_tip"] = _material(Color(1.0, 1.0, 1.0), Color(1.0, 0.8, 1.0), 1.0, 0.3)
	materials["shadow"] = _material(Color(0.05, 0.0, 0.08, 0.45), Color(0.0, 0.0, 0.0), 0.0, 1.0, true)

	var sphere := SphereMesh.new()
	sphere.radius = 0.42
	sphere.height = 0.84
	sphere.radial_segments = segments
	sphere.rings = rings
	meshes["sphere"] = sphere
	var aura := TorusMesh.new()
	aura.inner_radius = 0.5
	aura.outer_radius = 0.6
	aura.rings = segments
	aura.ring_segments = 6
	meshes["aura"] = aura
	var cube := BoxMesh.new()
	cube.size = Vector3(0.7, 0.7, 0.7)
	meshes["cube"] = cube
	var fuse := CylinderMesh.new()
	fuse.top_radius = 0.04
	fuse.bottom_radius = 0.06
	fuse.height = 0.28
	fuse.radial_segments = 6
	meshes["fuse"] = fuse
	var spark := SphereMesh.new()
	spark.radius = 0.1
	spark.height = 0.2
	spark.radial_segments = 6
	spark.rings = 3
	meshes["spark"] = spark
	var blast := TorusMesh.new()
	blast.inner_radius = BOMB_RADIUS - 0.12
	blast.outer_radius = BOMB_RADIUS
	blast.rings = 24 if reduced_quality else 48
	blast.ring_segments = 4
	meshes["blast"] = blast
	var loop := TorusMesh.new()
	loop.inner_radius = 0.3
	loop.outer_radius = 0.48
	loop.rings = segments
	loop.ring_segments = 8 if reduced_quality else 12
	meshes["loop"] = loop
	var tip := CylinderMesh.new()
	tip.top_radius = 0.0
	tip.bottom_radius = 0.17
	tip.height = 0.28
	tip.radial_segments = 6
	meshes["tip"] = tip
	var shadow := CylinderMesh.new()
	shadow.top_radius = 0.62
	shadow.bottom_radius = 0.62
	shadow.height = 0.02
	shadow.radial_segments = segments
	shadow.rings = 1
	meshes["shadow"] = shadow
	var status_ice := TorusMesh.new()
	status_ice.inner_radius = 0.62
	status_ice.outer_radius = 0.72
	status_ice.rings = segments
	status_ice.ring_segments = 4
	meshes["status_ice"] = status_ice
	var status_reverse := TorusMesh.new()
	status_reverse.inner_radius = 0.24
	status_reverse.outer_radius = 0.34
	status_reverse.rings = segments
	status_reverse.ring_segments = 6
	meshes["status_reverse"] = status_reverse


func _build_node(kind: int, attach: bool = true) -> Node3D:
	var root := Node3D.new()
	root.name = "Hazard"
	var body := Node3D.new()
	body.name = "Body"
	root.add_child(body)
	# A dark disc under every hazard sets it apart from the five colored beans.
	var shadow := _mesh_node(meshes["shadow"], materials["shadow"])
	shadow.position.y = -0.36
	root.add_child(shadow)
	match kind:
		Kind.POISON:
			body.add_child(_mesh_node(meshes["sphere"], materials["poison"]))
			var aura := _mesh_node(meshes["aura"], materials["poison_aura"])
			aura.rotation.x = 0.35
			body.add_child(aura)
		Kind.ICE:
			var cube := _mesh_node(meshes["cube"], materials["ice"])
			cube.rotation = Vector3(0.6, 0.0, 0.6)
			body.add_child(cube)
		Kind.BOMB:
			body.add_child(_mesh_node(meshes["sphere"], materials["bomb"]))
			var fuse := _mesh_node(meshes["fuse"], materials["fuse"])
			fuse.position = Vector3(0.1, 0.48, 0.0)
			fuse.rotation.z = -0.35
			body.add_child(fuse)
			var spark := _mesh_node(meshes["spark"], materials["spark"])
			spark.name = "Spark"
			spark.position = Vector3(0.18, 0.65, 0.0)
			body.add_child(spark)
			# Each bomb owns its ring material so blasts pulse independently.
			var ring := _mesh_node(meshes["blast"], _material(
				Color(1.0, 0.2, 0.1, 0.3), Color(1.0, 0.15, 0.05), 0.8, 0.5, true,
			))
			ring.name = "Ring"
			ring.position.y = -0.33
			root.add_child(ring)
			var label := Label3D.new()
			label.name = "Countdown"
			label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
			label.no_depth_test = true
			label.font_size = 72
			label.outline_size = 14
			label.pixel_size = 0.012
			label.modulate = Color(1.0, 0.85, 0.3)
			label.outline_modulate = Color(0.45, 0.05, 0.0)
			label.position.y = 1.2
			label.visible = false
			root.add_child(label)
		Kind.REVERSE:
			var loop := _mesh_node(meshes["loop"], materials["reverse"])
			loop.rotation.x = PI / 2.0
			body.add_child(loop)
			var tip := _mesh_node(meshes["tip"], materials["reverse_tip"])
			tip.position = Vector3(0.39, 0.0, 0.0)
			tip.rotation.x = PI / 2.0
			body.add_child(tip)
	if attach:
		add_child(root)
	return root


## The blast uses wrapped distance, so a bomb near an edge also hits across it.
## Copies of the ring on the far side(s) of the pond, sharing its material,
## make the telegraph cover the whole blast area.
func _mirror_blast_ring(node: Node3D, cell: Vector2) -> void:
	var ring := node.get_node("Ring") as MeshInstance3D
	var x_offset := 0.0
	var z_offset := 0.0
	if cell.x < BOMB_RADIUS:
		x_offset = game.cols
	elif cell.x > game.cols - 1.0 - BOMB_RADIUS:
		x_offset = -game.cols
	if cell.y < BOMB_RADIUS:
		z_offset = game.rows
	elif cell.y > game.rows - 1.0 - BOMB_RADIUS:
		z_offset = -game.rows
	var offsets: Array[Vector3] = []
	if x_offset != 0.0:
		offsets.append(Vector3(x_offset, 0.0, 0.0))
	if z_offset != 0.0:
		offsets.append(Vector3(0.0, 0.0, z_offset))
	if x_offset != 0.0 and z_offset != 0.0:
		offsets.append(Vector3(x_offset, 0.0, z_offset))
	for offset in offsets:
		var mirror := _mesh_node(ring.mesh, ring.material_override)
		mirror.name = "RingMirror"
		mirror.position = ring.position + offset
		node.add_child(mirror, true)


## One unparented node per hazard kind plus the status rings, with every part
## visible, for DaiDaiGame's startup shader warmup.
func warmup_nodes() -> Array[Node3D]:
	var nodes: Array[Node3D] = []
	for kind in range(ICONS.size()):
		var node := _build_node(kind, false)
		var label := node.get_node_or_null("Countdown") as Label3D
		if label != null:
			label.text = "3"
			label.visible = true
		nodes.append(node)
	nodes.append(_mesh_node(meshes["status_ice"], materials["status_ice"]))
	nodes.append(_mesh_node(meshes["status_reverse"], materials["reverse"]))
	return nodes


func _mesh_node(mesh: Mesh, material: Material) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.material_override = material
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return node


func _material(
	color: Color, glow: Color, energy: float, roughness: float, transparent: bool = false,
) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = roughness
	if energy > 0.0:
		material.emission_enabled = true
		material.emission = glow
		material.emission_energy_multiplier = energy
	if transparent:
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return material


func _free_node(hazard: Dictionary) -> void:
	var node = hazard.get("node")
	if is_instance_valid(node):
		(node as Node).free()
	hazard.erase("node")


func _cell(hazard: Dictionary) -> Vector2:
	return Vector2(float(hazard["x"]), float(hazard["y"]))


func _distance(a: Vector2, b: Vector2) -> float:
	return DaiDaiRules.wrapped_delta(a, b, game.cols, game.rows).length()
