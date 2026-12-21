extends SceneTree

const STEP := 0.05

var failures: Array[String] = []


func _initialize() -> void:
	call_deferred("_run")


func _check(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)


func _run() -> void:
	OS.set_environment("DAIDAI_TEST", "1")
	var packed_scene := load("res://scenes/Main.tscn") as PackedScene
	var main := packed_scene.instantiate()
	root.add_child(main)
	await process_frame

	var game := main as DaiDaiGame
	game.set_process(false)
	game.audio.set_muted(true)
	game.screen_size_override = Vector2(1280, 720)
	game.set_mode(DaiDaiGame.MODE_NORMAL)

	_test_off_in_tests_by_default(game)
	game.catfish_enabled = true
	_test_schedule(game)
	_test_difficulty(game)
	_test_shadow_is_harmless(game)
	_test_never_lands_on_worm(game)
	_test_lethal_contact(game)
	_test_wave_swallows_and_spits_row(game)
	_test_next_wave_recalls_row(game)
	_test_swims_between_waves(game)
	_test_swim_waits_for_worm(game)
	_test_swim_keeps_wave_schedule(game)
	_test_swim_holds_rear_off_head(game)
	_test_wave_hurts_worm_inside(game)
	_test_hits_enrage(game)
	_test_rows_cycle_attacks(game)
	_test_laser_crit(game)
	_test_rain_lightning(game)
	_test_boosted_ram(game)
	_test_row_aims_the_laser(game)
	_test_defeat_drops_gold(game)
	_test_timeout_leaves_without_penalty(game)
	_test_paused_catfish_freezes(game)
	_test_reset_clears_catfish(game)
	_test_row_picks_clear_lane(game)
	_test_lane_scoring_edge_cases(game)
	_test_lane_approach_does_not_wrap(game)
	_test_eaten_rows_add_no_beans(game)
	_test_gilded_rows_stay_temporary(game)
	_test_leaving_takes_row_back(game)
	_test_daily_restart_ignores_catfish(game)
	_test_daily(game)
	_test_versus_has_no_catfish(game)
	_test_debug_key(game)
	_test_translations()

	game.free()
	packed_scene = null
	await process_frame
	if failures.is_empty():
		print("Godot catfish boss test passed")
		quit()
	else:
		for failure in failures:
			push_error(failure)
		quit(1)


## A fresh run with an empty pond, no creatures and the worm parked at the top.
func _fresh(game: DaiDaiGame) -> DaiDaiCatfishBoss:
	game.reset_game(true)
	game.creatures.auto_spawn = false
	game.catfish.auto_spawn = false
	while not game.bean_spawner.beans.is_empty():
		game.bean_spawner.remove_at(0)
	_set_worm(game, _row(Vector2(6, 1), Vector2.RIGHT), Vector2.RIGHT)
	return game.catfish


func _row(head: Vector2, direction: Vector2, length: int = DaiDaiRules.START_LENGTH) -> Array[Vector2]:
	var cells: Array[Vector2] = []
	for i in range(length):
		cells.append(head - direction * i)
	return cells


func _set_worm(game: DaiDaiGame, cells: Array[Vector2], direction: Vector2) -> void:
	game.snake.cells = cells
	game.snake.previous_cells = cells.duplicate()
	game.snake.direction = direction
	game.snake.next_direction = direction
	game.snake.sync_visuals()


## The pond size follows the (headless) viewport, so spots are field-relative.
func _spot(game: DaiDaiGame) -> Vector2i:
	return Vector2i(game.cols / 2, game.rows / 2)


func _advance(catfish: DaiDaiCatfishBoss, seconds: float) -> void:
	var elapsed := 0.0
	while elapsed < seconds - 0.0001:
		catfish.advance(STEP)
		elapsed += STEP


## Steps until the catfish reaches `wanted` (or `limit` seconds pass).
func _advance_until(catfish: DaiDaiCatfishBoss, wanted: String, limit: float) -> void:
	var elapsed := 0.0
	while catfish.state != wanted and elapsed < limit:
		catfish.advance(STEP)
		elapsed += STEP


## Spawns at `at` and advances until it has landed (first wave raised).
func _land(game: DaiDaiGame, at: Vector2i) -> DaiDaiCatfishBoss:
	var catfish := game.catfish
	catfish.spawn(at)
	_advance(catfish, DaiDaiCatfishBoss.SHADOW_TIME + DaiDaiCatfishBoss.SURFACE_TIME + STEP * 2.0)
	return catfish


func _count_color(game: DaiDaiGame, color: int) -> int:
	var total := 0
	for bean in game.bean_spawner.beans:
		if int(bean["color"]) == color:
			total += 1
	return total


func _test_off_in_tests_by_default(game: DaiDaiGame) -> void:
	game.reset_game(true)
	game.creatures.auto_spawn = false
	_check(not game.catfish.enabled, "the catfish stays off in headless tests unless enabled")
	_advance(game.catfish, 400.0)
	_check(not game.catfish.is_active(), "a disabled catfish never visits")


func _test_schedule(game: DaiDaiGame) -> void:
	game.reset_game(true)
	game.creatures.auto_spawn = false
	var catfish := game.catfish
	_check(catfish.enabled, "the catfish is on in classic single-player runs")
	var first := catfish.next_spawn
	_check(
		absf(first - 180.0) <= DaiDaiCatfishBoss.SCHEDULE_JITTER,
		"the catfish first visits about 3 minutes into a normal run",
	)
	_set_worm(game, _row(Vector2(6, 1), Vector2.RIGHT), Vector2.RIGHT)
	_advance(catfish, first - 1.0)
	_check(not catfish.is_active(), "the catfish waits for its schedule")
	_advance(catfish, 1.5)
	_check(catfish.state == "shadow", "the catfish announces itself with a shadow first")
	_check(
		catfish._worm_distance(Vector2(catfish.cell)) >= DaiDaiCatfishBoss.LANDING_CLEAR_RADIUS,
		"the catfish picks a spot away from the worm",
	)
	_check(not catfish.lane_directions(catfish.cell).is_empty(), "the spot leaves room for a bean row")
	# Let it time out and check the repeat visit comes about 3 minutes later.
	var gap := [0.0]
	var on_depart := func(_cell: Vector2) -> void: gap[0] = catfish.next_spawn - catfish.clock
	catfish.departed.connect(on_depart)
	_advance(catfish, 90.0)
	catfish.departed.disconnect(on_depart)
	_check(not catfish.is_active(), "an undefeated catfish leaves after its stay")
	_check(
		absf(gap[0] - 180.0) <= DaiDaiCatfishBoss.SCHEDULE_JITTER,
		"the catfish returns about every 3 minutes",
	)


func _test_difficulty(game: DaiDaiGame) -> void:
	var normal: Dictionary = DaiDaiCatfishBoss.DIFFICULTY["normal"]
	var hard: Dictionary = DaiDaiCatfishBoss.DIFFICULTY["hard"]
	var daidai: Dictionary = DaiDaiCatfishBoss.DIFFICULTY["daidai"]
	_check(
		float(hard["stay"]) < float(normal["stay"]) and float(normal["stay"]) < float(daidai["stay"]),
		"harder modes give less time to drive the catfish off",
	)
	_check(
		float(hard["wave_every"]) < float(normal["wave_every"])
		and float(normal["wave_every"]) < float(daidai["wave_every"]),
		"harder modes raise waves more often",
	)
	game.set_mode(DaiDaiGame.MODE_HARD)
	_check(game.catfish.difficulty == "hard", "hard mode uses the hard catfish")
	game.set_mode(DaiDaiGame.MODE_DAIDAI)
	_check(game.catfish.difficulty == "daidai", "daidai mode uses the gentle catfish")
	_check(
		game.catfish.next_spawn <= float(daidai["first"]) + DaiDaiCatfishBoss.SCHEDULE_JITTER,
		"daidai mode meets the catfish sooner",
	)
	game.set_mode(DaiDaiGame.MODE_NORMAL)
	_check(game.catfish.difficulty == "normal", "normal mode uses the normal catfish")


func _test_shadow_is_harmless(game: DaiDaiGame) -> void:
	var catfish := _fresh(game)
	_check(catfish.spawn(_spot(game)), "the catfish can be summoned to a spot")
	_check(catfish.state == "shadow", "a summoned catfish starts as a shadow")
	_check(
		not catfish.blocks_movement(Vector2(_spot(game)) + Vector2(-1, 0), Vector2(_spot(game))),
		"the warning shadow is not lethal",
	)
	_check(not catfish.take_laser_hit(Vector2(_spot(game))), "the warning shadow cannot be hit")
	_check(catfish.reserves_cell(Vector2(_spot(game))), "beans do not spawn under the warning shadow")


func _test_never_lands_on_worm(game: DaiDaiGame) -> void:
	var catfish := _fresh(game)
	catfish.spawn(_spot(game))
	_set_worm(game, _row(Vector2(_spot(game)) + Vector2(2, 0), Vector2.RIGHT), Vector2.RIGHT)
	_advance(catfish, DaiDaiCatfishBoss.SHADOW_TIME + 3.0)
	_check(catfish.state == "shadow", "the catfish never lands on the worm")
	_set_worm(game, _row(Vector2(_spot(game)) + Vector2(0, -4), Vector2.DOWN), Vector2.DOWN)
	_advance(catfish, 1.0)
	_check(not catfish.is_solid(), "the catfish never lands in front of an oncoming head")
	_advance(catfish, DaiDaiCatfishBoss.SURFACE_TIME + 1.0)
	_check(not catfish.is_solid(), "a hovering catfish waits while the head is heading at it")
	_set_worm(game, _row(Vector2(6, 1), Vector2.RIGHT), Vector2.RIGHT)
	_advance(catfish, DaiDaiCatfishBoss.SURFACE_TIME + 0.5)
	_check(catfish.state == "up", "the catfish lands once the worm is clear")


func _test_lethal_contact(game: DaiDaiGame) -> void:
	var catfish := _fresh(game)
	_land(game, _spot(game))
	_check(catfish.is_solid(), "a landed catfish is solid")
	_check(
		catfish.blocks_movement(Vector2(_spot(game)) + Vector2(-2, 0), Vector2(_spot(game)) + Vector2(-1, 0)),
		"swimming into the catfish is blocked",
	)
	_check(
		not catfish.blocks_movement(Vector2(_spot(game)) + Vector2(-2, -2), Vector2(_spot(game)) + Vector2(-1, -2)),
		"passing two rows away is safe",
	)
	var lives_before := game.lives
	_set_worm(game, _row(Vector2(_spot(game)) + Vector2(-2, 0), Vector2.RIGHT), Vector2.RIGHT)
	game._game_update()
	_check(
		not game.game_over and game.lives == lives_before - 1,
		"bumping into the catfish costs a life",
	)
	game.game_clock_ms = game.invincible_until_ms
	game.lives = 1
	_set_worm(game, _row(Vector2(_spot(game)) + Vector2(-2, 0), Vector2.RIGHT), Vector2.RIGHT)
	game._game_update()
	_check(game.game_over, "bumping into the catfish on the last life ends the game")


func _test_wave_swallows_and_spits_row(game: DaiDaiGame) -> void:
	var catfish := _fresh(game)
	var radius := float(catfish.params()["radius"])
	game.bean_spawner.add_bean(Vector2(_spot(game)) + Vector2(1, 1), 0, false)
	game.bean_spawner.add_bean(Vector2(_spot(game)) + Vector2(0, -2), 1, false)
	game.bean_spawner.add_bean(Vector2(1, 4), 4, false)
	var outside := game.bean_spawner.beans[2]
	var swallowed := [-1]
	var on_wave := func(_cell: Vector2, count: int) -> void: swallowed[0] = count
	catfish.wave_raised.connect(on_wave)
	_land(game, _spot(game))
	catfish.wave_raised.disconnect(on_wave)
	_check(catfish.waves == 1, "landing raises a wave")
	_check(swallowed[0] >= 2, "the wave swallows the beans around the catfish")
	_check(is_same(game.bean_spawner.beans[0], outside), "beans far from the wave stay put")
	for bean in game.bean_spawner.beans:
		var at := Vector2(bean["x"], bean["y"])
		if int(bean["color"]) != DaiDaiCatfishBoss.ORANGE or not catfish.spat.has(bean):
			_check(at.distance_to(Vector2(_spot(game))) > radius, "no other bean is left inside the wave")
	_check(catfish.spat.size() == DaiDaiCatfishBoss.LINE_LENGTH, "the wave spits a full row of beans")
	var expected := Vector2(catfish.cell + catfish.lane * DaiDaiCatfishBoss.LINE_START)
	for i in range(catfish.spat.size()):
		var bean := catfish.spat[i]
		_check(int(bean["color"]) == DaiDaiCatfishBoss.ORANGE, "the spat row is orange")
		_check(
			Vector2(bean["x"], bean["y"]) == expected + Vector2(catfish.lane) * i,
			"the spat row lines up straight out from the catfish",
		)
	_check(
		game.bean_spawner.beans.size() == 3 + DaiDaiCatfishBoss.LINE_LENGTH,
		"swallowed beans are replaced elsewhere",
	)


func _test_next_wave_recalls_row(game: DaiDaiGame) -> void:
	var catfish := _fresh(game)
	_land(game, _spot(game))
	var first_row := catfish.spat.duplicate()
	var beans_after_first := game.bean_spawner.beans.size()
	_advance_until(catfish, "rear", float(catfish.params()["wave_every"]) + 10.0)
	_check(catfish.state == "rear", "the catfish rears up to telegraph its next wave")
	_check(catfish.waves == 1, "the rear-up comes before the wave")
	_advance(catfish, DaiDaiCatfishBoss.REAR_TIME + STEP)
	_check(catfish.waves == 2 and catfish.state == "up", "the next wave follows the rear-up")
	for bean in first_row:
		_check(catfish._bean_index(bean) < 0, "uneaten beans from the last row wash back")
	_check(
		game.bean_spawner.beans.size() == beans_after_first,
		"repeated waves never flood the pond with beans",
	)


func _test_swims_between_waves(game: DaiDaiGame) -> void:
	var catfish := _fresh(game)
	_land(game, _spot(game))
	var start := catfish.pos
	var wave_every := float(catfish.params()["wave_every"])
	_advance(catfish, wave_every * DaiDaiCatfishBoss.SWIM_AT + STEP)
	_check(catfish.state == "swim", "the catfish swims off between waves")
	var target := Vector2(catfish.swim_target)
	var travel := target.distance_to(start)
	_check(
		travel >= DaiDaiCatfishBoss.SWIM_MIN - 0.75 and travel <= DaiDaiCatfishBoss.SWIM_MAX + 0.75,
		"the catfish swims a few cells to a new spot",
	)
	_check(not catfish.lane_directions(catfish.swim_target).is_empty(), "the new spot has room for a row")
	_check(
		catfish._head_distance(target)
		>= float(catfish.params()["radius"]) + DaiDaiCatfishBoss.SWIM_HEAD_MARGIN,
		"the catfish never swims to where its next wave would already catch the head",
	)
	_check(
		catfish._path_worm_distance(start, target) >= DaiDaiCatfishBoss.SWIM_PATH_CLEAR,
		"the swim path keeps clear of the worm",
	)
	_advance(catfish, 0.5)
	var mid := catfish.pos
	_check(mid.distance_to(start) > 0.5 and mid.distance_to(target) < travel, "the catfish moves toward its new spot")
	_check(catfish.is_solid(), "a swimming catfish is still lethal")
	_check(
		catfish.blocks_movement(mid + Vector2(-2, 0), mid + Vector2(-1, 0)),
		"bumping into a swimming catfish is judged where it is now",
	)
	_check(catfish.take_laser_hit(mid), "a swimming catfish can be hit by the laser")
	_advance_until(catfish, "rear", 10.0)
	_check(
		catfish.pos == target and Vector2(catfish.cell) == target,
		"the catfish settles on its new spot before rearing up",
	)
	_advance(catfish, DaiDaiCatfishBoss.REAR_TIME + STEP)
	var expected := Vector2(catfish.cell + catfish.lane * DaiDaiCatfishBoss.LINE_START)
	_check(
		catfish.waves == 2 and Vector2(catfish.spat[0]["x"], catfish.spat[0]["y"]) == expected,
		"the next row points at the catfish's new spot",
	)
	# Beaten mid-swim, it drops the gold where it is.
	_advance_until(catfish, "swim", wave_every)
	_advance(catfish, 0.5)
	var at := catfish.pos
	while not game.bean_spawner.beans.is_empty():
		game.bean_spawner.remove_at(0)
	game.gold_beans.clear()
	# Leave the defeat achievements for _test_defeat_drops_gold.
	game.achievements.suspended = true
	var guard := 0
	while catfish.state != "defeated" and guard < DaiDaiCatfishBoss.HP:
		catfish.take_laser_hit(at)
		guard += 1
	game.achievements.suspended = false
	_check(catfish.state == "defeated", "a swimming catfish can be driven off")
	_check(
		Vector2(catfish.cell).distance_to(at) <= 0.75 and not game.gold_beans.is_empty(),
		"a catfish beaten mid-swim drops its gold where it is",
	)


func _test_swim_waits_for_worm(game: DaiDaiGame) -> void:
	var catfish := _fresh(game)
	_land(game, _spot(game))
	_advance(catfish, float(catfish.params()["wave_every"]) * DaiDaiCatfishBoss.SWIM_AT + STEP)
	_check(catfish.state == "swim", "the catfish starts to swim")
	var heading := (Vector2(catfish.swim_target) - catfish.pos).normalized()
	# Park the worm across the catfish's path, just ahead of it.
	var block := catfish.pos + heading * 3.6
	var side := Vector2(-heading.y, heading.x)
	var cells: Array[Vector2] = []
	for i in range(DaiDaiRules.START_LENGTH):
		cells.append((block + side * (i - 2)).round())
	_set_worm(game, cells, Vector2(side.round()) if side.round() != Vector2.ZERO else Vector2.RIGHT)
	_advance(catfish, 2.0)
	_check(catfish.swim_waiting, "the catfish stops when the worm is in its way")
	_check(
		catfish._worm_distance(catfish.pos) >= DaiDaiCatfishBoss.SWIM_WAIT_RADIUS - 0.01,
		"a swimming catfish never swims into the worm",
	)
	var waiting_at := catfish.pos
	_advance(catfish, 1.0)
	_check(catfish.pos == waiting_at, "the waiting catfish holds its place")
	_set_worm(game, _row(Vector2(1, 1), Vector2.RIGHT), Vector2.RIGHT)
	_advance_until(catfish, "rear", 10.0)
	_check(catfish.state == "rear", "the catfish carries on once the worm moves away")


func _test_swim_keeps_wave_schedule(game: DaiDaiGame) -> void:
	var catfish := _fresh(game)
	_land(game, _spot(game))
	var wave_every := catfish.wave_interval()
	_advance_until(catfish, "swim", wave_every)
	_check(catfish.state == "swim", "the catfish swims before its next wave")
	_advance_until(catfish, "up", 10.0)
	_check(catfish.state == "up" and catfish.cell == catfish.swim_target, "the catfish arrives at its new spot")
	_check(catfish.wave_timer < wave_every, "a short swim arrives before the next wave is due")
	var last_timer := catfish.wave_timer
	var guard := 0.0
	while catfish.state == "up" and guard < wave_every:
		last_timer = catfish.wave_timer
		catfish.advance(STEP)
		guard += STEP
	_check(catfish.state == "rear", "the catfish rears up after its swim")
	_check(
		last_timer + STEP >= wave_every - 0.001,
		"swimming does not bring the next wave forward",
	)


func _test_swim_holds_rear_off_head(game: DaiDaiGame) -> void:
	var catfish := _fresh(game)
	_land(game, _spot(game))
	var wave_every := catfish.wave_interval()
	_advance_until(catfish, "swim", wave_every)
	_advance_until(catfish, "up", 10.0)
	_check(catfish.state == "up" and catfish.swam, "the catfish has just arrived from a swim")
	# The worm slips inside the new spot's wave zone during the swim.
	var head := Vector2(catfish.cell) + Vector2(3, 0)
	_set_worm(game, _row(head, Vector2.UP), Vector2.UP)
	catfish.wave_timer = wave_every
	_advance(catfish, 1.0)
	_check(catfish.state == "up", "the catfish does not rear up with the head already in its wave")
	_set_worm(game, _row(Vector2(1, 1), Vector2.RIGHT), Vector2.RIGHT)
	catfish.advance(STEP)
	_check(catfish.state == "rear", "the catfish rears up once the head is clear")
	# The hold is brief, so a worm lingering beside it cannot stall its waves.
	catfish = _fresh(game)
	_land(game, _spot(game))
	_advance_until(catfish, "swim", wave_every)
	_advance_until(catfish, "up", 10.0)
	_set_worm(game, _row(Vector2(catfish.cell) + Vector2(3, 0), Vector2.UP), Vector2.UP)
	catfish.wave_timer = wave_every
	_advance_until(catfish, "rear", DaiDaiCatfishBoss.SWIM_REAR_HOLD + STEP * 2.0)
	_check(catfish.state == "rear", "the catfish rears up anyway after a short hold")


func _test_wave_hurts_worm_inside(game: DaiDaiGame) -> void:
	var catfish := _fresh(game)
	var center := Vector2(_spot(game))
	var radius := float(catfish.params()["radius"])
	# The landing splash has no red-ring warning, so it never hurts.
	var lives_before := game.lives
	catfish.spawn(_spot(game))
	_advance(catfish, DaiDaiCatfishBoss.SHADOW_TIME + STEP)
	_set_worm(game, _row(center + Vector2(radius - 0.5, 0), Vector2.UP), Vector2.UP)
	catfish._land()
	_check(game.lives == lives_before and not game.game_over, "the landing splash is harmless")
	# A wave after the red-ring rear-up costs a life when the head is inside.
	catfish.swim_tried = true
	catfish._start_rear()
	_advance(catfish, DaiDaiCatfishBoss.REAR_TIME + STEP)
	_check(catfish.waves == 2, "the catfish raised its telegraphed wave")
	_check(game.lives == lives_before - 1, "a telegraphed wave costs a life when the head is inside")
	_check(game.is_invincible(), "a wave hit grants the usual invincibility")
	# Invincibility, god mode and staying outside the ring are all safe.
	catfish._start_rear()
	_advance(catfish, DaiDaiCatfishBoss.REAR_TIME + STEP)
	_check(game.lives == lives_before - 1, "a wave does not hit an invincible worm")
	game.game_clock_ms = game.invincible_until_ms
	game.god_mode = true
	catfish._start_rear()
	_advance(catfish, DaiDaiCatfishBoss.REAR_TIME + STEP)
	_check(game.lives == lives_before - 1, "god mode rides out the wave")
	game.god_mode = false
	_set_worm(game, _row(center + Vector2(0, radius + 1.0), Vector2.DOWN), Vector2.DOWN)
	catfish._start_rear()
	_advance(catfish, DaiDaiCatfishBoss.REAR_TIME + STEP)
	_check(game.lives == lives_before - 1, "a worm outside the ring is safe")
	game.lives = 1
	_set_worm(game, _row(center + Vector2(radius - 0.5, 0), Vector2.UP), Vector2.UP)
	catfish._start_rear()
	_advance(catfish, DaiDaiCatfishBoss.REAR_TIME + STEP)
	_check(game.game_over, "a wave on the last life ends the game")


func _test_hits_enrage(game: DaiDaiGame) -> void:
	var catfish := _fresh(game)
	_land(game, _spot(game))
	var calm := catfish.wave_interval()
	_check(is_equal_approx(calm, float(catfish.params()["wave_every"])), "an unhurt catfish keeps its pace")
	catfish.take_laser_hit(catfish.pos)
	var angry := catfish.wave_interval()
	_check(angry < calm * 0.9, "a hit makes the catfish raise waves faster")
	catfish.take_laser_hit(catfish.pos)
	_check(catfish.wave_interval() < angry * 0.9, "every hit enrages it further")
	_check(
		catfish.wave_interval() >= DaiDaiCatfishBoss.REAR_TIME + 2.0,
		"even enraged it leaves time to eat its row",
	)
	# Enraged swimming covers more ground in the same time.
	var start := catfish.pos
	catfish.swim_target = Vector2i(start.round()) + Vector2i(0, 6)
	catfish._set_state("swim")
	_set_worm(game, _row(Vector2(1, 1), Vector2.RIGHT), Vector2.RIGHT)
	catfish.advance(0.5)
	_check(
		catfish.pos.distance_to(start) > DaiDaiCatfishBoss.SWIM_SPEED * 0.5 * 1.5,
		"an enraged catfish swims faster",
	)


func _test_rows_cycle_attacks(game: DaiDaiGame) -> void:
	var catfish := _fresh(game)
	_land(game, _spot(game))
	var colors: Array[int] = [catfish.row_color]
	for _i in range(DaiDaiCatfishBoss.ROW_CYCLE.size() - 1):
		catfish.swim_tried = true
		catfish._start_rear()
		_advance(catfish, DaiDaiCatfishBoss.REAR_TIME + STEP)
		colors.append(catfish.row_color)
		for bean in catfish.spat:
			_check(int(bean["color"]) == catfish.row_color, "a spat row is a single color")
	_check(colors == DaiDaiCatfishBoss.ROW_CYCLE, "rows cycle orange, blue, orange, red")


func _test_laser_crit(game: DaiDaiGame) -> void:
	var catfish := _fresh(game)
	_land(game, _spot(game))
	_check(not catfish.is_vulnerable(), "a calm catfish takes normal laser damage")
	catfish.take_laser_hit(catfish.pos)
	_check(catfish.hits == 1, "a normal laser hit deals 1 damage")
	catfish.swim_tried = true
	catfish._start_rear()
	_check(catfish.is_vulnerable(), "rearing up exposes its belly")
	var waves := catfish.waves
	var lives := game.lives
	_set_worm(game, _row(Vector2(catfish.cell) + Vector2(1, 0), Vector2.UP), Vector2.UP)
	catfish.take_laser_hit(catfish.pos)
	_check(catfish.hits == 1 + DaiDaiCatfishBoss.CRIT_DAMAGE, "a laser to the belly is a critical hit")
	_check(catfish.state == "up", "a critical hit knocks it out of its rear-up")
	_advance(catfish, DaiDaiCatfishBoss.REAR_TIME + STEP)
	_check(catfish.waves == waves and game.lives == lives, "the interrupted wave never crashes")


func _test_rain_lightning(game: DaiDaiGame) -> void:
	var catfish := _fresh(game)
	_land(game, _spot(game))
	game.trigger_magic(1)
	_check(catfish.hits == 1 and catfish.stun > 0.0, "rain magic calls lightning that stuns the catfish")
	_check(catfish.is_vulnerable(), "a stunned catfish takes critical laser hits")
	var waves := catfish.waves
	var stay := catfish.stay
	_advance(catfish, DaiDaiCatfishBoss.STUN_TIME - 0.5)
	_check(catfish.state == "up" and catfish.waves == waves, "a stunned catfish neither swims nor raises waves")
	_check(is_equal_approx(catfish.stay, stay), "its stay clock pauses while stunned")
	catfish.take_laser_hit(catfish.pos)
	_check(catfish.hits == 1 + DaiDaiCatfishBoss.CRIT_DAMAGE, "lightning then laser is a combo")
	_advance(catfish, 1.0)
	_check(catfish.stun == 0.0, "the stun wears off")
	_advance_until(catfish, "rear", 20.0)
	_check(catfish.state == "rear", "it fights on after the stun")
	# Lightning stops it mid-swim right where it is.
	catfish = _fresh(game)
	_land(game, _spot(game))
	_advance_until(catfish, "swim", 20.0)
	_advance(catfish, 0.3)
	var at := catfish.pos
	catfish.strike_lightning()
	_check(catfish.state == "up" and catfish.pos.distance_to(at) <= 0.75, "lightning stops a swimming catfish")
	_check(catfish.pos == Vector2(catfish.cell), "a stopped catfish settles on a cell")


func _test_boosted_ram(game: DaiDaiGame) -> void:
	var catfish := _fresh(game)
	_land(game, _spot(game))
	var center := Vector2(catfish.cell)
	var lives := game.lives
	_set_worm(game, _row(center + Vector2(-2, 0), Vector2.RIGHT), Vector2.RIGHT)
	game.trigger_magic(0)
	_check(game.boost_active, "red magic boosts the worm")
	game._game_update()
	_check(catfish.hits == 1, "a boosted worm rams the catfish for damage")
	_check(game.lives == lives and not game.game_over, "ramming while boosted costs no life")
	for _i in range(3):
		game._game_update()
	_check(catfish.hits == 1 and game.lives == lives, "the worm passes through while it reels")
	_advance(catfish, DaiDaiCatfishBoss.RAM_STAGGER + STEP)
	game._end_boost(game.player_one)
	game.game_clock_ms = game.invincible_until_ms
	_set_worm(game, _row(center + Vector2(-2, 0), Vector2.RIGHT), Vector2.RIGHT)
	game._game_update()
	_check(game.lives == lives - 1, "without the boost, bumping it still costs a life")


func _test_row_aims_the_laser(game: DaiDaiGame) -> void:
	var catfish := _fresh(game)
	_land(game, _spot(game))
	var lane := Vector2(catfish.lane)
	var far_end := Vector2(catfish.cell) + lane * (DaiDaiCatfishBoss.LINE_START + DaiDaiCatfishBoss.LINE_LENGTH)
	for bean in catfish.spat:
		bean["drop_phase"] = 0.0
	# Approach the far end of the row heading straight at the catfish.
	_set_worm(game, _row(far_end, -lane), -lane)
	game.combo_color = -1
	game.combo_count = 0
	for _i in range(DaiDaiCatfishBoss.LINE_LENGTH):
		game._game_update()
	_check(not game.game_over, "eating the row toward the catfish is safe")
	_check(game.golden_projectiles.size() == 1, "eating the orange row fires the laser")
	var hits := [0]
	var on_hit := func(count: int, _hp: int) -> void: hits[0] = count
	catfish.hit_taken.connect(on_hit)
	for _i in range(60):
		game._update_projectiles()
	catfish.hit_taken.disconnect(on_hit)
	_check(hits[0] == 1, "a laser fired from the row strikes the catfish")
	_check(game.golden_projectiles.is_empty(), "a laser that strikes the catfish is spent")


func _test_defeat_drops_gold(game: DaiDaiGame) -> void:
	var catfish := _fresh(game)
	_land(game, _spot(game))
	# Clear the spat row so the lasers below only gild the catfish's pile.
	while not game.bean_spawner.beans.is_empty():
		game.bean_spawner.remove_at(0)
	var unlocked: Array[String] = []
	var on_unlock := func(id: String) -> void: unlocked.append(id)
	game.achievements.unlocked.connect(on_unlock)
	var score_before := game.score
	for hit in range(DaiDaiCatfishBoss.HP):
		_set_worm(game, _row(Vector2(catfish.cell + catfish.lane * 8), -Vector2(catfish.lane)), -Vector2(catfish.lane))
		game._spawn_projectile(game.player_one)
		for _i in range(40):
			game._update_projectiles()
		if hit < DaiDaiCatfishBoss.HP - 1:
			_check(catfish.is_solid() and catfish.hits == hit + 1, "each laser counts one hit")
	game.achievements.unlocked.disconnect(on_unlock)
	_check(catfish.state == "defeated", "three laser hits drive the catfish off")
	_check(not catfish.is_solid(), "a defeated catfish is no longer lethal")
	_check(game.gold_beans.size() == DaiDaiCatfishBoss.GOLD_PILE, "a defeated catfish drops a pile of gold")
	for gold in game.gold_beans:
		_check(
			Vector2(gold["x"], gold["y"]).distance_to(Vector2(_spot(game))) <= DaiDaiCatfishBoss.GOLD_RADIUS,
			"the gold pile lands where the catfish was",
		)
	_check(game.score == score_before, "the reward is the gold pile, not instant points")
	_check(unlocked.has("catfish_defeat"), "driving the catfish off unlocks an achievement")
	_check(game.achievements.progress_value("catfish_3") == 1, "catfish defeats count toward catfish_3")
	_advance(catfish, DaiDaiCatfishBoss.DEFEAT_TIME + STEP)
	_check(not catfish.is_active(), "the defeated catfish swims away")
	_check(catfish.get_child_count() == 0, "the defeated catfish frees its visuals")


func _test_timeout_leaves_without_penalty(game: DaiDaiGame) -> void:
	var catfish := _fresh(game)
	_land(game, _spot(game))
	var score_before := game.score
	var lives_before := game.lives
	var departed := [false]
	var on_depart := func(_cell: Vector2) -> void: departed[0] = true
	catfish.departed.connect(on_depart)
	_advance(catfish, float(catfish.params()["stay"]) + DaiDaiCatfishBoss.REAR_TIME + STEP)
	_check(catfish.state == "leave", "the catfish leaves once its stay runs out")
	_check(not catfish.is_solid(), "a leaving catfish is harmless")
	_advance(catfish, DaiDaiCatfishBoss.LEAVE_TIME + STEP)
	catfish.departed.disconnect(on_depart)
	_check(departed[0] and not catfish.is_active(), "the catfish is gone after leaving")
	_check(
		game.score == score_before and game.lives == lives_before and game.gold_beans.is_empty(),
		"letting the catfish go costs nothing and pays nothing",
	)


func _test_paused_catfish_freezes(game: DaiDaiGame) -> void:
	var catfish := _fresh(game)
	catfish.spawn(_spot(game))
	game.set_paused(true)
	var before := catfish.clock
	game._process(0.5)
	_check(catfish.clock == before, "the catfish freezes while the game is paused")
	game.set_paused(false)
	game._process(0.1)
	_check(catfish.clock > before, "the catfish runs on the game clock")


func _test_reset_clears_catfish(game: DaiDaiGame) -> void:
	var catfish := _fresh(game)
	_land(game, _spot(game))
	game.reset_game(false)
	_check(not catfish.is_active(), "a new game clears the catfish")
	_check(catfish.get_child_count() == 0, "a new game frees catfish visuals")


func _test_daily(game: DaiDaiGame) -> void:
	game.set_daily_mode(true, 20261204)
	var first := game.catfish.next_spawn
	_check(game.catfish.difficulty == "normal", "the daily challenge always uses the normal catfish")
	var spots: Array[Vector2i] = []
	for _run in range(2):
		game.reset_game(true)
		game.creatures.auto_spawn = false
		_set_worm(game, _row(Vector2(6, 1), Vector2.RIGHT), Vector2.RIGHT)
		_check(game.catfish.next_spawn == first, "daily runs share the catfish schedule")
		game.catfish.spawn()
		spots.append(game.catfish.cell)
	_check(spots[0] == spots[1], "daily runs pick catfish spots from their own seeded stream")
	var other := DaiDaiDailyChallenge.new(20261205)
	_check(
		other.seed_for("catfish") != game.daily.seed_for("catfish"),
		"each day gets its own catfish stream",
	)
	var duo_day := 0
	for offset in range(400):
		var key := DaiDaiDailyChallenge.date_key(
			Time.get_date_dict_from_unix_time(1767268800 + offset * 86400)
		)
		if DaiDaiDailyChallenge.modifier_for(key) == "duo":
			duo_day = key
			break
	game.set_daily_mode(true, duo_day)
	_check(not game.catfish.enabled, "the catfish skips days without orange beans")
	game.set_daily_mode(false)
	_check(game.catfish.enabled, "leaving the daily challenge brings the catfish back")


func _test_versus_has_no_catfish(game: DaiDaiGame) -> void:
	game.reset_game(false)
	game.set_versus(true)
	_check(game.versus, "versus can be entered")
	_check(not game.catfish.enabled, "the catfish stays out of versus")
	_check(not game._try_debug_cheat(KEY_5, true), "the catfish debug key does nothing in versus")
	game.set_versus(false)
	_check(game.catfish.enabled, "single-player brings the catfish back")


func _test_debug_key(game: DaiDaiGame) -> void:
	var catfish := _fresh(game)
	_check(game._try_debug_cheat(KEY_5, true), "shift+5 is handled")
	_check(catfish.state == "shadow", "shift+5 summons the catfish")


func _test_translations() -> void:
	var i18n := DaiDaiI18n.new()
	i18n.initialize()
	for locale in i18n.get_locales():
		var strings: Dictionary = i18n._dicts[locale]
		for key in [
			"fx.catfishIncoming",
			"fx.catfishArrive",
			"fx.catfishHit",
			"fx.catfishDefeated",
			"fx.catfishLeave",
			"fx.catfishCrit",
			"fx.catfishStun",
			"fx.catfishRam",
			"fx.catfishRowBlue",
			"fx.catfishRowRed",
			"ach.catfish_defeat.name",
			"ach.catfish_defeat.desc",
			"ach.catfish_3.name",
			"ach.catfish_3.desc",
		]:
			_check(strings.has(key), "%s translates %s" % [locale, key])
		_check(String(strings.get("fx.catfishArrive", "")).contains("{hp}"), "%s shows catfish HP" % locale)
		var hit := String(strings.get("fx.catfishHit", ""))
		_check(hit.contains("{hits}") and hit.contains("{hp}"), "%s shows the hit counter" % locale)


func _test_row_picks_clear_lane(game: DaiDaiGame) -> void:
	for blocker in ["mushroom", "shed_skin"]:
		var catfish := _fresh(game)
		var spot := _spot(game)
		var lanes := catfish.lane_directions(spot)
		_check(lanes.size() >= 2, "the test spot has a choice of lanes")
		var open_lane := lanes[lanes.size() - 1]
		for direction in lanes:
			if direction == open_lane:
				continue
			if blocker == "mushroom":
				var at := Vector2(spot + direction * (DaiDaiCatfishBoss.LINE_START + 2))
				game.mushrooms.append({"x": at.x, "y": at.y, "life": 999999})
			else:
				var at := Vector2(spot + direction * (DaiDaiCatfishBoss.LINE_START - 1))
				game.shed_skin.append({"x": at.x, "y": at.y, "life": 999999, "owner": 0})
		_land(game, spot)
		_check(catfish.lane == open_lane, "the landing row avoids a lane with %s" % blocker)
		_check(catfish.spat.size() == DaiDaiCatfishBoss.LINE_LENGTH, "the landing row is complete")
		for _wave in range(4):
			# Telegraphed down a lane that has since been blocked, the row still comes out whole.
			catfish.lane = lanes[0]
			catfish._raise_wave(true)
			_check(catfish.lane == open_lane, "a wave re-aims its row away from %s" % blocker)
			_check(catfish.spat.size() == DaiDaiCatfishBoss.LINE_LENGTH, "every wave spits a full row")


## Blockers just off the grid points still disqualify a lane.
func _test_lane_scoring_edge_cases(game: DaiDaiGame) -> void:
	# Shed skin 0.82 cells beside the approach kills a worm eating the row.
	var catfish := _fresh(game)
	var spot := _spot(game)
	catfish.cell = spot
	var lanes := catfish.lane_directions(spot)
	var lane := lanes[0]
	var side := Vector2(-lane.y, lane.x)
	var at := Vector2(spot + lane * (DaiDaiCatfishBoss.LINE_START - 1)) + side * 0.82
	game.shed_skin.append({"x": at.x, "y": at.y, "life": 999999, "owner": 0})
	var clear_score := catfish._lane_score(lanes[lanes.size() - 1])
	_check(
		catfish._lane_score(lane) < clear_score,
		"shed skin within collision range of the approach marks the lane unsafe",
	)
	game.shed_skin.clear()
	# A bean the worm keeps out of reach still blocks its row cell after the wave.
	catfish = _fresh(game)
	catfish.cell = spot
	var row_cell := Vector2(spot + lane * DaiDaiCatfishBoss.LINE_START)
	var worm_head := row_cell + side * 0.8
	_set_worm(game, _row(worm_head, side), side)
	game.bean_spawner.add_bean(row_cell, 0, false)
	_check(
		catfish._lane_score(lane) < DaiDaiCatfishBoss.LINE_LENGTH * 2 + 1,
		"a row cell beside the worm counts as blocked even with a bean on it",
	)


## On a 16-column pond the nine-cell approach is longer than half the width,
## so one long sweep would wrap the short way round and miss the skin.
func _test_lane_approach_does_not_wrap(game: DaiDaiGame) -> void:
	var catfish := _fresh(game)
	_check(catfish.cols == 16, "headless tests run on a 16-column pond")
	var spot := Vector2i(3, _spot(game).y)
	catfish.cell = spot
	_check(Vector2i.RIGHT in catfish.lane_directions(spot), "a rightward lane fits from x=3")
	var clear_score := catfish._lane_score(Vector2i.RIGHT)
	var at := Vector2(spot + Vector2i.RIGHT * 7) + Vector2.DOWN * 0.82
	game.shed_skin.append({"x": at.x, "y": at.y, "life": 999999, "owner": 0})
	_check(
		catfish._lane_score(Vector2i.RIGHT) < clear_score,
		"shed skin mid-approach marks a lane unsafe even when the approach is over half the pond",
	)
	game.shed_skin.clear()


func _test_eaten_rows_add_no_beans(game: DaiDaiGame) -> void:
	var catfish := _fresh(game)
	_land(game, _spot(game))
	var before := game.bean_spawner.beans.size()
	var lane := Vector2(catfish.lane)
	var far_end := Vector2(catfish.cell) + lane * (DaiDaiCatfishBoss.LINE_START + DaiDaiCatfishBoss.LINE_LENGTH)
	for bean in catfish.spat:
		bean["drop_phase"] = 0.0
	_set_worm(game, _row(far_end, -lane), -lane)
	game.combo_color = -1
	game.combo_count = 0
	for _i in range(DaiDaiCatfishBoss.LINE_LENGTH):
		game._game_update()
	game.golden_projectiles.clear()
	_check(
		game.bean_spawner.beans.size() == before - DaiDaiCatfishBoss.LINE_LENGTH,
		"eating a catfish row spawns no permanent replacements",
	)
	_set_worm(game, _row(Vector2(6, 1), Vector2.RIGHT), Vector2.RIGHT)
	catfish._raise_wave(true)
	_check(game.bean_spawner.beans.size() == before, "eating rows never grows the bean pool")
	# A laser gilds the next row, and neither the hit nor the gold adds beans.
	lane = Vector2(catfish.lane)
	far_end = Vector2(catfish.cell) + lane * (DaiDaiCatfishBoss.LINE_START + DaiDaiCatfishBoss.LINE_LENGTH)
	_set_worm(game, _row(far_end, -lane), -lane)
	game._spawn_projectile(game.player_one)
	for _i in range(40):
		game._update_projectiles()
	var row_gold: Array[Dictionary] = []
	for gold in game.gold_beans:
		if gold.has("catfish_row"):
			row_gold.append(gold)
	_check(not row_gold.is_empty(), "the laser gilds row beans")
	_check(
		game.bean_spawner.beans.size() + row_gold.size() == before,
		"gilding row beans with the laser spawns no replacements",
	)
	var beans_now := game.bean_spawner.beans.size()
	var at := Vector2(row_gold[0]["x"], row_gold[0]["y"]) if not row_gold.is_empty() else Vector2.ZERO
	game._advance_player(game.player_one, at - lane, at)
	_check(game.bean_spawner.beans.size() == beans_now, "eating row gold adds no bean")


func _test_gilded_rows_stay_temporary(game: DaiDaiGame) -> void:
	var catfish := _fresh(game)
	_land(game, _spot(game))
	var before := game.bean_spawner.beans.size()
	game._gild_board_beans(game.game_clock_ms)
	game._revert_expired_rainbow_gold()
	_check(game.bean_spawner.beans.size() == before, "rainbow-gilded row beans turn back")
	var rejoined := game.bean_spawner.beans.all(func(bean: Dictionary) -> bool: return catfish.spat.has(bean))
	_check(rejoined, "turned-back row beans rejoin the row")
	catfish._raise_wave(true)
	_check(game.bean_spawner.beans.size() == before, "the next wave recalls turned-back row beans")
	game._gild_board_beans(game.game_clock_ms)
	catfish._leave()
	_advance(catfish, DaiDaiCatfishBoss.LEAVE_TIME + STEP)
	game._revert_expired_rainbow_gold()
	_check(game.bean_spawner.beans.is_empty(), "row gold that turns back after the catfish left vanishes")


func _test_leaving_takes_row_back(game: DaiDaiGame) -> void:
	var catfish := _fresh(game)
	_land(game, _spot(game))
	var row := catfish.spat.duplicate()
	_check(row.size() == DaiDaiCatfishBoss.LINE_LENGTH, "the catfish has a row out before leaving")
	catfish._leave()
	_advance(catfish, DaiDaiCatfishBoss.LEAVE_TIME + STEP)
	_check(not catfish.is_active(), "the catfish is gone")
	for bean in row:
		_check(catfish._bean_index(bean) < 0, "a departing catfish takes its last row with it")
	_check(game.bean_spawner.beans.is_empty(), "rows never pile up across visits")


func _bean_layout(game: DaiDaiGame) -> Array:
	var layout := []
	for bean in game.bean_spawner.beans:
		layout.append([float(bean["x"]), float(bean["y"]), int(bean["color"])])
	return layout


func _test_daily_restart_ignores_catfish(game: DaiDaiGame) -> void:
	game.set_daily_mode(true, 20261204)
	game.reset_game(true)
	var clean := _bean_layout(game)
	var spot := Vector2i(-1, -1)
	for bean in game.bean_spawner.beans:
		var at := Vector2i(int(bean["x"]), int(bean["y"]))
		if not game.catfish.lane_directions(at).is_empty():
			spot = at
			break
	_check(spot.x >= 0, "a daily bean sits where the catfish can surface")
	game.catfish.spawn(spot)
	game.reset_game(true)
	_check(_bean_layout(game) == clean, "restarting a daily mid-visit keeps the seeded bean layout")
	game.set_daily_mode(false)
