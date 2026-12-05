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
	var packed_scene := load("res://scenes/Main.tscn") as PackedScene
	var main := packed_scene.instantiate()
	root.add_child(main)
	await process_frame

	var game := main as DaiDaiGame
	game.set_process(false)
	game.audio.set_muted(true)
	game.set_mode(DaiDaiGame.MODE_NORMAL)
	_check(game.creatures.creatures.is_empty(), "the pond starts without creatures")

	_test_schedule(game)
	_test_fish_bumps_bean(game)
	_test_slide_reserves_destination(game)
	_test_dragonfly_bonus(game)
	_test_frog_snatches_bean(game)
	_test_frog_scared_by_worm(game)
	_test_turtle_is_lethal(game)
	_test_turtle_waits_for_worm(game)
	_test_paused_creatures_freeze(game)
	_test_reset_clears_creatures(game)
	_test_debug_keys(game)
	_test_translations()

	game.free()
	packed_scene = null
	await process_frame
	if failures.is_empty():
		print("Godot pond creatures test passed")
		quit()
	else:
		for failure in failures:
			push_error(failure)
		quit(1)


func _fresh(game: DaiDaiGame) -> DaiDaiPondCreatures:
	game.reset_game(true)
	game.creatures.auto_spawn = false
	while not game.bean_spawner.beans.is_empty():
		game.bean_spawner.remove_at(0)
	return game.creatures


func _advance(creatures: DaiDaiPondCreatures, seconds: float) -> void:
	var elapsed := 0.0
	while elapsed < seconds:
		creatures.advance(STEP)
		elapsed += STEP


func _set_worm(game: DaiDaiGame, cells: Array[Vector2], direction: Vector2) -> void:
	game.snake.cells = cells
	game.snake.previous_cells = cells.duplicate()
	game.snake.direction = direction
	game.snake.next_direction = direction
	game.snake.sync_visuals()


func _add_bean(game: DaiDaiGame, cell: Vector2) -> Dictionary:
	game.bean_spawner.add_bean(cell, 0, false)
	return game.bean_spawner.beans[game.bean_spawner.beans.size() - 1]


func _alive(game: DaiDaiGame, bean: Dictionary) -> bool:
	for candidate in game.bean_spawner.beans:
		if is_same(candidate, bean):
			return true
	return false


func _test_schedule(game: DaiDaiGame) -> void:
	game.reset_game(true)
	for bean in game.bean_spawner.beans:
		bean["drop_phase"] = 0.0
	var creatures := game.creatures
	creatures.auto_spawn = true
	var seen := {}
	var max_per_kind := 0
	for _i in range(int(110.0 / 0.25)):
		creatures.advance(0.25)
		for kind in DaiDaiPondCreatures.Kind.values():
			var total := creatures.count(kind)
			max_per_kind = maxi(max_per_kind, total)
			if total > 0:
				seen[kind] = true
	_check(seen.size() == 4, "fish, dragonflies, frogs, and turtles all visit during play")
	_check(max_per_kind <= 1, "each creature kind visits one at a time")


func _test_fish_bumps_bean(game: DaiDaiGame) -> void:
	var creatures := _fresh(game)
	var bean := _add_bean(game, Vector2(8, 20))
	var bumped := [false]
	var on_bump := func(_cell: Vector2) -> void: bumped[0] = true
	creatures.fish_bumped_bean.connect(on_bump)
	creatures.spawn_fish(Vector2(-2.5, 20), Vector2.RIGHT)
	_check(creatures.count(DaiDaiPondCreatures.Kind.FISH) == 1, "a fish can be spawned")
	_advance(creatures, 10.0)
	creatures.fish_bumped_bean.disconnect(on_bump)
	_check(bumped[0], "a passing fish bumps a bean")
	_check(_alive(game, bean), "a bumped bean stays edible")
	_check(
		Vector2(bean["x"], bean["y"]).distance_to(Vector2(8, 20)) >= 1.0
		and float(bean["x"]) > 8.5,
		"a bumped bean slides along the fish's heading",
	)
	_check(
		float(bean["x"]) >= 0.0 and float(bean["x"]) <= game.cols - 1.0,
		"bumped beans stay inside the pond",
	)
	_check(creatures.count(DaiDaiPondCreatures.Kind.FISH) == 0, "the fish swims away")

	creatures = _fresh(game)
	for y in [19.5, 20.0, 20.5]:
		_add_bean(game, Vector2(8, y))
	var bump_count := [0]
	var count_bump := func(_cell: Vector2) -> void: bump_count[0] += 1
	creatures.fish_bumped_bean.connect(count_bump)
	creatures.spawn_fish(Vector2(-2.5, 20), Vector2.RIGHT)
	creatures.find_first(DaiDaiPondCreatures.Kind.FISH)["bumps"] = (
		DaiDaiPondCreatures.FISH_MAX_BUMPS - 1
	)
	_advance(creatures, 10.0)
	creatures.fish_bumped_bean.disconnect(count_bump)
	_check(bump_count[0] == 1, "a fish stops bumping beans at its limit, even within one frame")


func _test_slide_reserves_destination(game: DaiDaiGame) -> void:
	var creatures := _fresh(game)
	var bean := _add_bean(game, Vector2(10, 10))
	_check(creatures._push_bean(bean, Vector2.RIGHT, 3.0), "a bean can be pushed")
	var to := creatures.slides[0]["to"] as Vector2
	_check(
		creatures.reserves_cell(to) and game._is_occupied(to),
		"a sliding bean's destination counts as occupied",
	)
	var other := _add_bean(game, to + Vector2(0, 2.5))
	if creatures._push_bean(other, Vector2.UP, 2.5):
		_check(
			(creatures.slides[1]["to"] as Vector2).distance_to(to) > DaiDaiRules.PICKUP_RADIUS,
			"a second push cannot target a reserved destination",
		)
	_advance(creatures, DaiDaiPondCreatures.BEAN_SLIDE_TIME + STEP)
	_check(creatures.slides.is_empty(), "slides finish")
	_check(not creatures.reserves_cell(to), "a finished slide releases its destination")

	creatures = _fresh(game)
	bean = _add_bean(game, Vector2(10, 10))
	creatures._push_bean(bean, Vector2.RIGHT, 3.0)
	to = creatures.slides[0]["to"] as Vector2
	game.bean_spawner.remove_at(0)
	_check(not creatures.reserves_cell(to), "an eaten sliding bean releases its destination")


func _test_dragonfly_bonus(game: DaiDaiGame) -> void:
	var creatures := _fresh(game)
	var bean := _add_bean(game, Vector2(8, 30))
	_check(creatures.spawn_dragonfly(bean), "a dragonfly can target a bean")
	var dragonfly := creatures.find_first(DaiDaiPondCreatures.Kind.DRAGONFLY)
	_check(creatures.claim_bean_bonus(bean) == 0, "no bonus before the dragonfly lands")
	_advance(creatures, 2.0)
	_check(dragonfly["state"] == "perch", "the dragonfly lands on its bean")
	var node := dragonfly["node"] as Node3D
	_check(
		Vector2(node.position.x, node.position.z).distance_to(Vector2(8, 30)) < 0.1,
		"the dragonfly perches on top of the bean",
	)
	_set_worm(
		game,
		[Vector2(7, 30), Vector2(6, 30), Vector2(5, 30), Vector2(4, 30), Vector2(3, 30)],
		Vector2.RIGHT,
	)
	var score_before := game.score
	game._game_update()
	_check(not game.game_over, "eating the dragonfly bean is safe")
	_check(
		game.score == score_before + 5 + DaiDaiPondCreatures.DRAGONFLY_BONUS,
		"eating the dragonfly bean adds the bonus",
	)
	_check(dragonfly["state"] == "leave", "the dragonfly flies off after the bonus")
	_advance(creatures, 2.0)
	_check(creatures.count(DaiDaiPondCreatures.Kind.DRAGONFLY) == 0, "the dragonfly leaves the pond")


func _test_frog_snatches_bean(game: DaiDaiGame) -> void:
	var creatures := _fresh(game)
	var bean := _add_bean(game, Vector2(8, 20))
	var snatched := [false]
	var on_snatch := func(_cell: Vector2) -> void: snatched[0] = true
	creatures.frog_snatched_bean.connect(on_snatch)
	_check(creatures.spawn_frog(bean, Vector2(8, 23)), "a frog can target a bean")
	_advance(creatures, 6.0)
	creatures.frog_snatched_bean.disconnect(on_snatch)
	_check(snatched[0], "the frog snatches the bean with its tongue")
	_check(not _alive(game, bean), "a snatched bean leaves the pond")
	_check(game.bean_spawner.beans.size() == 1, "a replacement bean appears after a snatch")
	_check(not game.game_over, "frogs are harmless")
	_check(creatures.count(DaiDaiPondCreatures.Kind.FROG) == 0, "the frog dives away")

	creatures = _fresh(game)
	bean = _add_bean(game, Vector2(8, 20))
	creatures.spawn_frog(bean, Vector2(8, 23))
	var frog := creatures.find_first(DaiDaiPondCreatures.Kind.FROG)
	for _i in range(int(6.0 / STEP)):
		if frog["state"] == "tongue_out":
			break
		creatures.advance(STEP)
	_check(frog["state"] == "tongue_out", "the frog sticks its tongue out")
	bean["x"] = 9.4
	bean["y"] = 20.3
	var tip_gap := [INF]
	var on_tip := func(_cell: Vector2) -> void:
		var tip := (frog["tongue_tip"] as Node3D).global_position
		tip_gap[0] = Vector2(tip.x, tip.z).distance_to(Vector2(9.4, 20.3))
	creatures.frog_snatched_bean.connect(on_tip)
	_advance(creatures, DaiDaiPondCreatures.FROG_TONGUE_OUT_TIME + STEP)
	creatures.frog_snatched_bean.disconnect(on_tip)
	_check(not _alive(game, bean), "the frog still snatches a bean that slid within reach")
	_check(tip_gap[0] < 0.3, "the tongue follows a bean that slides mid-lick")


func _test_frog_scared_by_worm(game: DaiDaiGame) -> void:
	var creatures := _fresh(game)
	var bean := _add_bean(game, Vector2(8, 20))
	creatures.spawn_frog(bean, Vector2(8, 23))
	_advance(creatures, 0.8)
	_set_worm(
		game,
		[Vector2(8, 24.5), Vector2(8, 25.5), Vector2(8, 26.5), Vector2(8, 27.5), Vector2(8, 28.5)],
		Vector2.UP,
	)
	_advance(creatures, 2.0)
	_check(_alive(game, bean), "a worm nearby scares the frog before it snatches")
	_check(
		creatures.count(DaiDaiPondCreatures.Kind.FROG) == 0
		or creatures.find_first(DaiDaiPondCreatures.Kind.FROG)["state"] == "leave",
		"a scared frog leaps away",
	)


func _test_turtle_is_lethal(game: DaiDaiGame) -> void:
	var creatures := _fresh(game)
	var bean := _add_bean(game, Vector2(5, 20))
	var warned := [false]
	var on_warning := func(_entry: Vector2) -> void: warned[0] = true
	creatures.turtle_incoming.connect(on_warning)
	creatures.spawn_turtle(0, 20.0)
	creatures.turtle_incoming.disconnect(on_warning)
	var turtle := creatures.find_first(DaiDaiPondCreatures.Kind.TURTLE)
	_check(warned[0], "a turtle crossing is announced")
	_check(turtle["state"] == "warning", "the turtle waits off-screen while telegraphed")
	_check((turtle["marker"] as Node3D).visible, "the entry point shows a warning marker")
	_check(not (turtle["node"] as Node3D).visible, "the turtle is hidden during the warning")
	_advance(creatures, DaiDaiPondCreatures.TURTLE_WARNING_TIME + STEP)
	_check(turtle["state"] == "crawl", "the turtle starts crawling after the warning")

	var edge := game.cols - 1.0
	_check(
		not creatures.blocks_movement(Vector2(edge - 0.6, 20), Vector2(edge + 0.4, 20)),
		"turtles are not solid before they enter the pond",
	)
	while (turtle["pos"] as Vector2).x < 0.0:
		creatures.advance(STEP)
	_check(
		creatures.blocks_movement(Vector2(game.cols - 0.7, 20), Vector2(0.3, 20)),
		"turtle collisions follow the wrapped pond edge",
	)

	while (turtle["pos"] as Vector2).x < 7.0:
		creatures.advance(STEP)
	_check(_alive(game, bean), "a turtle never destroys beans")
	_check(absf(float(bean["y"]) - 20.0) >= 1.0, "a turtle nudges beans out of its lane")

	var position := turtle["pos"] as Vector2
	_check(
		creatures.blocks_movement(position + Vector2(0, -1.5), position + Vector2(0, -0.5)),
		"a worm head moving into the turtle is blocked",
	)
	_check(
		not creatures.blocks_movement(position + Vector2(0, -3.5), position + Vector2(0, -2.5)),
		"moving near but not into the turtle is safe",
	)

	var column: Array[Vector2] = []
	for i in range(DaiDaiRules.START_LENGTH):
		column.append(Vector2(position.x, position.y - 1.6 - i))
	_set_worm(game, column, Vector2.DOWN)
	game.god_mode = true
	game._game_update()
	_check(not game.game_over, "god mode passes through turtles")

	game.god_mode = false
	var lives_before := game.lives
	_set_worm(game, column, Vector2.DOWN)
	game._game_update()
	_check(
		not game.game_over and game.lives == lives_before - 1,
		"bumping into a turtle costs a life",
	)

	game.game_clock_ms = game.invincible_until_ms
	game.lives = 1
	_set_worm(game, column, Vector2.DOWN)
	game._game_update()
	_check(game.game_over, "bumping into a turtle on the last life ends the game")


func _test_turtle_waits_for_worm(game: DaiDaiGame) -> void:
	var creatures := _fresh(game)
	creatures.spawn_turtle(0, 20.0)
	var turtle := creatures.find_first(DaiDaiPondCreatures.Kind.TURTLE)
	_advance(creatures, DaiDaiPondCreatures.TURTLE_WARNING_TIME + STEP)
	_set_worm(
		game,
		[Vector2(3, 22), Vector2(3, 21), Vector2(3, 20), Vector2(3, 19), Vector2(3, 18)],
		Vector2.UP,
	)
	_advance(creatures, 8.0)
	var position := turtle["pos"] as Vector2
	_check(bool(turtle["waiting"]), "a turtle waits when the worm blocks its lane")
	_check(
		position.distance_to(Vector2(3, 20)) >= DaiDaiPondCreatures.TURTLE_WAIT_RADIUS - 0.01,
		"a waiting turtle never crawls into the worm",
	)
	_check(
		not creatures.blocks_movement(Vector2(3, 22), Vector2(3, 23)),
		"a worm moving away from a waiting turtle is safe",
	)
	_set_worm(
		game,
		[Vector2(12, 50), Vector2(11, 50), Vector2(10, 50), Vector2(9, 50), Vector2(8, 50)],
		Vector2.RIGHT,
	)
	_advance(creatures, 2.0)
	_check((turtle["pos"] as Vector2).x > position.x + 1.0, "the turtle resumes once the lane clears")

	creatures = _fresh(game)
	creatures.spawn_turtle(2, 7.0)
	turtle = creatures.find_first(DaiDaiPondCreatures.Kind.TURTLE)
	_advance(creatures, DaiDaiPondCreatures.TURTLE_WARNING_TIME + STEP)
	turtle["pos"] = Vector2(7, 28.5)
	_set_worm(
		game,
		[Vector2(6, 30), Vector2(5, 30), Vector2(4, 30), Vector2(3, 30), Vector2(2, 30)],
		Vector2.RIGHT,
	)
	_advance(creatures, 1.5)
	_check(
		not creatures.blocks_movement(Vector2(6, 30), Vector2(7, 30)),
		"a turtle never crawls into the worm head's next step",
	)
	_check(bool(turtle["waiting"]), "a turtle waits in front of an approaching worm head")

	creatures = _fresh(game)
	creatures.spawn_turtle(0, 20.0)
	turtle = creatures.find_first(DaiDaiPondCreatures.Kind.TURTLE)
	turtle["state"] = "crawl"
	turtle["pos"] = Vector2(game.cols - 0.6, 20)
	var bean := _add_bean(game, Vector2(1.5, 20))
	_check(
		creatures._turtle_near(Vector2(0.2, 20), DaiDaiPondCreatures.TURTLE_WAIT_RADIUS + 0.3),
		"turtle proximity wraps across the pond edge",
	)
	_check(
		not creatures._push_bean(bean, Vector2.LEFT, 3.0),
		"beans never slide next to a turtle across the pond edge",
	)


func _test_paused_creatures_freeze(game: DaiDaiGame) -> void:
	var creatures := _fresh(game)
	creatures.spawn_fish(Vector2(-2.5, 10), Vector2.RIGHT)
	var fish := creatures.find_first(DaiDaiPondCreatures.Kind.FISH)
	game.set_paused(true)
	var before := fish["pos"] as Vector2
	game._process(0.5)
	_check(fish["pos"] == before, "creatures freeze while the game is paused")
	game.set_paused(false)
	game._process(0.1)
	_check((fish["pos"] as Vector2).x > before.x, "creatures move with the game clock")


func _test_reset_clears_creatures(game: DaiDaiGame) -> void:
	var creatures := _fresh(game)
	_add_bean(game, Vector2(8, 20))
	creatures.spawn_fish()
	creatures.spawn_dragonfly()
	creatures.spawn_turtle()
	_check(creatures.creatures.size() == 3, "several creatures can share the pond")
	game.reset_game(false)
	_check(creatures.creatures.is_empty(), "a new game clears every creature")
	_check(creatures.get_child_count() == 0, "a new game frees creature visuals")


func _test_debug_keys(game: DaiDaiGame) -> void:
	var creatures := _fresh(game)
	_add_bean(game, Vector2(8, 20))
	_add_bean(game, Vector2(4, 40))
	var keys := {
		KEY_1: DaiDaiPondCreatures.Kind.FISH,
		KEY_2: DaiDaiPondCreatures.Kind.DRAGONFLY,
		KEY_3: DaiDaiPondCreatures.Kind.FROG,
		KEY_4: DaiDaiPondCreatures.Kind.TURTLE,
	}
	for key in keys:
		_check(game._try_debug_cheat(key, true), "shift+debug key %d is handled" % key)
		_check(creatures.count(keys[key]) == 1, "shift+debug key %d summons its creature" % key)


func _test_translations() -> void:
	var i18n := DaiDaiI18n.new()
	i18n.initialize()
	for locale in i18n.get_locales():
		var strings: Dictionary = i18n._dicts[locale]
		for key in ["fx.frog", "fx.turtle", "fx.dragonfly"]:
			_check(strings.has(key), "%s translates %s" % [locale, key])
		_check(
			String(strings.get("fx.dragonfly", "")).contains("{bonus}"),
			"%s shows the dragonfly bonus amount" % locale,
		)
