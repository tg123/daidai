extends SceneTree

## Two-player co-op and territory modes (DaiDaiDuoModes / DaiDaiTerritoryMap).
## The headless pond is a narrow 16-column grid, so worms are placed in the
## top rows with field-relative cells.

const SETTINGS_PATH := "user://test_duo_modes.cfg"

var failures: Array[String] = []


func _initialize() -> void:
	call_deferred("_run")


func _check(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)


func _run() -> void:
	OS.set_environment("DAIDAI_TEST", "1")
	var main := (load("res://scenes/Main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	await process_frame

	var game := main as DaiDaiGame
	game.set_process(false)
	(game.audio as DaiDaiAudio).set_muted(true)
	game.screen_size_override = Vector2(1280, 720)
	var absolute_path := ProjectSettings.globalize_path(SETTINGS_PATH)
	DirAccess.remove_absolute(absolute_path)
	game.settings_path = SETTINGS_PATH
	game.reset_game(false)
	game.set_versus(true)
	game.player_one.input_device = DaiDaiPlayer.INPUT_WASD
	game.player_two.input_device = DaiDaiPlayer.INPUT_ARROWS

	_test_mode_picker(game)
	_test_coop(game)
	_test_territory(game)

	game.set_paused(true)
	game.set_versus(false)
	_check(
		game.duo.territory == null or not game.duo.territory.visible,
		"leaving 2P hides the territory paint",
	)
	DirAccess.remove_absolute(absolute_path)
	if failures.is_empty():
		print("Godot duo modes test passed")
		quit(0)
	else:
		for failure in failures:
			push_error(failure)
		quit(1)


func _key(keycode: Key) -> InputEventKey:
	var event := InputEventKey.new()
	event.keycode = keycode
	event.pressed = true
	return event


func _clear_board(game: DaiDaiGame) -> void:
	while not game.bean_spawner.beans.is_empty():
		game.bean_spawner.remove_at(0)
	game.shed_skin.clear()
	game.gold_beans.clear()


func _place_worm(worm: DaiDaiSnake, cells: Array[Vector2], heading: Vector2) -> void:
	worm.cells = cells
	worm.previous_cells = cells.duplicate()
	worm.direction = heading
	worm.next_direction = heading
	worm.sync_visuals()


func _row(x_head: int, y: int, length: int, heading: Vector2) -> Array[Vector2]:
	var cells: Array[Vector2] = []
	for i in range(length):
		cells.append(Vector2(x_head, y) - heading * i)
	return cells


## Starts a fresh, running 2P match in `duo_mode` on an empty board.
func _start(game: DaiDaiGame, duo_mode: String) -> void:
	game.duo.mode = duo_mode
	game.reset_game(true)
	_clear_board(game)
	_place_worm(game.player_one.snake, _row(5, 3, 3, Vector2.RIGHT), Vector2.RIGHT)
	_place_worm(game.player_two.snake, _row(5, 12, 3, Vector2.RIGHT), Vector2.RIGHT)


## Crashes `player` into a piece of shed skin right in front of its head.
func _crash(game: DaiDaiGame, player: DaiDaiPlayer) -> void:
	var worm := player.snake
	var ahead := DaiDaiRules.wrap_position(worm.cells[0] + worm.direction, game.cols, game.rows)
	game.shed_skin.append({"x": ahead.x, "y": ahead.y, "life": 600, "owner": 0})
	game._step_player(player)
	game.shed_skin.pop_back()


func _test_mode_picker(game: DaiDaiGame) -> void:
	_check(game.duo.mode == DaiDaiDuoModes.VERSUS, "2P starts in versus")
	game._refresh_ui()
	_check(
		game.hud.duo_button.visible and game.hud.duo_button.text == "⚔️",
		"the 2P menu shows the 2P mode button",
	)
	game.player_one.score = 200
	game.player_two.score = 150
	game._unhandled_input(_key(KEY_M))
	_check(game.duo.mode == DaiDaiDuoModes.COOP and game.paused, "M switches 2P to co-op")
	var leaked := ConfigFile.new()
	leaked.load(SETTINGS_PATH)
	_check(
		int(leaked.get_value("game", DaiDaiDuoModes.COOP_BEST_KEY, 0)) == 0
		and game.duo.coop_best == 0,
		"switching into co-op never records leftover versus points as the co-op best",
	)
	_check(
		game.hud.message_label.text.contains(game.hud.translate("start.coop").split("·")[0].strip_edges()),
		"the co-op start prompt explains the mode",
	)
	var saved := ConfigFile.new()
	saved.load(SETTINGS_PATH)
	_check(
		saved.get_value("versus", "duo_mode", "") == DaiDaiDuoModes.COOP,
		"the 2P mode choice is saved",
	)
	var reloaded := DaiDaiDuoModes.new(game)
	reloaded.load_mode(saved)
	_check(reloaded.mode == DaiDaiDuoModes.COOP, "the saved 2P mode is restored")

	var l3 := InputEventJoypadButton.new()
	l3.button_index = JOY_BUTTON_LEFT_STICK
	l3.pressed = true
	game._unhandled_input(l3)
	_check(game.duo.mode == DaiDaiDuoModes.TERRITORY, "gamepad L3 picks the next 2P mode")
	_check(game.daily == null and game.versus, "L3 in 2P never starts the daily challenge")
	game.hud.duo_button.pressed.emit()
	_check(game.duo.mode == DaiDaiDuoModes.VERSUS, "the 2P mode button cycles back to versus")

	game.set_paused(false)
	game._unhandled_input(_key(KEY_M))
	_check(game.duo.mode == DaiDaiDuoModes.VERSUS, "the 2P mode cannot change mid-match")
	game._refresh_ui()
	_check(not game.hud.duo_button.visible, "active play hides the 2P mode button")
	game.set_paused(true)
	game.set_versus(false)
	game._refresh_ui()
	_check(not game.hud.duo_button.visible, "single-player hides the 2P mode button")
	game.set_versus(true)


func _test_coop(game: DaiDaiGame) -> void:
	var p1 := game.player_one
	var p2 := game.player_two
	_start(game, DaiDaiDuoModes.COOP)
	var hi_before := game.hi_score
	_check(game.lives == DaiDaiDuoModes.COOP_LIVES, "co-op starts with the shared lives")
	_check(game.hud.lives_label.visible, "co-op shows the shared lives")

	_place_worm(p2.snake, [Vector2(6, 5), Vector2(6, 4), Vector2(6, 3), Vector2(6, 2)], Vector2.DOWN)
	_place_worm(p1.snake, _row(5, 3, 3, Vector2.RIGHT), Vector2.RIGHT)
	game._step_player(p1)
	_check(
		p1.alive and p2.alive and not game.game_over and p1.snake.cells[0] == Vector2(6, 3),
		"co-op worms pass through each other's bodies",
	)
	_place_worm(p1.snake, _row(5, 8, 3, Vector2.RIGHT), Vector2.RIGHT)
	_place_worm(p2.snake, _row(6, 8, 4, Vector2.LEFT), Vector2.LEFT)
	game._step_players([p1, p2])
	_check(p1.alive and p2.alive, "co-op head-on meetings are harmless")

	_start(game, DaiDaiDuoModes.COOP)
	var shed_ahead := Vector2(6, 3)
	game.shed_skin.append({"x": shed_ahead.x, "y": shed_ahead.y, "life": 600, "owner": 1})
	game._step_players([p1, p2])
	_check(not p1.alive and not game.game_over, "shed skin downs a co-op worm without ending the run")
	_check(game.lives == DaiDaiDuoModes.COOP_LIVES, "a single downed worm keeps the shared lives")
	_check(p2.snake.cells[0] == Vector2(6, 12), "the partner keeps moving on the same tick")

	for _i in range(DaiDaiRules.COMBO_THRESHOLD):
		game._eat_bean({"x": 0, "y": 0, "color": 0}, 0, p2)
	_check(p1.alive, "five same-color beans revive the downed partner")
	_check(not p2.boost_active, "a revive replaces that combo's magic")
	_check(
		p1.snake.cells.size() == DaiDaiRules.START_LENGTH
		and not game.shed_skin.any(
			func(skin: Dictionary) -> bool: return p1.snake.has_cell(Vector2(skin["x"], skin["y"]))
		),
		"the revived worm comes back at a clear spot",
	)
	_check(game.achievements.is_unlocked("coop_revive"), "reviving a partner unlocks coop_revive")
	for _i in range(DaiDaiRules.COMBO_THRESHOLD):
		game._eat_bean({"x": 0, "y": 0, "color": 0}, 0, p2)
	_check(p2.boost_active, "with both worms up, the combo casts its magic")

	_start(game, DaiDaiDuoModes.COOP)
	_place_worm(p1.snake, _row(12, 3, 10, Vector2.RIGHT), Vector2.RIGHT)
	_place_worm(p2.snake, _row(12, 12, 10, Vector2.RIGHT), Vector2.RIGHT)
	game.trigger_magic(4, 1.0, true, p1)
	_check(
		p1.snake.cells.size() == 5 and p2.snake.cells.size() == 10,
		"co-op purple halves the caster, not the partner",
	)
	game.shed_skin = [
		{"x": 1, "y": 20, "life": 600, "owner": 0},
		{"x": 2, "y": 20, "life": 600, "owner": 1},
		{"x": 3, "y": 20, "life": 600, "owner": 1},
	]
	game.trigger_magic(2, 1.0, true, p1)
	_check(game.shed_skin.is_empty(), "co-op green regrows either worm's skin")
	game.trigger_magic(1, 1.0, true, p2)
	var p2_rain_generation := p2.rain_generation
	game.trigger_magic(1, 1.0, true, p1)
	_check(
		p1.has_rain_bonus() and p2.has_rain_bonus(),
		"co-op blue rain pays the bonus to both worms",
	)
	_check(
		p2.is_raining and p2.rain_generation == p2_rain_generation,
		"sharing rain never cancels the partner's own rain waves",
	)
	_place_worm(p1.snake, _row(3, 6, 3, Vector2.RIGHT), Vector2.RIGHT)
	var crossing: Array[Vector2] = []
	for y in range(2, 11):
		crossing.append(Vector2(7, y))
	_place_worm(p2.snake, crossing, Vector2.UP)
	game.trigger_magic(3, 1.0, true, p1)
	for _i in range(12):
		game._update_projectiles()
	_check(p2.snake.cells.size() == crossing.size(), "the co-op laser never cuts the partner")

	_start(game, DaiDaiDuoModes.COOP)
	p1.score = 100
	p2.score = 50
	game._refresh_ui()
	_check(game.hud.round_label.text.contains("00150"), "the HUD shows the team score")
	_crash(game, p1)
	_crash(game, p2)
	_check(
		p1.alive and p2.alive and not game.game_over and game.lives == DaiDaiDuoModes.COOP_LIVES - 1,
		"a team wipe spends a shared life and brings both worms back",
	)
	_check(game.is_invincible(), "the team is briefly invincible after a wipe")
	game.invincible_until_ms = 0.0
	game.lives = 1
	_crash(game, p1)
	_crash(game, p2)
	_check(game.game_over and game.match_over, "a wipe on the last life ends the co-op run")
	_check(game.hud.message_label.text.contains("150"), "co-op game over shows the team score")
	var records := ConfigFile.new()
	records.load(SETTINGS_PATH)
	_check(
		int(records.get_value("game", DaiDaiDuoModes.COOP_BEST_KEY, 0)) == 150,
		"co-op keeps its own team best",
	)
	_check(
		game.hi_score == hi_before and int(records.get_value("game", "hi_score", 0)) == 0,
		"co-op never touches the single-player high score",
	)
	game.reset_game(true)
	_check(
		game.score == 0 and p2.score == 0 and game.lives == DaiDaiDuoModes.COOP_LIVES
		and game.duo.coop_best == 150,
		"restarting co-op starts a fresh run against the saved best",
	)


func _test_territory(game: DaiDaiGame) -> void:
	var p1 := game.player_one
	var p2 := game.player_two
	_start(game, DaiDaiDuoModes.TERRITORY)
	var map := game.duo.territory
	_check(map != null and map.visible, "territory shows the paint map")
	_check(game.shed_length == DaiDaiDuoModes.TERRITORY_SHED_LENGTH, "territory sheds sooner")
	_check(map.counts == [0, 0], "territory starts unclaimed")
	game._refresh_ui()
	_check(
		game.hud.territory_bar.visible and game.hud.timer_label.text.contains("02:00"),
		"territory shows the share bar and the countdown",
	)

	_place_worm(
		p1.snake, _row(14, 3, DaiDaiDuoModes.TERRITORY_SHED_LENGTH - 1, Vector2.RIGHT), Vector2.RIGHT,
	)
	var tail := p1.snake.cells.back() as Vector2
	game._eat_bean({"x": 0, "y": 0, "color": 2}, 0, p1)
	_check(
		p1.snake.cells.size() == DaiDaiRules.START_LENGTH and map.owner_at(tail) == 0,
		"shedding paints the ground under the skin for its owner",
	)
	_check(map.owner_at(tail + Vector2(0, 2)) == 0, "paint spreads around each skin piece")
	var p1_cells := map.counts[0]
	_check(p1_cells > 0 and is_equal_approx(
		map.percent(0), 100.0 * p1_cells / (game.cols * game.rows),
	), "territory share is the claimed part of the whole pond")

	var claimed := map.paint(tail, 1, DaiDaiDuoModes.PAINT_RADIUS)
	_check(
		claimed > 0 and map.owner_at(tail) == 1 and map.counts[0] == p1_cells - claimed,
		"newer paint takes ground from the other player",
	)
	map.paint(Vector2(0, 0), 1, DaiDaiDuoModes.PAINT_RADIUS)
	_check(
		map.owner_at(Vector2(game.cols - 1, game.rows - 1)) == 1,
		"paint wraps around the pond edges",
	)

	var skin_cell := Vector2(8, 30)
	game.shed_skin = [{"x": skin_cell.x, "y": skin_cell.y, "life": 600, "owner": 1}]
	game.trigger_magic(2, 1.0, true, p1)
	_check(
		game.shed_skin.is_empty() and map.owner_at(skin_cell) == 0,
		"territory green regrows the opponent's skin and claims its ground",
	)

	_start(game, DaiDaiDuoModes.TERRITORY)
	map = game.duo.territory
	_place_worm(p2.snake, [Vector2(6, 5), Vector2(6, 4), Vector2(6, 3), Vector2(6, 2)], Vector2.DOWN)
	game._step_player(p1)
	_check(not p1.alive and not game.game_over, "a crash in territory only sits the worm out")
	game.game_clock_ms += DaiDaiDuoModes.TERRITORY_RESPAWN_MS - 1.0
	game.duo.update()
	_check(not p1.alive, "a downed territory worm waits before respawning")
	game.game_clock_ms += 1.0
	game.duo.update()
	_check(
		p1.alive and p1.snake.cells.size() == DaiDaiRules.START_LENGTH,
		"the territory worm respawns after the delay",
	)

	var pieces: Array[Vector2] = []
	for y in range(0, game.rows, 3):
		for x in range(0, game.cols, 3):
			pieces.append(Vector2(x, y))
	game.duo.on_shed(p1, pieces)
	_check(map.percent(0) > 50.0, "painting the whole pond claims most of it")
	_check(
		game.achievements.is_unlocked("territory_half"),
		"owning more than half the pond unlocks territory_half",
	)
	game.game_clock_ms = DaiDaiDuoModes.TERRITORY_SECONDS * 1000.0
	game.duo.update()
	_check(game.game_over and game.match_over, "territory ends when the timer runs out")
	_check(game.round_wins == [1, 0], "the bigger territory wins the match")
	_check(game.hud.message_label.text.contains("P1"), "the territory result names the winner")

	_start(game, DaiDaiDuoModes.TERRITORY)
	game.game_clock_ms = DaiDaiDuoModes.TERRITORY_SECONDS * 1000.0
	game.duo.update()
	_check(game.game_over and game.round_wins == [0, 0], "equal territory is a draw")
	game.reset_game(false)
	_check(
		game.duo.territory.counts == [0, 0] and not game.game_over,
		"a new territory match starts unclaimed",
	)
