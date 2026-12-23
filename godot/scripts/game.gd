extends Node3D
class_name DaiDaiGame

const BASE_SPEED_MS := 150.0
const MIN_SPEED_MS := 50.0
const SHED_LENGTH := 25
const SHED_VISUAL_LIFE := 600
const GOLD_LIFE := 300
const BOOST_DURATION_MS := 15000.0
const SWIPE_THRESHOLD := 24.0
const STICK_DEADZONE := 0.2
const CAMERA_VIEW_DIRECTION := Vector3(0.0, 0.72, 1.0)
const CAMERA_DEPTH_PROJECTION := 0.5843
const MOBILE_WIDTH := 720.0
const MOBILE_SHORT_SIDE := 16
const DESKTOP_SHORT_SIDE := 22
const MOBILE_RESERVED_TOP := 38.0
const DESKTOP_RESERVED_TOP := 42.0
const MOBILE_BASE_DPI := 160.0
const MAX_MOBILE_SCALE := 3.0
const PROJECTILE_STEP_SECONDS := 1.0 / 60.0
const VERSUS_ROUNDS_TO_WIN := 2
## Below this visible height (in logical pixels) the pond is too small for 2P.
const VERSUS_MIN_HEIGHT := 480.0
const VERSUS_TICK_EPSILON_MS := 0.001
const START_LIVES := 3
const MAX_LIVES := 5
const HIT_INVINCIBLE_MS := 2000.0
const HIT_BLINK_MS := 120.0
const MUSHROOM_EVERY_BEANS := 20
const MUSHROOM_LIFE := 300
const MUSHROOM_FULL_LIVES_SCORE := 50
const MODE_DAIDAI := "daidai"
const MODE_NORMAL := "normal"
const MODE_HARD := "hard"
const MODES: Array[String] = [MODE_NORMAL, MODE_HARD, MODE_DAIDAI]
const MODE_LIVES := {MODE_DAIDAI: 1, MODE_NORMAL: START_LIVES, MODE_HARD: 1}
const DAILY_LIVES := 1
const DEFAULT_SETTINGS_PATH := "user://settings.cfg"
## Best score from leaderboard-eligible runs only; never backfilled from the
## legacy hi_score, which may include god-mode runs.
const LEADERBOARD_BEST_KEY := "leaderboard_best"

@onready var snake: DaiDaiSnake = $Snake
@onready var bean_spawner: DaiDaiBeanSpawner = $BeanSpawner
@onready var effects: DaiDaiEffects = $Effects
@onready var audio: DaiDaiAudio = $Audio
@onready var hud: DaiDaiHUD = $HUD
@onready var creatures: DaiDaiPondCreatures = $PondCreatures

var cols := 40
var rows := 30
var hi_score := 0
var run_start_hi_score := 0
var paused := true
var game_over := false
var has_started := false
var god_mode := false
var mode := MODE_NORMAL
var settings_path := DEFAULT_SETTINGS_PATH
var lives := START_LIVES
var invincible_until_ms := 0.0
var game_clock_ms := 0.0
## Where the ghost clock ends the frame being processed. Creatures act before the
## clock advances, so a reward they pay first shows at this frame's end.
var frame_end_clock_ms := 0.0
## How far the ghost clock leads game_clock_ms (see _ghost_clock_ms).
var ghost_clock_lead_ms := 0.0
var elapsed_seconds := 0
var players: Array[DaiDaiPlayer] = []
var player_one: DaiDaiPlayer
var player_two: DaiDaiPlayer
var versus := false
var round_wins: Array[int] = [0, 0]
var round_number := 1
var match_over := false
var discovered_recipes: Array[String] = []
var rain_waves_remaining := 0
var shed_skin: Array[Dictionary] = []
var gold_beans: Array[Dictionary] = []
# Beans swept up by the current move but not yet eaten; a rainbow turns them gold too.
var sweep_pending: Array[Dictionary] = []
var mushrooms: Array[Dictionary] = []
var golden_projectiles: Array[Dictionary] = []
var touch_start := Vector2.ZERO
var touch_tracking := false
var touch_moved := false
var mouse_steering := false
var mouse_target := Vector2.ZERO
## Lists connected gamepad device ids; versus "gamepad N" is entry N-1. Tests swap it
## to simulate connected pads.
var connected_joypads := Callable(Input, "get_connected_joypads")
## Tests set this to simulate a screen size; zero uses the real viewport.
var screen_size_override := Vector2.ZERO
var typed_buffer := ""
var konami_buffer: Array[String] = []
var heart_buffer: Array[String] = []
var tribute_triggered := false
var next_sky_drop_ms := 0.0
var warmup_root: Node3D
var warmup_nodes: Array[Node] = []
var warmup_frames_left := 0
var warmup_materials: Array[Material] = []
var rng := RandomNumberGenerator.new()
var viewport_baseline := Vector2.ZERO
var resize_generation := 0
var projectile_accumulator := 0.0
var gaze_accumulator := 0.0
var viewport_pixel_scale := 1.0
var web_blur_callback
var web_focus_callback
var web_visibility_callback
var web_window
var web_document
var web_e2e_enabled := false
var online_services: DaiDaiOnlineServices
var progress: DaiDaiProgressStore
var achievements: DaiDaiAchievements
var meta_ui: DaiDaiMetaUI
var ghost: DaiDaiGhostReplay
## Real time the game-over screen has shown a dead ghost, so its fade finishes
## although game_clock_ms has stopped.
var ghost_fade_ms := 0.0
## Game-clock time a Catfish King wave or bomb ended this run, or -1 (a movement death).
var wave_death_ms := -1.0
var missions: DaiDaiMissions
var mission_panel: DaiDaiMissionPanel
# Classic missions roll from their own stream so they never shift gameplay randomness.
var mission_rng := RandomNumberGenerator.new()
## Missions pay bonus score, so headless suites that assert exact scores leave
## them off; mission tests switch them on.
var missions_enabled := OS.get_environment("DAIDAI_TEST") != "1"
# Mode and daily day the current missions were rolled for.
var mission_key := ""
var daily: DaiDaiDailyChallenge = null
var daily_follows_today := true
var daily_best := 0
var timed_mode: DaiDaiTimedMode
var seeded_run := false
var sky_rng := RandomNumberGenerator.new()
var fall_rng := RandomNumberGenerator.new()
var start_length := DaiDaiRules.START_LENGTH
var shed_length := SHED_LENGTH
var endless_rain := false
var next_endless_rain_ms := 0.0
var sky_drop_cells: Array[Vector2] = []
## Daily and upgrade runs time rain and delayed bean drops on game_clock_ms
## instead of real timers, so pauses and upgrade picks freeze them.
var gameplay_timed := false
# Gameplay-timed runs schedule delayed playable drops here.
var gameplay_delayed_calls: Array[Dictionary] = []
var deferring_shared_effects := false
var deferred_shared_effects: Array[Callable] = []
var deferred_bean_spawns := 0
var upgrades := DaiDaiUpgrades.new()
var upgrade_picker: DaiDaiUpgradePicker
## Shed upgrades pause the run for a pick and change scores, so headless suites
## that script exact sheds leave them off; upgrade tests switch them on.
var upgrades_enabled := OS.get_environment("DAIDAI_TEST") != "1"
var catfish: DaiDaiCatfishBoss
## The catfish boss pays out gold, so headless tests opt in explicitly.
var catfish_enabled := OS.get_environment("DAIDAI_TEST") != "1"
var hazards: DaiDaiHazards
## Hazard beans spawn on their own schedule and change exact scores, so headless
## suites leave them off; hazards_test.gd switches them on.
var hazards_enabled := OS.get_environment("DAIDAI_TEST") != "1"

# Player-one aliases keep the single-player API (and its tests) unchanged.
var score: int:
	get:
		return player_one.score
	set(value):
		player_one.score = value
var beans_eaten: int:
	get:
		return player_one.beans_eaten
	set(value):
		player_one.beans_eaten = value
var game_accumulator_ms: float:
	get:
		return player_one.accumulator_ms
	set(value):
		player_one.accumulator_ms = value
var speed_ms: float:
	get:
		return player_one.speed_ms
	set(value):
		player_one.speed_ms = value
var base_speed_ms: float:
	get:
		return player_one.base_speed_ms
	set(value):
		player_one.base_speed_ms = value
var growth_pending: int:
	get:
		return player_one.growth_pending
	set(value):
		player_one.growth_pending = value
var combo_color: int:
	get:
		return player_one.combo_color
	set(value):
		player_one.combo_color = value
var combo_count: int:
	get:
		return player_one.combo_count
	set(value):
		player_one.combo_count = value
var color_history: Array[int]:
	get:
		return player_one.color_history
	set(value):
		player_one.color_history = value
var history_points: Array[int]:
	get:
		return player_one.history_points
	set(value):
		player_one.history_points = value
var boost_active: bool:
	get:
		return player_one.boost_active
	set(value):
		player_one.boost_active = value
var boost_multiplier: int:
	get:
		return player_one.boost_multiplier
	set(value):
		player_one.boost_multiplier = value
var boost_deadline_ms: float:
	get:
		return player_one.boost_deadline_ms
	set(value):
		player_one.boost_deadline_ms = value
var is_raining: bool:
	get:
		return player_one.is_raining
	set(value):
		player_one.is_raining = value

const KONAMI: Array[String] = [
	"arrowup", "arrowup", "arrowdown", "arrowdown",
	"arrowleft", "arrowright", "arrowleft", "arrowright", "b", "a",
]
const HEART: Array[String] = [
	"ArrowDown", "ArrowRight", "ArrowUp", "ArrowLeft",
	"ArrowDown", "ArrowRight", "ArrowUp", "ArrowLeft",
	"ArrowDown", "ArrowRight", "ArrowUp", "ArrowLeft",
	"ArrowDown", "ArrowRight", "ArrowUp", "ArrowLeft",
]


func _enter_tree() -> void:
	if OS.has_feature("web"):
		var ratio = JavaScriptBridge.eval("window.devicePixelRatio || 1", true)
		viewport_pixel_scale = clampf(float(ratio), 1.0, 4.0)
	elif OS.has_feature("mobile"):
		var dpi := maxf(MOBILE_BASE_DPI, DisplayServer.screen_get_dpi())
		get_window().content_scale_factor = clampf(dpi / MOBILE_BASE_DPI, 1.0, MAX_MOBILE_SCALE)


func _ready() -> void:
	rng.randomize()
	timed_mode = DaiDaiTimedMode.new()
	add_child(timed_mode)
	player_one = DaiDaiPlayer.new(0, snake)
	players = [player_one]
	catfish = DaiDaiCatfishBoss.new()
	catfish.name = "CatfishBoss"
	add_child(catfish)
	_install_web_focus_handlers()
	if OS.has_feature("web"):
		web_e2e_enabled = (
			OS.has_feature("preview")
			and bool(
				JavaScriptBridge.eval(
					"new URLSearchParams(location.search).get('e2e') === '1'",
					true,
				)
			)
		)
		var reduced_quality := DaiDaiWebQuality.use_reduced_quality()
		print("DaiDai Web quality profile: %s" % ("reduced" if reduced_quality else "desktop"))
		($MainLight as DirectionalLight3D).shadow_enabled = not reduced_quality
		get_viewport().msaa_3d = (
			Viewport.MSAA_DISABLED if reduced_quality else Viewport.MSAA_2X
		)
	viewport_baseline = get_viewport().get_visible_rect().size
	get_viewport().size_changed.connect(_on_viewport_size_changed)
	_compute_grid()
	mode = _load_mode()
	hi_score = _load_hi_score()
	online_services = DaiDaiOnlineServices.new()
	online_services.name = "OnlineServices"
	add_child(online_services)
	online_services.submit_score(_load_saved_score(LEADERBOARD_BEST_KEY))
	discovered_recipes = _load_recipes()
	load_input_devices()
	Input.joy_connection_changed.connect(_on_joy_connection_changed)
	bean_spawner.bean_landed.connect(_on_bean_landed)
	effects.falling_bean_landed.connect(_on_falling_bean_landed)
	hud.bind_game(self)
	_setup_meta()
	_setup_upgrades()
	creatures.setup(snake, bean_spawner, effects, audio, hud, _is_occupied)
	catfish.setup(snake, bean_spawner, effects, audio, hud, creatures, _is_occupied)
	catfish.is_hazard = func(from: Vector2, to: Vector2) -> bool:
		return _find_on_path(
			shed_skin, from, to, DaiDaiSnake.HEAD_RADIUS + DaiDaiSnake.BODY_RADIUS,
		) >= 0
	catfish.is_blocked_ignoring_beans = _is_occupied_except_beans
	catfish.defeated.connect(_on_catfish_defeated)
	catfish.wave_crashed.connect(_on_catfish_wave_crashed)
	hazards = DaiDaiHazards.new()
	hazards.name = "Hazards"
	add_child(hazards)
	hazards.setup(self)
	reset_game(false)
	next_sky_drop_ms = Time.get_ticks_msec() + rng.randf_range(60000.0, 120000.0)
	_prewarm_visuals()


## GL Compatibility (web/mobile) compiles each new material/light/canvas shader
## combination synchronously on first draw, which froze the game for up to ~0.8 s
## the first time gold magic, mushrooms, creatures, rain or the daily ghost
## appeared. Draw one of each under the opaque pond floor during startup, then
## free them.
func _prewarm_visuals() -> void:
	if DisplayServer.get_name() == "headless":
		return
	warmup_root = Node3D.new()
	warmup_root.name = "ShaderWarmup"
	warmup_root.position = Vector3((cols - 1) / 2.0, -1.5, (rows - 1) / 2.0)
	add_child(warmup_root)
	var parts: Array[Node3D] = [
		effects._make_mushroom(),
		effects._make_sphere(0.35, Color(DaiDaiEffects.SKIN_COLOR, 0.7)),
		creatures._build_fish(Color(1.0, 0.55, 0.2))["node"],
		creatures._build_turtle()["node"],
		creatures._build_warning_marker()["marker"],
		ghost.make_warmup_copy(),
	]
	var dragonfly := creatures._build_dragonfly()
	if dragonfly.has("halo"):
		(dragonfly["halo"] as Sprite3D).visible = true
	parts.append(dragonfly["node"])
	var frog := creatures._build_frog()
	(frog["tongue"] as Node3D).visible = true
	(frog["tongue_tip"] as Node3D).visible = true
	var held := frog["held_bean"] as MeshInstance3D
	held.mesh = creatures.bean_meshes[0]
	held.material_override = creatures.bean_materials[0]
	held.visible = true
	parts.append(frog["node"])
	# The catfish king: body, shadow overlay, warning/wave rings and HP pips.
	var catfish_model := catfish.build_model()
	(catfish_model["ring"] as Node3D).visible = true
	parts.append(catfish_model["root"])
	var gold := MeshInstance3D.new()
	gold.mesh = effects.gold_effect_mesh
	gold.material_override = effects.gold_effect_material
	parts.append(gold)
	parts.append_array(hazards.warmup_nodes())
	for part in parts:
		warmup_root.add_child(part)
	# The projectile brings its gold light (native) and additive 2D glow overlays.
	var projectile := effects.create_projectile(warmup_root.global_position)
	projectile.position.y = warmup_root.position.y
	(projectile.get_child(0) as Node3D).visible = true
	warmup_nodes = [warmup_root, projectile]
	for overlay in effects.projectile_overlays:
		for key in ["glow", "core", "sparkle"]:
			(overlay[key] as CanvasItem).self_modulate.a = 0.004
	hud.rain_filter.visible = true
	(hud.rain_filter.material as ShaderMaterial).set_shader_parameter("strength", 0.0)
	warmup_frames_left = 4
	get_tree().process_frame.connect(_on_warmup_frame)


func _on_warmup_frame() -> void:
	warmup_frames_left -= 1
	if warmup_frames_left > 0:
		return
	get_tree().process_frame.disconnect(_on_warmup_frame)
	# Keep the materials (not the nodes): freeing the last user of a material
	# variant frees its shader, and the next spawn would compile it again.
	for node in warmup_nodes:
		if is_instance_valid(node):
			for mesh in node.find_children("*", "GeometryInstance3D", true, false):
				var material := (mesh as GeometryInstance3D).material_override
				if material != null and not warmup_materials.has(material):
					warmup_materials.append(material)
			node.queue_free()
	warmup_nodes.clear()
	warmup_root = null
	hud.rain_filter.visible = false


func _exit_tree() -> void:
	if achievements != null:
		achievements.flush()
	if web_blur_callback == null:
		return
	web_window.removeEventListener("blur", web_blur_callback)
	web_window.removeEventListener("focus", web_focus_callback)
	web_document.removeEventListener("visibilitychange", web_visibility_callback)
	web_blur_callback = null
	web_focus_callback = null
	web_visibility_callback = null
	web_window = null
	web_document = null


func _install_web_focus_handlers() -> void:
	if not OS.has_feature("web"):
		return
	web_window = JavaScriptBridge.get_interface("window")
	web_document = JavaScriptBridge.get_interface("document")
	web_blur_callback = JavaScriptBridge.create_callback(_on_web_blur)
	web_focus_callback = JavaScriptBridge.create_callback(_on_web_focus)
	web_visibility_callback = JavaScriptBridge.create_callback(_on_web_visibility_changed)
	web_window.addEventListener("blur", web_blur_callback)
	web_window.addEventListener("focus", web_focus_callback)
	web_document.addEventListener("visibilitychange", web_visibility_callback)


func _on_web_blur(_args: Array) -> void:
	_set_application_focus(false)


func _on_web_focus(_args: Array) -> void:
	if not bool(web_document.hidden):
		_set_application_focus(true)


func _on_web_visibility_changed(_args: Array) -> void:
	_set_application_focus(not bool(web_document.hidden))


func reset_game(run_immediately: bool = false) -> void:
	_record_hi_score()
	# Starting from the start screen keeps the missions it was showing.
	var keep_missions := not has_started and not game_over
	var next_round := versus and run_immediately and game_over and not match_over
	resize_generation += 1
	_compute_grid()
	hi_score = _load_hi_score()
	run_start_hi_score = hi_score
	game_over = false
	paused = not run_immediately
	has_started = run_immediately
	god_mode = false
	lives = int(MODE_LIVES[mode])
	invincible_until_ms = 0.0
	snake.visible = true
	game_clock_ms = 0.0
	frame_end_clock_ms = 0.0
	ghost_clock_lead_ms = 0.0
	ghost_fade_ms = 0.0
	wave_death_ms = -1.0
	elapsed_seconds = 0
	if next_round:
		round_number += 1
	else:
		round_wins = [0, 0]
		round_number = 1
		match_over = false
	for player in players:
		if not next_round:
			player.score = 0
			player.beans_eaten = 0
		player.reset_round(BASE_SPEED_MS)
	gameplay_delayed_calls.clear()
	rain_waves_remaining = 0
	shed_skin.clear()
	gold_beans.clear()
	mushrooms.clear()
	golden_projectiles.clear()
	projectile_accumulator = 0.0
	gaze_accumulator = 0.0
	typed_buffer = ""
	konami_buffer.clear()
	heart_buffer.clear()
	touch_tracking = false
	touch_moved = false
	mouse_steering = false
	_play_audio("heartbeat_stop")
	_apply_run_rules()
	_roll_missions(keep_missions)
	# Before the beans respawn, so the last run's hazards never block their cells.
	hazards.reset()
	if versus:
		# Achievements are single-player progression; versus runs never feed them.
		achievements.suspended = true
		var lane := floorf(cols / 4.0)
		snake.reset(cols, rows, Vector2(lane, floorf(rows / 3.0)), Vector2.RIGHT)
		player_two.snake.reset(
			cols, rows, Vector2(cols - 1 - lane, floorf(rows * 2.0 / 3.0)), Vector2.LEFT,
		)
	else:
		snake.reset(cols, rows)
	effects.reset(cols, rows)
	gameplay_timed = seeded_run or upgrades_active()
	effects.gameplay_driven_falls = gameplay_timed
	# The old catfish must be gone before beans spawn, or its wave zone would
	# reshape the (seeded) starting layout.
	_configure_catfish()
	catfish.reset(cols, rows)
	bean_spawner.reset(cols, rows, _is_occupied)
	bean_spawner.gameplay_driven_drops = gameplay_timed
	growth_pending = start_length - DaiDaiRules.START_LENGTH
	creatures.reset(cols, rows)
	ghost.begin_run(daily.day_key if daily != null else 0, snake.cells, cols, rows)
	_reset_upgrades()
	_fit_camera()
	_show_message("" if run_immediately else _start_prompt())
	if run_immediately:
		_play_audio("start")
	_refresh_ui()


func _process(delta: float) -> void:
	_poll_direction()
	# A shed-upgrade pick freezes play like a pause, without the pause menus.
	var running := not paused and not game_over and not upgrades.is_choosing()
	# A frame that ends the run still advanced the clock, so the pace follows it.
	var was_playing := running
	if running:
		var delta_ms := delta * 1000.0
		frame_end_clock_ms = _ghost_clock_ms() + delta_ms
		for player in players:
			player.accumulator_ms += delta_ms
		if versus:
			_run_versus_timeline(delta)
		else:
			var frame_end := game_clock_ms + delta_ms
			# Where the clock stays if an upgrade offer freezes this frame.
			var resume_ms := game_clock_ms
			# Hazard deadlines and ticks run in time order, each at its own timestamp.
			while true:
				var overshoot := player_one.accumulator_ms - player_one.speed_ms
				if hazards.resolve_due(frame_end, overshoot):
					if game_over:
						break
					# Never rewind past a deadline that already took effect.
					resume_ms = game_clock_ms
					continue
				if overshoot < 0.0:
					break
				player_one.accumulator_ms = overshoot
				game_clock_ms = maxf(game_clock_ms, frame_end - overshoot)
				if is_timed() and timed_mode.is_over(game_clock_ms):
					# Nothing scores after time-up.
					_finish_game()
					break
				_step_player(player_one)
				if game_over or upgrades.is_choosing():
					break
			if not is_timed():
				game_clock_ms = resume_ms
			# An offer opened by this frame's shed freezes the rest of the frame too,
			# so the clock stays at the shedding tick (Time Attack included).
			running = not upgrades.is_choosing()
			if not running:
				if daily != null:
					# The worm moved up to the shedding tick but the game clock did not, so
					# the ghost would lag behind after every pick. Only its own clock
					# catches up: gameplay deadlines must not depend on the ghost.
					ghost_clock_lead_ms += maxf(
						0.0, frame_end - player_one.accumulator_ms - game_clock_ms,
					)
					frame_end_clock_ms = _ghost_clock_ms()
					# Hold the worm at the start of that tick through the pick, like the ghost.
					snake.interpolate_visuals(0.0)
				# Movement time past the shed is dropped with the rest of the frame.
				player_one.accumulator_ms = 0.0
			else:
				# Pond creatures only track player one, so versus leaves the pond to the worms.
				if not game_over:
					creatures.advance(delta)
					catfish.advance(delta)
				game_clock_ms = frame_end
	if running:
		var seconds := int(floor(game_clock_ms / 1000.0))
		if seconds != elapsed_seconds:
			elapsed_seconds = seconds
			_refresh_ui()
		_update_sky_drop()
		_run_due_gameplay_calls()
		hazards.advance()
		if is_timed() and not game_over:
			_update_timed()
	# A tick that ended the run this frame stops worm motion and lasers too.
	running = running and not game_over
	if gameplay_timed and (game_over or running):
		effects.advance_falling_beans(delta)
		bean_spawner.advance_drops(delta)
	for player in players:
		if running:
			player.snake.interpolate_visuals(player.accumulator_ms / player.speed_ms)
		else:
			player.snake.hide_wrap_mirrors()
	if game_over and not was_playing and ghost.has_ghost() and _ghost_clock_ms() >= ghost.end_ms():
		# The replay stays where the run ended; only a fade already begun goes on.
		# The frame that ended the run is already in the ghost clock.
		ghost_fade_ms += delta * 1000.0
	ghost.update_playback(_ghost_clock_ms(), ghost_fade_ms)
	if was_playing and daily != null:
		_update_ghost_pace()
	# Versus steps lasers on the worms' timeline in _run_versus_timeline.
	if running and not versus:
		projectile_accumulator += delta
		while projectile_accumulator >= PROJECTILE_STEP_SECONDS:
			projectile_accumulator -= PROJECTILE_STEP_SECONDS
			_update_projectiles()
	gaze_accumulator += delta
	if not OS.has_feature("web") or gaze_accumulator >= 0.1:
		gaze_accumulator = 0.0
		_update_gaze()
	for player in players:
		player.snake.set_visual_state(player.boost_active, god_mode, _is_dead(player))
	snake.visible = (
		game_over
		or paused
		or not is_invincible()
		or int(game_clock_ms / HIT_BLINK_MS) % 2 == 0
	)


func is_invincible() -> bool:
	return game_clock_ms < invincible_until_ms


func _is_dead(player: DaiDaiPlayer) -> bool:
	return not player.alive if versus else game_over


## Advances every worm by one grid tick at the same instant (tests and
## single-player helpers).
func _game_update() -> void:
	var movers: Array[DaiDaiPlayer] = []
	for player in players:
		if player.alive or not versus:
			movers.append(player)
	_step_players(movers)


## Runs the versus worm ticks and laser steps that fell due this frame on one
## simulated timeline. The bigger an event's overshoot past its due time, the
## earlier it happened; worms due at the same instant move together, and a tick
## goes before a laser step due with it. game_clock_ms follows each event's
## timestamp, so deadlines do not depend on how frames split the time.
func _run_versus_timeline(delta: float) -> void:
	var frame_end := game_clock_ms + delta * 1000.0
	projectile_accumulator += delta
	while not game_over:
		var tick_overshoot := -INF
		for player in players:
			if player.alive:
				tick_overshoot = maxf(tick_overshoot, player.accumulator_ms - player.speed_ms)
		var projectile_overshoot := (projectile_accumulator - PROJECTILE_STEP_SECONDS) * 1000.0
		var earliest := maxf(tick_overshoot, projectile_overshoot)
		# Hazard deadlines and events run in time order.
		if hazards.resolve_due(frame_end, earliest):
			continue
		if earliest <= -VERSUS_TICK_EPSILON_MS:
			break
		game_clock_ms = maxf(game_clock_ms, frame_end - maxf(earliest, 0.0))
		if tick_overshoot >= earliest - VERSUS_TICK_EPSILON_MS:
			var movers: Array[DaiDaiPlayer] = []
			for player in players:
				var overshoot := player.accumulator_ms - player.speed_ms
				if player.alive and overshoot >= tick_overshoot - VERSUS_TICK_EPSILON_MS:
					player.accumulator_ms -= player.speed_ms
					movers.append(player)
			_step_players(movers)
		else:
			projectile_accumulator -= PROJECTILE_STEP_SECONDS
			_update_projectiles()
	game_clock_ms = frame_end


func _step_player(player: DaiDaiPlayer) -> void:
	_step_players([player])


## Moves `movers` by one tick at the same instant. Collisions are judged against
## the positions before anyone moves, so the order of `movers` does not matter.
func _step_players(movers: Array[DaiDaiPlayer]) -> void:
	_revert_expired_rainbow_gold()
	# Versus ticks may land a hair before a deadline due at the same instant.
	var expiry_slack := VERSUS_TICK_EPSILON_MS if versus else 0.0
	# The daily ghost times each tick by the speed it was due at.
	ghost.begin_tick(player_one.speed_ms)
	var previous_heads: Array[Vector2] = []
	var heads: Array[Vector2] = []
	for player in movers:
		if player.boost_active and game_clock_ms + expiry_slack >= player.boost_deadline_ms:
			_end_boost(player)
		hazards.melt_ice(player, game_clock_ms + expiry_slack)
		var worm := player.snake
		worm.begin_step()
		worm.direction = worm.next_direction.normalized()
		previous_heads.append(worm.cells[0])
		heads.append(DaiDaiRules.wrap_position(worm.cells[0] + worm.direction, cols, rows))

	var victims: Array[DaiDaiPlayer] = []
	for i in range(movers.size()):
		var player := movers[i]
		# A red-boosted head rams the catfish king for damage instead of a crash.
		if player.boost_active and not versus:
			catfish.try_ram(previous_heads[i], heads[i])
		if not god_mode and not is_invincible() and (
			player.snake.would_hit_body(heads[i])
			or _find_on_path(
				shed_skin, previous_heads[i], heads[i],
				DaiDaiSnake.HEAD_RADIUS + DaiDaiSnake.BODY_RADIUS,
			) >= 0
			or creatures.blocks_movement(previous_heads[i], heads[i])
			or catfish.blocks_movement(previous_heads[i], heads[i])
		) and not _shell_blocks_hit(previous_heads[i]):
			# Single-player hits cost a life (Time Attack: time); in versus every
			# hit ends the round.
			if is_timed():
				timed_mode.apply_hit_penalty(game_clock_ms)
			elif not versus and not has_unlimited_lives():
				lives -= 1
			if versus or lives <= 0 or timed_mode.is_over(game_clock_ms):
				victims.append(player)
				continue
			_lose_life(previous_heads[i])
		if versus:
			var opponent_moves := movers.has(_opponent(player))
			for victim in _resolve_opponent_contact(
				player, previous_heads[i], heads[i], opponent_moves,
			):
				if not victims.has(victim):
					victims.append(victim)
	if not victims.is_empty():
		if daily != null:
			# Finish the last glide, so the worm dies in the pose its replay will.
			snake.interpolate_visuals(1.0)
		_kill_players(victims)
		return

	# Simultaneous movers hold effects on the opponent or the shared board, and
	# replacement beans, until everyone has moved so mover order cannot matter.
	deferring_shared_effects = movers.size() > 1
	for i in range(movers.size()):
		_advance_player(movers[i], previous_heads[i], heads[i])
	if deferring_shared_effects:
		deferring_shared_effects = false
		_flush_shared_effects()


## Runs `effect` now, or after every simultaneous mover has advanced.
func _apply_shared_effect(effect: Callable) -> void:
	if deferring_shared_effects:
		deferred_shared_effects.append(effect)
	else:
		effect.call()


func _spawn_replacement_bean() -> void:
	if deferring_shared_effects:
		deferred_bean_spawns += 1
	else:
		bean_spawner.spawn_bean()


func _flush_shared_effects() -> void:
	var effects_due := deferred_shared_effects.duplicate()
	deferred_shared_effects.clear()
	for effect in effects_due:
		effect.call()
	# Replacements come last, as in a single step, so board effects never touch them.
	var spawns := deferred_bean_spawns
	deferred_bean_spawns = 0
	for _i in range(spawns):
		bean_spawner.spawn_bean()
	_sync_effect_entities()
	_refresh_ui()


func _advance_player(player: DaiDaiPlayer, previous_head: Vector2, head: Vector2) -> void:
	var worm := player.snake
	worm.cells.push_front(head)
	effects.spawn_ripple(worm.cell_to_world(head))

	var hazard_hits := hazards.take_along(previous_head, head)
	sweep_pending = bean_spawner.consume_along(previous_head, head, upgrades.pickup_radius())
	while not sweep_pending.is_empty():
		var bean: Dictionary = sweep_pending.pop_front()
		# Hazards the head reaches before this bean are eaten first.
		if not hazard_hits.is_empty():
			hazards.eat_reached(hazard_hits, player, DaiDaiRules.contact_distance(
				previous_head, head, Vector2(bean["x"], bean["y"]),
				upgrades.pickup_radius(), cols, rows,
			))
		worm.eaten_colors.push_front(int(bean["color"]))
		_eat_bean(bean, creatures.claim_bean_bonus(bean), player)
		# Catfish row beans are extras, so eating them adds no permanent bean.
		if not bean.has("catfish_row"):
			_spawn_replacement_bean()

	for gold_index in range(gold_beans.size() - 1, -1, -1):
		var gold := gold_beans[gold_index]
		if not DaiDaiRules.movement_hits(
			previous_head, head, Vector2(gold["x"], gold["y"]),
			upgrades.pickup_radius(), cols, rows,
		):
			continue
		gold_beans.remove_at(gold_index)
		player.score += 30
		achievements.record_gold()
		missions.record("gold")
		if gold.has("fish_bumped"):
			missions.record("fish")
		_play_audio("gold")
		_spawn_particles(head, Color.GOLD, 12)
		if not gold.has("catfish_row"):
			_spawn_replacement_bean()

	for mushroom_index in range(mushrooms.size() - 1, -1, -1):
		var mushroom := mushrooms[mushroom_index]
		if not DaiDaiRules.movement_hits(
			previous_head, head, Vector2(mushroom["x"], mushroom["y"]),
			DaiDaiRules.PICKUP_RADIUS, cols, rows,
		):
			continue
		mushrooms.remove_at(mushroom_index)
		_collect_mushroom(head)

	if is_timed():
		for clock in timed_mode.take_clocks_along(previous_head, head, cols, rows, game_clock_ms):
			_collect_clock(Vector2(clock["x"], clock["y"]))
	hazards.eat_reached(hazard_hits, player)

	if player.growth_pending > 0:
		player.growth_pending -= 1
	else:
		worm.cells.pop_back()

	# Gold beans and mushrooms age on player one's ticks so versus does not expire them twice as fast.
	if player == player_one:
		for gold in gold_beans:
			gold["life"] = int(gold["life"]) - 1
		for i in range(gold_beans.size() - 1, -1, -1):
			var gold := gold_beans[i]
			if gold.has("expires_ms") or int(gold["life"]) > 0:
				continue
			gold_beans.remove_at(i)
		for mushroom in mushrooms:
			mushroom["life"] = int(mushroom["life"]) - 1
		for i in range(mushrooms.size() - 1, -1, -1):
			if int(mushrooms[i]["life"]) <= 0:
				mushrooms.remove_at(i)

	worm.sync_visuals()
	_sync_effect_entities()
	if endless_rain and game_clock_ms >= next_endless_rain_ms:
		next_endless_rain_ms = game_clock_ms + 8000.0
		effects.start_heavy_rain()
	achievements.record_state(score, snake.cells.size(), elapsed_seconds)
	missions.record_max("score", score)
	# After every reward this tick paid, so the ghost scores it on the same tick.
	if player == player_one:
		ghost.record_tick(worm.cells, player.score)
	_refresh_ui()


## Players a versus worm kills by moving from `previous_head` to `head` into the
## other worm. `opponent_moves` says whether the opponent steps at the same
## instant; contacts are judged against its positions before that step.
func _resolve_opponent_contact(
	player: DaiDaiPlayer, previous_head: Vector2, head: Vector2, opponent_moves: bool,
) -> Array[DaiDaiPlayer]:
	var opponent := _opponent(player)
	if opponent == null or not opponent.alive:
		return []
	var other := opponent.snake
	var contact_radius := DaiDaiSnake.HEAD_RADIUS + DaiDaiSnake.BODY_RADIUS
	# Sweeping in the opponent's frame catches heads that meet, swap or brush
	# past each other while both move.
	var opponent_motion := other.direction if opponent_moves else Vector2.ZERO
	var relative_head := (
		previous_head + DaiDaiRules.wrapped_delta(previous_head, head, cols, rows) - opponent_motion
	)
	if DaiDaiRules.movement_hits(
		previous_head, relative_head, other.cells[0], contact_radius, cols, rows,
	):
		var own_length := player.snake.cells.size()
		var other_length := other.cells.size()
		if own_length > other_length:
			return [opponent]
		if own_length < other_length:
			return [player]
		return [player, opponent]
	# A moving opponent's old head becomes its neck. Only a tail it leaves at
	# this same instant is free; a stationary or growing tail stays solid.
	var first_solid := 0 if opponent_moves else 1
	var solid_end := other.cells.size()
	if opponent_moves and _tail_vacates(opponent):
		solid_end -= 1
	if other.first_segment_hit(previous_head, head, first_solid, contact_radius, solid_end) >= 0:
		return [player]
	return []


func _tail_vacates(player: DaiDaiPlayer) -> bool:
	if player.growth_pending > 0:
		return false
	var worm := player.snake
	var head := DaiDaiRules.wrap_position(worm.cells[0] + worm.direction, cols, rows)
	return not (
		bean_spawner.has_bean_along(worm.cells[0], head) or hazards.grows_along(worm.cells[0], head)
	)


func _opponent(player: DaiDaiPlayer) -> DaiDaiPlayer:
	if not versus or player == null:
		return null
	return player_two if player == player_one else player_one


func _kill_players(victims: Array[DaiDaiPlayer]) -> void:
	for victim in victims:
		victim.alive = false
	if versus:
		_finish_round()
	else:
		_finish_game()


## bonus is extra score earned by this bean (e.g. a dragonfly perched on it).
func _eat_bean(bean: Dictionary, bonus: int = 0, player: DaiDaiPlayer = null) -> void:
	if player == null:
		player = player_one
	var worm := player.snake
	var color_index := int(bean["color"])
	player.beans_eaten += 1
	var points := DaiDaiRules.eat_score(
		player.is_raining or endless_rain,
		player.boost_multiplier if player.boost_active else 1,
		god_mode,
		upgrades.bean_bonus(),
	) + bonus
	player.score += points
	achievements.record_bean(
		player.is_raining,
		game_clock_ms - float(bean["sky_landed_ms"]) if bean.has("sky_landed_ms") else -1.0,
	)
	if player.is_raining:
		missions.record("rain_beans")
	if bean.has("fish_bumped"):
		missions.record("fish")
	player.growth_pending += 1
	_play_audio("eat")
	worm.play_eat(color_index)
	_spawn_particles(Vector2(bean["x"], bean["y"]), DaiDaiRules.COLORS[color_index], 8)
	if player.beans_eaten % MUSHROOM_EVERY_BEANS == 0:
		spawn_mushroom()

	player.color_history.append(color_index)
	player.history_points.append(points)
	while player.color_history.size() > DaiDaiRules.SEQUENCE_LENGTH:
		player.color_history.pop_front()
		player.history_points.pop_front()
	if color_index == player.combo_color:
		player.combo_count += 1
	else:
		player.combo_color = color_index
		player.combo_count = 1
	# Each bean feeds at most one combo: any trigger consumes both the
	# same-color counter and the sequence history.
	if player.combo_count >= upgrades.combo_threshold():
		_clear_combo_progress(player)
		trigger_magic(color_index, 1.0, true, player)
	else:
		var sequence := DaiDaiRules.match_sequence(player.color_history)
		if not sequence.is_empty():
			var sequence_points := 0
			for value in player.history_points:
				sequence_points += value
			_clear_combo_progress(player)
			trigger_sequence_combo(sequence, sequence_points, true, player)

	_check_shed(player)


## Races the heartbeat as the worm nears `shed_length` and sheds its tail once
## its projected length (cells plus pending growth) reaches it.
func _check_shed(player: DaiDaiPlayer) -> void:
	var worm := player.snake
	var projected_length := worm.cells.size() + player.growth_pending
	var heartbeat_length := shed_length - 5
	if projected_length >= heartbeat_length and projected_length < shed_length:
		_play_audio("heartbeat_start")
		audio.set_loop_volume("beat", 0.25 + (projected_length - heartbeat_length) / 4.0 * 0.75)
	if projected_length >= shed_length:
		_play_audio("heartbeat_stop")
		_play_audio("freeze")
		while worm.cells.size() > start_length:
			var tail: Vector2 = worm.cells.pop_back()
			shed_skin.append(
				{"x": tail.x, "y": tail.y, "life": SHED_VISUAL_LIFE, "owner": player.index},
			)
		worm.trim_colors(start_length - 1)
		player.growth_pending = 1
		achievements.record_shed()
		missions.record("shed")
		_show_player_effect(player, _t("fx.shed"))
		player.base_speed_ms = maxf(
			80.0, player.base_speed_ms - (0.0 if upgrades.level("steady") > 0 else 5.0),
		)
		player.speed_ms = player.base_speed_ms
		_offer_upgrades(player)


func trigger_magic(
	color_index: int, strength: float = 1.0, announce: bool = true, player: DaiDaiPlayer = null,
) -> void:
	if player == null:
		player = player_one
	var opponent := _opponent(player)
	if announce:
		_play_audio("combo")
	var detail := {}
	match color_index:
		0:
			_play_audio("magic_red")
			player.speed_ms = maxf(MIN_SPEED_MS, player.base_speed_ms - 50.0)
			var deadline := (
				game_clock_ms + (BOOST_DURATION_MS + upgrades.boost_bonus_ms()) * strength
			)
			if player.boost_active:
				deadline = maxf(deadline, player.boost_deadline_ms)
			player.boost_active = true
			player.boost_multiplier *= 2
			detail["multiplier"] = player.boost_multiplier
			player.boost_deadline_ms = deadline
			_spawn_particles(player.snake.cells[0], Color(1.0, 0.27, 0.27), 15)
			if announce:
				_show_player_effect(player, _t("fx.boost", {"mult": player.boost_multiplier}))
		1:
			_play_audio("magic_blue")
			_start_heavy_rain(
				maxi(1, ceili((5 + upgrades.rain_bonus_waves()) * strength)), player,
			)
			hud.play_rain_filter()
			if announce:
				_show_player_effect(player, _t("fx.rain"))
			# After the rain text, so the lightning's stun message stays on screen.
			if not versus:
				catfish.strike_lightning()
		2:
			_play_audio("magic_green")
			# In versus, regrowth only reclaims the opponent's shed skin.
			if deferring_shared_effects:
				_apply_shared_effect(_regrow_shed_skin.bind(opponent, strength))
			else:
				detail["converted"] = _regrow_shed_skin(opponent, strength)
			if announce:
				_show_player_effect(player, _t("fx.green"))
		3:
			_play_audio("magic_orange")
			_spawn_projectile(player, maxi(1, int(120 * strength * upgrades.laser_scale())))
			if announce:
				_show_player_effect(player, _t("fx.gold"))
		4:
			_play_audio("magic_purple")
			# In versus, purple shrinks the opponent instead of the caster.
			var target := opponent if opponent != null else player
			var worm := target.snake
			detail["racing"] = (
				opponent == null
				and strength >= 1.0
				and worm.cells.size() + target.growth_pending >= shed_length - 5
			)
			if opponent != null:
				_apply_shared_effect(_halve_worm.bind(target, strength))
			else:
				_halve_worm(target, strength)
			if announce:
				if opponent != null:
					_show_player_effect(
						player, _t("fx.halveVs", {"player": target.display_name()}),
					)
				else:
					_show_effect(_t("fx.halve"))
	achievements.record_magic(color_index, detail, announce)
	missions.record_magic(color_index, detail)
	_sync_effect_entities()
	_refresh_ui()


## Green regrowth: turns shed skin (only `opponent`'s in versus) into falling
## beans and returns how many pieces it converted.
func _regrow_shed_skin(opponent: DaiDaiPlayer, strength: float) -> int:
	var candidates := shed_skin.filter(
		func(skin: Dictionary) -> bool:
			return opponent == null or int(skin.get("owner", 0)) == opponent.index
	)
	var count := mini(
		maxi(1, ceili((5 + upgrades.regrow_bonus()) * strength)), candidates.size(),
	)
	for _i in range(count):
		var skin: Dictionary = candidates.pop_at(rng.randi_range(0, candidates.size() - 1))
		shed_skin.erase(skin)
		_spawn_falling_bean(
			Vector2(skin["x"], skin["y"]),
			rng.randi_range(0, DaiDaiRules.COLORS.size() - 1),
		)
	return count


## Purple: cuts `target` down by half at full strength, never below three.
func _halve_worm(target: DaiDaiPlayer, strength: float) -> void:
	var worm := target.snake
	var kept_length := maxi(3, int(floor(worm.cells.size() * (1.0 - 0.5 * strength))))
	worm.cells.resize(kept_length)
	worm.trim_colors(kept_length - 1)
	if kept_length + target.growth_pending < shed_length - 5:
		_play_audio("heartbeat_stop")
	worm.sync_visuals()


## Fire a color-sequence recipe matched by DaiDaiRules.match_sequence.
## sequence_points is what the five beans in the sequence scored.
func trigger_sequence_combo(
	combo: Dictionary,
	sequence_points: int = 0,
	discover: bool = true,
	player: DaiDaiPlayer = null,
) -> void:
	if player == null:
		player = player_one
	var kind := String(combo.get("kind", ""))
	var colors: Array = combo.get("colors", [])
	var text := ""
	_play_audio("combo")
	match kind:
		"rainbow":
			_play_audio("magic_orange")
			player.score += sequence_points
			_turn_beans_gold(DaiDaiRules.RAINBOW_DURATION_MS)
			for i in range(DaiDaiRules.COLORS.size()):
				_spawn_particles(player.snake.cells[0], DaiDaiRules.COLORS[i], 6)
			text = _t("fx.rainbow", {"bonus": sequence_points})
		"duet":
			trigger_magic(int(colors[0]), DaiDaiRules.SEQUENCE_STRENGTH, false, player)
			trigger_magic(int(colors[1]), DaiDaiRules.SEQUENCE_STRENGTH, false, player)
			text = _t(
				"fx.duet",
				{
					"a": DaiDaiRules.COLOR_EMOJI[int(colors[0])],
					"b": DaiDaiRules.COLOR_EMOJI[int(colors[1])],
				},
			)
		"mix":
			player.score += DaiDaiRules.MIX_BONUS
			trigger_magic(int(colors[0]), DaiDaiRules.SEQUENCE_STRENGTH, false, player)
			text = _t(
				"fx.mix",
				{
					"a": DaiDaiRules.COLOR_EMOJI[int(colors[0])],
					"bonus": DaiDaiRules.MIX_BONUS,
				},
			)
		_:
			return
	if discover and _discover_recipe(DaiDaiRules.recipe_id(combo)):
		text = "📖✨ " + text
	achievements.record_chain(kind, discovered_recipes.size())
	missions.record_chain(kind)
	_show_player_effect(player, text)
	_sync_effect_entities()
	_refresh_ui()


func toggle_recipe_book() -> void:
	if not paused or game_over:
		return
	hud.toggle_recipe_book(discovered_recipes)


func _clear_combo_progress(player: DaiDaiPlayer = null) -> void:
	if player == null:
		player = player_one
	player.combo_color = -1
	player.combo_count = 0
	player.color_history.clear()
	player.history_points.clear()


func _turn_beans_gold(duration_ms: float) -> void:
	var expires_ms := game_clock_ms + duration_ms
	var swept := sweep_pending.duplicate()
	sweep_pending.clear()
	_gild_beans(swept, expires_ms)
	_apply_shared_effect(_gild_board_beans.bind(expires_ms))
	_play_audio("gold")


func _gild_board_beans(expires_ms: float) -> void:
	var converted: Array[Dictionary] = []
	for i in range(bean_spawner.beans.size() - 1, -1, -1):
		converted.append(bean_spawner.remove_at(i))
	_gild_beans(converted, expires_ms)


func _gild_beans(converted: Array[Dictionary], expires_ms: float) -> void:
	for bean in converted:
		var gold := {
			"x": bean["x"],
			"y": bean["y"],
			"life": GOLD_LIFE,
			"expires_ms": expires_ms,
			"revert_color": int(bean["color"]),
		}
		if bean.has("catfish_row"):
			gold["catfish_row"] = true
		if bean.has("fish_bumped"):
			gold["fish_bumped"] = true
		gold_beans.append(gold)
		_spawn_particles(Vector2(bean["x"], bean["y"]), Color.GOLD, 4)


func _revert_expired_rainbow_gold() -> void:
	for i in range(gold_beans.size() - 1, -1, -1):
		var gold := gold_beans[i]
		if not gold.has("expires_ms") or game_clock_ms < float(gold["expires_ms"]):
			continue
		gold_beans.remove_at(i)
		_revert_gold_bean(gold)


func _revert_gold_bean(gold: Dictionary) -> void:
	var cell := Vector2(gold["x"], gold["y"])
	var row_bean := gold.has("catfish_row")
	# The bean already sat here before the rainbow, so the snake's wider spawn
	# exclusion zone must not move it; only overlapping entities force a respawn.
	if (
		bean_spawner.has_cell(cell)
		or _array_has_cell(shed_skin, cell)
		or _array_has_cell(gold_beans, cell)
		or _array_has_cell(mushrooms, cell)
	):
		if not row_bean:
			bean_spawner.spawn_bean()
	elif not row_bean or catfish.is_active():
		bean_spawner.add_bean(cell, int(gold["revert_color"]), false)
		if gold.has("fish_bumped"):
			bean_spawner.beans.back()["fish_bumped"] = true
		if row_bean:
			catfish.adopt_row_bean(bean_spawner.beans.back())


func _discover_recipe(recipe_id: String) -> bool:
	if recipe_id.is_empty() or discovered_recipes.has(recipe_id):
		return false
	discovered_recipes.append(recipe_id)
	_save_recipes()
	return true


func activate_god_mode() -> void:
	if god_mode or versus:
		return
	god_mode = true
	achievements.suspended = true
	missions.suspended = true
	_play_audio("magic_orange")
	_show_effect(_t("fx.godmode"))
	for i in range(5):
		_spawn_particles(snake.cells[0], Color.from_hsv(i / 5.0, 1.0, 0.5), 20)


func spawn_meteor_shower() -> void:
	_show_effect(_t("fx.meteor"))
	_play_audio("magic_blue")
	achievements.record_secret("secret_meteor")
	for i in range(30):
		_spawn_delayed_falling_bean(i * 0.06)


func activate_tribute() -> void:
	if tribute_triggered:
		return
	tribute_triggered = true
	_play_audio("magic_orange")
	hud.show_tribute(_t("subtitle"))


func set_paused(value: bool) -> void:
	if game_over:
		return
	if paused and not value:
		has_started = true
	paused = value
	if paused:
		mouse_steering = false
		for player in players:
			player.snake.hide_wrap_mirrors()
		_record_hi_score()
	_show_message(_t("paused") if paused else "")
	_refresh_ui()


func toggle_pause() -> void:
	set_paused(not paused)


## Switching between 1P and 2P is only allowed from a menu state and starts a
## fresh, paused match.
func set_versus(value: bool) -> void:
	if value and not versus_available():
		return
	if value == versus or (not paused and not game_over):
		return
	_record_hi_score()
	if value and daily != null:
		# The daily challenge is a single-player run; 2P leaves it.
		meta_ui.close_wall()
		daily = null
	if value and is_timed():
		# Time Attack is single-player too.
		meta_ui.close_wall()
		timed_mode.active = false
	_apply_versus(value)
	reset_game(false)


func _apply_versus(value: bool) -> void:
	versus = value
	if versus:
		_ensure_player_two()
		players = [player_one, player_two]
		effects.skin_palette = DaiDaiPlayer.SKIN_COLORS.duplicate()
	else:
		players = [player_one]
		effects.skin_palette = []
		# The versus match score must not become a single-player record.
		player_one.score = 0
		# Cancel any pending rain waves P2 started before leaving versus.
		player_two.reset_round(BASE_SPEED_MS)
	player_two_visible(versus)


func toggle_versus() -> void:
	set_versus(not versus)


func player_two_visible(value: bool) -> void:
	if player_two == null:
		return
	player_two.snake.visible = value
	player_two.snake.set_process(value)
	if not value:
		player_two.snake.hide_wrap_mirrors()


func _ensure_player_two() -> void:
	if player_two != null:
		return
	var worm := DaiDaiSnake.new()
	worm.name = "Snake2"
	snake.add_sibling(worm)
	worm.set_palette(DaiDaiPlayer.HEAD_COLORS[1], DaiDaiPlayer.BODY_COLORS[1])
	player_two = DaiDaiPlayer.new(1, worm)
	load_input_devices()


## Applies the saved versus input devices. Unknown values fall back to the
## defaults, and a device saved for both players goes to P1 only.
func load_input_devices() -> void:
	var chosen: Array[String] = ["", ""]
	var config := ConfigFile.new()
	if config.load(settings_path) == OK:
		for i in range(chosen.size()):
			var saved := str(config.get_value("versus", "p%d_input" % (i + 1), ""))
			if DaiDaiPlayer.INPUT_DEVICES.has(saved) and not chosen.has(saved):
				chosen[i] = saved
	for i in range(chosen.size()):
		if not chosen[i].is_empty():
			continue
		chosen[i] = DaiDaiPlayer.DEFAULT_INPUTS[i]
		if chosen.count(chosen[i]) > 1:
			for device in DaiDaiPlayer.INPUT_DEVICES:
				if not chosen.has(device):
					chosen[i] = device
					break
	player_one.input_device = chosen[0]
	if player_two != null:
		player_two.input_device = chosen[1]


## Moves a versus player to the next input device the other player does not hold.
func cycle_input_device(index: int) -> void:
	if not versus or not (paused or game_over) or index < 0 or index >= players.size():
		return
	var player := players[index]
	var taken := _opponent(player).input_device
	var devices := DaiDaiPlayer.INPUT_DEVICES
	var next := devices.find(player.input_device)
	for _i in range(devices.size()):
		next = (next + 1) % devices.size()
		if devices[next] != taken:
			break
	player.input_device = devices[next]
	_save_setting("p%d_input" % (index + 1), player.input_device, "versus")
	_play_audio("plop")
	_refresh_input_prompt()


## Gives the gamepad with device id `joy_device` to a versus player: an unclaimed
## pad goes to P1 unless P1 already steers with a connected pad, and a claimed pad
## moves to the other player. Players swap devices so they never share one.
func claim_gamepad(joy_device: int) -> void:
	if not versus or not (paused or game_over):
		return
	var slot := (connected_joypads.call() as Array).find(joy_device)
	var pads := [DaiDaiPlayer.INPUT_PAD1, DaiDaiPlayer.INPUT_PAD2]
	if slot < 0 or slot >= pads.size():
		return
	var pad: String = pads[slot]
	var holder := _input_holder(pad)
	var target := player_one
	if holder != null:
		target = _opponent(holder)
	elif _joypad_for(player_one.input_device) >= 0:
		target = player_two
	var other := _opponent(target)
	if other.input_device == pad:
		other.input_device = target.input_device
	target.input_device = pad
	for i in range(players.size()):
		_save_setting("p%d_input" % (i + 1), players[i].input_device, "versus")
	_play_audio("plop")
	_refresh_input_prompt()


## Device id of the gamepad a versus input device names, or -1 when that pad is
## not a gamepad or not connected.
func _joypad_for(device: String) -> int:
	var slot := DaiDaiPlayer.pad_slot(device)
	var pads: Array = connected_joypads.call()
	return int(pads[slot]) if slot >= 0 and slot < pads.size() else -1


func _input_available(device: String) -> bool:
	return DaiDaiPlayer.pad_slot(device) < 0 or _joypad_for(device) >= 0


func _input_holder(device: String) -> DaiDaiPlayer:
	if not versus:
		return null
	for player in players:
		if player.input_device == device:
			return player
	return null


func _refresh_input_prompt() -> void:
	if versus and paused and not has_started and not game_over:
		_show_message(_start_prompt())
	_refresh_ui()


func _on_joy_connection_changed(_device: int, _connected: bool) -> void:
	if versus and (paused or game_over):
		_refresh_input_prompt()


func toggle_mute() -> void:
	audio.toggle_muted()
	_refresh_ui()


func show_leaderboard() -> void:
	if not paused and not game_over:
		return
	online_services.show_leaderboard()


func show_play_achievements() -> void:
	if not paused and not game_over:
		return
	online_services.show_achievements()


func cycle_language() -> void:
	if not paused or game_over:
		_show_effect(_t("hint.langPauseFirst"))
		return
	hud.toggle_language_menu()


func set_language(locale: String) -> void:
	if not paused or game_over:
		_show_effect(_t("hint.langPauseFirst"))
		return
	hud.set_locale(locale)
	_update_daily_banner()
	_show_message(_start_prompt() if not has_started else _t("paused"))
	_refresh_ui()


func _input(event: InputEvent) -> void:
	if event.device == InputEvent.DEVICE_ID_EMULATION:
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if not event.pressed:
			mouse_steering = false
	elif event is InputEventMouseMotion and mouse_steering:
		mouse_steering = event.button_mask & MOUSE_BUTTON_MASK_LEFT != 0
		mouse_target = event.position


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		var key_event := event as InputEventKey
		var token := _key_token(key_event)
		if not token.is_empty():
			_capture_easter_eggs(token)
		# Web builds report Shift+1 as "!", so debug digits match the physical key.
		var debug_key := (
			key_event.physical_keycode
			if key_event.physical_keycode != KEY_NONE
			else key_event.keycode
		)
		if _try_debug_cheat(debug_key, key_event.shift_pressed):
			get_viewport().set_input_as_handled()
			return
		# Enter on a pause during an upgrade pick must not throw the run away.
		if (
			key_event.keycode == KEY_ENTER
			and (paused or game_over)
			and (game_over or not upgrades.is_choosing())
		):
			reset_game(true)
			get_viewport().set_input_as_handled()
			return
		if key_event.keycode == KEY_TAB:
			if paused or game_over:
				toggle_versus()
			get_viewport().set_input_as_handled()
			return
		if key_event.keycode in [KEY_F1, KEY_F2] and versus:
			cycle_input_device(0 if key_event.keycode == KEY_F1 else 1)
			get_viewport().set_input_as_handled()
			return
		if key_event.keycode == KEY_R and paused and not game_over:
			toggle_recipe_book()
			get_viewport().set_input_as_handled()
			return
		if key_event.keycode == KEY_M and can_change_mode():
			cycle_mode()
			get_viewport().set_input_as_handled()
			return
		if key_event.keycode == KEY_SPACE:
			if not game_over:
				toggle_pause()
			get_viewport().set_input_as_handled()
			return
		if _is_direction_key(key_event.keycode):
			var key_device := (
				DaiDaiPlayer.INPUT_WASD
				if key_event.keycode in [KEY_W, KEY_A, KEY_S, KEY_D]
				else DaiDaiPlayer.INPUT_ARROWS
			)
			if (
				paused and not game_over and not has_started
				and (not versus or _input_holder(key_device) != null)
			):
				set_paused(false)
				_play_audio("start")
			get_viewport().set_input_as_handled()
	elif event is InputEventJoypadButton and event.pressed:
		var button := event as InputEventJoypadButton
		match button.button_index:
			JOY_BUTTON_A, JOY_BUTTON_START:
				if game_over:
					reset_game(true)
				else:
					_toggle_pause_from_gamepad()
			JOY_BUTTON_B:
				if game_over or (paused and not upgrades.is_choosing()):
					reset_game(true)
			# Select/View picks 1P or 2P from the menus, like classic consoles;
			# LB, RB, L3 and R3 belong to difficulty, recipes, daily and achievements.
			JOY_BUTTON_BACK:
				if paused or game_over:
					toggle_versus()
			JOY_BUTTON_X:
				toggle_mute()
			JOY_BUTTON_Y:
				cycle_language()
			# Versus has no difficulty, so LB claims the pressing gamepad instead
			# (in the daily challenge, MetaUI uses LB for the ghost toggle).
			JOY_BUTTON_LEFT_SHOULDER:
				if versus:
					claim_gamepad(button.device)
				elif can_change_mode():
					cycle_mode()
			JOY_BUTTON_LEFT_STICK:
				toggle_daily_mode()
			JOY_BUTTON_RIGHT_SHOULDER:
				toggle_recipe_book()
	elif event is InputEventMouseButton:
		if (
			event.device != InputEvent.DEVICE_ID_EMULATION
			and event.button_index == MOUSE_BUTTON_LEFT
			and event.pressed
			and not game_over
			and (not versus or _input_holder(DaiDaiPlayer.INPUT_MOUSE) != null)
			and not (paused and has_started)
		):
			mouse_steering = true
			mouse_target = event.position
			if paused and not has_started:
				set_paused(false)
				_play_audio("start")
			_poll_direction()
	elif event is InputEventScreenTouch:
		var touch := event as InputEventScreenTouch
		if touch.pressed:
			touch_start = touch.position
			touch_tracking = true
			touch_moved = false
		elif touch_tracking:
			if not touch_moved and paused and not game_over and not has_started:
				set_paused(false)
				_play_audio("start")
			touch_tracking = false
	elif event is InputEventScreenDrag and touch_tracking:
		var drag := event as InputEventScreenDrag
		var delta := drag.position - touch_start
		if delta.length() >= SWIPE_THRESHOLD:
			touch_moved = true
			_steer(DaiDaiRules.classify_delta(delta))
			touch_start = drag.position


func _toggle_pause_from_gamepad() -> void:
	var starting_initial_run := paused and not has_started
	toggle_pause()
	if starting_initial_run and not paused:
		_play_audio("start")


func _poll_direction() -> void:
	if not versus:
		var direction := Input.get_vector(
			"snake_left", "snake_right", "snake_up", "snake_down", STICK_DEADZONE,
		)
		if not direction.is_zero_approx():
			_steer(direction)
		elif mouse_steering:
			_steer_toward_mouse(player_one)
		return
	# Versus: each player steers only with the input device they picked.
	for player in players:
		var next := _device_vector(player.input_device)
		if not next.is_zero_approx():
			_steer(next, player)
		elif mouse_steering and player.input_device == DaiDaiPlayer.INPUT_MOUSE:
			_steer_toward_mouse(player)


func _device_vector(device: String) -> Vector2:
	match device:
		# The p1_/p2_ actions hold the WASD and arrow-key bindings.
		DaiDaiPlayer.INPUT_WASD:
			return Input.get_vector("p1_left", "p1_right", "p1_up", "p1_down", STICK_DEADZONE)
		DaiDaiPlayer.INPUT_ARROWS:
			return Input.get_vector("p2_left", "p2_right", "p2_up", "p2_down", STICK_DEADZONE)
		DaiDaiPlayer.INPUT_PAD1, DaiDaiPlayer.INPUT_PAD2:
			var pad := _joypad_for(device)
			if pad >= 0:
				return _gamepad_vector(pad)
	return Vector2.ZERO


func _gamepad_vector(device: int) -> Vector2:
	var stick := Vector2(
		Input.get_joy_axis(device, JOY_AXIS_LEFT_X),
		Input.get_joy_axis(device, JOY_AXIS_LEFT_Y),
	)
	if stick.length() >= STICK_DEADZONE:
		return stick
	return Vector2(
		float(Input.is_joy_button_pressed(device, JOY_BUTTON_DPAD_RIGHT))
		- float(Input.is_joy_button_pressed(device, JOY_BUTTON_DPAD_LEFT)),
		float(Input.is_joy_button_pressed(device, JOY_BUTTON_DPAD_DOWN))
		- float(Input.is_joy_button_pressed(device, JOY_BUTTON_DPAD_UP)),
	)


func _steer_toward_mouse(player: DaiDaiPlayer) -> void:
	if game_over or (paused and has_started):
		return
	var camera := $Camera3D as Camera3D
	var head := player.snake.head_node.global_position
	var target = Plane(Vector3.UP, head.y).intersects_ray(
		camera.project_ray_origin(mouse_target),
		camera.project_ray_normal(mouse_target),
	)
	if target == null:
		return
	var delta := Vector2(target.x - head.x, target.z - head.z)
	if delta.length() > DaiDaiSnake.HEAD_RADIUS * 0.5:
		_steer(delta, player)


func _steer(next: Vector2, player: DaiDaiPlayer = null) -> void:
	if next.is_zero_approx() or meta_ui.is_wall_open() or upgrades.is_choosing():
		return
	if player == null:
		player = player_one
	if paused and not game_over and not has_started:
		set_paused(false)
		_play_audio("start")
	next = hazards.steer(player, next)
	if (
		not paused
		and not game_over
		and player.alive
		and not DaiDaiRules.is_opposite(player.snake.direction, next)
	):
		var worm := player.snake
		var next_head := DaiDaiRules.wrap_position(worm.cells[0] + next.normalized(), cols, rows)
		if worm.cells.size() > 1 and DaiDaiRules.movement_hits(
			worm.cells[0], next_head, worm.cells[1],
			DaiDaiSnake.HEAD_RADIUS + DaiDaiSnake.BODY_RADIUS, cols, rows,
		):
			return
		worm.next_direction = next.normalized()


func _capture_easter_eggs(token: String) -> void:
	var lower := token.to_lower()
	konami_buffer.append(lower)
	if konami_buffer.size() > KONAMI.size():
		konami_buffer.pop_front()
	if konami_buffer == KONAMI:
		konami_buffer.clear()
		activate_god_mode()
	if token.begins_with("Arrow"):
		heart_buffer.append(token)
		if heart_buffer.size() > HEART.size():
			heart_buffer.pop_front()
		if heart_buffer == HEART:
			heart_buffer.clear()
			activate_tribute()
	if token.length() == 1 and token.to_lower() >= "a" and token.to_lower() <= "z":
		typed_buffer = (typed_buffer + token.to_lower()).right(6)
		if typed_buffer == "daidai":
			typed_buffer = ""
			spawn_meteor_shower()


func _try_debug_cheat(keycode: Key, shift: bool = false) -> bool:
	if (not OS.is_debug_build() and not OS.has_feature("preview")) or game_over:
		return false
	if shift:
		match keycode:
			KEY_1:
				creatures.spawn_fish()
			KEY_2:
				creatures.spawn_dragonfly()
			KEY_3:
				creatures.spawn_frog()
			KEY_4:
				creatures.spawn_turtle()
			KEY_5:
				# Like the pond creatures, the catfish only swims in single-player.
				if versus:
					return false
				catfish.spawn()
			KEY_6:
				hazards.spawn_anywhere(DaiDaiHazards.Kind.POISON)
			KEY_7:
				hazards.spawn_anywhere(DaiDaiHazards.Kind.ICE)
			KEY_8:
				hazards.spawn_anywhere(DaiDaiHazards.Kind.BOMB)
			KEY_9:
				hazards.spawn_anywhere(DaiDaiHazards.Kind.REVERSE)
			_:
				return false
		return true
	match keycode:
		KEY_1:
			trigger_magic(0)
		KEY_2:
			trigger_magic(1)
		KEY_3:
			if shed_skin.is_empty():
				for _i in range(5):
					var cell := _find_free_cell(30)
					if cell.x >= 0:
						shed_skin.append(
							{
								"x": cell.x,
								"y": cell.y,
								"life": SHED_VISUAL_LIFE,
								"owner": 1 if versus else 0,
							},
						)
			trigger_magic(2)
		KEY_4:
			trigger_magic(3)
		KEY_5:
			trigger_magic(4)
		KEY_6:
			growth_pending += 1
			_show_effect(_t("fx.lenPlus"))
		KEY_7:
			trigger_sequence_combo({"kind": "rainbow", "colors": []}, 0, false)
		KEY_8:
			trigger_sequence_combo({"kind": "duet", "colors": [0, 1]}, 0, false)
		KEY_9:
			trigger_sequence_combo({"kind": "mix", "colors": [0, 4]}, 0, false)
		_:
			return false
	return true


func _start_heavy_rain(waves: int = 5, player: DaiDaiPlayer = null) -> void:
	if player == null:
		player = player_one
	player.rain_generation += 1
	var generation := player.rain_generation
	player.is_raining = true
	rain_waves_remaining = waves
	effects.start_heavy_rain()
	_rain_bean_waves(player.index, generation, waves)


func _rain_bean_waves(player_index: int, generation: int, waves: int = 5) -> void:
	if gameplay_timed:
		for wave in range(waves):
			_schedule_gameplay_call(
				0.5 * (wave + 1), _spawn_rain_wave.bind(player_index, generation),
			)
		_schedule_gameplay_call(0.5 * waves + 1.0, _end_rain.bind(player_index, generation))
		return
	for _wave in range(waves):
		await get_tree().create_timer(0.5).timeout
		if generation != _player_at(player_index).rain_generation:
			return
		_spawn_rain_wave(player_index, generation)
	await get_tree().create_timer(1.0).timeout
	_end_rain(player_index, generation)


func _player_at(index: int) -> DaiDaiPlayer:
	return player_two if index == 1 else player_one


func _spawn_rain_wave(player_index: int, generation: int) -> void:
	if generation != _player_at(player_index).rain_generation:
		return
	rain_waves_remaining -= 1
	for _i in range(3):
		var cell := _find_free_cell(50)
		if cell.x >= 0:
			_spawn_falling_bean(cell, rng.randi_range(0, DaiDaiRules.COLORS.size() - 1))


func _end_rain(player_index: int, generation: int) -> void:
	var player := _player_at(player_index)
	if generation == player.rain_generation:
		player.is_raining = false


func _spawn_projectile(player: DaiDaiPlayer, life: int = 120) -> void:
	var worm := player.snake
	if worm.cells.is_empty():
		return
	var node := effects.create_projectile(worm.cell_to_world(worm.cells[0]))
	golden_projectiles.append(
		{
			"x": float(worm.cells[0].x),
			"z": float(worm.cells[0].y),
			"dx": worm.direction.x * 0.4,
			"dz": worm.direction.y * 0.4,
			"life": life,
			"node": node,
			"owner": player.index,
		},
	)


func _update_projectiles() -> void:
	var entities_changed := false
	for i in range(golden_projectiles.size() - 1, -1, -1):
		var projectile := golden_projectiles[i]
		projectile["x"] = float(projectile["x"]) + float(projectile["dx"])
		projectile["z"] = float(projectile["z"]) + float(projectile["dz"])
		projectile["life"] = int(projectile["life"]) - 1
		var node := projectile["node"] as Node3D
		if node != null:
			node.position = Vector3(float(projectile["x"]), 0.5, float(projectile["z"]))
			node.rotation.y += 0.2
		for j in range(bean_spawner.beans.size() - 1, -1, -1):
			var bean := bean_spawner.beans[j]
			if _projectile_hits(projectile, Vector2(bean["x"], bean["y"])):
				var hit := bean_spawner.remove_at(j)
				var gold := {"x": hit["x"], "y": hit["y"], "life": GOLD_LIFE}
				if hit.has("fish_bumped"):
					gold["fish_bumped"] = true
				gold_beans.append(gold)
				entities_changed = true
				_count_laser_hit(projectile)
				if hit.has("catfish_row"):
					gold["catfish_row"] = true
				else:
					bean_spawner.spawn_bean()
				_spawn_particles(Vector2(hit["x"], hit["y"]), Color.GOLD, 8)
				_play_audio("gold")
		for j in range(shed_skin.size() - 1, -1, -1):
			if _projectile_hits(
				projectile,
				Vector2(shed_skin[j]["x"], shed_skin[j]["y"]),
			):
				var hit := shed_skin[j]
				shed_skin.remove_at(j)
				gold_beans.append({"x": hit["x"], "y": hit["y"], "life": GOLD_LIFE})
				entities_changed = true
				_count_laser_hit(projectile)
				_spawn_particles(Vector2(hit["x"], hit["y"]), Color.GOLD, 10)
				_play_audio("gold")
		# A laser that strikes the catfish king is spent on it.
		if catfish.take_laser_hit(Vector2(float(projectile["x"]), float(projectile["z"]))):
			_count_laser_hit(projectile)
			entities_changed = true
			if node != null:
				node.queue_free()
			golden_projectiles.remove_at(i)
			continue
		if _projectile_cuts_opponent(projectile):
			entities_changed = true
			if node != null:
				node.queue_free()
			golden_projectiles.remove_at(i)
			continue
		if (
			int(projectile["life"]) <= 0
			or float(projectile["x"]) < -2.0
			or float(projectile["x"]) > cols + 2.0
			or float(projectile["z"]) < -2.0
			or float(projectile["z"]) > rows + 2.0
		):
			if node != null:
				node.queue_free()
			golden_projectiles.remove_at(i)
	if entities_changed:
		_sync_effect_entities()


func _projectile_hits(projectile: Dictionary, cell: Vector2) -> bool:
	var dx := float(projectile["x"]) - cell.x
	var dz := float(projectile["z"]) - cell.y
	return dx * dx + dz * dz < 0.64


## Versus laser: hitting the opponent cuts its body at the hit point (never
## below three segments) and turns the severed part into gold beans.
func _projectile_cuts_opponent(projectile: Dictionary) -> bool:
	if not versus or game_over:
		return false
	var shooter := players[int(projectile.get("owner", 0))]
	var target := _opponent(shooter)
	if target == null or not target.alive:
		return false
	var worm := target.snake
	var cut_index := -1
	for j in range(worm.cells.size()):
		if _projectile_hits(projectile, worm.cells[j]):
			cut_index = maxi(3, j)
			break
	if cut_index < 0 or cut_index >= worm.cells.size():
		return false
	var severed := worm.cells.slice(cut_index)
	worm.cells.resize(cut_index)
	worm.trim_colors(cut_index - 1)
	for cell in severed:
		gold_beans.append({"x": cell.x, "y": cell.y, "life": GOLD_LIFE})
		_spawn_particles(cell, Color.GOLD, 4)
	worm.sync_visuals()
	_play_audio("gold")
	_show_player_effect(shooter, _t("fx.cut", {"player": target.display_name()}))
	_refresh_ui()
	return true


func _count_laser_hit(projectile: Dictionary) -> void:
	projectile["hits"] = int(projectile.get("hits", 0)) + 1
	achievements.record_laser_hits(int(projectile["hits"]))
	missions.record("laser")


func _sync_effect_entities() -> void:
	effects.sync_entities(shed_skin, gold_beans, mushrooms)


func _update_gaze() -> void:
	if bean_spawner.beans.is_empty():
		return
	for player in players:
		var worm := player.snake
		if worm.cells.is_empty():
			continue
		var head := worm.cells[0]
		var nearest := head
		var best_distance := INF
		for bean in bean_spawner.beans:
			var cell := Vector2(bean["x"], bean["y"])
			var distance := (cell - head).length_squared()
			if distance < best_distance:
				best_distance = distance
				nearest = cell
		worm.look_at_cell(nearest)


func _end_boost(player: DaiDaiPlayer) -> void:
	player.boost_active = false
	player.boost_multiplier = 1
	player.boost_deadline_ms = 0.0
	player.speed_ms = player.base_speed_ms
	_play_audio("speed_end")
	_show_player_effect(player, _t("fx.boostEnd"))


func _lose_life(at: Vector2) -> void:
	invincible_until_ms = game_clock_ms + HIT_INVINCIBLE_MS
	combo_color = -1
	combo_count = 0
	_play_audio("hit")
	_spawn_particles(at, Color(1.0, 0.27, 0.4), 15)
	if is_timed():
		_show_effect(_t("fx.timeHit", {"sec": int(DaiDaiTimedMode.HIT_PENALTY_MS / 1000.0)}))
	elif has_unlimited_lives():
		_show_effect(_t("fx.daidaiHit"))
	else:
		_show_effect(_t("fx.hit", {"lives": lives}))


## A bomb blast hits worm heads like a crash: one life in single-player (none in
## Daidai mode, time in Time Attack), the round in versus. God mode, hit
## invincibility and the hard shell shrug it off.
func hit_by_hazard(victims: Array[DaiDaiPlayer], at: Vector2) -> void:
	if victims.is_empty() or game_over or god_mode or is_invincible():
		return
	if _shell_blocks_hit(at):
		return
	if is_timed():
		timed_mode.apply_hit_penalty(game_clock_ms)
	elif not versus and not has_unlimited_lives():
		lives -= 1
	if versus or lives <= 0 or timed_mode.is_over(game_clock_ms):
		if daily != null:
			# Blasts strike between movement ticks; the ghost dies at this moment, in this pose.
			wave_death_ms = _ghost_clock_ms()
			var frame_left_ms := maxf(0.0, frame_end_clock_ms - wave_death_ms)
			snake.interpolate_visuals(
				(player_one.accumulator_ms - frame_left_ms) / player_one.speed_ms,
			)
		_kill_players(victims)
		return
	_lose_life(at)
	_refresh_ui()


## Daily challenges always use DAILY_LIVES so scores stay comparable across modes;
## Time Attack charges time instead of lives.
func has_unlimited_lives() -> bool:
	return mode == MODE_DAIDAI and daily == null and not is_timed()


func is_timed() -> bool:
	return timed_mode != null and timed_mode.active


## Difficulty modes (lives, 1UP mushrooms, per-mode records) are classic single-player only.
func can_change_mode() -> bool:
	return (paused or game_over) and daily == null and not versus and not is_timed()


func cycle_mode() -> void:
	if versus or daily != null or is_timed():
		return
	if not can_change_mode():
		_show_effect(_t("hint.modeLocked"))
		return
	set_mode(MODES[(MODES.find(mode) + 1) % MODES.size()])


func set_mode(value: String) -> void:
	if not MODES.has(value):
		return
	_record_hi_score()
	score = 0
	mode = value
	_save_setting("mode", mode)
	reset_game(false)
	_show_effect(_t("mode." + mode))


func spawn_mushroom() -> bool:
	if versus or mode != MODE_NORMAL or daily != null or is_timed() or not mushrooms.is_empty():
		return false
	var cell := _find_free_cell(50)
	if cell.x < 0:
		return false
	mushrooms.append({"x": float(cell.x), "y": float(cell.y), "life": MUSHROOM_LIFE})
	_play_audio("plop")
	_spawn_particles(Vector2(cell), Color(0.9, 0.15, 0.15), 10)
	_show_effect(_t("fx.mushroom"))
	_sync_effect_entities()
	return true


func _collect_mushroom(at: Vector2) -> void:
	_play_audio("oneup")
	_spawn_particles(at, Color(0.3, 1.0, 0.4), 18)
	achievements.record_event("oneup")
	if lives < MAX_LIVES:
		lives += 1
		_show_effect(_t("fx.oneup", {"lives": lives}))
	else:
		score += MUSHROOM_FULL_LIVES_SCORE
		_show_effect("🍄 +%d" % MUSHROOM_FULL_LIVES_SCORE)


## Time Attack: spawns due clock beans, ticks the low-time warning and ends the
## run when the countdown reaches zero.
func _update_timed() -> void:
	if timed_mode.is_over(game_clock_ms):
		_finish_game()
		return
	if timed_mode.update_schedule(game_clock_ms):
		var cell := _find_free_cell(50)
		if cell.x < 0:
			timed_mode.retry_spawn(game_clock_ms)
		else:
			timed_mode.place_clock(Vector2(cell), game_clock_ms)
			_play_audio("plop")
			_spawn_particles(Vector2(cell), Color(0.25, 0.85, 1.0), 10)
			_show_effect(_t("fx.clockBean", {"sec": _clock_bonus_seconds()}))
	var first_warning := timed_mode.last_warning_second < 0
	if timed_mode.take_warning_tick(game_clock_ms):
		_play_audio("time_tick")
		hud.pulse_timer()
		if first_warning:
			_show_effect(_t("fx.timeLow", {"sec": timed_mode.seconds_left(game_clock_ms)}))


func _collect_clock(at: Vector2) -> void:
	timed_mode.add_clock_time()
	achievements.record_clock_bean(timed_mode.clocks_eaten)
	_play_audio("clock")
	_spawn_particles(at, Color(0.25, 0.85, 1.0), 14)
	_show_effect(_t("fx.clock", {"sec": _clock_bonus_seconds()}))


func _clock_bonus_seconds() -> int:
	return int(DaiDaiTimedMode.CLOCK_BONUS_MS / 1000.0)


## The catfish king is single-player and needs orange beans to be beaten, so it
## skips versus and daily days without orange. Daily runs always use normal
## difficulty and their own seeded streams so scores stay comparable.
func _configure_catfish() -> void:
	catfish.enabled = (
		catfish_enabled
		and not versus
		and bean_spawner.allowed_color(DaiDaiCatfishBoss.ORANGE) == DaiDaiCatfishBoss.ORANGE
	)
	if daily != null:
		catfish.configure(MODE_NORMAL, daily.seed_for("catfish"), daily.seed_for("catfish_schedule"))
	else:
		catfish.configure(mode)


## A telegraphed catfish wave costs a life (Time Attack: time) when the worm's
## head is inside it.
func _on_catfish_wave_crashed(center: Vector2, radius: float) -> void:
	if game_over or paused or versus or god_mode or is_invincible() or snake.cells.is_empty():
		return
	var head := snake.cells[0]
	if DaiDaiRules.wrapped_delta(center, head, cols, rows).length() > radius:
		return
	if _shell_blocks_hit(head):
		return
	if is_timed():
		timed_mode.apply_hit_penalty(game_clock_ms)
	elif not has_unlimited_lives():
		lives -= 1
	if lives <= 0 or timed_mode.is_over(game_clock_ms):
		# Waves strike between movement ticks; the ghost dies at this moment.
		wave_death_ms = maxf(_ghost_clock_ms(), frame_end_clock_ms)
		if daily != null:
			# Draw the worm at that same moment, so its replay dies in the same pose.
			snake.interpolate_visuals(player_one.accumulator_ms / player_one.speed_ms)
		_kill_players([player_one])
		return
	_lose_life(head)
	_refresh_ui()


func _on_catfish_defeated(_cell: Vector2, gold_cells: Array[Vector2]) -> void:
	var placed := 0
	for gold_cell in gold_cells:
		if placed >= DaiDaiCatfishBoss.GOLD_PILE:
			break
		if _is_occupied(gold_cell):
			continue
		gold_beans.append({"x": gold_cell.x, "y": gold_cell.y, "life": GOLD_LIFE})
		placed += 1
	achievements.record_catfish_defeat()
	_sync_effect_entities()
	_refresh_ui()


func _finish_game() -> void:
	game_over = true
	snake.hide_wrap_mirrors()
	snake.set_visual_state(boost_active, god_mode, true)
	_play_audio("heartbeat_stop")
	_play_audio("time_up" if timed_mode.is_over(game_clock_ms) else "die")
	if daily != null:
		_finish_daily_run()
		achievements.flush()
		_refresh_ui()
		return
	# hi_score may already hold this run's score if it was recorded on pause.
	var is_new := score > run_start_hi_score and score >= hi_score
	_record_hi_score()
	if counts_for_leaderboard():
		online_services.submit_score(score)
	if is_timed():
		_finish_timed_run(is_new)
	else:
		_show_message(
			_t("over.new", {"score": score})
			if is_new
			else _t("over.normal", {"score": score, "hi": hi_score})
		)
	achievements.flush()
	_refresh_ui()


func _finish_timed_run(is_new: bool) -> void:
	var rank := DaiDaiTimedMode.rank_for(score)
	achievements.record_timed_finished(rank)
	var params := {"score": score, "rank": rank, "hi": hi_score}
	meta_ui.set_share_text(_t("timed.share", params).strip_edges())
	_show_message(_t("over.timedNew" if is_new else "over.timed", params))


## Ends a versus round: the surviving worm takes the round; if both died it is
## a draw. First to VERSUS_ROUNDS_TO_WIN round wins takes the match.
func _finish_round() -> void:
	game_over = true
	for player in players:
		player.snake.hide_wrap_mirrors()
		player.snake.set_visual_state(player.boost_active, god_mode, not player.alive)
	_play_audio("heartbeat_stop")
	_play_audio("die")
	var survivors := players.filter(func(player: DaiDaiPlayer) -> bool: return player.alive)
	var winner: DaiDaiPlayer = survivors[0] if survivors.size() == 1 else null
	if winner != null:
		round_wins[winner.index] += 1
	match_over = round_wins.max() >= VERSUS_ROUNDS_TO_WIN
	var params := {
		"player": winner.display_name() if winner != null else "",
		"round": round_number,
		"p1": round_wins[0],
		"p2": round_wins[1],
	}
	if match_over:
		_show_message(_t("versus.matchWin", params))
	elif winner != null:
		_show_message(_t("versus.roundWin", params))
	else:
		_show_message(_t("versus.roundDraw", params))
	_refresh_ui()


func _compute_grid() -> void:
	var size := get_viewport().get_visible_rect().size
	var short_side := MOBILE_SHORT_SIDE if _is_mobile_view(size) else DESKTOP_SHORT_SIDE
	var available_height := maxf(200.0, size.y - _reserved_top(size))
	var aspect := maxf(1.0, size.x) / available_height
	if aspect >= 1.0:
		rows = int(round(short_side / CAMERA_DEPTH_PROJECTION))
		cols = maxi(short_side, int(round(short_side * aspect)))
	else:
		cols = short_side
		rows = maxi(short_side, int(round(short_side / (aspect * CAMERA_DEPTH_PROJECTION))))
	cols = mini(cols, 120)
	rows = mini(rows, 120)


func _fit_camera() -> void:
	var camera := $Camera3D as Camera3D
	var size := get_viewport().get_visible_rect().size
	var aspect := maxf(0.01, size.x / maxf(1.0, size.y - _reserved_top(size)))
	var center := Vector3((cols - 1) / 2.0, 0.35, (rows - 1) / 2.0)
	var view_direction := CAMERA_VIEW_DIRECTION.normalized()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.keep_aspect = Camera3D.KEEP_HEIGHT
	camera.position = center + view_direction * 80.0
	camera.look_at(center, Vector3.UP)

	var inverse_basis := camera.global_transform.basis.inverse()
	var min_view := Vector2(INF, INF)
	var max_view := Vector2(-INF, -INF)
	for world_y in [-0.4, 1.8]:
		for world_x in [-0.75, cols - 0.25]:
			for world_z in [-0.75, rows - 0.25]:
				var local := inverse_basis * (Vector3(world_x, world_y, world_z) - center)
				min_view.x = minf(min_view.x, local.x)
				min_view.y = minf(min_view.y, local.y)
				max_view.x = maxf(max_view.x, local.x)
				max_view.y = maxf(max_view.y, local.y)
	var required_width := max_view.x - min_view.x + 0.6
	var required_height := max_view.y - min_view.y + 0.6
	camera.size = maxf(required_height, required_width / aspect) * 1.01
	effects.configure_environment(cols, rows, camera.size)


func _reserved_top(size: Vector2) -> float:
	var base := MOBILE_RESERVED_TOP if _is_mobile_view(size) else DESKTOP_RESERVED_TOP
	return base * viewport_pixel_scale


func _is_mobile_view(size: Vector2) -> bool:
	return (
		OS.has_feature("mobile")
		or _has_touch_controls()
		or size.x <= MOBILE_WIDTH * viewport_pixel_scale
	)


func _has_touch_controls() -> bool:
	return DaiDaiWebQuality.has_coarse_pointer()


## Two players need a keyboard/gamepad platform and room for two worms, so small
## (phone-sized) screens are single-player only.
func versus_available() -> bool:
	if not DaiDaiPlayer.versus_supported():
		return false
	var size := (
		screen_size_override
		if screen_size_override != Vector2.ZERO
		else get_viewport().get_visible_rect().size
	)
	return not (
		_is_mobile_view(size) or size.y < VERSUS_MIN_HEIGHT * viewport_pixel_scale
	)


func _is_occupied(cell: Vector2) -> bool:
	return bean_spawner.has_cell(cell) or _is_occupied_except_beans(cell)


func _is_occupied_except_beans(cell: Vector2) -> bool:
	for player in players:
		if player.snake.has_cell(cell):
			return true
	return (
		_array_has_cell(shed_skin, cell)
		or _array_has_cell(gold_beans, cell)
		or _array_has_cell(mushrooms, cell)
		or timed_mode.has_cell(cell)
		or creatures.reserves_cell(cell)
		or (catfish != null and catfish.reserves_cell(cell))
		or hazards.has_cell(cell)
	)


func _array_has_cell(items: Array[Dictionary], cell: Vector2) -> bool:
	return _find_cell(items, cell) >= 0


func _find_cell(items: Array[Dictionary], cell: Vector2) -> int:
	return _find_on_path(items, cell, cell, DaiDaiRules.PICKUP_RADIUS)


func _find_on_path(
	items: Array[Dictionary], from: Vector2, to: Vector2, radius: float,
) -> int:
	for i in range(items.size()):
		var target := Vector2(items[i]["x"], items[i]["y"])
		if DaiDaiRules.movement_hits(from, to, target, radius, cols, rows):
			return i
	return -1


func _find_free_cell(max_attempts: int) -> Vector2i:
	for _i in range(max_attempts):
		var cell := Vector2i(rng.randi_range(0, cols - 1), rng.randi_range(0, rows - 1))
		if not _is_occupied(cell):
			return cell
	return Vector2i(-1, -1)


func _spawn_particles(cell: Vector2, color: Color, count: int) -> void:
	effects.spawn_particles(snake.cell_to_world(cell), color, count)


func _spawn_falling_bean(cell: Vector2, color_index: int) -> void:
	effects.spawn_falling_bean(
		cell, bean_spawner.allowed_color(color_index), fall_rng if seeded_run else null,
	)


func _spawn_delayed_falling_bean(delay: float) -> void:
	if gameplay_timed:
		_schedule_gameplay_call(delay, _spawn_random_falling_bean)
		return
	var generation := resize_generation
	await get_tree().create_timer(delay).timeout
	if generation != resize_generation:
		return
	_spawn_random_falling_bean()


func _spawn_random_falling_bean() -> void:
	var cell := Vector2i(rng.randi_range(0, cols - 1), rng.randi_range(0, rows - 1))
	_spawn_falling_bean(cell, rng.randi_range(0, DaiDaiRules.COLORS.size() - 1))


func _schedule_gameplay_call(delay: float, callback: Callable) -> void:
	gameplay_delayed_calls.append({"due_ms": game_clock_ms + delay * 1000.0, "callback": callback})


func _run_due_gameplay_calls() -> void:
	var i := 0
	while i < gameplay_delayed_calls.size():
		var entry := gameplay_delayed_calls[i]
		if game_clock_ms < float(entry["due_ms"]):
			i += 1
			continue
		gameplay_delayed_calls.remove_at(i)
		(entry["callback"] as Callable).call()


func _on_falling_bean_landed(cell: Vector2, color_index: int) -> void:
	var sky_index := sky_drop_cells.find(cell)
	if sky_index >= 0:
		sky_drop_cells.remove_at(sky_index)
	if _is_occupied(cell):
		bean_spawner.spawn_bean()
	else:
		bean_spawner.add_bean(cell, color_index, false)
		if sky_index >= 0:
			bean_spawner.beans.back()["sky_landed_ms"] = game_clock_ms


func _on_bean_landed(cell: Vector2) -> void:
	_play_audio("plop")
	effects.spawn_ripple(snake.cell_to_world(cell))


func _update_sky_drop() -> void:
	# Daily runs use the game clock and a date-seeded stream so drops are shared.
	var drop_rng := sky_rng if seeded_run else rng
	var now := game_clock_ms if seeded_run else float(Time.get_ticks_msec())
	if now < next_sky_drop_ms:
		return
	next_sky_drop_ms = now + drop_rng.randf_range(60000.0, 90000.0)
	# Draw every slot's color up front so occupancy never shifts the schedule stream.
	var colors: Array[int] = []
	for _i in range(drop_rng.randi_range(0, 3)):
		colors.append(drop_rng.randi_range(0, DaiDaiRules.COLORS.size() - 1))
	for i in range(colors.size()):
		var cell := _find_free_cell(30)
		if cell.x >= 0:
			_spawn_delayed_specific_bean(cell, colors[i], i * 0.18)


func _spawn_delayed_specific_bean(cell: Vector2i, color_index: int, delay: float) -> void:
	var generation := resize_generation
	sky_drop_cells.append(Vector2(cell))
	if gameplay_timed:
		_schedule_gameplay_call(delay, _spawn_falling_bean.bind(Vector2(cell), color_index))
		return
	await get_tree().create_timer(delay).timeout
	if generation != resize_generation:
		return
	_spawn_falling_bean(cell, color_index)


func _key_token(event: InputEventKey) -> String:
	match event.keycode:
		KEY_UP:
			return "ArrowUp"
		KEY_DOWN:
			return "ArrowDown"
		KEY_LEFT:
			return "ArrowLeft"
		KEY_RIGHT:
			return "ArrowRight"
	if event.unicode > 0:
		return char(event.unicode)
	return ""


func _is_direction_key(keycode: Key) -> bool:
	return keycode in [KEY_UP, KEY_DOWN, KEY_LEFT, KEY_RIGHT, KEY_W, KEY_A, KEY_S, KEY_D]


func _start_prompt() -> String:
	if versus:
		return _t(
			"start.versus",
			{"p1": input_device_text(player_one), "p2": input_device_text(player_two)},
		)
	if not Input.get_connected_joypads().is_empty():
		return _t("start.gamepad")
	if _has_touch_controls():
		return _t("start.touch") if OS.has_feature("mobile") else _t("start.both")
	return _t("start.keyboard")


func _play_audio(name: String) -> void:
	audio.play(name)


## Device icon and label for a versus player, flagged with ⚠ when the chosen
## gamepad is not connected.
func input_device_text(player: DaiDaiPlayer) -> String:
	var text := DaiDaiPlayer.device_label(player.input_device)
	return text if _input_available(player.input_device) else text + " ⚠"


func _t(key: String, params: Dictionary = {}) -> String:
	return hud.translate(key, params)


func _show_message(text: String) -> void:
	hud.show_message(text)


func _show_effect(text: String) -> void:
	hud.show_effect(text)


func _show_player_effect(player: DaiDaiPlayer, text: String) -> void:
	_show_effect("%s · %s" % [player.display_name(), text] if versus else text)


func _refresh_ui() -> void:
	var player_states: Array[Dictionary] = []
	for player in players:
		player_states.append(
			{
				"score": player.score,
				"length": player.snake.cells.size(),
				"alive": player.alive,
				"combo_color": player.combo_color,
				"combo_count": player.combo_count,
				"color_history": player.color_history,
				"boost_active": player.boost_active,
				"boost_multiplier": player.boost_multiplier,
				"boost_remaining": maxf(0.0, player.boost_deadline_ms - game_clock_ms) / 1000.0,
				"input_text": input_device_text(player),
				"missing_pad": (
					0
					if _input_available(player.input_device)
					else DaiDaiPlayer.pad_slot(player.input_device) + 1
				),
			},
		)
	hud.update_state(
		{
			"score": score,
			"hi_score": daily_best if daily != null else hi_score,
			"elapsed_seconds": elapsed_seconds,
			"time_left": timed_mode.seconds_left(game_clock_ms) if is_timed() else -1,
			"time_warning": timed_mode.is_warning(game_clock_ms),
			"length": snake.cells.size(),
			"lives": -1 if has_unlimited_lives() else lives,
			"mode": mode,
			"mode_selectable": can_change_mode(),
			"combo_color": combo_color,
			"combo_count": combo_count,
			"color_history": color_history,
			"boost_active": boost_active,
			"boost_multiplier": boost_multiplier,
			"boost_remaining": maxf(0.0, boost_deadline_ms - game_clock_ms) / 1000.0,
			"paused": paused,
			"game_over": game_over,
			"muted": audio.is_muted(),
			"leaderboard": online_services != null and online_services.has_leaderboard(),
			"versus": versus,
			"versus_supported": versus_available(),
			"players": player_states,
			"round_wins": round_wins,
			"next_round": versus and game_over and not match_over,
		},
	)
	meta_ui.update_state(
		{
			"paused": paused,
			"game_over": game_over,
			"has_started": has_started,
			"daily_active": daily != null,
			"ghost_enabled": ghost.enabled,
			"timed_active": is_timed(),
			"versus": versus,
			"play_achievements": online_services != null and online_services.has_achievements(),
			"leaderboard": online_services != null and online_services.has_leaderboard(),
		},
	)
	_update_ghost_pace()
	# The mission panel shares the top-left corner, so it stacks below the pace line.
	var pace_bottom := meta_ui.ghost_pace_bottom()
	mission_panel.refresh(
		not versus and not meta_ui.is_wall_open(),
		paused or game_over,
		_mission_sweep_reward_text(),
		pace_bottom + 4.0 if pace_bottom > 0.0 else 0.0,
	)
	_sync_web_e2e_state()


func _sync_web_e2e_state() -> void:
	if not web_e2e_enabled:
		return
	var state := {
		"paused": paused,
		"game_over": game_over,
		"has_started": has_started,
		"elapsed_seconds": elapsed_seconds,
		"score": score,
		"versus": versus,
		"title": get_window().title,
		"quality": "reduced" if DaiDaiWebQuality.use_reduced_quality() else "desktop",
		"pause_visible": hud.pause_button.visible,
		"mute_visible": hud.mute_button.visible,
		"language_visible": hud.language_button.visible,
		"message": hud.message_label.text,
		"muted": audio.is_muted(),
	}
	var serialized := JSON.stringify(state)
	JavaScriptBridge.eval(
		"document.documentElement.dataset.daidaiState = %s" % JSON.stringify(serialized),
		true,
	)


func _hi_score_key() -> String:
	if is_timed():
		return DaiDaiTimedMode.HI_SCORE_KEY
	return "hi_score" if mode == MODE_NORMAL else "hi_score_" + mode


func _load_hi_score() -> int:
	return _load_saved_score(_hi_score_key())


func _load_saved_score(key: String) -> int:
	var config := ConfigFile.new()
	if config.load(settings_path) != OK:
		return 0
	return maxi(0, int(config.get_value("game", key, 0)))


## The single online leaderboard only ranks normal-mode solo runs; Daidai mode
## has unlimited lives and versus/daily/Time Attack/god-mode runs keep their own scoring.
func counts_for_leaderboard() -> bool:
	return mode == MODE_NORMAL and not versus and daily == null and not is_timed() and not god_mode


func _save_hi_score() -> void:
	_save_setting(_hi_score_key(), hi_score)


func _record_hi_score() -> void:
	# Versus match points and daily runs (which keep a per-day best) never feed
	# the mode high score.
	if versus or daily != null:
		return
	if score > hi_score:
		hi_score = score
		_save_hi_score()
	if counts_for_leaderboard() and score > _load_saved_score(LEADERBOARD_BEST_KEY):
		_save_setting(LEADERBOARD_BEST_KEY, score)


func _load_mode() -> String:
	var config := ConfigFile.new()
	if config.load(settings_path) != OK:
		return MODE_NORMAL
	var saved := str(config.get_value("game", "mode", MODE_NORMAL))
	return saved if MODES.has(saved) else MODE_NORMAL


func _save_setting(key: String, value: Variant, section: String = "game") -> void:
	if OS.get_environment("DAIDAI_TEST") == "1" and settings_path == DEFAULT_SETTINGS_PATH:
		return
	var config := ConfigFile.new()
	config.load(settings_path)
	config.set_value(section, key, value)
	config.save(settings_path)


func _load_recipes() -> Array[String]:
	var result: Array[String] = []
	var config := ConfigFile.new()
	if config.load(settings_path) != OK:
		return result
	for recipe_id in config.get_value("recipes", "discovered", []):
		if recipe_id is String and not result.has(recipe_id):
			result.append(recipe_id)
	return result


func _save_recipes() -> void:
	_save_setting("discovered", Array(discovered_recipes), "recipes")


func _setup_meta() -> void:
	progress = DaiDaiProgressStore.new(
		"" if OS.get_environment("DAIDAI_TEST") == "1" else DaiDaiProgressStore.DEFAULT_PATH
	)
	achievements = DaiDaiAchievements.new(progress)
	achievements.unlocked.connect(_on_achievement_unlocked)
	achievements.unlocked.connect(online_services.unlock_achievement)
	# Backfill unlocks earned before Play Games was configured or signed in.
	for definition in DaiDaiAchievements.DEFINITIONS:
		if achievements.is_unlocked(definition["id"]):
			online_services.unlock_achievement(definition["id"])
	missions = DaiDaiMissions.new()
	missions.completed.connect(_on_mission_completed)
	missions.swept.connect(_on_missions_swept)
	# Added before the meta UI so the achievements wall covers it.
	mission_panel = DaiDaiMissionPanel.new()
	hud.ui_root.add_child(mission_panel)
	mission_panel.setup(hud, missions)
	meta_ui = DaiDaiMetaUI.new()
	hud.ui_root.add_child(meta_ui)
	meta_ui.setup(hud, achievements)
	meta_ui.daily_pressed.connect(toggle_daily_mode)
	meta_ui.ghost_pressed.connect(toggle_ghost)
	meta_ui.timed_pressed.connect(toggle_timed_mode)
	meta_ui.wall_toggled.connect(func(_open: bool) -> void: _refresh_ui())
	ghost = DaiDaiGhostReplay.new()
	ghost.name = "Ghost"
	snake.add_sibling(ghost)
	ghost.setup(progress)
	meta_ui.play_achievements_pressed.connect(show_play_achievements)
	creatures.dragonfly_bonus.connect(
		func(_cell: Vector2, _bonus: int) -> void:
			achievements.record_event("dragonfly_snack")
			missions.record("dragonfly")
	)
	creatures.frog_scared.connect(
		func(_pos: Vector2) -> void:
			achievements.record_event("frog_scare")
			missions.record("frog")
	)


func toggle_daily_mode() -> void:
	# The daily challenge is single-player; 2P menus do not offer it.
	if versus or (has_started and not game_over):
		return
	set_daily_mode(daily == null)


func set_daily_mode(enabled: bool, day_key: int = 0) -> void:
	meta_ui.close_wall()
	# Settle the outgoing classic run before the mode flips, and never let a daily
	# score leak into the mode high score once daily is switched off.
	_record_hi_score()
	score = 0
	if enabled and versus:
		# The daily challenge is a single-player run; choosing it leaves 2P.
		_apply_versus(false)
	if enabled:
		timed_mode.active = false
	daily = DaiDaiDailyChallenge.new(day_key) if enabled else null
	daily_follows_today = day_key == 0
	reset_game(false)


func toggle_timed_mode() -> void:
	# Like the daily challenge, Time Attack is picked from the 1P menus only.
	if versus or (has_started and not game_over):
		return
	set_timed_mode(not is_timed())


func set_timed_mode(enabled: bool) -> void:
	meta_ui.close_wall()
	# Settle the outgoing run under its own record before the high-score key flips.
	_record_hi_score()
	score = 0
	if enabled and versus:
		_apply_versus(false)
	if enabled:
		daily = null
	timed_mode.active = enabled
	reset_game(false)


func _apply_run_rules() -> void:
	if (
		daily != null
		and daily_follows_today
		and daily.day_key != DaiDaiDailyChallenge.today_key()
	):
		# Restarting after midnight moves on to the new day's challenge.
		daily = DaiDaiDailyChallenge.new()
	start_length = DaiDaiRules.START_LENGTH
	shed_length = SHED_LENGTH
	endless_rain = false
	next_endless_rain_ms = 0.0
	sky_drop_cells.clear()
	bean_spawner.allowed_colors.clear()
	achievements.start_run()
	achievements.unlimited_lives = has_unlimited_lives()
	achievements.hard_mode = mode == MODE_HARD and daily == null and not is_timed()
	meta_ui.set_share_text("")
	creatures.schedule_scale = 1.0
	timed_mode.reset()
	if daily == null:
		if seeded_run:
			seeded_run = false
			rng.randomize()
			bean_spawner.rng.randomize()
			creatures.rng.randomize()
			creatures.schedule_seed = 0
			next_sky_drop_ms = Time.get_ticks_msec() + rng.randf_range(60000.0, 120000.0)
		_update_daily_banner()
		return
	seeded_run = true
	lives = DAILY_LIVES
	start_length = daily.start_length()
	shed_length = daily.shed_length()
	endless_rain = daily.endless_rain()
	bean_spawner.allowed_colors = daily.allowed_colors()
	rng.seed = daily.seed_for("game")
	bean_spawner.rng.seed = daily.seed_for("beans")
	sky_rng.seed = daily.seed_for("sky")
	fall_rng.seed = daily.seed_for("fall")
	# Turtles are lethal and frogs/fish move beans, so creatures must match too.
	creatures.rng.seed = daily.seed_for("creatures")
	creatures.schedule_seed = daily.seed_for("creature_schedule")
	creatures.schedule_scale = daily.creature_schedule_scale()
	next_sky_drop_ms = sky_rng.randf_range(60000.0, 120000.0)
	_update_daily_banner()


func _update_daily_banner() -> void:
	if daily == null:
		meta_ui.set_daily_info(
			_t(
				"timed.banner",
				{
					"min": int(DaiDaiTimedMode.TIME_LIMIT_MS / 60000.0),
					"bonus": _clock_bonus_seconds(),
					"penalty": int(DaiDaiTimedMode.HIT_PENALTY_MS / 1000.0),
				},
			)
			if is_timed()
			else ""
		)
		return
	var record := daily.read_record(progress)
	daily_best = int(record["best"])
	meta_ui.set_daily_info(
		_t(
			"daily.banner",
			{
				"date": daily.date_label(),
				"icon": daily.modifier_icon(),
				"modifier": _t("daily.mod.%s" % daily.modifier),
				"best": daily_best,
				"streak": int(record["streak"]),
			},
		),
	)


func _finish_daily_run() -> void:
	var ghost_score := ghost.final_score() if ghost.is_racing() else -1
	# The score and its replay are saved together, so they can never disagree.
	var result := daily.record_result(progress, score, false)
	# A tie may stand in for today's best when no valid ghost was recorded
	# (e.g. the best predates the ghost); an existing ghost is kept on ties.
	var save_ghost := bool(result["is_new_best"]) or (
		not ghost.has_ghost() and score == int(result["best"])
	)
	if wave_death_ms >= 0.0:
		# The worm was gliding into its pending tick at its current speed.
		ghost.begin_tick(player_one.speed_ms)
	ghost.finish_run(score, save_ghost, wave_death_ms)
	progress.save_section(DaiDaiDailyChallenge.SECTION)
	achievements.record_daily_finished(int(result["streak"]))
	_update_daily_banner()
	meta_ui.set_share_text(
		_t(
			"daily.share",
			{
				"date": daily.date_label(),
				"score": score,
				"magic": DaiDaiDailyChallenge.magic_emojis(achievements.run_magics),
			},
		).strip_edges(),
	)
	var message := (
		_t("over.dailyNew", {"score": score})
		if bool(result["is_new_best"])
		else _t("over.daily", {"score": score, "best": int(result["best"])})
	)
	if ghost_score >= 0 and score > ghost_score:
		achievements.record_event("ghost_beaten")
		message += "\n" + _t("ghost.beaten", {"points": score - ghost_score})
	_show_message(message)


## Shows or hides today's daily-challenge ghost (it is recorded either way).
func toggle_ghost() -> void:
	if daily == null:
		return
	ghost.set_enabled(not ghost.enabled)
	ghost.update_playback(_ghost_clock_ms(), ghost_fade_ms)
	_refresh_ui()


## The clock daily runs are recorded and replayed on: the sum of the worm's tick
## intervals. It is game_clock_ms plus the movement time that clock leaves out
## when a shed opens an upgrade pick partway through a frame.
func _ghost_clock_ms() -> float:
	return game_clock_ms + ghost_clock_lead_ms


## Refreshes the ghost pace line against the ghost at the current ghost clock.
## _process calls it after advancing the clock, since tick-time UI refreshes
## run before the clock reaches the tick.
func _update_ghost_pace() -> void:
	if daily == null or not has_started or not ghost.is_racing():
		meta_ui.set_ghost_pace("", 0)
		return
	var pace := ghost.pace_at(_ghost_clock_ms())
	var lead := score - int(pace["score"])
	meta_ui.set_ghost_pace(
		_t(
			"ghost.ended" if bool(pace["ended"]) else "ghost.pace",
			{
				"score": int(pace["score"]),
				"length": int(pace["length"]),
				"delta": "%+d" % lead,
			},
		),
		lead,
	)


## Rolls this run's missions: none in versus or Time Attack (which keeps its own
## scoring and ranks), the date-seeded set in the daily
## challenge (same for everyone that day), otherwise a fresh set per run.
## keep_unstarted keeps an untouched set the start screen is already showing
## for the same mode/daily, so starting (Enter, B, a resize) does not swap it.
func _roll_missions(keep_unstarted: bool = false) -> void:
	if versus or is_timed() or not missions_enabled:
		missions.clear()
		mission_key = ""
		return
	var key := "%s|%d" % [mode, daily.day_key if daily != null else 0]
	if keep_unstarted and key == mission_key and missions.active and not missions.has_progress():
		missions.suspended = false
		return
	mission_key = key
	if daily != null:
		mission_rng.seed = daily.seed_for("missions")
		missions.start(
			mission_rng, DaiDaiMissions.TIER_NORMAL, daily.allowed_colors(), daily.modifier, false,
		)
		return
	mission_rng.randomize()
	missions.start(mission_rng, _mission_tier())


func _mission_tier() -> int:
	match mode:
		MODE_DAIDAI:
			return DaiDaiMissions.TIER_EASY
		MODE_HARD:
			return DaiDaiMissions.TIER_HARD
	return DaiDaiMissions.TIER_NORMAL


## Only classic Normal mode trades lives; Hard and daily runs keep their fixed
## lives and Daidai mode has unlimited ones, so they get bonus score instead.
func _mission_sweep_gives_life() -> bool:
	return mode == MODE_NORMAL and daily == null and not versus


func _mission_sweep_reward_text() -> String:
	if _mission_sweep_gives_life():
		return _t("mission.reward.oneup")
	return "+%d" % missions.sweep_bonus()


func _on_mission_completed(index: int) -> void:
	var mission := missions.missions[index]
	var reward := int(mission["reward"])
	score += reward
	_play_audio("gold")
	if not snake.cells.is_empty():
		_spawn_particles(snake.cells[0], DaiDaiMissionPanel.DONE_COLOR, 12)
	meta_ui.show_toast(
		_t(
			"mission.done",
			{
				"icon": mission["icon"],
				"name": mission_panel.mission_text(mission),
				"reward": reward,
			},
		),
	)
	_refresh_ui()
	mission_panel.flash(index)
	# The reward can reach the score goal between movement ticks; count it now
	# so a fatal next tick cannot lose it.
	missions.record_max("score", score)
	ghost.record_score(score, maxf(_ghost_clock_ms(), frame_end_clock_ms))


func _on_missions_swept() -> void:
	# Daidai mode's easy missions do not count toward the achievement.
	if not has_unlimited_lives():
		achievements.record_event("mission_sweep")
	var reward_text := ""
	if _mission_sweep_gives_life():
		_play_audio("oneup")
		if lives < MAX_LIVES:
			lives += 1
			reward_text = _t("mission.reward.oneup")
		else:
			score += MUSHROOM_FULL_LIVES_SCORE
			reward_text = "+%d" % MUSHROOM_FULL_LIVES_SCORE
	else:
		_play_audio("combo")
		score += missions.sweep_bonus()
		reward_text = "+%d" % missions.sweep_bonus()
	if not snake.cells.is_empty():
		for i in range(DaiDaiRules.COLORS.size()):
			_spawn_particles(snake.cells[0], DaiDaiRules.COLORS[i], 5)
	meta_ui.show_toast(_t("mission.sweep", {"reward": reward_text}))
	ghost.record_score(score, maxf(_ghost_clock_ms(), frame_end_clock_ms))
	_refresh_ui()


func _on_achievement_unlocked(id: String) -> void:
	var definition := {}
	for candidate in DaiDaiAchievements.DEFINITIONS:
		if candidate["id"] == id:
			definition = candidate
	_play_audio("gold")
	meta_ui.show_toast(
		_t(
			"ach.unlocked",
			{"icon": definition.get("icon", "🏆"), "name": _t("ach.%s.name" % id)},
		),
	)


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_set_application_focus(false)
	elif what == NOTIFICATION_APPLICATION_FOCUS_IN:
		_set_application_focus(true)
	elif what == NOTIFICATION_WM_CLOSE_REQUEST:
		_record_hi_score()
		if achievements != null:
			achievements.flush()
	elif what == NOTIFICATION_APPLICATION_PAUSED:
		if achievements != null:
			achievements.flush()


func _set_application_focus(active: bool) -> void:
	if not active and achievements != null:
		achievements.flush()
	audio.set_application_active(active)
	if not active:
		mouse_steering = false
	if not active and not paused and not game_over:
		set_paused(true)


func _on_viewport_size_changed() -> void:
	_leave_versus_if_unavailable()
	var current := get_viewport().get_visible_rect().size
	if (
		absf(current.x - viewport_baseline.x) < 80.0 * viewport_pixel_scale
		and absf(current.y - viewport_baseline.y) < 80.0 * viewport_pixel_scale
	):
		_fit_camera()
		return
	viewport_baseline = current
	resize_generation += 1
	_reset_after_resize(resize_generation)


func _reset_after_resize(generation: int) -> void:
	await get_tree().create_timer(0.8).timeout
	if generation == resize_generation:
		reset_game(false)


## Shrinking the window to a phone-sized screen ends a 2P match and returns to 1P.
func _leave_versus_if_unavailable() -> void:
	if not versus or versus_available():
		return
	_apply_versus(false)
	reset_game(false)


func _setup_upgrades() -> void:
	upgrade_picker = DaiDaiUpgradePicker.new()
	hud.ui_root.add_child(upgrade_picker)
	upgrade_picker.setup(hud, upgrades, self)
	upgrade_picker.picked.connect(choose_upgrade)


## Every run starts without upgrades. Daily offers come from the day's seed so
## the same picks always see the same cards; Daidai mode never dies, so its
## pool leaves out the shell.
func _reset_upgrades() -> void:
	var excluded: Array[String] = []
	if has_unlimited_lives():
		excluded.append("shell")
	upgrades.start(daily.seed_for("upgrades") if daily != null else 0, excluded)
	_apply_upgrade_effects()


## Shed upgrades are a single-player feature; versus sheds stay classic.
func upgrades_active() -> bool:
	return upgrades_enabled and not versus


func _offer_upgrades(player: DaiDaiPlayer) -> void:
	upgrades.on_shed()
	if not upgrades_active() or player != player_one:
		return
	if not upgrades.request_offer():
		return
	_play_audio("combo")
	upgrade_picker.sync()


func choose_upgrade(index: int) -> void:
	if game_over:
		return
	var id := upgrades.choose(index)
	if id.is_empty():
		return
	_apply_upgrade_effects()
	_play_audio("oneup")
	if not snake.cells.is_empty():
		_spawn_particles(snake.cells[0], DaiDaiUpgradePicker.RARE_COLOR, 12)
	_show_effect(
		"%s %s %s" % [
			DaiDaiUpgrades.card(id)["icon"],
			upgrade_picker.card_name(id),
			"★".repeat(upgrades.level(id)),
		],
	)
	upgrade_picker.sync()
	# A shed earned while choosing opens its own offer after the closed one.
	if upgrades.open_pending_offer():
		_play_audio("combo")
		upgrade_picker.sync()
	_refresh_ui()


func _apply_upgrade_effects() -> void:
	creatures.frog_guard = upgrades.level("frog_guard") > 0
	creatures.set_kind_scale(DaiDaiPondCreatures.Kind.DRAGONFLY, upgrades.dragonfly_scale())


## The hard shell turns a crash into a short invincible blink without costing a life.
func _shell_blocks_hit(at: Vector2) -> bool:
	if versus or not upgrades.consume_shell():
		return false
	invincible_until_ms = game_clock_ms + HIT_INVINCIBLE_MS
	_play_audio("hit")
	_spawn_particles(at, Color(0.55, 0.85, 1.0), 15)
	_show_effect(_t("fx.shell"))
	return true
