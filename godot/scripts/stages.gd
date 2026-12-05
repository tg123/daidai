extends RefCounted
class_name DaiDaiStages

## Terrain stages (关卡地形): a separate single-player mode of themed ponds with
## lotus leaves / rocks, waterweed, whirlpool pairs, currents and narrow
## bridges. Each stage has a goal; clearing it unlocks the next one.
##
## Layouts are generated from relative positions plus a per-size seed, so every
## grid (desktop, phone portrait/landscape, the headless test pond) gets the
## same design scaled to fit. build_layout() keeps the worm's start lane, the
## whirlpool exits and the bridges clear, and marks pockets the worm cannot
## reach so nothing spawns there; validate_layout() checks those rules.

const SECTION := "stages"
const LIVES := 3
const SOLID_ROCK := 0
const SOLID_LOTUS := 1
## Start lane kept free of terrain: cells behind/ahead of the head and to the sides.
const SAFE_BEHIND := 6
const SAFE_AHEAD := 7
const SAFE_SIDE := 2
## No rock within this distance of a whirlpool, so a worm leaving one in any
## direction always gets a couple of free ticks.
const WHIRLPOOL_CLEARANCE := 3.5
const MIN_REACHABLE_SHARE := 0.6
## Goals: "beans" eaten, "score" reached or worm "length" reached. A length goal
## raises shed_length so molting never undoes the progress.
const STAGES: Array[Dictionary] = [
	{"id": "lotus", "icon": "🪷", "goal": "beans", "target": 20},
	{"id": "weeds", "icon": "🌿", "goal": "score", "target": 200},
	{"id": "whirlpools", "icon": "🌀", "goal": "beans", "target": 30},
	{"id": "rapids", "icon": "🌊", "goal": "score", "target": 350},
	{"id": "bridges", "icon": "🌉", "goal": "length", "target": 30, "shed_length": 40},
	{"id": "grand", "icon": "🏞️", "goal": "score", "target": 600},
]
const GOAL_ICONS := {"beans": "🫘", "score": "⭐", "length": "📏"}

var index := 0


func _init(stage_index: int = 0) -> void:
	index = clampi(stage_index, 0, STAGES.size() - 1)


func definition() -> Dictionary:
	return STAGES[index]


func id() -> String:
	return str(STAGES[index]["id"])


func icon() -> String:
	return str(STAGES[index]["icon"])


func goal_kind() -> String:
	return str(STAGES[index]["goal"])


func target() -> int:
	return int(STAGES[index]["target"])


func shed_length(default_length: int) -> int:
	return int(STAGES[index].get("shed_length", default_length))


func is_last() -> bool:
	return index == STAGES.size() - 1


func goal_value(score: int, beans: int, length: int) -> int:
	match goal_kind():
		"score":
			return score
		"length":
			return length
	return beans


func goal_reached(score: int, beans: int, length: int) -> bool:
	return goal_value(score, beans, length) >= target()


func build(cols: int, rows: int) -> Dictionary:
	return build_layout(index, cols, rows)


# ── Records ──────────────────────────────────────────────────────────────────

static func is_cleared(store: DaiDaiProgressStore, stage_index: int) -> bool:
	if stage_index < 0 or stage_index >= STAGES.size():
		return false
	var cleared: Dictionary = store.get_value(SECTION, "cleared", {})
	return cleared.has(str(STAGES[stage_index]["id"]))


static func is_unlocked(store: DaiDaiProgressStore, stage_index: int) -> bool:
	if stage_index < 0 or stage_index >= STAGES.size():
		return false
	return stage_index == 0 or is_cleared(store, stage_index - 1)


static func cleared_count(store: DaiDaiProgressStore) -> int:
	var count := 0
	for i in range(STAGES.size()):
		if is_cleared(store, i):
			count += 1
	return count


## {"best": best score, "best_time": fastest clear in seconds or -1, "cleared": bool}
static func read_record(store: DaiDaiProgressStore, stage_index: int) -> Dictionary:
	var key := str(STAGES[stage_index]["id"])
	var cleared: Dictionary = store.get_value(SECTION, "cleared", {})
	var bests: Dictionary = store.get_value(SECTION, "best", {})
	return {
		"best": int(bests.get(key, 0)),
		"best_time": int(cleared.get(key, -1)),
		"cleared": cleared.has(key),
	}


func record_result(
	store: DaiDaiProgressStore, score: int, seconds: int, cleared: bool,
) -> Dictionary:
	var key := id()
	var bests: Dictionary = (store.get_value(SECTION, "best", {}) as Dictionary).duplicate()
	var clears: Dictionary = (store.get_value(SECTION, "cleared", {}) as Dictionary).duplicate()
	var first_clear := cleared and not clears.has(key)
	var new_best_time := cleared and (first_clear or seconds < int(clears[key]))
	if new_best_time:
		clears[key] = seconds
	if score > int(bests.get(key, 0)):
		bests[key] = score
	store.set_value(SECTION, "best", bests)
	store.set_value(SECTION, "cleared", clears)
	store.save_section(SECTION)
	return {
		"first_clear": first_clear,
		"new_best_time": new_best_time,
		"best": int(bests.get(key, 0)),
		"best_time": int(clears.get(key, -1)),
		"unlocked_next": first_clear and not is_last(),
	}


# ── Layouts ──────────────────────────────────────────────────────────────────

## Layout dictionary:
##   start: Vector2i, start_direction: Vector2
##   solid: {Vector2i: SOLID_ROCK | SOLID_LOTUS}   blocks the worm (and lasers)
##   weed: {Vector2i: true}                        slows the worm down
##   current: {Vector2i: Vector2}                  pushes/speeds the worm along
##   bridges: {Vector2i: bool horizontal_wall}     2-wide gaps through rock walls
##   whirlpools: [{"cell": Vector2i, "partner": int, "pair": int}]
##   unreachable: {Vector2i: true}                 free cells cut off from the start
static func build_layout(stage_index: int, cols: int, rows: int) -> Dictionary:
	var layout := {
		"cols": cols,
		"rows": rows,
		"start": Vector2i(floori(cols / 2.0), floori(rows / 2.0)),
		"start_direction": Vector2.RIGHT,
		"solid": {},
		"weed": {},
		"current": {},
		"bridges": {},
		"whirlpools": [],
		"unreachable": {},
	}
	var stage_id := str(STAGES[clampi(stage_index, 0, STAGES.size() - 1)]["id"])
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("daidai-stage:%s:%dx%d" % [stage_id, cols, rows])
	match stage_id:
		"lotus":
			_scatter(layout, rng, 6, 0.8, 0.45)
		"weeds":
			var patches := maxi(4, int(cols * rows / 220.0))
			for i in range(patches):
				var center := Vector2(
					rng.randf_range(0.0, cols - 1.0), rng.randf_range(0.0, rows - 1.0)
				)
				_weed_patch(layout, center, rng.randf_range(2.0, 3.6), rng.randf_range(1.6, 3.0))
			_scatter(layout, rng, 9, 0.3, 0.0)
		"whirlpools":
			_whirlpool_pair(layout, Vector2(0.2, 0.2), Vector2(0.8, 0.8))
			_whirlpool_pair(layout, Vector2(0.8, 0.2), Vector2(0.2, 0.8))
			_scatter(layout, rng, 7, 0.5, 0.3)
		"rapids":
			var band := maxi(3, roundi(rows * 0.12))
			_current_band(layout, roundi(rows * 0.22), band, Vector2.RIGHT)
			_current_band(layout, roundi(rows * 0.7), band, Vector2.LEFT)
			_scatter(layout, rng, 8, 0.5, 0.2)
		"bridges":
			var top := roundi(rows * 0.25)
			var bottom := roundi(rows * 0.75)
			var vertical := cols >= 36
			var verticals: Array[int] = []
			if vertical:
				verticals = [roundi(cols * 0.22), roundi(cols * 0.78)]
			for line in [top, bottom]:
				var gaps: Array[int] = [roundi(cols * 0.36), roundi(cols * 0.64) - 1]
				if not vertical:
					gaps = [roundi(cols * 0.25), roundi(cols * 0.75) - 1]
				_wall(layout, true, line, gaps)
			var vertical_gaps: Array[int] = [roundi(rows * 0.5) - 3, 0]
			for line in verticals:
				_wall(layout, false, line, vertical_gaps)
		"grand":
			_whirlpool_pair(layout, Vector2(0.15, 0.15), Vector2(0.85, 0.85))
			_current_band(layout, roundi(rows * 0.62), maxi(2, roundi(rows * 0.08)), Vector2.RIGHT)
			_weed_patch(layout, Vector2(cols * 0.78, rows * 0.25), 3.0, 2.2)
			_weed_patch(layout, Vector2(cols * 0.22, rows * 0.8), 3.0, 2.2)
			_scatter(layout, rng, 7, 0.55, 0.35)
	_mark_unreachable(layout)
	return layout


## Problems that would make a layout unfair on this grid; empty when it is fine.
static func validate_layout(layout: Dictionary) -> Array[String]:
	var problems: Array[String] = []
	var cols := int(layout["cols"])
	var rows := int(layout["rows"])
	var solid: Dictionary = layout["solid"]
	var start: Vector2i = layout["start"]
	for dx in range(-SAFE_BEHIND, SAFE_AHEAD + 1):
		for dy in range(-SAFE_SIDE, SAFE_SIDE + 1):
			var cell := _wrap(start + Vector2i(dx, dy), cols, rows)
			for key in ["solid", "weed", "current"]:
				if (layout[key] as Dictionary).has(cell):
					problems.append("%s in the start lane at %s" % [key, cell])
	var whirlpools: Array = layout["whirlpools"]
	if whirlpools.size() % 2 != 0:
		problems.append("whirlpools come in pairs")
	for i in range(whirlpools.size()):
		var whirlpool: Dictionary = whirlpools[i]
		var partner := int(whirlpool["partner"])
		if partner < 0 or partner >= whirlpools.size() or int(whirlpools[partner]["partner"]) != i:
			problems.append("whirlpool %d has no partner" % i)
		for cell in solid:
			if _distance(cell, whirlpool["cell"], cols, rows) < WHIRLPOOL_CLEARANCE:
				problems.append("rock %s crowds whirlpool %d" % [cell, i])
	for cell in layout["bridges"]:
		if solid.has(cell):
			problems.append("bridge %s is blocked" % [cell])
	var free := 0
	var reachable := 0
	for x in range(cols):
		for y in range(rows):
			var cell := Vector2i(x, y)
			if solid.has(cell):
				continue
			free += 1
			if not (layout["unreachable"] as Dictionary).has(cell):
				reachable += 1
	if reachable < free * MIN_REACHABLE_SHARE:
		problems.append("only %d of %d free cells are reachable" % [reachable, free])
	if reachable < DaiDaiRules.BEAN_COUNT * 6:
		problems.append("too little room for beans: %d" % reachable)
	return problems


static func _scatter(
	layout: Dictionary, rng: RandomNumberGenerator, spacing: int, lotus_share: float,
	cluster_chance: float,
) -> void:
	var cols := int(layout["cols"])
	var rows := int(layout["rows"])
	for gx in range(0, cols, spacing):
		for gy in range(0, rows, spacing):
			var cell := Vector2i(
				gx + rng.randi_range(1, spacing - 2), gy + rng.randi_range(1, spacing - 2)
			)
			var kind := SOLID_LOTUS if rng.randf() < lotus_share else SOLID_ROCK
			_add_solid(layout, cell, kind)
			if rng.randf() < cluster_chance:
				var offsets: Array[Vector2i] = [
					Vector2i.RIGHT, Vector2i.LEFT, Vector2i.DOWN, Vector2i.UP,
				]
				_add_solid(layout, cell + offsets[rng.randi_range(0, 3)], kind)


static func _weed_patch(layout: Dictionary, center: Vector2, radius_x: float, radius_y: float) -> void:
	for x in range(floori(center.x - radius_x), ceili(center.x + radius_x) + 1):
		for y in range(floori(center.y - radius_y), ceili(center.y + radius_y) + 1):
			var offset := Vector2((x - center.x) / radius_x, (y - center.y) / radius_y)
			if offset.length_squared() > 1.0:
				continue
			var cell := _wrap(Vector2i(x, y), int(layout["cols"]), int(layout["rows"]))
			if not _in_start_lane(layout, cell) and not (layout["solid"] as Dictionary).has(cell):
				layout["weed"][cell] = true


static func _current_band(layout: Dictionary, first_row: int, height: int, direction: Vector2) -> void:
	var cols := int(layout["cols"])
	var rows := int(layout["rows"])
	for y in range(first_row, first_row + height):
		for x in range(cols):
			var cell := _wrap(Vector2i(x, y), cols, rows)
			if not _in_start_lane(layout, cell) and not (layout["solid"] as Dictionary).has(cell):
				layout["current"][cell] = direction


static func _whirlpool_pair(layout: Dictionary, a: Vector2, b: Vector2) -> void:
	var cols := int(layout["cols"])
	var rows := int(layout["rows"])
	var whirlpools: Array = layout["whirlpools"]
	var first := whirlpools.size()
	var pair := floori(first / 2.0)
	for i in range(2):
		var relative := a if i == 0 else b
		whirlpools.append(
			{
				"cell": Vector2i(roundi(relative.x * (cols - 1)), roundi(relative.y * (rows - 1))),
				"partner": first + 1 - i,
				"pair": pair,
			},
		)


## A full-length rock wall along row (horizontal) or column `line`; each entry in
## `gaps` opens a two-cell bridge starting there.
static func _wall(layout: Dictionary, horizontal: bool, line: int, gaps: Array[int]) -> void:
	var cols := int(layout["cols"])
	var rows := int(layout["rows"])
	var length := cols if horizontal else rows
	var bridge_cells := {}
	for gap in gaps:
		for k in range(2):
			bridge_cells[posmod(gap + k, length)] = true
	for t in range(length):
		var cell := _wrap(Vector2i(t, line) if horizontal else Vector2i(line, t), cols, rows)
		if bridge_cells.has(t):
			(layout["solid"] as Dictionary).erase(cell)
			layout["bridges"][cell] = horizontal
		else:
			_add_solid(layout, cell, SOLID_ROCK)


static func _add_solid(layout: Dictionary, cell: Vector2i, kind: int) -> void:
	var cols := int(layout["cols"])
	var rows := int(layout["rows"])
	cell = _wrap(cell, cols, rows)
	if _in_start_lane(layout, cell) or (layout["bridges"] as Dictionary).has(cell):
		return
	for whirlpool in layout["whirlpools"]:
		if _distance(cell, whirlpool["cell"], cols, rows) < WHIRLPOOL_CLEARANCE:
			return
	layout["solid"][cell] = kind
	(layout["weed"] as Dictionary).erase(cell)
	(layout["current"] as Dictionary).erase(cell)


static func _in_start_lane(layout: Dictionary, cell: Vector2i) -> bool:
	var cols := int(layout["cols"])
	var rows := int(layout["rows"])
	var start: Vector2i = layout["start"]
	var half_cols := floori(cols / 2.0)
	var half_rows := floori(rows / 2.0)
	var dx := posmod(cell.x - start.x + half_cols, cols) - half_cols
	var dy := posmod(cell.y - start.y + half_rows, rows) - half_rows
	return dx >= -SAFE_BEHIND and dx <= SAFE_AHEAD and absi(dy) <= SAFE_SIDE


## Flood-fills the torus from the start (whirlpools link their pair) and marks
## free cells the worm can never reach, so beans and drops skip them.
static func _mark_unreachable(layout: Dictionary) -> void:
	var cols := int(layout["cols"])
	var rows := int(layout["rows"])
	var solid: Dictionary = layout["solid"]
	var links := {}
	for whirlpool in layout["whirlpools"]:
		links[whirlpool["cell"]] = (layout["whirlpools"][int(whirlpool["partner"])] as Dictionary)["cell"]
	var seen := {layout["start"]: true}
	var queue: Array[Vector2i] = [layout["start"]]
	var steps: Array[Vector2i] = [Vector2i.RIGHT, Vector2i.LEFT, Vector2i.DOWN, Vector2i.UP]
	while not queue.is_empty():
		var cell: Vector2i = queue.pop_back()
		var next_cells: Array[Vector2i] = []
		for step in steps:
			next_cells.append(_wrap(cell + step, cols, rows))
		if links.has(cell):
			next_cells.append(links[cell])
		for next in next_cells:
			if seen.has(next) or solid.has(next):
				continue
			seen[next] = true
			queue.append(next)
	for x in range(cols):
		for y in range(rows):
			var cell := Vector2i(x, y)
			if not solid.has(cell) and not seen.has(cell):
				layout["unreachable"][cell] = true


static func _wrap(cell: Vector2i, cols: int, rows: int) -> Vector2i:
	return Vector2i(posmod(cell.x, cols), posmod(cell.y, rows))


static func _distance(a: Vector2i, b: Vector2i, cols: int, rows: int) -> float:
	return DaiDaiRules.wrapped_delta(Vector2(a), Vector2(b), cols, rows).length()
