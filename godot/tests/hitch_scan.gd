extends SceneTree

## Run without --headless to scan first-trigger hitches on the real renderer:
##   godot --path godot --script res://tests/hitch_scan.gd
## Each event is triggered twice; a hitch only on the first run means lazy work
## (shader/pipeline compile, glyph rasterisation, resource load, disk I/O).

const SETTLE_FRAMES := 20

var game: DaiDaiGame
var rows: Array[Dictionary] = []


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	OS.set_environment("DAIDAI_TEST", "1")
	game = (load("res://scenes/Main.tscn") as PackedScene).instantiate() as DaiDaiGame
	# Isolated settings before _ready() so a saved Hard/Daidai mode cannot disable mushrooms.
	game.settings_path = "user://hitch_scan_settings.cfg"
	DirAccess.remove_absolute(ProjectSettings.globalize_path(game.settings_path))
	root.add_child(game)
	await process_frame
	if game.mode != DaiDaiGame.MODE_NORMAL:
		game.set_mode(DaiDaiGame.MODE_NORMAL)
	# Real disk writes and real (silent) audio playback, like a player's session.
	game.progress.path = game.settings_path
	AudioServer.set_bus_volume_db(AudioServer.get_bus_index("Master"), -80.0)
	game.audio.set_muted(false)
	game.effects.automatic_quality = false
	game.reset_game(false)
	game.set_paused(false)
	game.god_mode = true
	await _settle(120)
	var baseline := await _frame_budget()

	# Cold first: a real unlock saves progress, plays a sound and shows a new emoji toast.
	var first_unlock := await _measure(func() -> void: game.achievements.record_event("frog_scare"))
	await _settle(SETTLE_FRAMES)
	var second_unlock := await _measure(func() -> void: game.achievements.record_event("dragonfly_snack"))
	rows.append({"event": "achievement unlock (real)", "first": first_unlock, "second": second_unlock})
	await _settle(SETTLE_FRAMES)

	var events := {
		"magic red (boost)": func() -> void: game.trigger_magic(0),
		"magic blue (rain)": func() -> void: game.trigger_magic(1),
		"magic green (shed)": func() -> void: game._try_debug_cheat(KEY_3),
		"magic orange (gold)": func() -> void: game.trigger_magic(3),
		"magic purple (halve)": func() -> void: game.trigger_magic(4),
		"combo rainbow": func() -> void: game._try_debug_cheat(KEY_7),
		"combo duet": func() -> void: game._try_debug_cheat(KEY_8),
		"combo mix": func() -> void: game._try_debug_cheat(KEY_9),
		"bean burst particles": func() -> void:
			game.effects.spawn_particles(Vector3(5, 0, 5), Color.ORANGE, 12),
		"falling bean": func() -> void: game.effects.spawn_falling_bean(Vector2(4, 4), 2),
		"meteor shower": func() -> void: game.spawn_meteor_shower(),
		"effect text": func() -> void: game._show_effect(game._t("fx.lenPlus")),
		"achievement wall": func() -> void: game.meta_ui.open_wall(),
	}
	for name: String in events:
		await _measure_pair(name, events[name])
		if name == "achievement wall":
			game.meta_ui.close_wall()

	# Spawners refuse to stack (one mushroom at a time), so each run starts from a clean
	# field outside the timed region; a false return is reported as NO-OP, not a cheap repeat.
	await _measure_pair("mushroom", game.spawn_mushroom, _clear_mushrooms)
	await _measure_pair("creature fish", game.creatures.spawn_fish, _clear_creatures)
	await _measure_pair("creature dragonfly", game.creatures.spawn_dragonfly, _clear_creatures)
	await _measure_pair("creature frog", game.creatures.spawn_frog, _clear_creatures)
	await _measure_pair("creature turtle", game.creatures.spawn_turtle, _clear_creatures)
	await _measure_pair("catfish king", game.catfish.spawn.bind(Vector2i(-1, -1)), _clear_creatures)
	# Some creature parts first draw well after the spawn; force each transition inside its
	# own timed event so a delayed shader compile is not credited to whatever runs next.
	await _measure_pair(
		"dragonfly halo (perch)",
		func() -> bool: return _force_transition(DaiDaiPondCreatures.Kind.DRAGONFLY),
		func() -> void: await _fresh_creature(game.creatures.spawn_dragonfly),
	)
	await _measure_pair(
		"frog tongue (lick)",
		func() -> bool: return _force_transition(DaiDaiPondCreatures.Kind.FROG),
		func() -> void: await _fresh_creature(game.creatures.spawn_frog),
	)
	await _measure_pair(
		"turtle body (crawl)",
		func() -> bool: return _force_transition(DaiDaiPondCreatures.Kind.TURTLE),
		func() -> void: await _fresh_creature(game.creatures.spawn_turtle),
	)
	await _clear_creatures()
	await _measure_pair(
		"daily ghost",
		func() -> bool:
			game.ghost.enabled = true
			return game.ghost.is_racing(),
		_ghost_at_start_line,
	)
	game.set_daily_mode(false)

	print("\nbaseline frame: %.1f ms" % baseline)
	print("%-28s %10s %10s %10s %10s %8s" % ["event", "call ms", "frame ms", "2nd ms", "pipelines", "verdict"])
	for row in rows:
		var first: Dictionary = row["first"]
		var second: Dictionary = row["second"]
		var cost: float = float(first["call"]) + float(first["frame"])
		var repeat: float = float(second["call"]) + float(second["frame"])
		var verdict := "HITCH" if cost > baseline * 2.0 + 8.0 and cost > repeat * 1.5 else "ok"
		if bool(first["noop"]) or bool(second["noop"]):
			verdict = "NO-OP"
		print(
			"%-28s %10.1f %10.1f %10.1f %10d %8s"
			% [row["event"], first["call"], first["frame"], repeat, first["pipelines"], verdict]
		)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(game.settings_path))
	game.free()
	await process_frame
	quit()


func _pipelines() -> int:
	return int(
		Performance.get_monitor(Performance.PIPELINE_COMPILATIONS_DRAW)
		+ Performance.get_monitor(Performance.PIPELINE_COMPILATIONS_CANVAS)
		+ Performance.get_monitor(Performance.PIPELINE_COMPILATIONS_SURFACE)
	)


func _settle(frames: int) -> void:
	for _i in range(frames):
		await RenderingServer.frame_post_draw


func _frame_budget() -> float:
	var samples: Array[float] = []
	var previous := Time.get_ticks_usec()
	for _i in range(60):
		await RenderingServer.frame_post_draw
		var now := Time.get_ticks_usec()
		samples.append((now - previous) / 1000.0)
		previous = now
	samples.sort()
	return samples[samples.size() / 2]


## Runs setup (untimed) before each of two timed runs of action and records the row.
func _measure_pair(name: String, action: Callable, setup: Callable = Callable()) -> void:
	var results: Array[Dictionary] = []
	for _run_index in range(2):
		if setup.is_valid():
			await setup.call()
		results.append(await _measure(action))
	rows.append({"event": name, "first": results[0], "second": results[1]})
	await _settle(SETTLE_FRAMES)


func _clear_mushrooms() -> void:
	game.mushrooms.clear()
	game._sync_effect_entities()
	await _settle(2)


func _clear_creatures() -> void:
	game.creatures.reset(game.creatures.cols, game.creatures.rows)
	game.catfish.reset(game.catfish.cols, game.catfish.rows)
	await _settle(2)


## Spawns one creature on a clean pond and lets its spawn frames draw before timing starts.
func _fresh_creature(spawn: Callable) -> void:
	await _clear_creatures()
	spawn.call()
	await _settle(4)


## Records a short daily run, then waits at the start line of its rerun with the
## ghost hidden (without saving the toggle) so the timed action first draws it.
func _ghost_at_start_line() -> void:
	game.set_daily_mode(true, 20300301)
	game.reset_game(true)
	for _i in range(5):
		game._game_update()
	game.score = 10
	game._finish_game()
	game.reset_game(false)
	game.ghost.enabled = false
	await _settle(2)


## Jumps the creature of kind to the state that first shows a hidden part:
## dragonfly lands (halo), frog licks (tongue), turtle ends its warning (body).
func _force_transition(kind: int) -> bool:
	var creatures := game.creatures
	var creature := creatures.find_first(kind)
	if creature.is_empty():
		return false
	match kind:
		DaiDaiPondCreatures.Kind.DRAGONFLY:
			if String(creature["state"]) != "arrive":
				return false
			creature["t"] = DaiDaiPondCreatures.DRAGONFLY_ARRIVE_TIME
			creatures.advance(0.0)
			creatures.advance(0.0)
			return _drawn_in_view(creature["halo"] as Node3D)
		DaiDaiPondCreatures.Kind.FROG:
			creature["state"] = "tongue_out"
			creature["t"] = DaiDaiPondCreatures.FROG_TONGUE_OUT_TIME * 0.5
			creatures.advance(0.0)
			return _drawn_in_view(creature["tongue"] as Node3D)
		DaiDaiPondCreatures.Kind.TURTLE:
			if String(creature["state"]) != "warning":
				return false
			creature["t"] = DaiDaiPondCreatures.TURTLE_WARNING_TIME
			creatures.advance(0.0)
			# The crawl starts offscreen, so pose the body mid-field to draw it this frame.
			var half := float(creature["remaining"]) * 0.5
			creature["pos"] = (creature["pos"] as Vector2) + (creature["heading"] as Vector2) * half
			creature["remaining"] = half
			creatures._place_turtle(creature)
			return _drawn_in_view(creature["node"] as Node3D)
	return false


## True when node is shown and its origin projects well inside the camera's visible rect.
func _drawn_in_view(node: Node3D) -> bool:
	if not node.is_visible_in_tree():
		return false
	var camera := root.get_camera_3d()
	var point := node.global_position
	var view := root.get_visible_rect()
	var inset := view.grow(-minf(view.size.x, view.size.y) * 0.05)
	return (
		camera.is_position_in_frustum(point)
		and inset.has_point(camera.unproject_position(point))
	)


func _measure(action: Callable) -> Dictionary:
	await RenderingServer.frame_post_draw
	var pipelines_before := _pipelines()
	var started := Time.get_ticks_usec()
	var result: Variant = action.call()
	var called := Time.get_ticks_usec()
	await RenderingServer.frame_post_draw
	var first_frame := Time.get_ticks_usec()
	await RenderingServer.frame_post_draw
	var second_frame := Time.get_ticks_usec()
	return {
		"call": (called - started) / 1000.0,
		"frame": maxf((first_frame - called), (second_frame - first_frame)) / 1000.0,
		"pipelines": _pipelines() - pipelines_before,
		"noop": result is bool and not result,
	}
