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
	_test_offers()
	_test_seeded_offers()
	_test_translations()

	var packed_scene := load("res://scenes/Main.tscn") as PackedScene
	var main := packed_scene.instantiate()
	root.add_child(main)
	await process_frame
	var game := main as DaiDaiGame
	game.set_process(false)
	game.audio.set_muted(true)
	game.connected_joypads = func() -> Array: return []
	game.set_mode(DaiDaiGame.MODE_NORMAL)
	_check(not game.upgrades_enabled, "headless suites keep shed upgrades off by default")
	game.reset_game(true)
	_shed(game)
	_check(not game.upgrades.is_choosing(), "a disabled run sheds without an offer")
	game.upgrades_enabled = true

	_test_shed_freezes_play(game)
	_test_keyboard_pick(game)
	_test_shed_inside_frame(game)
	_test_queued_offers(game)
	await _test_rain_waits_for_pick(game)
	_test_other_inputs(game)
	_test_timeout(game)
	_test_pause_during_pick(game)
	await _test_layout(game)
	_test_versus_has_no_upgrades(game)
	_test_daily_offers(game)
	_test_daidai_has_no_shell(game)
	_test_shell(game)
	_test_magnet(game)
	_test_magic_upgrades(game)
	_test_scoring_upgrades(game)
	_test_creature_upgrades(game)
	_test_build_strip(game)

	await create_timer(0.3).timeout
	main.free()
	packed_scene = null
	await process_frame
	if failures.is_empty():
		print("Godot shed upgrades test passed")
		quit()
	else:
		for failure in failures:
			push_error(failure)
		quit(1)


# ── Helpers ──────────────────────────────────────────────────────────────────

## Grows the worm to one below the shed length and eats a bean so it sheds.
func _shed(game: DaiDaiGame) -> void:
	var snake := game.snake
	snake.cells.clear()
	for x in range(game.shed_length - 1):
		snake.cells.append(Vector2(x % game.cols, 2 + x / game.cols))
	game.growth_pending = 0
	game._eat_bean({"x": 0, "y": 0, "color": 2})


func _fresh(game: DaiDaiGame) -> void:
	game.reset_game(true)
	game.creatures.auto_spawn = false
	while not game.bean_spawner.beans.is_empty():
		game.bean_spawner.remove_at(0)


func _set_worm(game: DaiDaiGame, cells: Array[Vector2], direction: Vector2) -> void:
	game.snake.cells = cells
	game.snake.previous_cells = cells.duplicate()
	game.snake.direction = direction
	game.snake.next_direction = direction
	game.snake.sync_visuals()


## Takes `id` through the real offer/pick path.
func _grant(game: DaiDaiGame, id: String) -> void:
	game.upgrades.offer.assign([id])
	game.choose_upgrade(0)


func _key(keycode: Key) -> InputEventKey:
	var event := InputEventKey.new()
	event.keycode = keycode
	event.pressed = true
	return event


func _pad(button: JoyButton) -> InputEventJoypadButton:
	var event := InputEventJoypadButton.new()
	event.button_index = button
	event.pressed = true
	return event


func _stick(value: float, axis: JoyAxis = JOY_AXIS_LEFT_X) -> InputEventJoypadMotion:
	var event := InputEventJoypadMotion.new()
	event.axis = axis
	event.axis_value = value
	return event


func _resize_ui(game: DaiDaiGame, screen: Vector2) -> void:
	game.hud.ui_root.size = screen
	game.meta_ui.size = screen
	game.upgrade_picker.size = screen
	game.hud._apply_responsive_layout()
	game._refresh_ui()


# ── Pure rules ───────────────────────────────────────────────────────────────

func _test_offers() -> void:
	var tracker := DaiDaiUpgrades.new()
	tracker.start()
	var all_distinct := true
	for _i in range(200):
		var offer := tracker.roll_offer()
		var seen := {}
		for id in offer:
			seen[id] = true
		all_distinct = all_distinct and offer.size() == DaiDaiUpgrades.OFFER_SIZE
		all_distinct = all_distinct and seen.size() == offer.size()
	_check(all_distinct, "every offer shows three different cards")

	tracker.start(0, ["shell"] as Array[String])
	var shell_offered := false
	for _i in range(200):
		shell_offered = shell_offered or tracker.roll_offer().has("shell")
	_check(not shell_offered, "excluded cards are never offered")

	tracker.start()
	var total_levels := 0
	for definition in DaiDaiUpgrades.CARDS:
		total_levels += int(definition["max"])
	var picks := 0
	while picks <= total_levels:
		tracker.on_shed()
		if tracker.roll_offer().is_empty():
			break
		tracker.choose(picks % tracker.offer.size())
		picks += 1
	_check(picks == total_levels, "cards stop being offered once every level is taken")
	var all_maxed := true
	for definition in DaiDaiUpgrades.CARDS:
		all_maxed = all_maxed and tracker.level(definition["id"]) == int(definition["max"])
	_check(all_maxed, "stacking cards reach their max level")
	_check(
		is_equal_approx(
			tracker.pickup_radius(),
			DaiDaiRules.PICKUP_RADIUS + 2.0 * DaiDaiUpgrades.MAGNET_RADIUS_STEP,
		)
		and tracker.combo_threshold() == DaiDaiUpgrades.QUICK_MAGIC_THRESHOLD
		and tracker.bean_bonus() == 3 * DaiDaiUpgrades.SWEET_BONUS,
		"helpers follow the picked levels",
	)

	tracker.start()
	_check(
		is_equal_approx(tracker.pickup_radius(), DaiDaiRules.PICKUP_RADIUS)
		and tracker.combo_threshold() == DaiDaiRules.COMBO_THRESHOLD
		and tracker.bean_bonus() == 0
		and tracker.boost_bonus_ms() == 0.0,
		"a run without upgrades keeps the classic rules",
	)
	tracker.offer.assign(["shell"])
	_check(tracker.choose(5) == "" and tracker.is_choosing(), "an out-of-range pick is ignored")
	tracker.choose(0)
	_check(tracker.shell_ready, "a fresh shell is ready")
	_check(tracker.consume_shell() and not tracker.consume_shell(), "the shell blocks only once")
	tracker.on_shed()
	_check(tracker.shell_ready, "the shell regrows on the next shed")


func _test_seeded_offers() -> void:
	var a := DaiDaiUpgrades.new()
	var b := DaiDaiUpgrades.new()
	var c := DaiDaiUpgrades.new()
	a.start(1234)
	b.start(1234)
	c.start(98765)
	var same := true
	var differs := false
	for i in range(8):
		a.on_shed()
		b.on_shed()
		c.on_shed()
		var offer_a := a.roll_offer().duplicate()
		var offer_b := b.roll_offer().duplicate()
		var offer_c := c.roll_offer().duplicate()
		same = same and offer_a == offer_b
		differs = differs or offer_a != offer_c
		a.choose(i % a.offer.size())
		b.choose(i % b.offer.size())
		c.choose(i % c.offer.size())
	_check(same, "a seeded run offers the same cards for the same picks")
	_check(differs, "different seeds offer different cards")
	a.start(1234)
	a.on_shed()
	var first := a.roll_offer().duplicate()
	a.start(1234)
	a.on_shed()
	a.roll_offer()
	a.roll_offer()
	_check(a.offer == first, "rerolling the same seeded shed shows the same cards")

	# A shed while choosing waits its turn and still draws its own shed's cards.
	a.start(1234)
	b.start(1234)
	a.on_shed()
	a.request_offer()
	a.on_shed()
	_check(not a.request_offer() and a.pending_offers == 1, "a shed while choosing queues its offer")
	a.choose(0)
	_check(a.open_pending_offer() and a.pending_offers == 0, "the queued offer opens after the pick")
	b.on_shed()
	b.request_offer()
	b.choose(0)
	b.on_shed()
	b.request_offer()
	_check(a.offer == b.offer, "a queued seeded offer matches one drawn after the pick")
	a.choose(0)
	_check(not a.open_pending_offer(), "nothing opens once the queue is empty")


func _test_translations() -> void:
	var parsed = JSON.parse_string(FileAccess.get_file_as_string("res://assets/i18n.json"))
	var keys: Array[String] = [
		"upgrade.title", "upgrade.hintKeys", "upgrade.hintPad", "upgrade.hintTouch",
		"upgrade.auto", "upgrade.new", "upgrade.rare", "fx.shell", "fx.frogGuard",
	]
	for definition in DaiDaiUpgrades.CARDS:
		keys.append("upgrade.%s.name" % definition["id"])
		keys.append("upgrade.%s.desc" % definition["id"])
	for locale in parsed:
		for key in keys:
			_check((parsed[locale] as Dictionary).has(key), "%s has %s" % [locale, key])


# ── In game ──────────────────────────────────────────────────────────────────

func _test_shed_freezes_play(game: DaiDaiGame) -> void:
	_fresh(game)
	_shed(game)
	var picker := game.upgrade_picker
	_check(
		game.upgrades.is_choosing() and game.upgrades.offer.size() == DaiDaiUpgrades.OFFER_SIZE,
		"shedding offers three upgrade cards",
	)
	_check(picker.is_open() and picker.selected == 1, "the picker opens on the middle card")
	_check(
		(picker.cards[0].get_node("Layout/Texts/Name") as Label).text
		== game.hud.translate("upgrade.%s.name" % game.upgrades.offer[0]),
		"cards show the localized card names",
	)
	var clock := game.game_clock_ms
	var head := game.snake.cells[0]
	var direction := game.snake.next_direction
	game._process(1.0)
	_check(
		game.game_clock_ms == clock and game.snake.cells[0] == head,
		"the game is frozen while picking",
	)
	game._steer(Vector2.DOWN)
	_check(game.snake.next_direction == direction, "steering waits until the pick is made")
	game._unhandled_input(_key(KEY_ENTER))
	_check(game.upgrades.is_choosing() and game.has_started, "Enter never restarts mid-pick")


func _test_keyboard_pick(game: DaiDaiGame) -> void:
	var picker := game.upgrade_picker
	var offer := game.upgrades.offer.duplicate()
	picker._unhandled_input(_key(KEY_RIGHT))
	_check(picker.selected == 2, "→ moves the highlight right")
	picker._unhandled_input(_key(KEY_RIGHT))
	_check(picker.selected == 0, "the highlight wraps around")
	picker._unhandled_input(_key(KEY_A))
	_check(picker.selected == 2, "A moves the highlight left")
	picker._unhandled_input(_key(KEY_ENTER))
	_check(
		not game.upgrades.is_choosing() and game.upgrades.level(offer[2]) == 1,
		"Enter takes the highlighted card",
	)
	_check(not picker.is_open(), "the picker closes after a pick")
	var clock := game.game_clock_ms
	game._process(0.2)
	_check(game.game_clock_ms > clock, "play resumes after the pick")


func _test_shed_inside_frame(game: DaiDaiGame) -> void:
	_fresh(game)
	var cells: Array[Vector2] = []
	for x in range(game.shed_length - 1):
		cells.append(Vector2(x % game.cols, 2 + x / game.cols))
	_set_worm(game, cells, Vector2.UP)
	game.growth_pending = 0
	game.bean_spawner.add_bean(Vector2(0, 1), 2, false)
	game._spawn_projectile(game.player_one)
	var laser: Dictionary = game.golden_projectiles.back()
	var laser_life := int(laser["life"])
	var called := [false]
	game._schedule_gameplay_call(0.0, func() -> void: called[0] = true)
	var clock := game.game_clock_ms
	var pond_clock := game.creatures.clock
	game.player_one.accumulator_ms = game.player_one.speed_ms - 1.0
	game.projectile_accumulator = DaiDaiGame.PROJECTILE_STEP_SECONDS
	# A long frame: the shed lands on its first tick with more ticks still due.
	game._process(0.25)
	_check(game.upgrades.is_choosing(), "a shed during a frame opens the picker")
	_check(
		game.game_clock_ms == clock
		and game.creatures.clock == pond_clock
		and int(laser["life"]) == laser_life
		and not called[0],
		"the rest of the shedding frame freezes too",
	)
	_check(
		is_zero_approx(game.player_one.accumulator_ms),
		"movement time past the shed is not queued for after the pick",
	)
	var head := game.snake.cells[0]
	game.choose_upgrade(0)
	game._process(0.016)
	_check(
		game.snake.cells[0] == head,
		"the worm does not jump forward on the first frame after the pick",
	)
	game.upgrades.offer.clear()


func _test_queued_offers(game: DaiDaiGame) -> void:
	var picker := game.upgrade_picker
	_fresh(game)
	_shed(game)
	_shed(game)
	_check(game.upgrades.pending_offers == 1, "a second shed before the pick queues an offer")
	picker._unhandled_input(_key(KEY_LEFT))
	picker._unhandled_input(_key(KEY_ENTER))
	_check(
		game.upgrades.is_choosing()
		and picker.is_open()
		and picker.selected == 1
		and picker.time_left == DaiDaiUpgradePicker.TIMEOUT_SECONDS,
		"the queued offer opens fresh after the first pick",
	)
	game.choose_upgrade(0)
	var picks := 0
	for id in game.upgrades.owned():
		picks += game.upgrades.level(id)
	_check(not game.upgrades.is_choosing() and picks == 2, "two sheds award two picks")


func _test_rain_waits_for_pick(game: DaiDaiGame) -> void:
	_fresh(game)
	_check(
		game.effects.gameplay_driven_falls and game.bean_spawner.gameplay_driven_drops,
		"upgrade runs drive falls and drops from the game clock",
	)
	game.trigger_magic(1, 0.2)
	_shed(game)
	# One wave plus the closing second, measured in real time.
	await create_timer(1.7).timeout
	game._process(1.7)
	_check(
		game.is_raining and game.rain_waves_remaining == 1,
		"rain does not run out while the picker is open",
	)
	game.choose_upgrade(0)
	_set_worm(game, [Vector2(5, 5), Vector2(4, 5), Vector2(3, 5)], Vector2.RIGHT)
	game.shed_skin.clear()
	for _i in range(int(1.6 / STEP)):
		game._process(STEP)
	_check(
		not game.is_raining and game.rain_waves_remaining == 0,
		"rain finishes on game time after the pick",
	)


func _test_other_inputs(game: DaiDaiGame) -> void:
	var picker := game.upgrade_picker
	_fresh(game)
	_shed(game)
	var offer := game.upgrades.offer.duplicate()
	picker._unhandled_input(_key(KEY_3))
	_check(game.upgrades.level(offer[2]) == 1, "number keys pick a card directly")

	_fresh(game)
	_shed(game)
	offer = game.upgrades.offer.duplicate()
	picker._unhandled_input(_pad(JOY_BUTTON_DPAD_LEFT))
	_check(picker.selected == 0, "the D-pad moves the highlight")
	picker._unhandled_input(_stick(0.9))
	picker._unhandled_input(_stick(0.95))
	_check(picker.selected == 1, "one stick push moves one card")
	picker._unhandled_input(_stick(0.1))
	picker._unhandled_input(_stick(0.9))
	_check(picker.selected == 2, "the stick re-arms after settling")
	picker._unhandled_input(_pad(JOY_BUTTON_A))
	_check(game.upgrades.level(offer[2]) == 1, "gamepad A takes the highlighted card")

	# The stick was still pushed when A picked; the next offer must re-arm it.
	_fresh(game)
	_shed(game)
	picker._unhandled_input(_stick(0.9))
	_check(picker.selected == 2, "the first stick push on a new offer moves the highlight")
	picker._unhandled_input(_stick(0.1, JOY_AXIS_LEFT_Y))
	picker._unhandled_input(_stick(0.9))
	_check(picker.selected == 2, "a settled cross axis does not re-arm a held stick")
	picker._unhandled_input(_stick(0.0))
	picker._unhandled_input(_stick(-0.9, JOY_AXIS_LEFT_Y))
	_check(picker.selected == 1, "the stick re-arms once both axes settle")
	picker._unhandled_input(_stick(0.0, JOY_AXIS_LEFT_Y))

	_fresh(game)
	_shed(game)
	offer = game.upgrades.offer.duplicate()
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = false
	picker.cards[0].gui_input.emit(click)
	_check(game.upgrades.level(offer[0]) == 1, "clicking or tapping a card picks it")


func _test_timeout(game: DaiDaiGame) -> void:
	var picker := game.upgrade_picker
	_fresh(game)
	_shed(game)
	var offer := game.upgrades.offer.duplicate()
	var before := game.upgrades.level(offer[1])
	picker._process(DaiDaiUpgradePicker.TIMEOUT_SECONDS - 1.0)
	_check(game.upgrades.is_choosing(), "the picker waits for the countdown")
	_check(
		picker.hint_label.text.contains(game.hud.translate("upgrade.auto", {"sec": 1})),
		"the hint shows the countdown",
	)
	picker._process(1.1)
	_check(
		not game.upgrades.is_choosing() and game.upgrades.level(offer[1]) == before + 1,
		"the highlighted card is picked when the countdown ends",
	)


func _test_pause_during_pick(game: DaiDaiGame) -> void:
	var picker := game.upgrade_picker
	_fresh(game)
	_shed(game)
	picker.sync()
	# Space and Enter/A can land in the same frame, before the picker syncs.
	game.set_paused(true)
	picker._unhandled_input(_key(KEY_ENTER))
	picker._unhandled_input(_pad(JOY_BUTTON_A))
	picker.pick(0)
	_check(
		game.upgrades.is_choosing() and game.upgrades.owned().is_empty(),
		"no card is granted right after pausing, even before the picker syncs",
	)
	picker.sync()
	_check(not picker.is_open(), "pausing hides the picker")
	picker._process(DaiDaiUpgradePicker.TIMEOUT_SECONDS * 2.0)
	_check(game.upgrades.is_choosing(), "the countdown stops while paused")
	game._unhandled_input(_key(KEY_ENTER))
	_check(
		game.upgrades.is_choosing() and game.has_started,
		"Enter on the pause screen does not throw the pick away",
	)
	game.set_paused(false)
	picker.sync()
	_check(picker.is_open(), "unpausing brings the picker back")
	game.choose_upgrade(0)
	game.reset_game(true)
	_shed(game)
	game.reset_game(false)
	_check(not game.upgrades.is_choosing() and game.upgrades.owned().is_empty(), "a new run starts clean")


func _test_layout(game: DaiDaiGame) -> void:
	var picker := game.upgrade_picker
	for screen in [Vector2(1280.0, 720.0), Vector2(390.0, 844.0)]:
		_resize_ui(game, screen)
		_fresh(game)
		_shed(game)
		picker.sync()
		await process_frame
		await process_frame
		picker.sync()
		var narrow: bool = screen.x < DaiDaiUpgradePicker.NARROW_WIDTH
		_check(picker.card_row.vertical == narrow, "cards stack vertically on narrow screens")
		var inside := true
		for card in picker.cards:
			var rect := card.get_global_rect()
			inside = inside and rect.position.x >= 0.0 and rect.end.x <= screen.x + 0.5
			inside = inside and rect.position.y >= 0.0 and rect.end.y <= screen.y + 0.5
		_check(inside, "every card fits on a %dx%d screen" % [screen.x, screen.y])
		game.choose_upgrade(0)


func _test_versus_has_no_upgrades(game: DaiDaiGame) -> void:
	game.screen_size_override = Vector2(1280.0, 720.0)
	game.reset_game(false)
	game.set_versus(true)
	_check(game.versus, "versus can be entered for the test")
	game.reset_game(true)
	var snake := game.snake
	snake.cells.clear()
	for x in range(game.shed_length - 1):
		snake.cells.append(Vector2(x, 2))
	game._eat_bean({"x": 0, "y": 0, "color": 2}, 0, game.player_one)
	_check(
		snake.cells.size() == DaiDaiRules.START_LENGTH and not game.upgrades.is_choosing(),
		"versus sheds without an upgrade pick",
	)
	game.reset_game(false)
	game.set_versus(false)
	game.screen_size_override = Vector2.ZERO


func _test_daily_offers(game: DaiDaiGame) -> void:
	game.set_daily_mode(true, 20261204)
	game.reset_game(true)
	_check(
		game.upgrades.run_seed == game.daily.seed_for("upgrades"),
		"daily offers come from the day's seed",
	)
	_shed(game)
	var first := game.upgrades.offer.duplicate()
	game.choose_upgrade(0)
	_shed(game)
	var second := game.upgrades.offer.duplicate()
	game.reset_game(true)
	_shed(game)
	_check(game.upgrades.offer == first, "every daily run starts with the same offer")
	game.choose_upgrade(0)
	_shed(game)
	_check(game.upgrades.offer == second, "the same daily picks lead to the same offers")
	game.upgrades.offer.clear()
	game.set_daily_mode(false)
	_check(game.upgrades.run_seed == 0, "classic runs draw unseeded offers")


func _test_daidai_has_no_shell(game: DaiDaiGame) -> void:
	game.set_mode(DaiDaiGame.MODE_DAIDAI)
	_check(game.upgrades.excluded.has("shell"), "Daidai mode never offers the shell")
	game.set_mode(DaiDaiGame.MODE_HARD)
	_check(not game.upgrades.excluded.has("shell"), "Hard mode can offer the shell")
	game.set_mode(DaiDaiGame.MODE_NORMAL)


func _test_shell(game: DaiDaiGame) -> void:
	_fresh(game)
	_grant(game, "shell")
	var worm: Array[Vector2] = [Vector2(5, 5), Vector2(4, 5), Vector2(3, 5)]
	_set_worm(game, worm, Vector2.RIGHT)
	game.shed_skin = [{"x": 6, "y": 5, "life": 600, "owner": 0}]
	var lives := game.lives
	game._game_update()
	_check(
		game.lives == lives and not game.game_over and game.is_invincible(),
		"the shell absorbs a crash without costing a life",
	)
	_check(not game.upgrades.shell_ready, "the shell is spent")
	game.game_clock_ms = game.invincible_until_ms + 1.0
	_set_worm(game, worm, Vector2.RIGHT)
	game._game_update()
	_check(game.lives == lives - 1, "a spent shell no longer protects")
	_shed(game)
	_check(game.upgrades.shell_ready, "shedding regrows the shell")
	game.upgrades.offer.clear()

	_fresh(game)
	_grant(game, "shell")
	lives = game.lives
	game._on_catfish_wave_crashed(game.snake.cells[0], 2.0)
	_check(
		game.lives == lives and not game.upgrades.shell_ready and game.is_invincible(),
		"the shell absorbs a catfish wave",
	)


func _test_magnet(game: DaiDaiGame) -> void:
	for magnet in [false, true]:
		_fresh(game)
		if magnet:
			_grant(game, "magnet")
		_set_worm(game, [Vector2(5, 5), Vector2(4, 5), Vector2(3, 5)], Vector2.RIGHT)
		game.bean_spawner.add_bean(Vector2(6, 6), 1, false)
		game._game_update()
		_check(
			game.beans_eaten == (1 if magnet else 0),
			"a bean beside the path is %s" % ("pulled in by the magnet" if magnet else "left alone"),
		)
		_set_worm(game, [Vector2(5, 5), Vector2(4, 5), Vector2(3, 5)], Vector2.RIGHT)
		game.gold_beans = [{"x": 6, "y": 6, "life": 600}]
		game._game_update()
		_check(
			game.gold_beans.is_empty() == magnet,
			"a gold bean beside the path is %s" % ("pulled in by the magnet" if magnet else "left alone"),
		)


func _test_magic_upgrades(game: DaiDaiGame) -> void:
	_fresh(game)
	_grant(game, "long_boost")
	game.trigger_magic(0)
	_check(
		is_equal_approx(
			game.boost_deadline_ms,
			game.game_clock_ms + DaiDaiGame.BOOST_DURATION_MS + DaiDaiUpgrades.BOOST_BONUS_MS,
		),
		"afterburner makes the red boost last longer",
	)
	_grant(game, "long_rain")
	game.trigger_magic(1)
	_check(
		game.rain_waves_remaining == 5 + DaiDaiUpgrades.RAIN_BONUS_WAVES,
		"monsoon adds rain waves",
	)
	_grant(game, "long_laser")
	game.trigger_magic(3)
	_check(
		int(game.golden_projectiles.back()["life"]) == int(120 * game.upgrades.laser_scale()),
		"the long laser flies farther",
	)
	game.shed_skin.clear()
	for x in range(10):
		game.shed_skin.append({"x": x, "y": 1, "life": 600, "owner": 0})
	_grant(game, "big_regrow")
	game.trigger_magic(2)
	_check(
		game.shed_skin.size() == 10 - 5 - DaiDaiUpgrades.REGROW_BONUS,
		"green thumb turns more skin into beans",
	)


func _test_scoring_upgrades(game: DaiDaiGame) -> void:
	_fresh(game)
	_grant(game, "sweet_beans")
	game._eat_bean({"x": 0, "y": 0, "color": 1})
	_check(game.score == 5 + DaiDaiUpgrades.SWEET_BONUS, "sweet tooth adds points per bean")

	for quick in [false, true]:
		_fresh(game)
		if quick:
			_grant(game, "quick_magic")
		for _i in range(DaiDaiUpgrades.QUICK_MAGIC_THRESHOLD):
			game._eat_bean({"x": 0, "y": 0, "color": 0})
		_check(
			game.boost_active == quick,
			"four in a row %s magic" % ("triggers quick" if quick else "is not yet classic"),
		)

	for steady in [false, true]:
		_fresh(game)
		if steady:
			_grant(game, "steady")
		var base := game.base_speed_ms
		_shed(game)
		_check(
			game.base_speed_ms == (base if steady else base - 5.0),
			"shedding %s" % ("keeps a steady pace" if steady else "speeds the worm up"),
		)
		game.upgrades.offer.clear()


func _test_creature_upgrades(game: DaiDaiGame) -> void:
	var creatures := game.creatures
	_fresh(game)
	_grant(game, "frog_guard")
	_check(creatures.frog_guard, "picking frog guard protects the beans")
	game.bean_spawner.add_bean(Vector2(8, 20), 0, false)
	var bean: Dictionary = game.bean_spawner.beans.back()
	var snatched := [false]
	var on_snatch := func(_cell: Vector2) -> void: snatched[0] = true
	creatures.frog_snatched_bean.connect(on_snatch)
	creatures.spawn_frog(bean, Vector2(8, 23))
	for _i in range(int(6.0 / STEP)):
		creatures.advance(STEP)
	creatures.frog_snatched_bean.disconnect(on_snatch)
	_check(
		not snatched[0] and game.bean_spawner.beans.has(bean),
		"a guarded bean slips off the frog's tongue",
	)
	_check(creatures.count(DaiDaiPondCreatures.Kind.FROG) == 0, "the frog leaves empty-mouthed")

	_fresh(game)
	var kind := DaiDaiPondCreatures.Kind.DRAGONFLY
	var due := float(creatures.next_spawn[kind])
	_grant(game, "dragonfly_lure")
	_check(
		is_equal_approx(float(creatures.next_spawn[kind]), due * DaiDaiUpgrades.DRAGONFLY_SCALE),
		"the lure brings the next dragonfly sooner",
	)
	game.reset_game(true)
	_check(
		not creatures.frog_guard and float(creatures.kind_scale.get(kind, 1.0)) == 1.0,
		"a new run resets creature upgrades",
	)


func _test_build_strip(game: DaiDaiGame) -> void:
	var picker := game.upgrade_picker
	_resize_ui(game, Vector2(1280.0, 720.0))
	_fresh(game)
	picker.sync()
	_check(not picker.build_label.visible, "the build strip is hidden before any pick")
	_grant(game, "magnet")
	_grant(game, "magnet")
	_grant(game, "shell")
	picker.sync()
	_check(
		picker.build_label.visible and picker.build_label.text == "🧲×2 🛡️",
		"the build strip lists owned upgrades with their levels",
	)
	game.upgrades.consume_shell()
	picker.sync()
	_check(picker.build_label.text.contains("🛡️💤"), "a spent shell shows as recharging")
	var rect := picker.build_label.get_global_rect()
	_check(rect.position.x >= 0.0 and rect.end.y <= 720.5, "the build strip stays on screen")
	game.set_paused(true)
	picker.sync()
	_check(
		picker.build_label.get_global_rect().end.y <= game.hud.instructions.position.y + 0.5,
		"the build strip clears the controls legend on the pause screen",
	)
	game.reset_game(false)
	picker.sync()
	_check(not picker.build_label.visible, "a new run clears the build strip")
