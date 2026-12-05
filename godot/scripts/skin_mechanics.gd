extends RefCounted
class_name DaiDaiSkinMechanics

## New uses for shed skin, layered on the classic rule that skin is a wall:
## - Enclosure: a shed that closes a small pocket (with older skin and the
##   shedding worm's own body) turns every bean inside the pocket gold.
## - Aging: skin darkens, cracks and finally crumbles, and every other piece
##   leaves a random-color bean behind, so the pond never clogs for good.
## - Slipstream: gliding right alongside skin ticks a little faster, and beans
##   eaten while drafting score a bonus.
## DaiDaiGame owns the shed_skin list; this helper reads and edits it.

## Skin lifetime per difficulty: Daidai mode clears the pond sooner, Hard keeps
## the walls longer. Daily challenges and versus use DEFAULT_LIFETIME_MS.
const LIFETIME_MS := {"daidai": 60000.0, "normal": 90000.0, "hard": 120000.0}
const DEFAULT_LIFETIME_MS := 90000.0
## Skin visibly cracks for this long before it crumbles.
const CRACK_MS := 5000.0
## Pieces of one shed crumble one after another, starting at the old tail end.
const CRUMBLE_STAGGER_MS := 150.0
## Skin never crumbles within this many cells (per axis, wrapped) of a worm head.
const CRUMBLE_SAFE_CELLS := 2.0
## Crumbling only leaves beans while the pond holds fewer than its target bean
## count plus this surplus, so long runs do not flood the pond.
const CRUMBLE_BEAN_SURPLUS := 8
const DUST_COLOR := Color(0.55, 0.48, 0.38)
## A pocket counts as enclosed while it holds at most this share of the open
## pond (and at most ENCLOSURE_MAX_CELLS); the wrapping pond has no outer wall.
const ENCLOSURE_MAX_SHARE := 0.25
const ENCLOSURE_MAX_CELLS := 240
const ENCLOSURE_RIPPLES := 12
const SLIPSTREAM_TICK_SCALE := 0.85
const SLIPSTREAM_LINGER_TICKS := 2
## Flat bonus per bean eaten while drafting (the boost multiplier does not apply).
const SLIPSTREAM_BEAN_BONUS := 5
const SLIPSTREAM_ANNOUNCE_STREAK := 3
const SLIPSTREAM_ANNOUNCE_COOLDOWN_MS := 15000.0
const SLIPSTREAM_REACH := 1.5
const SLIPSTREAM_COLOR := Color(0.75, 0.95, 1.0)

var game: DaiDaiGame
## Score/spawn-changing, so automated test runs opt in explicitly.
var enabled := true
var lifetime_ms := DEFAULT_LIFETIME_MS
## Crumble colors; seeded per day in daily challenges.
var rng := RandomNumberGenerator.new()
## Game-clock time of each player's last slipstream announcement, by index.
var _announced_ms := {}
## Sheds waiting for flush_enclosures at the end of the tick.
var _pending_enclosures: Array[Dictionary] = []


func _init(owner: DaiDaiGame) -> void:
	game = owner
	enabled = OS.get_environment("DAIDAI_TEST") != "1"
	rng.randomize()


## Applies the run's skin lifetime and color stream (after the run rules).
func reset() -> void:
	_announced_ms.clear()
	_pending_enclosures.clear()
	if game.daily != null:
		lifetime_ms = DEFAULT_LIFETIME_MS
		rng.seed = game.daily.seed_for("skin")
		return
	lifetime_ms = (
		DEFAULT_LIFETIME_MS
		if game.versus
		else float(LIFETIME_MS.get(game.mode, DEFAULT_LIFETIME_MS))
	)
	rng.randomize()


## `pieces` were just shed by `player`, oldest tail end first.
func on_shed(player: DaiDaiPlayer, pieces: Array[Dictionary]) -> void:
	if not enabled or pieces.is_empty():
		return
	for seq in range(pieces.size()):
		_stamp(pieces[seq], game.game_clock_ms, seq)
	_pending_enclosures.append({"player": player, "pieces": pieces})


func _stamp(piece: Dictionary, now: float, seq: int) -> void:
	piece["born_ms"] = now
	piece["crumble_ms"] = now + lifetime_ms + seq * CRUMBLE_STAGGER_MS
	piece["bean"] = seq % 2 == 0
	piece["age"] = 0.0
	piece["crack"] = false


## Resolves the enclosures this tick's sheds closed. DaiDaiGame calls it at the
## end of a tick, after every mover advanced, deferred board effects landed and
## replacement beans spawned, and every pocket is found before any bean turns
## gold, so simultaneous versus movers never depend on mover order. Returns how
## many beans turned gold.
func flush_enclosures() -> int:
	if _pending_enclosures.is_empty():
		return 0
	var pending := _pending_enclosures.duplicate()
	_pending_enclosures.clear()
	var pockets: Array[PackedInt32Array] = []
	for entry in pending:
		pockets.append(_enclosed_by(entry["player"], entry["pieces"]))
	var total := 0
	for i in range(pending.size()):
		total += _gild_pocket(pending[i]["player"], pockets[i])
	return total


## Free cells in every small pocket next to `pieces`, walled by all shed skin
## and the body of `player`, who shed them.
func _enclosed_by(player: DaiDaiPlayer, pieces: Array[Dictionary]) -> PackedInt32Array:
	var cols := game.cols
	var rows := game.rows
	var walls := PackedByteArray()
	walls.resize(cols * rows)
	walls.fill(0)
	for skin in game.shed_skin:
		walls[cell_index(Vector2(skin["x"], skin["y"]), cols, rows)] = 1
	for cell in player.snake.cells:
		walls[cell_index(cell, cols, rows)] = 1
	var seeds: Array[int] = []
	for piece in pieces:
		var center := Vector2(roundf(float(piece["x"])), roundf(float(piece["y"])))
		for dy in range(-1, 2):
			for dx in range(-1, 2):
				seeds.append(cell_index(center + Vector2(dx, dy), cols, rows))
	var max_cells := mini(
		ENCLOSURE_MAX_CELLS, int(walls.count(0) * ENCLOSURE_MAX_SHARE),
	)
	return enclosed_cells(walls, cols, rows, seeds, max_cells)


## Turns the beans in `inside` gold for `player` and returns how many.
func _gild_pocket(player: DaiDaiPlayer, inside: PackedInt32Array) -> int:
	if inside.is_empty():
		return 0
	var cols := game.cols
	var rows := game.rows
	var inside_set := {}
	for index in inside:
		inside_set[index] = true
	var spawner := game.bean_spawner
	var gilded: Array[Dictionary] = []
	for i in range(spawner.beans.size() - 1, -1, -1):
		var bean := spawner.beans[i]
		if inside_set.has(cell_index(Vector2(bean["x"], bean["y"]), cols, rows)):
			gilded.append(spawner.remove_at(i))
	if gilded.is_empty():
		return 0
	for bean in gilded:
		game.gold_beans.append({"x": bean["x"], "y": bean["y"], "life": DaiDaiGame.GOLD_LIFE})
		game._spawn_particles(Vector2(bean["x"], bean["y"]), Color.GOLD, 10)
	# Refill only up to the normal density; surplus beans are not replaced.
	for _i in range(mini(gilded.size(), spawner.target_count - spawner.beans.size())):
		spawner.spawn_bean()
	var ripples := ENCLOSURE_RIPPLES / 2 if DaiDaiWebQuality.use_reduced_quality() else ENCLOSURE_RIPPLES
	var stride := maxi(1, inside.size() / ripples)
	for k in range(0, inside.size(), stride):
		var cell := Vector2(inside[k] % cols, inside[k] / cols)
		game.effects.spawn_ripple(game.snake.cell_to_world(cell), 1.6, 0.8, 0.8)
	game._play_audio("skin_enclose")
	game._show_player_effect(player, game._t("fx.skinEnclose", {"count": gilded.size()}))
	game.achievements.record_enclosure(gilded.size())
	game._sync_effect_entities()
	game._refresh_ui()
	return gilded.size()


static func cell_index(position: Vector2, cols: int, rows: int) -> int:
	var x := posmod(int(roundf(position.x)), cols)
	var y := posmod(int(roundf(position.y)), rows)
	return y * cols + x


## Free cells (walls[i] == 0) 4-connected to any of `seeds` on the wrapping grid,
## keeping only regions of at most `max_cells`. Skin follows the worm's path, so
## consecutive pieces round to 8-adjacent cells and always seal a 4-connected
## flood. Each flood stops as soon as its region outgrows `max_cells`.
static func enclosed_cells(
	walls: PackedByteArray, cols: int, rows: int, seeds: Array[int], max_cells: int,
) -> PackedInt32Array:
	const FREE := 0
	const SEEN := 2
	const OPEN := 3
	var state := walls.duplicate()
	var result := PackedInt32Array()
	if max_cells <= 0:
		return result
	for seed in seeds:
		if state[seed] != FREE:
			continue
		var region := PackedInt32Array([seed])
		state[seed] = SEEN
		var head := 0
		var open := false
		while head < region.size():
			var index := region[head]
			head += 1
			var x := index % cols
			var y := index / cols
			for neighbor in [
				y * cols + (x + 1) % cols,
				y * cols + (x + cols - 1) % cols,
				((y + 1) % rows) * cols + x,
				((y + rows - 1) % rows) * cols + x,
			]:
				var value := state[neighbor]
				if value == OPEN:
					open = true
					break
				if value != FREE:
					continue
				state[neighbor] = SEEN
				region.append(neighbor)
			if open or region.size() > max_cells:
				open = true
				break
		if open:
			for index in region:
				state[index] = OPEN
		else:
			result.append_array(region)
	return result


## Ages skin by the game clock; due pieces crumble unless a worm head is close.
func update_aging() -> void:
	if not enabled or game.shed_skin.is_empty():
		return
	var now := game.game_clock_ms
	var heads: Array[Vector2] = []
	for player in game.players:
		if (player.alive or not game.versus) and not player.snake.cells.is_empty():
			heads.append(player.snake.cells[0])
	var crumbled := 0
	for i in range(game.shed_skin.size() - 1, -1, -1):
		var skin := game.shed_skin[i]
		if not skin.has("crumble_ms"):
			_stamp(skin, now, 0)
		var born := float(skin["born_ms"])
		var due := float(skin["crumble_ms"])
		skin["age"] = clampf((now - born) / maxf(1.0, due - born), 0.0, 1.0)
		skin["crack"] = now >= due - CRACK_MS
		if now < due:
			continue
		var cell := Vector2(skin["x"], skin["y"])
		if _near_head(cell, heads):
			continue
		game.shed_skin.remove_at(i)
		_crumble(skin, cell)
		crumbled += 1
	if crumbled > 0:
		game._play_audio("skin_crumble")
		game._sync_effect_entities()


func _near_head(cell: Vector2, heads: Array[Vector2]) -> bool:
	for head in heads:
		var offset := DaiDaiRules.wrapped_delta(head, cell, game.cols, game.rows)
		if absf(offset.x) <= CRUMBLE_SAFE_CELLS and absf(offset.y) <= CRUMBLE_SAFE_CELLS:
			return true
	return false


func _crumble(skin: Dictionary, cell: Vector2) -> void:
	# Draw the color first so occupancy never shifts the daily color stream.
	var color_index := rng.randi_range(0, DaiDaiRules.COLORS.size() - 1)
	game._spawn_particles(cell, DUST_COLOR, 5)
	game.effects.spawn_ripple(game.snake.cell_to_world(cell), 1.2, 0.6, 0.5)
	var spawner := game.bean_spawner
	if (
		bool(skin.get("bean", true))
		and spawner.beans.size() < spawner.target_count + CRUMBLE_BEAN_SURPLUS
		and not game._is_occupied(cell)
	):
		spawner.add_bean(cell, color_index, false)


## Slipstream check after `player` moved from `previous_head` to `head`, before
## it eats anything on the way.
func after_move(player: DaiDaiPlayer, previous_head: Vector2, head: Vector2) -> void:
	if not enabled:
		return
	var direction := DaiDaiRules.wrapped_delta(
		previous_head, head, game.cols, game.rows,
	).normalized()
	if is_alongside_skin(head, direction):
		player.slipstream_linger = SLIPSTREAM_LINGER_TICKS
		player.slipstream_streak += 1
		if not DaiDaiWebQuality.use_reduced_quality() or player.slipstream_streak % 2 == 1:
			game._spawn_particles(head - direction * 0.6, SLIPSTREAM_COLOR, 2)
		if player.slipstream_streak == SLIPSTREAM_ANNOUNCE_STREAK:
			_announce(player)
		game.achievements.record_slipstream(player.slipstream_streak)
	elif player.slipstream_linger > 0:
		player.slipstream_linger -= 1
		if player.slipstream_linger == 0:
			player.slipstream_streak = 0
	player.tick_scale = SLIPSTREAM_TICK_SCALE if player.slipstream_linger > 0 else 1.0


func _announce(player: DaiDaiPlayer) -> void:
	var now := game.game_clock_ms
	var last := float(_announced_ms.get(player.index, -INF))
	if now - last < SLIPSTREAM_ANNOUNCE_COOLDOWN_MS:
		return
	_announced_ms[player.index] = now
	game._play_audio("slipstream")
	game._show_player_effect(player, game._t("fx.slipstream"))


## Extra score for a bean `player` eats at `cell`: the slipstream bonus.
func bean_bonus(player: DaiDaiPlayer, cell: Vector2) -> int:
	if not enabled or player.slipstream_linger <= 0:
		return 0
	game._spawn_particles(cell, SLIPSTREAM_COLOR, 6)
	return SLIPSTREAM_BEAN_BONUS


## True when skin lies right beside `head` (or beside-behind it), never ahead:
## skin in front is a crash, not a draft.
func is_alongside_skin(head: Vector2, direction: Vector2) -> bool:
	if direction.is_zero_approx():
		return false
	for skin in game.shed_skin:
		var offset := DaiDaiRules.wrapped_delta(
			head, Vector2(skin["x"], skin["y"]), game.cols, game.rows,
		)
		if offset.length_squared() > SLIPSTREAM_REACH * SLIPSTREAM_REACH:
			continue
		if offset.dot(direction) > 0.5 or absf(offset.cross(direction)) < 0.5:
			continue
		return true
	return false
