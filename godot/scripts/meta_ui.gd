extends Control
class_name DaiDaiMetaUI

## Menu buttons, daily-challenge banner/share text, achievement toasts and the
## achievements wall. Lives under the HUD's responsive root but is owned by the
## game so the HUD itself stays untouched.

const TOAST_SECONDS := 2.6
const TOAST_MAX_WIDTH := 560.0

var hud: DaiDaiHUD
var achievements: DaiDaiAchievements
var daily_banner: Label
var share_label: Label
var menu_row: HFlowContainer
var daily_button: Button
var ghost_button: Button
var ghost_pace: Label
var timed_button: Button
var achievements_button: Button
var copy_button: Button
var toast_panel: PanelContainer
var toast_label: Label
var wall: Control
var wall_panel: PanelContainer
var wall_title: Label
var wall_close: Button
var wall_play_games: Button
var wall_scroll: ScrollContainer
var wall_list: VBoxContainer
var share_text := ""
var toast_queue: Array[String] = []
var toast_showing := false
var _state := {
	"paused": true,
	"game_over": false,
	"has_started": false,
	"daily_active": false,
	"timed_active": false,
}
var _locale := ""
var _gamepad := false
var _touch := false
## The Play Games leaderboard owns LT, so Time Attack then has no gamepad shortcut.
var _leaderboard := false
## (device, axis) -> held, so each controller's trigger fires once per press.
var _triggers_held: Dictionary = {}
var _ghost_lead := 0
var _copy_generation := 0

signal daily_pressed
signal ghost_pressed
signal timed_pressed
signal wall_toggled(open: bool)
signal play_achievements_pressed


func setup(owner_hud: DaiDaiHUD, tracker: DaiDaiAchievements) -> void:
	hud = owner_hud
	achievements = tracker
	name = "MetaUI"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_build()
	resized.connect(_layout)
	# These open over the pace line on narrow screens, from several HUD paths.
	hud.recipe_book.visibility_changed.connect(_refresh_ghost_pace_visibility)
	hud.language_menu.visibility_changed.connect(_refresh_ghost_pace_visibility)
	_refresh_text()
	_layout()


func update_state(state: Dictionary) -> void:
	var mode_changed := (
		bool(state["daily_active"]) != bool(_state.get("daily_active", false))
		or bool(state.get("ghost_enabled", true)) != bool(_state.get("ghost_enabled", true))
		or bool(state.get("timed_active", false)) != bool(_state.get("timed_active", false))
	)
	_state = state
	var gamepad := not Input.get_connected_joypads().is_empty()
	var leaderboard := bool(state.get("leaderboard", false))
	if (
		hud.i18n.get_locale() != _locale
		or gamepad != _gamepad
		or leaderboard != _leaderboard
		or mode_changed
	):
		_gamepad = gamepad
		_leaderboard = leaderboard
		_refresh_text()
	var paused := bool(state["paused"])
	var game_over := bool(state["game_over"])
	var menu_open := (paused or game_over) and not is_wall_open()
	# Daily and achievements are single-player; versus hides them (and their
	# shortcuts) so nothing on the 2P menus drops the players back to 1P.
	menu_row.visible = menu_open and not bool(state.get("versus", false))
	daily_button.visible = not bool(state["has_started"]) or game_over
	# The ghost only races in the daily challenge; any menu may toggle it.
	ghost_button.visible = bool(state["daily_active"])
	_refresh_ghost_pace_visibility()
	timed_button.visible = daily_button.visible
	var sharing := game_over and not share_text.is_empty()
	copy_button.visible = sharing
	share_label.visible = sharing and not is_wall_open()
	daily_banner.visible = not daily_banner.text.is_empty()
	wall_play_games.visible = bool(state.get("play_achievements", false))
	_layout()


func set_daily_info(text: String) -> void:
	daily_banner.text = text
	daily_banner.visible = not text.is_empty()


## Ghost pace line (empty hides it); lead > 0 is ahead of the ghost, < 0 behind.
func set_ghost_pace(text: String, lead: int) -> void:
	if text == ghost_pace.text and lead == _ghost_lead:
		return
	ghost_pace.text = text
	_refresh_ghost_pace_visibility()
	_ghost_lead = lead
	ghost_pace.add_theme_color_override(
		"font_color",
		Color8(140, 255, 160) if lead > 0 else (Color8(255, 150, 140) if lead < 0 else Color.WHITE),
	)


func _refresh_ghost_pace_visibility() -> void:
	ghost_pace.visible = (
		not ghost_pace.text.is_empty()
		and not is_wall_open()
		and not hud.recipe_book.visible
		and not hud.language_menu.visible
	)


## Bottom edge of the pace line, or 0 when there is none, so the mission panel
## in the same corner can stack below it. A popup covering both keeps the slot.
func ghost_pace_bottom() -> float:
	if ghost_pace.text.is_empty():
		return 0.0
	return ghost_pace.position.y + ghost_pace.get_combined_minimum_size().y


func set_share_text(text: String) -> void:
	share_text = text
	share_label.text = text
	_copy_generation += 1
	copy_button.text = _copy_text("menu.copy")


func show_toast(text: String) -> void:
	toast_queue.append(text)
	if not toast_showing:
		_show_next_toast()


func is_wall_open() -> bool:
	return wall != null and wall.visible


func toggle_wall() -> void:
	if is_wall_open():
		close_wall()
	else:
		open_wall()


func open_wall() -> void:
	# The wall replaces any open recipe book so the two overlays never stack.
	hud._close_recipe_book()
	_rebuild_wall()
	wall.visible = true
	wall_scroll.scroll_vertical = 0
	update_state(_state)
	wall_toggled.emit(true)


func close_wall() -> void:
	if not is_wall_open():
		return
	wall.visible = false
	update_state(_state)
	wall_toggled.emit(false)


func copy_share_text() -> void:
	if share_text.is_empty():
		return
	DisplayServer.clipboard_set(share_text)
	_copy_generation += 1
	var generation := _copy_generation
	copy_button.text = _copy_text("menu.copied")
	await get_tree().create_timer(1.5).timeout
	if generation == _copy_generation:
		copy_button.text = _copy_text("menu.copy")


func _unhandled_input(event: InputEvent) -> void:
	if not is_wall_open():
		# Menu buttons skip focus (arrows/WASD steer), so Q/G/E/C/L and L3/LB/R3/RT/LT drive them.
		if _handle_menu_shortcut(event):
			get_viewport().set_input_as_handled()
		return
	if event is InputEventKey and event.pressed:
		var keycode := (event as InputEventKey).keycode
		if keycode == KEY_L and not event.echo:
			_press(wall_play_games)
		match keycode:
			KEY_ESCAPE, KEY_ENTER, KEY_SPACE, KEY_BACKSPACE, KEY_E:
				close_wall()
			KEY_UP, KEY_W:
				wall_scroll.scroll_vertical -= 60
			KEY_DOWN, KEY_S:
				wall_scroll.scroll_vertical += 60
	elif event is InputEventJoypadButton and event.pressed:
		match (event as InputEventJoypadButton).button_index:
			JOY_BUTTON_A, JOY_BUTTON_B, JOY_BUTTON_BACK, JOY_BUTTON_START, JOY_BUTTON_RIGHT_STICK:
				close_wall()
			JOY_BUTTON_DPAD_UP:
				wall_scroll.scroll_vertical -= 60
			JOY_BUTTON_DPAD_DOWN:
				wall_scroll.scroll_vertical += 60
	elif event is InputEventJoypadMotion:
		if _trigger_fired(event as InputEventJoypadMotion, JOY_AXIS_TRIGGER_LEFT):
			_press(wall_play_games)
	elif not (
		event is InputEventScreenTouch
		or event is InputEventScreenDrag
	):
		return
	get_viewport().set_input_as_handled()


func _build() -> void:
	daily_banner = Label.new()
	daily_banner.name = "DailyBanner"
	daily_banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	daily_banner.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	daily_banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	daily_banner.add_theme_font_size_override("font_size", 15)
	daily_banner.add_theme_color_override("font_color", Color8(255, 221, 87))
	daily_banner.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.9))
	daily_banner.add_theme_constant_override("shadow_offset_x", 2)
	daily_banner.add_theme_constant_override("shadow_offset_y", 2)
	daily_banner.visible = false
	add_child(daily_banner)

	ghost_pace = Label.new()
	ghost_pace.name = "GhostPace"
	ghost_pace.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ghost_pace.add_theme_font_size_override("font_size", 15)
	ghost_pace.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.9))
	ghost_pace.add_theme_constant_override("shadow_offset_x", 2)
	ghost_pace.add_theme_constant_override("shadow_offset_y", 2)
	ghost_pace.visible = false
	add_child(ghost_pace)

	share_label = Label.new()
	share_label.name = "ShareText"
	share_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	share_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	# Long results (up to 12 magic emoji) wrap instead of running off narrow screens.
	share_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	share_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	share_label.add_theme_font_size_override("font_size", 17)
	share_label.add_theme_color_override("font_color", Color.WHITE)
	share_label.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.9))
	share_label.add_theme_constant_override("shadow_offset_x", 2)
	share_label.add_theme_constant_override("shadow_offset_y", 2)
	share_label.visible = false
	add_child(share_label)

	menu_row = HFlowContainer.new()
	menu_row.name = "MetaMenu"
	menu_row.alignment = FlowContainer.ALIGNMENT_CENTER
	menu_row.add_theme_constant_override("h_separation", 10)
	menu_row.add_theme_constant_override("v_separation", 8)
	menu_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(menu_row)
	daily_button = _menu_button("DailyButton", Color(0.1, 0.42, 0.37, 0.94))
	daily_button.pressed.connect(func() -> void: daily_pressed.emit())
	ghost_button = _menu_button("GhostButton", Color(0.16, 0.36, 0.5, 0.94))
	ghost_button.pressed.connect(func() -> void: ghost_pressed.emit())
	ghost_button.visible = false
	timed_button = _menu_button("TimedButton", Color(0.12, 0.33, 0.55, 0.94))
	timed_button.pressed.connect(func() -> void: timed_pressed.emit())
	achievements_button = _menu_button("AchievementsButton", Color(0.36, 0.22, 0.5, 0.94))
	achievements_button.pressed.connect(toggle_wall)
	copy_button = _menu_button("CopyButton", Color(0.55, 0.38, 0.08, 0.94))
	copy_button.pressed.connect(copy_share_text)
	copy_button.visible = false
	for button in [daily_button, ghost_button, timed_button, achievements_button, copy_button]:
		menu_row.add_child(button)

	toast_panel = PanelContainer.new()
	toast_panel.name = "AchievementToast"
	toast_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var toast_style := _pill_style(Color(0.08, 0.06, 0.02, 0.9), 14, Color8(255, 213, 74))
	toast_style.content_margin_left = 16
	toast_style.content_margin_right = 16
	toast_style.content_margin_top = 8
	toast_style.content_margin_bottom = 8
	toast_panel.add_theme_stylebox_override("panel", toast_style)
	toast_label = Label.new()
	toast_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	toast_label.add_theme_font_size_override("font_size", 17)
	toast_label.add_theme_color_override("font_color", Color8(255, 221, 87))
	toast_panel.add_child(toast_label)
	toast_panel.visible = false
	add_child(toast_panel)

	wall = ColorRect.new()
	wall.name = "AchievementsWall"
	(wall as ColorRect).color = Color(0.0, 0.0, 0.0, 0.6)
	wall.mouse_filter = Control.MOUSE_FILTER_STOP
	wall.visible = false
	add_child(wall)
	wall_panel = PanelContainer.new()
	var wall_style := _pill_style(Color(0.03, 0.1, 0.09, 0.96), 14, Color(0.82, 1.0, 0.94, 0.6))
	wall_style.content_margin_left = 14
	wall_style.content_margin_right = 14
	wall_style.content_margin_top = 10
	wall_style.content_margin_bottom = 12
	wall_panel.add_theme_stylebox_override("panel", wall_style)
	wall.add_child(wall_panel)
	var wall_body := VBoxContainer.new()
	wall_body.add_theme_constant_override("separation", 8)
	wall_panel.add_child(wall_body)
	var header := HBoxContainer.new()
	wall_body.add_child(header)
	wall_title = Label.new()
	wall_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	wall_title.add_theme_font_size_override("font_size", 22)
	wall_title.add_theme_color_override("font_color", Color8(255, 221, 87))
	header.add_child(wall_title)
	wall_play_games = Button.new()
	wall_play_games.name = "PlayGamesAchievements"
	wall_play_games.icon = DaiDaiHUD.ICON_LEADERBOARD
	wall_play_games.expand_icon = true
	wall_play_games.flat = true
	wall_play_games.focus_mode = Control.FOCUS_NONE
	wall_play_games.custom_minimum_size = Vector2(40.0, 36.0)
	wall_play_games.visible = false
	wall_play_games.pressed.connect(func() -> void: play_achievements_pressed.emit())
	header.add_child(wall_play_games)
	wall_close = Button.new()
	wall_close.name = "CloseWall"
	wall_close.text = "✕"
	wall_close.flat = true
	wall_close.focus_mode = Control.FOCUS_NONE
	wall_close.custom_minimum_size = Vector2(40.0, 36.0)
	wall_close.add_theme_font_size_override("font_size", 20)
	wall_close.pressed.connect(close_wall)
	header.add_child(wall_close)
	wall_scroll = ScrollContainer.new()
	wall_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	wall_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	wall_body.add_child(wall_scroll)
	wall_list = VBoxContainer.new()
	wall_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	wall_list.add_theme_constant_override("separation", 6)
	wall_scroll.add_child(wall_list)


func _refresh_text() -> void:
	_locale = hud.i18n.get_locale()
	_touch = DaiDaiWebQuality.has_coarse_pointer()
	daily_button.text = _glyph("L3", "Q") + hud.translate(
		"menu.classic" if bool(_state.get("daily_active", false)) else "menu.daily"
	)
	# Difficulty is fixed in the daily challenge, so LB is free for the ghost there.
	ghost_button.text = _glyph("LB", "G") + hud.translate(
		"menu.ghostOn" if bool(_state.get("ghost_enabled", true)) else "menu.ghostOff"
	)
	timed_button.text = _glyph("" if _leaderboard else "LT", "T") + hud.translate(
		"menu.classic" if bool(_state.get("timed_active", false)) else "menu.timed"
	)
	achievements_button.text = _glyph("R3", "E") + hud.translate("menu.achievements")
	wall_play_games.tooltip_text = "%s (%s)" % [
		hud.translate("menu.playAchievements"), "LT" if _gamepad else "L",
	]
	wall_play_games.text = _glyph("LT", "L").strip_edges()
	copy_button.text = _copy_text("menu.copy")
	if is_wall_open():
		_rebuild_wall()


func _glyph(pad_button: String, key: String) -> String:
	if _gamepad:
		return "" if pad_button.is_empty() else "%s  " % pad_button
	if _touch:
		return ""
	return "[%s]  " % key


func _copy_text(key: String) -> String:
	return _glyph("RT", "C") + hud.translate(key)


func _handle_menu_shortcut(event: InputEvent) -> bool:
	if event is InputEventJoypadMotion:
		var motion := event as InputEventJoypadMotion
		# LT belongs to the Play Games leaderboard where it is shown; elsewhere it
		# picks Time Attack from the 1P menu.
		if _trigger_fired(motion, JOY_AXIS_TRIGGER_LEFT):
			if hud.leaderboard_button.visible:
				return _press(hud.leaderboard_button)
			return menu_row.visible and _press(timed_button)
		return (
			_trigger_fired(motion, JOY_AXIS_TRIGGER_RIGHT)
			and menu_row.visible
			and _press(copy_button)
		)
	if (
		event is InputEventKey
		and event.pressed
		and not event.echo
		and (event as InputEventKey).keycode == KEY_L
	):
		return _press(hud.leaderboard_button)
	if not menu_row.visible:
		return false
	if event is InputEventKey and event.pressed and not event.echo:
		match (event as InputEventKey).keycode:
			KEY_Q:
				return _press(daily_button)
			KEY_G:
				return _press(ghost_button)
			KEY_T:
				return _press(timed_button)
			KEY_E:
				return _press(achievements_button)
			KEY_C:
				return _press(copy_button)
	elif event is InputEventJoypadButton and event.pressed:
		match (event as InputEventJoypadButton).button_index:
			JOY_BUTTON_LEFT_SHOULDER:
				return _press(ghost_button)
			JOY_BUTTON_RIGHT_STICK:
				return _press(achievements_button)
			JOY_BUTTON_MISC1:
				return _press(copy_button)
	return false


func _press(button: Button) -> bool:
	if not button.visible:
		return false
	button.pressed.emit()
	return true


func _trigger_fired(motion: InputEventJoypadMotion, axis: JoyAxis) -> bool:
	if motion.axis != axis:
		return false
	# Triggers are analog: fire once per press, re-arm after release.
	var held := motion.axis_value > 0.6
	var key := Vector2i(motion.device, axis)
	var fired := held and not bool(_triggers_held.get(key, false))
	if motion.axis_value < 0.3 or held:
		_triggers_held[key] = held
	return fired


func _rebuild_wall() -> void:
	wall_title.text = "%s  %d/%d" % [
		hud.translate("menu.achievements"),
		achievements.unlocked_count(),
		DaiDaiAchievements.DEFINITIONS.size(),
	]
	# Rows are built once; reopening only updates values (unchanged Label text is not reshaped).
	if wall_list.get_child_count() != DaiDaiAchievements.DEFINITIONS.size():
		for child in wall_list.get_children():
			child.free()
		for definition in DaiDaiAchievements.DEFINITIONS:
			wall_list.add_child(_make_wall_row(str(definition["id"])))
	for definition in DaiDaiAchievements.DEFINITIONS:
		var id: String = definition["id"]
		var unlocked := achievements.is_unlocked(id)
		var hidden := bool(definition.get("secret", false)) and not unlocked
		var row := wall_list.get_node(id) as HBoxContainer
		row.modulate = Color.WHITE if unlocked else Color(1.0, 1.0, 1.0, 0.5)
		(row.get_node("Icon") as Label).text = "🔒" if hidden else str(definition["icon"])
		var title := row.get_node("Texts/Title") as Label
		title.text = "???" if hidden else hud.translate("ach.%s.name" % id)
		title.add_theme_color_override(
			"font_color", Color8(255, 221, 87) if unlocked else Color.WHITE
		)
		(row.get_node("Texts/Description") as Label).text = (
			hud.translate("ach.secret") if hidden else hud.translate("ach.%s.desc" % id)
		)
		var status := row.get_node("Status") as Label
		var target := achievements.goal(id)
		if unlocked:
			status.text = "✅"
		elif target > 1 and not hidden:
			status.text = "%d/%d" % [achievements.progress_value(id), target]
		else:
			status.text = ""


func _make_wall_row(id: String) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.name = id
	row.add_theme_constant_override("separation", 10)
	var icon := Label.new()
	icon.name = "Icon"
	icon.custom_minimum_size = Vector2(40.0, 0.0)
	icon.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	icon.add_theme_font_size_override("font_size", 24)
	row.add_child(icon)
	var texts := VBoxContainer.new()
	texts.name = "Texts"
	texts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	texts.add_theme_constant_override("separation", 0)
	row.add_child(texts)
	var title := Label.new()
	title.name = "Title"
	title.add_theme_font_size_override("font_size", 16)
	texts.add_child(title)
	var description := Label.new()
	description.name = "Description"
	description.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	description.add_theme_font_size_override("font_size", 12)
	description.add_theme_color_override("font_color", Color(1.0, 1.0, 1.0, 0.8))
	texts.add_child(description)
	var status := Label.new()
	status.name = "Status"
	status.custom_minimum_size = Vector2(70.0, 0.0)
	status.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	status.add_theme_font_size_override("font_size", 13)
	row.add_child(status)
	return row


func _show_next_toast() -> void:
	if toast_queue.is_empty():
		toast_showing = false
		toast_panel.visible = false
		return
	toast_showing = true
	toast_label.text = toast_queue.pop_front()
	toast_panel.modulate.a = 1.0
	toast_panel.visible = true
	toast_panel.reset_size()
	_layout()
	var tween := create_tween()
	tween.tween_interval(TOAST_SECONDS)
	tween.tween_property(toast_panel, "modulate:a", 0.0, 0.4)
	tween.tween_callback(_show_next_toast)


## Long toasts (mission completions) wrap inside the screen instead of
## overflowing it; short ones keep their natural single-line width.
func _fit_toast(width: float) -> void:
	var style := toast_panel.get_theme_stylebox("panel")
	var max_text := maxf(
		0.0, minf(TOAST_MAX_WIDTH, width - 24.0) - style.get_minimum_size().x,
	)
	toast_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	toast_label.custom_minimum_size = Vector2.ZERO
	toast_label.update_minimum_size()
	if toast_label.get_minimum_size().x <= max_text:
		return
	toast_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	toast_label.custom_minimum_size = Vector2(max_text, 0.0)
	toast_label.size = Vector2(max_text, 0.0)
	# A wrapped label's cached minimum height lags behind its width.
	toast_label.update_minimum_size()


func _layout() -> void:
	if menu_row == null:
		return
	var width := size.x
	var center_y := size.y / 2.0
	# Bottom of the screen, just above the HUD's controls legend, stays free during play.
	var mobile := width <= 720.0 or DaiDaiWebQuality.has_coarse_pointer()
	var legend_top := size.y - (64.0 + 12.0 if mobile else 42.0 + 16.0)
	if hud.instructions != null and hud.instructions.visible:
		legend_top = minf(legend_top, hud.instructions.position.y)
	daily_banner.add_theme_font_size_override("font_size", 13 if mobile else 15)
	daily_banner.size = Vector2(maxf(0.0, width - 24.0), 0.0)
	var banner_height := daily_banner.get_combined_minimum_size().y
	daily_banner.position = Vector2(12.0, legend_top - banner_height - 6.0)
	# Just below the HUD's top bar, clear of the centred effect text.
	ghost_pace.add_theme_font_size_override("font_size", 13 if mobile else 15)
	ghost_pace.position = Vector2(12.0, 48.0)
	# Anchor the share text and menu to the HUD's own restart/mode/input buttons.
	var buttons_top := center_y + 90.0
	var buttons_bottom := buttons_top
	var found_button := false
	var anchors: Array = [hud.restart_button, hud.mode_button]
	anchors.append_array(hud.input_buttons)
	for button in anchors:
		var control := button as Control
		if control == null or not control.visible:
			continue
		if not found_button:
			buttons_top = control.position.y
			buttons_bottom = control.position.y + control.size.y
			found_button = true
		else:
			buttons_top = minf(buttons_top, control.position.y)
			buttons_bottom = maxf(buttons_bottom, control.position.y + control.size.y)
	var row_width := maxf(0.0, width - 24.0)
	var row_height := _flow_height(row_width) if menu_row.visible else 0.0
	var share_height := 0.0
	if share_label.visible:
		share_label.size = Vector2(row_width, 0.0)
		# A wrapped label's cached minimum height lags behind its width.
		share_label.update_minimum_size()
		share_height = maxf(30.0, share_label.get_combined_minimum_size().y) + 6.0
	var block_height := share_height + row_height
	var preferred_top := buttons_bottom + 8.0
	var banner_limit := daily_banner.position.y - 6.0
	var legend_limit := legend_top - 8.0
	var has_banner := not daily_banner.text.is_empty()
	# On short screens the banner gives way to the menu; the share text and top bar
	# already show the daily result.
	daily_banner.visible = (
		has_banner
		and (block_height <= 0.0 or preferred_top + block_height <= banner_limit)
		and daily_banner.position.y >= buttons_bottom
	)
	var bottom_limit := banner_limit if daily_banner.visible else legend_limit
	var top := preferred_top
	if top + block_height > bottom_limit:
		# Not enough room below the buttons: sit above them instead of off-screen.
		top = buttons_top - 8.0 - block_height
	top = maxf(top, 48.0)
	if share_label.visible:
		share_label.position = Vector2(12.0, top)
		share_label.size = Vector2(row_width, share_height - 6.0)
	menu_row.size = Vector2(row_width, row_height)
	menu_row.position = Vector2(12.0, top + share_height)
	_fit_toast(width)
	var toast_size := toast_panel.get_combined_minimum_size()
	toast_panel.size = toast_size
	# Below the effect text so it never covers the menus.
	toast_panel.position = Vector2((width - toast_size.x) / 2.0, 128.0)
	wall.position = Vector2.ZERO
	wall.size = size
	var panel_size := Vector2(minf(560.0, width - 24.0), minf(560.0, size.y - 72.0))
	wall_panel.position = (size - panel_size) / 2.0
	wall_panel.size = panel_size


func _flow_height(row_width: float) -> float:
	var separation := float(menu_row.get_theme_constant("h_separation"))
	var line_gap := float(menu_row.get_theme_constant("v_separation"))
	var height := 0.0
	var line_width := 0.0
	var line_height := 0.0
	for child in menu_row.get_children():
		var button := child as Control
		if not button.visible:
			continue
		var button_size := button.get_combined_minimum_size()
		if line_width > 0.0 and line_width + separation + button_size.x > row_width:
			height += line_height + line_gap
			line_width = 0.0
			line_height = 0.0
		line_width += (separation if line_width > 0.0 else 0.0) + button_size.x
		line_height = maxf(line_height, button_size.y)
	return height + line_height


func _menu_button(node_name: String, color: Color) -> Button:
	var button := Button.new()
	button.name = node_name
	button.focus_mode = Control.FOCUS_NONE
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.custom_minimum_size = Vector2(0.0, 42.0)
	button.add_theme_font_size_override("font_size", 16)
	var normal := _pill_style(color, 21, Color(1.0, 1.0, 1.0, 0.7), 2)
	normal.content_margin_left = 16
	normal.content_margin_right = 16
	button.add_theme_stylebox_override("normal", normal)
	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = color.lightened(0.15)
	button.add_theme_stylebox_override("hover", hover)
	var pressed := normal.duplicate() as StyleBoxFlat
	pressed.bg_color = color.darkened(0.2)
	button.add_theme_stylebox_override("pressed", pressed)
	button.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	return button


func _pill_style(
	background: Color, radius: int, border: Color, border_width: int = 1,
) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = background
	style.set_corner_radius_all(radius)
	style.set_border_width_all(border_width)
	style.border_color = border
	return style
