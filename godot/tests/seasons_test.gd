extends SceneTree

## Day/night, seasons (daily night / autumn / winter rules) and melodic eating.

var failures: Array[String] = []


func _initialize() -> void:
	call_deferred("_run")


func _check(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)


func _run() -> void:
	OS.set_environment("DAIDAI_TEST", "1")
	_test_chain_steps()
	_test_tone()
	_test_cycle()

	var packed_scene := load("res://scenes/Main.tscn") as PackedScene
	var main := packed_scene.instantiate()
	root.add_child(main)
	await process_frame
	var game := main as DaiDaiGame
	game.set_process(false)
	(game.audio as DaiDaiAudio).set_muted(true)
	_test_classic_is_unchanged(game)
	_test_cosmetic_seasons(game)
	_test_night_rule(game)
	_test_autumn_rule(game)
	_test_winter_rule(game)
	_test_winter_is_reproducible(game)
	_test_melodic_eating(game)
	await _test_mute(game)

	main.free()
	packed_scene = null
	await process_frame
	if failures.is_empty():
		print("Godot seasons test passed")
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


func _test_chain_steps() -> void:
	var cases := [
		[[], 0],
		[[2], 1],
		[[2, 2], 2],
		[[2, 2, 2, 2], 4],
		[[2, 2, 2, 2, 2], 5],
		[[0, 1, 2], 3],
		[[0, 1, 2, 3, 4], 5],
		[[0, 0, 1], 2],
		[[0, 0, 0, 1], 4],
		[[0, 0, 0, 1, 1], 5],
		[[0, 1, 0, 1], 4],
		[[3, 0, 1, 0, 1], 4],
		[[0, 0, 0, 1, 0], 3],
		[[4, 4, 0, 1, 1], 2],
	]
	for entry in cases:
		var history: Array[int] = []
		history.assign(entry[0])
		var step := DaiDaiMelody.chain_step(history)
		_check(step == entry[1], "chain step of %s is %d, got %d" % [entry[0], entry[1], step])
	_check(
		DaiDaiMelody.chain_step([0, 0, 0, 0, 0] as Array[int], 2) == 3
		and DaiDaiMelody.chain_step([0, 0, 0, 0] as Array[int], 4) == 4
		and DaiDaiMelody.chain_step([1, 0, 0, 0, 0] as Array[int], 2) == 3,
		"a one-color tail past three beans follows the same-color counter",
	)
	_check(
		DaiDaiMelody.note_for_step(1) < DaiDaiMelody.note_for_step(3)
		and DaiDaiMelody.note_for_step(4) < DaiDaiMelody.note_for_step(5),
		"longer chains play higher notes",
	)
	_check(
		is_equal_approx(DaiDaiMelody.note_for_step(5), DaiDaiMelody.note_for_step(1) * 2.0),
		"the fifth bean resolves an octave above the first",
	)


func _test_tone() -> void:
	var tone := DaiDaiMelody.create_tone(DaiDaiMelody.PHRASE[0])
	var frames := int(DaiDaiMelody.MIX_RATE * DaiDaiMelody.NOTE_SECONDS)
	_check(
		tone.format == AudioStreamWAV.FORMAT_16_BITS and not tone.stereo
		and tone.data.size() == frames * 2,
		"tones are mono 16-bit samples",
	)
	_check(
		absi(tone.data.decode_s16(0)) < 200 and absi(tone.data.decode_s16(tone.data.size() - 2)) < 200,
		"tones start and end near silence (no clicks)",
	)
	var peak := 0
	for i in range(0, tone.data.size(), 2):
		peak = maxi(peak, absi(tone.data.decode_s16(i)))
	_check(peak > 8000 and peak < 32767, "tones are audible without clipping: %d" % peak)


func _test_cycle() -> void:
	_check(DaiDaiSeasons.cycle_night(0.0) == 0.0, "runs start in daylight")
	_check(DaiDaiSeasons.cycle_night(DaiDaiSeasons.DUSK_START_MS - 1.0) == 0.0, "day lasts until dusk")
	var dusk := DaiDaiSeasons.cycle_night(
		(DaiDaiSeasons.DUSK_START_MS + DaiDaiSeasons.NIGHT_START_MS) / 2.0,
	)
	_check(dusk > 0.0 and dusk < 1.0, "dusk fades in")
	_check(DaiDaiSeasons.cycle_night(140000.0) == 1.0, "night falls after dusk")
	_check(
		DaiDaiSeasons.cycle_night(DaiDaiSeasons.DAY_CYCLE_MS - 1.0) < 0.01,
		"dawn brings the day back",
	)
	_check(
		DaiDaiSeasons.cycle_night(DaiDaiSeasons.DAY_CYCLE_MS + 140000.0) == 1.0,
		"the cycle repeats",
	)
	_check(
		DaiDaiSeasons.season_for_month(4) == "spring"
		and DaiDaiSeasons.season_for_month(7) == "summer"
		and DaiDaiSeasons.season_for_month(10) == "autumn"
		and DaiDaiSeasons.season_for_month(12) == "winter"
		and DaiDaiSeasons.season_for_month(1) == "winter",
		"calendar months map to seasons",
	)
	for modifier in DaiDaiDailyChallenge.SEASON_RULES:
		_check(modifier in DaiDaiDailyChallenge.MODIFIERS, "%s is a daily modifier" % modifier)
		var challenge := DaiDaiDailyChallenge.new(_day_with(modifier))
		_check(challenge.season_rule() == modifier, "%s day applies its season rule" % modifier)
	_check(
		DaiDaiDailyChallenge.new(_day_with("duo")).season_rule().is_empty(),
		"other daily modifiers have no season rule",
	)
	var seasonal_before := false
	var seasonal_after := false
	for offset in range(120):
		var unix := 1767268800 + offset * 86400
		var before := DaiDaiDailyChallenge.date_key(Time.get_date_dict_from_unix_time(unix))
		var picker := RandomNumberGenerator.new()
		picker.seed = before
		var legacy := DaiDaiDailyChallenge.MODIFIERS[
			picker.randi_range(0, DaiDaiDailyChallenge.LEGACY_MODIFIER_COUNT - 1)
		]
		_check(
			DaiDaiDailyChallenge.modifier_for(before) == legacy,
			"days before the season rules keep their modifier: %d" % before,
		)
		seasonal_before = seasonal_before or legacy in DaiDaiDailyChallenge.SEASON_RULES
		var after := DaiDaiDailyChallenge.date_key(
			Time.get_date_dict_from_unix_time(1796904000 + offset * 86400)
		)
		seasonal_after = (
			seasonal_after
			or DaiDaiDailyChallenge.modifier_for(after) in DaiDaiDailyChallenge.SEASON_RULES
		)
	_check(not seasonal_before and seasonal_after, "season rules only start from their launch day")


func _test_classic_is_unchanged(game: DaiDaiGame) -> void:
	var seasons := game.seasons
	game.set_daily_mode(false)
	_check(seasons.rule.is_empty() and seasons.season.is_empty(), "classic tests have no season")
	_check(game.snake.max_turn == 0.0, "classic turns are instant")
	_check(seasons.leaves.is_empty() and game.effects.water_frost == 0.0, "classic has no leaves or ice")
	seasons._update_overlay()
	_check(not seasons.overlay_layer.visible, "the overlay is hidden when there is nothing to draw")
	game.set_paused(false)
	game._steer(Vector2.DOWN)
	game._game_update()
	_check(game.snake.direction.is_equal_approx(Vector2.DOWN), "classic snaps to the new heading")
	game._steer(Vector2(-0.3, -1.0))
	_check(game.snake.next_direction.is_equal_approx(Vector2.DOWN), "classic keeps the neck guard")


func _test_cosmetic_seasons(game: DaiDaiGame) -> void:
	var seasons := game.seasons
	seasons.cosmetic = true
	seasons.calendar_month = 12
	game.reset_game(false)
	_check(seasons.season == "winter", "December is winter")
	_check(
		is_equal_approx(game.effects.water_frost, DaiDaiSeasons.COSMETIC_FROST),
		"cosmetic winter frosts the water lightly",
	)
	var material := game.effects.water_mesh.material_override as ShaderMaterial
	_check(
		is_equal_approx(float(material.get_shader_parameter("frost")), DaiDaiSeasons.COSMETIC_FROST),
		"the water shader receives the frost",
	)
	_check(game.snake.max_turn == 0.0, "cosmetic winter never adds ice inertia")
	seasons._update_overlay()
	_check(seasons.overlay_layer.visible, "winter snow shows the overlay")
	_check(seasons.night_darkness() == 0.0, "cosmetic runs start in daylight")
	game.game_clock_ms = 140000.0
	_check(
		is_equal_approx(seasons.night_darkness(), DaiDaiSeasons.COSMETIC_NIGHT_DARKNESS),
		"cosmetic night stays mild",
	)

	seasons.calendar_month = 10
	game.reset_game(false)
	_check(
		seasons.season == "autumn" and seasons.leaves.size() == DaiDaiSeasons.COSMETIC_START_LEAVES,
		"cosmetic autumn floats a few leaves",
	)
	var hidden := 0
	for bean in game.bean_spawner.beans:
		if seasons.covers(Vector2(bean["x"], bean["y"])):
			hidden += 1
	_check(hidden == 0, "cosmetic leaves do not land on beans")
	_check(game.effects.water_frost == 0.0, "autumn clears the frost")
	seasons.cosmetic = false
	seasons.calendar_month = 0
	game.reset_game(false)


func _test_night_rule(game: DaiDaiGame) -> void:
	var seasons := game.seasons
	game.set_daily_mode(true, _day_with("night"))
	_check(seasons.rule == "night", "night day applies the night rule")
	_check(
		is_equal_approx(seasons.night_darkness(), DaiDaiSeasons.RULE_NIGHT_DARKNESS),
		"the night rule darkens the pond from the start",
	)
	_check(game.snake.max_turn == 0.0 and seasons.leaves.is_empty(), "night changes nothing else")
	seasons.darkness = seasons.night_darkness()
	seasons._update_overlay()
	var count := int(seasons.overlay_material.get_shader_parameter("light_count"))
	_check(seasons.overlay_layer.visible, "night shows the overlay")
	_check(
		count > DaiDaiSeasons.FIREFLY_COUNT and count <= DaiDaiSeasons.MAX_LIGHTS,
		"the head, fireflies and glowing beans light the night: %d" % count,
	)
	seasons.reduced_quality = true
	seasons._update_overlay()
	count = int(seasons.overlay_material.get_shader_parameter("light_count"))
	_check(
		count <= DaiDaiSeasons.REDUCED_MAX_LIGHTS and count > 1,
		"reduced quality caps the light count: %d" % count,
	)
	seasons.reduced_quality = false
	game.shed_skin.append({"x": 3.0, "y": 3.0, "life": 600, "owner": 0})
	seasons._update_overlay()
	count = int(seasons.overlay_material.get_shader_parameter("light_count"))
	var hazard_lit := false
	for i in range(count):
		hazard_lit = hazard_lit or is_equal_approx(seasons.light_data[i].w, 0.7)
	_check(hazard_lit, "shed skin stays faintly lit at night")
	game.shed_skin.clear()


func _test_autumn_rule(game: DaiDaiGame) -> void:
	var seasons := game.seasons
	game.set_daily_mode(true, _day_with("autumn"))
	_check(
		seasons.rule == "autumn" and seasons.leaves.size() == DaiDaiSeasons.RULE_START_LEAVES,
		"autumn day starts with leaves on the water",
	)
	var hidden: Array[Vector2] = []
	for bean in game.bean_spawner.beans:
		var cell := Vector2(bean["x"], bean["y"])
		if seasons.covers(cell):
			hidden.append(cell)
	_check(hidden.size() >= DaiDaiSeasons.RULE_START_LEAVES, "autumn leaves hide beans: %d" % hidden.size())
	var layout := _leaf_layout(seasons)
	game.reset_game(false)
	_check(_leaf_layout(seasons) == layout, "daily leaves are reproducible")

	# Swimming past a leaf pushes it aside and reveals what it hid.
	var leaf: Dictionary = seasons.leaves[0]
	var spot: Vector2 = leaf["pos"]
	seasons.on_worm_moved(spot - Vector2(1.5, 0.0), spot - Vector2(0.5, 0.0), true)
	for _i in range(6):
		seasons.on_worm_moved(Vector2.ZERO, Vector2.ZERO, true)
	var moved := DaiDaiRules.wrapped_delta(spot, leaf["pos"], game.cols, game.rows).length()
	_check(moved > DaiDaiSeasons.LEAF_COVER_RADIUS, "a pushed leaf drifts off its spot: %.2f" % moved)

	var before := seasons.leaves.size()
	for _i in range(DaiDaiSeasons.LEAF_FALL_EVERY_TICKS):
		seasons.on_worm_moved(Vector2.ZERO, Vector2.ZERO, true)
	_check(seasons.leaves.size() == before + 1, "new leaves keep falling during the run")
	for _i in range(DaiDaiSeasons.LEAF_FALL_EVERY_TICKS * 10):
		seasons.on_worm_moved(Vector2.ZERO, Vector2.ZERO, true)
	_check(seasons.leaves.size() == DaiDaiSeasons.RULE_MAX_LEAVES, "leaves are capped")

	# A hidden bean is still a normal bean: the worm eats it on contact.
	game.reset_game(false)
	game.set_paused(false)
	var spawner := game.bean_spawner
	var head := game.snake.cells[0]
	var target := DaiDaiRules.wrap_position(head + Vector2.RIGHT, game.cols, game.rows)
	spawner.add_bean(target, 0, false)
	seasons.leaves[0]["pos"] = target
	_check(seasons.covers(target), "the bean ahead is under a leaf")
	var eaten := game.beans_eaten
	game._game_update()
	_check(game.beans_eaten == eaten + 1, "beans under leaves are still eaten")


func _leaf_layout(seasons: DaiDaiSeasons) -> Array[Vector2]:
	var layout: Array[Vector2] = []
	for leaf in seasons.leaves:
		layout.append(leaf["pos"])
	return layout


func _test_winter_rule(game: DaiDaiGame) -> void:
	var seasons := game.seasons
	game.set_daily_mode(true, _day_with("winter"))
	var worm := game.snake
	_check(seasons.is_icy() and is_equal_approx(worm.max_turn, DaiDaiSeasons.ICE_MAX_TURN), "winter day ices the pond")
	_check(is_equal_approx(game.effects.water_frost, DaiDaiSeasons.RULE_FROST), "the pond freezes over")
	game.set_paused(false)
	_check(worm.direction.is_equal_approx(Vector2.RIGHT), "worm starts heading right")
	game._steer(Vector2.DOWN)
	game._game_update()
	_check(
		worm.direction.is_equal_approx(Vector2.from_angle(DaiDaiSeasons.ICE_MAX_TURN)),
		"ice turns at most 30 degrees per tick: %s" % worm.direction,
	)
	game._game_update()
	game._game_update()
	_check(worm.direction.is_equal_approx(Vector2.DOWN), "a right angle takes three ticks on ice")
	_check(
		is_equal_approx(worm.cells[0].distance_to(worm.cells[1]), 1.0),
		"sliding keeps the usual speed",
	)

	game._steer(Vector2.UP)
	_check(worm.next_direction.is_equal_approx(Vector2.DOWN), "ice keeps the no-reverse protection")

	# A sharp request next to the neck is refused on land but arcs around on ice.
	var sharp := Vector2(-1.0, 0.3).normalized()
	game._steer(Vector2.RIGHT)
	for _i in range(3):
		game._game_update()
	game._steer(sharp)
	_check(worm.next_direction.is_equal_approx(sharp), "ice keeps sharp turns as an arc")
	for _i in range(8):
		game._game_update()
	_check(not game.game_over, "an icy U-turn arc does not bite the neck")
	_check(worm.direction.is_equal_approx(sharp), "the arc ends on the requested heading")

	game.set_daily_mode(false)
	_check(game.snake.max_turn == 0.0 and game.effects.water_frost == 0.0, "leaving the daily thaws the pond")


func _test_winter_is_reproducible(game: DaiDaiGame) -> void:
	var day := _day_with("winter")
	var runs: Array = []
	for _run in range(2):
		game.set_daily_mode(true, day)
		game.set_paused(false)
		var inputs := [Vector2.DOWN, Vector2.LEFT, Vector2(0.3, -1.0), Vector2.RIGHT]
		for tick in range(24):
			if tick % 6 == 0:
				game._steer(inputs[tick / 6])
			game._game_update()
			if game.game_over:
				break
		runs.append([game.snake.cells.duplicate(), game.score, game.game_over])
	_check(runs[0] == runs[1], "the same inputs replay the same icy daily run")
	game.set_daily_mode(false)


func _test_melodic_eating(game: DaiDaiGame) -> void:
	var audio := game.audio as DaiDaiAudio
	game.reset_game(false)
	game.set_paused(false)
	var notes: Array[int] = []
	for _i in range(6):
		game._eat_bean({"x": 1.0, "y": 1.0, "color": 2})
		notes.append(audio.last_note)
	_check(notes == [0, 1, 2, 3, 4, 0], "five same-color beans climb the phrase: %s" % [notes])

	# A lost life resets the same-color counter but keeps the color history,
	# so the phrase must not resolve before the magic really fires.
	game.player_one.combo_color = -1
	game.player_one.combo_count = 0
	game.player_one.color_history.assign([2, 2, 2])
	notes.clear()
	for _i in range(5):
		game._eat_bean({"x": 1.0, "y": 1.0, "color": 2})
		notes.append(audio.last_note)
	_check(notes == [2, 2, 2, 3, 4], "after a hit the top note waits for the magic: %s" % [notes])

	game.reset_game(false)
	game.set_paused(false)
	notes.clear()
	var chords := audio.chord_count
	for color_index in [0, 1, 2, 3, 4]:
		game._eat_bean({"x": 1.0, "y": 1.0, "color": color_index})
		notes.append(audio.last_note)
	_check(notes == [0, 1, 2, 3, 4], "a rainbow chain also climbs the phrase: %s" % [notes])
	_check(audio.chord_count == chords + 1, "a rainbow strums the chord")

	notes.clear()
	for color_index in [0, 0, 1]:
		game._eat_bean({"x": 1.0, "y": 1.0, "color": color_index})
		notes.append(audio.last_note)
	_check(notes == [0, 1, 1], "breaking a chain drops back down the phrase: %s" % [notes])

	game.reset_game(false)
	game.set_paused(false)
	chords = audio.chord_count
	for color_index in [0, 1, 0, 1, 0]:
		game._eat_bean({"x": 1.0, "y": 1.0, "color": color_index})
	_check(audio.last_note == 4 and audio.chord_count == chords, "only the rainbow plays the chord")
	game.reset_game(false)


func _test_mute(game: DaiDaiGame) -> void:
	var audio := game.audio as DaiDaiAudio
	# Let earlier loop fade-outs finish so only melody players change the count.
	await create_timer(0.3).timeout
	var players_before := audio.get_child_count()
	audio.play_note(3)
	audio.play_chord()
	await create_timer(0.3).timeout
	_check(audio.get_child_count() == players_before, "muted melody plays nothing")
	audio.set_muted(false)
	audio.play_note(1)
	_check(audio.get_child_count() == players_before + 1, "unmuted notes play a sample")
	audio.set_muted(true)
	# Let the note finish so its playback is released before the scene is freed.
	await create_timer(DaiDaiMelody.NOTE_SECONDS + 0.3).timeout
