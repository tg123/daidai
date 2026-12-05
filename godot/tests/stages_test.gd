extends SceneTree

## Terrain stages: fair layouts on every grid size, terrain rules (rocks,
## waterweed, currents, whirlpools, lasers), goals/unlocks/records, the stage
## picker, and that the classic pond is untouched.

const GRID_SIZES: Array[Vector2i] = [
	Vector2i(16, 27), Vector2i(16, 57), Vector2i(16, 86), Vector2i(22, 38), Vector2i(38, 27),
	Vector2i(42, 38), Vector2i(54, 38), Vector2i(120, 38), Vector2i(120, 120),
]

var failures: Array[String] = []


func _initialize() -> void:
	call_deferred("_run")


func _check(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)


func _run() -> void:
	OS.set_environment("DAIDAI_TEST", "1")
	_test_layouts()
	_test_records()
	_test_translations()

	var packed_scene := load("res://scenes/Main.tscn") as PackedScene
	var main := packed_scene.instantiate()
	root.add_child(main)
	await process_frame
	var game := main as DaiDaiGame
	game.set_process(false)
	game.audio.set_muted(true)
	game.creatures.auto_spawn = false
	_test_classic_untouched(game)
	_test_stage_selection(game)
	_test_beans_avoid_terrain(game)
	_test_rock_costs_a_life(game)
	_test_waterweed_slows(game)
	_test_current_pushes(game)
	_test_whirlpool_warp(game)
	_test_laser_stops_at_rock(game)
	_test_goal_clears_and_unlocks(game)
	_test_failed_stage(game)
	_test_creatures_respect_terrain(game)
	_test_stage_menu(game)
	_test_back_to_classic(game)

	await create_timer(0.3).timeout
	main.free()
	packed_scene = null
	await process_frame
	if failures.is_empty():
		print("Godot stages test passed")
		quit()
	else:
		for failure in failures:
			push_error(failure)
		quit(1)


func _test_layouts() -> void:
	var signatures := {
		"lotus": "solid", "weeds": "weed", "whirlpools": "whirlpools", "rapids": "current",
		"bridges": "bridges", "grand": "whirlpools",
	}
	for i in range(DaiDaiStages.STAGES.size()):
		var stage := DaiDaiStages.new(i)
		for size in GRID_SIZES:
			var layout := stage.build(size.x, size.y)
			var label := "%s %dx%d" % [stage.id(), size.x, size.y]
			for problem in DaiDaiStages.validate_layout(layout):
				_check(false, "%s: %s" % [label, problem])
			var feature = layout[signatures[stage.id()]]
			_check(not feature.is_empty(), "%s keeps its signature terrain" % label)
			var again := stage.build(size.x, size.y)
			_check(
				again["solid"] == layout["solid"] and again["weed"] == layout["weed"],
				"%s layout is the same every time" % label,
			)
			for cell in layout["solid"]:
				_check(
					cell.x >= 0 and cell.y >= 0 and cell.x < size.x and cell.y < size.y,
					"%s keeps rocks inside the grid" % label,
				)
	var grand := DaiDaiStages.build_layout(5, 42, 38)
	_check(
		not (grand["weed"] as Dictionary).is_empty()
		and not (grand["current"] as Dictionary).is_empty()
		and not (grand["solid"] as Dictionary).is_empty(),
		"the grand pond mixes every terrain",
	)
	var crowded := DaiDaiStages.build_layout(0, 42, 38)
	crowded["solid"][crowded["start"] + Vector2i(2, 0)] = DaiDaiStages.SOLID_ROCK
	_check(
		not DaiDaiStages.validate_layout(crowded).is_empty(),
		"validation flags a rock in the start lane",
	)
	_check(
		DaiDaiAchievements.new(DaiDaiProgressStore.new("")).goal("stage_all")
		== DaiDaiStages.STAGES.size(),
		"stage_all needs every stage",
	)


func _test_records() -> void:
	var store := DaiDaiProgressStore.new("")
	_check(DaiDaiStages.is_unlocked(store, 0), "the first stage starts unlocked")
	_check(not DaiDaiStages.is_unlocked(store, 1), "later stages start locked")
	var stage := DaiDaiStages.new(0)
	var failed := stage.record_result(store, 40, 30, false)
	_check(
		not bool(failed["first_clear"]) and not DaiDaiStages.is_unlocked(store, 1),
		"failing does not unlock the next stage",
	)
	var first := stage.record_result(store, 120, 50, true)
	_check(
		bool(first["first_clear"]) and bool(first["unlocked_next"]) and int(first["best_time"]) == 50,
		"a first clear unlocks the next stage and records the time",
	)
	_check(DaiDaiStages.is_unlocked(store, 1), "clearing stage 1 unlocks stage 2")
	var slower := stage.record_result(store, 90, 70, true)
	_check(
		not bool(slower["new_best_time"]) and int(slower["best_time"]) == 50
		and int(slower["best"]) == 120,
		"slower clears and lower scores keep the records",
	)
	var faster := stage.record_result(store, 60, 41, true)
	_check(bool(faster["new_best_time"]) and int(faster["best_time"]) == 41, "faster clears count")
	_check(DaiDaiStages.cleared_count(store) == 1, "cleared stages are counted once")
	var last := DaiDaiStages.new(DaiDaiStages.STAGES.size() - 1)
	_check(
		not bool(last.record_result(store, 1, 1, true)["unlocked_next"]),
		"the last stage unlocks nothing",
	)


func _test_translations() -> void:
	var parsed = JSON.parse_string(FileAccess.get_file_as_string("res://assets/i18n.json"))
	var keys: Array[String] = [
		"menu.stages", "stage.classic", "stage.classicDesc", "stage.locked", "stage.intro",
		"stage.clear", "stage.next", "stage.allClear", "stage.fail",
	]
	for goal in DaiDaiStages.GOAL_ICONS:
		keys.append("stage.goal.%s" % goal)
	for definition in DaiDaiStages.STAGES:
		keys.append("stage.%s.name" % definition["id"])
		keys.append("stage.%s.desc" % definition["id"])
	for locale in parsed:
		for key in keys:
			_check((parsed[locale] as Dictionary).has(key), "%s has %s" % [locale, key])


func _enter(game: DaiDaiGame, index: int, run: bool = true) -> void:
	# Stages are picked from a menu, never mid-run.
	game.reset_game(false)
	game.set_stage_mode(index)
	if run:
		game.reset_game(true)
	game.creatures.auto_spawn = false


func _unlock_all(game: DaiDaiGame) -> void:
	for i in range(DaiDaiStages.STAGES.size()):
		DaiDaiStages.new(i).record_result(game.progress, 0, 999, true)


func _set_worm(game: DaiDaiGame, cells: Array[Vector2], direction: Vector2) -> void:
	game.snake.cells = cells
	game.snake.previous_cells = cells.duplicate()
	game.snake.direction = direction
	game.snake.next_direction = direction
	game.snake.sync_visuals()
	game.invincible_until_ms = 0.0


func _clear_beans(game: DaiDaiGame) -> void:
	while not game.bean_spawner.beans.is_empty():
		game.bean_spawner.remove_at(0)


func _wrap(game: DaiDaiGame, cell: Vector2) -> Vector2:
	return DaiDaiRules.wrap_position(cell, game.cols, game.rows)


## A worm lying along `-direction` behind `head`, all on non-solid cells.
func _clear_line(game: DaiDaiGame, head: Vector2, direction: Vector2, length: int) -> bool:
	for k in range(length):
		if game.terrain.solid.has(game.terrain.cell_of(head - direction * k)):
			return false
	return true


func _worm_at(head: Vector2, direction: Vector2, length: int, game: DaiDaiGame) -> Array[Vector2]:
	var cells: Array[Vector2] = []
	for k in range(length):
		cells.append(_wrap(game, head - direction * k))
	return cells


func _test_classic_untouched(game: DaiDaiGame) -> void:
	game.reset_game(true)
	_check(game.stage == null and not game.terrain.active, "the game opens in the classic pond")
	_check(game.terrain.visuals == null, "the classic pond builds no terrain")
	_check(is_equal_approx(game.tick_interval(game.player_one), game.speed_ms), "classic ticks are unchanged")
	_check(game.creatures.excluded_kinds.is_empty(), "every creature visits the classic pond")
	_check(not game.creatures.terrain_check.is_valid(), "frogs perch anywhere in the classic pond")


func _test_stage_selection(game: DaiDaiGame) -> void:
	game.reset_game(false)
	game.set_stage_mode(1)
	_check(game.stage == null, "a locked stage cannot be picked")
	var saved_mode := game.mode
	game.mode = DaiDaiGame.MODE_DAIDAI
	_enter(game, 0, false)
	_check(game.stage != null and game.stage.index == 0, "stage 1 can be picked")
	_check(game.terrain.active and game.terrain.visuals != null, "the stage builds its terrain")
	_check(game.lives == DaiDaiStages.LIVES, "stages always start with three lives")
	_check(not game.has_unlimited_lives(), "Daidai mode's unlimited lives do not apply")
	_check(not game.can_change_mode(), "the difficulty is fixed in stages")
	_check(not game.hud.mode_button.visible, "the stage start screen hides the mode button")
	_check(game.hud.message_label.text.contains("🪷"), "the start prompt introduces the stage")
	_check(not game.meta_ui.daily_banner.text.is_empty(), "the banner shows the stage goal")
	game.mode = DaiDaiGame.MODE_HARD
	game.reset_game(true)
	game.mushrooms.clear()
	_check(game.spawn_mushroom(), "stages drop 1UP mushrooms whatever mode is selected")
	game.mushrooms.clear()
	var hi_before := game.hi_score
	game.score = hi_before + 1000
	game._record_hi_score()
	_check(game.hi_score == hi_before, "stage scores never become the classic high score")
	game.mode = saved_mode
	game.set_daily_mode(true)
	_check(game.stage == null and not game.terrain.active, "the daily challenge leaves stage mode")
	game.set_stage_mode(0)
	_check(game.daily == null and game.stage != null, "picking a stage leaves the daily challenge")


func _test_beans_avoid_terrain(game: DaiDaiGame) -> void:
	_unlock_all(game)
	for i in range(DaiDaiStages.STAGES.size()):
		_enter(game, i)
		for _k in range(150):
			game.bean_spawner.spawn_bean()
		var inside := 0
		for bean in game.bean_spawner.beans:
			if game.terrain.blocks_spawn(Vector2(bean["x"], bean["y"])):
				inside += 1
		_check(inside == 0, "%s: no bean spawns inside terrain" % game.stage.id())
		for _k in range(60):
			var cell := game._find_free_cell(50)
			if cell.x >= 0:
				_check(
					not game.terrain.blocks_spawn(Vector2(cell)),
					"%s: drops and mushrooms skip terrain" % game.stage.id(),
				)
		var head := game.snake.cells[0]
		_check(
			not game.terrain.blocks_path(head, head + Vector2.RIGHT * 6.0),
			"%s: the start lane is clear" % game.stage.id(),
		)


func _test_rock_costs_a_life(game: DaiDaiGame) -> void:
	_enter(game, 0)
	var rock := Vector2.INF
	for cell in game.terrain.solid:
		var candidate := Vector2(cell)
		if _clear_line(game, candidate - Vector2.RIGHT, Vector2.RIGHT, 5):
			rock = candidate
			break
	_check(rock != Vector2.INF, "the lotus pond has an approachable rock")
	if rock == Vector2.INF:
		return
	_clear_beans(game)
	_set_worm(game, _worm_at(_wrap(game, rock - Vector2.RIGHT * 2.0), Vector2.RIGHT, 4, game), Vector2.RIGHT)
	game._game_update()
	_check(game.lives == DaiDaiStages.LIVES, "the step next to a rock is safe")
	game._game_update()
	_check(game.lives == DaiDaiStages.LIVES - 1, "running into a lotus leaf or rock costs a life")
	_check(game.is_invincible() and not game.game_over, "a terrain hit grants invincibility")
	game.lives = 1
	game.invincible_until_ms = 0.0
	_set_worm(game, _worm_at(_wrap(game, rock - Vector2.RIGHT), Vector2.RIGHT, 4, game), Vector2.RIGHT)
	game._game_update()
	_check(game.game_over and not game.player_one.alive, "the last life lost on terrain ends the run")


func _test_waterweed_slows(game: DaiDaiGame) -> void:
	_enter(game, 1)
	var weed: Vector2i = game.terrain.weed.keys()[0]
	_set_worm(game, _worm_at(Vector2(weed), Vector2.RIGHT, 3, game), Vector2.RIGHT)
	_check(
		is_equal_approx(
			game.tick_interval(game.player_one), game.speed_ms * DaiDaiTerrain.WEED_SLOWDOWN
		),
		"waterweed stretches the tick interval",
	)


func _test_current_pushes(game: DaiDaiGame) -> void:
	_enter(game, 3)
	var start := Vector2.INF
	for cell in game.terrain.current:
		var candidate := Vector2(cell)
		if (
			game.terrain.current[cell] == Vector2.RIGHT
			and _clear_line(game, candidate + Vector2.DOWN * 2.0, Vector2.DOWN, 6)
			and game.terrain.current_at(candidate - Vector2.DOWN) == Vector2.ZERO
			and not game.terrain.blocks_path(candidate, candidate + Vector2(0.3, 1.0).normalized())
		):
			start = candidate
			break
	_check(start != Vector2.INF, "the rapids have a band to cross")
	if start == Vector2.INF:
		return
	_clear_beans(game)
	_set_worm(game, _worm_at(start, Vector2.DOWN, 4, game), Vector2.DOWN)
	var along := game.player_one.speed_ms * (1.0 - DaiDaiTerrain.CURRENT_SPEED)
	game.snake.next_direction = Vector2.RIGHT
	_check(is_equal_approx(game.tick_interval(game.player_one), along), "going with the flow is faster")
	game.snake.next_direction = Vector2.LEFT
	_check(
		game.tick_interval(game.player_one) > game.player_one.speed_ms,
		"swimming against the flow is slower",
	)
	game.snake.next_direction = Vector2.DOWN
	var before := game.snake.cells[0]
	game._game_update()
	var moved := DaiDaiRules.wrapped_delta(before, game.snake.cells[0], game.cols, game.rows)
	_check(moved.x > 0.2 and moved.y > 0.8, "the current pushes the worm downstream")
	_check(is_equal_approx(moved.length(), 1.0), "a push never changes the step length")
	_check(
		game.snake.next_direction.is_equal_approx(game.snake.direction),
		"the push keeps bending the heading until the player steers",
	)
	_check(game.lives == DaiDaiStages.LIVES, "the push cannot turn the worm into its own neck")
	# Head-on: straight against the flow keeps its heading, only slower.
	_check(
		game.terrain.drift(Vector2(start), Vector2.LEFT).is_equal_approx(Vector2.LEFT),
		"a head-on current only slows the worm",
	)


func _test_whirlpool_warp(game: DaiDaiGame) -> void:
	_enter(game, 2)
	var whirlpools := game.terrain.whirlpools
	var entry := Vector2(whirlpools[0]["cell"])
	var exit := Vector2(whirlpools[int(whirlpools[0]["partner"])]["cell"])
	_clear_beans(game)
	var midpoint := _wrap(game, entry + DaiDaiRules.wrapped_delta(entry, exit, game.cols, game.rows) * 0.5)
	game.bean_spawner.add_bean(midpoint, 0, false)
	_set_worm(game, _worm_at(entry - Vector2.RIGHT, Vector2.RIGHT, 3, game), Vector2.RIGHT)
	var length := game.snake.cells.size()
	game._game_update()
	var head := game.snake.cells[0]
	_check(
		head.is_equal_approx(_wrap(game, exit + Vector2.RIGHT)),
		"entering a whirlpool pops the head out of its partner: %s" % [head],
	)
	_check(game.lives == DaiDaiStages.LIVES, "warping across the pond is not a crash")
	_check(game.bean_spawner.beans.size() == 1, "a warp does not sweep beans across the pond")
	_check(game.snake.cells.size() == length, "the body follows through the whirlpool")
	game.snake.interpolate_visuals(0.3)
	_check(
		Vector2(game.snake.head_node.position.x, game.snake.head_node.position.z).distance_to(head)
		< 0.01,
		"the head snaps to the exit instead of sliding over the pond",
	)
	game._game_update()
	_check(
		game.snake.cells[0].is_equal_approx(_wrap(game, exit + Vector2.RIGHT * 2.0)),
		"the worm keeps swimming out of the exit whirlpool",
	)


func _test_laser_stops_at_rock(game: DaiDaiGame) -> void:
	_enter(game, 0)
	var rock := Vector2.INF
	for cell in game.terrain.solid:
		if cell.x >= 4:
			rock = Vector2(cell)
			break
	_clear_beans(game)
	game.golden_projectiles.clear()
	var start := rock - Vector2.RIGHT * 3.0
	game.golden_projectiles.append(
		{"x": start.x, "z": start.y, "dx": 0.4, "dz": 0.0, "life": 120, "node": null, "owner": 0},
	)
	var furthest := start.x
	for _i in range(40):
		if game.golden_projectiles.is_empty():
			break
		furthest = float(game.golden_projectiles[0]["x"])
		game._update_projectiles()
	_check(game.golden_projectiles.is_empty(), "rocks and lotus leaves stop the orange laser")
	_check(furthest < rock.x, "the laser never passes through a rock")
	_check(game.terrain.solid.has(Vector2i(rock)), "the laser does not break terrain")


func _test_goal_clears_and_unlocks(game: DaiDaiGame) -> void:
	game.progress = DaiDaiProgressStore.new("")
	game.achievements = DaiDaiAchievements.new(game.progress)
	game.achievements.unlocked.connect(game._on_achievement_unlocked)
	_enter(game, 0)
	_clear_beans(game)
	game.beans_eaten = game.stage.target() - 1
	var head := game.snake.cells[0]
	game.bean_spawner.add_bean(head + Vector2.RIGHT, 2, false)
	game._game_update()
	_check(game.game_over, "reaching the goal ends the stage")
	_check(game.player_one.alive and not game.snake.dead, "a cleared worm is not shown dead")
	_check(DaiDaiStages.is_cleared(game.progress, 0), "the clear is recorded")
	_check(DaiDaiStages.is_unlocked(game.progress, 1), "the clear unlocks stage 2")
	_check(game.achievements.is_unlocked("stage_first"), "the first clear unlocks Trailblazer")
	_check(not game.achievements.is_unlocked("stage_all"), "one clear is not every stage")
	_check(game.hud.message_label.text.contains("🎉"), "the clear is celebrated")
	game.reset_game(true)
	_check(game.stage.index == 1, "restarting after a clear plays the unlocked stage")
	_check(game.terrain.weed.size() > 0, "the next stage brings its own terrain")
	game.reset_game(true)
	_check(game.stage.index == 1, "restarting again replays the same stage")

	# A length goal raises the molt so shedding cannot undo the progress.
	_unlock_all(game)
	_enter(game, 4)
	_check(game.shed_length > game.stage.target(), "the bridges stage never molts before its goal")
	for i in range(DaiDaiStages.STAGES.size()):
		game.achievements.record_stages_cleared(DaiDaiStages.cleared_count(game.progress))
	_check(game.achievements.is_unlocked("stage_all"), "clearing every stage unlocks Pond Explorer")


func _test_failed_stage(game: DaiDaiGame) -> void:
	game.progress = DaiDaiProgressStore.new("")
	_enter(game, 0)
	game.score = 35
	game.lives = 1
	game._kill_players([game.player_one])
	_check(game.game_over and not DaiDaiStages.is_cleared(game.progress, 0), "dying fails the stage")
	_check(not DaiDaiStages.is_unlocked(game.progress, 1), "a failed stage unlocks nothing")
	_check(int(DaiDaiStages.read_record(game.progress, 0)["best"]) == 35, "a failed run still sets the best score")
	_check(game.stage_best == 35, "the HUD best follows the stage record")
	_check(game.hud.message_label.text.contains("💥"), "the failure message shows the goal progress")
	game.reset_game(true)
	_check(game.stage.index == 0, "retrying a failed stage replays it")


func _test_creatures_respect_terrain(game: DaiDaiGame) -> void:
	_unlock_all(game)
	_enter(game, 0)
	var creatures := game.creatures
	_check(
		creatures.excluded_kinds.has(DaiDaiPondCreatures.Kind.TURTLE),
		"turtles stay out of terrain stages",
	)
	for bean in game.bean_spawner.beans:
		bean["drop_phase"] = 0.0
	creatures.auto_spawn = true
	var turtles := 0
	for _i in range(480):
		creatures.advance(0.25)
		turtles = maxi(turtles, creatures.count(DaiDaiPondCreatures.Kind.TURTLE))
	creatures.auto_spawn = false
	_check(turtles == 0, "no turtle visits a stage")
	for _i in range(60):
		var spot := creatures._pick_frog_perch(Vector2(game.cols / 2.0, game.rows / 4.0))
		if spot != Vector2.INF:
			_check(not game.terrain.blocks_spawn(spot), "frogs never perch on terrain")
	game.reset_game(true)


func _test_stage_menu(game: DaiDaiGame) -> void:
	game.reset_game(false)
	game.set_stage_mode(-1)
	var menu := game.stage_menu
	var meta := game.meta_ui
	_check(menu.stages_button.visible and meta.menu_row.visible, "the start screen offers stages")
	var key := InputEventKey.new()
	key.keycode = KEY_L
	key.pressed = true
	menu._unhandled_input(key)
	_check(menu.is_open() and meta.is_overlay_open(), "L opens the stage picker")
	_check(not meta.menu_row.visible, "the picker hides the menu row")
	_check(
		menu.rows.size() == DaiDaiStages.STAGES.size() + 1,
		"the picker lists the classic pond and every stage",
	)
	game._steer(Vector2.DOWN)
	_check(game.paused and not game.has_started, "steering does not start a run behind the picker")
	game.progress = DaiDaiProgressStore.new("")
	menu._rebuild()
	menu.choose(2)
	_check(menu.is_open() and game.stage == null, "a locked stage stays closed")
	menu.cursor = 0
	menu.move_cursor(1)
	menu.choose()
	_check(not menu.is_open() and game.stage != null and game.stage.index == 0, "choosing a row plays it")
	_check(game.paused and not game.has_started, "a picked stage waits on its start screen")
	game.reset_game(true)
	game.set_paused(true)
	_check(not menu.stages_button.visible, "stages are not offered mid-run")
	menu.open()
	_check(not menu.is_open(), "the picker cannot open mid-run")


func _test_back_to_classic(game: DaiDaiGame) -> void:
	game.reset_game(false)
	game.stage_menu.open()
	game.stage_menu.choose(0)
	_check(game.stage == null, "the classic row returns to the open pond")
	_check(not game.terrain.active and game.terrain.visuals == null, "leaving stages removes the terrain")
	_check(game.creatures.excluded_kinds.is_empty(), "turtles return to the classic pond")
	_check(game.meta_ui.daily_banner.text.is_empty(), "the classic pond shows no stage banner")
	_check(game.can_change_mode(), "the classic pond can change difficulty again")
