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
const DEFAULT_SETTINGS_PATH := "user://settings.cfg"

@onready var snake: DaiDaiSnake = $Snake
@onready var bean_spawner: DaiDaiBeanSpawner = $BeanSpawner
@onready var effects: DaiDaiEffects = $Effects
@onready var audio: DaiDaiAudio = $Audio
@onready var hud: DaiDaiHUD = $HUD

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
var elapsed_seconds := 0
var players: Array[DaiDaiPlayer] = []
var player_one: DaiDaiPlayer
var player_two: DaiDaiPlayer
var versus := false
var round_wins: Array[int] = [0, 0]
var round_number := 1
var match_over := false
var shed_skin: Array[Dictionary] = []
var gold_beans: Array[Dictionary] = []
var mushrooms: Array[Dictionary] = []
var golden_projectiles: Array[Dictionary] = []
var touch_start := Vector2.ZERO
var touch_tracking := false
var touch_moved := false
var typed_buffer := ""
var konami_buffer: Array[String] = []
var heart_buffer: Array[String] = []
var tribute_triggered := false
var next_sky_drop_ms := 0.0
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
	player_one = DaiDaiPlayer.new(0, snake)
	players = [player_one]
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
	bean_spawner.bean_landed.connect(_on_bean_landed)
	effects.falling_bean_landed.connect(_on_falling_bean_landed)
	hud.bind_game(self)
	reset_game(false)
	next_sky_drop_ms = Time.get_ticks_msec() + rng.randf_range(60000.0, 120000.0)


func _exit_tree() -> void:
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
	_play_audio("heartbeat_stop")
	if versus:
		var lane := floorf(cols / 4.0)
		snake.reset(cols, rows, Vector2(lane, floorf(rows / 3.0)), Vector2.RIGHT)
		player_two.snake.reset(
			cols, rows, Vector2(cols - 1 - lane, floorf(rows * 2.0 / 3.0)), Vector2.LEFT,
		)
	else:
		snake.reset(cols, rows)
	effects.reset(cols, rows)
	bean_spawner.reset(cols, rows, _is_occupied)
	_fit_camera()
	_show_message("" if run_immediately else _start_prompt())
	if run_immediately:
		_play_audio("start")
	_refresh_ui()


func _process(delta: float) -> void:
	_poll_direction()
	if not paused and not game_over:
		var delta_ms := delta * 1000.0
		for player in players:
			player.accumulator_ms += delta_ms
		if versus:
			_run_versus_ticks()
		else:
			while player_one.accumulator_ms >= player_one.speed_ms:
				player_one.accumulator_ms -= player_one.speed_ms
				_step_player(player_one)
				if game_over:
					break
		game_clock_ms += delta_ms
		var seconds := int(floor(game_clock_ms / 1000.0))
		if seconds != elapsed_seconds:
			elapsed_seconds = seconds
			_refresh_ui()
		_update_sky_drop()
	for player in players:
		if not paused and not game_over:
			player.snake.interpolate_visuals(player.accumulator_ms / player.speed_ms)
		else:
			player.snake.hide_wrap_mirrors()
	if not paused and not game_over:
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


## Runs the versus ticks that fell due this frame in simulated-time order. The
## bigger a worm's accumulator overshoot, the earlier its tick was due; worms
## due at the same instant move together.
func _run_versus_ticks() -> void:
	while not game_over:
		var earliest := -VERSUS_TICK_EPSILON_MS
		for player in players:
			if player.alive:
				earliest = maxf(earliest, player.accumulator_ms - player.speed_ms)
		if earliest <= -VERSUS_TICK_EPSILON_MS:
			return
		var movers: Array[DaiDaiPlayer] = []
		for player in players:
			var overshoot := player.accumulator_ms - player.speed_ms
			if player.alive and overshoot >= earliest - VERSUS_TICK_EPSILON_MS:
				player.accumulator_ms -= player.speed_ms
				movers.append(player)
		_step_players(movers)


func _step_player(player: DaiDaiPlayer) -> void:
	_step_players([player])


## Moves `movers` by one tick at the same instant. Collisions are judged against
## the positions before anyone moves, so the order of `movers` does not matter.
func _step_players(movers: Array[DaiDaiPlayer]) -> void:
	var previous_heads: Array[Vector2] = []
	var heads: Array[Vector2] = []
	for player in movers:
		if player.boost_active and game_clock_ms >= player.boost_deadline_ms:
			_end_boost(player)
		var worm := player.snake
		worm.begin_step()
		worm.direction = worm.next_direction.normalized()
		previous_heads.append(worm.cells[0])
		heads.append(DaiDaiRules.wrap_position(worm.cells[0] + worm.direction, cols, rows))

	var victims: Array[DaiDaiPlayer] = []
	for i in range(movers.size()):
		var player := movers[i]
		if not god_mode and not is_invincible() and (
			player.snake.would_hit_body(heads[i])
			or _find_on_path(
				shed_skin, previous_heads[i], heads[i],
				DaiDaiSnake.HEAD_RADIUS + DaiDaiSnake.BODY_RADIUS,
			) >= 0
		):
			# Single-player hits cost a life; in versus every hit ends the round.
			if not versus and mode != MODE_DAIDAI:
				lives -= 1
			if versus or lives <= 0:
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
		_kill_players(victims)
		return

	for i in range(movers.size()):
		_advance_player(movers[i], previous_heads[i], heads[i])


func _advance_player(player: DaiDaiPlayer, previous_head: Vector2, head: Vector2) -> void:
	var worm := player.snake
	worm.cells.push_front(head)
	effects.spawn_ripple(worm.cell_to_world(head))

	var consumed_beans := bean_spawner.consume_along(previous_head, head)
	for bean in consumed_beans:
		worm.eaten_colors.push_front(int(bean["color"]))
		_eat_bean(bean, player)
		bean_spawner.spawn_bean()

	for gold_index in range(gold_beans.size() - 1, -1, -1):
		var gold := gold_beans[gold_index]
		if not DaiDaiRules.movement_hits(
			previous_head, head, Vector2(gold["x"], gold["y"]),
			DaiDaiRules.PICKUP_RADIUS, cols, rows,
		):
			continue
		gold_beans.remove_at(gold_index)
		player.score += 30
		_play_audio("gold")
		_spawn_particles(head, Color.GOLD, 12)
		bean_spawner.spawn_bean()

	for mushroom_index in range(mushrooms.size() - 1, -1, -1):
		var mushroom := mushrooms[mushroom_index]
		if not DaiDaiRules.movement_hits(
			previous_head, head, Vector2(mushroom["x"], mushroom["y"]),
			DaiDaiRules.PICKUP_RADIUS, cols, rows,
		):
			continue
		mushrooms.remove_at(mushroom_index)
		_collect_mushroom(head)

	if player.growth_pending > 0:
		player.growth_pending -= 1
	else:
		worm.cells.pop_back()

	# Gold beans and mushrooms age on player one's ticks so versus does not expire them twice as fast.
	if player == player_one:
		for gold in gold_beans:
			gold["life"] = int(gold["life"]) - 1
		for i in range(gold_beans.size() - 1, -1, -1):
			if int(gold_beans[i]["life"]) <= 0:
				gold_beans.remove_at(i)
		for mushroom in mushrooms:
			mushroom["life"] = int(mushroom["life"]) - 1
		for i in range(mushrooms.size() - 1, -1, -1):
			if int(mushrooms[i]["life"]) <= 0:
				mushrooms.remove_at(i)

	worm.sync_visuals()
	_sync_effect_entities()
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
	return not bean_spawner.has_bean_along(worm.cells[0], head)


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


func _eat_bean(bean: Dictionary, player: DaiDaiPlayer = null) -> void:
	if player == null:
		player = player_one
	var worm := player.snake
	var color_index := int(bean["color"])
	player.beans_eaten += 1
	player.score += DaiDaiRules.eat_score(
		player.is_raining, player.boost_multiplier if player.boost_active else 1, god_mode,
	)
	player.growth_pending += 1
	_play_audio("eat")
	worm.play_eat(color_index)
	_spawn_particles(Vector2(bean["x"], bean["y"]), DaiDaiRules.COLORS[color_index], 8)
	if player.beans_eaten % MUSHROOM_EVERY_BEANS == 0:
		spawn_mushroom()

	if color_index == player.combo_color:
		player.combo_count += 1
	else:
		player.combo_color = color_index
		player.combo_count = 1
	if player.combo_count >= DaiDaiRules.COMBO_THRESHOLD:
		player.combo_color = -1
		player.combo_count = 0
		trigger_magic(color_index, player)

	var projected_length := worm.cells.size() + player.growth_pending
	if projected_length >= 20 and projected_length < SHED_LENGTH:
		_play_audio("heartbeat_start")
		audio.set_loop_volume("beat", 0.25 + (projected_length - 20) / 4.0 * 0.75)
	if projected_length >= SHED_LENGTH:
		_play_audio("heartbeat_stop")
		_play_audio("freeze")
		while worm.cells.size() > DaiDaiRules.START_LENGTH:
			var tail: Vector2 = worm.cells.pop_back()
			shed_skin.append(
				{"x": tail.x, "y": tail.y, "life": SHED_VISUAL_LIFE, "owner": player.index},
			)
		worm.trim_colors(DaiDaiRules.START_LENGTH - 1)
		player.growth_pending = 1
		_show_player_effect(player, _t("fx.shed"))
		player.base_speed_ms = maxf(80.0, player.base_speed_ms - 5.0)
		player.speed_ms = player.base_speed_ms


func trigger_magic(color_index: int, player: DaiDaiPlayer = null) -> void:
	if player == null:
		player = player_one
	var opponent := _opponent(player)
	_play_audio("combo")
	match color_index:
		0:
			_play_audio("magic_red")
			player.speed_ms = maxf(MIN_SPEED_MS, player.base_speed_ms - 50.0)
			player.boost_active = true
			player.boost_multiplier *= 2
			player.boost_deadline_ms = game_clock_ms + BOOST_DURATION_MS
			_spawn_particles(player.snake.cells[0], Color(1.0, 0.27, 0.27), 15)
			_show_player_effect(player, _t("fx.boost", {"mult": player.boost_multiplier}))
		1:
			_play_audio("magic_blue")
			_start_heavy_rain(player)
			hud.play_rain_filter()
			_show_player_effect(player, _t("fx.rain"))
		2:
			_play_audio("magic_green")
			# In versus, regrowth only reclaims the opponent's shed skin.
			var candidates := shed_skin.filter(
				func(skin: Dictionary) -> bool:
					return opponent == null or int(skin.get("owner", 0)) == opponent.index
			)
			var count := mini(5, candidates.size())
			for _i in range(count):
				var skin: Dictionary = candidates.pop_at(rng.randi_range(0, candidates.size() - 1))
				shed_skin.erase(skin)
				_spawn_falling_bean(
					Vector2(skin["x"], skin["y"]),
					rng.randi_range(0, DaiDaiRules.COLORS.size() - 1),
				)
			_show_player_effect(player, _t("fx.green"))
		3:
			_play_audio("magic_orange")
			_spawn_projectile(player)
			_show_player_effect(player, _t("fx.gold"))
		4:
			_play_audio("magic_purple")
			# In versus, purple halves the opponent instead of the caster.
			var target := opponent if opponent != null else player
			var worm := target.snake
			var half_length := maxi(3, int(floor(worm.cells.size() / 2.0)))
			worm.cells.resize(half_length)
			worm.trim_colors(half_length - 1)
			if half_length + target.growth_pending < 20:
				_play_audio("heartbeat_stop")
			worm.sync_visuals()
			if opponent != null:
				_show_player_effect(player, _t("fx.halveVs", {"player": target.display_name()}))
			else:
				_show_effect(_t("fx.halve"))
	_sync_effect_entities()
	_refresh_ui()


func activate_god_mode() -> void:
	if god_mode or versus:
		return
	god_mode = true
	_play_audio("magic_orange")
	_show_effect(_t("fx.godmode"))
	for i in range(5):
		_spawn_particles(snake.cells[0], Color.from_hsv(i / 5.0, 1.0, 0.5), 20)


func spawn_meteor_shower() -> void:
	_show_effect(_t("fx.meteor"))
	_play_audio("magic_blue")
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
	if value and not DaiDaiPlayer.versus_supported():
		return
	if value == versus or (not paused and not game_over):
		return
	_record_hi_score()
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
	reset_game(false)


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


func toggle_mute() -> void:
	audio.toggle_muted()
	_refresh_ui()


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
	_show_message(_start_prompt() if not has_started else _t("paused"))
	_refresh_ui()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		var key_event := event as InputEventKey
		var token := _key_token(key_event)
		if not token.is_empty():
			_capture_easter_eggs(token)
		if _try_debug_cheat(key_event.keycode):
			get_viewport().set_input_as_handled()
			return
		if key_event.keycode == KEY_ENTER and (paused or game_over):
			reset_game(true)
			get_viewport().set_input_as_handled()
			return
		if key_event.keycode == KEY_TAB:
			if paused or game_over:
				toggle_versus()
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
			if paused and not game_over and not has_started:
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
			JOY_BUTTON_B, JOY_BUTTON_BACK:
				if paused or game_over:
					reset_game(true)
			JOY_BUTTON_X:
				toggle_mute()
			JOY_BUTTON_Y:
				cycle_language()
			JOY_BUTTON_LEFT_SHOULDER:
				if can_change_mode():
					cycle_mode()
			JOY_BUTTON_RIGHT_SHOULDER:
				if paused or game_over:
					toggle_versus()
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
		_steer(Input.get_vector("snake_left", "snake_right", "snake_up", "snake_down", STICK_DEADZONE))
		return
	# Versus: P1 = WASD + first gamepad, P2 = arrow keys + second gamepad.
	var pads := Input.get_connected_joypads()
	for player in players:
		var prefix := "p%d_" % (player.index + 1)
		var next := Input.get_vector(
			prefix + "left", prefix + "right", prefix + "up", prefix + "down", STICK_DEADZONE,
		)
		if next.is_zero_approx() and player.index < pads.size():
			next = _gamepad_vector(pads[player.index])
		_steer(next, player)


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


func _steer(next: Vector2, player: DaiDaiPlayer = null) -> void:
	if next.is_zero_approx():
		return
	if player == null:
		player = player_one
	if paused and not game_over and not has_started:
		set_paused(false)
		_play_audio("start")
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


func _try_debug_cheat(keycode: Key) -> bool:
	if (not OS.is_debug_build() and not OS.has_feature("preview")) or game_over:
		return false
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
		_:
			return false
	return true


func _start_heavy_rain(player: DaiDaiPlayer) -> void:
	player.rain_generation += 1
	var generation := player.rain_generation
	player.is_raining = true
	effects.start_heavy_rain()
	_rain_bean_waves(player.index, generation)


func _rain_bean_waves(player_index: int, generation: int) -> void:
	for _wave in range(5):
		await get_tree().create_timer(0.5).timeout
		if generation != _player_at(player_index).rain_generation:
			return
		for _i in range(3):
			var cell := _find_free_cell(50)
			if cell.x >= 0:
				_spawn_falling_bean(cell, rng.randi_range(0, DaiDaiRules.COLORS.size() - 1))
	await get_tree().create_timer(1.0).timeout
	var player := _player_at(player_index)
	if generation == player.rain_generation:
		player.is_raining = false


func _player_at(index: int) -> DaiDaiPlayer:
	return player_two if index == 1 else player_one


func _spawn_projectile(player: DaiDaiPlayer) -> void:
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
			"life": 120,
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
				gold_beans.append({"x": hit["x"], "y": hit["y"], "life": GOLD_LIFE})
				entities_changed = true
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
				_spawn_particles(Vector2(hit["x"], hit["y"]), Color.GOLD, 10)
				_play_audio("gold")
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
	if mode == MODE_DAIDAI:
		_show_effect(_t("fx.daidaiHit"))
	else:
		_show_effect(_t("fx.hit", {"lives": lives}))


## Difficulty modes (lives, 1UP mushrooms, per-mode records) are single-player only.
func can_change_mode() -> bool:
	return (paused or game_over) and not versus


func cycle_mode() -> void:
	if versus:
		return
	if not can_change_mode():
		_show_effect(_t("hint.modeLocked"))
		return
	set_mode(MODES[(MODES.find(mode) + 1) % MODES.size()])


func set_mode(value: String) -> void:
	if not MODES.has(value):
		return
	_record_hi_score()
	mode = value
	_save_setting("mode", mode)
	reset_game(false)
	_show_effect(_t("mode." + mode))


func spawn_mushroom() -> bool:
	if versus or mode != MODE_NORMAL or not mushrooms.is_empty():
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
	if lives < MAX_LIVES:
		lives += 1
		_show_effect(_t("fx.oneup", {"lives": lives}))
	else:
		score += MUSHROOM_FULL_LIVES_SCORE
		_show_effect("🍄 +%d" % MUSHROOM_FULL_LIVES_SCORE)


func _finish_game() -> void:
	game_over = true
	snake.hide_wrap_mirrors()
	snake.set_visual_state(boost_active, god_mode, true)
	_play_audio("heartbeat_stop")
	_play_audio("die")
	# hi_score may already hold this run's score if it was recorded on pause.
	var is_new := score > run_start_hi_score and score >= hi_score
	_record_hi_score()
	_show_message(
		_t("over.new", {"score": score})
		if is_new
		else _t("over.normal", {"score": score, "hi": hi_score})
	)
	_refresh_ui()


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


func _is_occupied(cell: Vector2) -> bool:
	for player in players:
		if player.snake.has_cell(cell):
			return true
	return (
		bean_spawner.has_cell(cell)
		or _array_has_cell(shed_skin, cell)
		or _array_has_cell(gold_beans, cell)
		or _array_has_cell(mushrooms, cell)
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
	effects.spawn_falling_bean(cell, color_index)


func _spawn_delayed_falling_bean(delay: float) -> void:
	var generation := resize_generation
	await get_tree().create_timer(delay).timeout
	if generation != resize_generation:
		return
	var cell := Vector2i(rng.randi_range(0, cols - 1), rng.randi_range(0, rows - 1))
	_spawn_falling_bean(cell, rng.randi_range(0, DaiDaiRules.COLORS.size() - 1))


func _on_falling_bean_landed(cell: Vector2, color_index: int) -> void:
	if _is_occupied(cell):
		bean_spawner.spawn_bean()
	else:
		bean_spawner.add_bean(cell, color_index, false)


func _on_bean_landed(cell: Vector2) -> void:
	_play_audio("plop")
	effects.spawn_ripple(snake.cell_to_world(cell))


func _update_sky_drop() -> void:
	var now := Time.get_ticks_msec()
	if now < next_sky_drop_ms:
		return
	next_sky_drop_ms = now + rng.randf_range(60000.0, 90000.0)
	for i in range(rng.randi_range(0, 3)):
		var cell := _find_free_cell(30)
		if cell.x >= 0:
			_spawn_delayed_specific_bean(
				cell,
				rng.randi_range(0, DaiDaiRules.COLORS.size() - 1),
				i * 0.18,
			)


func _spawn_delayed_specific_bean(cell: Vector2i, color_index: int, delay: float) -> void:
	var generation := resize_generation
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
		var pads := Input.get_connected_joypads().size()
		return _t(
			"start.versus",
			{
				"p1": "W A S D" + (" / 🎮1" if pads >= 1 else ""),
				"p2": "← ↑ ↓ →" + (" / 🎮2" if pads >= 2 else ""),
			},
		)
	if not Input.get_connected_joypads().is_empty():
		return _t("start.gamepad")
	if _has_touch_controls():
		return _t("start.touch") if OS.has_feature("mobile") else _t("start.both")
	return _t("start.keyboard")


func _play_audio(name: String) -> void:
	audio.play(name)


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
				"boost_active": player.boost_active,
				"boost_multiplier": player.boost_multiplier,
				"boost_remaining": maxf(0.0, player.boost_deadline_ms - game_clock_ms) / 1000.0,
			},
		)
	hud.update_state(
		{
			"score": score,
			"hi_score": hi_score,
			"elapsed_seconds": elapsed_seconds,
			"length": snake.cells.size(),
			"lives": -1 if mode == MODE_DAIDAI else lives,
			"mode": mode,
			"mode_selectable": can_change_mode(),
			"combo_color": combo_color,
			"combo_count": combo_count,
			"boost_active": boost_active,
			"boost_multiplier": boost_multiplier,
			"boost_remaining": maxf(0.0, boost_deadline_ms - game_clock_ms) / 1000.0,
			"paused": paused,
			"game_over": game_over,
			"muted": audio.is_muted(),
			"versus": versus,
			"versus_supported": DaiDaiPlayer.versus_supported(),
			"players": player_states,
			"round_wins": round_wins,
			"next_round": versus and game_over and not match_over,
		},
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
	return "hi_score" if mode == MODE_NORMAL else "hi_score_" + mode


func _load_hi_score() -> int:
	var config := ConfigFile.new()
	if config.load(settings_path) != OK:
		return 0
	return maxi(0, int(config.get_value("game", _hi_score_key(), 0)))


func _save_hi_score() -> void:
	_save_setting(_hi_score_key(), hi_score)


func _record_hi_score() -> void:
	# Versus scores are match points, not single-player records.
	if versus:
		return
	if score > hi_score:
		hi_score = score
		_save_hi_score()


func _load_mode() -> String:
	var config := ConfigFile.new()
	if config.load(settings_path) != OK:
		return MODE_NORMAL
	var saved := str(config.get_value("game", "mode", MODE_NORMAL))
	return saved if MODES.has(saved) else MODE_NORMAL


func _save_setting(key: String, value: Variant) -> void:
	if OS.get_environment("DAIDAI_TEST") == "1" and settings_path == DEFAULT_SETTINGS_PATH:
		return
	var config := ConfigFile.new()
	config.load(settings_path)
	config.set_value("game", key, value)
	config.save(settings_path)


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_set_application_focus(false)
	elif what == NOTIFICATION_APPLICATION_FOCUS_IN:
		_set_application_focus(true)
	elif what == NOTIFICATION_WM_CLOSE_REQUEST:
		_record_hi_score()


func _set_application_focus(active: bool) -> void:
	audio.set_application_active(active)
	if not active and not paused and not game_over:
		set_paused(true)


func _on_viewport_size_changed() -> void:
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
