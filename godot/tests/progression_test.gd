extends SceneTree

const TEMP_CONFIG := "user://progression_test.cfg"

var failures: Array[String] = []


func _initialize() -> void:
	call_deferred("_run")


func _check(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)


func _run() -> void:
	OS.set_environment("DAIDAI_TEST", "1")
	_test_daily_rules()
	_test_daily_records()
	_test_achievement_persistence()
	_test_translations()

	var packed_scene := load("res://scenes/Main.tscn") as PackedScene
	var main := packed_scene.instantiate()
	root.add_child(main)
	await process_frame
	var game := main as DaiDaiGame
	game.set_process(false)
	(game.audio as DaiDaiAudio).set_muted(true)
	_check(game.progress.path.is_empty(), "headless tests never write real progress")
	_test_menu(game)
	_test_daily_game(game)
	_test_daily_shed_bean_count(game)
	_test_daily_with_modes(game)
	_test_recent_systems(game)
	_test_daily_creature_streams_ignore_route(game)
	_test_achievement_hooks(game)
	_test_purple_rescue_needs_full_strength(game)
	await _test_daily_sky_streams(game)
	_test_daily_drops_follow_gameplay_clock(game)
	_test_daily_bean_landing_follows_gameplay_clock(game)
	_test_achievement_flush_and_secret(game)
	_test_meta_layout_and_shortcuts(game)
	_test_long_share_text_fits(game)

	# Let the heartbeat loop's fade-out finish so its playback is released.
	await create_timer(0.3).timeout
	main.free()
	packed_scene = null
	await process_frame
	if failures.is_empty():
		print("Godot progression test passed")
		quit()
	else:
		for failure in failures:
			push_error(failure)
		quit(1)


func _day_with(modifier: String) -> int:
	for offset in range(400):
		var key := DaiDaiDailyChallenge.date_key(
			Time.get_date_dict_from_unix_time(1767268800 + offset * 86400)
		)
		if DaiDaiDailyChallenge.modifier_for(key) == modifier:
			return key
	return 0


func _test_daily_rules() -> void:
	_check(
		DaiDaiDailyChallenge.date_key({"year": 2026, "month": 12, "day": 4}) == 20261204,
		"daily key is YYYYMMDD",
	)
	_check(DaiDaiDailyChallenge.previous_day(20260301) == 20260228, "previous day crosses months")
	_check(DaiDaiDailyChallenge.previous_day(20250101) == 20241231, "previous day crosses years")
	_check(
		DaiDaiDailyChallenge.modifier_for(20261204) == DaiDaiDailyChallenge.modifier_for(20261204),
		"modifier is deterministic per date",
	)
	for modifier in DaiDaiDailyChallenge.MODIFIERS:
		_check(_day_with(modifier) > 0, "every modifier is reachable from some date: %s" % modifier)
	var challenge := DaiDaiDailyChallenge.new(20261204)
	_check(challenge.date_label() == "12/04", "share date label is MM/DD")
	_check(
		challenge.seed_for("beans") == DaiDaiDailyChallenge.new(20261204).seed_for("beans")
		and challenge.seed_for("beans") != DaiDaiDailyChallenge.new(20261205).seed_for("beans"),
		"seeds are shared per day and differ between days",
	)
	challenge.modifier = "duo"
	_check(challenge.allowed_colors() == [0, 1], "duo day only allows red and blue")
	challenge.modifier = "no_purple"
	_check(not 4 in challenge.allowed_colors(), "no-purple day removes purple")
	challenge.modifier = "long"
	_check(
		challenge.start_length() == 30 and challenge.shed_every() == 20,
		"long day starts at 30 and sheds 20 beans later",
	)
	challenge.modifier = "fast_shed"
	_check(
		challenge.start_length() == DaiDaiRules.START_LENGTH and challenge.shed_every() == 10,
		"fast-shed day sheds every 10 beans",
	)
	challenge.modifier = "rain"
	_check(challenge.endless_rain(), "rain day rains all game")
	var magics: Array[int] = [0, 0, 3, 2]
	_check(
		DaiDaiDailyChallenge.magic_emojis(magics) == "🔴🔴🟠🟢",
		"share text lists triggered magics as color emoji",
	)


func _test_daily_records() -> void:
	var store := DaiDaiProgressStore.new("")
	var day1 := DaiDaiDailyChallenge.new(20261130)
	var first := day1.record_result(store, 100)
	_check(
		bool(first["is_new_best"]) and int(first["best"]) == 100 and int(first["streak"]) == 1,
		"first daily result starts a streak",
	)
	var replay := day1.record_result(store, 50)
	_check(
		not bool(replay["is_new_best"]) and int(replay["best"]) == 100 and int(replay["streak"]) == 1,
		"replaying the same day keeps the best and the streak",
	)
	var day2 := DaiDaiDailyChallenge.new(20261201)
	_check(int(day2.read_record(store)["streak"]) == 1, "yesterday's streak is still alive")
	_check(int(day2.record_result(store, 10)["streak"]) == 2, "consecutive days extend the streak")
	var day4 := DaiDaiDailyChallenge.new(20261203)
	_check(int(day4.read_record(store)["streak"]) == 0, "a missed day breaks the displayed streak")
	var restarted := day4.record_result(store, 10)
	_check(
		int(restarted["streak"]) == 1 and int(restarted["best_streak"]) == 2,
		"a missed day restarts the streak but keeps the best streak",
	)


func _test_achievement_persistence() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEMP_CONFIG))
	var config := ConfigFile.new()
	config.set_value("game", "hi_score", 123)
	config.save(TEMP_CONFIG)
	var tracker := DaiDaiAchievements.new(DaiDaiProgressStore.new(TEMP_CONFIG))
	var unlocked: Array[String] = []
	tracker.unlocked.connect(func(id: String) -> void: unlocked.append(id))
	tracker.start_run()
	tracker.record_magic(0, {"multiplier": 4})
	_check(not tracker.is_unlocked("red_x8"), "red x4 does not unlock red x8")
	tracker.record_magic(0, {"multiplier": 8})
	tracker.record_magic(0, {"multiplier": 16})
	_check(
		unlocked == ["first_magic", "red_x8"],
		"achievements unlock once each and in order: %s" % [unlocked],
	)
	for i in range(3):
		tracker.record_bean(false)
	tracker.flush()
	var reloaded := DaiDaiAchievements.new(DaiDaiProgressStore.new(TEMP_CONFIG))
	_check(reloaded.is_unlocked("red_x8"), "unlocked achievements persist")
	_check(reloaded.progress_value("beans_1000") == 3, "lifetime progress persists")
	var verify := ConfigFile.new()
	verify.load(TEMP_CONFIG)
	_check(int(verify.get_value("game", "hi_score", 0)) == 123, "saving progress keeps the hi score")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEMP_CONFIG))

	var ids := {}
	for definition in DaiDaiAchievements.DEFINITIONS:
		ids[definition["id"]] = true
	_check(ids.size() == DaiDaiAchievements.DEFINITIONS.size(), "achievement IDs are unique")
	_check(ids.size() >= 20, "about twenty achievements are defined")


func _test_translations() -> void:
	var parsed = JSON.parse_string(FileAccess.get_file_as_string("res://assets/i18n.json"))
	var keys: Array[String] = [
		"menu.daily", "menu.classic", "menu.achievements", "menu.copy", "menu.copied",
		"daily.banner", "daily.share", "over.daily", "over.dailyNew", "ach.unlocked", "ach.secret",
	]
	for modifier in DaiDaiDailyChallenge.MODIFIERS:
		keys.append("daily.mod.%s" % modifier)
	for definition in DaiDaiAchievements.DEFINITIONS:
		keys.append("ach.%s.name" % definition["id"])
		keys.append("ach.%s.desc" % definition["id"])
	for locale in parsed:
		for key in keys:
			_check((parsed[locale] as Dictionary).has(key), "%s has %s" % [locale, key])


func _test_menu(game: DaiDaiGame) -> void:
	var meta := game.meta_ui
	game.reset_game(false)
	_check(meta.menu_row.visible and meta.daily_button.visible, "start screen shows the meta menu")
	meta.open_wall()
	_check(meta.wall_list.get_child_count() == DaiDaiAchievements.DEFINITIONS.size(), "wall lists every achievement")
	var first_row := meta.wall_list.get_child(0)
	var frog_status := meta.wall_list.get_node("frog_scare/Status") as Label
	var frog_was_unlocked := game.achievements.is_unlocked("frog_scare")
	meta.close_wall()
	game.achievements.record_event("frog_scare")
	meta.open_wall()
	_check(meta.wall_list.get_child(0) == first_row, "reopening the wall reuses its rows instead of rebuilding")
	_check(
		frog_was_unlocked or frog_status.text == "✅",
		"a reused wall row reflects achievements unlocked since the last open",
	)
	_check(not meta.menu_row.visible, "wall hides the menu row")
	game._steer(Vector2.RIGHT)
	_check(game.paused and not game.has_started, "steering does not start a run behind the wall")
	meta.close_wall()
	_check(meta.menu_row.visible, "closing the wall restores the menu")
	if not frog_was_unlocked:
		# Relock so the later frog_scared hook test still proves a real unlock.
		game.achievements._unlocked.erase("frog_scare")
		game.achievements._dirty = true
		game.achievements.flush()
	game.set_paused(false)
	_check(not meta.menu_row.visible, "menu is hidden while playing")
	game.toggle_daily_mode()
	_check(game.daily == null and game.has_started, "daily toggle never interrupts a running game")
	game.reset_game(false)


func _test_daily_game(game: DaiDaiGame) -> void:
	var spawner := game.bean_spawner
	var full_size: Vector2 = game.hud.ui_root.size
	_resize_ui(game, Vector2(1280.0, 720.0))
	game.set_daily_mode(true, _day_with("duo"))
	_check(game.meta_ui.daily_banner.visible, "daily mode shows the daily banner")
	_check(
		game.lives == DaiDaiGame.DAILY_LIVES and not game.hud.mode_button.visible,
		"daily runs use fixed lives and hide the mode picker",
	)
	_resize_ui(game, full_size)
	var layout := _bean_layout(spawner)
	var first_drop := game.next_sky_drop_ms
	for bean in spawner.beans:
		_check(int(bean["color"]) in [0, 1], "duo day spawns only red and blue beans")
	_check(spawner.allowed_color(4) in [0, 1], "duo day remaps falling bean colors")
	game.reset_game(false)
	_check(_bean_layout(spawner) == layout, "daily bean layout is reproducible")
	_check(is_equal_approx(game.next_sky_drop_ms, first_drop), "daily sky-drop timing is reproducible")

	game.set_daily_mode(true, _day_with("long"))
	_check(
		game.growth_pending == 25 and game.start_length == 30,
		"long day grows to length 30 from the start",
	)

	game.set_daily_mode(true, _day_with("rain"))
	game.score = 0
	game._eat_bean({"x": 1.0, "y": 1.0, "color": 0})
	_check(game.score == 15, "rain day gives the rain bonus all game")

	game.set_daily_mode(true, 20261204)
	game.set_paused(false)
	game.score = 380
	var magics: Array[int] = [0, 0, 3, 2]
	game.achievements.run_magics = magics
	game._finish_game()
	var share := game.meta_ui.share_text
	_check(
		"12/04" in share and "380" in share and share.ends_with("🔴🔴🟠🟢"),
		"daily game over builds share text: %s" % share,
	)
	_check(
		game.meta_ui.copy_button.visible and game.meta_ui.share_label.visible,
		"daily game over offers the copyable share text",
	)
	_check(game.daily_best == 380, "daily best is tracked")
	_check(game.achievements.is_unlocked("first_daily"), "finishing a daily unlocks first_daily")
	game.toggle_daily_mode()
	_check(game.daily == null, "game over allows switching back to classic")
	_check(
		spawner.allowed_colors.is_empty()
		and game.shed_length == DaiDaiGame.SHED_LENGTH
		and game.growth_pending == 0
		and not game.seeded_run
		and not game.endless_rain,
		"classic mode restores the normal rules",
	)
	_check(not game.meta_ui.daily_banner.visible, "classic mode hides the daily banner")
	for i in range(10):
		game._eat_bean({"x": 1.0, "y": 1.0, "color": i % 4})
	_check(game.growth_pending == 10, "classic mode does not shed after 10 beans")
	game.reset_game(false)


## Feeds one bean per tick through _game_update() and returns the bean counts at
## which the worm molted.
func _shed_bean_counts(game: DaiDaiGame, beans: int) -> Array[int]:
	var spawner := game.bean_spawner
	var sheds: Array[int] = []
	game.god_mode = true
	for i in range(beans):
		while not spawner.beans.is_empty():
			spawner.remove_at(0)
		game.mushrooms.clear()
		game.gold_beans.clear()
		var target := DaiDaiRules.wrap_position(
			game.snake.cells[0] + game.snake.next_direction, game.cols, game.rows,
		)
		spawner.add_bean(target, i % 4, false)
		game._game_update()
		if not game.shed_skin.is_empty():
			sheds.append(game.beans_eaten)
			game.shed_skin.clear()
	game.god_mode = false
	return sheds


func _test_daily_shed_bean_count(game: DaiDaiGame) -> void:
	game.set_daily_mode(true, _day_with("fast_shed"))
	var fast := _shed_bean_counts(game, 20)
	_check(fast == [10, 20], "fast-shed day molts on every 10th eaten bean: %s" % [fast])
	game.set_daily_mode(true, _day_with("duo"))
	var normal := _shed_bean_counts(game, 20)
	_check(normal == [20], "other daily days molt on the 20th eaten bean: %s" % [normal])
	game.set_daily_mode(false)


func _test_achievement_hooks(game: DaiDaiGame) -> void:
	var tracker := game.achievements
	game.reset_game(false)
	for _i in range(3):
		game.trigger_magic(0)
	_check(tracker.is_unlocked("red_x8"), "stacking red to x8 unlocks red_x8")
	var toasts: Array[String] = [game.meta_ui.toast_label.text]
	toasts.append_array(game.meta_ui.toast_queue)
	var red_name := game._t("ach.red_x8.name")
	_check(
		toasts.any(func(text: String) -> bool: return red_name in text),
		"unlocking shows a toast",
	)

	var projectile := {}
	for _i in range(10):
		game._count_laser_hit(projectile)
	_check(tracker.is_unlocked("laser_10"), "one laser converting 10 objects unlocks laser_10")

	game.game_clock_ms = 5000.0
	game._eat_bean({"x": 1.0, "y": 1.0, "color": 1, "sky_landed_ms": 3000.0})
	_check(not tracker.is_unlocked("sky_catch"), "late sky-drop catches do not count")
	var cell := game._find_free_cell(100)
	game.sky_drop_cells.append(Vector2(cell))
	game._on_falling_bean_landed(Vector2(cell), 1)
	var landed: Dictionary = game.bean_spawner.beans.back()
	_check(landed.has("sky_landed_ms"), "sky-dropped beans remember when they landed")
	game.game_clock_ms = float(landed["sky_landed_ms"]) + 600.0
	game._eat_bean(landed)
	_check(tracker.is_unlocked("sky_catch"), "eating a sky drop within 1s unlocks sky_catch")

	game.activate_god_mode()
	for _i in range(10):
		tracker.record_gold()
	_check(not tracker.is_unlocked("gold_10"), "god mode suspends achievements")
	game.reset_game(false)
	_check(not tracker.suspended, "a new run lifts the god-mode suspension")

	game.reset_game(false)
	game.score = 200
	game._game_update()
	_check(tracker.is_unlocked("pacifist_200"), "200 points without magic unlocks pacifist_200")
	game.reset_game(false)


func _test_purple_rescue_needs_full_strength(game: DaiDaiGame) -> void:
	var original := game.achievements
	var fresh := DaiDaiAchievements.new(DaiDaiProgressStore.new(""))
	game.achievements = fresh
	game.reset_game(false)
	game.growth_pending = game.shed_length - 4 - game.snake.cells.size()
	game.trigger_magic(4, DaiDaiRules.SEQUENCE_STRENGTH, false)
	_check(
		not fresh.is_unlocked("purple_rescue"),
		"a half-strength purple from a chain does not unlock purple_rescue",
	)
	game.growth_pending = game.shed_length - 4 - game.snake.cells.size()
	game.trigger_magic(4)
	_check(fresh.is_unlocked("purple_rescue"), "a full purple while racing unlocks purple_rescue")
	game.achievements = original
	game.reset_game(false)


func _test_achievement_flush_and_secret(game: DaiDaiGame) -> void:
	var tracker := game.achievements
	game.reset_game(false)
	tracker.record_bean(false)
	_check(tracker._dirty, "eating a bean leaves lifetime progress pending")
	game._set_application_focus(false)
	_check(not tracker._dirty, "losing focus flushes pending achievement progress")
	game.set_paused(false)

	game.activate_god_mode()
	tracker.record_secret("secret_meteor")
	_check(not tracker.is_unlocked("secret_meteor"), "god mode suspends secret achievements")
	game.reset_game(false)


func _press_key(game: DaiDaiGame, keycode: Key) -> void:
	var key := InputEventKey.new()
	key.pressed = true
	key.keycode = keycode
	game.get_viewport().push_input(key)


func _test_meta_layout_and_shortcuts(game: DaiDaiGame) -> void:
	var meta := game.meta_ui
	game.set_daily_mode(true, 20261204)
	game.set_paused(false)
	game._finish_game()
	var full_size: Vector2 = game.hud.ui_root.size
	for screen in [Vector2(844.0, 390.0), Vector2(360.0, 640.0), Vector2(1280.0, 720.0)]:
		_resize_ui(game, screen)
		var row := Rect2(meta.menu_row.position, Vector2(meta.menu_row.size.x, meta._flow_height(meta.menu_row.size.x)))
		var bottom_limit: float = (
			meta.daily_banner.position.y if meta.daily_banner.visible else game.hud.instructions.position.y
		)
		var overlaps_hud := false
		for button in [game.hud.restart_button, game.hud.mode_button]:
			if (button as Control).visible and (button as Control).get_rect().intersects(row):
				overlaps_hud = true
		_check(
			row.position.y >= 0.0
			and row.end.y <= bottom_limit
			and not overlaps_hud
			and meta.share_label.position.y + meta.share_label.size.y <= row.position.y,
			"game-over menu stays on a %s screen: %s" % [screen, row],
		)
	_resize_ui(game, full_size)

	_press_key(game, KEY_C)
	_check(meta.copy_button.text.ends_with(game.hud.translate("menu.copied")), "C copies the share text")
	_press_key(game, KEY_E)
	_check(meta.is_wall_open(), "E opens the achievements wall")
	_press_key(game, KEY_E)
	_check(not meta.is_wall_open(), "E closes the achievements wall")
	_press_key(game, KEY_Q)
	_check(game.daily == null, "Q switches the game-over menu back to classic")
	game.reset_game(false)


func _test_long_share_text_fits(game: DaiDaiGame) -> void:
	var meta := game.meta_ui
	game.set_daily_mode(true, 20261204)
	game.set_paused(false)
	game._finish_game()
	var magics: Array[int] = []
	for i in range(DaiDaiDailyChallenge.MAX_SHARE_MAGICS):
		magics.append(i)
	var text := "DaiDai Daily 12/04 | 123456 | %s" % DaiDaiDailyChallenge.magic_emojis(magics)
	meta.set_share_text(text)
	var full_size: Vector2 = game.hud.ui_root.size
	var screen := Vector2(360.0, 640.0)
	_resize_ui(game, screen)
	var label := meta.share_label.get_rect()
	_check(
		meta.share_label.visible and label.position.x >= 0.0 and label.end.x <= screen.x
		and label.end.y <= meta.menu_row.position.y,
		"a 12-magic share result stays on a narrow screen: %s" % label,
	)
	_check(meta.share_text == text, "the clipboard share text keeps every magic emoji")
	_resize_ui(game, full_size)
	game.set_daily_mode(false)
	game.reset_game(false)


func _test_daily_with_modes(game: DaiDaiGame) -> void:
	game.mode = DaiDaiGame.MODE_DAIDAI
	game.set_daily_mode(true, 20261204)
	_check(not game.has_unlimited_lives(), "daily runs can end even in Daidai mode")
	var mode_before := game.mode
	game.cycle_mode()
	_check(game.mode == mode_before and game.daily != null, "mode cannot change during a daily")
	game.hi_score = 0
	game.set_paused(false)
	game.score = 999
	game.set_paused(true)
	_check(game.hi_score == 0, "pausing a daily run does not record the mode high score")
	game.set_daily_mode(false)
	_check(game.hi_score == 0, "leaving a daily run does not record the mode high score")
	game.reset_game(false)
	_check(game.achievements.unlimited_lives, "Daidai mode skips score and survival goals")
	var fresh := DaiDaiAchievements.new(DaiDaiProgressStore.new(""))
	fresh.unlimited_lives = game.achievements.unlimited_lives
	fresh.record_state(5000, 50, 600)
	_check(not fresh.is_unlocked("score_2000"), "Daidai mode cannot farm score achievements")
	game.mode = DaiDaiGame.MODE_NORMAL
	game.reset_game(false)


func _test_daily_creature_streams_ignore_route(game: DaiDaiGame) -> void:
	var creatures := game.creatures
	var fish := DaiDaiPondCreatures.Kind.FISH
	var turtle := DaiDaiPondCreatures.Kind.TURTLE
	game.set_daily_mode(true, _day_with("duo"))
	var turtle_delays: Array[float] = []
	var fish_spawned: Array[bool] = []
	for fish_busy in [false, true]:
		game.reset_game(false)
		if fish_busy:
			creatures.spawn_fish()
		creatures.next_spawn[DaiDaiPondCreatures.Kind.DRAGONFLY] = INF
		creatures.next_spawn[DaiDaiPondCreatures.Kind.FROG] = INF
		creatures.clock = maxf(float(creatures.next_spawn[fish]), float(creatures.next_spawn[turtle]))
		var before := creatures.creatures.size()
		creatures._update_schedule()
		fish_spawned.append(creatures.count(fish) == 1 and creatures.creatures.size() == before + 2)
		turtle_delays.append(float(creatures.next_spawn[turtle]) - creatures.clock)
	_check(
		fish_spawned == [true, false] and is_equal_approx(turtle_delays[0], turtle_delays[1]),
		"a skipped daily fish spawn does not shift the turtle schedule: %s %s" % [fish_spawned, turtle_delays],
	)

	var order: Array[int] = []
	for _attempt in range(2):
		var items: Array[int] = [0, 1, 2, 3, 4, 5, 6, 7]
		creatures.rng.seed = 1234
		creatures._shuffle(items)
		order.append_array(items)
	_check(order.slice(0, 8) == order.slice(8), "frog targets shuffle with the seeded creature stream")
	game.set_daily_mode(false)
	game.reset_game(false)


func _test_recent_systems(game: DaiDaiGame) -> void:
	var creatures := game.creatures
	var tracker := game.achievements
	# Creatures are seeded per day: lethal turtles and bean-moving frogs/fish must match.
	game.set_daily_mode(true, _day_with("duo"))
	var schedule: Dictionary = creatures.next_spawn.duplicate()
	game.creatures.rng.randomize()
	game.reset_game(false)
	_check(
		creatures.next_spawn == schedule
		and creatures.rng.seed == game.daily.seed_for("creatures"),
		"daily creature schedule and stream are reproducible",
	)
	_check(
		creatures.schedule_seed == game.daily.seed_for("creature_schedule")
		and creatures.schedule_rngs.size() == DaiDaiPondCreatures.SCHEDULE.size(),
		"daily creatures keep timing on their own per-kind streams",
	)
	game.set_daily_mode(true, _day_with("pond_party"))
	var fish_first: Array = DaiDaiPondCreatures.SCHEDULE[DaiDaiPondCreatures.Kind.FISH]
	_check(
		is_equal_approx(creatures.schedule_scale, 0.5)
		and float(creatures.next_spawn[DaiDaiPondCreatures.Kind.FISH]) <= float(fish_first[1]) * 0.5,
		"pond party brings creatures twice as often",
	)
	game.set_daily_mode(false)
	_check(
		creatures.schedule_seed == 0
		and creatures.schedule_rngs.is_empty()
		and is_equal_approx(creatures.schedule_scale, 1.0),
		"classic restores the normal creature schedule",
	)

	# Mixed-color chains are logged once (not as their half-strength magics).
	game.reset_game(false)
	game.trigger_sequence_combo({"kind": "duet", "colors": [0, 1]}, 0, false)
	_check(tracker.run_magics == [6], "a duet logs one chain entry: %s" % [tracker.run_magics])
	_check(tracker.is_unlocked("first_chain"), "any mixed chain unlocks first_chain")
	game.trigger_sequence_combo({"kind": "rainbow", "colors": [0, 1, 2, 3, 4]}, 25, false)
	_check(tracker.is_unlocked("rainbow_chain"), "a rainbow chain unlocks rainbow_chain")
	_check(
		DaiDaiDailyChallenge.magic_emojis(tracker.run_magics) == "🎶🌈",
		"share text shows chains as their own emoji",
	)
	var fresh := DaiDaiAchievements.new(DaiDaiProgressStore.new(""))
	fresh.record_chain("mix", 10)
	fresh.record_state(250, 5, 10)
	_check(
		fresh.is_unlocked("recipes_10") and not fresh.is_unlocked("pacifist_200"),
		"recipe discoveries count and chains break the no-magic run",
	)

	# Creature and lives events.
	creatures.dragonfly_bonus.emit(Vector2.ZERO, DaiDaiPondCreatures.DRAGONFLY_BONUS)
	_check(tracker.is_unlocked("dragonfly_snack"), "eating a dragonfly's bean unlocks dragonfly_snack")
	creatures.frog_scared.emit(Vector2.ZERO)
	_check(tracker.is_unlocked("frog_scare"), "scaring a frog unlocks frog_scare")
	game._collect_mushroom(game.snake.cells[0])
	_check(tracker.is_unlocked("oneup"), "collecting a 1UP mushroom unlocks oneup")

	game.mode = DaiDaiGame.MODE_HARD
	game.set_daily_mode(true, 20261204)
	_check(not tracker.hard_mode, "daily runs never count as Hard mode")
	game.set_daily_mode(false)
	_check(tracker.hard_mode, "Hard mode runs track hard_500")
	tracker.record_state(500, 5, 30)
	_check(tracker.is_unlocked("hard_500"), "500 points in Hard mode unlocks hard_500")
	game.mode = DaiDaiGame.MODE_NORMAL
	game.reset_game(false)


func _resize_ui(game: DaiDaiGame, screen: Vector2) -> void:
	game.hud.ui_root.size = screen
	game.meta_ui.size = screen
	game.hud._apply_responsive_layout()
	game._refresh_ui()


func _bean_layout(spawner: DaiDaiBeanSpawner) -> Array:
	var layout := []
	for bean in spawner.beans:
		layout.append([bean["x"], bean["y"], bean["color"]])
	return layout


func _sky_drop_schedule(game: DaiDaiGame, fill_board: bool) -> Array:
	game.reset_game(false)
	if fill_board:
		for x in range(game.cols):
			for y in range(game.rows):
				game.shed_skin.append({"x": x, "y": y, "life": DaiDaiGame.SHED_VISUAL_LIFE})
	var schedule := []
	for _i in range(4):
		game.game_clock_ms = game.next_sky_drop_ms
		game._update_sky_drop()
		schedule.append(game.next_sky_drop_ms)
	schedule.append(game.sky_rng.state)
	game.shed_skin.clear()
	return schedule


func _test_daily_sky_streams(game: DaiDaiGame) -> void:
	game.set_daily_mode(true, 20261204)
	_check(
		_sky_drop_schedule(game, false) == _sky_drop_schedule(game, true),
		"daily sky-drop schedule ignores board occupancy",
	)
	var effects := game.effects
	game.reset_game(false)
	var effects_state := effects.rng.state
	game._spawn_falling_bean(Vector2(1, 1), 0)
	var first: Dictionary = effects.falling_beans.back()
	var first_fall := [(first["node"] as Node3D).position.y, first["gravity"]]
	_check(effects.rng.state == effects_state, "daily falling beans leave the cosmetic RNG alone")
	game.reset_game(false)
	game._spawn_falling_bean(Vector2(1, 1), 0)
	var second: Dictionary = effects.falling_beans.back()
	_check(
		first_fall == [(second["node"] as Node3D).position.y, second["gravity"]],
		"daily falling beans fall the same way every run",
	)
	game.set_daily_mode(false)
	game.reset_game(false)
	# Let the cancelled delayed sky drops resume and exit before teardown.
	await create_timer(0.6).timeout


func _test_daily_drops_follow_gameplay_clock(game: DaiDaiGame) -> void:
	var effects := game.effects
	var spawner := game.bean_spawner
	game.set_daily_mode(true, 20261204)
	game.reset_game(true)
	game.speed_ms = 1.0e9
	var cell := game._find_free_cell(30)
	game._spawn_delayed_specific_bean(cell, 0, 0.2)
	game.set_paused(true)
	for _i in range(60):
		game._process(0.05)
		effects._process(0.05)
	_check(
		effects.falling_beans.is_empty() and not spawner.has_cell(Vector2(cell)),
		"paused daily runs hold delayed sky drops",
	)
	game.set_paused(false)
	game._process(0.25)
	_check(effects.falling_beans.size() == 1, "daily sky drops spawn after gameplay delay")
	game.set_paused(true)
	for _i in range(60):
		game._process(0.05)
		effects._process(0.05)
	_check(
		effects.falling_beans.size() == 1 and not spawner.has_cell(Vector2(cell)),
		"paused daily runs freeze falling beans",
	)
	game.set_paused(false)
	for _i in range(60):
		game._process(0.05)
	_check(
		effects.falling_beans.is_empty() and spawner.has_cell(Vector2(cell)),
		"daily falling beans land on gameplay time",
	)
	game.set_daily_mode(false)
	game.reset_game(false)
	_check(not effects.gameplay_driven_falls, "classic runs keep real-time falls")


func _test_daily_bean_landing_follows_gameplay_clock(game: DaiDaiGame) -> void:
	var spawner := game.bean_spawner
	game.set_daily_mode(true, 20261204)
	game.reset_game(true)
	game.speed_ms = 1.0e9
	var cell := Vector2(game._find_free_cell(30))
	spawner.add_bean(cell, 0, true)
	var bean: Dictionary = spawner.beans[spawner.index_at(cell)]
	game.set_paused(true)
	for _i in range(10):
		game._process(1.0)
		spawner._process(1.0)
	_check(
		float(bean["drop_phase"]) == 1.0 and not game.creatures._is_landed(bean),
		"paused daily runs keep dropping beans out of creature reach",
	)
	game.set_paused(false)
	for _i in range(20):
		game._process(0.05)
	_check(game.creatures._is_landed(bean), "daily dropping beans land on gameplay time")
	game.set_daily_mode(false)
	game.reset_game(false)
	_check(not spawner.gameplay_driven_drops, "classic runs keep real-time bean drops")
	spawner.add_bean(cell, 0, true)
	bean = spawner.beans[spawner.index_at(cell)]
	game.set_paused(true)
	spawner._process(1.0)
	_check(game.creatures._is_landed(bean), "classic dropping beans land via spawner process")
	game.set_paused(false)
