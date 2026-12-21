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
	_test_mission_rolls()
	_test_mission_progress()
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
	_test_missions_in_game(game)
	_test_mission_modes(game)
	_test_mission_panel(game)
	_test_mission_ui_resize_and_toast(game)
	_test_score_mission_reconciles(game)
	_test_fish_tag_survives_rainbow(game)
	_test_fish_tag_survives_laser(game)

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
	keys.append_array(
		["mission.title", "mission.done", "mission.sweep", "mission.sweepReward", "mission.reward.oneup"],
	)
	for mission in DaiDaiMissions.POOL:
		keys.append("mission.%s" % mission["id"])
	for locale in parsed:
		for key in keys:
			_check((parsed[locale] as Dictionary).has(key), "%s has %s" % [locale, key])
		for mission in DaiDaiMissions.POOL:
			if (mission["goals"] as Array).max() > 1:
				_check(
					"{n}" in str((parsed[locale] as Dictionary).get("mission.%s" % mission["id"], "")),
					"%s mission.%s shows its goal" % [locale, mission["id"]],
				)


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


func _test_mission_rolls() -> void:
	var picker := RandomNumberGenerator.new()
	var all_ok := true
	for seed_value in range(200):
		for tier in [DaiDaiMissions.TIER_EASY, DaiDaiMissions.TIER_NORMAL, DaiDaiMissions.TIER_HARD]:
			picker.seed = seed_value
			var rolled := DaiDaiMissions.roll(picker, tier)
			var categories := {}
			var last_category := -1
			for mission in rolled:
				categories[mission["category"]] = true
				var category := DaiDaiMissions.CATEGORIES.find(mission["category"])
				all_ok = all_ok and category > last_category
				last_category = category
			all_ok = all_ok and rolled.size() == DaiDaiMissions.MISSION_COUNT and categories.size() == 3
	_check(all_ok, "every roll has three missions from different categories, listed in order")
	picker.seed = 42
	var first := DaiDaiMissions.roll(picker, DaiDaiMissions.TIER_NORMAL)
	picker.seed = 42
	_check(first == DaiDaiMissions.roll(picker, DaiDaiMissions.TIER_NORMAL), "rolls are deterministic per seed")

	var duo: Array[int] = [0, 1]
	var duo_seen := {}
	var rain_seen := {}
	for seed_value in range(300):
		picker.seed = seed_value
		for mission in DaiDaiMissions.roll(picker, DaiDaiMissions.TIER_NORMAL, duo, "duo"):
			duo_seen[mission["id"]] = true
		picker.seed = seed_value
		for mission in DaiDaiMissions.roll(picker, DaiDaiMissions.TIER_NORMAL, [], "rain"):
			rain_seen[mission["id"]] = true
	for impossible in ["rainbow", "gold", "laser", "regrow", "purple_rescue", "magics"]:
		_check(not duo_seen.has(impossible), "duo day never rolls %s" % impossible)
	_check(duo_seen.has("red_boost") and duo_seen.has("duet"), "duo day still rolls red and blue missions")
	_check(not rain_seen.has("rain_beans"), "the endless-rain day skips the rain mission")

	var tracker := DaiDaiMissions.new()
	picker.seed = 7
	var overlap := false
	for _run in range(30):
		var previous: Array = tracker.missions.map(func(m: Dictionary) -> String: return m["id"])
		tracker.start(picker, DaiDaiMissions.TIER_NORMAL)
		for mission in tracker.missions:
			overlap = overlap or previous.has(mission["id"])
	_check(not overlap, "classic runs never repeat the previous run's missions")

	for definition in DaiDaiMissions.POOL:
		var goals: Array = definition["goals"]
		_check(
			int(goals[0]) <= int(goals[1]) and int(goals[1]) <= int(goals[2]) and int(goals[0]) >= 1,
			"%s goals grow with difficulty" % definition["id"],
		)
	tracker.start(picker, DaiDaiMissions.TIER_HARD)
	_check(
		tracker.reward_scale == 2
		and int(tracker.missions[0]["reward"])
		== int(DaiDaiMissions.definition(tracker.missions[0]["id"])["reward"]) * 2
		and int(tracker.missions[0]["goal"])
		== int(DaiDaiMissions.definition(tracker.missions[0]["id"])["goals"][2]),
		"Hard mode uses the hard goals and doubles rewards",
	)


func _test_mission_progress() -> void:
	var tracker := DaiDaiMissions.new()
	var events: Array[String] = []
	tracker.completed.connect(func(index: int) -> void: events.append("done:%d" % index))
	tracker.swept.connect(func() -> void: events.append("swept"))
	tracker.set_missions(
		[
			DaiDaiMissions.definition("red_boost"),
			DaiDaiMissions.definition("chains"),
			DaiDaiMissions.definition("magics"),
		],
	)
	tracker.record_magic(0, {"multiplier": 2})
	tracker.record_magic(0, {"multiplier": 2})
	_check(
		int(tracker.missions[0]["progress"]) == 2 and int(tracker.missions[2]["progress"]) == 1,
		"red boost tracks the best multiplier and magics count distinct colors",
	)
	tracker.suspended = true
	tracker.record_magic(0, {"multiplier": 8})
	_check(int(tracker.missions[0]["progress"]) == 2, "suspended missions ignore progress")
	tracker.suspended = false
	tracker.record_magic(0, {"multiplier": 4})
	tracker.record_magic(0, {"multiplier": 16})
	_check(events == ["done:0"], "a mission completes exactly once: %s" % [events])
	for _i in range(3):
		tracker.record_chain("duet")
	tracker.record_magic(1)
	tracker.record_magic(3)
	_check(
		events == ["done:0", "done:1", "done:2", "swept"] and tracker.all_done(),
		"the sweep fires once after the last mission: %s" % [events],
	)
	tracker.record("chains", 5)
	_check(events.size() == 4, "finished missions stay quiet")
	tracker.clear()
	tracker.record("chains")
	_check(not tracker.active and tracker.missions.is_empty(), "cleared missions stay inactive")


func _set_missions(game: DaiDaiGame, ids: Array[String]) -> void:
	var definitions: Array[Dictionary] = []
	for id in ids:
		definitions.append(DaiDaiMissions.definition(id))
	game.missions.set_missions(definitions)
	game._refresh_ui()


func _test_missions_in_game(game: DaiDaiGame) -> void:
	var missions := game.missions
	var tracker := game.achievements
	game.missions_enabled = true
	game.mode = DaiDaiGame.MODE_NORMAL
	game.reset_game(false)
	_check(
		missions.active and missions.missions.size() == 3
		and missions.tier == DaiDaiMissions.TIER_NORMAL,
		"a classic Normal run rolls three Normal missions",
	)
	game.set_paused(false)
	_set_missions(game, ["rain_beans", "duet", "dragonfly"])
	game.player_one.is_raining = true
	var score_before := game.score
	# Four colors in rotation never form a same-color magic or a chain.
	for i in range(8):
		game._eat_bean({"x": 1.0, "y": 1.0, "color": i % 4})
	game.player_one.is_raining = false
	_check(
		bool(missions.missions[0]["done"]) and game.score == score_before + 8 * 15 + 80,
		"eating 8 beans in the rain completes the mission and pays its reward: %d" % (game.score - score_before),
	)
	var toasts: Array[String] = [game.meta_ui.toast_label.text]
	toasts.append_array(game.meta_ui.toast_queue)
	var name := game.mission_panel.mission_text(missions.missions[0])
	_check(
		toasts.any(func(text: String) -> bool: return name in text and "+80" in text),
		"completing a mission shows a toast with its reward: %s" % [toasts],
	)
	game.trigger_sequence_combo({"kind": "duet", "colors": [0, 1]}, 0, false)
	_check(bool(missions.missions[1]["done"]), "a duet completes the duet mission")
	game.lives = 2
	game.creatures.dragonfly_bonus.emit(Vector2.ZERO, DaiDaiPondCreatures.DRAGONFLY_BONUS)
	_check(not bool(missions.missions[2]["done"]), "one dragonfly bean is not enough on Normal")
	score_before = game.score
	game.creatures.dragonfly_bonus.emit(Vector2.ZERO, DaiDaiPondCreatures.DRAGONFLY_BONUS)
	_check(
		missions.all_done() and game.lives == 3 and game.score == score_before + 80,
		"sweeping all missions in Normal mode pays a 1UP",
	)
	_check(tracker.is_unlocked("mission_sweep"), "sweeping all missions unlocks mission_sweep")
	game.lives = DaiDaiGame.MAX_LIVES
	_set_missions(game, ["frog"])
	score_before = game.score
	game.creatures.frog_scared.emit(Vector2.ZERO)
	_check(
		game.lives == DaiDaiGame.MAX_LIVES
		and game.score == score_before + 80 + DaiDaiGame.MUSHROOM_FULL_LIVES_SCORE,
		"the sweep 1UP turns into score at full lives",
	)

	_set_missions(game, ["fish", "gold", "laser"])
	game._eat_bean({"x": 1.0, "y": 1.0, "color": 0, "fish_bumped": true})
	game._count_laser_hit({})
	var head := game.snake.cells[0]
	var target := DaiDaiRules.wrap_position(head + game.snake.next_direction, game.cols, game.rows)
	game.gold_beans.append({"x": target.x, "y": target.y, "life": DaiDaiGame.GOLD_LIFE})
	game.god_mode = true
	game._game_update()
	game.god_mode = false
	_check(
		int(missions.missions[0]["progress"]) == 1
		and int(missions.missions[1]["progress"]) == 1
		and int(missions.missions[2]["progress"]) == 1,
		"fish-bumped beans, gold beans and laser hits count: %s" % [missions.missions],
	)
	_set_missions(game, ["shed", "regrow", "purple_rescue"])
	game.growth_pending = game.shed_length - game.snake.cells.size() - 1
	game._eat_bean({"x": 1.0, "y": 1.0, "color": 0})
	_check(bool(missions.missions[0]["done"]), "molting completes the shed mission")
	for _i in range(5):
		var cell := game._find_free_cell(100)
		game.shed_skin.append({"x": cell.x, "y": cell.y, "life": DaiDaiGame.SHED_VISUAL_LIFE})
	game.trigger_magic(2)
	_check(bool(missions.missions[1]["done"]), "green regrowth counts converted skins")
	game.growth_pending = game.shed_length - 4 - game.snake.cells.size()
	game.trigger_magic(4)
	_check(bool(missions.missions[2]["done"]), "purple while the heartbeat races completes purple_rescue")

	_set_missions(game, ["chains"])
	game.activate_god_mode()
	game.trigger_sequence_combo({"kind": "mix", "colors": [0, 1]}, 0, false)
	_check(int(missions.missions[0]["progress"]) == 0, "god mode suspends mission progress")
	game.reset_game(false)
	_check(not missions.suspended, "a new run lifts the god-mode suspension")
	game.missions_enabled = false
	game.reset_game(false)


func _test_mission_modes(game: DaiDaiGame) -> void:
	var missions := game.missions
	game.missions_enabled = true
	game.mode = DaiDaiGame.MODE_HARD
	game.reset_game(false)
	_check(missions.tier == DaiDaiMissions.TIER_HARD, "Hard mode rolls hard missions")
	game.set_paused(false)
	_set_missions(game, ["frog"])
	var score_before := game.score
	var lives_before := game.lives
	game.creatures.frog_scared.emit(Vector2.ZERO)
	game.creatures.frog_scared.emit(Vector2.ZERO)
	_check(
		game.lives == lives_before
		and game.score == score_before + 160 + DaiDaiMissions.SWEEP_BONUS * 2,
		"Hard mode keeps its single life and pays double score instead: %d" % (game.score - score_before),
	)
	game.mode = DaiDaiGame.MODE_DAIDAI
	game.reset_game(false)
	_check(missions.tier == DaiDaiMissions.TIER_EASY, "Daidai mode rolls easy missions")

	game.mode = DaiDaiGame.MODE_NORMAL
	var day := _day_with("duo")
	game.set_daily_mode(true, day)
	var daily_ids: Array = missions.missions.map(func(m: Dictionary) -> String: return m["id"])
	var picker := RandomNumberGenerator.new()
	picker.seed = game.daily.seed_for("missions")
	var expected: Array = DaiDaiMissions.roll(
		picker, DaiDaiMissions.TIER_NORMAL, game.daily.allowed_colors(), "duo",
	).map(func(m: Dictionary) -> String: return m["id"])
	game.reset_game(false)
	_check(
		daily_ids == expected
		and daily_ids == missions.missions.map(func(m: Dictionary) -> String: return m["id"]),
		"daily missions come from the daily seed and repeat every attempt: %s" % [daily_ids],
	)
	_check(
		missions.tier == DaiDaiMissions.TIER_NORMAL and not daily_ids.has("rainbow"),
		"daily missions use Normal goals and respect the daily rule",
	)
	game.set_paused(false)
	_set_missions(game, ["frog"])
	game.creatures.frog_scared.emit(Vector2.ZERO)
	_check(
		game.lives == DaiDaiGame.DAILY_LIVES and game._mission_sweep_reward_text() == "+150",
		"daily sweeps pay score, never a life",
	)
	game.set_daily_mode(false)

	game.screen_size_override = Vector2(1280.0, 720.0)
	game.set_versus(true)
	_check(game.versus and not missions.active, "versus runs have no missions")
	game._refresh_ui()
	_check(not game.mission_panel.visible, "versus hides the mission panel")
	game.trigger_sequence_combo({"kind": "duet", "colors": [0, 1]}, 0, false)
	_check(missions.missions.is_empty(), "versus events never create mission progress")
	game.set_versus(false)
	game.screen_size_override = Vector2.ZERO
	_check(missions.active and missions.missions.size() == 3, "leaving versus rolls missions again")
	game.missions_enabled = false
	game.reset_game(false)


func _test_mission_panel(game: DaiDaiGame) -> void:
	var panel := game.mission_panel
	game.missions_enabled = true
	game.reset_game(false)
	_check(panel.visible and panel.expanded and panel.title_label.visible, "start screen shows the full missions")
	var description := panel.mission_text(game.missions.missions[0])
	_check(description in panel.rows[0].text, "expanded rows describe the mission")
	game.set_paused(false)
	_check(
		panel.visible and not panel.expanded and not (description in panel.rows[0].text),
		"playing shows the compact mission tracker",
	)
	game.set_paused(true)
	game.meta_ui.open_wall()
	_check(not panel.visible, "the achievements wall hides the missions")
	game.meta_ui.close_wall()
	game.toggle_recipe_book()
	panel._process(0.0)
	_check(game.hud.recipe_book.visible and not panel.visible, "the recipe book hides the missions")
	game.toggle_recipe_book()
	panel._process(0.0)
	_check(panel.visible, "closing the recipe book brings the missions back")

	game.reset_game(false)
	var shown: Array = game.missions.missions.map(func(m: Dictionary) -> String: return m["id"])
	game.reset_game(true)
	_check(
		game.missions.missions.map(func(m: Dictionary) -> String: return m["id"]) == shown,
		"starting with Enter keeps the missions the start screen showed",
	)
	game._finish_game()
	game.reset_game(true)
	_check(
		game.missions.missions.map(func(m: Dictionary) -> String: return m["id"]) != shown,
		"restarting after game over rolls new missions",
	)
	game.reset_game(false)
	var full_size: Vector2 = game.hud.ui_root.size
	for screen in [Vector2(844.0, 390.0), Vector2(360.0, 640.0), Vector2(1280.0, 720.0)]:
		_resize_ui(game, screen)
		var rect := panel.get_rect()
		_check(
			rect.position.y >= DaiDaiMissionPanel.TOP_BAR_HEIGHT and rect.end.x <= screen.x
			and not rect.intersects(game.hud.utility_container.get_rect()),
			"the mission panel stays on a %s screen clear of the utility buttons: %s" % [screen, rect],
		)
	_resize_ui(game, full_size)
	game.missions_enabled = false
	game.reset_game(false)


func _test_mission_ui_resize_and_toast(game: DaiDaiGame) -> void:
	var panel := game.mission_panel
	var meta := game.meta_ui
	var full_size: Vector2 = game.hud.ui_root.size
	game.missions_enabled = true
	game.reset_game(false)
	_resize_ui(game, Vector2(440.0, 640.0))
	# Only the UI root resizes here: the game's own UI refresh does not run.
	game.hud.ui_root.size = Vector2(370.0, 640.0)
	game.hud._apply_responsive_layout()
	var rect := panel.get_rect()
	_check(
		rect.end.x <= 370.0 and not rect.intersects(game.hud.utility_container.get_rect()),
		"the mission panel re-lays out when the UI root resizes on its own: %s" % [rect],
	)

	_resize_ui(game, Vector2(360.0, 640.0))
	meta.toast_label.text = "⚡ Mission complete: Turn 10 things gold with the Holy Laser +200"
	meta._layout()
	var toast := meta.toast_panel.get_rect()
	_check(
		toast.position.x >= 0.0 and toast.end.x <= 360.0
		and meta.toast_label.autowrap_mode != TextServer.AUTOWRAP_OFF
		and toast.size.y > meta.toast_label.get_line_height() * 2.0,
		"a long toast wraps inside a 360px screen: %s" % [toast],
	)
	# Queued toasts lay themselves out when shown; check whole lines fit in every locale.
	var i18n := game.hud.i18n
	var locale := i18n.get_locale()
	var padding := meta.toast_panel.get_theme_stylebox("panel").get_minimum_size().y
	for code in ["en-us", "de-de", "ru-ru"]:
		i18n.set_locale(code)
		meta.toast_queue.clear()
		meta.toast_showing = false
		meta.show_toast(
			i18n.t(
				"mission.done",
				{"icon": "💜", "name": i18n.t("mission.purple_rescue"), "reward": 100},
			),
		)
		toast = meta.toast_panel.get_rect()
		var lines := meta.toast_label.get_line_count()
		_check(
			toast.position.x >= 0.0 and toast.end.x <= 360.0 and lines >= 2
			and toast.size.y >= lines * meta.toast_label.get_line_height() + padding,
			"a %s purple mission toast wraps fully inside a 360px screen: %s, %d lines" % [
				code, toast, lines,
			],
		)
	i18n.set_locale(locale)
	meta.toast_queue.clear()
	meta.toast_showing = false
	meta.toast_panel.visible = false
	meta.toast_label.text = "🏅 +80"
	meta._layout()
	toast = meta.toast_panel.get_rect()
	_check(
		meta.toast_label.autowrap_mode == TextServer.AUTOWRAP_OFF and toast.size.x < 200.0
		and is_equal_approx(toast.get_center().x, 180.0),
		"a short toast keeps its natural centered width: %s" % [toast],
	)
	meta.toast_label.text = ""
	_resize_ui(game, full_size)
	game.missions_enabled = false
	game.reset_game(false)


func _test_score_mission_reconciles(game: DaiDaiGame) -> void:
	var missions := game.missions
	game.missions_enabled = true
	game.mode = DaiDaiGame.MODE_NORMAL
	game.reset_game(false)
	game.set_paused(false)
	_set_missions(game, ["score", "frog"])
	var sweeps: Array[int] = [0]
	var count_sweep := func() -> void: sweeps[0] += 1
	missions.swept.connect(count_sweep)
	game.lives = 2
	game.score = 350
	game.creatures.frog_scared.emit(Vector2.ZERO)
	missions.swept.disconnect(count_sweep)
	_check(
		bool(missions.missions[0]["done"]) and missions.all_done(),
		"a frog reward that reaches the score goal completes the score mission at once",
	)
	_check(
		sweeps[0] == 1 and game.lives == 3,
		"a nested score completion pays the sweep once: %d sweeps, %d lives" % [sweeps[0], game.lives],
	)
	game.missions_enabled = false
	game.reset_game(false)


func _test_fish_tag_survives_rainbow(game: DaiDaiGame) -> void:
	var missions := game.missions
	game.missions_enabled = true
	game.mode = DaiDaiGame.MODE_NORMAL
	game.reset_game(false)
	game.set_paused(false)
	_set_missions(game, ["fish"])
	game.gold_beans.clear()
	var cell := game._find_free_cell(100)
	game.bean_spawner.add_bean(cell, 0, false)
	game.bean_spawner.beans.back()["fish_bumped"] = true
	var converted: Array[Dictionary] = [game.bean_spawner.consume_at(cell)]
	game._gild_beans(converted, game.game_clock_ms - 1.0)
	game._revert_expired_rainbow_gold()
	var index := game.bean_spawner.index_at(cell)
	_check(
		index >= 0 and game.bean_spawner.beans[index].has("fish_bumped"),
		"a fish-bumped bean keeps its tag through a rainbow and back",
	)
	game._eat_bean(game.bean_spawner.consume_at(cell))
	_check(
		int(missions.missions[0]["progress"]) == 1,
		"eating a reverted fish-bumped bean counts for the fish mission",
	)
	var head := game.snake.cells[0]
	var target := DaiDaiRules.wrap_position(head + game.snake.next_direction, game.cols, game.rows)
	game.gold_beans.append(
		{"x": target.x, "y": target.y, "life": DaiDaiGame.GOLD_LIFE, "fish_bumped": true},
	)
	game.god_mode = true
	game._game_update()
	game.god_mode = false
	_check(bool(missions.missions[0]["done"]), "eating a gilded fish-bumped bean counts for the fish mission")
	game.missions_enabled = false
	game.reset_game(false)


func _test_fish_tag_survives_laser(game: DaiDaiGame) -> void:
	var missions := game.missions
	game.missions_enabled = true
	game.mode = DaiDaiGame.MODE_NORMAL
	game.reset_game(false)
	game.set_paused(false)
	_set_missions(game, ["fish"])
	game.gold_beans.clear()
	var head := game.snake.cells[0]
	var target := DaiDaiRules.wrap_position(head + game.snake.next_direction, game.cols, game.rows)
	if game.bean_spawner.index_at(target) >= 0:
		game.bean_spawner.consume_at(target)
	game.bean_spawner.add_bean(target, 0, false)
	game.bean_spawner.beans.back()["fish_bumped"] = true
	game.golden_projectiles.append(
		{
			"x": float(target.x),
			"z": float(target.y),
			"dx": 0.0,
			"dz": 0.0,
			"life": 1,
			"node": null,
			"owner": 0,
		},
	)
	game._update_projectiles()
	var gold_index := -1
	for i in range(game.gold_beans.size()):
		if int(game.gold_beans[i]["x"]) == target.x and int(game.gold_beans[i]["y"]) == target.y:
			gold_index = i
	_check(
		gold_index >= 0 and game.gold_beans[gold_index].has("fish_bumped"),
		"a fish-bumped bean keeps its tag when the laser turns it gold",
	)
	game.golden_projectiles.clear()
	game.god_mode = true
	game._game_update()
	game.god_mode = false
	_check(
		int(missions.missions[0]["progress"]) == 1,
		"eating a laser-gilded fish-bumped bean counts for the fish mission",
	)
	game.missions_enabled = false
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
