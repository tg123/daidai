extends RefCounted
class_name DaiDaiDuoModes

## Two-player sub-modes on the shared-screen pond. Versus is the original
## best-of-three duel. Co-op shares one score and one life pool: worms pass
## through each other, a crashed worm is downed until its partner eats five
## same-color beans in a row, and a team wipe spends a life. Territory is a
## timed match where shed skin paints the pond around it in the owner's color;
## whoever owns more of the pond when time runs out wins.

const VERSUS := "versus"
const COOP := "coop"
const TERRITORY := "territory"
const ALL: Array[String] = [VERSUS, COOP, TERRITORY]
const ICONS := {VERSUS: "⚔️", COOP: "🤝", TERRITORY: "🗺️"}
const SETTINGS_SECTION := "versus"
const SETTINGS_KEY := "duo_mode"
const COOP_LIVES := 3
const COOP_BEST_KEY := "hi_score_coop"
const COOP_WIPE_INVINCIBLE_MS := 2000.0
const TERRITORY_SECONDS := 120
## Territory sheds sooner (12 beans from the start length) so the map keeps moving.
const TERRITORY_SHED_LENGTH := 15
const TERRITORY_RESPAWN_MS := 3000.0
## Cells around each shed-skin piece (Euclidean, wrapping) that the owner claims.
const PAINT_RADIUS := 2.5
## A respawn spot needs this many free cells ahead of the new head.
const SPAWN_CLEAR_AHEAD := 4
const SPAWN_ATTEMPTS := 80

var game: DaiDaiGame
var mode := VERSUS
var coop_best := 0
var coop_run_start_best := 0
## Whether the current run started in co-op (so its team score may be recorded).
var coop_run := false
## game_clock_ms at which each downed territory worm comes back; negative when none.
var respawn_due_ms: Array[float] = [-1.0, -1.0]
var territory: DaiDaiTerritoryMap


func _init(owner: DaiDaiGame) -> void:
	game = owner


func is_coop() -> bool:
	return game.versus and mode == COOP


func is_territory() -> bool:
	return game.versus and mode == TERRITORY


## Co-op and territory keep playing when a worm crashes; versus ends the round.
func keeps_playing() -> bool:
	return is_coop() or is_territory()


func icon() -> String:
	return str(ICONS[mode])


func label() -> String:
	return game._t("duo." + mode, {"sec": TERRITORY_SECONDS, "lives": COOP_LIVES})


func load_mode(config: ConfigFile) -> void:
	var saved := str(config.get_value(SETTINGS_SECTION, SETTINGS_KEY, VERSUS))
	mode = saved if ALL.has(saved) else VERSUS


func cycle() -> void:
	mode = ALL[(ALL.find(mode) + 1) % ALL.size()]
	game._save_setting(SETTINGS_KEY, mode, SETTINGS_SECTION)


## Called at the end of DaiDaiGame.reset_game once both worms are placed.
func on_reset() -> void:
	respawn_due_ms = [-1.0, -1.0]
	coop_run = is_coop()
	if coop_run:
		game.lives = COOP_LIVES
		coop_best = _load_coop_best()
		coop_run_start_best = coop_best
	if is_territory():
		game.shed_length = TERRITORY_SHED_LENGTH
		_ensure_map()
		territory.reset(game.cols, game.rows)
	if territory != null:
		territory.visible = is_territory()


func team_score() -> int:
	var total := 0
	for player in game.players:
		total += player.score
	return total


## Handles worms that crashed this tick. Returns false in versus, where the
## round ends instead.
func handle_downed(victims: Array[DaiDaiPlayer]) -> bool:
	if not keeps_playing():
		return false
	game._play_audio("hit")
	for victim in victims:
		victim.snake.hide_wrap_mirrors()
		game._spawn_particles(victim.snake.cells[0], Color(1.0, 0.27, 0.4), 15)
		if is_territory():
			respawn_due_ms[victim.index] = game.game_clock_ms + TERRITORY_RESPAWN_MS
			game._show_player_effect(
				victim,
				game._t(
					"fx.respawn",
					{"player": victim.display_name(), "sec": int(TERRITORY_RESPAWN_MS / 1000.0)},
				),
			)
		else:
			game._show_effect(game._t("fx.down", {"player": victim.display_name()}))
	if is_coop() and game.players.all(func(player: DaiDaiPlayer) -> bool: return not player.alive):
		_team_wipe()
	game._refresh_ui()
	return true


## Co-op: eating five same-color beans while the partner is down revives the
## partner instead of casting that color's magic.
func try_revive(player: DaiDaiPlayer) -> bool:
	if not is_coop():
		return false
	var partner := game._partner(player)
	if partner == null or partner.alive:
		return false
	_respawn(partner)
	game._play_audio("oneup")
	game._spawn_particles(partner.snake.cells[0], Color(1.0, 0.5, 0.75), 18)
	game._show_effect(game._t("fx.revive", {"player": partner.display_name()}))
	game.achievements.record_duo_event("coop_revive")
	return true


## Co-op: blue rain also gives the partner the rain bonus.
func share_rain(caster: DaiDaiPlayer, waves: int) -> void:
	if not is_coop():
		return
	var partner := game._partner(caster)
	if partner == null:
		return
	partner.shared_rain_generation += 1
	partner.shared_rain = true
	_end_shared_rain(partner, partner.shared_rain_generation, 0.5 * waves + 1.0)


func _end_shared_rain(partner: DaiDaiPlayer, generation: int, delay: float) -> void:
	await game.get_tree().create_timer(delay).timeout
	if generation == partner.shared_rain_generation:
		partner.shared_rain = false


## Territory: shed skin claims the ground around every piece for its owner.
func on_shed(player: DaiDaiPlayer, pieces: Array[Vector2]) -> void:
	if not is_territory() or pieces.is_empty():
		return
	var claimed := 0
	for cell in pieces:
		claimed += territory.paint(cell, player.index, PAINT_RADIUS)
	_after_paint(player, claimed)


## Territory: green magic turns the opponent's skin back into beans and claims
## the ground under each reclaimed piece for the caster.
func on_regrow(opponent: DaiDaiPlayer, cell: Vector2) -> void:
	if not is_territory() or opponent == null:
		return
	var caster := game._opponent(opponent)
	_after_paint(caster, territory.paint(cell, caster.index, PAINT_RADIUS), false)


func _after_paint(player: DaiDaiPlayer, claimed: int, announce: bool = true) -> void:
	if claimed <= 0:
		return
	if announce:
		game._show_player_effect(player, game._t("fx.paint", {"cells": claimed}))
	if territory.percent(player.index) > 50.0:
		game.achievements.record_duo_event("territory_half")


## Per-frame upkeep while a two-player match is running.
func update() -> void:
	if not keeps_playing() or game.game_over or game.paused:
		return
	if is_territory():
		for player in game.players:
			var due := respawn_due_ms[player.index]
			if not player.alive and due >= 0.0 and game.game_clock_ms >= due:
				respawn_due_ms[player.index] = -1.0
				_respawn(player)
		if game.game_clock_ms >= TERRITORY_SECONDS * 1000.0:
			_finish_territory()


func time_left_seconds() -> int:
	return maxi(0, TERRITORY_SECONDS - game.elapsed_seconds)


func record_best() -> void:
	# Only a run that started in co-op counts; switching into co-op must not
	# record leftover versus or single-player points.
	if not is_coop() or not coop_run:
		return
	var team := team_score()
	if team > coop_best:
		coop_best = team
		game._save_setting(COOP_BEST_KEY, coop_best)


func start_prompt(p1: String, p2: String) -> String:
	var params := {
		"p1": p1, "p2": p2, "sec": TERRITORY_SECONDS, "lives": COOP_LIVES,
	}
	var key := "start.versus"
	if mode == COOP:
		key = "start.coop"
	elif mode == TERRITORY:
		key = "start.territory"
	return game._t(key, params)


func hud_state() -> Dictionary:
	var state := {
		"mode": mode if game.versus else "",
		"icon": icon(),
		"label": label(),
	}
	if is_coop():
		state["team_score"] = team_score()
		state["best"] = maxi(coop_best, team_score())
	if is_territory():
		state["territory"] = [territory.percent(0), territory.percent(1)]
		state["time_left"] = time_left_seconds()
	return state


func _team_wipe() -> void:
	if game.lives <= 1:
		game.lives = 0
		_finish_coop()
		return
	game.lives -= 1
	for player in game.players:
		_respawn(player)
	game.invincible_until_ms = game.game_clock_ms + COOP_WIPE_INVINCIBLE_MS
	game._show_effect(game._t("fx.coopWipe", {"lives": game.lives}))


func _finish_coop() -> void:
	game.game_over = true
	game.match_over = true
	for player in game.players:
		player.snake.hide_wrap_mirrors()
		player.snake.set_visual_state(player.boost_active, false, true)
	game._play_audio("heartbeat_stop")
	game._play_audio("die")
	var team := team_score()
	var is_new := team > coop_run_start_best and team >= coop_best
	record_best()
	game._show_message(
		game._t("over.coopNew", {"score": team})
		if is_new
		else game._t("over.coop", {"score": team, "hi": coop_best})
	)
	game._refresh_ui()


func _finish_territory() -> void:
	game.game_over = true
	game.match_over = true
	for player in game.players:
		player.snake.hide_wrap_mirrors()
		player.snake.set_visual_state(player.boost_active, false, not player.alive)
	var shares := [territory.percent(0), territory.percent(1)]
	var winner: DaiDaiPlayer = null
	if territory.counts[0] != territory.counts[1]:
		winner = game.players[0 if territory.counts[0] > territory.counts[1] else 1]
		game.round_wins[winner.index] += 1
	game._play_audio("heartbeat_stop")
	game._play_audio("combo")
	var params := {
		"player": winner.display_name() if winner != null else "",
		"p1": roundi(shares[0]),
		"p2": roundi(shares[1]),
	}
	game._show_message(
		game._t("territory.win" if winner != null else "territory.draw", params)
	)
	game._refresh_ui()


## Brings a downed worm back at a free spot with a fresh start-length body.
## Its score is kept; speed, boosts and combo progress start over.
func _respawn(player: DaiDaiPlayer) -> void:
	var spot := _find_spawn(player)
	player.reset_round(game.BASE_SPEED_MS)
	player.snake.reset(game.cols, game.rows, spot[0], spot[1])
	player.snake.set_visual_state(false, false, false)
	player.snake.sync_visuals()


## [cell, direction] for `player`'s respawn: its starting lane when clear,
## otherwise a random clear spot, falling back to the lane.
func _find_spawn(player: DaiDaiPlayer) -> Array:
	var lane := _lane_spawn(player.index)
	if _spawn_clear(player, lane[0], lane[1]):
		return lane
	var directions: Array[Vector2] = [Vector2.RIGHT, Vector2.LEFT, Vector2.UP, Vector2.DOWN]
	for _i in range(SPAWN_ATTEMPTS):
		var cell := Vector2(
			game.rng.randi_range(0, game.cols - 1), game.rng.randi_range(0, game.rows - 1),
		)
		var direction := directions[game.rng.randi_range(0, directions.size() - 1)]
		if _spawn_clear(player, cell, direction):
			return [cell, direction]
	return lane


## The lane a player starts a two-player round in (see DaiDaiGame.reset_game).
func _lane_spawn(index: int) -> Array:
	var lane := floorf(game.cols / 4.0)
	if index == 0:
		return [Vector2(lane, floorf(game.rows / 3.0)), Vector2.RIGHT]
	return [Vector2(game.cols - 1 - lane, floorf(game.rows * 2.0 / 3.0)), Vector2.LEFT]


func _spawn_clear(player: DaiDaiPlayer, head: Vector2, direction: Vector2) -> bool:
	for offset in range(-(DaiDaiRules.START_LENGTH - 1), SPAWN_CLEAR_AHEAD + 1):
		var cell := DaiDaiRules.wrap_position(head + direction * offset, game.cols, game.rows)
		if game._array_has_cell(game.shed_skin, cell):
			return false
		for other in game.players:
			if other != player and other.snake.has_cell(cell):
				return false
	return true


func _ensure_map() -> void:
	if territory != null:
		return
	territory = DaiDaiTerritoryMap.new()
	territory.name = "Territory"
	game.add_child(territory)


func _load_coop_best() -> int:
	var config := ConfigFile.new()
	if config.load(game.settings_path) != OK:
		return 0
	return maxi(0, int(config.get_value("game", COOP_BEST_KEY, 0)))
