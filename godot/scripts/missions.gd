extends RefCounted
class_name DaiDaiMissions

## Per-run missions: every single-player run rolls three small goals from
## different categories to steer players toward the pond's less-used
## mechanics. Completing one pays bonus score; completing all three pays the
## sweep reward (a 1UP in classic Normal mode, bonus score elsewhere).

signal completed(index: int)
signal swept

const MISSION_COUNT := 3
const TIER_EASY := 0
const TIER_NORMAL := 1
const TIER_HARD := 2
const SWEEP_BONUS := 150
const CATEGORIES: Array[String] = ["basic", "magic", "recipe", "creature"]
## goals are per tier: [Daidai, Normal / daily, Hard]. colors lists the bean
## colors a mission needs, so daily rules that remove them skip it.
const POOL: Array[Dictionary] = [
	{"id": "score", "icon": "⭐", "category": "basic", "goals": [200, 400, 700], "reward": 50},
	{"id": "shed", "icon": "🐍", "category": "basic", "goals": [1, 1, 2], "reward": 80},
	{
		"id": "gold", "icon": "💰", "category": "basic", "goals": [2, 4, 6], "reward": 60,
		"colors": [3],
	},
	{
		"id": "rain_beans", "icon": "🌧️", "category": "magic", "goals": [5, 8, 12],
		"reward": 80, "colors": [1], "skip_modifiers": ["rain"],
	},
	{
		"id": "red_boost", "icon": "🔥", "category": "magic", "goals": [2, 4, 4], "reward": 80,
		"colors": [0],
	},
	{
		"id": "laser", "icon": "💫", "category": "magic", "goals": [3, 6, 10], "reward": 70,
		"colors": [3],
	},
	{
		"id": "regrow", "icon": "🌿", "category": "magic", "goals": [3, 5, 8], "reward": 100,
		"colors": [2],
	},
	{
		"id": "purple_rescue", "icon": "💜", "category": "magic", "goals": [1, 1, 1],
		"reward": 100, "colors": [4],
	},
	{"id": "magics", "icon": "✨", "category": "magic", "goals": [2, 3, 4], "reward": 100},
	{"id": "duet", "icon": "🎶", "category": "recipe", "goals": [1, 1, 2], "reward": 100},
	{"id": "mix", "icon": "🎲", "category": "recipe", "goals": [1, 1, 2], "reward": 100},
	{
		"id": "rainbow", "icon": "🌈", "category": "recipe", "goals": [1, 1, 1], "reward": 150,
		"colors": [0, 1, 2, 3, 4],
	},
	{"id": "chains", "icon": "🎨", "category": "recipe", "goals": [2, 3, 4], "reward": 120},
	{"id": "dragonfly", "icon": "🪰", "category": "creature", "goals": [1, 2, 3], "reward": 80},
	{"id": "frog", "icon": "🐸", "category": "creature", "goals": [1, 1, 2], "reward": 80},
	{"id": "fish", "icon": "🐟", "category": "creature", "goals": [1, 2, 3], "reward": 60},
]

## This run's missions: {id, icon, category, goal, reward, progress, done}.
var missions: Array[Dictionary] = []
## Versus runs have no missions; god mode suspends progress like achievements.
var active := false
var suspended := false
var tier := TIER_NORMAL
var reward_scale := 1
var _last_ids: Array[String] = []
var _magic_colors := {}
## Reward handlers may complete further missions re-entrantly; pay the sweep once.
var _swept := false


static func definition(id: String) -> Dictionary:
	for candidate in POOL:
		if candidate["id"] == id:
			return candidate
	return {}


## Whether a mission can be completed under these bean colors (empty means all
## five) and daily modifier.
static func feasible(
	mission: Dictionary, mission_tier: int, allowed_colors: Array[int], modifier: String,
) -> bool:
	if modifier in mission.get("skip_modifiers", []):
		return false
	var colors: Array[int] = allowed_colors
	if colors.is_empty():
		colors = [0, 1, 2, 3, 4]
	for color in mission.get("colors", []):
		if not colors.has(int(color)):
			return false
	if mission["id"] == "magics":
		return colors.size() >= int(mission["goals"][mission_tier])
	return true


## Picks MISSION_COUNT missions from as many different categories, avoiding
## `avoid` ids when the category has another feasible choice. The result is
## ordered by category so the list reads the same every time.
static func roll(
	picker: RandomNumberGenerator,
	mission_tier: int,
	allowed_colors: Array[int] = [],
	modifier: String = "",
	avoid: Array[String] = [],
) -> Array[Dictionary]:
	var categories := CATEGORIES.duplicate()
	for i in range(categories.size() - 1, 0, -1):
		var j := picker.randi_range(0, i)
		var swap = categories[i]
		categories[i] = categories[j]
		categories[j] = swap
	var picked: Array[Dictionary] = []
	for category in categories:
		if picked.size() >= MISSION_COUNT:
			break
		var options: Array[Dictionary] = []
		var fresh: Array[Dictionary] = []
		for candidate in POOL:
			if (
				candidate["category"] == category
				and feasible(candidate, mission_tier, allowed_colors, modifier)
			):
				options.append(candidate)
				if not avoid.has(candidate["id"]):
					fresh.append(candidate)
		if not fresh.is_empty():
			options = fresh
		if options.is_empty():
			continue
		picked.append(options[picker.randi_range(0, options.size() - 1)])
	picked.sort_custom(
		func(a: Dictionary, b: Dictionary) -> bool:
			return CATEGORIES.find(a["category"]) < CATEGORIES.find(b["category"])
	)
	return picked


## Rolls this run's missions. Daily runs pass a date-seeded picker and no
## avoid list so everyone gets the same three.
func start(
	picker: RandomNumberGenerator,
	mission_tier: int,
	allowed_colors: Array[int] = [],
	modifier: String = "",
	avoid_repeats: bool = true,
) -> void:
	tier = clampi(mission_tier, TIER_EASY, TIER_HARD)
	reward_scale = 2 if tier == TIER_HARD else 1
	var avoid: Array[String] = []
	if avoid_repeats:
		avoid = _last_ids.duplicate()
	set_missions(roll(picker, tier, allowed_colors, modifier, avoid))


func set_missions(definitions: Array[Dictionary]) -> void:
	active = true
	suspended = false
	_swept = false
	_magic_colors.clear()
	missions.clear()
	_last_ids.clear()
	for mission in definitions:
		_last_ids.append(mission["id"])
		missions.append(
			{
				"id": mission["id"],
				"icon": mission["icon"],
				"category": mission["category"],
				"goal": int(mission["goals"][tier]),
				"reward": int(mission["reward"]) * reward_scale,
				"progress": 0,
				"done": false,
			},
		)


func clear() -> void:
	active = false
	missions.clear()


func sweep_bonus() -> int:
	return SWEEP_BONUS * reward_scale


func completed_count() -> int:
	var count := 0
	for mission in missions:
		if bool(mission["done"]):
			count += 1
	return count


func all_done() -> bool:
	return not missions.is_empty() and completed_count() == missions.size()


func has_progress() -> bool:
	for mission in missions:
		if int(mission["progress"]) > 0:
			return true
	return false


func has_mission(id: String) -> bool:
	return index_of(id) >= 0


func index_of(id: String) -> int:
	for i in range(missions.size()):
		if missions[i]["id"] == id:
			return i
	return -1


## Adds `amount` to a counting mission (beans, chains, creatures, ...).
func record(id: String, amount: int = 1) -> void:
	var index := index_of(id)
	if index >= 0 and amount > 0:
		_set_progress(index, int(missions[index]["progress"]) + amount)


## Raises a "reach this value" mission (score, red multiplier).
func record_max(id: String, value: int) -> void:
	var index := index_of(id)
	if index >= 0:
		_set_progress(index, value)


## detail keys follow DaiDaiAchievements.record_magic: multiplier (red),
## converted (green), racing (purple used while the heartbeat races).
func record_magic(color_index: int, detail: Dictionary = {}) -> void:
	if not active or suspended:
		return
	_magic_colors[color_index] = true
	record_max("magics", _magic_colors.size())
	match color_index:
		0:
			record_max("red_boost", int(detail.get("multiplier", 0)))
		2:
			record("regrow", int(detail.get("converted", 0)))
		4:
			if bool(detail.get("racing", false)):
				record("purple_rescue")


## kind is a DaiDaiRules.match_sequence kind.
func record_chain(kind: String) -> void:
	record(kind)
	record("chains")


func _set_progress(index: int, value: int) -> void:
	if not active or suspended:
		return
	var mission := missions[index]
	if bool(mission["done"]) or value <= int(mission["progress"]):
		return
	mission["progress"] = mini(value, int(mission["goal"]))
	if int(mission["progress"]) < int(mission["goal"]):
		return
	mission["done"] = true
	completed.emit(index)
	if all_done() and not _swept:
		_swept = true
		swept.emit()
