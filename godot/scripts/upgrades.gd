extends RefCounted
class_name DaiDaiUpgrades

## Shed upgrades (蜕皮三选一): every shed offers OFFER_SIZE random cards and
## the picked one stays for the rest of the run. Pure run state; DaiDaiGame
## asks the helpers below when it applies magic, scoring and collisions.

const OFFER_SIZE := 3
const MAGNET_RADIUS_STEP := 0.6
const BOOST_BONUS_MS := 5000.0
const RAIN_BONUS_WAVES := 2
const LASER_RANGE_STEP := 0.5
const REGROW_BONUS := 3
const SWEET_BONUS := 2
const QUICK_MAGIC_THRESHOLD := 4
const DRAGONFLY_SCALE := 0.55
## max is the highest level; weight is the draw weight (rare cards are 1).
const CARDS: Array[Dictionary] = [
	{"id": "magnet", "icon": "🧲", "max": 2, "weight": 3},
	{"id": "shell", "icon": "🛡️", "max": 1, "weight": 1, "rare": true},
	{"id": "long_boost", "icon": "🔥", "max": 3, "weight": 3},
	{"id": "long_rain", "icon": "🌧️", "max": 2, "weight": 3},
	{"id": "long_laser", "icon": "💫", "max": 2, "weight": 3},
	{"id": "big_regrow", "icon": "🌿", "max": 2, "weight": 3},
	{"id": "sweet_beans", "icon": "🍯", "max": 3, "weight": 3},
	{"id": "frog_guard", "icon": "🐸", "max": 1, "weight": 2},
	{"id": "dragonfly_lure", "icon": "🪰", "max": 2, "weight": 2},
	{"id": "steady", "icon": "🐌", "max": 1, "weight": 2},
	{"id": "quick_magic", "icon": "✨", "max": 1, "weight": 1, "rare": true},
]

## Card id -> level for every card picked this run.
var levels := {}
## Card ids on offer; empty unless the player is choosing.
var offer: Array[String] = []
## The hard shell has a charge ready to absorb the next crash.
var shell_ready := false
var sheds := 0
## Offers earned by sheds while another offer was still open.
var pending_offers := 0
## Non-zero seeds (daily challenge) make offer n depend only on the seed, n and
## the earlier picks, so the same picks always see the same cards.
var run_seed := 0
var excluded: Array[String] = []
var rng := RandomNumberGenerator.new()


func start(seed_value: int = 0, excluded_ids: Array[String] = []) -> void:
	levels.clear()
	offer.clear()
	shell_ready = false
	sheds = 0
	pending_offers = 0
	run_seed = seed_value
	excluded = excluded_ids.duplicate()
	if run_seed == 0:
		rng.randomize()


static func card(id: String) -> Dictionary:
	for definition in CARDS:
		if definition["id"] == id:
			return definition
	return {}


func level(id: String) -> int:
	return int(levels.get(id, 0))


func is_choosing() -> bool:
	return not offer.is_empty()


func eligible() -> Array[String]:
	var ids: Array[String] = []
	for definition in CARDS:
		var id: String = definition["id"]
		if not excluded.has(id) and level(id) < int(definition["max"]):
			ids.append(id)
	return ids


## Called on every shed: recharges the shell. Rolling an offer is separate so
## versus and test runs can shed without one.
func on_shed() -> void:
	sheds += 1
	if level("shell") > 0:
		shell_ready = true


## Opens an offer for a shed, or queues it behind the one being chosen.
## Returns whether a new offer opened.
func request_offer() -> bool:
	if is_choosing():
		pending_offers += 1
		return false
	return not roll_offer().is_empty()


## After a pick, opens the next queued offer; returns whether one opened.
func open_pending_offer() -> bool:
	while pending_offers > 0 and not is_choosing():
		pending_offers -= 1
		roll_offer()
	return is_choosing()


## Draws up to OFFER_SIZE distinct eligible cards, weighted by rarity.
func roll_offer() -> Array[String]:
	if run_seed != 0:
		# Sheds still queued come after this offer's shed.
		rng.seed = hash([run_seed, sheds - pending_offers])
	var pool := eligible()
	offer.clear()
	while offer.size() < OFFER_SIZE and not pool.is_empty():
		var total := 0
		for id in pool:
			total += int(card(id)["weight"])
		var roll := rng.randi_range(1, total)
		for i in range(pool.size()):
			roll -= int(card(pool[i])["weight"])
			if roll <= 0:
				offer.append(pool[i])
				pool.remove_at(i)
				break
	return offer


## Takes offered card `index`; returns its id, or "" when nothing was taken.
func choose(index: int) -> String:
	if index < 0 or index >= offer.size():
		return ""
	var id := offer[index]
	offer.clear()
	levels[id] = level(id) + 1
	if id == "shell":
		shell_ready = true
	return id


func consume_shell() -> bool:
	if not shell_ready:
		return false
	shell_ready = false
	return true


## Picked cards in pool order.
func owned() -> Array[String]:
	var ids: Array[String] = []
	for definition in CARDS:
		if level(definition["id"]) > 0:
			ids.append(definition["id"])
	return ids


func pickup_radius() -> float:
	return DaiDaiRules.PICKUP_RADIUS + MAGNET_RADIUS_STEP * level("magnet")


func boost_bonus_ms() -> float:
	return BOOST_BONUS_MS * level("long_boost")


func rain_bonus_waves() -> int:
	return RAIN_BONUS_WAVES * level("long_rain")


func laser_scale() -> float:
	return 1.0 + LASER_RANGE_STEP * level("long_laser")


func regrow_bonus() -> int:
	return REGROW_BONUS * level("big_regrow")


func bean_bonus() -> int:
	return SWEET_BONUS * level("sweet_beans")


func combo_threshold() -> int:
	return QUICK_MAGIC_THRESHOLD if level("quick_magic") > 0 else DaiDaiRules.COMBO_THRESHOLD


func dragonfly_scale() -> float:
	return pow(DRAGONFLY_SCALE, level("dragonfly_lure"))


## Description parameters for a card's localized text.
static func text_params(id: String) -> Dictionary:
	match id:
		"long_boost":
			return {"sec": int(BOOST_BONUS_MS / 1000.0)}
		"long_rain":
			return {"n": RAIN_BONUS_WAVES}
		"long_laser":
			return {"pct": int(LASER_RANGE_STEP * 100.0)}
		"big_regrow":
			return {"n": REGROW_BONUS}
		"sweet_beans":
			return {"n": SWEET_BONUS}
		"quick_magic":
			return {"n": QUICK_MAGIC_THRESHOLD}
	return {}
