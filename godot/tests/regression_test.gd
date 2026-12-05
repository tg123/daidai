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
	var game := packed_scene.instantiate() as DaiDaiGame
	root.add_child(game)
	await process_frame
	game.set_process(false)
	game.audio.set_muted(true)
	game.set_mode(DaiDaiGame.MODE_NORMAL)
	_check(not game.web_e2e_enabled, "native and production runs do not expose Web E2E state")

	_test_locale_titles(game)
	_test_vertical_wrap(game)
	_test_reverse_input_guard(game)
	_test_forward_avoids_neck(game)
	_test_laser_converts_shed(game)
	_test_timer_and_pause(game)
	_test_touch_start_guard(game)
	_test_game_over_pause_guard(game)
	_test_tribute_sequence(game)
	await _test_short_screen_overlay(game)
	await _test_versus_input_overlay(game)
	_test_small_screens_drop_versus(game)
	_test_web_distribution_contract()

	game.free()
	packed_scene = null
	await process_frame
	if failures.is_empty():
		print("Godot migrated E2E regression test passed")
		quit()
	else:
		for failure in failures:
			push_error(failure)
		quit(1)


func _test_locale_titles(game: DaiDaiGame) -> void:
	var expected := {
		"zh-cn": "呆呆虫之豆豆潭",
		"zh-tw": "呆呆蟲之豆豆潭",
		"en-us": "\"DAIDAI\" Worm",
		"ja-jp": "豆豆池のダイダイ虫",
		"ko-kr": "콩 연못의 다이다이 벌레",
		"es-es": "Gusano DaiDai del Estanque DouDou",
		"fr-fr": "Ver DaiDai de l’étang DouDou",
		"it-it": "Verme DaiDai dello stagno DouDou",
		"de-de": "„DaiDai“-Wurm vom DouDou-Teich",
		"pt-br": "Verme DaiDai do Lago DouDou",
		"pl-pl": "Robak DaiDai ze Stawu DouDou",
		"ru-ru": "Червяк ДайДай из пруда ДоуДоу",
		"th-th": "หนอนไต่ไต่แห่งบ่อโต้วโต้ว",
	}
	for locale: String in expected:
		game.hud.set_locale(locale)
		_check(
			game.get_window().title == expected[locale],
			"locale %s updates the canonical window and browser title" % locale,
		)


func _test_vertical_wrap(game: DaiDaiGame) -> void:
	game.reset_game(false)
	game.set_process(false)
	var snake := game.snake
	var spawner := game.bean_spawner
	snake.cells = [Vector2(5, 0), Vector2(5, 1), Vector2(5, 2)]
	snake.previous_cells = snake.cells.duplicate()
	snake.direction = Vector2.UP
	snake.next_direction = Vector2.UP
	var target := Vector2(5, game.rows - 1)
	while spawner.has_cell(target):
		spawner.remove_at(spawner.index_at(target))
	game._game_update()
	_check(snake.cells[0] == target, "head wraps from the top edge to the last row")


func _test_reverse_input_guard(game: DaiDaiGame) -> void:
	for angle in [-180.0, -135.0, -120.0, 120.0, 135.0, 180.0]:
		game.reset_game(false)
		game.set_process(false)
		var snake := game.snake
		snake.cells = [Vector2(5, 5), Vector2(4, 5), Vector2(3, 5)]
		snake.direction = Vector2.RIGHT
		snake.next_direction = Vector2.RIGHT
		game._steer(Vector2.RIGHT.rotated(deg_to_rad(angle)))
		_check(
			snake.next_direction == Vector2.RIGHT,
			"backward input at %s degrees is ignored" % angle,
		)
		game._game_update()
		_check(not game.game_over, "backward input does not end the game")
		_check(snake.cells[0] == Vector2(6, 5), "ignored backward input keeps moving forward")

	for heading: Vector2 in [Vector2.RIGHT, Vector2.DOWN, Vector2.LEFT, Vector2.UP, Vector2(0.8, 0.6)]:
		game.reset_game(true)
		game.set_process(false)
		var snake := game.snake
		snake.cells = [Vector2.ZERO, -heading, -heading * 2.0]
		for i in range(snake.cells.size()):
			snake.cells[i] = DaiDaiRules.wrap_position(snake.cells[i], game.cols, game.rows)
		snake.direction = heading
		snake.next_direction = heading
		var turn := heading.rotated(PI / 2.0)
		game._steer(turn)
		game._steer(-heading.rotated(deg_to_rad(15.0)))
		_check(
			snake.next_direction.is_equal_approx(turn),
			"backward input preserves a pending safe turn, including across pond edges",
		)
		game._game_update()
		_check(not game.game_over, "a pending perpendicular turn remains safe")
		_check(
			snake.cells[0].is_equal_approx(DaiDaiRules.wrap_position(turn, game.cols, game.rows)),
			"rapid steering follows the last safe turn",
		)


func _test_forward_avoids_neck(game: DaiDaiGame) -> void:
	game.reset_game(false)
	game.set_process(false)
	var snake := game.snake
	snake.cells = [Vector2(5, 5), Vector2(4, 5), Vector2(3, 5)]
	snake.direction = Vector2.RIGHT
	snake.next_direction = Vector2.RIGHT
	game._game_update()
	_check(not game.game_over, "ordinary forward movement does not collide with the neck")
	_check(snake.cells[0] == Vector2(6, 5), "ordinary forward movement advances the head")


func _test_laser_converts_shed(game: DaiDaiGame) -> void:
	game.reset_game(false)
	game.set_process(false)
	var snake := game.snake
	var target := snake.cells[0] + Vector2(2, 0)
	snake.direction = Vector2.RIGHT
	snake.next_direction = Vector2.RIGHT
	game.shed_skin = [{"x": target.x, "y": target.y, "life": 1}]
	game.trigger_magic(3)
	for _i in range(8):
		game._update_projectiles()
	_check(game.shed_skin.is_empty(), "orange laser removes shed skin in its path")
	var found_gold := false
	for bean in game.gold_beans:
		if int(bean["x"]) == target.x and int(bean["y"]) == target.y:
			found_gold = true
	_check(found_gold, "orange laser converts shed skin into a gold bean")


func _test_timer_and_pause(game: DaiDaiGame) -> void:
	game.reset_game(false)
	game.set_process(false)
	game.speed_ms = 100000.0
	game.base_speed_ms = game.speed_ms
	game._process(1.1)
	_check(game.elapsed_seconds == 0, "timer does not advance before the initial start")

	game.set_paused(false)
	game._process(1.1)
	_check(game.elapsed_seconds == 1, "timer advances during active play")
	var active_clock := game.game_clock_ms

	game.set_paused(true)
	game.speed_ms = 50.0
	game.base_speed_ms = game.speed_ms
	game.game_accumulator_ms = 0.0
	var paused_head := game.snake.cells[0]
	game._process(1.1)
	_check(game.game_clock_ms == active_clock, "timer does not advance while paused")
	_check(game.snake.cells[0] == paused_head, "paused processing does not advance the worm")


func _test_touch_start_guard(game: DaiDaiGame) -> void:
	game.reset_game(false)
	game.set_process(false)
	var press := InputEventScreenTouch.new()
	press.pressed = true
	press.position = Vector2(100.0, 100.0)
	var release := InputEventScreenTouch.new()
	release.pressed = false
	release.position = press.position
	game._unhandled_input(press)
	game._unhandled_input(release)
	_check(not game.paused, "a quick initial touch starts the game")

	game.set_paused(true)
	_check(game.has_started, "started state survives a mid-game pause")
	game._unhandled_input(press)
	game._unhandled_input(release)
	_check(game.paused, "a quick touch does not resume a mid-game pause")


func _test_game_over_pause_guard(game: DaiDaiGame) -> void:
	game.reset_game(false)
	game.set_process(false)
	game.game_over = true
	game.paused = true
	game.hud.show_message("game-over-sentinel")
	var space := InputEventKey.new()
	space.keycode = KEY_SPACE
	space.pressed = true
	game._unhandled_input(space)
	_check(game.game_over and game.paused, "Space is a no-op after game over")
	_check(
		game.hud.message_label.text == "game-over-sentinel",
		"focus or pause input does not replace the game-over message",
	)


func _test_tribute_sequence(game: DaiDaiGame) -> void:
	game.game_over = false
	game.tribute_triggered = false
	game.heart_buffer.clear()
	var half_sequence := [
		"ArrowDown", "ArrowRight", "ArrowUp", "ArrowLeft",
		"ArrowDown", "ArrowRight", "ArrowUp", "ArrowLeft",
	]
	for token in half_sequence:
		game._capture_easter_eggs(token)
	_check(not game.tribute_triggered, "half of the heart sequence does not trigger tribute")
	for token in half_sequence:
		game._capture_easter_eggs(token)
	_check(game.tribute_triggered, "the full 16-key heart sequence triggers tribute")
	var children_before := game.hud.ui_root.get_child_count()
	for token in DaiDaiGame.HEART:
		game._capture_easter_eggs(token)
	_check(
		game.hud.ui_root.get_child_count() == children_before,
		"tribute triggers only once per process",
	)


func _test_short_screen_overlay(game: DaiDaiGame) -> void:
	var hud := game.hud
	for screen in [Vector2(568, 320), Vector2(640, 360), Vector2(844, 390), Vector2(1280, 720)]:
		hud.ui_root.size = screen
		for show_restart in [true, false]:
			hud.restart_button.visible = show_restart
			hud.mode_button.visible = true
			hud.instructions.visible = true
			hud._apply_responsive_layout()
			var bounds := Rect2(Vector2.ZERO, screen)
			var restart_rect := hud.restart_button.get_rect()
			var mode_rect := hud.mode_button.get_rect()
			var legend_rect := hud.instructions.get_rect()
			var label := "%dx%d restart=%s" % [screen.x, screen.y, show_restart]
			_check(bounds.encloses(mode_rect), "%s: mode selector stays on screen" % label)
			_check(
				not mode_rect.intersects(legend_rect),
				"%s: mode selector clears the instructions" % label,
			)
			if show_restart:
				_check(bounds.encloses(restart_rect), "%s: restart stays on screen" % label)
				_check(
					not restart_rect.intersects(mode_rect),
					"%s: restart and mode selector do not overlap" % label,
				)
				_check(
					not restart_rect.intersects(legend_rect),
					"%s: restart clears the instructions" % label,
				)
			if screen == Vector2(1280, 720) and show_restart:
				_check(
					restart_rect.position == Vector2(530, 450)
					and mode_rect.position == Vector2(490, 520),
					"normal screens keep the stacked restart and mode layout",
				)
	await _test_narrow_portrait_overlay(game)
	hud._on_viewport_size_changed()
	game._refresh_ui()


func _test_narrow_portrait_overlay(game: DaiDaiGame) -> void:
	var hud := game.hud
	var previous_locale := hud.i18n.get_locale()
	game.set_mode(DaiDaiGame.MODE_DAIDAI)
	game.set_process(false)
	for locale in ["ru-ru", "pl-pl", "it-it"]:
		hud.set_locale(locale)
		for screen in [Vector2(320, 568), Vector2(320, 640), Vector2(360, 640), Vector2(568, 320)]:
			hud.ui_root.size = screen
			hud._apply_responsive_layout()
			for show_restart in [true, false]:
				game.paused = true
				game.game_over = show_restart
				game._refresh_ui()
				await process_frame
				var bounds := Rect2(Vector2.ZERO, screen)
				var legend_rect := hud.instructions.get_rect()
				var label := "%s %dx%d restart=%s" % [locale, screen.x, screen.y, show_restart]
				var buttons: Array[Button] = [hud.mode_button]
				if show_restart:
					buttons.append(hud.restart_button)
				for button in buttons:
					var rect := button.get_rect()
					var minimum := button.get_combined_minimum_size()
					_check(button.visible, "%s: %s is shown" % [label, button.name])
					_check(
						rect.size.x >= minimum.x and rect.size.y >= minimum.y,
						"%s: %s keeps its minimum size" % [label, button.name],
					)
					_check(bounds.encloses(rect), "%s: %s stays on screen" % [label, button.name])
					_check(
						not rect.intersects(legend_rect),
						"%s: %s clears the instructions" % [label, button.name],
					)
				if show_restart:
					_check(
						not hud.restart_button.get_rect().intersects(hud.mode_button.get_rect()),
						"%s: restart and mode selector do not overlap" % label,
					)
	game.set_mode(DaiDaiGame.MODE_NORMAL)
	game.set_process(false)
	hud.set_locale(previous_locale)


func _test_versus_input_overlay(game: DaiDaiGame) -> void:
	var hud := game.hud
	var previous_locale := hud.i18n.get_locale()
	game.screen_size_override = Vector2(1280, 720)
	game.reset_game(false)
	game.set_versus(true)
	game.set_process(false)
	game.player_one.input_device = DaiDaiPlayer.INPUT_WASD
	game.player_two.input_device = DaiDaiPlayer.INPUT_ARROWS
	# Phone-sized screens drop 2P entirely, so only check screens that keep it.
	var screens := [Vector2(800, 480), Vector2(1024, 600), Vector2(1280, 720)]
	for locale in ["en-us", "ru-ru"]:
		hud.set_locale(locale)
		for screen in screens:
			hud.ui_root.size = screen
			hud._apply_responsive_layout()
			for state in ["start", "paused", "round over"]:
				game.paused = true
				game.has_started = state != "start"
				game.game_over = state == "round over"
				hud.show_message(game._start_prompt() if state == "start" else "P1 wins round 1!\n1 : 0")
				game._refresh_ui()
				await process_frame
				var label := "%s %dx%d %s" % [locale, screen.x, screen.y, state]
				var bounds := Rect2(Vector2.ZERO, screen)
				var others: Dictionary = {
					"instructions": hud.instructions.get_global_rect(),
					"message": hud.message_label.get_global_rect(),
				}
				if hud.restart_button.visible:
					others["restart"] = hud.restart_button.get_global_rect()
				for button in hud.utility_container.get_children():
					if (button as Control).visible:
						others[String(button.name)] = (button as Control).get_global_rect()
				if game.meta_ui.menu_row.visible:
					for button in game.meta_ui.menu_row.get_children():
						if (button as Control).visible:
							others[String(button.name)] = (button as Control).get_global_rect()
				_check(
					hud.restart_button.visible == (state == "round over"),
					"%s: restart is shown only between rounds" % label,
				)
				var rects: Array[Rect2] = []
				for button in hud.input_buttons:
					var rect := button.get_global_rect()
					rects.append(rect)
					var minimum := button.get_combined_minimum_size()
					_check(button.visible, "%s: %s is shown" % [label, button.name])
					_check(
						rect.size.x >= minimum.x and rect.size.y >= minimum.y,
						"%s: %s keeps its minimum size" % [label, button.name],
					)
					_check(bounds.encloses(rect), "%s: %s stays on screen" % [label, button.name])
					for other_name in others:
						_check(
							not rect.intersects(others[other_name]),
							"%s: %s clears %s" % [label, button.name, other_name],
						)
				_check(not rects[0].intersects(rects[1]), "%s: the P1 and P2 pickers do not overlap" % label)
	game.game_over = false
	game.set_paused(false)
	game._refresh_ui()
	_check(
		not hud.input_buttons[0].visible and not hud.input_buttons[1].visible,
		"active versus play hides the input pickers",
	)
	game.set_paused(true)
	game.set_versus(false)
	game.set_process(false)
	hud.set_locale(previous_locale)
	hud._on_viewport_size_changed()
	game._refresh_ui()


func _test_small_screens_drop_versus(game: DaiDaiGame) -> void:
	var tab := InputEventKey.new()
	tab.keycode = KEY_TAB
	tab.pressed = true
	for screen in [
		Vector2(390, 844), Vector2(360, 640), Vector2(720, 1280),
		Vector2(568, 320), Vector2(844, 390),
	]:
		game.screen_size_override = screen
		game.hud._on_viewport_size_changed()
		game.reset_game(false)
		game.set_process(false)
		game._unhandled_input(tab)
		game.set_versus(true)
		game._refresh_ui()
		var label := "%dx%d" % [screen.x, screen.y]
		_check(not game.versus, "%s: phone-sized screens cannot start versus" % label)
		_check(not game.hud.players_button.visible, "%s: the 1P/2P button is hidden" % label)
		_check(
			not game.hud.instructions.text.contains(game.hud.translate("hint.playersKey")),
			"%s: the 1P/2P hint is hidden" % label,
		)

	game.screen_size_override = Vector2(1280, 720)
	game.reset_game(false)
	game.set_process(false)
	game.hud._on_viewport_size_changed()
	game._refresh_ui()
	_check(
		game.hud.players_button.visible
		and game.hud.instructions.text.contains(game.hud.translate("hint.playersKey")),
		"desktop screens offer 1P/2P",
	)
	game.set_versus(true)
	_check(game.versus, "desktop screens can start versus")
	game.set_paused(false)
	game.screen_size_override = Vector2(390, 844)
	game._on_viewport_size_changed()
	_check(
		not game.versus and game.players.size() == 1 and not game.player_two.snake.visible,
		"shrinking to a phone-sized screen ends 2P and returns to single-player",
	)
	game.screen_size_override = Vector2.ZERO
	game.reset_game(false)
	game.set_process(false)
	game.hud._on_viewport_size_changed()
	game._refresh_ui()


func _test_web_distribution_contract() -> void:
	var shell := FileAccess.get_file_as_string("res://web_shell.html")
	_check(shell.contains("<canvas id=\"canvas\""), "Web shell keeps the Godot canvas")
	_check(shell.contains("loading-worm"), "Web shell keeps the loading indicator")
	_check(shell.contains("onProgress"), "Web shell reports download progress")
	_check(shell.contains("$GODOT_CONFIG"), "Web shell keeps the Godot config placeholder")
	_check(
		shell.contains("__DAIDAI_BUILD_ID__")
		and shell.contains("fetch(versionUrl, { cache: 'no-store' })")
		and shell.contains("window.location.replace(nextUrl)"),
		"Web previews automatically bypass stale GitHub Pages caches",
	)
	_check(
		shell.contains("{ updateViaCache: 'none' }")
		and shell.contains("registration.waiting.postMessage('update')"),
		"installed PWAs activate new service workers without a hard reload",
	)
	var presets := FileAccess.get_file_as_string("res://export_presets.cfg")
	_check(presets.contains("name=\"Web\""), "production Web export preset exists")
	_check(presets.contains("name=\"Web Preview\""), "preview Web export preset exists")
	var project_version := str(
		ProjectSettings.get_setting("application/config/version", "")
	)
	var semver_pattern := RegEx.new()
	semver_pattern.compile("^\\d+\\.\\d+\\.\\d+$")
	_check(
		semver_pattern.search(project_version) != null,
		"native release version uses three-part semantic versioning",
	)
	_check(
		presets.count('application/file_version="%s.0"' % project_version) == 2
		and presets.count('application/product_version="%s.0"' % project_version) == 2
		and presets.contains('application/short_version="%s"' % project_version)
		and presets.contains('application/version="%s"' % project_version)
		and presets.count('version/name="%s"' % project_version) == 2,
		"native export presets match the canonical project version",
	)
	_check(
		presets.contains("progressive_web_app/enabled=true"),
		"production Web export remains installable",
	)
