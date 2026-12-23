extends SceneTree

## Hazard beans (⚫ poison, 🧊 ice, 💣 bomb, 🔄 reverse). DAIDAI_TEST=1 keeps
## them off everywhere else; this suite switches them on explicitly.

const DAY := 20261204
const HEAD := Vector2(6, 10)

var failures: Array[String] = []


func _initialize() -> void:
	call_deferred("_run")


func _check(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)


func _run() -> void:
	OS.set_environment("DAIDAI_TEST", "1")
	_test_tuning()
	_test_translations()

	var packed_scene := load("res://scenes/Main.tscn") as PackedScene
	var main := packed_scene.instantiate()
	root.add_child(main)
	await process_frame
	var game := main as DaiDaiGame
	game.set_process(false)
	(game.audio as DaiDaiAudio).set_muted(true)
	game.set_mode(DaiDaiGame.MODE_NORMAL)
	game.screen_size_override = Vector2(1280, 720)
	_check(not game.hazards_enabled, "headless suites leave hazard beans off")

	_test_disabled_never_spawns(game)
	_test_schedule(game)
	_test_poison(game)
	_test_poison_sheds(game)
	_test_ice(game)
	_test_reverse(game)
	_test_bomb_clears_skin(game)
	_test_bomb_costs_a_life(game)
	_test_bomb_defuse(game)
	_test_bomb_fuse_frame_split(game)
	_test_immunity_expiry_frame_split(game)
	_test_ice_thaw_frame_split(game)
	_test_shell_blocks_blast(game)
	_test_time_attack_blast(game)
	_test_daily_blast_ends_ghost(game)
	_test_offer_keeps_resolved_deadlines(game)
	_test_pickup_order(game)
	_test_bomb_ring_mirrors(game)
	_test_expiry(game)
	_test_daily_streams(game)
	_test_daily_spawns_ignore_frame_rate(game)
	_test_versus_bomb(game)

	main.free()
	packed_scene = null
	await process_frame
	if failures.is_empty():
		print("Godot hazard beans test passed")
		quit()
	else:
		for failure in failures:
			push_error(failure)
		quit(1)


func _fresh(game: DaiDaiGame, mode: String = DaiDaiGame.MODE_NORMAL) -> DaiDaiHazards:
	if game.mode != mode:
		game.set_mode(mode)
	game.reset_game(true)
	game.hazards_enabled = true
	game.creatures.auto_spawn = false
	while not game.bean_spawner.beans.is_empty():
		game.bean_spawner.remove_at(0)
	var cells: Array[Vector2] = []
	for i in range(5):
		cells.append(HEAD - Vector2(i, 0))
	game.snake.cells = cells
	game.snake.previous_cells = cells.duplicate()
	game.snake.direction = Vector2.RIGHT
	game.snake.next_direction = Vector2.RIGHT
	game.snake.sync_visuals()
	return game.hazards


func _advance(game: DaiDaiGame, ms: float) -> void:
	game.game_clock_ms += ms
	game.hazards.advance()


func _test_tuning() -> void:
	var normal: Dictionary = DaiDaiHazards.TUNING[DaiDaiGame.MODE_NORMAL]
	var hard: Dictionary = DaiDaiHazards.TUNING[DaiDaiGame.MODE_HARD]
	var daidai: Dictionary = DaiDaiHazards.TUNING[DaiDaiGame.MODE_DAIDAI]
	_check(
		DaiDaiHazards.spawn_interval_ms(normal, 99.0) == INF,
		"no hazards before the mode's starting score",
	)
	_check(
		DaiDaiHazards.spawn_interval_ms(normal, 100.0)
		> DaiDaiHazards.spawn_interval_ms(normal, 400.0)
		and DaiDaiHazards.spawn_interval_ms(normal, 400.0)
		> DaiDaiHazards.spawn_interval_ms(normal, 800.0)
		and DaiDaiHazards.spawn_interval_ms(normal, 800.0)
		== DaiDaiHazards.spawn_interval_ms(normal, 5000.0),
		"hazards get more frequent as score rises, then level off",
	)
	_check(
		float(hard["start"]) < float(normal["start"])
		and float(normal["start"]) < float(daidai["start"])
		and int(hard["max"]) > int(normal["max"])
		and int(normal["max"]) > int(daidai["max"])
		and DaiDaiHazards.spawn_interval_ms(hard, 600.0)
		< DaiDaiHazards.spawn_interval_ms(normal, 600.0)
		and DaiDaiHazards.spawn_interval_ms(normal, 600.0)
		< DaiDaiHazards.spawn_interval_ms(daidai, 600.0),
		"Hard brings hazards sooner and more often than Normal, Daidai later and rarer",
	)
	var first := DaiDaiHazards.unlocked_kinds(normal, 100.0)
	_check(
		first.has(DaiDaiHazards.Kind.POISON)
		and first.has(DaiDaiHazards.Kind.ICE)
		and not first.has(DaiDaiHazards.Kind.BOMB)
		and not first.has(DaiDaiHazards.Kind.REVERSE),
		"poison and ice come first",
	)
	var mid := DaiDaiHazards.unlocked_kinds(normal, 200.0)
	_check(
		mid.has(DaiDaiHazards.Kind.BOMB) and not mid.has(DaiDaiHazards.Kind.REVERSE),
		"bombs join next",
	)
	_check(
		DaiDaiHazards.unlocked_kinds(normal, 400.0).size() == 4,
		"reverse beans arrive late in the run",
	)


func _test_disabled_never_spawns(game: DaiDaiGame) -> void:
	var hazards := _fresh(game)
	game.hazards_enabled = false
	game.score = 5000
	for _i in range(240):
		_advance(game, 500.0)
	_check(hazards.hazards.is_empty(), "disabled hazards never spawn")


func _test_schedule(game: DaiDaiGame) -> void:
	var hazards := _fresh(game)
	for _i in range(240):
		_advance(game, 500.0)
	_check(hazards.hazards.is_empty(), "no hazards at score 0")

	hazards = _fresh(game)
	hazards.rng.seed = 59
	game.score = 1000
	var seen := 0
	var fair := true
	var max_count := int(DaiDaiHazards.TUNING[DaiDaiGame.MODE_NORMAL]["max"])
	for _i in range(600):
		_advance(game, 500.0)
		_check(hazards.hazards.size() <= max_count, "Normal never shows more than its cap")
		for hazard in hazards.hazards:
			if float(hazard["born_ms"]) != game.game_clock_ms:
				continue
			seen += 1
			var clearance := (
				DaiDaiHazards.BOMB_HEAD_CLEARANCE
				if int(hazard["kind"]) == DaiDaiHazards.Kind.BOMB
				else DaiDaiHazards.HEAD_CLEARANCE
			)
			var cell := Vector2(hazard["x"], hazard["y"])
			var distance := DaiDaiRules.wrapped_delta(
				cell, game.snake.cells[0], game.cols, game.rows,
			).length()
			fair = fair and distance >= clearance
			_check(game._is_occupied(cell), "a hazard occupies its cell for beans and fish")
	_check(seen >= 10, "hazards keep appearing at a high score (saw %d)" % seen)
	var pool := DaiDaiHazards.unlocked_kinds(DaiDaiHazards.TUNING[DaiDaiGame.MODE_NORMAL], 1000.0)
	var kinds := {}
	hazards.rng.seed = 59
	for _i in range(200):
		kinds[hazards._roll_kind(pool)] = true
	_check(
		pool.size() == 4 and kinds.size() == 4,
		"every hazard kind can be rolled at a high score (%s)" % [kinds.keys()],
	)
	_check(fair, "hazards never spawn on top of the worm's head")
	_check(
		game.score == 1000 and game.beans_eaten == 0 and not game.game_over,
		"hazards that are left alone cost nothing",
	)


func _test_poison(game: DaiDaiGame) -> void:
	var hazards := _fresh(game)
	game.combo_color = 0
	game.combo_count = 3
	game.color_history.assign([2, 0, 0, 0])
	game.history_points.assign([5, 5, 5, 5])
	hazards.spawn(DaiDaiHazards.Kind.POISON, HEAD + Vector2.RIGHT)
	game._game_update()
	_check(hazards.hazards.is_empty(), "the worm eats a poison bean")
	_check(
		game.snake.cells.size() + game.growth_pending == 5 + DaiDaiHazards.POISON_GROWTH,
		"poison grows the worm by three segments",
	)
	_check(
		game.combo_color == -1 and game.combo_count == 0 and game.color_history.is_empty(),
		"poison wipes same-color and recipe progress",
	)
	_check(
		game.score == 0 and game.beans_eaten == 0,
		"hazards are not beans: no points, no bean count",
	)


func _test_poison_sheds(game: DaiDaiGame) -> void:
	var hazards := _fresh(game)
	# One more cell after this tick's step plus poison lands exactly on shed_length.
	game.growth_pending = game.shed_length - 6 - DaiDaiHazards.POISON_GROWTH
	hazards.spawn(DaiDaiHazards.Kind.POISON, HEAD + Vector2.RIGHT)
	game._game_update()
	_check(
		not game.shed_skin.is_empty() and game.snake.cells.size() == game.start_length,
		"poison that reaches shed_length molts the worm at once",
	)


func _test_ice(game: DaiDaiGame) -> void:
	var hazards := _fresh(game)
	game.trigger_magic(0)
	_check(game.boost_active, "red magic boosts before the ice")
	hazards.spawn(DaiDaiHazards.Kind.ICE, HEAD + Vector2.RIGHT)
	game._game_update()
	_check(
		not game.boost_active and game.boost_multiplier == 1,
		"ice freezes an active red speed-up",
	)
	_check(
		is_equal_approx(game.speed_ms, game.base_speed_ms * DaiDaiHazards.ICE_SLOWDOWN)
		and hazards.is_slowed(game.player_one),
		"ice slows the worm down",
	)
	_advance(game, DaiDaiHazards.ICE_MS - 100.0)
	_check(hazards.is_slowed(game.player_one), "the slow-down lasts five seconds")
	_advance(game, 200.0)
	game._game_update()
	_check(
		not hazards.is_slowed(game.player_one) and game.speed_ms == game.base_speed_ms,
		"speed returns to normal on the first move after the ice melts",
	)

	hazards.spawn(DaiDaiHazards.Kind.ICE, game.snake.cells[0] + Vector2.RIGHT)
	game._game_update()
	game.trigger_magic(0)
	_advance(game, 16.0)
	_check(
		not hazards.is_slowed(game.player_one)
		and game.boost_active
		and game.speed_ms < game.base_speed_ms,
		"a red speed-up thaws the ice early",
	)


func _test_reverse(game: DaiDaiGame) -> void:
	var hazards := _fresh(game)
	hazards.spawn(DaiDaiHazards.Kind.REVERSE, HEAD + Vector2.RIGHT)
	game._game_update()
	_check(hazards.is_reversed(game.player_one), "the reverse bean flips controls")
	game._steer(Vector2.UP)
	_check(game.snake.next_direction == Vector2.DOWN, "up steers down while reversed")
	game.snake.next_direction = Vector2.RIGHT
	game._steer(Vector2.RIGHT)
	_check(
		game.snake.next_direction == Vector2.RIGHT,
		"holding the current direction never U-turns into the neck while reversed",
	)
	# Up-left mirrors to down-right, which keeps clear of the neck.
	var diagonal := Vector2(-1, -1).normalized()
	game._steer(diagonal)
	_check(
		game.snake.next_direction.is_equal_approx(-diagonal),
		"360° stick, swipe and mouse vectors are mirrored too",
	)
	_advance(game, DaiDaiHazards.REVERSE_MS + 1.0)
	_check(not hazards.is_reversed(game.player_one), "reverse lasts three seconds")
	game.snake.next_direction = Vector2.RIGHT
	game._steer(Vector2.UP)
	_check(game.snake.next_direction == Vector2.UP, "controls return to normal")


func _test_bomb_clears_skin(game: DaiDaiGame) -> void:
	var hazards := _fresh(game)
	var center := Vector2(8, 40)
	for offset in [Vector2(1, 0), Vector2(-1, -1), Vector2(0, 2), Vector2(0, 6)]:
		game.shed_skin.append(
			{"x": center.x + offset.x, "y": center.y + offset.y, "life": 600, "owner": 0},
		)
	hazards.spawn(DaiDaiHazards.Kind.BOMB, center)
	var bomb_node := hazards.hazards[0]["node"] as Node3D
	_check(
		bomb_node.get_node("Ring") is MeshInstance3D,
		"bombs show their blast radius from the moment they appear",
	)
	_advance(game, DaiDaiHazards.BOMB_FUSE_MS - 100.0)
	_check(hazards.count(DaiDaiHazards.Kind.BOMB) == 1, "the fuse is still burning")
	hazards._process(0.0)
	var label := bomb_node.get_node("Countdown") as Label3D
	_check(label.visible and label.text == "1", "the last seconds count down above the bomb")
	_advance(game, 200.0)
	_check(hazards.hazards.is_empty(), "the bomb explodes when the fuse runs out")
	_check(
		game.shed_skin.size() == 1 and float(game.shed_skin[0]["y"]) == center.y + 6,
		"the blast clears shed skin inside the radius only",
	)
	_check(game.lives == DaiDaiGame.START_LIVES and not game.game_over, "a distant blast is safe")


func _test_bomb_costs_a_life(game: DaiDaiGame) -> void:
	var hazards := _fresh(game)
	hazards.spawn(DaiDaiHazards.Kind.BOMB, HEAD + Vector2(0, 2))
	_advance(game, DaiDaiHazards.BOMB_FUSE_MS)
	_check(
		game.lives == DaiDaiGame.START_LIVES - 1 and not game.game_over and game.is_invincible(),
		"a blast at the head costs a life like any crash",
	)

	hazards = _fresh(game, DaiDaiGame.MODE_HARD)
	hazards.spawn(DaiDaiHazards.Kind.BOMB, HEAD + Vector2(2, 0))
	_advance(game, DaiDaiHazards.BOMB_FUSE_MS)
	_check(game.game_over, "a blast on the last life ends the run")

	hazards = _fresh(game, DaiDaiGame.MODE_DAIDAI)
	hazards.spawn(DaiDaiHazards.Kind.BOMB, HEAD)
	_advance(game, DaiDaiHazards.BOMB_FUSE_MS)
	_check(not game.game_over, "Daidai mode shrugs off blasts")

	hazards = _fresh(game)
	game.activate_god_mode()
	hazards.spawn(DaiDaiHazards.Kind.BOMB, HEAD)
	_advance(game, DaiDaiHazards.BOMB_FUSE_MS)
	_check(
		game.lives == DaiDaiGame.START_LIVES and not game.game_over,
		"god mode is immune to blasts",
	)


func _test_bomb_defuse(game: DaiDaiGame) -> void:
	var hazards := _fresh(game)
	hazards.spawn(DaiDaiHazards.Kind.BOMB, HEAD + Vector2.RIGHT)
	game._game_update()
	_check(
		hazards.hazards.is_empty() and game.score == DaiDaiHazards.BOMB_DEFUSE_POINTS,
		"eating a bomb defuses it for a bonus",
	)
	_advance(game, DaiDaiHazards.BOMB_FUSE_MS * 2.0)
	_check(game.lives == DaiDaiGame.START_LIVES, "a defused bomb never explodes")


## A fuse that runs out before a tick in the same frame goes off before the
## worm moves, however the frames split the time.
func _test_bomb_fuse_frame_split(game: DaiDaiGame) -> void:
	var outcomes: Array[String] = []
	for frames in [[200.0], [100.0, 100.0]]:
		var hazards := _fresh(game)
		# One step right carries the head out of the blast radius.
		hazards.spawn(DaiDaiHazards.Kind.BOMB, HEAD - Vector2(2.4, 0))
		game.game_clock_ms = DaiDaiHazards.BOMB_FUSE_MS - 100.0
		game.speed_ms = 200.0
		# The escape tick falls due at fuse + 50ms.
		game.game_accumulator_ms = 50.0
		for frame_ms in frames:
			game._process(frame_ms / 1000.0)
		outcomes.append("%d lives, head %s" % [game.lives, game.snake.cells[0]])
	_check(
		outcomes[0] == outcomes[1] and outcomes[0].begins_with(str(DaiDaiGame.START_LIVES - 1)),
		"a burned-out fuse beats a later tick in the same frame: %s" % [outcomes],
	)


## Hit immunity is judged at the moment of the blast, not at the frame's start.
func _test_immunity_expiry_frame_split(game: DaiDaiGame) -> void:
	for frames in [[200.0], [100.0, 100.0]]:
		var hazards := _fresh(game)
		hazards.spawn(DaiDaiHazards.Kind.BOMB, HEAD)
		game.game_clock_ms = DaiDaiHazards.BOMB_FUSE_MS - 100.0
		game.invincible_until_ms = DaiDaiHazards.BOMB_FUSE_MS - 20.0
		game.speed_ms = 1000.0
		for frame_ms in frames:
			game._process(frame_ms / 1000.0)
		_check(
			game.lives == DaiDaiGame.START_LIVES - 1,
			"immunity that ran out before the fuse does not help with frames %s" % [frames],
		)
		_check(
			is_equal_approx(
				game.invincible_until_ms,
				DaiDaiHazards.BOMB_FUSE_MS + DaiDaiGame.HIT_INVINCIBLE_MS,
			),
			"the blast's own immunity starts at the blast with frames %s" % [frames],
		)


## Ice that runs out mid-glide lets that move finish, then speeds up the next.
func _test_ice_thaw_frame_split(game: DaiDaiGame) -> void:
	for frames in [[250.0], [100.0, 150.0]]:
		var hazards := _fresh(game)
		game.game_clock_ms = 4900.0
		game.speed_ms = game.base_speed_ms * DaiDaiHazards.ICE_SLOWDOWN
		game.game_accumulator_ms = 100.0
		hazards.slow_until[0] = 5000.0
		for frame_ms in frames:
			game._process(frame_ms / 1000.0)
		_check(
			game.snake.cells[0].is_equal_approx(HEAD + Vector2.RIGHT)
			and is_equal_approx(game.game_accumulator_ms, 110.0)
			and game.speed_ms == game.base_speed_ms,
			"a thaw mid-glide takes effect on the next move with frames %s" % [frames],
		)


func _test_shell_blocks_blast(game: DaiDaiGame) -> void:
	var hazards := _fresh(game)
	game.upgrades.shell_ready = true
	hazards.spawn(DaiDaiHazards.Kind.BOMB, HEAD)
	_advance(game, DaiDaiHazards.BOMB_FUSE_MS)
	_check(
		game.lives == DaiDaiGame.START_LIVES
		and not game.upgrades.shell_ready
		and game.is_invincible(),
		"the hard shell absorbs a blast like any crash",
	)


func _test_time_attack_blast(game: DaiDaiGame) -> void:
	game.reset_game(false)
	game.set_timed_mode(true)
	var hazards := _fresh(game)
	_check(
		hazards.tuning() == DaiDaiHazards.TUNING[DaiDaiGame.MODE_NORMAL],
		"Time Attack always uses Normal hazard pacing",
	)
	var lives := game.lives
	hazards.spawn(DaiDaiHazards.Kind.BOMB, HEAD)
	game.game_clock_ms = DaiDaiHazards.BOMB_FUSE_MS
	var time_left := game.timed_mode.time_left_ms(game.game_clock_ms)
	hazards.advance()
	_check(
		is_equal_approx(
			game.timed_mode.time_left_ms(game.game_clock_ms),
			time_left - DaiDaiTimedMode.HIT_PENALTY_MS,
		)
		and game.lives == lives
		and not game.game_over,
		"a Time Attack blast costs time instead of a life",
	)
	game.reset_game(false)
	game.set_timed_mode(false)


func _test_daily_blast_ends_ghost(game: DaiDaiGame) -> void:
	game.set_daily_mode(true, DAY)
	var hazards := _fresh(game)
	hazards.spawn(DaiDaiHazards.Kind.BOMB, HEAD)
	game.game_clock_ms = DaiDaiHazards.BOMB_FUSE_MS - 100.0
	game.speed_ms = 1000.0
	game._process(0.2)
	_check(
		game.game_over and is_equal_approx(game.wave_death_ms, DaiDaiHazards.BOMB_FUSE_MS),
		"a daily blast ends the ghost's replay at the moment of the blast",
	)
	game.set_daily_mode(false)


## A shed's upgrade offer freezes the frame, but not behind a hazard deadline
## that already took effect in it.
func _test_offer_keeps_resolved_deadlines(game: DaiDaiGame) -> void:
	game.upgrades_enabled = true
	var hazards := _fresh(game)
	game.game_clock_ms = 4900.0
	hazards.reverse_until[0] = 5000.0
	hazards.spawn(DaiDaiHazards.Kind.POISON, HEAD + Vector2.RIGHT)
	game.growth_pending = game.shed_length - 5 - DaiDaiHazards.POISON_GROWTH
	game.speed_ms = 200.0
	# The shedding tick falls due at 5050ms.
	game.game_accumulator_ms = 50.0
	game._process(0.2)
	_check(game.upgrades.is_choosing(), "poison sheds and opens an upgrade offer")
	_check(
		hazards.reverse_until[0] == 0.0 and is_equal_approx(game.game_clock_ms, 5000.0),
		"the frozen clock stays at the resolved deadline: %s" % game.game_clock_ms,
	)
	game.upgrades_enabled = false
	game.reset_game(false)


## Beans and hazards are eaten in the order the head reaches them.
func _test_pickup_order(game: DaiDaiGame) -> void:
	var hazards := _fresh(game)
	game.combo_color = 0
	game.combo_count = DaiDaiRules.COMBO_THRESHOLD - 1
	hazards.spawn(DaiDaiHazards.Kind.ICE, HEAD + Vector2(0.5, 0))
	game.bean_spawner.add_bean(HEAD + Vector2.RIGHT, 0, false)
	game._game_update()
	_advance(game, 16.0)
	_check(
		game.boost_active and not hazards.is_slowed(game.player_one),
		"ice reached before a red combo bean is thawed by the speed-up",
	)

	hazards = _fresh(game)
	game.combo_color = 0
	game.combo_count = DaiDaiRules.COMBO_THRESHOLD - 1
	hazards.spawn(DaiDaiHazards.Kind.POISON, HEAD + Vector2(0.5, 0))
	game.bean_spawner.add_bean(HEAD + Vector2.RIGHT, 0, false)
	game._game_update()
	_check(
		not game.boost_active and game.combo_color == 0 and game.combo_count == 1,
		"poison reached before a red bean wipes the combo it would have finished",
	)


func _test_bomb_ring_mirrors(game: DaiDaiGame) -> void:
	var hazards := _fresh(game)
	var center := hazards.spawn(DaiDaiHazards.Kind.BOMB, Vector2(floorf(game.cols / 2.0), floorf(game.rows / 2.0)))
	var edge := hazards.spawn(DaiDaiHazards.Kind.BOMB, Vector2(0, floorf(game.rows / 2.0)))
	var corner := hazards.spawn(DaiDaiHazards.Kind.BOMB, Vector2(game.cols - 1, 0))
	_check(_ring_mirrors(center["node"]).is_empty(), "a bomb in mid-pond draws a single blast ring")
	var edge_node := edge["node"] as Node3D
	var edge_mirrors := _ring_mirrors(edge_node)
	var ring := edge_node.get_node("Ring") as MeshInstance3D
	_check(
		edge_mirrors.size() == 1
		and is_equal_approx((edge_node.position + edge_mirrors[0].position).x, float(game.cols))
		and edge_mirrors[0].material_override == ring.material_override,
		"a bomb on the left edge mirrors its pulsing ring across to the right edge",
	)
	var corner_node := corner["node"] as Node3D
	var reached: Array[Vector2] = []
	for mirror in _ring_mirrors(corner_node):
		var world := corner_node.position + mirror.position
		reached.append(Vector2(world.x, world.z))
	_check(
		reached.size() == 3
		and reached.has(Vector2(-1, 0))
		and reached.has(Vector2(game.cols - 1, game.rows))
		and reached.has(Vector2(-1, game.rows)),
		"a corner bomb mirrors its ring across both edges and the opposite corner",
	)


func _ring_mirrors(node: Node3D) -> Array[MeshInstance3D]:
	var mirrors: Array[MeshInstance3D] = []
	for child in node.get_children():
		if child.name.begins_with("RingMirror"):
			mirrors.append(child as MeshInstance3D)
	return mirrors


func _test_expiry(game: DaiDaiGame) -> void:
	var hazards := _fresh(game)
	hazards.spawn(DaiDaiHazards.Kind.POISON, Vector2(8, 40))
	var node := hazards.hazards[0]["node"] as Node3D
	_advance(game, DaiDaiHazards.LIFETIME_MS - DaiDaiHazards.BLINK_MS / 2.0)
	var blinks := 0
	for _i in range(30):
		hazards._process(0.0)
		if not (node.get_node("Body") as Node3D).visible:
			blinks += 1
		game.game_clock_ms += 40.0
	_check(blinks > 0, "hazards blink before they vanish")
	_advance(game, DaiDaiHazards.BLINK_MS)
	_check(hazards.hazards.is_empty(), "hazards vanish after a few seconds")


func _daily_spawns(game: DaiDaiGame) -> Array[String]:
	game.set_daily_mode(true, DAY)
	_fresh(game)
	var streams := [game.rng.state, game.bean_spawner.rng.state, game.sky_rng.state]
	var spawns: Array[String] = []
	for _i in range(500):
		_advance(game, 500.0)
		for hazard in game.hazards.hazards:
			if float(hazard["born_ms"]) == game.game_clock_ms:
				spawns.append("%d@%d,%d@%d" % [
					int(hazard["kind"]), int(hazard["x"]), int(hazard["y"]), int(game.game_clock_ms),
				])
	_check(
		streams == [game.rng.state, game.bean_spawner.rng.state, game.sky_rng.state],
		"daily hazards draw from their own stream, not the game, bean, or sky streams",
	)
	_check(not game.game_over, "daily hazards keep clear of an idle worm")
	return spawns


func _test_daily_streams(game: DaiDaiGame) -> void:
	var first := _daily_spawns(game)
	var second := _daily_spawns(game)
	_check(first.size() >= 5, "the daily run meets hazards as time passes (%d)" % first.size())
	_check(first == second, "daily hazards repeat exactly for the same day")
	game.set_daily_mode(false)


## The day's spawns land at the same times and places at any frame rate.
func _test_daily_spawns_ignore_frame_rate(game: DaiDaiGame) -> void:
	game.set_daily_mode(true, DAY)
	var runs: Array = []
	for frame_ms in [16.0, 50.0, 125.0]:
		var hazards := _fresh(game)
		game.god_mode = true
		var spawns: Array[String] = []
		var last_born := -1.0
		while game.game_clock_ms < 150000.0:
			game._process(frame_ms / 1000.0)
			for hazard in hazards.hazards:
				if float(hazard["born_ms"]) > last_born:
					last_born = float(hazard["born_ms"])
					spawns.append("%d@%d,%d@%.1f" % [
						int(hazard["kind"]), int(hazard["x"]), int(hazard["y"]), last_born,
					])
		runs.append(spawns)
	_check(runs[0].size() >= 4, "the daily run meets hazards (%d)" % runs[0].size())
	_check(
		runs[0] == runs[1] and runs[0] == runs[2],
		"daily spawns do not depend on the frame rate: %s" % [runs],
	)
	game.set_daily_mode(false)


func _test_versus_bomb(game: DaiDaiGame) -> void:
	game.set_versus(true)
	_check(game.versus, "versus is available for the hazard test")
	game.reset_game(true)
	game.hazards_enabled = true
	var p2_head := game.player_two.snake.cells[0]
	game.hazards.spawn(DaiDaiHazards.Kind.BOMB, p2_head + Vector2(0, 1))
	_advance(game, DaiDaiHazards.BOMB_FUSE_MS)
	_check(
		game.game_over and not game.player_two.alive and game.player_one.alive
		and game.round_wins == [1, 0],
		"a versus blast knocks out the worm caught in it",
	)

	for frames in [[250.0], [100.0, 150.0]]:
		game.reset_game(true)
		var worm := game.player_two
		var start := worm.snake.cells[0]
		game.game_clock_ms = 4900.0
		worm.speed_ms = worm.base_speed_ms * DaiDaiHazards.ICE_SLOWDOWN
		worm.accumulator_ms = 100.0
		game.hazards.slow_until[1] = 5000.0
		for frame_ms in frames:
			game._process(frame_ms / 1000.0)
		_check(
			worm.snake.cells[0].is_equal_approx(start + worm.snake.direction)
			and is_equal_approx(worm.accumulator_ms, 110.0)
			and worm.speed_ms == worm.base_speed_ms,
			"a versus thaw mid-glide takes effect on the next move with frames %s" % [frames],
		)

	game.reset_game(true)
	game.hazards.spawn(DaiDaiHazards.Kind.REVERSE, Vector2.ZERO)
	game.hazards.collect_along(game.player_two, Vector2.ZERO, Vector2.ZERO)
	_check(
		game.hazards.is_reversed(game.player_two)
		and not game.hazards.is_reversed(game.player_one),
		"hazard effects only hit the worm that ate them",
	)
	game.reset_game(false)
	game.set_versus(false)


func _test_translations() -> void:
	var file := FileAccess.open("res://assets/i18n.json", FileAccess.READ)
	var data: Dictionary = JSON.parse_string(file.get_as_text())
	for locale in data:
		for key in [
			"fx.poison", "fx.ice", "fx.iceBoost", "fx.reverse", "fx.reverseEnd",
			"fx.bomb", "fx.defuse", "fx.boom", "fx.boomEmpty",
		]:
			_check(
				String((data[locale] as Dictionary).get(key, "")).length() > 0,
				"%s has %s" % [locale, key],
			)
