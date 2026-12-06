extends SceneTree

const WARMUP_FRAMES := 120
const SAMPLE_FRAMES := 600

var failures: Array[String] = []


func _check(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	OS.set_environment("DAIDAI_TEST", "1")
	var packed_scene := load("res://scenes/Main.tscn") as PackedScene
	var main := packed_scene.instantiate()
	root.add_child(main)
	await process_frame
	var game := main as DaiDaiGame
	game.audio.set_muted(true)
	_test_effect_regressions(game)
	if failures.is_empty():
		await _test_render_effects(game)
	if not failures.is_empty():
		for failure in failures:
			push_error(failure)
		main.free()
		packed_scene = null
		await process_frame
		quit(1)
		return
	if OS.get_environment("DAIDAI_KEEP_PAUSED") == "1":
		game.set_process(false)
		game.set_process_input(false)
		game.set_process_unhandled_input(false)
	else:
		game.set_paused(false)
	if OS.get_environment("DAIDAI_HIDE_GRASS") == "1":
		game.effects.grass_node.visible = false
	if OS.get_environment("DAIDAI_HIDE_WATER") == "1":
		game.effects.water_mesh.visible = false
	if OS.get_environment("DAIDAI_HIDE_FLOOR") == "1":
		game.effects.floor_mesh.visible = false
	if OS.get_environment("DAIDAI_HOVER_PAUSE") == "1":
		await process_frame
		Input.warp_mouse(
			game.hud.pause_button.global_position + game.hud.pause_button.size / 2.0,
		)

	for _i in range(WARMUP_FRAMES):
		await process_frame
	var started_at := Time.get_ticks_usec()
	for _i in range(SAMPLE_FRAMES):
		await process_frame
	var elapsed_seconds := (Time.get_ticks_usec() - started_at) / 1000000.0
	var result := {
		"frames": SAMPLE_FRAMES,
		"seconds": elapsed_seconds,
		"fps": SAMPLE_FRAMES / elapsed_seconds,
		"objects": Performance.get_monitor(Performance.OBJECT_NODE_COUNT),
		"draw_calls": Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
		"primitives": Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME),
		"viewport_size": [
			root.get_visible_rect().size.x,
			root.get_visible_rect().size.y,
		],
		"window_size": [
			DisplayServer.window_get_size().x,
			DisplayServer.window_get_size().y,
		],
		"grid": [game.cols, game.rows],
		"camera_size": (game.get_node("Camera3D") as Camera3D).size,
		"paused": game.paused,
		"keep_paused_env": OS.get_environment("DAIDAI_KEEP_PAUSED"),
		"paused_hint": {
			"visible": game.hud.instructions.visible,
			"text": game.hud.instructions.text,
			"position": [
				game.hud.instructions.position.x,
				game.hud.instructions.position.y,
			],
			"global_position": [
				game.hud.instructions.global_position.x,
				game.hud.instructions.global_position.y,
			],
			"size": [
				game.hud.instructions.size.x,
				game.hud.instructions.size.y,
			],
			"visible_in_tree": game.hud.instructions.is_visible_in_tree(),
			"modulate": [
				game.hud.instructions.modulate.r,
				game.hud.instructions.modulate.g,
				game.hud.instructions.modulate.b,
				game.hud.instructions.modulate.a,
			],
		},
	}
	var output_path := OS.get_environment("DAIDAI_BENCHMARK_OUT")
	if not output_path.is_empty():
		var output := FileAccess.open(output_path, FileAccess.WRITE)
		if output == null:
			push_error(
				"Cannot open benchmark output '%s' (error %d)."
				% [output_path, FileAccess.get_open_error()],
			)
			main.free()
			packed_scene = null
			await process_frame
			quit(1)
			return
		output.store_string(JSON.stringify(result, "  "))
		output.close()
	var screenshot_path := OS.get_environment("DAIDAI_SCREENSHOT_OUT")
	if not screenshot_path.is_empty():
		root.get_texture().get_image().save_png(screenshot_path)
	print("Godot render benchmark: %s" % JSON.stringify(result))

	main.free()
	packed_scene = null
	await process_frame
	print("Godot performance regression test passed")
	quit()


func _test_effect_regressions(game: DaiDaiGame) -> void:
	var effects := game.effects
	effects.set_process(false)
	effects.reset(game.cols, game.rows)
	var original_quality := effects.reduced_web_quality
	var original_automatic := effects.automatic_quality
	effects.reduced_web_quality = false
	effects.automatic_quality = false
	effects._apply_quality()
	var nodes_before := get_node_count()
	var resources_before := Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT)
	var rain_renderer := effects.rain_node
	var burst_renderer := effects.particle_node
	var burst_mesh := burst_renderer.multimesh.mesh
	var burst_material := burst_renderer.material_override
	var timings: Array[int] = []
	for _cycle in range(60):
		effects.reset(game.cols, game.rows)
		var started := Time.get_ticks_usec()
		for i in range(40):
			effects.spawn_particles(Vector3(i % game.cols, 0.0, i % game.rows), Color.CYAN, 16)
			effects.spawn_ripple(Vector3(i % game.cols, 0.0, i % game.rows))
			effects.start_heavy_rain()
		effects._update_particles(1.0 / 60.0)
		effects._update_ripples(1.0 / 60.0)
		timings.append(Time.get_ticks_usec() - started)
	_check(effects.particles.size() == 256, "burst storms stay bounded at 256 particles")
	_check(get_node_count() == nodes_before, "repeated bursts and rain allocate no scene nodes or timers")
	_check(
		Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT) == resources_before,
		"repeated bursts and rain allocate no meshes, materials, or shaders",
	)
	timings.sort()
	var p95_usec := timings[ceili(timings.size() * 0.95) - 1]
	_check(p95_usec < 16000, "40 simultaneous bursts/rain plus update fit a 16 ms CPU budget (p95 %d us)" % p95_usec)
	print("Godot effect CPU benchmark: p95=%d us; nodes_delta=%d" % [p95_usec, get_node_count() - nodes_before])
	for _i in range(200):
		effects.spawn_ripple(Vector3.ZERO)
	_check(effects.ripples.size() == 96, "ripple storms stay bounded at 96 instances")
	effects._update_particles(2.0)
	effects._update_ripples(2.0)
	_check(effects.particles.is_empty() and effects.ripples.is_empty(), "expired effects release their slots")
	effects.spawn_particles(Vector3.ZERO, Color.RED, 16)
	effects._update_particles(0.25)
	_check(
		effects.particles.size() == 16 and effects.particles[0]["life"] == 0.75,
		"expired burst slots can be reused by a new fading burst",
	)
	effects._process(5.0)
	_check(effects.rain_time < 0.0, "rain stops after its final wave")
	effects.start_heavy_rain()
	effects.reset(game.cols, game.rows)
	_check(
		effects.rain_time < 0.0 and effects.rain_node.multimesh.visible_instance_count == 1
		and effects.particles.is_empty() and effects.ripples.is_empty(),
		"restart cancels rain and clears bursts without pending waves",
	)
	_check(
		effects.rain_node == rain_renderer and effects.particle_node == burst_renderer
		and burst_renderer.multimesh.mesh == burst_mesh
		and burst_renderer.material_override == burst_material,
		"restart reuses the prebuilt render resources",
	)
	# The headless dummy renderer does not retain MultiMesh colors/custom data.
	if DisplayServer.get_name() != "headless":
		_check(
			burst_renderer.multimesh.get_instance_color(0).a == 0.0
			and effects.ripple_node.multimesh.get_instance_custom_data(0).g == 0.0,
			"idle warmup instances remain invisible",
		)

	effects.automatic_quality = true
	effects.quality_warmup = 3.0
	effects._update_quality(0.1)
	_check(not effects.reduced_web_quality, "startup frames do not downgrade quality")
	effects.quality_warmup = 0.0
	effects._update_quality(1.0)
	_check(effects.slow_frame_time == 0.0, "window suspension is not counted as slow rendering")
	effects._update_quality(0.1)
	for _i in range(10):
		effects._update_quality(1.0 / 60.0)
	_check(not effects.reduced_web_quality, "an isolated slow frame does not downgrade quality")
	for _i in range(100):
		effects._update_quality(1.0 / 30.0)
	_check(effects.reduced_web_quality, "sustained 30 FPS activates the low-cost effect profile")
	_check(
		not bool((effects.floor_mesh.material_override as ShaderMaterial).get_shader_parameter("high_quality"))
		and not bool((effects.water_mesh.material_override as ShaderMaterial).get_shader_parameter("high_quality"))
		and not (game.get_node("MainLight") as DirectionalLight3D).shadow_enabled,
		"low quality simplifies the expensive pond shaders and disables shadows",
	)
	for i in range(100):
		effects.spawn_particles(Vector3.ZERO, Color.GREEN, 16)
		effects.spawn_ripple(Vector3.ZERO)
	_check(
		effects.particles.size() == 64 and effects.ripples.size() == 48,
		"low-quality bursts and ripples use smaller bounded budgets",
	)
	effects.start_heavy_rain()
	_check(effects.rain_node.multimesh.visible_instance_count == 120, "low-quality rain draws only 120 drops")
	var landed: Array[Vector2] = []
	var on_landed := func(cell: Vector2, _color: int) -> void: landed.append(cell)
	effects.falling_bean_landed.connect(on_landed)
	var seeded := RandomNumberGenerator.new()
	seeded.seed = 123
	for i in range(20):
		effects.spawn_falling_bean(Vector2(i % game.cols, i % game.rows), i % 5, seeded)
	_check(effects.falling_beans.size() == 20, "visual budgets never drop playable falling beans")
	effects.advance_falling_beans(2.0)
	_check(landed.size() == 20, "all falling beans land even when the visual particle budget is full")
	effects.falling_bean_landed.disconnect(on_landed)
	effects.reset(game.cols, game.rows)
	effects.reduced_web_quality = false
	effects.automatic_quality = false
	for _i in range(100):
		effects._update_quality(1.0 / 30.0)
	_check(not effects.reduced_web_quality, "forced high quality disables automatic downgrades")
	effects.reduced_web_quality = original_quality
	effects.automatic_quality = original_automatic
	effects.quality_warmup = 3.0
	effects.slow_frame_time = 0.0
	effects._apply_quality()
	game.reset_game(false)
	effects.set_process(true)


func _test_render_effects(game: DaiDaiGame) -> void:
	if DisplayServer.get_name() == "headless":
		print("Godot effect GPU regression skipped: headless dummy renderer")
		return
	game.set_process(false)
	game.set_paused(true)
	var automatic := game.effects.automatic_quality
	game.effects.automatic_quality = false
	for _i in range(WARMUP_FRAMES):
		await process_frame
	var compilations_before := Performance.get_monitor(Performance.PIPELINE_COMPILATIONS_DRAW)
	var resources_before := Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT)
	var nodes_before := get_node_count()
	var intervals: Array[int] = []
	var previous := Time.get_ticks_usec()
	for i in range(120):
		if i % 30 == 0:
			game.effects.start_heavy_rain()
			for color in DaiDaiRules.COLORS:
				game.effects.spawn_particles(Vector3(game.cols / 2.0, 0.0, game.rows / 2.0), color, 16)
				game.effects.spawn_ripple(Vector3(game.cols / 2.0, 0.0, game.rows / 2.0))
		await RenderingServer.frame_post_draw
		var now := Time.get_ticks_usec()
		intervals.append(now - previous)
		previous = now
	var compilations_after := Performance.get_monitor(Performance.PIPELINE_COMPILATIONS_DRAW)
	_check(
		compilations_after == compilations_before,
		"first and repeated rendered bursts/rain/ripples trigger no draw-time pipeline compilations",
	)
	_check(get_node_count() == nodes_before, "rendered effects keep scene node count stable")
	_check(
		Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT) == resources_before,
		"rendered effects keep resource count stable",
	)
	var first_frame_usec := intervals[0]
	intervals.sort()
	print(
		"Godot effect GPU benchmark: first_frame=%d us; p95=%d us; draw_pipeline_compilations_delta=%d"
		% [first_frame_usec, intervals[ceili(intervals.size() * 0.95) - 1], compilations_after - compilations_before],
	)
	game.effects.automatic_quality = automatic
	game.reset_game(false)
	await _test_first_trigger_hitches(game)
	game.set_process(true)


## Each of these used to compile shaders synchronously on first draw (up to ~0.8 s
## on GL Compatibility). The startup warmup must have compiled them already.
func _test_first_trigger_hitches(game: DaiDaiGame) -> void:
	_check(
		game.warmup_root == null and game.warmup_nodes.is_empty()
		and game.get_node_or_null("ShaderWarmup") == null and not game.hud.rain_filter.visible,
		"startup shader warmup frees its hidden visuals",
	)
	game.set_paused(false)
	game.god_mode = true
	var triggers := {
		"gold magic": func() -> void: game.trigger_magic(3),
		"rain magic": func() -> void: game.trigger_magic(1),
		"mushroom": func() -> void: game.spawn_mushroom(),
		"fish": func() -> void: game.creatures.spawn_fish(),
		"dragonfly": func() -> void: game.creatures.spawn_dragonfly(),
		"frog": func() -> void: game.creatures.spawn_frog(),
		"turtle": func() -> void: game.creatures.spawn_turtle(),
		"achievement unlock": func() -> void: game.achievements.record_event("frog_scare"),
	}
	var report: Array[String] = []
	var counts_pipelines := RenderingServer.get_current_rendering_method() != "gl_compatibility"
	for name: String in triggers:
		await RenderingServer.frame_post_draw
		var pipelines_before := _draw_pipelines()
		var started := Time.get_ticks_usec()
		(triggers[name] as Callable).call()
		await RenderingServer.frame_post_draw
		var first := Time.get_ticks_usec()
		await RenderingServer.frame_post_draw
		var worst_ms := maxf(first - started, Time.get_ticks_usec() - first) / 1000.0
		var compiled := _draw_pipelines() - pipelines_before
		report.append("%s=%.1fms/%d" % [name, worst_ms, compiled])
		_check(worst_ms < 100.0, "first %s does not hitch (%.1f ms frame)" % [name, worst_ms])
		# GPU driver shader caches can hide cold-start compiles in frame times;
		# Godot's pipeline counters (Forward+/Mobile) do not depend on them.
		if counts_pipelines:
			_check(compiled == 0, "first %s compiles no pipelines while drawing (%d)" % [name, compiled])
	print("Godot first-trigger frames (ms/pipelines): %s" % ", ".join(report))
	game.god_mode = false
	game.reset_game(false)


func _draw_pipelines() -> int:
	return int(
		Performance.get_monitor(Performance.PIPELINE_COMPILATIONS_DRAW)
		+ Performance.get_monitor(Performance.PIPELINE_COMPILATIONS_SURFACE)
	)
