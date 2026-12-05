extends RefCounted
class_name DaiDaiDailyChallenge

## Rules, seeds and local records for the date-seeded daily challenge.
## Everyone playing on the same local date gets the same modifier, the same
## seeded bean/sky-drop/creature streams and therefore a comparable score.

const SECTION := "daily"
const MAX_STORED_DAYS := 62
const DEFAULT_SHED_EVERY := 20
const MODIFIERS: Array[String] = [
	"duo", "long", "rain", "fast_shed", "no_purple", "pond_party", "night", "autumn", "winter",
]
## Days before SEASON_RULES_FROM draw from the first LEGACY_MODIFIER_COUNT
## modifiers only, so dates played before the season rules existed keep the
## rule (and comparable bests) they always had.
const LEGACY_MODIFIER_COUNT := 6
const SEASON_RULES_FROM := 20261208
const MODIFIER_ICONS := {
	"duo": "🔴🔵",
	"long": "📏",
	"rain": "🌧️",
	"fast_shed": "🐍",
	"no_purple": "🚫🟣",
	"pond_party": "🐸",
	"night": "🌙",
	"autumn": "🍂",
	"winter": "❄️",
}
## Modifiers that are DaiDaiSeasons rules (dark night, leaves hiding beans, ice).
const SEASON_RULES: Array[String] = ["night", "autumn", "winter"]
## Share-text log codes: 0-4 are same-color magics (DaiDaiRules color order),
## followed by the mixed-color chains.
const MAGIC_EMOJI: Array[String] = ["🔴", "🔵", "🟢", "🟠", "🟣", "🌈", "🎶", "🎲"]
const CHAIN_CODES := {"rainbow": 5, "duet": 6, "mix": 7}
const MAX_SHARE_MAGICS := 12

var day_key := 0
var modifier := ""


func _init(key: int = 0) -> void:
	day_key = key if key > 0 else today_key()
	modifier = modifier_for(day_key)


static func date_key(date: Dictionary) -> int:
	return int(date["year"]) * 10000 + int(date["month"]) * 100 + int(date["day"])


static func today_key() -> int:
	return date_key(Time.get_date_dict_from_system())


static func previous_day(key: int) -> int:
	var unix := Time.get_unix_time_from_datetime_dict(
		{
			"year": key / 10000,
			"month": (key / 100) % 100,
			"day": key % 100,
			"hour": 12,
			"minute": 0,
			"second": 0,
		},
	)
	return date_key(Time.get_date_dict_from_unix_time(unix - 86400))


static func modifier_for(key: int) -> String:
	var picker := RandomNumberGenerator.new()
	picker.seed = key
	var count := MODIFIERS.size() if key >= SEASON_RULES_FROM else LEGACY_MODIFIER_COUNT
	return MODIFIERS[picker.randi_range(0, count - 1)]


static func magic_emojis(magics: Array[int]) -> String:
	var text := ""
	for i in range(mini(magics.size(), MAX_SHARE_MAGICS)):
		text += MAGIC_EMOJI[clampi(magics[i], 0, MAGIC_EMOJI.size() - 1)]
	return text


func seed_for(stream: String) -> int:
	return hash("daidai:%d:%s" % [day_key, stream])


func date_label() -> String:
	return "%02d/%02d" % [(day_key / 100) % 100, day_key % 100]


func modifier_icon() -> String:
	return MODIFIER_ICONS.get(modifier, "")


func allowed_colors() -> Array[int]:
	match modifier:
		"duo":
			return [0, 1]
		"no_purple":
			return [0, 1, 2, 3]
	return []


func start_length() -> int:
	return 30 if modifier == "long" else DaiDaiRules.START_LENGTH


func shed_every() -> int:
	return 10 if modifier == "fast_shed" else DEFAULT_SHED_EVERY


## DaiDaiGame._eat_bean checks this mid-tick, after the new head is pushed and
## before the tick's pending growth is consumed, so it sits one above the
## settled length to molt on exactly the shed_every()-th bean.
func shed_length() -> int:
	return start_length() + shed_every() + 1


func endless_rain() -> bool:
	return modifier == "rain"


## Multiplier for pond-creature spawn delays (pond party halves them).
func creature_schedule_scale() -> float:
	return 0.5 if modifier == "pond_party" else 1.0


## The DaiDaiSeasons rule for today ("" when the modifier is not seasonal).
func season_rule() -> String:
	return modifier if modifier in SEASON_RULES else ""


func read_record(store: DaiDaiProgressStore) -> Dictionary:
	var bests: Dictionary = store.get_value(SECTION, "bests", {})
	var last_day := int(store.get_value(SECTION, "last_day", 0))
	var streak := int(store.get_value(SECTION, "streak", 0))
	if last_day != day_key and last_day != previous_day(day_key):
		streak = 0
	return {
		"best": int(bests.get(str(day_key), 0)),
		"played": bests.has(str(day_key)),
		"streak": streak,
		"best_streak": int(store.get_value(SECTION, "best_streak", 0)),
	}


func record_result(store: DaiDaiProgressStore, score: int) -> Dictionary:
	var bests: Dictionary = (store.get_value(SECTION, "bests", {}) as Dictionary).duplicate()
	var day := str(day_key)
	var had_score := bests.has(day)
	var previous_best := int(bests.get(day, 0))
	var is_new_best := not had_score or score > previous_best
	if is_new_best:
		bests[day] = score
	var days := bests.keys()
	days.sort_custom(func(a, b) -> bool: return int(a) > int(b))
	for i in range(MAX_STORED_DAYS, days.size()):
		bests.erase(days[i])

	var last_day := int(store.get_value(SECTION, "last_day", 0))
	var streak := int(store.get_value(SECTION, "streak", 0))
	if last_day != day_key:
		streak = streak + 1 if last_day == previous_day(day_key) else 1
	streak = maxi(1, streak)
	var best_streak := maxi(streak, int(store.get_value(SECTION, "best_streak", 0)))

	store.set_value(SECTION, "bests", bests)
	store.set_value(SECTION, "last_day", day_key)
	store.set_value(SECTION, "streak", streak)
	store.set_value(SECTION, "best_streak", best_streak)
	store.save_section(SECTION)
	return {
		"best": int(bests[day]),
		"is_new_best": is_new_best,
		"streak": streak,
		"best_streak": best_streak,
	}
