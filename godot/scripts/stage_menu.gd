extends Control
class_name DaiDaiStageMenu

## The 🗺️ Stages picker: lists the classic pond and every terrain stage with its
## goal, best clear time and lock state. Lives under DaiDaiMetaUI and adds its
## button to the meta menu row, so it follows the menu's single-player rules.
## Opens with the button (mouse / touch) or the L key; there is no gamepad
## shortcut to open it, but inside the picker the D-pad / stick, A and B work
## alongside arrows / WASD, Enter and Esc.

const STICK_FIRE := 0.6
const STICK_REARM := 0.3

signal toggled(open: bool)

var game: DaiDaiGame
var meta: DaiDaiMetaUI
var stages_button: Button
var overlay: ColorRect
var panel: PanelContainer
var title_label: Label
var close_button: Button
var scroll: ScrollContainer
var list: VBoxContainer
var rows: Array[Button] = []
## 0 is the classic pond; 1.. are DaiDaiStages.STAGES entries.
var cursor := 0
var _locale := ""
var _stick_armed := true


func setup(owner_game: DaiDaiGame) -> void:
	game = owner_game
	meta = game.meta_ui
	name = "StageMenu"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_build()
	meta.overlays.append(overlay)
	meta.state_updated.connect(_on_state_updated)
	resized.connect(_layout)
	_refresh_texts()
	_layout()


func is_open() -> bool:
	return overlay != null and overlay.visible


func toggle() -> void:
	if is_open():
		close()
	else:
		open()


func open() -> void:
	if is_open() or not stages_button.visible:
		return
	meta.close_wall()
	game.hud._close_recipe_book()
	cursor = game.stage.index + 1 if game.stage != null else 0
	_rebuild()
	overlay.visible = true
	scroll.scroll_vertical = 0
	meta.refresh()
	toggled.emit(true)


func close() -> void:
	if not is_open():
		return
	overlay.visible = false
	meta.refresh()
	toggled.emit(false)


func move_cursor(step: int) -> void:
	cursor = posmod(cursor + step, rows.size())
	_refresh_rows()
	scroll.ensure_control_visible(rows[cursor])


## Starts the row under the cursor; locked stages only shake their lock.
func choose(row: int = -1) -> void:
	if row >= 0:
		cursor = row
	var stage_index := cursor - 1
	if stage_index >= 0 and not DaiDaiStages.is_unlocked(game.progress, stage_index):
		game.audio.play("hit")
		meta.show_toast(_t("stage.locked"))
		return
	close()
	game.set_stage_mode(stage_index)


func _unhandled_input(event: InputEvent) -> void:
	if is_open():
		if _handle_overlay_input(event):
			get_viewport().set_input_as_handled()
		return
	if (
		event is InputEventKey and event.pressed and not event.echo
		and (event as InputEventKey).keycode == KEY_L
		and meta.menu_row.visible and stages_button.visible
	):
		stages_button.pressed.emit()
		get_viewport().set_input_as_handled()


func _handle_overlay_input(event: InputEvent) -> bool:
	if event is InputEventKey:
		var key := event as InputEventKey
		if not key.pressed:
			return true
		match key.keycode:
			KEY_ESCAPE, KEY_BACKSPACE, KEY_L:
				if not key.echo:
					close()
			KEY_ENTER, KEY_KP_ENTER, KEY_SPACE:
				if not key.echo:
					choose()
			KEY_UP, KEY_W, KEY_LEFT, KEY_A:
				move_cursor(-1)
			KEY_DOWN, KEY_S, KEY_RIGHT, KEY_D:
				move_cursor(1)
		return true
	if event is InputEventJoypadButton:
		if not event.pressed:
			return true
		match (event as InputEventJoypadButton).button_index:
			JOY_BUTTON_A, JOY_BUTTON_START:
				choose()
			JOY_BUTTON_B, JOY_BUTTON_BACK:
				close()
			JOY_BUTTON_DPAD_UP, JOY_BUTTON_DPAD_LEFT:
				move_cursor(-1)
			JOY_BUTTON_DPAD_DOWN, JOY_BUTTON_DPAD_RIGHT:
				move_cursor(1)
		return true
	if event is InputEventJoypadMotion:
		var motion := event as InputEventJoypadMotion
		if motion.axis == JOY_AXIS_LEFT_Y:
			if absf(motion.axis_value) < STICK_REARM:
				_stick_armed = true
			elif _stick_armed and absf(motion.axis_value) >= STICK_FIRE:
				_stick_armed = false
				move_cursor(1 if motion.axis_value > 0.0 else -1)
		return true
	return event is InputEventScreenTouch or event is InputEventScreenDrag


func _on_state_updated(state: Dictionary) -> void:
	# Like the daily challenge: single-player, offered before a run starts or after it ends.
	stages_button.visible = (
		not bool(state.get("versus", false))
		and (not bool(state["has_started"]) or bool(state["game_over"]))
	)
	if is_open() and (not stages_button.visible or not bool(state["paused"]) and not bool(state["game_over"])):
		close()
	if game.hud.i18n.get_locale() != _locale:
		_refresh_texts()
		if is_open():
			_rebuild()


func _refresh_texts() -> void:
	_locale = game.hud.i18n.get_locale()
	var glyph := "" if meta.is_gamepad() else meta.shortcut_glyph("", "L")
	stages_button.text = glyph + _t("menu.stages")
	title_label.text = _t("menu.stages")


func _rebuild() -> void:
	_refresh_texts()
	for child in list.get_children():
		child.free()
	rows.clear()
	rows.append(_row_button("ClassicRow", "🐛  " + _t("stage.classic"), _t("stage.classicDesc")))
	for i in range(DaiDaiStages.STAGES.size()):
		var stage := DaiDaiStages.new(i)
		var record := DaiDaiStages.read_record(game.progress, i)
		var unlocked := DaiDaiStages.is_unlocked(game.progress, i)
		var heading := "%s  %d · %s" % [
			stage.icon() if unlocked else "🔒", i + 1, _t("stage.%s.name" % stage.id()),
		]
		var detail := "%s  %s" % [goal_text(stage), _t("stage.%s.desc" % stage.id())]
		if bool(record["cleared"]):
			heading += "   ✅ ⏱️ %s" % time_text(int(record["best_time"]))
		elif int(record["best"]) > 0:
			heading += "   ⭐ %d" % int(record["best"])
		var row := _row_button("Stage%d" % (i + 1), heading, detail)
		row.modulate = Color.WHITE if unlocked else Color(1.0, 1.0, 1.0, 0.5)
		rows.append(row)
	for i in range(rows.size()):
		var row_index := i
		rows[i].pressed.connect(func() -> void: choose(row_index))
		list.add_child(rows[i])
	cursor = clampi(cursor, 0, rows.size() - 1)
	_refresh_rows()


func goal_text(stage: DaiDaiStages) -> String:
	return "%s %s" % [
		DaiDaiStages.GOAL_ICONS.get(stage.goal_kind(), "🎯"),
		_t("stage.goal.%s" % stage.goal_kind(), {"n": stage.target()}),
	]


static func time_text(seconds: int) -> String:
	return "%d:%02d" % [floori(seconds / 60.0), seconds % 60]


func _refresh_rows() -> void:
	for i in range(rows.size()):
		var style := rows[i].get_theme_stylebox("normal") as StyleBoxFlat
		style.border_color = Color8(255, 221, 87) if i == cursor else Color(1.0, 1.0, 1.0, 0.25)
		style.set_border_width_all(3 if i == cursor else 1)


func _row_button(node_name: String, heading: String, detail: String) -> Button:
	var button := Button.new()
	button.name = node_name
	button.focus_mode = Control.FOCUS_NONE
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	button.text = "%s\n%s" % [heading, detail]
	button.add_theme_font_size_override("font_size", 15)
	var normal := meta._pill_style(Color(0.06, 0.2, 0.18, 0.95), 12, Color(1.0, 1.0, 1.0, 0.25))
	normal.content_margin_left = 14
	normal.content_margin_right = 14
	normal.content_margin_top = 8
	normal.content_margin_bottom = 8
	button.add_theme_stylebox_override("normal", normal)
	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = normal.bg_color.lightened(0.12)
	button.add_theme_stylebox_override("hover", hover)
	button.add_theme_stylebox_override("pressed", hover)
	button.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return button


func _t(key: String, params: Dictionary = {}) -> String:
	return game.hud.translate(key, params)


func _build() -> void:
	stages_button = meta.add_menu_button(
		"StagesButton", Color(0.16, 0.4, 0.2, 0.94), meta.achievements_button
	)
	stages_button.pressed.connect(toggle)

	overlay = ColorRect.new()
	overlay.name = "StagesOverlay"
	overlay.color = Color(0.0, 0.0, 0.0, 0.6)
	overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	overlay.visible = false
	add_child(overlay)
	panel = PanelContainer.new()
	var panel_style := meta._pill_style(Color(0.03, 0.1, 0.09, 0.96), 14, Color(0.82, 1.0, 0.94, 0.6))
	panel_style.content_margin_left = 14
	panel_style.content_margin_right = 14
	panel_style.content_margin_top = 10
	panel_style.content_margin_bottom = 12
	panel.add_theme_stylebox_override("panel", panel_style)
	overlay.add_child(panel)
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 8)
	panel.add_child(body)
	var header := HBoxContainer.new()
	body.add_child(header)
	title_label = Label.new()
	title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_label.add_theme_font_size_override("font_size", 22)
	title_label.add_theme_color_override("font_color", Color8(255, 221, 87))
	header.add_child(title_label)
	close_button = Button.new()
	close_button.name = "CloseStages"
	close_button.text = "✕"
	close_button.flat = true
	close_button.focus_mode = Control.FOCUS_NONE
	close_button.custom_minimum_size = Vector2(40.0, 36.0)
	close_button.add_theme_font_size_override("font_size", 20)
	close_button.pressed.connect(close)
	header.add_child(close_button)
	scroll = ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	body.add_child(scroll)
	list = VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 6)
	scroll.add_child(list)


func _layout() -> void:
	if overlay == null:
		return
	overlay.position = Vector2.ZERO
	overlay.size = size
	var panel_size := Vector2(minf(600.0, size.x - 24.0), minf(600.0, size.y - 72.0))
	panel.position = (size - panel_size) / 2.0
	panel.size = panel_size
