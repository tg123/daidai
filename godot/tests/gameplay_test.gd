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
		_check(not game._try_debug_cheat(KEY_0), "unmapped debug keys pass through")
		game.reset_game(false)
		_check(game._try_debug_cheat(KEY_3), "debug key 3 is accepted")
		_check(
			game.effects.falling_beans.size() == 5,
			"debug key 3 seeds visible skin conversion when no skin exists",
		)

	_test_analog_movement(game)
	_test_multiple_pickups(game)
	_test_versus(game)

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
	game.cycle_mode()
	game.set_process(false)
	_check(game.hi_score == 200, "hard mode loads its own record")

	game.settings_path = previous_path
	DirAccess.remove_absolute(absolute_path)
	game.set_mode(DaiDaiGame.MODE_NORMAL)
	game.set_process(false)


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
	_check(game.hud.restart_button.text.contains(game.hud.translate("btn.nextRound")), "next round button")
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
	game.trigger_magic(0, p2)
	_check(
		p2.boost_active and p2.speed_ms == 100.0 and not p1.boost_active and p1.speed_ms == 150.0,
		"red boost only speeds up its caster",
	)
	p1.is_raining = true
	var p2_score := p2.score
	game._eat_bean({"x": 0, "y": 0, "color": 2}, p2)
	_check(p2.score - p2_score == 10, "the rain bonus only applies to its caster")

	game.reset_game(false)
	var long_cells: Array[Vector2] = []
	for i in range(10):
		long_cells.append(Vector2(20 - i, 10))
	_place_worm(p2.snake, long_cells, Vector2.RIGHT)
	game.trigger_magic(4, p1)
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
	game.trigger_magic(2, p1)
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
	game.trigger_magic(3, p1)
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


func _test_versus_timing(game: DaiDaiGame) -> void:
	var p1 := game.player_one
	var p2 := game.player_two
	var long_frame := _versus_crossing_after(game, [0.31])
	var short_frames := _versus_crossing_after(game, [0.155, 0.155])
	_check(
		long_frame == short_frames and long_frame[0] and long_frame[1],
		"one long frame resolves versus ticks like equivalent short frames",
	)

	game.reset_game(true)
	_clear_beans(game)
	game.trigger_magic(0, p1)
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


func _has_visible_wrap_mirror(snake: DaiDaiSnake) -> bool:
	for mirror in snake.head_wrap_mirrors:
		if mirror.visible:
			return true
	for mirrors in snake.body_wrap_mirrors:
		for mirror in mirrors:
			if (mirror as MeshInstance3D).visible:
				return true
	return false
