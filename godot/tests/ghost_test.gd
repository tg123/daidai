extends SceneTree


## Counts daily saves and whether each held the score with its own replay.
class SaveSpy extends DaiDaiProgressStore:
	var daily_saves := 0
	var paired := true

	func save_section(section: String) -> void:
		if section != DaiDaiDailyChallenge.SECTION:
			return
		daily_saves += 1
		var ghost: Dictionary = get_value(section, "ghost", {})
		var bests: Dictionary = get_value(section, "bests", {})
		paired = paired and int(ghost.get("score", -1)) == int(bests.get(str(ghost.get("day", 0)), -2))


## Daily-challenge ghost replay: recording format, playback timing, wrapping,
## persistence rules and the in-game hooks (pace, toggle, achievement).

var failures: Array[String] = []


func _initialize() -> void:
	call_deferred("_run")


func _check(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)


func _run() -> void:
	OS.set_environment("DAIDAI_TEST", "1")
	_test_round_trip()
	_test_storage_rules()
	_test_malformed_saves()
	_test_wave_death_mid_glide()
	_test_size_limits()
	_test_wrapped_rendering()
	_test_translations()

	var packed_scene := load("res://scenes/Main.tscn") as PackedScene
	var main := packed_scene.instantiate()
	root.add_child(main)
	await process_frame
	var game := main as DaiDaiGame
	game.set_process(false)
	(game.audio as DaiDaiAudio).set_muted(true)
	_test_playback_matches_iced_worm(game)
	_test_playback_matches_live_worm(game)
	_test_fade_finishes_after_game_over(game)
	_test_pace_on_death_frame(game)
	_test_wave_death_after_speed_change(game)
	_test_shed_upgrades_keep_pace(game)
	_test_crash_pose_and_single_save(game)
	_test_tie_fills_missing_ghost(game)
	_test_race_pace_toggle_and_achievement(game)
	_test_pace_stacks_above_missions(game)
	_test_gamepad_ghost_shortcut(game)
	_test_classic_has_no_ghost(game)

	await create_timer(0.3).timeout
	main.free()
	packed_scene = null
	await process_frame
	if failures.is_empty():
		print("Godot ghost replay test passed")
		quit()
	else:
		for failure in failures:
			push_error(failure)
		quit(1)


func _new_ghost(store: DaiDaiProgressStore = null) -> DaiDaiGhostReplay:
	var ghost := DaiDaiGhostReplay.new()
	root.add_child(ghost)
	ghost.setup(store if store != null else DaiDaiProgressStore.new(""))
	return ghost


func _start_cells(head: Vector2, length: int) -> Array[Vector2]:
	var cells: Array[Vector2] = []
	for i in range(length):
		cells.append(head - Vector2.RIGHT * i)
	return cells


## Moves `cells` one step in `direction`, growing by `grow` (0 or 1) and then
## cutting to `cut` cells when cut > 0, like DaiDaiGame._advance_player.
func _step(
	cells: Array[Vector2], direction: Vector2, cols: int, rows: int, grow: int, cut: int = 0,
) -> Array[Vector2]:
	var next: Array[Vector2] = cells.duplicate()
	next.push_front(DaiDaiRules.wrap_position(cells[0] + direction, cols, rows))
	if grow == 0:
		next.pop_back()
	if cut > 0:
		next.resize(cut)
	return next


func _record(
	ghost: DaiDaiGhostReplay, cells: Array[Vector2], score: int, interval: float,
) -> void:
	ghost.begin_tick(interval)
	ghost.record_tick(cells, score)


func _same_cells(actual: Array[Vector2], expected: Array, cols: int, rows: int) -> bool:
	if actual.size() != expected.size():
		return false
	for i in range(actual.size()):
		if DaiDaiRules.wrapped_delta(actual[i], expected[i], cols, rows).length() > 0.01:
			return false
	return true


func _test_round_trip() -> void:
	var store := DaiDaiProgressStore.new("")
	var ghost := _new_ghost(store)
	var cols := 12
	var rows := 10
	var cells := _start_cells(Vector2(9, 5), 4)
	ghost.begin_run(20300101, cells, cols, rows)
	_check(ghost.recording and not ghost.has_ghost(), "first daily run records without a ghost")
	# [direction, grow, cut to, this tick's interval, score after the tick]:
	# east across the edge, south across the edge, growing, cut, sped up, slowed.
	var plan := [
		[Vector2.RIGHT, 0, 0, 150.0, 0], [Vector2.RIGHT, 1, 0, 150.0, 10],
		[Vector2.RIGHT, 0, 0, 150.0, 10], [Vector2.RIGHT, 1, 0, 150.0, 20],
		[Vector2.DOWN, 0, 0, 100.0, 20], [Vector2.DOWN, 0, 0, 100.0, 20],
		[Vector2.DOWN, 0, 0, 100.0, 20], [Vector2.DOWN, 0, 0, 100.0, 20],
		[Vector2.DOWN, 0, 0, 100.0, 20], [Vector2.DOWN, 0, 0, 100.0, 20],
		[Vector2.LEFT, 0, 3, 145.0, 50], [Vector2.LEFT, 1, 0, 145.0, 60],
		[Vector2.UP, 0, 0, 145.0, 60],
	]
	var history: Array = [cells]
	var scores: Array[int] = [0]
	var due: Array[float] = [0.0]
	for step in plan:
		cells = _step(cells, step[0], cols, rows, step[1], step[2])
		_record(ghost, cells, step[4], step[3])
		history.append(cells)
		scores.append(step[4])
		due.append(float(due.back()) + float(step[3]))
	# The fatal tick never moves the worm.
	ghost.begin_tick(145.0)
	ghost.finish_run(60, true)
	var data: Dictionary = store.get_value("daily", "ghost", {})
	_check(int(data.get("day", 0)) == 20300101, "a new best stores today's ghost")
	_check(
		str(data.get("path", "")) == "RrRrD6LlU",
		"path is run-length encoded: %s" % data.get("path", ""),
	)

	ghost.begin_run(20300101, _start_cells(Vector2(9, 5), 4), cols, rows)
	_check(ghost.has_ghost() and ghost.is_racing(), "the next run of the day races the ghost")
	_check(ghost.path_visible(), "same pond size shows the ghost worm")
	var replayed := true
	for k in range(plan.size()):
		# Like the live worm, the ghost glides into tick k's cells until tick k + 1.
		var at := ghost.cells_at(due[k + 1] - 0.001)
		if not _same_cells(at, history[k], cols, rows):
			replayed = false
			failures.append("ghost cells at tick %d: %s != %s" % [k, at, history[k]])
		var pace := ghost.pace_at(due[k] + 1.0)
		if int(pace["score"]) != scores[k] or int(pace["length"]) != (history[k] as Array).size():
			replayed = false
			failures.append("ghost pace at tick %d: %s" % [k, pace])
	_check(replayed, "decoded ghost replays every recorded tick")
	var end: float = due.back() + 145.0
	_check(is_equal_approx(ghost.end_ms(), end), "ghost ends at its fatal tick: %s" % ghost.end_ms())
	_check(
		_same_cells(ghost.cells_at(end), history.back(), cols, rows),
		"ghost dies where the run died",
	)
	var after := ghost.pace_at(end + 10.0)
	_check(bool(after["ended"]) and int(after["score"]) == 60, "ended ghost paces with its final score")
	_check(ghost.cells_at(end + DaiDaiGhostReplay.FADE_MS).is_empty(), "ghost fades out after its death")
	var half: Vector2 = ghost.cells_at(due[1] + 75.0)[0]
	_check(half.is_equal_approx(Vector2(9.5, 5)), "ghost glides between cells: %s" % half)
	ghost.free()


func _test_storage_rules() -> void:
	var store := DaiDaiProgressStore.new("")
	var ghost := _new_ghost(store)
	var cells := _start_cells(Vector2(5, 5), 4)
	ghost.begin_run(20300102, cells, 12, 10)
	_record(ghost, _step(cells, Vector2.RIGHT, 12, 10, 0), 10, 150.0)
	ghost.finish_run(10, true)
	ghost.begin_run(20300102, cells, 12, 10)
	_record(ghost, _step(cells, Vector2.RIGHT, 12, 10, 0), 0, 150.0)
	ghost.finish_run(0, false)
	_check(
		int((store.get_value("daily", "ghost", {}) as Dictionary).get("score", -1)) == 10,
		"a run that is not today's best keeps the stored ghost",
	)
	ghost.begin_run(20300102, cells, 14, 10)
	_check(
		ghost.has_ghost() and not ghost.path_visible(),
		"a different pond size keeps the pace but hides the ghost path",
	)
	ghost.update_playback(0.0)
	_check(not ghost.visible, "mismatched ponds never draw the ghost")
	ghost.begin_run(20300103, cells, 12, 10)
	_check(not ghost.has_ghost(), "yesterday's ghost is not raced")
	_check(
		(store.get_value("daily", "ghost", {}) as Dictionary).is_empty(),
		"yesterday's ghost is discarded",
	)
	ghost.begin_run(0, cells, 12, 10)
	_check(not ghost.recording and not ghost.has_ghost(), "classic runs neither record nor race")
	store.set_value("daily", "ghost", {"v": 1, "day": 20300104, "cells": [1, 1], "path": "R?"})
	ghost.begin_run(20300104, cells, 12, 10)
	_check(not ghost.has_ghost(), "a corrupt recording is ignored")
	ghost.set_enabled(false)
	_check(
		not bool(store.get_value("daily", "ghost_enabled", true)) and not ghost.is_racing(),
		"turning the ghost off is remembered",
	)
	var next_session := _new_ghost(store)
	_check(not next_session.enabled, "a new session keeps the ghost off")
	next_session.free()
	ghost.free()


## Current-format saves whose event lists would scramble the timeline are
## ignored rather than replayed out of order.
func _test_malformed_saves() -> void:
	var store := DaiDaiProgressStore.new("")
	var ghost := _new_ghost(store)
	var cells := _start_cells(Vector2(5, 5), 4)
	ghost.begin_run(20300107, cells, 12, 10)
	for interval in [150.0, 150.0, 100.0]:
		cells = _step(cells, Vector2.RIGHT, 12, 10, 1)
		_record(ghost, cells, cells.size() * 10, interval)
	ghost.begin_tick(100.0)
	ghost.finish_run(70, true)
	var valid: Dictionary = store.get_value("daily", "ghost", {})
	_check(
		valid["speeds"] == PackedInt32Array([1, 15000, 3, 10000]),
		"speeds are recorded from tick 1: %s" % [valid["speeds"]],
	)
	ghost.begin_run(20300107, _start_cells(Vector2(5, 5), 4), 12, 10)
	_check(ghost.has_ghost(), "the untouched save loads")
	var broken := {
		"speeds starting after tick 1": {"speeds": [2, 15000]},
		"missing speeds": {"speeds": []},
		"a zero interval": {"speeds": [1, 0, 3, 10000]},
		"a negative interval": {"speeds": [1, 15000, 3, -10000]},
		"speeds out of order": {"speeds": [3, 10000, 1, 15000]},
		"speeds past the last tick": {"speeds": [1, 15000, 4, 10000]},
		"an odd speed list": {"speeds": [1, 15000, 3]},
		"scores out of order": {"scores": [30000, 60, 15000, 50]},
		"cuts out of order": {"cuts": [2, 3, 1, 3]},
	}
	for label in broken:
		var data := valid.duplicate()
		data.merge(broken[label], true)
		store.set_value("daily", "ghost", data)
		ghost.begin_run(20300107, _start_cells(Vector2(5, 5), 4), 12, 10)
		_check(not ghost.has_ghost(), "a save with %s is ignored" % label)
	# A zero-tick run is valid, but a malformed path must not pass as one.
	var empty_run := valid.duplicate()
	empty_run.merge(
		{
			"ticks": 0, "path": "", "headings": "", "speeds": [], "scores": [], "cuts": [],
			"jumps": [],
		},
		true,
	)
	store.set_value("daily", "ghost", empty_run)
	ghost.begin_run(20300107, _start_cells(Vector2(5, 5), 4), 12, 10)
	_check(ghost.has_ghost(), "a zero-tick save loads")
	empty_run["path"] = "R?"
	store.set_value("daily", "ghost", empty_run)
	ghost.begin_run(20300107, _start_cells(Vector2(5, 5), 4), 12, 10)
	_check(not ghost.has_ghost(), "a zero-tick save with a malformed path is ignored")
	for path in ["R9223372036854775807", "RR9223372036854775807"]:
		_check(
			DaiDaiGhostReplay.decode_path(path).is_empty(), "a huge run count is rejected: %s" % path,
		)
	for day in [[20300107], {"day": 20300107}, "20300107"]:
		var damaged := valid.duplicate()
		damaged["day"] = day
		store.set_value("daily", "ghost", damaged)
		ghost.begin_run(20300107, _start_cells(Vector2(5, 5), 4), 12, 10)
		_check(
			not ghost.has_ghost() and ghost.recording,
			"a save with a damaged day (%s) is dropped and the new run records" % [day],
		)
	ghost.free()


## A Catfish King wave ends a run between ticks: the ghost stops and starts
## fading at that moment, without speeding up its last glide.
func _test_wave_death_mid_glide() -> void:
	var store := DaiDaiProgressStore.new("")
	var ghost := _new_ghost(store)
	var cells := _start_cells(Vector2(5, 5), 4)
	ghost.begin_run(20300108, cells, 12, 10)
	for _i in range(3):
		cells = _step(cells, Vector2.RIGHT, 12, 10, 0)
		_record(ghost, cells, 0, 100.0)
	ghost.begin_tick(100.0)
	ghost.finish_run(0, true, 330.0)
	ghost.begin_run(20300108, _start_cells(Vector2(5, 5), 4), 12, 10)
	_check(is_equal_approx(ghost.end_ms(), 330.0), "a wave death ends the ghost: %s" % ghost.end_ms())
	var at_death: Vector2 = ghost.cells_at(330.0)[0]
	# The tick-3 glide from x = 7 to x = 8 runs at its normal 100 ms pace.
	_check(at_death.is_equal_approx(Vector2(7.3, 5)), "the last glide keeps its pace: %s" % at_death)
	_check(
		(ghost.cells_at(380.0)[0] as Vector2).is_equal_approx(at_death),
		"the ghost stops where the wave struck",
	)
	_check(bool(ghost.pace_at(330.0)["ended"]), "the pace line shows the ghost ended")
	ghost.free()


func _test_size_limits() -> void:
	var store := DaiDaiProgressStore.new("")
	var ghost := _new_ghost(store)
	var cells := _start_cells(Vector2(5, 5), 4)
	ghost.begin_run(20300105, cells, 16, 86)
	for _i in range(DaiDaiGhostReplay.MAX_TICKS + 20):
		cells = _step(cells, Vector2.RIGHT, 16, 86, 0)
		_record(ghost, cells, 0, 150.0)
	_check(not ghost.recording, "recording stops at MAX_TICKS")
	ghost.finish_run(0, true)
	var data: Dictionary = store.get_value("daily", "ghost", {})
	_check(int(data["ticks"]) == DaiDaiGhostReplay.MAX_TICKS, "a long run keeps its first MAX_TICKS")
	_check(
		str(data["path"]) == "R%d" % DaiDaiGhostReplay.MAX_TICKS,
		"straight runs compress to one token",
	)
	_check(
		is_equal_approx(float(data["end_ms"]), DaiDaiGhostReplay.MAX_TICKS * 150.0),
		"a truncated ghost ends where recording stopped",
	)
	_check(var_to_str(data).length() < 400, "a straight 30-minute ghost stays tiny")
	ghost.begin_run(20300105, _start_cells(Vector2(5, 5), 4), 16, 86)
	var before: Vector2 = ghost.cells_at(ghost.end_ms() - 0.01)[0]
	var at_end: Vector2 = ghost.cells_at(ghost.end_ms())[0]
	_check(
		DaiDaiRules.wrapped_delta(before, at_end, 16, 86).length() < 0.01,
		"a truncated ghost fades without a jump: %s to %s" % [before, at_end],
	)
	ghost.free()


func _test_wrapped_rendering() -> void:
	var offsets := DaiDaiGhostReplay.wrap_offsets(Vector2(-0.4, 3.0), 0.35, 16, 20)
	_check(offsets == [Vector3.ZERO, Vector3(16, 0, 0)], "a sphere past the west edge also draws east")
	offsets = DaiDaiGhostReplay.wrap_offsets(Vector2(15.4, 19.4), 0.35, 16, 20)
	_check(offsets.size() == 4, "a sphere past a corner draws in all four corners")
	_check(
		DaiDaiGhostReplay.wrap_offsets(Vector2(5, 5), 0.35, 16, 20) == [Vector3.ZERO],
		"inner spheres draw once",
	)
	var ghost := _new_ghost()
	var cells := _start_cells(Vector2(15, 5), 3)
	ghost.begin_run(20300106, cells, 16, 20)
	for _i in range(3):
		cells = _step(cells, Vector2.RIGHT, 16, 20, 0)
		_record(ghost, cells, 0, 100.0)
	ghost.begin_tick(100.0)
	ghost.finish_run(0, true)
	ghost.begin_run(20300106, _start_cells(Vector2(15, 5), 3), 16, 20)
	# Halfway through the second tick the head is crossing the east edge.
	ghost.update_playback(150.0)
	var body := ghost.get_node("GhostBody") as MultiMeshInstance3D
	_check(ghost.visible, "the ghost is drawn while racing")
	var shown := body.multimesh.visible_instance_count
	body.multimesh.visible_instance_count = 0
	ghost.update_playback(150.0)
	_check(body.multimesh.visible_instance_count == 0, "a held pose is not uploaded again")
	ghost.update_playback(151.0)
	_check(body.multimesh.visible_instance_count == shown, "a new pose is drawn")
	ghost.visible = false
	body.multimesh.visible_instance_count = 0
	ghost.update_playback(151.0)
	_check(body.multimesh.visible_instance_count == shown, "a hidden ghost is redrawn when shown")
	ghost.update_playback(150.0)
	_check(
		body.multimesh.visible_instance_count == 4,
		"the wrapping head is drawn on both edges: %d" % body.multimesh.visible_instance_count,
	)
	_check(
		body.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF,
		"the ghost casts no shadow",
	)
	ghost.update_playback(ghost.end_ms() + DaiDaiGhostReplay.FADE_MS * 0.5)
	_check(ghost.visible, "a dead ghost lingers while fading")
	ghost.update_playback(ghost.end_ms() + DaiDaiGhostReplay.FADE_MS)
	_check(not ghost.visible, "a dead ghost fades out")
	ghost.free()


func _test_translations() -> void:
	var parsed = JSON.parse_string(FileAccess.get_file_as_string("res://assets/i18n.json"))
	_check(parsed is Dictionary and (parsed as Dictionary).size() == 13, "i18n.json parses")
	for locale in parsed:
		var strings: Dictionary = parsed[locale]
		for key in ["menu.ghostOn", "menu.ghostOff", "ghost.pace", "ghost.ended", "ghost.beaten"]:
			_check(strings.has(key), "%s has %s" % [locale, key])
		for key in ["ghost.pace", "ghost.ended"]:
			for param in ["{score}", "{delta}"]:
				_check(param in str(strings.get(key, "")), "%s %s shows %s" % [locale, key, param])
		_check("{points}" in str(strings.get("ghost.beaten", "")), "%s ghost.beaten shows the margin" % locale)


## The ghost plays back on the game clock where every live segment was drawn,
## including speed changes from a red combo, the tail it grew and free
## (analog / mouse) headings that change every tick.
func _test_playback_matches_live_worm(game: DaiDaiGame) -> void:
	var missions_before := game.missions_enabled
	game.missions_enabled = true
	game.set_daily_mode(true, 20300201)
	game.reset_game(true)
	var samples := _drive_scripted_run(game, Callable())
	_check(game.boost_active, "the live run sped up with a red combo")
	_check(
		game.missions.completed_count() == 2,
		"the scripted run completes its missions: %s" % [game.missions.missions],
	)
	var final_score := game.score
	game._finish_game()
	_check(not game.ghost.has_ghost(), "the first run had no ghost to race")
	game.reset_game(true)
	var ghost := game.ghost
	_check(ghost.has_ghost() and ghost.path_visible(), "the replay run loads the ghost")
	var data: Dictionary = game.progress.get_value("daily", "ghost", {})
	_check("A" in str(data["path"]), "free headings are recorded as angled steps")
	_check(
		(data["jumps"] as PackedInt32Array).size() / 3 < int(data["ticks"]) / 10,
		"heading rounding rarely needs a resync: %d" % (data["jumps"] as PackedInt32Array).size(),
	)
	var worst := 0.0
	var lengths_match := true
	var score_matches := true
	for sample in samples:
		var drawn: Array[Vector2] = sample[1]
		var at := ghost.cells_at(sample[0])
		if at.size() != drawn.size():
			lengths_match = false
			continue
		for i in range(at.size()):
			worst = maxf(
				worst, DaiDaiRules.wrapped_delta(drawn[i], at[i], game.cols, game.rows).length(),
			)
		if int(ghost.pace_at(sample[0])["score"]) != int(sample[2]):
			score_matches = false
	_check(lengths_match, "ghost length follows the live worm")
	_check(
		worst <= DaiDaiGhostReplay.SYNC_TOLERANCE + 0.0001,
		"every ghost segment follows the live worm's drawn path (off by %s)" % worst,
	)
	_check(score_matches, "ghost score follows the live score")
	_check(int(ghost.pace_at(1.0e9)["score"]) == final_score, "ghost keeps the run's final score")
	# Replaying the same run exactly: the pace line must never show a lead,
	# including on the frames where both worms score.
	var leads: Array[int] = []
	_drive_scripted_run(
		game,
		func() -> void:
			if game.meta_ui._ghost_lead != 0 or not game.meta_ui.ghost_pace.visible:
				leads.append(game.meta_ui._ghost_lead)
	)
	_check(game.score == final_score, "the scripted run replays identically")
	_check(leads.is_empty(), "an identical replay never shows a false lead: %s" % [leads])
	game.god_mode = false
	game.set_paused(true)
	game.missions_enabled = missions_before
	game.reset_game(false)


## Ice slows the worm and runs out between ticks; the replay stays in step.
func _test_playback_matches_iced_worm(game: DaiDaiGame) -> void:
	game.set_daily_mode(true, 20300202)
	game.reset_game(true)
	game.god_mode = true
	while not game.bean_spawner.beans.is_empty():
		game.bean_spawner.remove_at(0)
	game.hazards.spawn(
		DaiDaiHazards.Kind.ICE,
		DaiDaiRules.wrap_position(game.snake.cells[0] + Vector2.RIGHT * 2, game.cols, game.rows),
	)
	var samples: Array = []
	var was_slowed := false
	for _frame in range(420):
		game._process(0.0173)
		was_slowed = was_slowed or game.speed_ms > game.base_speed_ms
		samples.append([game.game_clock_ms, _drawn_worm(game.snake)])
	_check(was_slowed and game.speed_ms == game.base_speed_ms, "the live run hit ice and thawed")
	game._finish_game()
	game.reset_game(true)
	var worst := 0.0
	for sample in samples:
		var drawn: Array[Vector2] = sample[1]
		var at := game.ghost.cells_at(sample[0])
		_check(at.size() == drawn.size(), "the iced ghost keeps the live worm's length")
		for i in range(mini(at.size(), drawn.size())):
			worst = maxf(
				worst, DaiDaiRules.wrapped_delta(drawn[i], at[i], game.cols, game.rows).length(),
			)
	_check(
		worst <= DaiDaiGhostReplay.SYNC_TOLERANCE + 0.0001,
		"the ghost follows a worm that was iced and thawed (off by %s)" % worst,
	)
	game.god_mode = false
	game.set_paused(true)
	game.reset_game(false)


## Plays a fixed god-mode run: five red beans ahead (a speed-up and growth),
## a turn, then mouse-style steering with a new free heading every frame.
## A score mission pays its reward during a tick, and a frog mission (then the
## sweep bonus) pays between ticks.
func _drive_scripted_run(game: DaiDaiGame, after_frame: Callable) -> Array:
	game.god_mode = true
	var missions: Array[Dictionary] = [
		{"id": "score", "icon": "⭐", "category": "basic", "goals": [20, 20, 20], "reward": 50},
		{"id": "frog", "icon": "🐸", "category": "creature", "goals": [1, 1, 1], "reward": 80},
	]
	game.missions.set_missions(missions)
	for i in range(DaiDaiRules.COMBO_THRESHOLD):
		var cell := DaiDaiRules.wrap_position(
			game.snake.cells[0] + Vector2.RIGHT * (i + 2), game.cols, game.rows,
		)
		game.bean_spawner.add_bean(cell, 0, false)
	var samples: Array = []
	for frame in range(600):
		if frame == 150:
			game.snake.next_direction = Vector2.DOWN
		elif frame >= 240:
			game.snake.next_direction = Vector2.from_angle(0.3 + frame * 0.013)
		if frame == 302:
			# As if scared during this frame's creatures.advance(), which runs
			# before the game clock moves on to the frame's end.
			game.frame_end_clock_ms = game.game_clock_ms + 17.3
			game.creatures.frog_scared.emit(Vector2.ZERO)
		# An odd frame length so no frame lands exactly on a tick.
		game._process(0.0173)
		samples.append([game.game_clock_ms, _drawn_worm(game.snake), game.score])
		if after_frame.is_valid():
			after_frame.call()
	return samples


## Largest distance between matching segments, or INF for different lengths.
func _worst_gap(game: DaiDaiGame, drawn: Array[Vector2], ghost_cells: Array[Vector2]) -> float:
	if drawn.size() != ghost_cells.size():
		return INF
	var worst := 0.0
	for i in range(drawn.size()):
		worst = maxf(
			worst, DaiDaiRules.wrapped_delta(drawn[i], ghost_cells[i], game.cols, game.rows).length(),
		)
	return worst


func _drawn_worm(worm: DaiDaiSnake) -> Array[Vector2]:
	var drawn: Array[Vector2] = [Vector2(worm.head_node.position.x, worm.head_node.position.z)]
	for segment in worm.body_node.get_children():
		var at := (segment as Node3D).position
		drawn.append(Vector2(at.x, at.z))
	return drawn


## A ghost already fading when the run ends keeps fading on real time, while
## one still racing stays frozen where the game clock stopped.
func _test_fade_finishes_after_game_over(game: DaiDaiGame) -> void:
	game.set_daily_mode(true, 20300203)
	game.reset_game(true)
	for _i in range(5):
		game._game_update()
	game.score = 10
	game._finish_game()
	for still_racing in [false, true]:
		game.reset_game(true)
		var ghost := game.ghost
		game.game_clock_ms = ghost.end_ms() * 0.5 if still_racing else (
			ghost.end_ms() + DaiDaiGhostReplay.FADE_MS * 0.5
		)
		game._finish_game()
		game._process(0.0)
		_check(ghost.visible, "the ghost shows at game over (racing %s)" % still_racing)
		var pace_score := int(ghost.pace_at(game.game_clock_ms)["score"])
		for _i in range(10):
			game._process(0.1)
		_check(
			ghost.visible == still_racing,
			"after game over a racing ghost stays and a fading one fades out (racing %s)"
			% still_racing,
		)
		_check(
			int(ghost.pace_at(game.game_clock_ms)["score"]) == pace_score,
			"the replay itself stays frozen at game over",
		)
	# The frame that ends the run is on the game clock already, so the fade must
	# not count it twice.
	game.reset_game(true)
	game.game_clock_ms = game.ghost.end_ms() + 100.0
	var ahead := DaiDaiRules.wrap_position(
		game.snake.cells[0] + game.snake.next_direction, game.cols, game.rows,
	)
	game.shed_skin.append({"x": ahead.x, "y": ahead.y, "life": DaiDaiGame.SHED_VISUAL_LIFE})
	game._process(0.2)
	_check(
		game.game_over and game.ghost_fade_ms == 0.0,
		"the crash frame is not added to the fade again: %s" % game.ghost_fade_ms,
	)
	game._process(0.1)
	_check(is_equal_approx(game.ghost_fade_ms, 100.0), "later frames advance the fade")
	game.reset_game(true)
	_check(game.ghost_fade_ms == 0.0, "a restart resets the game-over fade")
	game.set_paused(true)


## On the frame a wave or crash ends the run, the pace line still compares
## against the ghost at the clock the frame ended on.
func _test_pace_on_death_frame(game: DaiDaiGame) -> void:
	game.set_daily_mode(true, 20300204)
	game.reset_game(true)
	for _i in range(40):
		game._process(0.0173)
	game._on_catfish_wave_crashed(game.snake.cells[0], 2.0)
	_check(game.game_over, "a wave kills a one-life daily worm")
	var wave_end := game.game_clock_ms
	game.reset_game(true)
	_check(
		wave_end - 0.011 < game.ghost.end_ms() and game.ghost.end_ms() <= wave_end,
		"a wave death is recorded when it struck: %s vs %s" % [game.ghost.end_ms(), wave_end],
	)
	for _i in range(39):
		game._process(0.0173)
	var ahead := DaiDaiRules.wrap_position(
		game.snake.cells[0] + game.snake.next_direction, game.cols, game.rows,
	)
	game.shed_skin.append({"x": ahead.x, "y": ahead.y, "life": DaiDaiGame.SHED_VISUAL_LIFE})
	game._process(maxf(wave_end - game.game_clock_ms, game.speed_ms) / 1000.0 + 0.001)
	_check(game.game_over and game.game_clock_ms >= wave_end, "the crash frame passes the ghost's end")
	var shown := game.meta_ui.ghost_pace.text
	game._update_ghost_pace()
	_check(
		shown == game.meta_ui.ghost_pace.text and bool(game.ghost.pace_at(game.game_clock_ms)["ended"]),
		"the game-over pace follows the crash frame's clock: %s" % shown,
	)
	game.reset_game(false)


## A Catfish King wave right after a speed change, at a fractional clock: the
## ghost freezes where the live worm was drawn, and an identical replay sees
## the ghost end (and fade) on the same frame.
func _test_wave_death_after_speed_change(game: DaiDaiGame) -> void:
	game.set_daily_mode(true, 20300206)
	var drawn := Vector2.ZERO
	var end_clock := 0.0
	for replay in [false, true]:
		game.reset_game(true)
		game._process(0.16)
		game.trigger_magic(0)
		game._process(0.0407)
		# The next frame, up to where _process lets the catfish strike: ticks have
		# run, but the worm still shows the previous frame.
		game.player_one.accumulator_ms += 30.0
		game.frame_end_clock_ms = game.game_clock_ms + 30.0
		game._on_catfish_wave_crashed(game.snake.cells[0], 2.0)
		game.game_clock_ms = game.frame_end_clock_ms
		drawn = Vector2(game.snake.head_node.position.x, game.snake.head_node.position.z)
		end_clock = game.game_clock_ms
		_check(game.game_over, "the wave ends the run (replay %s)" % replay)
		if replay:
			_check(
				bool(game.ghost.pace_at(game.game_clock_ms)["ended"]),
				"an identical replay sees the ghost end: %s vs %s" % [game.ghost.end_ms(), end_clock],
			)
			for _i in range(25):
				game._process(0.1)
			_check(not game.ghost.visible, "the identical replay's ghost fades out after game over")
	var at: Vector2 = game.ghost.cells_at(end_clock)[0]
	_check(
		DaiDaiRules.wrapped_delta(drawn, at, game.cols, game.rows).length() < 0.001,
		"the ghost stops where the sped-up worm was drawn: %s vs %s" % [at, drawn],
	)
	game.reset_game(false)


## Shed upgrades stop a run mid-frame for each pick. The ghost must stay in step
## with an identical run through several sheds, not fall behind on each one.
func _test_shed_upgrades_keep_pace(game: DaiDaiGame) -> void:
	var upgrades_before := game.upgrades_enabled
	game.upgrades_enabled = true
	game.set_daily_mode(true, 20300207)
	var final_scores: Array[int] = []
	var leads: Array[int] = []
	var clock_moves := 0
	var worst := 0.0
	for replay in [false, true]:
		game.reset_game(true)
		game.god_mode = true
		game.shed_length = 9
		var picks := 0
		for _frame in range(900):
			if game.upgrades.is_choosing():
				picks += 1
				game.choose_upgrade(0)
			if game.bean_spawner.beans.size() < 60:
				var cell := DaiDaiRules.wrap_position(
					game.snake.cells[0] + Vector2.RIGHT * 2.0, game.cols, game.rows,
				)
				if not game.bean_spawner.has_cell(cell):
					game.bean_spawner.add_bean(cell, game.beans_eaten % 4, false)
			var clock := game.game_clock_ms
			game._process(0.0173)
			if game.upgrades.is_choosing() and game.game_clock_ms != clock:
				clock_moves += 1
			if not replay:
				continue
			if game.meta_ui._ghost_lead != 0:
				leads.append(game.meta_ui._ghost_lead)
			# Frames held by an open pick count too: both worms freeze in one pose.
			worst = maxf(
				worst, _worst_gap(game, _drawn_worm(game.snake), game.ghost.cells_at(game._ghost_clock_ms())),
			)
		_check(picks >= 3, "the run sheds and picks several upgrades: %d" % picks)
		final_scores.append(game.score)
		game._finish_game()
	_check(final_scores[0] == final_scores[1], "the shedding run replays identically: %s" % [final_scores])
	_check(clock_moves == 0, "opening a pick leaves the gameplay clock alone: %d times" % clock_moves)
	_check(game.ghost_clock_lead_ms > 0.0, "the ghost clock makes up the shedding ticks instead")
	_check(leads.is_empty(), "upgrade picks never cause a false lead: %d frames" % leads.size())
	_check(worst <= DaiDaiGhostReplay.SYNC_TOLERANCE + 0.0001, "the ghost keeps up after picks (off by %s)" % worst)
	game.god_mode = false
	game.upgrades_enabled = upgrades_before
	game.reset_game(false)


## A crash several ticks into one slow frame: the worm is left where its ghost
## will die, and the score and replay reach the disk in a single save.
func _test_crash_pose_and_single_save(game: DaiDaiGame) -> void:
	game.set_daily_mode(true, 20300208)
	var progress_before := game.progress
	var spy := SaveSpy.new("")
	game.progress = spy
	game.ghost.store = spy
	game.reset_game(true)
	game._process(0.05)
	var wall := DaiDaiRules.wrap_position(
		game.snake.cells[0] + game.snake.next_direction * 4.0, game.cols, game.rows,
	)
	game.shed_skin.append({"x": wall.x, "y": wall.y, "life": DaiDaiGame.SHED_VISUAL_LIFE})
	game.score = 40
	game._process(0.9)
	_check(game.game_over, "the worm crashes inside the slow frame")
	_check(
		spy.daily_saves == 1 and spy.paired,
		"the score and its replay are saved together: %d saves" % spy.daily_saves,
	)
	var drawn := _drawn_worm(game.snake)
	game.reset_game(true)
	var gap := _worst_gap(game, drawn, game.ghost.cells_at(game.ghost.end_ms()))
	_check(gap < 0.001, "the crashed worm lies where its ghost dies (off by %s)" % gap)
	game.progress = progress_before
	game.ghost.store = progress_before
	game.reset_game(false)


## A run that ties today's best fills in a missing ghost but never replaces one.
func _test_tie_fills_missing_ghost(game: DaiDaiGame) -> void:
	game.set_daily_mode(true, 20300205)
	for run in [[5, true], [3, false], [7, true]]:
		game.reset_game(true)
		if not run[1]:
			# Today's best predates its ghost (e.g. set before an upgrade).
			game.progress.set_value("daily", "ghost", {})
			game.reset_game(true)
		for _i in range(run[0]):
			game._game_update()
		game.score = 30
		game._finish_game()
	var stored: Dictionary = game.progress.get_value("daily", "ghost", {})
	_check(
		int(stored.get("ticks", -1)) == 3,
		"the tie fills the missing ghost and a later tie keeps it: %s" % stored.get("ticks", -1),
	)
	game.reset_game(false)


func _test_race_pace_toggle_and_achievement(game: DaiDaiGame) -> void:
	var meta := game.meta_ui
	game.set_daily_mode(true, 20300202)
	game.reset_game(true)
	for _i in range(5):
		game._game_update()
	game.score = 40
	game._finish_game()
	_check(not game.achievements.is_unlocked("ghost_beaten"), "no ghost, no ghostbuster")
	game.reset_game(false)
	_check(meta.ghost_button.visible, "daily menus offer the ghost toggle")
	_check(not meta.ghost_pace.visible, "no pace before the run starts")
	game.ghost.update_playback(0.0)
	_check(game.ghost.visible, "the ghost waits at the start line")
	game.set_paused(false)
	game._game_update()
	_check(
		meta.ghost_pace.visible and "👻" in meta.ghost_pace.text,
		"the pace line shows while racing: %s" % meta.ghost_pace.text,
	)
	game.game_clock_ms = 1.0e7
	game.score = 0
	game._refresh_ui()
	_check(
		"40" in meta.ghost_pace.text and "-40" in meta.ghost_pace.text,
		"after the ghost ends, the pace compares against its final score: %s" % meta.ghost_pace.text,
	)
	game.game_clock_ms = 0.0
	game.set_paused(true)
	var on_text := meta.ghost_button.text
	game.toggle_ghost()
	_check(not game.ghost.enabled and not game.ghost.visible, "the ghost can be turned off")
	_check(not meta.ghost_pace.visible, "turning the ghost off hides the pace")
	_check(meta.ghost_button.text != on_text, "the toggle shows its state: %s" % meta.ghost_button.text)
	game.toggle_ghost()
	_check(game.ghost.enabled and meta.ghost_button.text == on_text, "and turns back on")
	game.set_paused(false)
	game.score = 55
	game._finish_game()
	_check(game.achievements.is_unlocked("ghost_beaten"), "beating the ghost unlocks ghostbuster")
	_check(
		game.hud.message_label.text.ends_with(game._t("ghost.beaten", {"points": 15})),
		"game over says by how much: %s" % game.hud.message_label.text,
	)
	_check(game.ghost.final_score() == 40, "the beaten ghost keeps fading out until restart")
	game.reset_game(false)
	_check(game.ghost.final_score() == 55, "the new best becomes the next ghost")


func _test_pace_stacks_above_missions(game: DaiDaiGame) -> void:
	var meta := game.meta_ui
	var panel := game.mission_panel
	var missions_before := game.missions_enabled
	game.missions_enabled = true
	game.hud.ui_root.size = Vector2(1280.0, 720.0)
	meta.size = Vector2(1280.0, 720.0)
	game.hud._apply_responsive_layout()
	game.set_daily_mode(true, 20300202)
	game.reset_game(false)
	_check(
		game.ghost.has_ghost() and game.missions.active and panel.visible,
		"a daily rerun races a ghost with missions shown",
	)
	var default_y := DaiDaiMissionPanel.TOP_BAR_HEIGHT + DaiDaiMissionPanel.MARGIN
	_check(
		not meta.ghost_pace.visible and is_equal_approx(panel.position.y, default_y),
		"without a pace line the mission panel keeps its place: %s" % panel.position,
	)
	game.set_paused(false)
	game._game_update()
	for paused in [false, true]:
		game.set_paused(paused)
		game._refresh_ui()
		var pace_rect := Rect2(meta.ghost_pace.position, meta.ghost_pace.get_combined_minimum_size())
		_check(
			meta.ghost_pace.visible and panel.visible and not pace_rect.intersects(panel.get_rect()),
			"the pace line (%s) and missions (%s) do not overlap (paused %s)"
			% [pace_rect, panel.get_rect(), paused],
		)
	var stacked_y := panel.position.y
	for popup in [game.hud.recipe_book, game.hud.language_menu]:
		(popup as Control).visible = true
		_check(not meta.ghost_pace.visible, "%s hides the pace line" % popup.name)
		game._refresh_ui()
		_check(not meta.ghost_pace.visible, "a refresh keeps it hidden under %s" % popup.name)
		(popup as Control).visible = false
		panel._process(0.0)
		_check(
			meta.ghost_pace.visible and panel.visible and is_equal_approx(panel.position.y, stacked_y),
			"closing %s brings the pace line back above the missions" % popup.name,
		)
	game.toggle_ghost()
	_check(
		not meta.ghost_pace.visible and is_equal_approx(panel.position.y, default_y),
		"hiding the pace line moves the missions back up: %s" % panel.position,
	)
	game.toggle_ghost()
	game.missions_enabled = missions_before
	game.reset_game(false)


func _test_gamepad_ghost_shortcut(game: DaiDaiGame) -> void:
	var meta := game.meta_ui
	game.set_daily_mode(true, 20300202)
	game.reset_game(false)
	meta._gamepad = true
	meta._refresh_text()
	_check(meta.ghost_button.text.begins_with("LB"), "the ghost toggle shows LB: %s" % meta.ghost_button.text)
	var mode_before := game.mode
	var lb := InputEventJoypadButton.new()
	lb.button_index = JOY_BUTTON_LEFT_SHOULDER
	lb.pressed = true
	game._unhandled_input(lb)
	meta._unhandled_input(lb)
	_check(
		not game.ghost.enabled and game.mode == mode_before,
		"LB toggles the ghost from the daily menu without changing the difficulty",
	)
	var lt := InputEventJoypadMotion.new()
	lt.axis = JOY_AXIS_TRIGGER_LEFT
	lt.axis_value = 1.0
	meta._unhandled_input(lt)
	lt.axis_value = 0.0
	meta._unhandled_input(lt)
	_check(not game.ghost.enabled, "LT never toggles the ghost")
	# Without a leaderboard LT picks Time Attack; come back to the daily menu.
	game.set_daily_mode(true, 20300202)
	_check(game.daily != null and not game.is_timed(), "back on the daily menu")
	meta._unhandled_input(lb)
	_check(game.ghost.enabled, "LB turns the ghost back on")
	game.set_paused(false)
	meta._unhandled_input(lb)
	_check(game.ghost.enabled, "LB does not toggle the ghost during play")
	meta._gamepad = false
	meta._refresh_text()
	game.reset_game(false)


func _test_classic_has_no_ghost(game: DaiDaiGame) -> void:
	game.set_daily_mode(false)
	_check(not game.meta_ui.ghost_button.visible, "classic menus hide the ghost toggle")
	_check(
		not game.ghost.recording and not game.ghost.has_ghost(),
		"classic runs neither record nor race a ghost",
	)
	game.set_paused(false)
	game._game_update()
	game.ghost.update_playback(game.game_clock_ms)
	_check(
		not game.ghost.visible and not game.meta_ui.ghost_pace.visible,
		"classic runs show no ghost",
	)
	game.reset_game(false)
