extends SceneTree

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
	(game.audio as DaiDaiAudio).set_muted(true)
	game.set_mode(DaiDaiGame.MODE_NORMAL)
	# The headless window is 64x64; versus tests simulate a desktop screen.
	game.screen_size_override = Vector2(1280, 720)
	var snake := game.snake
	var spawner := game.bean_spawner

	_check(game.paused, "game starts paused")
	_check(not game.has_started, "initial run has not started")
	game._toggle_pause_from_gamepad()
	_check(not game.paused and game.has_started, "gamepad primary action starts the initial run")
	game.reset_game(false)
	var resize_generation_before_reset := game.resize_generation
	game.reset_game(false)
	_check(
		game.resize_generation == resize_generation_before_reset + 1,
		"manual reset invalidates pending resize callbacks",
	)
	game._spawn_delayed_falling_bean(0.01)
	game._spawn_delayed_specific_bean(Vector2i(1, 1), 0, 0.01)
	game.reset_game(false)
	await create_timer(0.03).timeout
	_check(
		game.effects.falling_beans.is_empty(),
		"reset cancels delayed meteor and sky-drop beans",
	)
	_check(snake.cells.size() == DaiDaiRules.START_LENGTH, "snake starts at length five")
	_check(spawner.beans.size() == spawner.target_count, "adaptive bean density is populated")
	for bean in spawner.beans:
		_check(
			not snake.has_cell(Vector2i(int(bean["x"]), int(bean["y"]))),
			"beans do not spawn on the snake",
		)

	var interpolation_start := snake.cells[0]
	snake.begin_step()
	snake.cells[0] += Vector2.RIGHT
	snake.sync_visuals()
	snake.interpolate_visuals(0.5)
	_check(
		is_equal_approx(snake.head_node.position.x, interpolation_start.x + 0.5),
		"worm motion interpolates smoothly between grid ticks",
	)
	snake.reset(game.cols, game.rows)

	snake.previous_cells = snake.cells.duplicate()
	snake.previous_cells[0] = Vector2(0, 0)
	snake.cells[0] = Vector2(game.cols - 1, 0)
	snake.sync_visuals()
	snake.interpolate_visuals(0.5)
	_check(
		is_equal_approx(snake.head_node.position.x, game.cols - 0.5),
		"worm interpolation follows the shortest wrapped step",
	)
	var has_wrapped_head_mirror := false
	for mirror in snake.head_wrap_mirrors:
		if mirror.visible and is_equal_approx(mirror.position.x, -0.5):
			has_wrapped_head_mirror = true
	_check(has_wrapped_head_mirror, "worm head is mirrored across the wrapped screen edge")
	var visible_head_mirror: Node3D = null
	for mirror in snake.head_wrap_mirrors:
		if mirror.visible:
			visible_head_mirror = mirror
			break
	snake._process(0.016)
	_check(
		visible_head_mirror != null
		and is_equal_approx(visible_head_mirror.position.y, snake.head_node.position.y),
		"wrapped head mirrors stay synchronized with bobbing animation",
	)
	game.set_paused(true)
	_check(not _has_visible_wrap_mirror(snake), "pausing hides in-progress wrap mirrors")
	game._process(0.016)
	_check(
		not _has_visible_wrap_mirror(snake),
		"paused processing does not recreate hidden wrap mirrors",
	)
	game.set_paused(false)
	_check(
		snake._wrap_offsets(Vector3.ZERO, DaiDaiSnake.BODY_RADIUS).size() == 3,
		"worm body creates horizontal, vertical, and diagonal corner mirrors",
	)
	snake.interpolate_visuals(1.0)
	_check(
		is_equal_approx(snake.head_node.position.x, game.cols - 1.0),
		"wrapped interpolation reaches the target cell",
	)
	_check(
		not _has_visible_wrap_mirror(snake),
		"wrapped mirrors hide after reaching the target cell",
	)
	snake.reset(game.cols, game.rows)

	snake.previous_cells = [
		Vector2(0, 3),
		Vector2(0, 4),
		Vector2(0, 5),
		Vector2(0, 6),
		Vector2(0, 7),
	]
	snake.cells = snake.previous_cells.duplicate()
	snake.sync_visuals()
	snake.interpolate_visuals(0.5)
	var stable_edge_has_mirror := false
	for mirror in snake.head_wrap_mirrors:
		stable_edge_has_mirror = stable_edge_has_mirror or mirror.visible
	for mirrors in snake.body_wrap_mirrors:
		for mirror in mirrors:
			stable_edge_has_mirror = stable_edge_has_mirror or mirror.visible
	_check(
		not stable_edge_has_mirror,
		"a worm resting along an edge is not duplicated on the opposite edge",
	)
	snake.reset(game.cols, game.rows)

	var target := DaiDaiRules.wrap_position(snake.cells[0] + snake.direction, game.cols, game.rows)
	while spawner.has_cell(target):
		spawner.remove_at(spawner.index_at(target))
	var count_before := spawner.beans.size()
	spawner.add_bean(target, 0, false)
	game._game_update()
	_check(game.score == 5, "regular beans score five points")
	_check(snake.cells.size() == DaiDaiRules.START_LENGTH + 1, "bean pickup grows by one")
	_check(snake.eaten_colors == [0], "eaten color appears directly behind the head")
	_check(spawner.beans.size() == count_before + 1, "eaten bean is replaced")

	for _i in range(4):
		game._eat_bean({"x": 0, "y": 0, "color": 0})
	_check(game.boost_active, "five equal colors trigger magic")
	_check(game.boost_multiplier == 2, "first red combo doubles score")
	_check(game.speed_ms == 100.0, "red combo accelerates the game")
	var boosted_score := game.score
	game._eat_bean({"x": 0, "y": 0, "color": 1})
	_check(game.score - boosted_score == 10, "boost doubles bean score")
	game.trigger_magic(0)
	_check(game.boost_multiplier == 4, "retriggering red magic stacks the multiplier")
	game.game_clock_ms = game.boost_deadline_ms
	game._game_update()
	_check(not game.boost_active, "boost expires on the game clock")

	game.reset_game(false)
	game.set_process(false)
	game.is_raining = true
	game._eat_bean({"x": 0, "y": 0, "color": 1})
	_check(game.score == 15, "rain adds ten points before multipliers")

	game.reset_game(false)
	game.set_process(false)
	game.discovered_recipes.clear()
	for color_index in [0, 3, 0, 3]:
		game._eat_bean({"x": 0, "y": 0, "color": color_index})
	_check(game.color_history == [0, 3, 0, 3], "eaten colors are queued for sequences")
	game._eat_bean({"x": 0, "y": 0, "color": 0})
	_check(
		game.boost_active
		and is_equal_approx(
			game.boost_deadline_ms - game.game_clock_ms, game.BOOST_DURATION_MS * 0.5,
		),
		"duet fires red magic at half duration",
	)
	_check(
		game.golden_projectiles.size() == 1
		and int(game.golden_projectiles[0]["life"]) == 60,
		"duet also fires the second color's magic at half range",
	)
	_check(
		game.color_history.is_empty() and game.combo_count == 0,
		"a sequence combo consumes the history and same-color counter",
	)
	_check(game.discovered_recipes == ["duet:0-3"], "a new recipe is discovered")
	game._eat_bean({"x": 0, "y": 0, "color": 3})
	_check(
		game.color_history == [3] and game.discovered_recipes.size() == 1,
		"beans from a finished sequence are not reused",
	)

	game.reset_game(false)
	game.set_process(false)
	for color_index in [3, 3, 3, 3]:
		game._eat_bean({"x": 0, "y": 0, "color": color_index})
	var projectiles_before := game.golden_projectiles.size()
	game._eat_bean({"x": 0, "y": 0, "color": 3})
	_check(
		game.golden_projectiles.size() == projectiles_before + 1
		and game.color_history.is_empty(),
		"five of a kind still fires full magic and clears the sequence",
	)

	game.reset_game(false)
	game.set_process(false)
	game.discovered_recipes.clear()
	for color_index in [4, 4, 4, 2]:
		game._eat_bean({"x": 0, "y": 0, "color": color_index})
	var mix_score := game.score
	game._eat_bean({"x": 0, "y": 0, "color": 2})
	_check(
		game.score - mix_score == 5 + DaiDaiRules.MIX_BONUS,
		"three plus two adds its bonus",
	)
	_check(not game.is_raining and game.discovered_recipes == ["mix:4-2"], "mix fires only A")

	game.reset_game(false)
	game.set_process(false)
	for color_index in [4, 4, 4, 2]:
		game._eat_bean({"x": 0, "y": 0, "color": color_index})
	snake.cells.clear()
	for x in range(20):
		snake.cells.append(Vector2(x, 2))
	game._eat_bean({"x": 0, "y": 0, "color": 2})
	_check(snake.cells.size() == 15, "a purple mix shrinks the snake by a quarter")
	await _test_half_strength_magic(game)
	_test_recipes_persist(game)

	game.reset_game(false)
	game.set_process(false)
	game.discovered_recipes.clear()
	var regular_beans := spawner.beans.size()
	for color_index in [4, 3, 2, 1]:
		game._eat_bean({"x": 0, "y": 0, "color": color_index})
	game._eat_bean({"x": 0, "y": 0, "color": 0})
	_check(game.score == 50, "rainbow doubles the five sequence beans' score")
	_check(
		spawner.beans.is_empty() and game.gold_beans.size() == regular_beans,
		"rainbow turns every bean gold",
	)
	game.game_clock_ms += DaiDaiRules.RAINBOW_DURATION_MS
	game._game_update()
	_check(
		game.gold_beans.is_empty() and spawner.beans.size() == regular_beans,
		"rainbow gold beans revert after ten seconds",
	)

	game.reset_game(false)
	game.set_process(false)
	var rainbow_target := DaiDaiRules.wrap_position(
		snake.cells[0] + snake.direction, game.cols, game.rows,
	)
	while spawner.has_cell(rainbow_target):
		spawner.remove_at(spawner.index_at(rainbow_target))
	game.gold_beans = [
		{
			"x": rainbow_target.x,
			"y": rainbow_target.y,
			"life": game.GOLD_LIFE,
			"expires_ms": game.game_clock_ms,
			"revert_color": 2,
		},
	]
	game._game_update()
	_check(
		game.score == 5 and game.color_history == [2] and game.gold_beans.is_empty(),
		"an expired rainbow gold bean is eaten as its original color",
	)
	_check(
		game.hud.recipe_book_text(game.discovered_recipes).contains("🌈")
		and game.hud.recipe_book_text([] as Array[String]).contains("???"),
		"recipe book reveals only discovered recipes",
	)

	game.reset_game(false)
	game.set_process(false)
	snake.cells.clear()
	for x in range(24):
		snake.cells.append(Vector2(x, 2))
	snake.eaten_colors.clear()
	game._eat_bean({"x": 0, "y": 0, "color": 2})
	_check(snake.cells.size() == DaiDaiRules.START_LENGTH, "length 25 sheds back to five")
	_check(game.shed_skin.size() == 19, "shed segments become collision cells")
	_check(game.growth_pending == 1, "shed preserves the current tick's tail")

	game.reset_game(false)
	game.set_process(false)
	game.shed_skin = [
		{"x": 1, "y": 1, "life": 100},
		{"x": 2, "y": 1, "life": 100},
		{"x": 3, "y": 1, "life": 100},
	]
	game.trigger_magic(2)
	_check(game.shed_skin.is_empty(), "green magic recovers available skin")
	_check(game.effects.falling_beans.size() == 3, "green magic returns skin as falling beans")

	game.reset_game(false)
	game.set_process(false)
	game.shed_skin = [
		{"x": 0, "y": 0, "life": 1},
		{"x": 0, "y": 1, "life": 1},
		{"x": 0, "y": 2, "life": 1},
	]
	for _i in range(10):
		game._game_update()
	_check(game.shed_skin.size() == 3, "shed skin persists across game ticks")
	_check(
		game.shed_skin.all(func(skin: Dictionary) -> bool: return int(skin["life"]) == 1),
		"permanent shed skin is not decremented",
	)

	game.reset_game(false)
	game.set_process(false)
	snake.cells = [
		Vector2(5, 5),
		Vector2(6, 5),
		Vector2(6, 6),
		Vector2(5, 6),
		Vector2(4, 6),
	]
	snake.direction = Vector2.RIGHT
	snake.next_direction = snake.direction
	game.lives = 1
	game._game_update()
	_check(game.game_over, "moving into the body ends the game")

	game.reset_game(false)
	game.set_process(false)
	_check(game.lives == DaiDaiGame.START_LIVES, "reset restores starting lives")
	snake.cells = [
		Vector2(5, 5),
		Vector2(6, 5),
		Vector2(6, 6),
		Vector2(5, 6),
		Vector2(4, 6),
	]
	snake.direction = Vector2.RIGHT
	snake.next_direction = snake.direction
	game._game_update()
	_check(not game.game_over, "a hit with spare lives does not end the game")
	_check(game.lives == DaiDaiGame.START_LIVES - 1, "a hit costs one life")
	_check(game.is_invincible(), "a hit grants temporary invincibility")
	game.game_clock_ms = DaiDaiGame.HIT_BLINK_MS
	game._process(0.0)
	_check(game.paused and snake.visible, "the snake stays visible while paused mid-blink")
	var lives_after_hit := game.lives
	snake.cells = [
		snake.cells[0],
		snake.cells[0] + Vector2.RIGHT,
		snake.cells[0] + Vector2(1, 1),
		snake.cells[0] + Vector2(0, 1),
		snake.cells[0] + Vector2(-1, 1),
	]
	snake.direction = Vector2.RIGHT
	snake.next_direction = snake.direction
	game._game_update()
	_check(game.lives == lives_after_hit, "invincibility passes through the body for free")
	game.game_clock_ms = game.invincible_until_ms
	_check(not game.is_invincible(), "invincibility expires")
	snake.cells = [
		snake.cells[0],
		snake.cells[0] + Vector2.RIGHT,
		snake.cells[0] + Vector2(1, 1),
		snake.cells[0] + Vector2(0, 1),
		snake.cells[0] + Vector2(-1, 1),
	]
	snake.direction = Vector2.RIGHT
	snake.next_direction = snake.direction
	game._game_update()
	_check(game.lives == lives_after_hit - 1, "hits after invincibility cost a life again")

	game.reset_game(false)
	game.set_process(false)
	while not spawner.beans.is_empty():
		spawner.remove_at(0)
	game.lives = 1
	_check(game.spawn_mushroom(), "a 1UP mushroom spawns on a free cell")
	_check(not game.spawn_mushroom(), "only one mushroom is on the board at a time")
	game.mushrooms[0]["x"] = snake.cells[0].x + snake.direction.x
	game.mushrooms[0]["y"] = snake.cells[0].y + snake.direction.y
	game._game_update()
	_check(game.mushrooms.is_empty(), "eating the mushroom removes it")
	_check(game.lives == 2, "the mushroom grants an extra life")
	game.lives = DaiDaiGame.MAX_LIVES
	var score_before_full := game.score
	game.spawn_mushroom()
	game.mushrooms[0]["x"] = snake.cells[0].x + snake.direction.x
	game.mushrooms[0]["y"] = snake.cells[0].y + snake.direction.y
	game._game_update()
	_check(game.lives == DaiDaiGame.MAX_LIVES, "lives are capped")
	_check(
		game.score == score_before_full + DaiDaiGame.MUSHROOM_FULL_LIVES_SCORE,
		"a mushroom at full lives awards bonus score",
	)
	game.spawn_mushroom()
	game.mushrooms[0]["life"] = 1
	game.mushrooms[0]["x"] = snake.cells[0].x - snake.direction.x * 3.0
	game.mushrooms[0]["y"] = snake.cells[0].y + 5.0
	game._game_update()
	_check(game.mushrooms.is_empty(), "uncollected mushrooms expire")
	game.reset_game(false)
	game.set_process(false)
	game.beans_eaten = DaiDaiGame.MUSHROOM_EVERY_BEANS - 1
	game._eat_bean({"x": 0.0, "y": 0.0, "color": 0})
	_check(game.mushrooms.size() == 1, "eating enough beans spawns a 1UP mushroom")

	game.set_mode(DaiDaiGame.MODE_HARD)
	game.set_process(false)
	_check(game.lives == 1, "hard mode starts with one life")
	_check(not game.spawn_mushroom(), "hard mode never spawns 1UP mushrooms")
	snake.cells = [
		Vector2(5, 5),
		Vector2(6, 5),
		Vector2(6, 6),
		Vector2(5, 6),
		Vector2(4, 6),
	]
	snake.direction = Vector2.RIGHT
	snake.next_direction = snake.direction
	game._game_update()
	_check(game.game_over, "hard mode ends on the first hit")
	game.cycle_mode()
	_check(game.mode == DaiDaiGame.MODE_DAIDAI, "mode can be cycled after game over")
	game.set_process(false)
	_check(not game.game_over and not game.has_started, "switching mode starts a fresh run")
	game.set_paused(false)
	for _i in range(3):
		snake.cells = [
			snake.cells[0],
			snake.cells[0] + Vector2.RIGHT,
			snake.cells[0] + Vector2(1, 1),
			snake.cells[0] + Vector2(0, 1),
			snake.cells[0] + Vector2(-1, 1),
		]
		snake.direction = Vector2.RIGHT
		snake.next_direction = snake.direction
		game.game_clock_ms = game.invincible_until_ms
		game._game_update()
	_check(not game.game_over, "daidai mode never runs out of lives")
	game.cycle_mode()
	_check(game.mode == DaiDaiGame.MODE_DAIDAI, "mode is locked while playing")
	game.score = game.hi_score + 50
	game.set_paused(true)
	_check(game.hi_score == game.score, "pausing records a new daidai high score")
	game.cycle_mode()
	_check(game.mode == DaiDaiGame.MODE_NORMAL, "pausing allows switching mode mid-run")
	_check(not game.has_started and game.paused, "switching mid-run returns to the start screen")
	game.set_process(false)
	_check(game.lives == DaiDaiGame.START_LIVES, "normal mode starts with three lives")
	_test_mode_records_are_isolated(game)
	_test_leaderboard_best_excludes_god_mode(game)

	game.reset_game(false)
	game.set_process(false)
	game.god_mode = true
	snake.cells = [
		Vector2(5, 5),
		Vector2(6, 5),
		Vector2(6, 6),
		Vector2(5, 6),
		Vector2(4, 6),
	]
	snake.direction = Vector2.RIGHT
	snake.next_direction = snake.direction
	game._game_update()
	_check(not game.game_over, "god mode bypasses self collision")

	game.reset_game(false)
	game.set_process(false)
	var skin_target := DaiDaiRules.wrap_position(
		snake.cells[0] + snake.direction,
		game.cols,
		game.rows,
	)
	game.shed_skin = [{"x": skin_target.x, "y": skin_target.y, "life": 100}]
	game.lives = 1
	game._game_update()
	_check(game.game_over, "moving into shed skin ends the game")

	game.reset_game(false)
	game.set_process(false)
	game.set_paused(false)
	skin_target = DaiDaiRules.wrap_position(snake.cells[0] + snake.direction, game.cols, game.rows)
	game.shed_skin = [{"x": skin_target.x, "y": skin_target.y, "life": 100}]
	game.lives = 1
	game._spawn_projectile(game.player_one)
	game.player_one.accumulator_ms = game.player_one.speed_ms
	game.projectile_accumulator = DaiDaiGame.PROJECTILE_STEP_SECONDS
	game._process(0.001)
	_check(game.game_over, "a frame's movement tick can end the run")
	_check(
		int(game.golden_projectiles[0]["life"]) == 120
		and game.shed_skin.size() == 1
		and game.gold_beans.is_empty(),
		"lasers stop on the frame a movement tick ends the run",
	)

	game.reset_game(false)
	game.set_process(false)
	var gold_target := DaiDaiRules.wrap_position(
		snake.cells[0] + snake.direction,
		game.cols,
		game.rows,
	)
	while spawner.has_cell(gold_target):
		spawner.remove_at(spawner.index_at(gold_target))
	game.gold_beans = [{"x": gold_target.x, "y": gold_target.y, "life": 300}]
	var length_before_gold := snake.cells.size()
	game._game_update()
	_check(game.score == 30, "gold beans score thirty points")
	_check(snake.cells.size() == length_before_gold, "gold beans do not grow the snake")

	game.reset_game(false)
	game.set_process(false)
	var projectile_target := DaiDaiRules.wrap_position(
		snake.cells[0] + snake.direction,
		game.cols,
		game.rows,
	)
	while spawner.has_cell(projectile_target):
		spawner.remove_at(spawner.index_at(projectile_target))
	spawner.add_bean(projectile_target, 3, false)
	game.trigger_magic(3)
	var paused_projectile_x := float(game.golden_projectiles[0]["x"])
	game._process(0.1)
	_check(
		is_equal_approx(float(game.golden_projectiles[0]["x"]), paused_projectile_x),
		"orange projectiles do not advance while paused",
	)
	game.set_paused(false)
	game._update_projectiles()
	_check(game.gold_beans.size() == 1, "orange projectile converts a bean to gold")

	snake.cells.resize(10)
	game.trigger_magic(4)
	_check(snake.cells.size() == 5, "purple magic halves the current length")
	snake.cells.resize(4)
	game.trigger_magic(4)
	_check(snake.cells.size() == 3, "purple magic never shrinks below three")

	game.reset_game(false)
	game.set_process(false)
	if OS.is_debug_build():
		_check(game._try_debug_cheat(KEY_1), "debug key 1 is accepted")
		_check(game.boost_active, "debug key 1 triggers red magic")
		game.reset_game(false)
		_check(game._try_debug_cheat(KEY_6), "debug key 6 is accepted")
		_check(game.growth_pending == 1, "debug key 6 queues one growth unit")
		_check(not game._try_debug_cheat(KEY_MINUS), "unmapped debug keys pass through")
		game.reset_game(false)
		var creatures_before := game.creatures.creatures.size()
		_check(game._try_debug_cheat(KEY_8), "debug key 8 is accepted")
		_check(
			game.boost_active and game.creatures.creatures.size() == creatures_before,
			"debug key 8 fires the duet without summoning a creature",
		)
		game.reset_game(false)
		_check(game._try_debug_cheat(KEY_1, true), "shift+1 debug key is accepted")
		_check(
			not game.boost_active
			and game.creatures.count(DaiDaiPondCreatures.Kind.FISH) == 1,
			"shift+1 summons a fish instead of red magic",
		)
		game.reset_game(false)
		var web_shift_one := InputEventKey.new()
		web_shift_one.pressed = true
		web_shift_one.shift_pressed = true
		web_shift_one.keycode = KEY_EXCLAM
		web_shift_one.physical_keycode = KEY_1
		game._unhandled_input(web_shift_one)
		_check(
			game.creatures.count(DaiDaiPondCreatures.Kind.FISH) == 1,
			"web-style shift+1 (reported as !) still summons a fish",
		)
		game.reset_game(false)
		_check(game._try_debug_cheat(KEY_3), "debug key 3 is accepted")
		_check(
			game.effects.falling_beans.size() == 5,
			"debug key 3 seeds visible skin conversion when no skin exists",
		)

	_test_analog_movement(game)
	await _test_mouse_movement(game)
	_test_multiple_pickups(game)
	_test_sequence_pickup_edge_cases(game)
	_test_rainbow_pickup_edge_cases(game)
	_test_versus(game)
	_test_versus_with_main_features(game)
	_test_versus_input_devices(game)
	_test_versus_gamepad_claims(game)

	main.free()
	packed_scene = null
	await process_frame
	if failures.is_empty():
		print("Godot gameplay parity test passed")
		quit()
	else:
		for failure in failures:
			push_error(failure)
		quit(1)


func _test_mouse_movement(game: DaiDaiGame) -> void:
	var original_size := root.size
	root.size = Vector2i(1280, 720)
	await process_frame
	game.reset_game(false)
	var snake := game.snake
	var camera := game.get_node("Camera3D") as Camera3D
	var head := snake.head_node.global_position
	var heading := Vector2(0.8, 0.3).normalized()
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	for offset in [0.0, DaiDaiSnake.HEAD_RADIUS * 0.25]:
		game.reset_game(false)
		head = snake.head_node.global_position
		click.position = camera.unproject_position(head + Vector3(0, 0, offset))
		game._unhandled_input(click)
		_check(
			not game.paused and game.has_started and game.mouse_steering,
			"initial click inside the mouse deadzone starts play",
		)
		_check(snake.next_direction == Vector2.RIGHT, "deadzone click preserves the heading")

	for run_immediately in [false, true]:
		for action in ["snake_left", "snake_up"]:
			game.reset_game(run_immediately)
			head = snake.head_node.global_position
			click.position = camera.unproject_position(head + Vector3(0, 0, 8))
			Input.action_press(action, 0.8)
			game._unhandled_input(click)
			var expected := Vector2.RIGHT if action == "snake_left" else Vector2.UP
			_check(
				not game.paused and snake.next_direction == expected,
				"initial mouse press respects held input priority, including blocked reversals",
			)
			game._poll_direction()
			Input.action_release(action)
			_check(
				snake.next_direction == expected,
				"held input leaves no mouse-selected turn after polling",
			)

	game.reset_game(false)
	head = snake.head_node.global_position
	click.position = camera.unproject_position(head + Vector3(8, 0, 3))

	click.device = InputEvent.DEVICE_ID_EMULATION
	game._unhandled_input(click)
	_check(game.paused and not game.mouse_steering, "touch-emulated mouse cannot start steering")
	click.device = 0
	click.button_index = MOUSE_BUTTON_RIGHT
	game._unhandled_input(click)
	_check(game.paused and not game.mouse_steering, "right click does not start mouse steering")
	click.button_index = MOUSE_BUTTON_LEFT
	game.get_viewport().push_input(click, true)
	_check(not game.paused and game.mouse_steering, "left mouse starts the initial run")
	_check(
		snake.next_direction.is_equal_approx(heading),
		"mouse projection preserves the exact pond-space angle",
	)

	var motion := InputEventMouseMotion.new()
	motion.button_mask = MOUSE_BUTTON_MASK_LEFT
	motion.position = camera.unproject_position(head + Vector3(3, 0, -8))
	game._input(motion)
	game._poll_direction()
	var moved_heading := Vector2(3, -8).normalized()
	_check(snake.next_direction.is_equal_approx(moved_heading), "held mouse follows cursor motion")
	snake.head_node.position += Vector3(1, 0, 0)
	game._poll_direction()
	_check(
		snake.next_direction.is_equal_approx(Vector2(2, -8).normalized()),
		"held stationary cursor updates steering as the worm moves",
	)
	snake.head_node.position -= Vector3(1, 0, 0)

	Input.action_press("snake_down")
	game._poll_direction()
	Input.action_release("snake_down")
	_check(snake.next_direction == Vector2.DOWN, "keyboard direction takes priority over mouse")
	motion.position = camera.unproject_position(head - Vector3(8, 0, 0))
	game._input(motion)
	game._poll_direction()
	_check(snake.next_direction == Vector2.DOWN, "mouse cannot reverse the actual heading")
	motion.position = camera.unproject_position(head)
	game._input(motion)
	game._poll_direction()
	_check(snake.next_direction == Vector2.DOWN, "cursor on the head keeps the current heading")

	click.pressed = false
	game.get_viewport().push_input(click, true)
	motion.position = camera.unproject_position(head + Vector3(3, 0, -8))
	game._input(motion)
	game._poll_direction()
	_check(not game.mouse_steering, "mouse release ends steering even before GUI handling")
	_check(snake.next_direction == Vector2.DOWN, "released mouse keeps the last heading")
	click.pressed = true
	game._unhandled_input(click)
	motion.button_mask = 0
	game._input(motion)
	_check(not game.mouse_steering, "motion without the held button clears stale mouse steering")

	game._unhandled_input(click)
	game.set_paused(true)
	game._unhandled_input(click)
	_check(game.paused and not game.mouse_steering, "mouse cannot resume a mid-game pause")
	game.set_paused(false)
	game._unhandled_input(click)
	game._set_application_focus(false)
	game._set_application_focus(true)
	_check(game.paused and not game.mouse_steering, "focus loss clears held mouse steering")
	game.set_paused(false)
	game._unhandled_input(click)
	game.reset_game(false)
	game._poll_direction()
	_check(game.paused and not game.mouse_steering, "restart clears held mouse steering")
	game.game_over = true
	game._unhandled_input(click)
	game._poll_direction()
	_check(game.paused and not game.mouse_steering, "mouse cannot start a game-over run")
	game.reset_game(false)
	click.position = game.hud.mute_button.get_global_rect().get_center() * game.hud.ui_scale
	game.get_viewport().push_input(click, true)
	_check(game.paused and not game.mouse_steering, "clicking HUD controls does not steer or start")
	click.pressed = false
	game.get_viewport().push_input(click, true)
	game.audio.set_muted(true)
	root.size = original_size
	await process_frame
	game.reset_game(false)


func _test_mode_records_are_isolated(game: DaiDaiGame) -> void:
	var settings_path := "user://test_mode_records.cfg"
	var absolute_path := ProjectSettings.globalize_path(settings_path)
	var previous_path := game.settings_path
	DirAccess.remove_absolute(absolute_path)
	var records := ConfigFile.new()
	records.set_value("game", "hi_score", 100)
	records.set_value("game", "hi_score_hard", 200)
	records.set_value("game", "hi_score_daidai", 300)
	records.save(settings_path)
	game.settings_path = settings_path

	game.set_mode(DaiDaiGame.MODE_DAIDAI)
	game.set_process(false)
	_check(game.hi_score == 300, "daidai mode loads its own record")
	game.set_paused(false)
	game.set_paused(true)
	# Raise the score after pausing so the record is saved by the mode switch itself.
	game.score = 450
	game.cycle_mode()
	game.set_process(false)
	_check(game.mode == DaiDaiGame.MODE_NORMAL, "paused daidai run cycles to normal mode")
	_check(game.hi_score == 100, "normal mode loads its own record after switching")
	var saved := ConfigFile.new()
	saved.load(settings_path)
	_check(
		int(saved.get_value("game", "hi_score_daidai", 0)) == 450,
		"switching mode saves the outgoing daidai record",
	)
	_check(int(saved.get_value("game", "hi_score", 0)) == 100, "switching mode keeps the normal record")
	_check(int(saved.get_value("game", "hi_score_hard", 0)) == 200, "switching mode keeps the hard record")
	_check(str(saved.get_value("game", "mode", "")) == DaiDaiGame.MODE_NORMAL, "switching mode saves the mode")
	_check(
		not saved.has_section_key("game", DaiDaiGame.LEADERBOARD_BEST_KEY),
		"switching from daidai to normal does not save the leaderboard best",
	)
	game.cycle_mode()
	game.set_process(false)
	_check(game.hi_score == 200, "hard mode loads its own record")
	game.set_paused(false)
	game.set_paused(true)
	game.score = 650
	game.set_mode(DaiDaiGame.MODE_NORMAL)
	game.set_process(false)
	saved.load(settings_path)
	_check(
		int(saved.get_value("game", "hi_score_hard", 0)) == 650
		and int(saved.get_value("game", "hi_score", 0)) == 100
		and not saved.has_section_key("game", DaiDaiGame.LEADERBOARD_BEST_KEY),
		"switching from hard to normal saves only the hard record",
	)

	game.settings_path = previous_path
	DirAccess.remove_absolute(absolute_path)
	game.set_mode(DaiDaiGame.MODE_NORMAL)
	game.set_process(false)


func _test_leaderboard_best_excludes_god_mode(game: DaiDaiGame) -> void:
	var settings_path := "user://test_leaderboard_best.cfg"
	var absolute_path := ProjectSettings.globalize_path(settings_path)
	var previous_path := game.settings_path
	DirAccess.remove_absolute(absolute_path)
	var records := ConfigFile.new()
	records.set_value("game", "hi_score", 500)
	records.save(settings_path)
	game.settings_path = settings_path
	game.set_mode(DaiDaiGame.MODE_NORMAL)
	game.set_process(false)

	game.god_mode = true
	game.score = 900
	game.set_paused(false)
	game.set_paused(true)
	var saved := ConfigFile.new()
	saved.load(settings_path)
	_check(
		int(saved.get_value("game", "hi_score", 0)) == 900
		and not saved.has_section_key("game", DaiDaiGame.LEADERBOARD_BEST_KEY),
		"a god-mode run saves hi_score but not the leaderboard best",
	)
	_check(
		game._load_saved_score(DaiDaiGame.LEADERBOARD_BEST_KEY) == 0,
		"the leaderboard best is not backfilled from the legacy hi_score",
	)

	game.reset_game(false)
	game.set_process(false)
	_check(not game.god_mode, "reset clears god mode")
	game.score = 300
	game.set_paused(false)
	game.set_paused(true)
	saved.load(settings_path)
	_check(
		int(saved.get_value("game", DaiDaiGame.LEADERBOARD_BEST_KEY, 0)) == 300
		and int(saved.get_value("game", "hi_score", 0)) == 900,
		"an eligible run updates the leaderboard best independently of hi_score",
	)

	game.settings_path = previous_path
	DirAccess.remove_absolute(absolute_path)
	game.reset_game(false)
	game.set_process(false)


func _test_half_strength_magic(game: DaiDaiGame) -> void:
	var snake := game.snake
	game.reset_game(false)
	game.set_process(false)
	game.trigger_magic(1, DaiDaiRules.SEQUENCE_STRENGTH, false)
	_check(game.rain_waves_remaining == 3, "half-strength blue magic rains three waves")
	game.trigger_magic(1)
	_check(game.rain_waves_remaining == 5, "full-strength blue magic rains five waves")

	game.reset_game(false)
	game.set_process(false)
	for x in range(5):
		game.shed_skin.append({"x": x, "y": 1, "life": 100})
	var falling_before := game.effects.falling_beans.size()
	game.trigger_magic(2, DaiDaiRules.SEQUENCE_STRENGTH, false)
	_check(
		game.shed_skin.size() == 2
		and game.effects.falling_beans.size() == falling_before + 3,
		"half-strength green magic recovers only three skins",
	)

	game.reset_game(false)
	game.set_process(false)
	snake.cells.clear()
	for x in range(20):
		snake.cells.append(Vector2(x, 2))
	game.trigger_magic(4, DaiDaiRules.SEQUENCE_STRENGTH, false)
	_check(snake.cells.size() == 15, "half-strength purple magic shrinks by a quarter")

	game.reset_game(false)
	game.set_process(false)
	# Let the cancelled rain coroutines, rain visuals and blue audio timers finish
	# before the scene is freed so no SceneTreeTimer leaks at exit.
	Engine.time_scale = 20.0
	await create_timer(8.0).timeout
	Engine.time_scale = 1.0


func _test_recipes_persist(game: DaiDaiGame) -> void:
	var settings_path := "user://test_recipe_book.cfg"
	var absolute_path := ProjectSettings.globalize_path(settings_path)
	var previous_path := game.settings_path
	var previous_recipes := game.discovered_recipes.duplicate()
	DirAccess.remove_absolute(absolute_path)
	var records := ConfigFile.new()
	records.set_value("game", "hi_score", 123)
	records.set_value("game", "mode", DaiDaiGame.MODE_HARD)
	records.set_value("recipes", "discovered", ["duet:0-3"])
	records.save(settings_path)
	game.settings_path = settings_path

	game.discovered_recipes = game._load_recipes()
	_check(game.discovered_recipes == ["duet:0-3"], "saved recipes are loaded")
	_check(game._discover_recipe("mix:4-2"), "a new recipe is discovered from a saved book")
	_check(not game._discover_recipe("duet:0-3"), "a saved recipe is not rediscovered")
	_check(
		game._load_recipes() == ["duet:0-3", "mix:4-2"],
		"discovered recipes survive a reload",
	)
	var saved := ConfigFile.new()
	saved.load(settings_path)
	_check(int(saved.get_value("game", "hi_score", 0)) == 123, "saving recipes keeps the high score")
	_check(
		str(saved.get_value("game", "mode", "")) == DaiDaiGame.MODE_HARD,
		"saving recipes keeps the saved mode",
	)

	game.settings_path = previous_path
	DirAccess.remove_absolute(absolute_path)
	_check(
		previous_path == DaiDaiGame.DEFAULT_SETTINGS_PATH,
		"tests start with the default settings path",
	)
	var default_exists := FileAccess.file_exists(previous_path)
	var default_contents := (
		FileAccess.get_file_as_string(previous_path) if default_exists else ""
	)
	_check(game._discover_recipe("duet:1-4"), "recipes are still discovered in test mode")
	_check(
		FileAccess.file_exists(previous_path) == default_exists
		and (
			not default_exists
			or FileAccess.get_file_as_string(previous_path) == default_contents
		),
		"test mode never writes recipes to the default settings file",
	)
	game.discovered_recipes = previous_recipes


func _test_analog_movement(game: DaiDaiGame) -> void:
	game.reset_game(false)
	var snake := game.snake
	var spawner := game.bean_spawner
	Input.action_press("snake_right", 0.1)
	Input.action_press("snake_down", 0.1)
	game._poll_direction()
	_check(game.paused, "stick drift inside the radial deadzone does not start play")
	Input.action_press("snake_right", 0.8)
	Input.action_press("snake_down", 0.3)
	game._poll_direction()
	var heading := Vector2(0.8, 0.3).normalized()
	_check(not game.paused, "analog stick starts the initial run")
	_check(snake.next_direction.is_equal_approx(heading), "stick keeps its exact analog angle")
	Input.action_release("snake_right")
	Input.action_release("snake_down")
	game._poll_direction()
	_check(snake.next_direction.is_equal_approx(heading), "releasing the stick keeps the heading")

	var stick := InputEventJoypadMotion.new()
	stick.axis = JOY_AXIS_LEFT_X
	stick.axis_value = 0.8
	Input.parse_input_event(stick)
	stick = InputEventJoypadMotion.new()
	stick.axis = JOY_AXIS_LEFT_Y
	stick.axis_value = 0.3
	Input.parse_input_event(stick)
	game._poll_direction()
	_check(
		snake.next_direction.is_equal_approx(heading),
		"mapped stick axes preserve angles even when one axis is below the action deadzone",
	)
	for axis in [JOY_AXIS_LEFT_X, JOY_AXIS_LEFT_Y]:
		stick = InputEventJoypadMotion.new()
		stick.axis = axis
		stick.axis_value = 0.0
		Input.parse_input_event(stick)

	Input.action_press("snake_right")
	Input.action_press("snake_down")
	game._poll_direction()
	_check(
		snake.next_direction.is_equal_approx(Vector2.ONE.normalized()),
		"digital diagonal input is normalized",
	)
	Input.action_release("snake_right")
	Input.action_release("snake_down")
	game.set_paused(true)
	game._steer(Vector2.UP)
	_check(
		snake.next_direction.is_equal_approx(Vector2.ONE.normalized()),
		"steering cannot change direction during a mid-game pause",
	)

	game.reset_game(false)
	var touch := InputEventScreenTouch.new()
	touch.pressed = true
	touch.position = Vector2(100, 100)
	game._unhandled_input(touch)
	var drag := InputEventScreenDrag.new()
	drag.position = touch.position + Vector2(80, 30)
	game._unhandled_input(drag)
	_check(not game.paused, "swiping starts the initial run")
	_check(snake.next_direction.is_equal_approx(heading), "swipe preserves a non-eight-way angle")
	touch.pressed = false
	game._unhandled_input(touch)
	while not spawner.beans.is_empty():
		spawner.remove_at(0)
	var start := snake.cells[0]
	game._game_update()
	_check(
		snake.cells[0].is_equal_approx(start + heading),
		"simulation moves along the analog angle without snapping to a grid",
	)
	_check(is_equal_approx(snake.cells[0].distance_to(start), 1.0), "analog step has unit speed")
	_check(not game.game_over, "moving away from the adjacent neck is safe")
	snake.interpolate_visuals(0.5)
	_check(
		Vector2(snake.head_node.position.x, snake.head_node.position.z).is_equal_approx(
			start + heading * 0.5,
		),
		"visuals interpolate fractional movement on both axes",
	)
	game._steer(-heading)
	_check(snake.next_direction.is_equal_approx(heading), "analog reversal remains blocked")
	for _i in range(3):
		game._game_update()
	_check(snake.cells[4].is_equal_approx(start), "body follows the continuous head path")

	spawner.add_bean(snake.cells[0] + heading * 0.5, 2, false)
	var score_before := game.score
	game._game_update()
	_check(game.score == score_before + 5, "fractional path picks up a bean between endpoints")
	_check(snake.cells.size() == DaiDaiRules.START_LENGTH + 1, "continuous pickup still grows")
	while not spawner.beans.is_empty():
		spawner.remove_at(0)
	var gold_position := snake.cells[0] + heading * 0.6
	game.gold_beans = [{"x": gold_position.x, "y": gold_position.y, "life": 300}]
	game._sync_effect_entities()
	_check(
		game.effects.gold_nodes[0].position.is_equal_approx(
			Vector3(gold_position.x, 0.6, gold_position.y),
		),
		"gold visuals preserve fractional positions",
	)
	score_before = game.score
	game._game_update()
	_check(game.score == score_before + 30, "continuous path collects gold beans")

	var skin_position := snake.cells[0] + heading * 0.5
	game.shed_skin = [{"x": skin_position.x, "y": skin_position.y, "life": 600}]
	game.lives = 1
	game._game_update()
	_check(game.game_over, "swept movement collides with fractional shed skin")

	game.reset_game(true)
	while not spawner.beans.is_empty():
		spawner.remove_at(0)
	snake.cells = [Vector2(game.cols - 0.2, game.rows - 0.1), Vector2(3, 3), Vector2(2, 3)]
	snake.direction = Vector2(0.8, 0.6)
	snake.next_direction = snake.direction
	game._game_update()
	_check(snake.cells[0].is_equal_approx(Vector2(0.6, 0.5)), "analog movement wraps both edges")
	snake.interpolate_visuals(0.5)
	_check(
		Vector2(snake.head_node.position.x, snake.head_node.position.z).is_equal_approx(Vector2(0.2, 0.2)),
		"corner interpolation takes the short continuous path",
	)
	_check(not game.game_over, "wrapping does not hit distant body positions")

	game.reset_game(true)
	var crossing := Vector2(5, 5) + heading * 0.5 + heading.orthogonal() * 0.8
	snake.cells = [Vector2(5, 5), Vector2(4, 5), crossing, Vector2(3, 3), Vector2(2, 3)]
	snake.next_direction = heading
	game.lives = 1
	game._game_update()
	_check(game.game_over, "swept movement detects body contact between fractional endpoints")

	game.reset_game(false)
	while not spawner.beans.is_empty():
		spawner.remove_at(0)
	snake.cells.clear()
	for i in range(24):
		snake.cells.append(Vector2(2.25 + i * 0.8, 4.35))
	var tail: Vector2 = snake.cells.back()
	game._eat_bean({"x": 1.5, "y": 2.5, "color": 2})
	_check(
		Vector2(game.shed_skin[0]["x"], game.shed_skin[0]["y"]).is_equal_approx(tail),
		"shedding preserves fractional body coordinates",
	)
	game.shed_skin = [{"x": 6.25, "y": 7.35, "life": 600}]
	game._sync_effect_entities()
	_check(
		game.effects.skin_nodes[0].position.is_equal_approx(Vector3(6.25, 0.1, 7.35)),
		"skin visuals preserve fractional positions",
	)
	game.trigger_magic(2)
	game.effects._process(1.0)
	var recovered := spawner.index_at(Vector2(6.25, 7.35))
	_check(recovered >= 0, "green magic lands a bean at the fractional skin location")
	if recovered >= 0:
		var bean := spawner.beans[recovered]
		_check(
			Vector2(bean["x"], bean["y"]).is_equal_approx(Vector2(6.25, 7.35)),
			"recovered bean coordinates are not rounded",
		)
	game.reset_game(false)


func _prepare_multiple_pickups(game: DaiDaiGame) -> void:
	game.reset_game(false)
	while not game.bean_spawner.beans.is_empty():
		game.bean_spawner.remove_at(0)
	game.snake.cells = [
		Vector2(5.5, 4.5), Vector2(5.5, 3.5), Vector2(5.5, 2.5),
		Vector2(5.5, 1.5), Vector2(5.5, 0.5),
	]
	game.snake.direction = Vector2.DOWN
	game.snake.next_direction = Vector2.DOWN


func _test_sequence_pickup_edge_cases(game: DaiDaiGame) -> void:
	var spawner := game.bean_spawner
	var snake := game.snake
	for start_y in [4.5, game.rows - 0.5]:
		_prepare_multiple_pickups(game)
		snake.cells.clear()
		for i in range(DaiDaiRules.START_LENGTH):
			snake.cells.append(DaiDaiRules.wrap_position(
				Vector2(5.5, start_y - i), game.cols, game.rows,
			))
		game.discovered_recipes.clear()
		for color_index in [0, 2, 0, 2]:
			game._eat_bean({"x": 0, "y": 0, "color": color_index})
		# The farther bean is inserted first, so array order disagrees with path order.
		spawner.add_bean(
			DaiDaiRules.wrap_position(Vector2(5.5, start_y + 1.0), game.cols, game.rows),
			2, false,
		)
		spawner.add_bean(
			DaiDaiRules.wrap_position(Vector2(5.5, start_y + 0.2), game.cols, game.rows),
			0, false,
		)
		game._game_update()
		_check(
			snake.eaten_colors.slice(0, 2) == [2, 0]
			and game.discovered_recipes == ["duet:0-2"]
			and game.color_history == [2],
			"swept pickups follow path order (start y %s)" % start_y,
		)

	_prepare_multiple_pickups(game)
	var restored := Vector2(6.3, 4.5)
	game.gold_beans = [
		{
			"x": restored.x,
			"y": restored.y,
			"life": game.GOLD_LIFE,
			"expires_ms": game.game_clock_ms,
			"revert_color": 1,
		},
	]
	game._game_update()
	_check(
		game.gold_beans.is_empty()
		and spawner.beans.size() == 1
		and Vector2(spawner.beans[0]["x"], spawner.beans[0]["y"]).is_equal_approx(restored)
		and int(spawner.beans[0]["color"]) == 1,
		"rainbow gold beans near the snake revert in place with their color",
	)
	game.reset_game(false)


func _test_rainbow_pickup_edge_cases(game: DaiDaiGame) -> void:
	var spawner := game.bean_spawner
	var creatures := game.creatures

	_prepare_multiple_pickups(game)
	creatures.auto_spawn = false
	for color_index in [4, 3, 2, 1]:
		game._eat_bean({"x": 0, "y": 0, "color": color_index})
	spawner.add_bean(Vector2(5.5, 5.5), 0, false)
	var perched := spawner.beans[spawner.beans.size() - 1]
	_check(creatures.spawn_dragonfly(perched), "a dragonfly can target the rainbow bean")
	for _i in range(40):
		creatures.advance(0.05)
	game._game_update()
	var bonus := DaiDaiPondCreatures.DRAGONFLY_BONUS
	_check(
		game.score == 2 * (25 + bonus),
		"rainbow doubles a dragonfly bonus earned by one of its beans",
	)

	_prepare_multiple_pickups(game)
	creatures.auto_spawn = false
	for color_index in [4, 3, 2, 1]:
		game._eat_bean({"x": 0, "y": 0, "color": color_index})
	# The nearer bean completes the rainbow; the farther one is in the same sweep.
	spawner.add_bean(Vector2(5.5, 5.4), 2, false)
	spawner.add_bean(Vector2(5.5, 5.0), 0, false)
	spawner.add_bean(Vector2(9, 9), 3, false)
	var growth_before := game.growth_pending
	game._game_update()
	_check(
		game.score == 20 + 5 + 25 + 30,
		"a bean swept after a rainbow is collected as gold",
	)
	_check(
		game.beans_eaten == 5
		and game.color_history.is_empty()
		and game.snake.eaten_colors == [0]
		and game.growth_pending == growth_before,
		"a bean swept after a rainbow is not eaten as a regular bean",
	)
	_check(
		game.gold_beans.size() == 1
		and Vector2(game.gold_beans[0]["x"], game.gold_beans[0]["y"]) == Vector2(9, 9)
		and spawner.beans.size() == 2,
		"a mid-sweep rainbow keeps bean counts consistent",
	)
	game.reset_game(false)

func _test_multiple_pickups(game: DaiDaiGame) -> void:
	var spawner := game.bean_spawner
	var snake := game.snake
	_prepare_multiple_pickups(game)
	spawner.add_bean(Vector2(5, 5), 0, false)
	spawner.add_bean(Vector2(6, 5), 2, false)
	spawner.add_bean(Vector2(9, 9), 4, false)
	game.gold_beans = [
		{"x": 5, "y": 5, "life": 300},
		{"x": 6, "y": 5, "life": 300},
		{"x": 9, "y": 9, "life": 300},
	]
	game._game_update()
	_check(game.score == 70, "one sweep scores every regular and gold bean it crosses")
	_check(game.beans_eaten == 2, "one sweep applies both regular pickups")
	_check(snake.eaten_colors == [2, 0], "multiple pickups keep their existing color order")
	_check(snake.cells.size() == 6 and game.growth_pending == 1, "each pickup queues growth")
	_check(spawner.beans.size() == 5, "each regular and gold pickup spawns one replacement")
	_check(spawner.index_at(Vector2(9, 9)) >= 0, "sweeps leave unrelated regular beans")
	_check(
		game.gold_beans.size() == 1 and int(game.gold_beans[0]["life"]) == 299,
		"sweeps leave unrelated gold beans and age them once",
	)
	while not spawner.beans.is_empty():
		spawner.remove_at(0)
	game._game_update()
	_check(snake.cells.size() == 7 and game.growth_pending == 0, "remaining pickup growth follows")

	_prepare_multiple_pickups(game)
	game.combo_color = 0
	game.combo_count = DaiDaiRules.COMBO_THRESHOLD - 1
	spawner.add_bean(Vector2(5, 5), 0, false)
	spawner.add_bean(Vector2(6, 5), 2, false)
	game._game_update()
	_check(game.boost_active and game.score == 15, "combo affects later pickups in the sweep")
	_check(game.combo_color == 2 and game.combo_count == 1, "each pickup updates the combo")

	_prepare_multiple_pickups(game)
	snake.cells.clear()
	for i in range(23):
		snake.cells.append(Vector2(5.5, 4.5 - i))
	spawner.add_bean(Vector2(5, 5), 0, false)
	spawner.add_bean(Vector2(6, 5), 2, false)
	game._game_update()
	_check(game.shed_skin.size() == 19, "multiple pickups preserve the shedding threshold")
	_check(
		snake.cells.size() == DaiDaiRules.START_LENGTH and game.growth_pending == 1,
		"pickups after shedding still queue their own growth",
	)
	_check(snake.eaten_colors == [2, 0], "pickups after shedding retain their colors")

	_prepare_multiple_pickups(game)
	# Force replacements onto the swept path, even though normal occupancy prevents this.
	spawner.cols = 1
	spawner.rows = 1
	spawner.occupied_check = Callable()
	snake.cells = [Vector2(0.5, 0.25)]
	spawner.add_bean(Vector2(0.4, 0.25), 0, false)
	spawner.add_bean(Vector2(0.6, 0.25), 2, false)
	game.gold_beans = [
		{"x": 0.4, "y": 0.75, "life": 300},
		{"x": 0.6, "y": 0.75, "life": 300},
	]
	game._game_update()
	_check(
		game.score == 70 and game.beans_eaten == 2 and spawner.beans.size() == 4,
		"a sweep never collects freshly spawned regular or gold-pickup replacements",
	)
	game.reset_game(false)


func _clear_beans(game: DaiDaiGame) -> void:
	while not game.bean_spawner.beans.is_empty():
		game.bean_spawner.remove_at(0)


func _place_worm(worm: DaiDaiSnake, cells: Array[Vector2], heading: Vector2) -> void:
	worm.cells = cells
	worm.previous_cells = cells.duplicate()
	worm.direction = heading
	worm.next_direction = heading
	worm.sync_visuals()


func _test_versus(game: DaiDaiGame) -> void:
	game.reset_game(false)
	var hi_before := game.hi_score
	var tab := InputEventKey.new()
	tab.keycode = KEY_TAB
	tab.pressed = true
	game._unhandled_input(tab)
	_check(game.versus and game.players.size() == 2, "Tab switches to two-player versus")
	var p1 := game.player_one
	var p2 := game.player_two
	# A developer's saved device choice must not change the default-binding checks below.
	p1.input_device = DaiDaiPlayer.INPUT_WASD
	p2.input_device = DaiDaiPlayer.INPUT_ARROWS
	_check(p2.snake.visible and p2.snake.is_processing(), "second worm appears in versus")
	_check(
		not p2.snake.head_material.albedo_color.is_equal_approx(
			p1.snake.head_material.albedo_color,
		),
		"versus worms use distinct colors",
	)
	_check(game.effects.skin_palette.size() == 2, "versus tints shed skin by owner")
	var overlap := false
	for cell in p2.snake.cells:
		overlap = overlap or p1.snake.has_cell(cell)
	_check(not overlap, "versus worms start apart")
	_check(
		game.hud.p2_score_label.visible
		and game.hud.round_label.visible
		and not game.hud.hi_label.visible
		and game.hud.players_button.text == "2P",
		"HUD shows both players and the round score in versus",
	)
	var m_key := InputEventKey.new()
	m_key.keycode = KEY_M
	m_key.pressed = true
	var mode_before := game.mode
	game._unhandled_input(m_key)
	game.cycle_mode()
	_check(
		game.versus
		and game.mode == mode_before
		and not game.hud.mode_button.visible
		and not game.hud.lives_label.visible,
		"difficulty modes and lives are hidden and locked in versus",
	)
	_check(not game.spawn_mushroom(), "1UP mushrooms never spawn in versus")

	Input.action_press("p1_up")
	game._poll_direction()
	Input.action_release("p1_up")
	_check(not game.paused, "a player direction starts the versus round")
	_check(
		p1.snake.next_direction == Vector2.UP and p2.snake.next_direction == Vector2.LEFT,
		"WASD steers only player one",
	)
	Input.action_press("p2_down")
	game._poll_direction()
	Input.action_release("p2_down")
	_check(
		p2.snake.next_direction == Vector2.DOWN and p1.snake.next_direction == Vector2.UP,
		"arrow keys steer only player two",
	)
	game._unhandled_input(tab)
	_check(game.versus, "mode cannot change during active play")

	game.reset_game(true)
	_clear_beans(game)
	p1.score = 50
	_place_worm(p1.snake, [Vector2(5, 5), Vector2(4, 5), Vector2(3, 5)], Vector2.RIGHT)
	_place_worm(
		p2.snake,
		[Vector2(6, 8), Vector2(6, 7), Vector2(6, 6), Vector2(6, 5), Vector2(6, 4)],
		Vector2.DOWN,
	)
	game._step_player(p1)
	_check(not p1.alive and p2.alive, "hitting the opponent's body kills the mover")
	_check(
		game.game_over and not game.match_over and game.round_wins == [0, 1],
		"the survivor takes the round",
	)
	# Narrow windows wrap overlay button labels at spaces, so compare the unwrapped text.
	_check(
		game.hud.restart_button.text.replace("\n", " ").contains(game.hud.translate("btn.nextRound")),
		"next round button",
	)
	game.reset_game(true)
	_check(
		game.round_number == 2 and game.round_wins == [0, 1] and p1.score == 50,
		"next round keeps round wins and match scores",
	)
	_check(p1.alive and p2.alive and not game.paused, "next round revives both worms")

	_clear_beans(game)
	_place_worm(p1.snake, [Vector2(5, 5), Vector2(4, 5), Vector2(3, 5)], Vector2.RIGHT)
	_place_worm(p2.snake, [Vector2(5, 6), Vector2(4, 6), Vector2(3, 6)], Vector2.RIGHT)
	game._step_player(p1)
	game._step_player(p2)
	_check(p1.alive and p2.alive and not game.game_over, "worms racing in adjacent lanes do not collide")
	for first in [p1, p2]:
		var second := p2 if first == p1 else p1
		var order: Array[DaiDaiPlayer] = [first, second]
		game.reset_game(true)
		_clear_beans(game)
		_place_worm(p1.snake, [Vector2(5, 5), Vector2(4, 5), Vector2(3, 5)], Vector2.RIGHT)
		_place_worm(p2.snake, [Vector2(8, 5), Vector2(7, 5), Vector2(6, 5)], Vector2.RIGHT)
		game._step_players(order)
		_check(
			p1.alive and p2.alive and not game.game_over,
			"chasing the opponent's moving tail is safe regardless of step order",
		)
	_test_versus_timing(game)
	game.reset_game(true)
	game.round_wins = [0, 1]
	game.round_number = 2

	_clear_beans(game)
	_place_worm(
		p1.snake, [Vector2(5, 5), Vector2(4, 5), Vector2(3, 5), Vector2(2, 5)], Vector2.RIGHT,
	)
	_place_worm(p2.snake, [Vector2(6, 5), Vector2(7, 5), Vector2(8, 5)], Vector2.LEFT)
	game._step_player(p1)
	_check(p1.alive and not p2.alive, "head-on collision is won by the longer worm")
	_check(game.round_wins == [1, 1] and not game.match_over, "head-on winner takes the round")

	game.reset_game(true)
	_clear_beans(game)
	_place_worm(p1.snake, [Vector2(5, 5), Vector2(4, 5), Vector2(3, 5)], Vector2.RIGHT)
	_place_worm(p2.snake, [Vector2(6, 5), Vector2(7, 5), Vector2(8, 5)], Vector2.LEFT)
	game._step_player(p1)
	_check(not p1.alive and not p2.alive, "equal-length head-on collision kills both")
	_check(game.round_wins == [1, 1] and not game.match_over, "a double knockout is a draw")

	game.reset_game(true)
	_clear_beans(game)
	game.shed_skin = [{"x": 6, "y": 5, "life": 600, "owner": 1}]
	_place_worm(p1.snake, [Vector2(5, 5), Vector2(4, 5), Vector2(3, 5)], Vector2.RIGHT)
	game._step_player(p1)
	_check(not p1.alive, "the opponent's shed skin kills")
	_check(game.match_over and game.round_wins == [1, 2], "two round wins take the match")
	_check(game.hud.message_label.text.contains("P2"), "match result names the winner")
	_check(game.hi_score == hi_before, "versus does not touch the single-player high score")
	_check(game.lives == DaiDaiGame.START_LIVES, "versus hits are lethal and do not spend lives")
	game.reset_game(true)
	_check(
		game.round_wins == [0, 0] and game.round_number == 1 and p1.score == 0,
		"restarting after the match starts a fresh match",
	)

	game.reset_game(false)
	game.trigger_magic(0, 1.0, true, p2)
	_check(
		p2.boost_active and p2.speed_ms == 100.0 and not p1.boost_active and p1.speed_ms == 150.0,
		"red boost only speeds up its caster",
	)
	p1.is_raining = true
	var p2_score := p2.score
	game._eat_bean({"x": 0, "y": 0, "color": 2}, 0, p2)
	_check(p2.score - p2_score == 10, "the rain bonus only applies to its caster")

	game.reset_game(false)
	var long_cells: Array[Vector2] = []
	for i in range(10):
		long_cells.append(Vector2(20 - i, 10))
	_place_worm(p2.snake, long_cells, Vector2.RIGHT)
	game.trigger_magic(4, 1.0, true, p1)
	_check(
		p2.snake.cells.size() == 5 and p1.snake.cells.size() == DaiDaiRules.START_LENGTH,
		"purple halves the opponent instead of the caster",
	)

	game.shed_skin = [
		{"x": 1, "y": 1, "life": 600, "owner": 0},
		{"x": 2, "y": 1, "life": 600, "owner": 0},
		{"x": 3, "y": 1, "life": 600, "owner": 1},
		{"x": 4, "y": 1, "life": 600, "owner": 1},
		{"x": 5, "y": 1, "life": 600, "owner": 1},
	]
	game.trigger_magic(2, 1.0, true, p1)
	_check(
		game.shed_skin.size() == 2
		and game.shed_skin.all(func(skin: Dictionary) -> bool: return int(skin["owner"]) == 0),
		"green only turns the opponent's shed skin into beans",
	)

	game.reset_game(false)
	game.set_paused(false)
	_clear_beans(game)
	game.shed_skin.clear()
	_place_worm(p1.snake, [Vector2(5, 5), Vector2(4, 5), Vector2(3, 5)], Vector2.RIGHT)
	var crossing: Array[Vector2] = []
	for y in range(2, 9):
		crossing.append(Vector2(8, y))
	_place_worm(p2.snake, crossing, Vector2.UP)
	game.trigger_magic(3, 1.0, true, p1)
	for _i in range(12):
		game._update_projectiles()
	_check(
		p2.snake.cells.size() == 3 and game.gold_beans.size() == 4,
		"orange laser cuts the opponent and turns the severed body into gold",
	)
	_check(game.golden_projectiles.is_empty(), "a laser stops after cutting a worm")

	game.reset_game(false)
	var settings_path := "user://test_versus_records.cfg"
	var absolute_path := ProjectSettings.globalize_path(settings_path)
	var previous_path := game.settings_path
	DirAccess.remove_absolute(absolute_path)
	game.settings_path = settings_path
	p1.score = 9999
	game.set_paused(true)
	game._unhandled_input(tab)
	var records := ConfigFile.new()
	var saved_record := 0
	if records.load(settings_path) == OK:
		saved_record = int(records.get_value("game", "hi_score", 0))
	_check(
		saved_record == 0 and game.hi_score < 9999,
		"leaving versus does not save the match score as a single-player record",
	)
	game.settings_path = previous_path
	DirAccess.remove_absolute(absolute_path)
	_check(
		not game.versus
		and game.players.size() == 1
		and not p2.snake.visible
		and not game.hud.p2_score_label.visible
		and game.hud.lives_label.visible
		and game.hud.players_button.text == "1P",
		"Tab returns to single-player",
	)


func _versus_crossing_after(game: DaiDaiGame, frames: Array[float]) -> Array:
	game.reset_game(true)
	_clear_beans(game)
	_place_worm(
		game.player_one.snake, [Vector2(3, 5), Vector2(2, 5), Vector2(1, 5)], Vector2.RIGHT,
	)
	_place_worm(
		game.player_two.snake, [Vector2(5, 6), Vector2(5, 5), Vector2(5, 4)], Vector2.DOWN,
	)
	for frame in frames:
		game._process(frame)
	return [
		game.player_one.alive, game.player_two.alive,
		game.player_one.snake.cells.duplicate(), game.player_two.snake.cells.duplicate(),
	]


func _versus_laser_after(game: DaiDaiGame, frames: Array[float]) -> Array:
	game.reset_game(true)
	_clear_beans(game)
	var p1 := game.player_one
	var p2 := game.player_two
	_place_worm(p1.snake, [Vector2(5, 5), Vector2(4, 5), Vector2(3, 5)], Vector2.RIGHT)
	_place_worm(
		p2.snake,
		[Vector2(6, 2), Vector2(6, 3), Vector2(6, 4), Vector2(6, 5), Vector2(6, 6)],
		Vector2.UP,
	)
	game.trigger_magic(3, 1.0, false, p1)
	for frame in frames:
		game._process(frame)
	return [p1.alive, p2.alive, p1.snake.cells.duplicate(), p2.snake.cells.duplicate()]


func _versus_boost_after(game: DaiDaiGame, frames: Array[float]) -> Array:
	game.reset_game(true)
	_clear_beans(game)
	var p1 := game.player_one
	var p2 := game.player_two
	_place_worm(p1.snake, [Vector2(5, 5), Vector2(4, 5), Vector2(3, 5)], Vector2.RIGHT)
	_place_worm(p2.snake, [Vector2(20, 15), Vector2(21, 15), Vector2(22, 15)], Vector2.LEFT)
	game.trigger_magic(0, 1.0, false, p1)
	game.game_clock_ms = 14900.0
	# The second move after the boost ends eats a fifth red bean and boosts again.
	p1.combo_color = 0
	p1.combo_count = 4
	game.bean_spawner.add_bean(Vector2(7, 5), 0, false)
	for frame in frames:
		game._process(frame)
	return [
		p1.snake.cells.duplicate(), p2.snake.cells.duplicate(),
		p1.boost_active, p1.speed_ms, roundf(p1.boost_deadline_ms),
	]


func _test_versus_timing(game: DaiDaiGame) -> void:
	var p1 := game.player_one
	var p2 := game.player_two
	var long_frame := _versus_crossing_after(game, [0.31])
	var short_frames := _versus_crossing_after(game, [0.155, 0.155])
	_check(
		long_frame == short_frames and long_frame[0] and long_frame[1],
		"one long frame resolves versus ticks like equivalent short frames",
	)

	var laser_long := _versus_laser_after(game, [0.15])
	var sixtieths: Array[float] = []
	for _i in range(9):
		sixtieths.append(1.0 / 60.0)
	var laser_short := _versus_laser_after(game, sixtieths)
	_check(
		laser_long == laser_short and laser_long[0] and laser_long[1],
		"a laser cuts the opponent on the worms' timeline however frames split it",
	)

	var boost_long := _versus_boost_after(game, [0.31])
	var boost_short := _versus_boost_after(game, [0.155, 0.155])
	_check(
		boost_long == boost_short
		and (boost_long[0] as Array)[0] == Vector2(7, 5)
		and boost_long[4] == 30150.0,
		"boost expiry and new boost deadlines follow each versus tick's timestamp",
	)

	game.reset_game(true)
	_clear_beans(game)
	game.trigger_magic(0, 1.0, true, p1)
	_place_worm(p1.snake, [Vector2(4, 5), Vector2(3, 5), Vector2(2, 5)], Vector2.RIGHT)
	_place_worm(
		p2.snake, [Vector2(5, 8), Vector2(5, 7), Vector2(5, 6), Vector2(5, 5)], Vector2.DOWN,
	)
	game._process(0.105)
	_check(
		not p1.alive and p2.alive,
		"a boosted worm dies on a slower opponent's stationary tail",
	)

	for grows in [false, true]:
		game.reset_game(true)
		_clear_beans(game)
		_place_worm(p1.snake, [Vector2(5, 7), Vector2(5, 6), Vector2(5, 5)], Vector2.DOWN)
		_place_worm(p2.snake, [Vector2(6, 5), Vector2(7, 5), Vector2(8, 5)], Vector2.LEFT)
		if grows:
			p1.growth_pending = 1
		game._game_update()
		_check(
			p2.alive != grows and p1.alive,
			(
				"a perpendicular hit on a growing tail kills" if grows
				else "a perpendicular hit on a tail leaving that instant is safe"
			),
		)

	game.reset_game(true)
	_clear_beans(game)
	_place_worm(p1.snake, [Vector2(5, 7), Vector2(5, 6), Vector2(5, 5)], Vector2.DOWN)
	_place_worm(p2.snake, [Vector2(6, 5), Vector2(7, 5), Vector2(8, 5)], Vector2.LEFT)
	game.bean_spawner.add_bean(Vector2(5, 8), 0, false)
	game._game_update()
	_check(not p2.alive and p1.alive, "a tail held by a bean eaten that instant stays solid")

	game.reset_game(true)
	_clear_beans(game)
	_place_worm(p1.snake, [Vector2(5, 7), Vector2(5, 6), Vector2(5, 5)], Vector2.DOWN)
	_place_worm(p2.snake, [Vector2(6, 5), Vector2(7, 5), Vector2(8, 5)], Vector2.LEFT)
	game.hazards.spawn(DaiDaiHazards.Kind.POISON, Vector2(5, 8))
	game._game_update()
	_check(not p2.alive and p1.alive, "a tail held by poison eaten that instant stays solid")

	game.reset_game(true)
	_clear_beans(game)
	_place_worm(p1.snake, [Vector2(5, 6), Vector2(5, 5), Vector2(5, 4)], Vector2.DOWN)
	_place_worm(p2.snake, [Vector2(6, 5), Vector2(7, 5), Vector2(8, 5)], Vector2.LEFT)
	game._game_update()
	_check(
		not p2.alive and p1.alive,
		"a perpendicular hit on the segment that becomes the new tail kills",
	)

	game.reset_game(true)
	_clear_beans(game)
	_place_worm(p1.snake, [Vector2(5, 5), Vector2(4, 5), Vector2(3, 5)], Vector2.RIGHT)
	_place_worm(p2.snake, [Vector2(6, 5), Vector2(6, 4), Vector2(6, 3)], Vector2.RIGHT)
	game._game_update()
	_check(not p1.alive and p2.alive, "entering the cell a moving head just left hits its neck")

	for first in [p1, p2]:
		var order: Array[DaiDaiPlayer] = [first, p2 if first == p1 else p1]
		game.reset_game(true)
		_clear_beans(game)
		var top: Array[Vector2] = []
		var bottom: Array[Vector2] = []
		for i in range(10):
			top.append(Vector2(14 - i, 5))
			bottom.append(Vector2(5 + i, 15))
		_place_worm(p1.snake, top, Vector2.RIGHT)
		_place_worm(p2.snake, bottom, Vector2.LEFT)
		for player in [p1, p2]:
			player.combo_color = 4
			player.combo_count = 4
		game.bean_spawner.add_bean(Vector2(15, 5), 4, false)
		game.bean_spawner.add_bean(Vector2(4, 15), 4, false)
		game._step_players(order)
		_check(
			p1.snake.cells.size() == 5 and p2.snake.cells.size() == 5,
			"simultaneous purple combos halve both worms regardless of mover order",
		)

	for first in [p1, p2]:
		var order: Array[DaiDaiPlayer] = [first, p2 if first == p1 else p1]
		game.reset_game(true)
		_clear_beans(game)
		_place_worm(p1.snake, [Vector2(5, 5), Vector2(4, 5), Vector2(3, 5)], Vector2.RIGHT)
		_place_worm(p2.snake, [Vector2(20, 15), Vector2(21, 15), Vector2(22, 15)], Vector2.LEFT)
		for color in [0, 1, 2, 3]:
			game._eat_bean({"x": 0, "y": 0, "color": color}, 0, p1)
		p1.growth_pending = 0
		game.bean_spawner.add_bean(Vector2(6, 5), 4, false)
		game.bean_spawner.add_bean(Vector2(19, 15), 0, false)
		game._step_players(order)
		_check(
			p2.beans_eaten == 1 and p2.snake.cells.size() == 4,
			"a simultaneous rainbow does not gild the bean the other mover eats",
		)

	var opponent_skin: Array[int] = []
	for first in [p1, p2]:
		var order: Array[DaiDaiPlayer] = [first, p2 if first == p1 else p1]
		game.reset_game(true)
		_clear_beans(game)
		game.shed_length = 11
		_place_worm(p1.snake, [Vector2(5, 5), Vector2(4, 5), Vector2(3, 5)], Vector2.RIGHT)
		var p2_cells: Array[Vector2] = []
		for i in range(9):
			p2_cells.append(Vector2(11 + i, 15))
		_place_worm(p2.snake, p2_cells, Vector2.LEFT)
		p1.combo_color = 2
		p1.combo_count = 4
		game.bean_spawner.add_bean(Vector2(6, 5), 2, false)
		game.bean_spawner.add_bean(Vector2(10, 15), 0, false)
		game._step_players(order)
		opponent_skin.append(
			game.shed_skin.filter(func(skin: Dictionary) -> bool: return int(skin["owner"]) == 1).size(),
		)
	_check(
		opponent_skin[0] == opponent_skin[1],
		"a simultaneous green combo reclaims the same opponent skin regardless of mover order",
	)
	game.reset_game(true)

	for first in [p1, p2]:
		var order: Array[DaiDaiPlayer] = [first, p2 if first == p1 else p1]
		game.reset_game(true)
		_clear_beans(game)
		_place_worm(p1.snake, [Vector2(5, 5), Vector2(4, 5), Vector2(3, 5)], Vector2.RIGHT)
		_place_worm(p2.snake, [Vector2(6, 3), Vector2(6, 4), Vector2(6, 5)], Vector2.UP)
		# P1 eats a bean on the cell P2's tail is leaving.
		game.bean_spawner.add_bean(Vector2(6, 5), 2, false)
		# Every replacement lands on P2's next cell whenever that cell is free.
		var forced := [false]
		game.bean_spawner.occupied_check = func(_cell: Vector2i) -> bool:
			if not forced[0] and not game._is_occupied(Vector2(6, 2)):
				forced[0] = true
				game.bean_spawner.add_bean(Vector2(6, 2), 2, false)
			return true
		game._step_players(order)
		game.bean_spawner.occupied_check = game._is_occupied
		_check(
			p1.alive and p2.alive
			and p2.snake.cells == [Vector2(6, 2), Vector2(6, 3), Vector2(6, 4)]
			and p2.growth_pending == 0,
			"a replacement bean never lands on the other mover's path in the same tick",
		)


## Combo chains, pond creatures, daily challenge, achievements and the new
## menu bindings from main, as they interact with versus.
func _test_versus_with_main_features(game: DaiDaiGame) -> void:
	game.reset_game(false)
	var select := InputEventJoypadButton.new()
	select.button_index = JOY_BUTTON_BACK
	select.pressed = true
	game._unhandled_input(select)
	_check(game.versus, "gamepad Select switches to versus from the menu")
	var p1 := game.player_one
	var p2 := game.player_two
	_check(game.achievements.suspended, "achievements are suspended during versus")

	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	click.position = Vector2(100, 100)
	game._unhandled_input(click)
	_check(
		not game.mouse_steering and game.paused,
		"the mouse neither starts nor steers in versus while no player holds it",
	)

	for color in [0, 3, 0, 3]:
		game._eat_bean({"x": 0, "y": 0, "color": color}, 0, p2)
	game._refresh_ui()
	_check(
		p2.color_history == [0, 3, 0, 3] and p1.color_history.is_empty(),
		"each player keeps their own color sequence",
	)
	_check(
		game.hud.p2_sequence_label.visible
		and game.hud.p2_sequence_label.text == DaiDaiHUD.sequence_text([0, 3, 0, 3])
		and game.hud.sequence_label.text.is_empty(),
		"HUD shows each player's color sequence",
	)
	game._eat_bean({"x": 0, "y": 0, "color": 0}, 0, p2)
	_check(
		p2.boost_active
		and not p1.boost_active
		and p2.color_history.is_empty()
		and game.golden_projectiles.size() == 1
		and int(game.golden_projectiles[0]["owner"]) == 1,
		"a duet chain fires its magics for the player who ate it",
	)

	game.reset_game(false)
	var long_cells: Array[Vector2] = []
	for i in range(12):
		long_cells.append(Vector2(20 - i, 10))
	_place_worm(p1.snake, long_cells, Vector2.RIGHT)
	var p2_score := p2.score
	for color in [4, 4, 4, 2, 2]:
		game._eat_bean({"x": 0, "y": 0, "color": color}, 0, p2)
	_check(
		p1.snake.cells.size() == 9
		and p2.snake.cells.size() == DaiDaiRules.START_LENGTH
		and p2.score - p2_score == 25 + DaiDaiRules.MIX_BONUS,
		"a three-plus-two purple chain shrinks the opponent and scores for the caster",
	)

	game.reset_game(true)
	_clear_beans(game)
	for _i in range(5):
		game._process(0.2)
	_check(
		is_zero_approx(game.creatures.clock) and game.creatures.creatures.is_empty(),
		"pond creatures stay away during versus",
	)

	game.reset_game(false)
	var meta := game.meta_ui
	var l3 := InputEventJoypadButton.new()
	l3.button_index = JOY_BUTTON_LEFT_STICK
	l3.pressed = true
	var r3 := InputEventJoypadButton.new()
	r3.button_index = JOY_BUTTON_RIGHT_STICK
	r3.pressed = true
	var q_key := InputEventKey.new()
	q_key.keycode = KEY_Q
	q_key.pressed = true
	var e_key := InputEventKey.new()
	e_key.keycode = KEY_E
	e_key.pressed = true
	for state in ["start", "paused", "round over"]:
		game.paused = true
		game.has_started = state != "start"
		game.game_over = state == "round over"
		game._refresh_ui()
		_check(
			not meta.menu_row.visible,
			"the versus %s screen hides the daily and achievements buttons" % state,
		)
		game._unhandled_input(l3)
		for event in [l3, r3, q_key, e_key]:
			meta._unhandled_input(event)
			_check(
				game.versus and game.daily == null and not meta.is_wall_open(),
				"%s does nothing on the versus %s screen" % [event.as_text(), state],
			)
	game.reset_game(false)
	game.set_daily_mode(true)
	_check(
		game.daily != null
		and not game.versus
		and game.players.size() == 1
		and not p2.snake.visible
		and not game.achievements.suspended,
		"starting a daily run directly still returns to single-player",
	)
	_check(
		meta.menu_row.visible and meta.daily_button.visible and meta.achievements_button.visible,
		"single-player keeps the daily and achievements buttons",
	)
	meta._unhandled_input(q_key)
	_check(game.daily == null and not game.versus, "Q still toggles the daily challenge in 1P")
	game._unhandled_input(l3)
	_check(game.daily != null, "L3 still toggles the daily challenge in 1P")
	meta._unhandled_input(e_key)
	_check(meta.is_wall_open(), "E still opens the achievements wall in 1P")
	meta._unhandled_input(e_key)
	meta._unhandled_input(r3)
	_check(meta.is_wall_open(), "R3 still opens the achievements wall in 1P")
	meta._unhandled_input(r3)
	_check(not meta.is_wall_open(), "R3 closes the achievements wall")
	game._unhandled_input(select)
	_check(game.versus and game.daily == null, "switching to 2P leaves the daily challenge")

	var b_button := InputEventJoypadButton.new()
	b_button.button_index = JOY_BUTTON_B
	b_button.pressed = true
	game._unhandled_input(b_button)
	_check(game.versus and game.has_started, "gamepad B still starts instead of switching modes")
	game.set_paused(true)
	game._unhandled_input(select)
	_check(not game.versus, "gamepad Select switches back to single-player")
	game.reset_game(false)


func _joy_axis(device: int, axis: JoyAxis, value: float) -> void:
	var motion := InputEventJoypadMotion.new()
	motion.device = device
	motion.axis = axis
	motion.axis_value = value
	Input.parse_input_event(motion)
	Input.flush_buffered_events()


func _test_versus_input_devices(game: DaiDaiGame) -> void:
	var settings_path := "user://test_versus_inputs.cfg"
	var absolute_path := ProjectSettings.globalize_path(settings_path)
	var previous_path := game.settings_path
	var previous_joypads := game.connected_joypads
	DirAccess.remove_absolute(absolute_path)
	game.settings_path = settings_path
	game.connected_joypads = func() -> Array: return []
	game.reset_game(false)
	game.set_versus(true)
	game.load_input_devices()
	var p1 := game.player_one
	var p2 := game.player_two
	var hud := game.hud
	_check(
		p1.input_device == DaiDaiPlayer.INPUT_WASD and p2.input_device == DaiDaiPlayer.INPUT_ARROWS,
		"without a saved choice P1 uses WASD and P2 the arrow keys",
	)
	_check(
		hud.input_buttons[0].visible
		and hud.input_buttons[1].visible
		and hud.input_buttons[0].text.contains("F1")
		and hud.input_buttons[0].text.contains("P1 ⌨️ WASD")
		and hud.input_buttons[1].text.contains("F2")
		and hud.input_buttons[1].text.contains("P2 ⌨️ ←↑↓→"),
		"the versus start screen shows each player's device with its shortcut",
	)

	var f1 := InputEventKey.new()
	f1.keycode = KEY_F1
	f1.pressed = true
	var f2 := InputEventKey.new()
	f2.keycode = KEY_F2
	f2.pressed = true
	game._unhandled_input(f1)
	_check(p1.input_device == DaiDaiPlayer.INPUT_PAD1, "F1 cycles P1 past the arrow keys P2 holds")
	hud.input_buttons[1].pressed.emit()
	_check(p2.input_device == DaiDaiPlayer.INPUT_PAD2, "the P2 button cycles past P1's gamepad")
	game._unhandled_input(f2)
	game._unhandled_input(f2)
	_check(
		p2.input_device == DaiDaiPlayer.INPUT_WASD,
		"cycling wraps around and never lands on the other player's device",
	)
	game._unhandled_input(f1)
	game._unhandled_input(f1)
	_check(p1.input_device == DaiDaiPlayer.INPUT_MOUSE, "P1 can pick the mouse")
	game._unhandled_input(f2)
	_check(p2.input_device == DaiDaiPlayer.INPUT_ARROWS, "P2 can pick the arrow keys")
	game._unhandled_input(f1)
	_check(
		p1.input_device == DaiDaiPlayer.INPUT_WASD,
		"cycling from the mouse wraps to WASD while P2 holds the arrows",
	)
	game.cycle_input_device(0)
	_check(
		hud.input_buttons[0].text.contains("🎮 1 ⚠")
		and hud.input_buttons[0].tooltip_text.contains("⚠")
		and hud.message_label.text.contains("🎮 1 ⚠")
		and hud.message_label.text.contains("⌨️ ←↑↓→"),
		"a gamepad that is not connected is flagged on its button and in the start prompt",
	)

	var saved := ConfigFile.new()
	saved.load(settings_path)
	_check(
		str(saved.get_value("versus", "p1_input", "")) == DaiDaiPlayer.INPUT_PAD1
		and str(saved.get_value("versus", "p2_input", "")) == DaiDaiPlayer.INPUT_ARROWS,
		"each player's device choice is saved",
	)
	p1.input_device = DaiDaiPlayer.INPUT_WASD
	game.load_input_devices()
	_check(
		p1.input_device == DaiDaiPlayer.INPUT_PAD1 and p2.input_device == DaiDaiPlayer.INPUT_ARROWS,
		"saved device choices reload",
	)
	saved.set_value("versus", "p1_input", "joystick9")
	saved.set_value("versus", "p2_input", DaiDaiPlayer.INPUT_WASD)
	saved.save(settings_path)
	game.load_input_devices()
	_check(
		p1.input_device == DaiDaiPlayer.INPUT_ARROWS and p2.input_device == DaiDaiPlayer.INPUT_WASD,
		"an unknown saved device falls back without taking the other player's device",
	)
	saved.set_value("versus", "p1_input", DaiDaiPlayer.INPUT_MOUSE)
	saved.set_value("versus", "p2_input", DaiDaiPlayer.INPUT_MOUSE)
	saved.save(settings_path)
	game.load_input_devices()
	_check(
		p1.input_device == DaiDaiPlayer.INPUT_MOUSE and p2.input_device == DaiDaiPlayer.INPUT_ARROWS,
		"a device saved for both players goes to P1 only",
	)

	# Gamepad routing: pads 5 and 6 are connected; P1 picks the second one.
	game.connected_joypads = func() -> Array: return [5, 6]
	p1.input_device = DaiDaiPlayer.INPUT_PAD2
	p2.input_device = DaiDaiPlayer.INPUT_WASD
	game.reset_game(false)
	_check(
		not hud.input_buttons[0].text.contains("⚠"),
		"a connected gamepad is not flagged",
	)
	_joy_axis(5, JOY_AXIS_LEFT_X, 1.0)
	game._poll_direction()
	_joy_axis(5, JOY_AXIS_LEFT_X, 0.0)
	Input.action_press("p2_up")
	game._poll_direction()
	Input.action_release("p2_up")
	var arrow := InputEventKey.new()
	arrow.keycode = KEY_UP
	arrow.pressed = true
	game._unhandled_input(arrow)
	_check(
		game.paused
		and p1.snake.next_direction == Vector2.RIGHT
		and p2.snake.next_direction == Vector2.LEFT,
		"unassigned gamepads and keys neither start nor steer a versus round",
	)
	_joy_axis(6, JOY_AXIS_LEFT_Y, -1.0)
	game._poll_direction()
	_joy_axis(6, JOY_AXIS_LEFT_Y, 0.0)
	_check(
		not game.paused
		and p1.snake.next_direction == Vector2.UP
		and p2.snake.next_direction == Vector2.LEFT,
		"P1's chosen gamepad starts the round and steers only P1",
	)
	Input.action_press("p1_down")
	game._poll_direction()
	Input.action_release("p1_down")
	_check(
		p2.snake.next_direction == Vector2.DOWN and p1.snake.next_direction == Vector2.UP,
		"WASD steers P2 once P2 picks it",
	)
	game.set_paused(true)
	game.cycle_input_device(0)
	game.set_paused(false)
	_check(
		p1.input_device == DaiDaiPlayer.INPUT_MOUSE
		and not hud.input_buttons[0].visible
		and not hud.input_buttons[1].visible,
		"the pause screen cycles devices and active play hides the pickers",
	)
	game._unhandled_input(f1)
	_check(p1.input_device == DaiDaiPlayer.INPUT_MOUSE, "F1 does nothing during active play")
	game._kill_players([p2])
	_check(
		hud.input_buttons[0].visible and hud.input_buttons[1].visible,
		"the round-over screen shows the pickers",
	)

	# Mouse routing: only the player holding the mouse follows a held click.
	var camera := game.get_node("Camera3D") as Camera3D
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	for mouse_index in [1, 0]:
		var mouse_player := game.players[mouse_index]
		var other := game.players[1 - mouse_index]
		mouse_player.input_device = DaiDaiPlayer.INPUT_MOUSE
		other.input_device = DaiDaiPlayer.INPUT_ARROWS
		game.reset_game(false)
		var other_heading := other.snake.direction
		var head := mouse_player.snake.head_node.global_position
		click.position = camera.unproject_position(head + Vector3(0, 0, 8))
		game._unhandled_input(click)
		_check(
			not game.paused
			and game.mouse_steering
			and mouse_player.snake.next_direction.is_equal_approx(Vector2.DOWN)
			and other.snake.next_direction == other_heading,
			"%s's mouse starts the round and steers only %s" % [
				mouse_player.display_name(), mouse_player.display_name(),
			],
		)
		Input.action_press("p2_up")
		game._poll_direction()
		Input.action_release("p2_up")
		_check(
			other.snake.next_direction == Vector2.UP
			and mouse_player.snake.next_direction.is_equal_approx(Vector2.DOWN),
			"keys steer the other player while %s holds the mouse" % mouse_player.display_name(),
		)
		click.pressed = false
		game._input(click)
		click.pressed = true
	p1.input_device = DaiDaiPlayer.INPUT_WASD
	p2.input_device = DaiDaiPlayer.INPUT_ARROWS
	game.reset_game(false)
	game._unhandled_input(click)
	_check(
		game.paused and not game.mouse_steering,
		"a click neither starts nor steers when no player holds the mouse",
	)

	game.set_versus(false)
	_check(
		not hud.input_buttons[0].visible and not hud.input_buttons[1].visible,
		"single-player hides the versus input pickers",
	)
	game._unhandled_input(f1)
	_check(p1.input_device == DaiDaiPlayer.INPUT_WASD, "F1 does nothing in single-player")
	game.connected_joypads = previous_joypads
	game.settings_path = previous_path
	DirAccess.remove_absolute(absolute_path)
	game.reset_game(false)


func _joy_button(device: int, button: JoyButton) -> InputEventJoypadButton:
	var event := InputEventJoypadButton.new()
	event.device = device
	event.button_index = button
	event.pressed = true
	return event


## Controller-only players: Select enters versus and LB on each pad claims it.
func _test_versus_gamepad_claims(game: DaiDaiGame) -> void:
	var settings_path := "user://test_versus_pad_claims.cfg"
	var absolute_path := ProjectSettings.globalize_path(settings_path)
	var previous_path := game.settings_path
	var previous_joypads := game.connected_joypads
	DirAccess.remove_absolute(absolute_path)
	game.settings_path = settings_path
	game.connected_joypads = func() -> Array: return [5, 6]
	game.set_versus(false)
	game.reset_game(false)
	var hud := game.hud
	var lb_a := _joy_button(5, JOY_BUTTON_LEFT_SHOULDER)
	var lb_b := _joy_button(6, JOY_BUTTON_LEFT_SHOULDER)
	var mode_before := game.mode
	game._unhandled_input(lb_a)
	_check(game.mode != mode_before, "single-player LB still cycles the difficulty")
	game.set_mode(mode_before)

	game._unhandled_input(_joy_button(5, JOY_BUTTON_BACK))
	game.load_input_devices()
	var p1 := game.player_one
	var p2 := game.player_two
	_check(
		game.versus
		and p1.input_device == DaiDaiPlayer.INPUT_WASD
		and p2.input_device == DaiDaiPlayer.INPUT_ARROWS,
		"a gamepad's Select enters versus with the default keyboard devices",
	)
	var hint := hud._claim_pad_hint()
	_check(
		hud.instructions.text.contains(hint)
		and hud.input_buttons[0].tooltip_text.contains(hint)
		and hud.input_buttons[1].tooltip_text.contains(hint),
		"the versus menu shows how to claim a gamepad",
	)
	game._unhandled_input(lb_a)
	_check(
		p1.input_device == DaiDaiPlayer.INPUT_PAD1 and p2.input_device == DaiDaiPlayer.INPUT_ARROWS,
		"the first gamepad to press LB goes to P1",
	)
	game._unhandled_input(lb_b)
	_check(
		p1.input_device == DaiDaiPlayer.INPUT_PAD1 and p2.input_device == DaiDaiPlayer.INPUT_PAD2,
		"the second gamepad to press LB goes to P2",
	)
	_check(game.mode == mode_before, "LB does not change the difficulty in versus")
	var saved := ConfigFile.new()
	saved.load(settings_path)
	_check(
		str(saved.get_value("versus", "p1_input", "")) == DaiDaiPlayer.INPUT_PAD1
		and str(saved.get_value("versus", "p2_input", "")) == DaiDaiPlayer.INPUT_PAD2,
		"claimed gamepads are saved",
	)

	game.reset_game(false)
	_joy_axis(6, JOY_AXIS_LEFT_Y, -1.0)
	game._poll_direction()
	_joy_axis(6, JOY_AXIS_LEFT_Y, 0.0)
	_check(
		not game.paused
		and p2.snake.next_direction == Vector2.UP
		and p1.snake.next_direction == Vector2.RIGHT,
		"the second gamepad starts the round and steers only P2",
	)
	_joy_axis(5, JOY_AXIS_LEFT_Y, 1.0)
	game._poll_direction()
	_joy_axis(5, JOY_AXIS_LEFT_Y, 0.0)
	_check(
		p1.snake.next_direction == Vector2.DOWN and p2.snake.next_direction == Vector2.UP,
		"the first gamepad steers only P1",
	)
	game._unhandled_input(lb_a)
	_check(p1.input_device == DaiDaiPlayer.INPUT_PAD1, "LB does nothing during active play")

	game.set_paused(true)
	game._unhandled_input(lb_a)
	_check(
		p1.input_device == DaiDaiPlayer.INPUT_PAD2 and p2.input_device == DaiDaiPlayer.INPUT_PAD1,
		"LB on a claimed gamepad hands it to the other player, swapping devices",
	)
	saved.load(settings_path)
	_check(
		str(saved.get_value("versus", "p1_input", "")) == DaiDaiPlayer.INPUT_PAD2
		and str(saved.get_value("versus", "p2_input", "")) == DaiDaiPlayer.INPUT_PAD1,
		"swapped gamepads are saved",
	)
	game.load_input_devices()
	_check(
		p1.input_device == DaiDaiPlayer.INPUT_PAD2 and p2.input_device == DaiDaiPlayer.INPUT_PAD1,
		"claimed gamepads reload",
	)

	# One gamepad and the keyboard.
	game.connected_joypads = func() -> Array: return [5]
	p1.input_device = DaiDaiPlayer.INPUT_WASD
	p2.input_device = DaiDaiPlayer.INPUT_ARROWS
	game._unhandled_input(_joy_button(9, JOY_BUTTON_LEFT_SHOULDER))
	_check(
		p1.input_device == DaiDaiPlayer.INPUT_WASD and p2.input_device == DaiDaiPlayer.INPUT_ARROWS,
		"LB from an unknown gamepad changes nothing",
	)
	game._unhandled_input(lb_a)
	_check(
		p1.input_device == DaiDaiPlayer.INPUT_PAD1 and p2.input_device == DaiDaiPlayer.INPUT_ARROWS,
		"a lone gamepad goes to P1 beside P2's keyboard",
	)
	game._unhandled_input(lb_a)
	_check(
		p1.input_device == DaiDaiPlayer.INPUT_ARROWS and p2.input_device == DaiDaiPlayer.INPUT_PAD1,
		"pressing LB again hands the lone gamepad to P2",
	)

	game.set_versus(false)
	game.connected_joypads = previous_joypads
	game.settings_path = previous_path
	DirAccess.remove_absolute(absolute_path)
	game.reset_game(false)


func _has_visible_wrap_mirror(snake: DaiDaiSnake) -> bool:
	for mirror in snake.head_wrap_mirrors:
		if mirror.visible:
			return true
	for mirrors in snake.body_wrap_mirrors:
		for mirror in mirrors:
			if (mirror as MeshInstance3D).visible:
				return true
	return false
