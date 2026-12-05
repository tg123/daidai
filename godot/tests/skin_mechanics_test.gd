extends SceneTree

## Shed-skin enclosure, aging and slipstream (DaiDaiSkinMechanics).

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
	_check(not game.skin_mechanics.enabled, "skin mechanics stay off in automated test runs")
	game.skin_mechanics.enabled = true
	game.reset_game(false)

	_test_enclosed_cells()
	_test_shed_enclosure(game)
	_test_open_shed_keeps_beans(game)
	_test_versus_enclosure(game)
	_test_aging_and_crumble(game)
	_test_crumble_waits_for_head(game)
	_test_shed_stamps_alternate_beans(game)
	_test_lifetimes(game)
	_test_daily_crumble_is_deterministic(game)
	_test_slipstream(game)
	_test_slipstream_speeds_up_ticks(game)
	_test_translations()

	game.free()
	packed_scene = null
	await process_frame
	if failures.is_empty():
		print("Godot skin mechanics test passed")
		quit()
	else:
		for failure in failures:
			push_error(failure)
		quit(1)


func _fresh(game: DaiDaiGame) -> void:
	game.reset_game(false)
	game.set_process(false)
	while not game.bean_spawner.beans.is_empty():
		game.bean_spawner.remove_at(0)
	game.gold_beans.clear()
	game.mushrooms.clear()


func _set_worm(game: DaiDaiGame, cells: Array[Vector2], direction: Vector2) -> void:
	_place(game.snake, cells, direction)


func _wall_grid(cols: int, rows: int, cells: Array[Vector2i]) -> PackedByteArray:
	var walls := PackedByteArray()
	walls.resize(cols * rows)
	walls.fill(0)
	for cell in cells:
		walls[cell.y * cols + cell.x] = 1
	return walls


func _test_enclosed_cells() -> void:
	# A 4x4 ring on a 10x10 torus seals the 2x2 inside; the outside is too big.
	var ring: Array[Vector2i] = []
	for i in range(4):
		ring.append_array([Vector2i(2 + i, 2), Vector2i(2 + i, 5), Vector2i(2, 2 + i), Vector2i(5, 2 + i)])
	var walls := _wall_grid(10, 10, ring)
	var seeds: Array[int] = [3 * 10 + 3, 0, 7 * 10 + 7]
	var inside := DaiDaiSkinMechanics.enclosed_cells(walls, 10, 10, seeds, 20)
	inside.sort()
	_check(inside == PackedInt32Array([33, 34, 43, 44]), "a closed ring encloses its inside: %s" % [inside])
	_check(
		DaiDaiSkinMechanics.enclosed_cells(walls, 10, 10, seeds, 3).is_empty(),
		"pockets bigger than the cap are not enclosed",
	)

	# The pond wraps, so a single full-width line encloses nothing, but two
	# lines cut a strip off the torus.
	var line: Array[Vector2i] = []
	for x in range(10):
		line.append(Vector2i(x, 3))
	var one_line := DaiDaiSkinMechanics.enclosed_cells(_wall_grid(10, 10, line), 10, 10, [40], 40)
	_check(one_line.is_empty(), "one wrapped line does not split the torus")
	for x in range(10):
		line.append(Vector2i(x, 6))
	var strip := DaiDaiSkinMechanics.enclosed_cells(_wall_grid(10, 10, line), 10, 10, [40, 0], 40)
	_check(strip.size() == 20, "two wrapped lines enclose the strip between them: %d" % strip.size())

	# Diagonal (8-connected) skin still seals a 4-connected flood.
	var diagonal: Array[Vector2i] = [
		Vector2i(2, 1), Vector2i(3, 2), Vector2i(2, 3), Vector2i(1, 2),
	]
	var diamond := DaiDaiSkinMechanics.enclosed_cells(_wall_grid(10, 10, diagonal), 10, 10, [22], 20)
	_check(diamond == PackedInt32Array([22]), "diagonal skin seals its pocket: %s" % [diamond])


## A 7x7 square loop of 24 cells: shedding it leaves 5 head cells and 19 skin
## pieces that together fence in the 5x5 inside.
func _loop_worm(origin: Vector2) -> Array[Vector2]:
	var cells: Array[Vector2] = []
	for x in range(7):
		cells.append(origin + Vector2(x, 0))
	for y in range(1, 7):
		cells.append(origin + Vector2(6, y))
	for x in range(5, -1, -1):
		cells.append(origin + Vector2(x, 6))
	for y in range(5, 0, -1):
		cells.append(origin + Vector2(0, y))
	return cells


func _test_shed_enclosure(game: DaiDaiGame) -> void:
	_fresh(game)
	var origin := Vector2(floorf(game.cols / 2.0) - 3, floorf(game.rows / 2.0) - 3)
	_set_worm(game, _loop_worm(origin), Vector2.LEFT)
	var inside := origin + Vector2(3, 3)
	var outside := origin + Vector2(3, -2)
	game.bean_spawner.add_bean(inside, 0, false)
	game.bean_spawner.add_bean(outside, 1, false)
	game.bean_spawner.add_bean(origin + Vector2.LEFT, 2, false)
	game._game_update()
	_check(game.shed_skin.size() == 20, "the loop sheds 20 pieces: %d" % game.shed_skin.size())
	_check(game._array_has_cell(game.gold_beans, inside), "a bean inside the fence turns gold")
	_check(not game.bean_spawner.has_cell(inside), "the fenced bean leaves the bean list")
	_check(not game._array_has_cell(game.gold_beans, outside), "beans outside the fence stay normal")
	_check(game.bean_spawner.has_cell(outside), "the outside bean is untouched")
	_check(
		game.bean_spawner.beans.size() == 3,
		"replacement beans keep the pond stocked: %d" % game.bean_spawner.beans.size(),
	)
	_check(game.achievements.is_unlocked("skin_fence"), "fencing beans unlocks skin_fence")


func _place(worm: DaiDaiSnake, cells: Array[Vector2], direction: Vector2) -> void:
	worm.cells = cells
	worm.previous_cells = cells.duplicate()
	worm.direction = direction
	worm.next_direction = direction
	worm.eaten_colors.clear()
	worm.sync_visuals()


## Versus: `shedder` closes a loop around a bean on the same tick that the
## other worm eats. Returns whether the fenced bean turned gold.
func _versus_enclosure(game: DaiDaiGame, shedder_index: int, rival_casts_green: bool) -> bool:
	_fresh(game)
	var shedder := game.players[shedder_index]
	var rival := game.players[1 - shedder_index]
	var origin := Vector2(3, 40)
	_place(shedder.snake, _loop_worm(origin), Vector2.LEFT)
	_place(rival.snake, _column(game, 14, 10), Vector2.UP)
	var inside := origin + Vector2(3, 3)
	game.bean_spawner.add_bean(inside, 0, false)
	game.bean_spawner.add_bean(origin + Vector2.LEFT, 0, false)
	game.bean_spawner.add_bean(Vector2(14, 9), 2, false)
	if rival_casts_green:
		rival.combo_color = 2
		rival.combo_count = DaiDaiRules.COMBO_THRESHOLD - 1
	game._game_update()
	_check(not game.game_over, "both versus worms survive the enclosure tick")
	return game._array_has_cell(game.gold_beans, inside)


func _test_versus_enclosure(game: DaiDaiGame) -> void:
	game.screen_size_override = Vector2(1280, 720)
	game.set_versus(true)
	game.skin_mechanics.enabled = true
	_check(game.versus, "versus starts for the enclosure test")
	_check(
		_versus_enclosure(game, 0, false) and _versus_enclosure(game, 1, false),
		"either versus player can fence beans in",
	)
	# The rival's same-tick green reclaims 5 fence pieces before enclosures
	# resolve, whichever player moves first.
	_check(
		not _versus_enclosure(game, 0, true) and not _versus_enclosure(game, 1, true),
		"same-tick versus effects resolve before enclosures regardless of player order",
	)
	game.set_versus(false)


func _test_open_shed_keeps_beans(game: DaiDaiGame) -> void:
	_fresh(game)
	var cells: Array[Vector2] = []
	var x := floorf(game.cols / 2.0)
	for y in range(24):
		cells.append(Vector2(x, 10 + y))
	_set_worm(game, cells, Vector2.UP)
	var beside := Vector2(x + 2, 20)
	game.bean_spawner.add_bean(beside, 0, false)
	game._eat_bean({"x": x, "y": 9, "color": 2})
	_check(game.shed_skin.size() == 19, "a straight worm sheds too")
	_check(game.skin_mechanics.flush_enclosures() == 0, "a straight shed encloses nothing")
	_check(game.gold_beans.is_empty(), "a straight shed gilds nothing")
	_check(game.bean_spawner.has_cell(beside), "beans next to open skin stay normal")


func _test_aging_and_crumble(game: DaiDaiGame) -> void:
	_fresh(game)
	var mechanics := game.skin_mechanics
	var cell := Vector2(2, 2)
	_set_worm(game, _column(game, 8, 60), Vector2.UP)
	game.shed_skin = [{"x": cell.x, "y": cell.y, "life": DaiDaiGame.SHED_VISUAL_LIFE}]
	game.game_clock_ms = 1000.0
	mechanics.update_aging()
	var skin := game.shed_skin[0]
	var due := float(skin["crumble_ms"])
	_check(is_equal_approx(due, 1000.0 + mechanics.lifetime_ms), "untimed skin starts aging now")
	_check(not bool(skin["crack"]), "fresh skin is not cracking")

	game.game_clock_ms = due - DaiDaiSkinMechanics.CRACK_MS * 0.5
	mechanics.update_aging()
	_check(bool(skin["crack"]) and float(skin["age"]) > 0.9, "old skin darkens and cracks before it crumbles")
	game._sync_effect_entities()
	var material := game.effects.skin_nodes[0].material_override as StandardMaterial3D
	_check(
		material.albedo_color.v < DaiDaiEffects.SKIN_COLOR.v * 0.7,
		"aged skin is drawn darker",
	)
	_check(game.effects.cracking_skin.size() == 1, "cracking skin trembles")
	_check(game.shed_skin.size() == 1, "cracking skin is still a wall")

	game.game_clock_ms = due
	mechanics.update_aging()
	_check(game.shed_skin.is_empty(), "skin crumbles when its time is up")
	_check(game.bean_spawner.has_cell(cell), "crumbled skin leaves a bean behind")
	game._sync_effect_entities()
	_check(game.effects.skin_nodes.is_empty(), "crumbled skin disappears")


func _column(game: DaiDaiGame, x: int, y: int) -> Array[Vector2]:
	var cells: Array[Vector2] = []
	for i in range(DaiDaiRules.START_LENGTH):
		cells.append(Vector2(x, (y + i) % game.rows))
	return cells


func _test_crumble_waits_for_head(game: DaiDaiGame) -> void:
	_fresh(game)
	var mechanics := game.skin_mechanics
	_set_worm(game, _column(game, 5, 20), Vector2.UP)
	var near := Vector2(7, 18)
	game.shed_skin = [{"x": near.x, "y": near.y, "life": 600, "crumble_ms": 500.0, "born_ms": 0.0}]
	game.game_clock_ms = 600.0
	mechanics.update_aging()
	_check(game.shed_skin.size() == 1, "skin never crumbles right next to a worm head")
	_set_worm(game, _column(game, 12, 40), Vector2.UP)
	mechanics.update_aging()
	_check(game.shed_skin.is_empty(), "skin crumbles once the head moves away")
	_check(game.bean_spawner.has_cell(near), "the delayed crumble still leaves a bean")

	# A crumble onto an occupied spot only leaves dust.
	_fresh(game)
	_set_worm(game, _column(game, 5, 20), Vector2.UP)
	var blocked := Vector2(12, 50)
	game.gold_beans.append({"x": blocked.x, "y": blocked.y, "life": 300})
	game.shed_skin = [{"x": blocked.x, "y": blocked.y, "life": 600, "crumble_ms": 0.0, "born_ms": 0.0}]
	game.game_clock_ms = 10.0
	mechanics.update_aging()
	_check(
		game.shed_skin.is_empty() and not game.bean_spawner.has_cell(blocked),
		"a crumble onto an occupied spot adds no bean",
	)

	# A pond already brimming with beans only gets dust.
	_fresh(game)
	_set_worm(game, _column(game, 5, 20), Vector2.UP)
	var spawner := game.bean_spawner
	for i in range(spawner.target_count + DaiDaiSkinMechanics.CRUMBLE_BEAN_SURPLUS):
		spawner.add_bean(Vector2(i % 3, 60 + i / 3), 0, false)
	var full := Vector2(12, 40)
	game.shed_skin = [{"x": full.x, "y": full.y, "life": 600, "crumble_ms": 0.0, "born_ms": 0.0}]
	mechanics.update_aging()
	_check(
		game.shed_skin.is_empty() and not spawner.has_cell(full),
		"crumbling never pushes the pond past its bean surplus",
	)


func _test_shed_stamps_alternate_beans(game: DaiDaiGame) -> void:
	_fresh(game)
	var cells: Array[Vector2] = []
	for y in range(24):
		cells.append(Vector2(3, 10 + y))
	_set_worm(game, cells, Vector2.UP)
	game.game_clock_ms = 2000.0
	game._eat_bean({"x": 3, "y": 9, "color": 2})
	var lifetime := game.skin_mechanics.lifetime_ms
	var first := game.shed_skin[0]
	var second := game.shed_skin[1]
	_check(
		is_equal_approx(float(first["crumble_ms"]), 2000.0 + lifetime)
		and is_equal_approx(
			float(second["crumble_ms"]),
			2000.0 + lifetime + DaiDaiSkinMechanics.CRUMBLE_STAGGER_MS,
		),
		"one shed crumbles piece by piece from the old tail end",
	)
	var with_beans := game.shed_skin.filter(func(skin: Dictionary) -> bool: return bool(skin["bean"]))
	_check(with_beans.size() == 10, "every other piece crumbles into a bean: %d" % with_beans.size())


func _test_lifetimes(game: DaiDaiGame) -> void:
	var mechanics := game.skin_mechanics
	game.set_mode(DaiDaiGame.MODE_DAIDAI)
	_check(mechanics.lifetime_ms == 60000.0, "Daidai mode skin lasts 60s")
	game.set_mode(DaiDaiGame.MODE_HARD)
	_check(mechanics.lifetime_ms == 120000.0, "Hard mode skin lasts 120s")
	game.set_mode(DaiDaiGame.MODE_NORMAL)
	_check(mechanics.lifetime_ms == 90000.0, "Normal mode skin lasts 90s")
	game.set_daily_mode(true, 20261205)
	_check(mechanics.lifetime_ms == 90000.0, "daily skin lasts 90s whatever the mode")
	game.set_daily_mode(false)


func _daily_crumble_color(game: DaiDaiGame) -> int:
	game.set_daily_mode(true, 20261205)
	game.set_process(false)
	while not game.bean_spawner.beans.is_empty():
		game.bean_spawner.remove_at(0)
	_set_worm(game, _column(game, 2, 60), Vector2.UP)
	var cell := Vector2(12, 10)
	game.shed_skin = [{"x": cell.x, "y": cell.y, "life": 600, "crumble_ms": 0.0, "born_ms": 0.0}]
	game.game_clock_ms = 10.0
	game.skin_mechanics.update_aging()
	var index := game.bean_spawner.index_at(cell)
	return int(game.bean_spawner.beans[index]["color"]) if index >= 0 else -1


func _test_daily_crumble_is_deterministic(game: DaiDaiGame) -> void:
	var colors: Array[int] = []
	for _i in range(3):
		colors.append(_daily_crumble_color(game))
	_check(colors[0] >= 0 and colors.count(colors[0]) == 3, "daily crumble colors are seeded: %s" % [colors])
	game.set_daily_mode(false)


func _test_slipstream(game: DaiDaiGame) -> void:
	_fresh(game)
	var mechanics := game.skin_mechanics
	var head := Vector2(5, 20)
	_set_worm(game, _column(game, 5, 20), Vector2.UP)
	game.shed_skin = [{"x": head.x + 1, "y": head.y, "life": 600}]
	_check(mechanics.is_alongside_skin(head, Vector2.UP), "skin right beside the head is a draft")
	game.shed_skin = [{"x": head.x - 1, "y": head.y + 1, "life": 600}]
	_check(mechanics.is_alongside_skin(head, Vector2.UP), "skin beside and behind is a draft")
	game.shed_skin = [{"x": head.x + 1, "y": head.y - 1, "life": 600}]
	_check(not mechanics.is_alongside_skin(head, Vector2.UP), "skin ahead is not a draft")
	game.shed_skin = [{"x": head.x, "y": head.y + 1, "life": 600}]
	_check(not mechanics.is_alongside_skin(head, Vector2.UP), "skin straight behind is not a draft")

	# Glide up a column of skin, then leave it.
	_fresh(game)
	var x := 6
	var start_y := 60
	_set_worm(game, _column(game, x, start_y), Vector2.UP)
	game.shed_skin = []
	for i in range(22):
		game.shed_skin.append({"x": x + 1, "y": start_y - 22 + i, "life": 600, "crumble_ms": 1.0e12, "born_ms": 0.0})
	var player := game.player_one
	var base_ms := player.speed_ms
	game._game_update()
	game._game_update()
	var score := game.score
	game.bean_spawner.add_bean(Vector2(x, start_y - 3), 0, false)
	game._game_update()
	_check(
		game.score == score + 5 + DaiDaiSkinMechanics.SLIPSTREAM_BEAN_BONUS,
		"a bean eaten while drafting scores the slipstream bonus: %d" % (game.score - score),
	)
	while not game.bean_spawner.beans.is_empty():
		game.bean_spawner.remove_at(0)
	_check(
		player.tick_scale == DaiDaiSkinMechanics.SLIPSTREAM_TICK_SCALE
		and is_equal_approx(player.tick_ms(), base_ms * DaiDaiSkinMechanics.SLIPSTREAM_TICK_SCALE),
		"drafting shortens the tick interval",
	)
	_check(player.speed_ms == base_ms, "slipstream leaves the base speed alone")
	for _i in range(19):
		game._game_update()
	_check(player.slipstream_streak == 22, "the draft streak counts moves in a row: %d" % player.slipstream_streak)
	_check(game.achievements.is_unlocked("slipstream_20"), "a 20-move draft unlocks slipstream_20")
	game._game_update()
	_check(player.slipstream_streak == 23, "skin beside and behind the head still drafts")
	game._game_update()
	_check(player.tick_scale == DaiDaiSkinMechanics.SLIPSTREAM_TICK_SCALE, "the draft lingers briefly")
	game._game_update()
	_check(player.tick_scale == 1.0 and player.slipstream_streak == 0, "the draft fades after leaving the skin")
	score = game.score
	game.bean_spawner.add_bean(game.snake.cells[0] + Vector2.UP, 0, false)
	game._game_update()
	_check(game.score == score + 5, "beans away from skin score normally")

	# Slipstream stacks multiplicatively with the red boost.
	game.trigger_magic(0)
	player.slipstream_linger = DaiDaiSkinMechanics.SLIPSTREAM_LINGER_TICKS
	player.tick_scale = DaiDaiSkinMechanics.SLIPSTREAM_TICK_SCALE
	_check(
		is_equal_approx(player.tick_ms(), player.speed_ms * DaiDaiSkinMechanics.SLIPSTREAM_TICK_SCALE)
		and player.speed_ms < base_ms,
		"slipstream stacks with the red boost",
	)
	game.reset_game(false)
	_check(game.player_one.tick_scale == 1.0, "a new run clears the slipstream")


func _test_slipstream_speeds_up_ticks(game: DaiDaiGame) -> void:
	_fresh(game)
	_set_worm(game, _column(game, 6, 40), Vector2.UP)
	game.set_paused(false)
	var player := game.player_one
	player.speed_ms = 100.0
	player.accumulator_ms = 0.0
	player.tick_scale = DaiDaiSkinMechanics.SLIPSTREAM_TICK_SCALE
	game._process(0.09)
	_check(game.snake.cells[0] == Vector2(6, 39), "a drafting worm ticks before its normal interval")
	player.tick_scale = 1.0
	player.accumulator_ms = 0.0
	game._process(0.09)
	_check(game.snake.cells[0] == Vector2(6, 39), "without the draft the same frame does not tick")
	game.set_paused(true)


func _test_translations() -> void:
	var parsed = JSON.parse_string(FileAccess.get_file_as_string("res://assets/i18n.json"))
	for locale in parsed:
		var table := parsed[locale] as Dictionary
		_check(
			table.has("fx.slipstream") and String(table.get("fx.skinEnclose", "")).contains("{count}"),
			"%s has the shed-skin effect texts" % locale,
		)
