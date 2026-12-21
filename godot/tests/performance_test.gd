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
	# OBJECT_RESOURCE_COUNT only tracks cached (path-backed) resources; OBJECT_COUNT
	# also sees meshes/materials/shaders created with .new().
	var objects_before := Performance.get_monitor(Performance.OBJECT_COUNT)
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
		Performance.get_monitor(Performance.OBJECT_COUNT) == objects_before,
		"repeated bursts and rain retain no meshes, materials, shaders, or other objects (%+d)"
		% (Performance.get_monitor(Performance.OBJECT_COUNT) - objects_before),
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
	var live_projectile := effects.create_projectile(Vector3.ZERO)
	var has_projectile_light := func() -> bool:
		return live_projectile.get_children().any(func(child: Node) -> bool: return child is OmniLight3D)
	_check(has_projectile_light.call(), "high-quality projectiles carry a light")
	for _i in range(100):
		effects._update_quality(1.0 / 30.0)
	_check(effects.reduced_web_quality, "sustained 30 FPS activates the low-cost effect profile")
	_check(
		not bool((effects.floor_mesh.material_override as ShaderMaterial).get_shader_parameter("high_quality"))
		and not bool((effects.water_mesh.material_override as ShaderMaterial).get_shader_parameter("high_quality"))
		and not (game.get_node("MainLight") as DirectionalLight3D).shadow_enabled,
		"low quality simplifies the expensive pond shaders and disables shadows",
	)
	_check(not has_projectile_light.call(), "low quality removes lights from live projectiles")
	live_projectile.queue_free()
	_check(
		effects.pond_flower_node.multimesh.visible_instance_count * 4
		<= effects.lily_pad_node.multimesh.visible_instance_count + 3,
		"low quality only shows pond flowers on visible lily pads",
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
	var objects_before := Performance.get_monitor(Performance.OBJECT_COUNT)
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
		Performance.get_monitor(Performance.OBJECT_COUNT) == objects_before,
		"rendered effects keep object count stable (%+d)"
		% (Performance.get_monitor(Performance.OBJECT_COUNT) - objects_before),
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
	var creatures := game.creatures
	var auto_spawn := creatures.auto_spawn
	creatures.auto_spawn = false
	var report: Array[String] = []
	await _measure_first_draw(report, "gold magic", func() -> void: game.trigger_magic(3))
	await _measure_first_draw(report, "rain magic", func() -> void: game.trigger_magic(1))
	await _measure_first_draw(report, "mushroom", func() -> void: game.spawn_mushroom())
	await _measure_first_draw(report, "fish", func() -> void: game.creatures.spawn_fish())
	# Gold magic gilded every bean and game processing is off, so seed a landed
	# board for the bean-targeting creatures.
	game.bean_spawner.reset(game.cols, game.rows, game._is_occupied)
	game.bean_spawner.advance_drops(1.0)
	# Creatures only move on game time, so step each one across its visible stages
	# (dragonfly halo, frog tongue and held bean, turtle body) before the next spawns.
	var spawned := {}
	await _measure_first_draw(
		report, "dragonfly", func() -> void: spawned["dragonfly"] = creatures.spawn_dragonfly(),
	)
	_check(bool(spawned["dragonfly"]), "dragonfly spawns on a landed bean")
	var dragonfly := creatures.find_first(DaiDaiPondCreatures.Kind.DRAGONFLY)
	if not dragonfly.is_empty():
		var perch_dragonfly := func() -> void:
			creatures.advance(DaiDaiPondCreatures.DRAGONFLY_ARRIVE_TIME + 0.05)
			creatures.advance(0.02)
		await _measure_first_draw(report, "dragonfly perch", perch_dragonfly)
		_check(
			dragonfly["state"] == "perch"
			and (not dragonfly.has("halo") or _drawn_in_view(dragonfly["halo"] as Node3D)),
			"dragonfly reaches its perch with its halo shown",
		)
	await _measure_first_draw(
		report, "frog", func() -> void: spawned["frog"] = creatures.spawn_frog(),
	)
	_check(bool(spawned["frog"]), "frog spawns beside a landed bean")
	var frog := creatures.find_first(DaiDaiPondCreatures.Kind.FROG)
	if not frog.is_empty():
		await _measure_first_draw(
			report, "frog landing", creatures.advance.bind(DaiDaiPondCreatures.FROG_ENTER_TIME + 0.05),
		)
		_check(frog["state"] == "aim", "frog lands and aims")
		var extend_tongue := func() -> void:
			creatures.advance(DaiDaiPondCreatures.FROG_AIM_TIME + 0.05)
			creatures.advance(DaiDaiPondCreatures.FROG_TONGUE_OUT_TIME * 0.5)
		await _measure_first_draw(report, "frog tongue", extend_tongue)
		_check(_drawn_in_view(frog["tongue"] as Node3D), "frog tongue is drawn in view")
		await _measure_first_draw(
			report, "frog snatch", creatures.advance.bind(DaiDaiPondCreatures.FROG_TONGUE_OUT_TIME),
		)
		_check((frog["held_bean"] as Node3D).visible, "frog holds the snatched bean")
	await _measure_first_draw(
		report, "turtle warning", func() -> void: spawned["turtle"] = creatures.spawn_turtle(),
	)
	_check(bool(spawned["turtle"]), "turtle spawns")
	var turtle := creatures.find_first(DaiDaiPondCreatures.Kind.TURTLE)
	if not turtle.is_empty():
		# The crawl starts offscreen, so pose the body mid-field to draw it in this frame.
		var reveal_turtle := func() -> void:
			creatures.advance(DaiDaiPondCreatures.TURTLE_WARNING_TIME + 0.05)
			var half := float(turtle["remaining"]) * 0.5
			turtle["pos"] = (turtle["pos"] as Vector2) + (turtle["heading"] as Vector2) * half
			turtle["remaining"] = half
			creatures._place_turtle(turtle)
		await _measure_first_draw(report, "turtle crawl", reveal_turtle)
		_check(
			turtle["state"] == "crawl" and _drawn_in_view(turtle["node"] as Node3D),
			"turtle body appears in view after its warning",
		)
	var catfish := game.catfish
	var catfish_auto := catfish.auto_spawn
	catfish.auto_spawn = false
	await _measure_first_draw(
		report, "catfish shadow", func() -> void: spawned["catfish"] = catfish.spawn(),
	)
	_check(bool(spawned["catfish"]), "catfish king spawns")
	if catfish.is_active():
		# Step through the surfacing so the body, wave ring and HP pips draw this frame.
		var land_catfish := func() -> void:
			catfish.advance(DaiDaiCatfishBoss.SHADOW_TIME + 0.05)
			catfish.advance(DaiDaiCatfishBoss.SURFACE_TIME + 0.05)
		await _measure_first_draw(report, "catfish landing", land_catfish)
		_check(catfish.is_solid(), "catfish king lands clear of the worm")
	catfish.reset(game.cols, game.rows)
	catfish.auto_spawn = catfish_auto
	await _measure_first_draw(
		report, "achievement unlock", func() -> void: game.achievements.record_event("frog_scare"),
	)
	# Record a short daily run, then race its ghost from the start line.
	game.set_daily_mode(true, 20300301)
	game.reset_game(true)
	for _i in range(5):
		game._game_update()
	game.score = 10
	game._finish_game()
	game.reset_game(false)
	await _measure_first_draw(report, "daily ghost", game.ghost.update_playback.bind(0.0))
	_check(
		game.ghost.is_racing() and game.ghost.visible
		and (game.ghost.get_node("GhostBody") as MultiMeshInstance3D).multimesh.visible_instance_count > 0,
		"the daily ghost is drawn at the start line",
	)
	game.set_daily_mode(false)
	print("Godot first-trigger frames (ms/pipelines): %s" % ", ".join(report))
	creatures.auto_spawn = auto_spawn
	game.god_mode = false
	game.reset_game(false)


func _measure_first_draw(report: Array[String], name: String, action: Callable) -> void:
	await RenderingServer.frame_post_draw
	var pipelines_before := _draw_pipelines()
	var started := Time.get_ticks_usec()
	action.call()
	await RenderingServer.frame_post_draw
	var first := Time.get_ticks_usec()
	await RenderingServer.frame_post_draw
	var worst_ms := maxf(first - started, Time.get_ticks_usec() - first) / 1000.0
	var compiled := _draw_pipelines() - pipelines_before
	report.append("%s=%.1fms/%d" % [name, worst_ms, compiled])
	_check(worst_ms < 100.0, "first %s does not hitch (%.1f ms frame)" % [name, worst_ms])
	# GPU driver shader caches can hide cold-start compiles in frame times;
	# Godot's pipeline counters (Forward+/Mobile) do not depend on them.
	if RenderingServer.get_current_rendering_method() != "gl_compatibility":
		_check(compiled == 0, "first %s compiles no pipelines while drawing (%d)" % [name, compiled])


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


func _draw_pipelines() -> int:
	return int(
		Performance.get_monitor(Performance.PIPELINE_COMPILATIONS_DRAW)
		+ Performance.get_monitor(Performance.PIPELINE_COMPILATIONS_SURFACE)
	)
