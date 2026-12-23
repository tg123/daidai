extends PanelContainer
class_name DaiDaiMissionPanel

## Top-left mission tracker: a compact "icon progress" list while playing and
## the full mission descriptions with rewards on the start, pause and
## game-over screens.

const MARGIN := 8.0
const TOP_BAR_HEIGHT := 42.0
const UTILITY_COLUMN := 58.0
const EXPANDED_WIDTH := 360.0
const DONE_COLOR := Color8(255, 221, 87)
const FLASH_COLOR := Color(1.8, 1.7, 0.9)

var hud: DaiDaiHUD
var tracker: DaiDaiMissions
var body: VBoxContainer
var title_label: Label
var rows: Array[Label] = []
var footer_label: Label
var expanded := false
var sweep_reward := ""
var reduced_quality := false
var _shown := false
var _requested_shown := false
var _min_top := 0.0
var _signature := ""


func setup(owner_hud: DaiDaiHUD, missions: DaiDaiMissions) -> void:
	hud = owner_hud
	tracker = missions
	name = "MissionPanel"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	reduced_quality = DaiDaiWebQuality.use_reduced_quality()
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.02, 0.08, 0.07, 0.72)
	style.set_corner_radius_all(10)
	style.set_border_width_all(1)
	style.border_color = Color(1.0, 0.87, 0.34, 0.45)
	style.content_margin_left = 10
	style.content_margin_right = 10
	style.content_margin_top = 6
	style.content_margin_bottom = 6
	add_theme_stylebox_override("panel", style)
	body = VBoxContainer.new()
	body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	body.add_theme_constant_override("separation", 2)
	add_child(body)
	title_label = _label(DONE_COLOR)
	body.add_child(title_label)
	for _i in range(DaiDaiMissions.MISSION_COUNT):
		var row := _label(Color.WHITE)
		rows.append(row)
		body.add_child(row)
	footer_label = _label(Color(1.0, 1.0, 1.0, 0.75))
	body.add_child(footer_label)
	visible = false
	# Resizes while gameplay is stopped skip the game's UI refresh, so re-lay out here.
	var parent := get_parent() as Control
	if parent != null and not parent.resized.is_connected(_on_parent_resized):
		parent.resized.connect(_on_parent_resized)


func _on_parent_resized() -> void:
	if tracker != null:
		refresh(_requested_shown, expanded, sweep_reward, _min_top)


## The recipe book and language menu open over the same corner on narrow
## screens; they toggle from several HUD paths, so this follows them per frame.
func _process(_delta: float) -> void:
	var should_show := _shown and not _menu_open()
	if visible != should_show:
		visible = should_show


func _menu_open() -> bool:
	return hud != null and (hud.recipe_book.visible or hud.language_menu.visible)


## shown hides the panel entirely; is_expanded switches to full descriptions.
## reward is the localized sweep reward ("🍄 1UP" or "+150"); min_top pushes the
## panel below another top-left line (the daily ghost pace) while it is shown.
func refresh(shown: bool, is_expanded: bool, reward: String, min_top := 0.0) -> void:
	_requested_shown = shown
	_min_top = min_top
	shown = shown and tracker.active and not tracker.missions.is_empty()
	expanded = is_expanded
	sweep_reward = reward
	var mobile := _is_mobile()
	var signature := "%s|%s|%s|%s|%s|%s|%s|%s" % [
		shown, expanded, reward, mobile, hud.i18n.get_locale(), _parent_size(), min_top,
		JSON.stringify(tracker.missions),
	]
	if signature == _signature:
		return
	_signature = signature
	_shown = shown
	visible = shown and not _menu_open()
	if not shown:
		return
	var font_size := (12 if expanded else 11) if mobile else (15 if expanded else 14)
	var width := _expanded_width()
	title_label.visible = expanded
	title_label.text = "%s  %d/%d" % [
		hud.translate("mission.title"), tracker.completed_count(), tracker.missions.size(),
	]
	for i in range(rows.size()):
		var row := rows[i]
		row.visible = i < tracker.missions.size()
		if not row.visible:
			continue
		var mission := tracker.missions[i]
		row.text = row_text(mission, expanded)
		row.add_theme_color_override(
			"font_color", DONE_COLOR if bool(mission["done"]) else Color.WHITE,
		)
	footer_label.visible = expanded
	footer_label.text = (
		"🏅 ✅" if tracker.all_done() else hud.translate("mission.sweepReward", {"reward": reward})
	)
	for label in [title_label, footer_label] + rows:
		(label as Label).add_theme_font_size_override("font_size", font_size)
		(label as Label).autowrap_mode = (
			TextServer.AUTOWRAP_WORD_SMART if expanded else TextServer.AUTOWRAP_OFF
		)
		(label as Label).custom_minimum_size = Vector2(width - 20.0 if expanded else 0.0, 0.0)
	_layout()


func row_text(mission: Dictionary, full: bool) -> String:
	var done := bool(mission["done"])
	var progress := "✅" if done else "%d/%d" % [int(mission["progress"]), int(mission["goal"])]
	if not full:
		return "%s %s" % [mission["icon"], progress]
	return "%s %s  %s · +%d" % [
		mission["icon"], mission_text(mission), progress, int(mission["reward"]),
	]


func mission_text(mission: Dictionary) -> String:
	return hud.translate("mission.%s" % mission["id"], {"n": int(mission["goal"])})


## Pulses a freshly completed row (skipped on reduced-quality Web devices).
func flash(index: int) -> void:
	if reduced_quality or index < 0 or index >= rows.size() or not is_inside_tree():
		return
	var row := rows[index]
	row.modulate = FLASH_COLOR
	var tween := create_tween()
	tween.tween_property(row, "modulate", Color.WHITE, 0.8)


func _layout() -> void:
	size = Vector2.ZERO
	reset_size()
	position = Vector2(MARGIN, maxf(TOP_BAR_HEIGHT + MARGIN, _min_top))


func _expanded_width() -> float:
	return minf(EXPANDED_WIDTH, _parent_size().x - 2.0 * MARGIN - UTILITY_COLUMN)


func _parent_size() -> Vector2:
	var parent := get_parent() as Control
	return parent.size if parent != null else Vector2(1280.0, 720.0)


func _is_mobile() -> bool:
	return _parent_size().x <= 720.0 or DaiDaiWebQuality.has_coarse_pointer()


func _label(color: Color) -> Label:
	var label := Label.new()
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_color_override("font_color", color)
	label.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.85))
	label.add_theme_constant_override("shadow_offset_x", 1)
	label.add_theme_constant_override("shadow_offset_y", 1)
	return label
