extends RefCounted
class_name DaiDaiAchievements

## Local achievements. IDs are stable snake_case strings so they can later be
## mapped 1:1 onto Google Play Games / Xbox / Microsoft Store achievements.

signal unlocked(id: String)

const SECTION := "achievements"
const SKY_CATCH_WINDOW_MS := 1000.0
const DEFINITIONS: Array[Dictionary] = [
	{"id": "first_bean", "icon": "🐛", "goal": 1},
	{"id": "first_magic", "icon": "✨", "goal": 1},
	{"id": "first_shed", "icon": "🎉", "goal": 1},
	{"id": "first_daily", "icon": "📅", "goal": 1},
	{"id": "score_500", "icon": "⭐", "goal": 500},
	{"id": "score_2000", "icon": "🌟", "goal": 2000},
	{"id": "survive_5min", "icon": "⏱️", "goal": 300},
	{"id": "length_40", "icon": "📏", "goal": 40},
	{"id": "red_x8", "icon": "🔥", "goal": 8},
	{"id": "laser_10", "icon": "💫", "goal": 10},
	{"id": "green_5", "icon": "🌿", "goal": 5},
	{"id": "rain_20", "icon": "🌧️", "goal": 20},
	{"id": "purple_rescue", "icon": "💜", "goal": 1},
	{"id": "sky_catch", "icon": "🎯", "goal": 1},
	{"id": "pacifist_200", "icon": "🕊️", "goal": 200},
	{"id": "gold_10", "icon": "💰", "goal": 10},
	{"id": "all_magics", "icon": "🎨", "goal": 5},
	{"id": "first_chain", "icon": "🎶", "goal": 1},
	{"id": "rainbow_chain", "icon": "🌈", "goal": 1},
	{"id": "recipes_10", "icon": "📖", "goal": 10},
	{"id": "dragonfly_snack", "icon": "🪰", "goal": 1},
	{"id": "frog_scare", "icon": "🐸", "goal": 1},
	{"id": "oneup", "icon": "🍄", "goal": 1},
	{"id": "hard_500", "icon": "💀", "goal": 500},
	{"id": "beans_1000", "icon": "🏅", "goal": 1000},
	{"id": "daily_streak_7", "icon": "🗓️", "goal": 7},
	{"id": "ghost_beaten", "icon": "👻", "goal": 1},
	{"id": "timed_rank_s", "icon": "🏁", "goal": 1},
	{"id": "timed_clocks_5", "icon": "⏰", "goal": 5},
	{"id": "catfish_defeat", "icon": "🐟", "goal": 1},
	{"id": "catfish_3", "icon": "👑", "goal": 3},
	{"id": "mission_sweep", "icon": "🎯", "goal": 1},
	{"id": "secret_meteor", "icon": "🌠", "goal": 1, "secret": true},
]

var store: DaiDaiProgressStore
## Achievements are suspended while the god-mode cheat is active.
var suspended := false
## Daidai mode never dies, so score/length/survival goals do not count there.
var unlimited_lives := false
## Hard mode (one life, outside the daily challenge) for hard_500.
var hard_mode := false
## This run's combo log for the daily share text: see DaiDaiDailyChallenge.MAGIC_EMOJI.
var run_magics: Array[int] = []
var _unlocked: Dictionary = {}
var _progress: Dictionary = {}
var _magic_mask := 0
var _goals: Dictionary = {}
var _dirty := false
var _run_rain_beans := 0
var _run_gold := 0


func _init(progress_store: DaiDaiProgressStore) -> void:
	store = progress_store
	for definition in DEFINITIONS:
		_goals[definition["id"]] = int(definition["goal"])
	_unlocked = (store.get_value(SECTION, "unlocked", {}) as Dictionary).duplicate()
	_progress = (store.get_value(SECTION, "progress", {}) as Dictionary).duplicate()
	_magic_mask = int(store.get_value(SECTION, "magic_mask", 0))


func is_unlocked(id: String) -> bool:
	return _unlocked.has(id)


func unlocked_count() -> int:
	var count := 0
	for definition in DEFINITIONS:
		if _unlocked.has(definition["id"]):
			count += 1
	return count


func goal(id: String) -> int:
	return int(_goals.get(id, 1))


func progress_value(id: String) -> int:
	if _unlocked.has(id):
		return goal(id)
	return mini(int(_progress.get(id, 0)), goal(id))


func start_run() -> void:
	flush()
	suspended = false
	run_magics.clear()
	_run_rain_beans = 0
	_run_gold = 0


func record_bean(during_rain_magic: bool, sky_landed_age_ms: float = -1.0) -> void:
	if suspended:
		return
	_advance("first_bean", 1)
	_advance("beans_1000", int(_progress.get("beans_1000", 0)) + 1)
	if during_rain_magic:
		_run_rain_beans += 1
		_advance("rain_20", _run_rain_beans)
	if sky_landed_age_ms >= 0.0 and sky_landed_age_ms <= SKY_CATCH_WINDOW_MS:
		_advance("sky_catch", 1)


func record_gold() -> void:
	if suspended:
		return
	_run_gold += 1
	_advance("gold_10", _run_gold)


func record_shed() -> void:
	if suspended:
		return
	_advance("first_shed", 1)


## detail keys: "multiplier" (red), "converted" (green), "racing" (purple used
## while the shed heartbeat is racing). log is false for the half-strength
## magics a mixed-color chain fires; the chain itself is logged instead.
func record_magic(color_index: int, detail: Dictionary = {}, log: bool = true) -> void:
	if log:
		run_magics.append(color_index)
	if suspended:
		return
	_advance("first_magic", 1)
	var mask := _magic_mask | (1 << color_index)
	if mask != _magic_mask:
		_magic_mask = mask
		_dirty = true
	var seen := 0
	for i in range(DaiDaiRules.COLORS.size()):
		if _magic_mask & (1 << i):
			seen += 1
	_advance("all_magics", seen)
	match color_index:
		0:
			_advance("red_x8", int(detail.get("multiplier", 0)))
		2:
			_advance("green_5", int(detail.get("converted", 0)))
		4:
			if bool(detail.get("racing", false)):
				_advance("purple_rescue", 1)


func record_laser_hits(count: int) -> void:
	if suspended:
		return
	_advance("laser_10", count)


## kind is a DaiDaiRules.match_sequence kind; discovered is the recipe-book size.
func record_chain(kind: String, discovered: int) -> void:
	run_magics.append(int(DaiDaiDailyChallenge.CHAIN_CODES.get(kind, 5)))
	if suspended:
		return
	_advance("first_chain", 1)
	if kind == "rainbow":
		_advance("rainbow_chain", 1)
	_advance("recipes_10", discovered)


## One-shot events from other systems: dragonfly_snack, frog_scare, oneup, mission_sweep.
func record_event(id: String) -> void:
	if suspended:
		return
	_advance(id, goal(id))


func record_state(score: int, length: int, elapsed_seconds: int) -> void:
	if suspended or unlimited_lives:
		return
	_advance("score_500", score)
	_advance("score_2000", score)
	_advance("length_40", length)
	_advance("survive_5min", elapsed_seconds)
	if hard_mode:
		_advance("hard_500", score)
	if run_magics.is_empty():
		_advance("pacifist_200", score)


func record_daily_finished(streak: int) -> void:
	if suspended:
		return
	_advance("first_daily", 1)
	_advance("daily_streak_7", streak)


## run_clocks is how many clock beans this Time Attack run has eaten.
func record_clock_bean(run_clocks: int) -> void:
	if suspended:
		return
	_advance("timed_clocks_5", run_clocks)


func record_timed_finished(rank: String) -> void:
	if suspended:
		return
	if rank == "S":
		_advance("timed_rank_s", 1)


## The catfish king was driven off with the orange laser (counts across runs).
func record_catfish_defeat() -> void:
	if suspended:
		return
	_advance("catfish_defeat", 1)
	_advance("catfish_3", int(_progress.get("catfish_3", 0)) + 1)


func record_secret(id: String) -> void:
	record_event(id)


func flush() -> void:
	if not _dirty:
		return
	_dirty = false
	store.set_value(SECTION, "unlocked", _unlocked)
	store.set_value(SECTION, "progress", _progress)
	store.set_value(SECTION, "magic_mask", _magic_mask)
	store.save_section(SECTION)


func _advance(id: String, value: int) -> void:
	if _unlocked.has(id):
		return
	if value > int(_progress.get(id, 0)):
		_progress[id] = value
		_dirty = true
	if value < goal(id):
		return
	_unlocked[id] = int(Time.get_unix_time_from_system())
	_progress.erase(id)
	_dirty = true
	flush()
	unlocked.emit(id)
