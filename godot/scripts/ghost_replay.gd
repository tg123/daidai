extends Node3D
class_name DaiDaiGhostReplay

## Daily-challenge ghost. Records each daily run as a compact worm path and plays
## today's best run back as a translucent worm racing on the same game clock.
## Playback is purely visual: the ghost never eats beans, meets creatures,
## collides or scores, so it cannot change how the live run plays out.
##
## Recording format (DaiDaiProgressStore section "daily", key "ghost"):
## - "cells": the starting worm, flattened [x0, y0, x1, y1, ...] head first.
## - "path": one symbol per grid tick, run-length encoded ("R12D3u"). The letter
##   is the move direction (R/L/U/D), or A for a step along the next entry of
##   "headings" (analog, mouse and swipe steering); lower case means the worm
##   grew by one.
## - "headings": base64 of one little-endian int16 per A step, the step's angle
##   in 1/HEADING_SCALE radians.
## - "cuts": [tick, length] pairs where the length changed any other way (shed,
##   purple halving).
## - "speeds": [tick, interval_ms * 100] pairs where the tick interval changed;
##   tick k is due at the sum of the intervals of ticks 1..k, as in the game.
## - "scores": [ms * 100, score] pairs where the score changed: at a tick's due
##   time, or when a reward (missions) landed between ticks.
## - "jumps": [tick, x, y] in 1/1000 cells, placing the head absolutely where
##   the replayed path drifted more than SYNC_TOLERANCE from the live head
##   (heading rounding) or the head did not move one cell.
## - "end_ms": when the run ended: its fatal tick, or the moment a Catfish King
##   wave struck between ticks (to 1/100 ms, never after it). "glide_ms": when
##   the last tick's glide would have finished (the fatal tick's due time).
##   "score": the final score.
## Only today's best run is kept; another day's recording is dropped.

const SECTION := "daily"
const RECORD_KEY := "ghost"
const ENABLED_KEY := "ghost_enabled"
const FORMAT_VERSION := 2
## About 20 minutes of play; longer runs keep (and replay) their first part.
const MAX_TICKS := 12000
## Per sparse list, in entries; a run that needs more stops recording there.
const MAX_EVENTS := 3000
const HEADING_SCALE := 10000.0
const SYNC_TOLERANCE := 0.01
const JUMP_SCALE := 1000.0
## Absorbs float rounding when the game clock stops exactly on a tick (a shed
## upgrade pick), far below the recording's 1/100 ms resolution.
const TIME_SLACK_MS := 0.0001
const FADE_MS := 1500.0
const SINK_DEPTH := 0.6
const WORM_Y := 0.4
## Slightly larger than the live worm so an overlapping ghost reads as a halo.
const BODY_RADIUS := DaiDaiSnake.BODY_RADIUS * 1.08
const HEAD_RADIUS := DaiDaiSnake.HEAD_RADIUS * 1.04
const EYE_RADIUS := 0.11
const EYE_OFFSETS: Array[Vector3] = [Vector3(-0.2, 0.3, 0.42), Vector3(0.2, 0.3, 0.42)]
## Pale cyan: distinct from P1 cream, P2 pink and every bean color.
const BODY_COLOR := Color(0.55, 0.9, 1.0, 0.32)
const HEAD_COLOR := Color(0.72, 0.96, 1.0, 0.42)
const EYE_COLOR := Color(0.04, 0.12, 0.2, 0.75)
const DIRECTIONS := {
	"R": Vector2.RIGHT, "L": Vector2.LEFT, "U": Vector2.UP, "D": Vector2.DOWN,
}

var store: DaiDaiProgressStore
## Player preference: whether today's ghost races along (it is still recorded).
var enabled := true
var reduced_quality := false

# Recorder.
var recording := false
var _rec_day := 0
var _rec_cols := 0
var _rec_rows := 0
var _rec_cells := PackedInt32Array()
var _rec_ticks := 0
var _rec_path := ""
var _rec_symbol := ""
var _rec_run := 0
## The head as playback will rebuild it, and the live head it follows.
var _rec_head := Vector2.ZERO
var _rec_live_head := Vector2.ZERO
var _rec_headings := PackedByteArray()
var _rec_length := 0
var _rec_score := 0
var _rec_interval := 0.0
var _rec_interval_code := -1
## Due time of the last recorded tick, in 1/100 ms like the "speeds" codes.
var _rec_elapsed_code := 0
var _rec_end_code := 0
## Between begin_tick() and record_tick(): score changes wait for the tick.
var _rec_in_tick := false
var _rec_full := false
var _rec_cuts := PackedInt32Array()
var _rec_scores := PackedInt32Array()
var _rec_speeds := PackedInt32Array()
var _rec_jumps := PackedInt32Array()

# Playback of today's stored best run.
var _loaded := false
var _cols := 0
var _rows := 0
var _path_visible := false
var _ticks := 0
var _base := 0
var _heads := PackedVector2Array()
var _lengths := PackedInt32Array()
var _times := PackedFloat64Array()
var _score_times := PackedFloat64Array()
var _scores := PackedInt32Array()
var _end_ms := 0.0
## When the last tick's glide would finish; past _end_ms only for wave deaths.
var _glide_end_ms := 0.0
var _final_score := 0
## What the visible mesh shows, to skip redrawing an unchanged pose.
var _drawn_ms := 0.0
var _drawn_fade_ms := 0.0

var _body: MultiMeshInstance3D
var _eyes: MultiMeshInstance3D


func setup(progress_store: DaiDaiProgressStore) -> void:
	store = progress_store
	enabled = bool(store.get_value(SECTION, ENABLED_KEY, true))
	reduced_quality = DaiDaiWebQuality.use_reduced_quality()
	_body = _multimesh_instance("GhostBody", 8 if reduced_quality else 14)
	if not reduced_quality:
		_eyes = _multimesh_instance("GhostEyes", 8)
	visible = false


## Starts a run: loads today's ghost and begins recording. day_key 0 (classic
## or versus) clears the ghost and records nothing.
func begin_run(day_key: int, cells: Array[Vector2], cols: int, rows: int) -> void:
	recording = false
	_rec_day = 0
	_clear_playback()
	if day_key <= 0 or cells.is_empty():
		return
	var stored = store.get_value(SECTION, RECORD_KEY, {})
	if stored is Dictionary and _number(stored, "day") == day_key:
		_load(stored as Dictionary)
		_path_visible = _loaded and _cols == cols and _rows == rows
	elif not (stored is Dictionary and (stored as Dictionary).is_empty()):
		# Yesterday's ghost is never raced again; keep settings.cfg small.
		store.set_value(SECTION, RECORD_KEY, null)
		store.save_section(SECTION)
	_start_recording(day_key, cells, cols, rows)


## Called as a grid tick of the live worm starts, with the interval that tick
## was due after (its speed before anything in the tick changes it).
func begin_tick(interval_ms: float) -> void:
	_rec_interval = interval_ms
	_rec_in_tick = true


## Records the grid tick begun by begin_tick(), with the score once everything
## the tick triggered (mission rewards included) has been paid.
func record_tick(cells: Array[Vector2], score: int) -> void:
	_rec_in_tick = false
	if not recording or cells.is_empty():
		return
	if _rec_ticks >= MAX_TICKS:
		_stop_full()
		return
	var tick := _rec_ticks + 1
	var head := cells[0]
	var delta := DaiDaiRules.wrapped_delta(_rec_live_head, head, _rec_cols, _rec_rows)
	var symbol := _direction_symbol(delta)
	var heading := 0
	if symbol.is_empty():
		symbol = "R"
		if absf(delta.length() - 1.0) < 0.001:
			symbol = "A"
			heading = roundi(delta.angle() * HEADING_SCALE)
			_rec_headings.resize(_rec_headings.size() + 2)
			_rec_headings.encode_s16(_rec_headings.size() - 2, heading)
	_rec_head = _step_head(_rec_head, symbol, heading, _rec_cols, _rec_rows)
	if DaiDaiRules.wrapped_delta(_rec_head, head, _rec_cols, _rec_rows).length() > SYNC_TOLERANCE:
		var x := roundi(head.x * JUMP_SCALE)
		var y := roundi(head.y * JUMP_SCALE)
		_rec_jumps.append_array([tick, x, y])
		_rec_head = _jump_head(x, y)
	var length := cells.size()
	if length == _rec_length + 1:
		symbol = symbol.to_lower()
	elif length != _rec_length:
		_rec_cuts.append_array([tick, length])
	var interval_code := roundi(_rec_interval * 100.0)
	if interval_code != _rec_interval_code:
		_rec_speeds.append_array([tick, interval_code])
		_rec_interval_code = interval_code
	_push_symbol(symbol)
	_rec_ticks = tick
	_rec_live_head = head
	_rec_length = length
	_rec_elapsed_code += interval_code
	_push_score(_rec_elapsed_code, score)
	for events in [_rec_cuts, _rec_scores, _rec_speeds]:
		if (events as PackedInt32Array).size() >= MAX_EVENTS * 2:
			_stop_full()
			return
	if _rec_jumps.size() >= MAX_EVENTS * 3:
		_stop_full()


## Records a score change between grid ticks (a mission reward) that the live
## pace line shows from game-clock time t_ms on. Changes made during a tick
## are left to that tick's record_tick().
func record_score(score: int, t_ms: float) -> void:
	if not recording or _rec_in_tick:
		return
	_push_score(maxi(_rec_elapsed_code, floori(t_ms * 100.0)), score)
	if _rec_scores.size() >= MAX_EVENTS * 2:
		_stop_full()


## Ends the recorded run. A movement collision ends it at its fatal tick (begun
## by the last begin_tick()); death_ms >= 0 instead ends it between ticks at
## that game-clock time (a Catfish King wave), leaving the last glide intact.
## When save is set it replaces the stored ghost (raced from the next run on);
## the caller saves the section, together with the score the ghost belongs to.
func finish_run(final_score: int, save: bool, death_ms: float = -1.0) -> void:
	if _rec_day <= 0:
		return
	_rec_end_code = _rec_elapsed_code
	if recording:
		recording = false
		_rec_elapsed_code += roundi(_rec_interval * 100.0)
		_rec_end_code = _rec_elapsed_code
		if death_ms >= 0.0:
			_rec_end_code = clampi(
				floori(death_ms * 100.0), _rec_end_code - roundi(_rec_interval * 100.0), _rec_end_code,
			)
	if save:
		store.set_value(SECTION, RECORD_KEY, recording_data(final_score))
	_rec_day = 0


func recording_data(final_score: int) -> Dictionary:
	var path := _rec_path
	if _rec_run > 0:
		path += _encode_run(_rec_symbol, _rec_run)
	return {
		"v": FORMAT_VERSION,
		"day": _rec_day,
		"cols": _rec_cols,
		"rows": _rec_rows,
		"cells": _rec_cells,
		"ticks": _rec_ticks,
		"path": path,
		"headings": "" if _rec_headings.is_empty() else Marshalls.raw_to_base64(_rec_headings),
		"cuts": _rec_cuts,
		"scores": _rec_scores,
		"speeds": _rec_speeds,
		"jumps": _rec_jumps,
		"end_ms": _rec_end_code / 100.0,
		"glide_ms": _rec_elapsed_code / 100.0,
		"score": final_score,
	}


func set_enabled(value: bool) -> void:
	enabled = value
	store.set_value(SECTION, ENABLED_KEY, value)
	store.save_section(SECTION)
	if not enabled:
		visible = false


func has_ghost() -> bool:
	return _loaded


## True while a ghost is loaded for this run and the player wants to race it.
func is_racing() -> bool:
	return _loaded and enabled


func final_score() -> int:
	return _final_score


func end_ms() -> float:
	return _end_ms


func path_visible() -> bool:
	return _path_visible


## Ghost score/length at game-clock time t, and whether its run has ended.
func pace_at(t: float) -> Dictionary:
	if not _loaded:
		return {}
	var tick := _tick_at(t)
	var ended := t >= _end_ms
	var score_i := _score_times.bsearch(t + TIME_SLACK_MS, false) - 1
	return {
		"score": _final_score if ended else (0 if score_i < 0 else _scores[score_i]),
		"length": _lengths[tick],
		"ended": ended,
	}


## Ghost cells (head first) at game-clock time t, interpolated like the live
## worm and wrapped into the pond. Empty once the ghost has faded out.
func cells_at(t: float) -> Array[Vector2]:
	var cells: Array[Vector2] = []
	if not _loaded or t >= _end_ms + FADE_MS:
		return cells
	# The worm stops where it died.
	var tick := _tick_at(minf(t, _end_ms))
	var lead := _lead_at(minf(t, _end_ms), tick)
	for i in range(_lengths[tick]):
		cells.append(_wrap(_path_point(_segment_at(lead, tick, i))))
	return cells


## Draws the ghost at game-clock time t. fade_ms only advances its fade-out
## (once it has died), so a fade can finish while the game clock is stopped.
func update_playback(t: float, fade_ms: float = 0.0) -> void:
	if not is_racing() or not _path_visible:
		visible = false
		return
	var fade := 1.0
	if t >= _end_ms:
		fade = 1.0 - (t + fade_ms - _end_ms) / FADE_MS
		if fade <= 0.0:
			visible = false
			return
	# Menus, pauses and upgrade picks hold the pose; do not upload it every frame.
	if visible and t == _drawn_ms and fade_ms == _drawn_fade_ms:
		return
	visible = true
	_drawn_ms = t
	_drawn_fade_ms = fade_ms
	var tick := _tick_at(minf(t, _end_ms))
	var lead := _lead_at(minf(t, _end_ms), tick)
	var y := WORM_Y - (1.0 - fade) * SINK_DEPTH
	var yaw := _yaw_at(lead)
	var body_transforms: Array[Transform3D] = []
	var body_colors: Array[Color] = []
	var eye_transforms: Array[Transform3D] = []
	var head_color := HEAD_COLOR
	head_color.a *= fade
	var body_color := BODY_COLOR
	body_color.a *= fade
	var eye_color := EYE_COLOR
	eye_color.a *= fade
	var head_basis := Basis.from_euler(Vector3(0.0, yaw, 0.0))
	for i in range(_lengths[tick]):
		var point := _wrap(_path_point(_segment_at(lead, tick, i)))
		var radius := HEAD_RADIUS if i == 0 else BODY_RADIUS
		var center := Vector3(point.x * DaiDaiRules.CELL, y, point.y * DaiDaiRules.CELL)
		for offset in wrap_offsets(point, radius, _cols, _rows):
			var at := center + offset
			body_transforms.append(Transform3D(Basis.from_scale(Vector3.ONE * radius), at))
			body_colors.append(head_color if i == 0 else body_color)
			if i == 0 and _eyes != null:
				for eye in EYE_OFFSETS:
					eye_transforms.append(
						Transform3D(Basis.from_scale(Vector3.ONE * EYE_RADIUS), at + head_basis * eye),
					)
	_fill(_body, body_transforms, body_colors)
	if _eyes != null:
		var eye_colors: Array[Color] = []
		eye_colors.resize(eye_transforms.size())
		eye_colors.fill(eye_color)
		_fill(_eyes, eye_transforms, eye_colors)


## World offsets at which a sphere at `point` must be drawn so that it shows on
## both sides of a wrapping pond edge (the first offset is always zero).
static func wrap_offsets(point: Vector2, radius: float, cols: int, rows: int) -> Array[Vector3]:
	var x_offset := 0.0
	var z_offset := 0.0
	if point.x < -0.5 + radius:
		x_offset = cols
	elif point.x > cols - 0.5 - radius:
		x_offset = -cols
	if point.y < -0.5 + radius:
		z_offset = rows
	elif point.y > rows - 0.5 - radius:
		z_offset = -rows
	var offsets: Array[Vector3] = [Vector3.ZERO]
	if x_offset != 0.0:
		offsets.append(Vector3(x_offset * DaiDaiRules.CELL, 0.0, 0.0))
	if z_offset != 0.0:
		offsets.append(Vector3(0.0, 0.0, z_offset * DaiDaiRules.CELL))
	if x_offset != 0.0 and z_offset != 0.0:
		offsets.append(Vector3(x_offset * DaiDaiRules.CELL, 0.0, z_offset * DaiDaiRules.CELL))
	return offsets


func _start_recording(day_key: int, cells: Array[Vector2], cols: int, rows: int) -> void:
	recording = true
	_rec_day = day_key
	_rec_cols = cols
	_rec_rows = rows
	_rec_cells = PackedInt32Array()
	for cell in cells:
		_rec_cells.append_array([int(cell.x), int(cell.y)])
	_rec_ticks = 0
	_rec_path = ""
	_rec_symbol = ""
	_rec_run = 0
	_rec_head = cells[0]
	_rec_live_head = cells[0]
	_rec_headings = PackedByteArray()
	_rec_length = cells.size()
	_rec_score = 0
	_rec_interval = 0.0
	_rec_interval_code = -1
	_rec_elapsed_code = 0
	_rec_end_code = 0
	_rec_in_tick = false
	_rec_full = false
	_rec_cuts = PackedInt32Array()
	_rec_scores = PackedInt32Array()
	_rec_speeds = PackedInt32Array()
	_rec_jumps = PackedInt32Array()


## Stops at the size limit; the ghost ends (and fades) where recording stopped.
func _stop_full() -> void:
	recording = false
	_rec_full = true


func _push_symbol(symbol: String) -> void:
	if symbol == _rec_symbol:
		_rec_run += 1
		return
	if _rec_run > 0:
		_rec_path += _encode_run(_rec_symbol, _rec_run)
	_rec_symbol = symbol
	_rec_run = 1


## Keeps "scores" strictly increasing in time: a change at the same instant as
## the last one replaces it.
func _push_score(code: int, score: int) -> void:
	if score == _rec_score:
		return
	_rec_score = score
	var size := _rec_scores.size()
	if size >= 2 and code <= _rec_scores[size - 2]:
		_rec_scores[size - 1] = score
		return
	_rec_scores.append_array([code, score])


static func _encode_run(symbol: String, count: int) -> String:
	return symbol if count == 1 else "%s%d" % [symbol, count]


static func _direction_symbol(delta: Vector2) -> String:
	for symbol in DIRECTIONS:
		if delta.distance_to(DIRECTIONS[symbol]) < 0.0001:
			return symbol
	return ""


## Where the head lands after one recorded step; recording and playback both
## use this so the rebuilt path matches what the recorder checked.
static func _step_head(from: Vector2, symbol: String, heading: int, cols: int, rows: int) -> Vector2:
	var upper := symbol.to_upper()
	var step: Vector2 = (
		Vector2.from_angle(heading / HEADING_SCALE) if upper == "A" else DIRECTIONS[upper]
	)
	return DaiDaiRules.wrap_position(from + step, cols, rows)


static func _jump_head(x: int, y: int) -> Vector2:
	return Vector2(x / JUMP_SCALE, y / JUMP_SCALE)


static func decode_path(path: String) -> PackedStringArray:
	var symbols := PackedStringArray()
	var i := 0
	while i < path.length():
		var symbol := path[i]
		if not DIRECTIONS.has(symbol.to_upper()) and symbol.to_upper() != "A":
			return PackedStringArray()
		i += 1
		var digits := ""
		while i < path.length() and path[i] >= "0" and path[i] <= "9":
			digits += path[i]
			i += 1
		var count := 1 if digits.is_empty() else int(digits)
		# Compared this way round because a huge saved count would overflow a sum.
		if count <= 0 or count > MAX_TICKS - symbols.size():
			return PackedStringArray()
		for _j in range(count):
			symbols.append(symbol)
	return symbols


func _clear_playback() -> void:
	_loaded = false
	_path_visible = false
	_ticks = 0
	_heads = PackedVector2Array()
	_lengths = PackedInt32Array()
	_times = PackedFloat64Array()
	_score_times = PackedFloat64Array()
	_scores = PackedInt32Array()
	_end_ms = 0.0
	_glide_end_ms = 0.0
	_final_score = 0
	visible = false


func _load(data: Dictionary) -> void:
	if _number(data, "v") != FORMAT_VERSION:
		return
	var cells: PackedInt32Array = _int_array(data.get("cells"))
	var path := str(data.get("path", ""))
	var symbols := decode_path(path)
	# decode_path returns nothing for malformed text too.
	if not path.is_empty() and symbols.is_empty():
		return
	var ticks := int(_number(data, "ticks", -1.0))
	_cols = int(_number(data, "cols"))
	_rows = int(_number(data, "rows"))
	if cells.size() < 2 or cells.size() % 2 != 0 or symbols.size() != ticks or _cols <= 0 or _rows <= 0:
		return
	var cuts: PackedInt32Array = _int_array(data.get("cuts"))
	var scores: PackedInt32Array = _int_array(data.get("scores"))
	var speeds: PackedInt32Array = _int_array(data.get("speeds"))
	var jumps: PackedInt32Array = _int_array(data.get("jumps"))
	var encoded := str(data.get("headings", ""))
	var headings := PackedByteArray() if encoded.is_empty() else Marshalls.base64_to_raw(encoded)
	var angled := 0
	for symbol in symbols:
		if symbol.to_upper() == "A":
			angled += 1
	if headings.size() != angled * 2:
		return
	# Malformed event lists would put the timeline out of order; reject them.
	if (
		not _valid_events(cuts, 2, 1, ticks)
		or not _valid_events(jumps, 3, 1, ticks)
		or not _valid_events(speeds, 2, 1, ticks)
		or not _valid_events(scores, 2, 0, 0x7fffffff)
		or (ticks > 0 and (speeds.is_empty() or speeds[0] != 1))
	):
		return
	for i in range(1, speeds.size(), 2):
		if speeds[i] <= 0:
			return
	var start_length := cells.size() / 2
	_base = start_length - 1
	_heads.resize(_base + ticks + 1)
	for i in range(start_length):
		_heads[_base - i] = Vector2(cells[i * 2], cells[i * 2 + 1])
	_lengths.resize(ticks + 1)
	_times.resize(ticks + 1)
	_lengths[0] = start_length
	_times[0] = 0.0
	var interval_code := 0
	var elapsed_code := 0
	var cut_i := 0
	var speed_i := 0
	var jump_i := 0
	var heading_i := 0
	for tick in range(1, ticks + 1):
		var symbol := symbols[tick - 1]
		var heading := 0
		if symbol.to_upper() == "A":
			heading = headings.decode_s16(heading_i)
			heading_i += 2
		var head := _step_head(_heads[_base + tick - 1], symbol, heading, _cols, _rows)
		if jump_i + 2 < jumps.size() and jumps[jump_i] == tick:
			head = _jump_head(jumps[jump_i + 1], jumps[jump_i + 2])
			jump_i += 3
		_heads[_base + tick] = head
		var length := _lengths[tick - 1] + (1 if symbol != symbol.to_upper() else 0)
		if cut_i + 1 < cuts.size() and cuts[cut_i] == tick:
			length = cuts[cut_i + 1]
			cut_i += 2
		_lengths[tick] = clampi(length, 1, _base + tick + 1)
		if speed_i + 1 < speeds.size() and speeds[speed_i] == tick:
			interval_code = speeds[speed_i + 1]
			speed_i += 2
		elapsed_code += interval_code
		_times[tick] = elapsed_code / 100.0
	_score_times.resize(scores.size() / 2)
	_scores.resize(scores.size() / 2)
	for i in range(_scores.size()):
		_score_times[i] = scores[i * 2] / 100.0
		_scores[i] = scores[i * 2 + 1]
	_ticks = ticks
	var end := _number(data, "end_ms")
	_glide_end_ms = maxf(_number(data, "glide_ms", end), _times[ticks])
	_end_ms = clampf(end, _times[ticks], _glide_end_ms)
	_final_score = int(_number(data, "score", 0.0 if _scores.is_empty() else float(_scores[-1])))
	_loaded = true


## Whether `events` holds whole entries of `stride` values whose keys (first
## values) increase strictly within [first, last].
static func _valid_events(events: PackedInt32Array, stride: int, first: int, last: int) -> bool:
	if events.size() % stride != 0:
		return false
	var previous := first - 1
	for i in range(0, events.size(), stride):
		if events[i] <= previous or events[i] > last:
			return false
		previous = events[i]
	return true


## A saved number, or `fallback` when it is missing or has the wrong type
## (converting an array or dictionary would raise a script error).
static func _number(data: Dictionary, key: String, fallback := 0.0) -> float:
	var value = data.get(key, fallback)
	return float(value) if value is int or value is float else fallback


static func _int_array(value) -> PackedInt32Array:
	if value is PackedInt32Array:
		return value
	if value is Array:
		return PackedInt32Array(value)
	return PackedInt32Array()


## Number of ghost ticks done by game-clock time t.
func _tick_at(t: float) -> int:
	return clampi(_times.bsearch(t + TIME_SLACK_MS, false) - 1, 0, _ticks)


## Path parameter of the ghost's head at time t. Like DaiDaiSnake, the worm
## glides from the previous tick's cells to the current ones until the next
## tick, so the head sits between heads[tick - 1] and heads[tick].
func _lead_at(t: float, tick: int) -> float:
	if tick <= 0:
		return 0.0
	var next_ms := _times[tick + 1] if tick < _ticks else _glide_end_ms
	var span := next_ms - _times[tick]
	# A recording cut off at its size limit has no time left for its last glide.
	var alpha := 0.0 if span <= 0.0 else clampf((t - _times[tick]) / span, 0.0, 1.0)
	return float(tick - 1) + alpha


## Path parameter of segment i at time t. Like DaiDaiSnake, a segment the worm
## grew this tick has no previous cell to glide from, so it holds its cell.
func _segment_at(lead: float, tick: int, i: int) -> float:
	if tick > 0 and i >= _lengths[tick - 1]:
		return float(tick - i)
	return lead - i


## Point on the recorded head path at parameter s (tick index, may be negative
## down to the starting tail), stepping across wrapped edges.
func _path_point(s: float) -> Vector2:
	var clamped := clampf(s, -float(_base), float(_ticks))
	var index := floori(clamped)
	var fraction := clamped - index
	var from := _heads[_base + index]
	if fraction <= 0.0 or index >= _ticks:
		return from
	var to := _heads[_base + index + 1]
	return from + DaiDaiRules.wrapped_delta(from, to, _cols, _rows) * fraction


func _yaw_at(lead: float) -> float:
	var index := clampi(ceili(lead), 1 - _base, _ticks)
	if _base + index - 1 < 0:
		return PI / 2.0
	var direction := DaiDaiRules.wrapped_delta(
		_heads[_base + index - 1], _heads[_base + index], _cols, _rows,
	)
	return atan2(direction.x, direction.y)


## Into [-0.5, size - 0.5): the cell-centred extent of the pond.
func _wrap(point: Vector2) -> Vector2:
	return Vector2(
		fposmod(point.x + 0.5, float(_cols)) - 0.5,
		fposmod(point.y + 0.5, float(_rows)) - 0.5,
	)


func _fill(instance: MultiMeshInstance3D, transforms: Array[Transform3D], colors: Array[Color]) -> void:
	var multimesh := instance.multimesh
	if multimesh.instance_count < transforms.size():
		multimesh.instance_count = maxi(transforms.size(), multimesh.instance_count * 2)
	for i in range(transforms.size()):
		multimesh.set_instance_transform(i, transforms[i])
		multimesh.set_instance_color(i, colors[i])
	multimesh.visible_instance_count = transforms.size()


func _multimesh_instance(node_name: String, segments: int) -> MultiMeshInstance3D:
	var sphere := SphereMesh.new()
	sphere.radius = 1.0
	sphere.height = 2.0
	sphere.radial_segments = segments
	sphere.rings = maxi(4, segments / 2)
	var material := StandardMaterial3D.new()
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.vertex_color_use_as_albedo = true
	material.albedo_color = Color.WHITE
	if reduced_quality:
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	else:
		material.roughness = 0.35
		material.emission_enabled = true
		material.emission = Color(0.16, 0.36, 0.46)
	sphere.material = material
	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_colors = true
	multimesh.mesh = sphere
	multimesh.instance_count = 64
	multimesh.visible_instance_count = 0
	var instance := MultiMeshInstance3D.new()
	instance.name = node_name
	instance.multimesh = multimesh
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(instance)
	return instance


## A populated head, body and eyes sharing the ghost's meshes and materials, for
## the startup shader warmup to draw out of sight. The ghost itself is untouched.
func make_warmup_copy() -> Node3D:
	var root := Node3D.new()
	root.name = "GhostWarmup"
	var spheres: Array[Transform3D] = []
	for i in range(3):
		var radius := HEAD_RADIUS if i == 0 else BODY_RADIUS
		spheres.append(Transform3D(Basis.from_scale(Vector3.ONE * radius), Vector3(0.0, 0.0, -i * DaiDaiRules.CELL)))
	root.add_child(_warmup_instance(_body, spheres, [HEAD_COLOR, BODY_COLOR, BODY_COLOR]))
	if _eyes != null:
		var eyes: Array[Transform3D] = []
		for eye in EYE_OFFSETS:
			eyes.append(Transform3D(Basis.from_scale(Vector3.ONE * EYE_RADIUS), eye))
		root.add_child(_warmup_instance(_eyes, eyes, [EYE_COLOR, EYE_COLOR]))
	return root


func _warmup_instance(
	source: MultiMeshInstance3D, transforms: Array[Transform3D], colors: Array[Color]
) -> MultiMeshInstance3D:
	var instance := MultiMeshInstance3D.new()
	instance.name = source.name
	instance.multimesh = source.multimesh.duplicate() as MultiMesh
	instance.cast_shadow = source.cast_shadow
	_fill(instance, transforms, colors)
	return instance
