extends SceneTree

## Time Attack (限时模式): countdown, clock beans, time penalties, ranks, its own
## high score, menu entry points and how it excludes the other modes.

const TEMP_CONFIG := "user://timed_test.cfg"

var failures: Array[String] = []


func _initialize() -> void:
	call_deferred("_run")


func _check(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)


func _run() -> void:
	OS.set_environment("DAIDAI_TEST", "1")
	_test_ranks()
	_test_translations()

	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEMP_CONFIG))
	var packed_scene := load("res://scenes/Main.tscn") as PackedScene
	var main := packed_scene.instantiate()
	root.add_child(main)
	await process_frame
	var game := main as DaiDaiGame
	game.set_process(false)
	(game.audio as DaiDaiAudio).set_muted(true)
	game.settings_path = TEMP_CONFIG
	game.screen_size_override = Vector2(1280, 720)
	game.set_mode(DaiDaiGame.MODE_NORMAL)
	_check(not game.is_timed(), "Time Attack is off by default")

	_test_classic_unchanged(game)
	_test_mode_rules(game)
	_test_countdown(game)
	_test_clock_beans(game)
	_test_time_up_mid_frame(game)
	_test_hit_costs_time(game)
	_test_low_time_warning(game)
	_test_separate_high_score(game)
	_test_rank_achievement(game)
	_test_exclusive_modes(game)
	_test_menu_shortcuts(game)

	game.set_timed_mode(false)
	await create_timer(0.3).timeout
	main.free()
	packed_scene = null
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEMP_CONFIG))
	await process_frame
	if failures.is_empty():
		print("Godot timed mode test passed")
		quit()
	else:
		for failure in failures:
			push_error(failure)
		quit(1)


func _start_timed(game: DaiDaiGame) -> void:
	game.set_timed_mode(true)
	game.set_paused(false)
	while not game.bean_spawner.beans.is_empty():
		game.bean_spawner.remove_at(0)
	game.creatures.auto_spawn = false


func _cell_ahead(game: DaiDaiGame) -> Vector2:
	return DaiDaiRules.wrap_position(
		game.snake.cells[0] + game.snake.next_direction, game.cols, game.rows,
	)


func _test_ranks() -> void:
	var expected := {0: "C", 599: "C", 600: "B", 1199: "B", 1200: "A", 1999: "A", 2000: "S", 9000: "S"}
	for score in expected:
		_check(
			DaiDaiTimedMode.rank_for(score) == expected[score],
			"score %d ranks %s, got %s" % [score, expected[score], DaiDaiTimedMode.rank_for(score)],
		)


func _test_translations() -> void:
	var parsed = JSON.parse_string(FileAccess.get_file_as_string("res://assets/i18n.json"))
	var keys: Array[String] = [
		"menu.timed", "timed.banner", "timed.share", "over.timed", "over.timedNew",
		"fx.clockBean", "fx.clock", "fx.timeHit", "fx.timeLow",
		"ach.timed_rank_s.name", "ach.timed_rank_s.desc",
		"ach.timed_clocks_5.name", "ach.timed_clocks_5.desc",
	]
	for locale in parsed:
		for key in keys:
			_check((parsed[locale] as Dictionary).has(key), "%s has %s" % [locale, key])


func _test_classic_unchanged(game: DaiDaiGame) -> void:
	game.reset_game(false)
	game.set_paused(false)
	game.game_clock_ms = DaiDaiTimedMode.TIME_LIMIT_MS + 1000.0
	game._process(0.016)
	_check(
		not game.game_over and game.timed_mode.clocks.is_empty(),
		"classic runs have no countdown and no clock beans",
	)
	_check(game.hud.timer_label.text.begins_with("⏱️"), "classic HUD shows elapsed time")
	_check(game.hud.lives_label.visible, "classic HUD shows lives")
	game.reset_game(false)


func _test_mode_rules(game: DaiDaiGame) -> void:
	game.set_mode(DaiDaiGame.MODE_HARD)
	game.set_timed_mode(true)
	_check(game.is_timed() and game.paused and not game.has_started, "Time Attack starts paused")
	_check(
		not game.can_change_mode() and not game.hud.mode_button.visible,
		"Time Attack hides the difficulty picker",
	)
	game.cycle_mode()
	_check(game.mode == DaiDaiGame.MODE_HARD, "difficulty cannot change during Time Attack")
	_check(not game.has_unlimited_lives(), "Time Attack never counts as unlimited lives")
	_check(not game.achievements.hard_mode, "Time Attack never feeds the hard-mode goal")
	_check(not game.hud.lives_label.visible, "Time Attack hides the lives counter")
	_check(game.hud.timer_label.text == "⏳  2:00", "countdown starts at 2:00: %s" % game.hud.timer_label.text)
	var banner := game.meta_ui.daily_banner.text
	_check("2" in banner and "+5" in banner, "Time Attack shows its rules banner: %s" % banner)
	game.mode = DaiDaiGame.MODE_NORMAL
	_check(not game.spawn_mushroom(), "Time Attack never spawns 1UP mushrooms")
	game.set_timed_mode(false)
	_check(game.meta_ui.daily_banner.text.is_empty(), "classic clears the Time Attack banner")
	game.missions_enabled = true
	game.reset_game(false)
	_check(game.missions.active, "classic runs roll missions when enabled")
	game.set_timed_mode(true)
	_check(not game.missions.active, "Time Attack runs have no missions")
	game._refresh_ui()
	_check(not game.mission_panel.visible, "Time Attack hides the mission panel")
	game.set_timed_mode(false)
	_check(game.missions.active, "leaving Time Attack rolls missions again")
	game.missions_enabled = false
	game.set_timed_mode(true)


func _test_countdown(game: DaiDaiGame) -> void:
	_start_timed(game)
	game.game_clock_ms = 30000.0
	game.set_paused(true)
	game._process(5.0)
	_check(is_equal_approx(game.game_clock_ms, 30000.0), "pausing freezes the countdown")
	game.set_paused(false)
	game.game_clock_ms = DaiDaiTimedMode.TIME_LIMIT_MS - 1000.0
	game._process(0.016)
	_check(not game.game_over, "the run continues while time is left")
	_check(game.hud.timer_label.text == "⏳  0:01", "countdown shows 0:01: %s" % game.hud.timer_label.text)
	_check(
		game.hud.timer_label.get_theme_color("font_color") == Color8(255, 80, 80),
		"low time turns the countdown red",
	)
	game.score = 840
	game.game_clock_ms = DaiDaiTimedMode.TIME_LIMIT_MS
	game._process(0.016)
	_check(game.game_over, "the run ends when the countdown reaches zero")
	var params := {"score": 840, "rank": "B", "hi": 840}
	var message := game.hud.message_label.text
	_check(message == game._t("over.timedNew", params), "time-up message shows score and rank: %s" % message)
	var share := game.meta_ui.share_text
	_check(share == game._t("timed.share", params), "time-up builds share text: %s" % share)
	_check(game.meta_ui.copy_button.visible, "time-up offers the copyable result")
	game.reset_game(false)


func _test_clock_beans(game: DaiDaiGame) -> void:
	var timed := game.timed_mode
	_start_timed(game)
	game.game_clock_ms = DaiDaiTimedMode.FIRST_CLOCK_MS - 1.0
	game._process(0.0)
	_check(timed.clocks.is_empty(), "no clock bean before the first spawn time")
	game.game_clock_ms = DaiDaiTimedMode.FIRST_CLOCK_MS
	game._process(0.0)
	_check(timed.clocks.size() == 1, "a clock bean spawns on schedule")
	var first_spawn_ms := game.game_clock_ms
	var scheduled_ms := timed.next_clock_ms
	_check(
		scheduled_ms >= first_spawn_ms + DaiDaiTimedMode.CLOCK_GAP_MIN_MS
		and scheduled_ms <= first_spawn_ms + DaiDaiTimedMode.CLOCK_GAP_MAX_MS,
		"the next clock bean is due 12-18 s after this one spawned",
	)
	var clock_cell := Vector2(timed.clocks[0]["x"], timed.clocks[0]["y"])
	_check(game._is_occupied(clock_cell), "clock beans block other spawns")
	_check(timed.get_child_count() == 1, "the clock bean is drawn")
	timed.next_clock_ms = game.game_clock_ms
	game._process(0.0)
	_check(timed.clocks.size() == DaiDaiTimedMode.MAX_CLOCKS, "only one clock bean at a time")
	timed.next_clock_ms = scheduled_ms

	var score_before := game.score
	var length_before := game.snake.cells.size() + game.growth_pending
	timed.clocks[0]["x"] = _cell_ahead(game).x
	timed.clocks[0]["y"] = _cell_ahead(game).y
	game._game_update()
	_check(timed.clocks.is_empty() and timed.get_child_count() == 0, "eating a clock bean removes it")
	_check(
		is_equal_approx(timed.deadline_ms, DaiDaiTimedMode.TIME_LIMIT_MS + DaiDaiTimedMode.CLOCK_BONUS_MS),
		"a clock bean adds five seconds",
	)
	_check(
		game.score == score_before and game.snake.cells.size() + game.growth_pending == length_before,
		"clock beans score nothing and do not grow the worm",
	)
	_check(
		is_equal_approx(timed.next_clock_ms, scheduled_ms),
		"eating a clock bean does not push back the next one",
	)

	game.game_clock_ms = timed.next_clock_ms
	game._process(0.0)
	_check(timed.clocks.size() == 1, "clock beans keep coming")
	scheduled_ms = timed.next_clock_ms
	game.game_clock_ms += DaiDaiTimedMode.CLOCK_LIFE_MS
	game._process(0.0)
	_check(timed.clocks.is_empty(), "uneaten clock beans expire")
	_check(
		is_equal_approx(timed.next_clock_ms, scheduled_ms),
		"an expiring clock bean does not push back the next one",
	)

	var ahead := _cell_ahead(game)
	timed.clocks.append({"x": ahead.x, "y": ahead.y, "expires_ms": game.game_clock_ms})
	game._game_update()
	_check(timed.clocks_eaten == 1, "an expired clock bean cannot be eaten")
	timed.clocks.clear()

	for _i in range(4):
		game._collect_clock(Vector2.ZERO)
	_check(
		game.achievements.is_unlocked("timed_clocks_5"),
		"five clock beans in one run unlock timed_clocks_5",
	)
	game.reset_game(false)
	_check(timed.clocks_eaten == 0 and is_equal_approx(timed.deadline_ms, DaiDaiTimedMode.TIME_LIMIT_MS), "restarting resets the clock")


## One long frame that crosses time-up: the tick before the deadline still eats,
## the tick after it must not score or collect a clock to extend the run.
func _test_time_up_mid_frame(game: DaiDaiGame) -> void:
	var timed := game.timed_mode
	_start_timed(game)
	var speed := game.player_one.speed_ms
	game.game_clock_ms = timed.deadline_ms - speed * 0.5
	game.player_one.accumulator_ms = speed * 0.75
	var step := game.snake.next_direction
	var first := DaiDaiRules.wrap_position(game.snake.cells[0] + step, game.cols, game.rows)
	var second := DaiDaiRules.wrap_position(first + step, game.cols, game.rows)
	game.bean_spawner.add_bean(first, 0, false)
	game.bean_spawner.add_bean(second, 0, false)
	timed.place_clock(second, game.game_clock_ms)
	var score_before := game.score
	var deadline_before := timed.deadline_ms
	# Ticks land 0.25 tick before and 0.75 tick after the deadline.
	game._process(speed * 1.5 / 1000.0)
	_check(game.game_over, "time-up mid-frame ends the run")
	_check(not game.bean_spawner.has_cell(first) and game.score > score_before, "the tick before time-up still eats")
	_check(game.bean_spawner.has_cell(second), "no bean is eaten after time-up")
	_check(
		timed.clocks.size() == 1 and timed.clocks_eaten == 0
		and is_equal_approx(timed.deadline_ms, deadline_before),
		"no clock bean is collected after time-up",
	)
	game.reset_game(false)


func _hit_shed_skin(game: DaiDaiGame) -> void:
	var ahead := _cell_ahead(game)
	game.shed_skin.append({"x": ahead.x, "y": ahead.y, "life": 600, "owner": 0})
	game._game_update()
	game.shed_skin.clear()


func _test_hit_costs_time(game: DaiDaiGame) -> void:
	game.set_mode(DaiDaiGame.MODE_HARD)
	_start_timed(game)
	var lives_before := game.lives
	game.game_clock_ms = 20000.0
	_hit_shed_skin(game)
	_check(not game.game_over, "a crash never ends a Time Attack run with time left, even on Hard")
	_check(game.lives == lives_before, "a crash costs no lives in Time Attack")
	_check(
		is_equal_approx(game.timed_mode.deadline_ms, DaiDaiTimedMode.TIME_LIMIT_MS - DaiDaiTimedMode.HIT_PENALTY_MS),
		"a crash costs ten seconds",
	)
	_check(game.is_invincible(), "a crash grants the usual invincibility")
	_hit_shed_skin(game)
	_check(
		is_equal_approx(game.timed_mode.deadline_ms, DaiDaiTimedMode.TIME_LIMIT_MS - DaiDaiTimedMode.HIT_PENALTY_MS),
		"invincibility also protects the clock",
	)
	game.invincible_until_ms = 0.0
	game.game_clock_ms = game.timed_mode.deadline_ms - 3000.0
	_hit_shed_skin(game)
	_check(game.game_over, "a crash that uses up the remaining time ends the run")
	_check(is_equal_approx(game.timed_mode.time_left_ms(game.game_clock_ms), 0.0), "the clock never goes negative")
	_start_timed(game)
	var head := game.snake.cells[0]
	game.game_clock_ms = 20000.0
	game._on_catfish_wave_crashed(head, 1.0)
	_check(
		not game.game_over and game.lives == lives_before
		and is_equal_approx(game.timed_mode.deadline_ms, DaiDaiTimedMode.TIME_LIMIT_MS - DaiDaiTimedMode.HIT_PENALTY_MS),
		"a catfish wave costs ten seconds, not a life, even on Hard",
	)
	game.set_mode(DaiDaiGame.MODE_NORMAL)
	game.set_timed_mode(true)


func _test_low_time_warning(game: DaiDaiGame) -> void:
	var timed := game.timed_mode
	_start_timed(game)
	timed.next_clock_ms = INF
	game.game_clock_ms = DaiDaiTimedMode.TIME_LIMIT_MS - DaiDaiTimedMode.WARNING_MS - 500.0
	game._process(0.0)
	_check(timed.last_warning_second < 0, "no warning above ten seconds")
	game.game_clock_ms += 600.0
	game._process(0.0)
	var low_text := game._t("fx.timeLow", {"sec": 10})
	_check(
		timed.last_warning_second == 10 and game.hud.effect_label.text == low_text,
		"the warning starts at ten seconds: %s" % game.hud.effect_label.text,
	)
	_check(game.hud.timer_tween != null, "low-time ticks pulse the countdown")
	game.hud.effect_label.text = ""
	game.game_clock_ms += 300.0
	game._process(0.0)
	_check(game.hud.effect_label.text.is_empty(), "the warning effect shows once per low-time stretch")
	game.game_clock_ms += 1000.0
	game._process(0.0)
	_check(timed.last_warning_second == 9, "the warning ticks every second")
	timed.add_clock_time()
	game._process(0.0)
	_check(timed.last_warning_second < 0, "a clock bean that lifts the time re-arms the warning")
	game.reset_game(false)


func _test_separate_high_score(game: DaiDaiGame) -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEMP_CONFIG))
	game.set_timed_mode(false)
	game.hi_score = 0
	game.score = 1000
	game._record_hi_score()
	game.set_timed_mode(true)
	_check(game.hi_score == 0, "Time Attack has its own high score")
	game.set_paused(false)
	game.score = 640
	game.game_clock_ms = DaiDaiTimedMode.TIME_LIMIT_MS
	game._process(0.0)
	_check(game.hud.message_label.text == game._t("over.timedNew", {"score": 640, "rank": "B", "hi": 640}), "a first Time Attack score is a new record")
	var config := ConfigFile.new()
	config.load(TEMP_CONFIG)
	_check(
		int(config.get_value("game", DaiDaiTimedMode.HI_SCORE_KEY, 0)) == 640
		and int(config.get_value("game", "hi_score", 0)) == 1000,
		"Time Attack records do not touch the classic record",
	)
	game.reset_game(true)
	game.score = 100
	game.game_clock_ms = DaiDaiTimedMode.TIME_LIMIT_MS
	game._process(0.0)
	_check(
		game.hud.message_label.text == game._t("over.timed", {"score": 100, "rank": "C", "hi": 640}),
		"a lower score shows the Time Attack best: %s" % game.hud.message_label.text,
	)
	game.set_timed_mode(false)
	_check(game.hi_score == 1000, "leaving Time Attack restores the classic record")


func _test_rank_achievement(game: DaiDaiGame) -> void:
	_start_timed(game)
	game.score = 1900
	game.game_clock_ms = DaiDaiTimedMode.TIME_LIMIT_MS
	game._process(0.0)
	_check(not game.achievements.is_unlocked("timed_rank_s"), "an A rank does not unlock timed_rank_s")
	game.reset_game(true)
	game.score = 2000
	game.game_clock_ms = DaiDaiTimedMode.TIME_LIMIT_MS
	game._process(0.0)
	_check(game.achievements.is_unlocked("timed_rank_s"), "an S rank unlocks timed_rank_s")
	game.reset_game(false)


func _test_exclusive_modes(game: DaiDaiGame) -> void:
	game.set_timed_mode(true)
	game.set_daily_mode(true, 20261204)
	_check(game.daily != null and not game.is_timed(), "the daily challenge leaves Time Attack")
	game.set_timed_mode(true)
	_check(game.daily == null and game.is_timed(), "Time Attack leaves the daily challenge")
	_check(game.versus_available(), "the test screen supports 2P")
	game.set_versus(true)
	_check(game.versus and not game.is_timed(), "2P leaves Time Attack")
	game.toggle_timed_mode()
	_check(game.versus and not game.is_timed(), "the 2P menu does not offer Time Attack")
	game.set_versus(false)
	game.set_timed_mode(true)
	game.set_paused(false)
	game.toggle_timed_mode()
	_check(game.is_timed() and game.has_started, "Time Attack cannot be toggled mid-run")
	game.set_timed_mode(false)


func _press_key(game: DaiDaiGame, keycode: Key) -> void:
	var key := InputEventKey.new()
	key.pressed = true
	key.keycode = keycode
	game.get_viewport().push_input(key)


func _pull_trigger(game: DaiDaiGame, value: float, device: int = 0) -> void:
	var motion := InputEventJoypadMotion.new()
	motion.device = device
	motion.axis = JOY_AXIS_TRIGGER_LEFT
	motion.axis_value = value
	game.get_viewport().push_input(motion)


func _test_menu_shortcuts(game: DaiDaiGame) -> void:
	var meta := game.meta_ui
	game.reset_game(false)
	_check(meta.timed_button.visible, "the start menu offers Time Attack")
	_check(meta.timed_button.text.ends_with(game._t("menu.timed")), "the button names Time Attack")
	_press_key(game, KEY_T)
	_check(game.is_timed(), "T switches to Time Attack")
	_check(meta.timed_button.text.ends_with(game._t("menu.classic")), "the button then offers Classic")
	_press_key(game, KEY_T)
	_check(not game.is_timed(), "T switches back to classic")
	_pull_trigger(game, 1.0)
	_check(game.is_timed(), "LT switches to Time Attack")
	_pull_trigger(game, 0.9)
	_check(game.is_timed(), "holding LT fires once")
	_pull_trigger(game, 0.0, 1)
	_pull_trigger(game, 0.9)
	_check(game.is_timed(), "another pad releasing LT does not re-arm a held trigger")
	_pull_trigger(game, 0.0)
	_pull_trigger(game, 1.0)
	_check(not game.is_timed(), "LT again switches back to classic")
	_pull_trigger(game, 0.0)
	# Where the Play Games leaderboard is shown, LT stays with it.
	game.hud.leaderboard_button.visible = true
	_pull_trigger(game, 1.0)
	_check(not game.is_timed(), "LT opens the leaderboard instead of Time Attack when it is shown")
	_pull_trigger(game, 0.0)
	game.hud.leaderboard_button.visible = false
	game.set_paused(false)
	_check(not meta.timed_button.visible, "the menu is hidden while playing")
	_press_key(game, KEY_T)
	_check(not game.is_timed(), "T does nothing mid-run")
	game.reset_game(false)
