extends Control
class_name DaiDaiMetaUI

## Menu buttons, daily-challenge banner/share text, achievement toasts and the
## achievements wall. Lives under the HUD's responsive root but is owned by the
## game so the HUD itself stays untouched.

const TOAST_SECONDS := 2.6

var hud: DaiDaiHUD
var achievements: DaiDaiAchievements
var daily_banner: Label
var share_label: Label
var menu_row: HFlowContainer
var daily_button: Button
var achievements_button: Button
var copy_button: Button
var toast_panel: PanelContainer
var toast_label: Label
var wall: Control
var wall_panel: PanelContainer
var wall_title: Label
var wall_close: Button
var wall_scroll: ScrollContainer
var wall_list: VBoxContainer
var share_text := ""
var toast_queue: Array[String] = []
var toast_showing := false
var _state := {"paused": true, "game_over": false, "has_started": false, "daily_active": false}
var _locale := ""
var _gamepad := false
var _copy_generation := 0

signal daily_pressed
signal wall_toggled(open: bool)


func setup(owner_hud: DaiDaiHUD, tracker: DaiDaiAchievements) -> void:
	hud = owner_hud
	achievements = tracker
	name = "MetaUI"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_build()
	resized.connect(_layout)
	_refresh_text()
	_layout()


func update_state(state: Dictionary) -> void:
	var mode_changed := bool(state["daily_active"]) != bool(_state.get("daily_active", false))
	_state = state
	var gamepad := not Input.get_connected_joypads().is_empty()
	if hud.i18n.get_locale() != _locale or gamepad != _gamepad or mode_changed:
		_gamepad = gamepad
		_refresh_text()
	var paused := bool(state["paused"])
	var game_over := bool(state["game_over"])
	var menu_open := (paused or game_over) and not is_wall_open()
	menu_row.visible = menu_open
	daily_button.visible = not bool(state["has_started"]) or game_over
	var sharing := game_over and not share_text.is_empty()
	copy_button.visible = sharing
	share_label.visible = sharing and not is_wall_open()
	daily_banner.visible = not daily_banner.text.is_empty()
	_layout()


func set_daily_info(text: String) -> void:
	daily_banner.text = text
	daily_banner.visible = not text.is_empty()


func set_share_text(text: String) -> void:
	share_text = text
	share_label.text = text
	_copy_generation += 1
	copy_button.text = hud.translate("menu.copy")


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
	copy_button.text = hud.translate("menu.copied")
	await get_tree().create_timer(1.5).timeout
	if generation == _copy_generation:
		copy_button.text = hud.translate("menu.copy")


func _unhandled_input(event: InputEvent) -> void:
	if not is_wall_open():
		return
	if event is InputEventKey and event.pressed:
		match (event as InputEventKey).keycode:
			KEY_ESCAPE, KEY_ENTER, KEY_SPACE, KEY_BACKSPACE:
				close_wall()
			KEY_UP, KEY_W:
				wall_scroll.scroll_vertical -= 60
			KEY_DOWN, KEY_S:
				wall_scroll.scroll_vertical += 60
	elif event is InputEventJoypadButton and event.pressed:
		match (event as InputEventJoypadButton).button_index:
			JOY_BUTTON_A, JOY_BUTTON_B, JOY_BUTTON_BACK, JOY_BUTTON_START, JOY_BUTTON_RIGHT_SHOULDER:
				close_wall()
			JOY_BUTTON_DPAD_UP:
				wall_scroll.scroll_vertical -= 60
			JOY_BUTTON_DPAD_DOWN:
				wall_scroll.scroll_vertical += 60
	elif not (
		event is InputEventScreenTouch
		or event is InputEventScreenDrag
		or event is InputEventJoypadMotion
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

	share_label = Label.new()
	share_label.name = "ShareText"
	share_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	share_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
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
	achievements_button = _menu_button("AchievementsButton", Color(0.36, 0.22, 0.5, 0.94))
	achievements_button.pressed.connect(toggle_wall)
	copy_button = _menu_button("CopyButton", Color(0.55, 0.38, 0.08, 0.94))
	copy_button.pressed.connect(copy_share_text)
	copy_button.visible = false
	for button in [daily_button, achievements_button, copy_button]:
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
	daily_button.text = _glyph("LB") + hud.translate(
		"menu.classic" if bool(_state.get("daily_active", false)) else "menu.daily"
	)
	achievements_button.text = _glyph("RB") + hud.translate("menu.achievements")
	copy_button.text = hud.translate("menu.copy")
	if is_wall_open():
		_rebuild_wall()


func _glyph(button: String) -> String:
	return "%s  " % button if _gamepad else ""


func _rebuild_wall() -> void:
	wall_title.text = "%s  %d/%d" % [
		hud.translate("menu.achievements"),
		achievements.unlocked_count(),
		DaiDaiAchievements.DEFINITIONS.size(),
	]
	for child in wall_list.get_children():
		child.free()
	for definition in DaiDaiAchievements.DEFINITIONS:
		var id: String = definition["id"]
		var unlocked := achievements.is_unlocked(id)
		var hidden := bool(definition.get("secret", false)) and not unlocked
		var row := HBoxContainer.new()
		row.name = id
		row.add_theme_constant_override("separation", 10)
		row.modulate = Color.WHITE if unlocked else Color(1.0, 1.0, 1.0, 0.5)
		var icon := Label.new()
		icon.text = "🔒" if hidden else str(definition["icon"])
		icon.custom_minimum_size = Vector2(40.0, 0.0)
		icon.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		icon.add_theme_font_size_override("font_size", 24)
		row.add_child(icon)
		var texts := VBoxContainer.new()
		texts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		texts.add_theme_constant_override("separation", 0)
		row.add_child(texts)
		var title := Label.new()
		title.text = "???" if hidden else hud.translate("ach.%s.name" % id)
		title.add_theme_font_size_override("font_size", 16)
		title.add_theme_color_override(
			"font_color", Color8(255, 221, 87) if unlocked else Color.WHITE
		)
		texts.add_child(title)
		var description := Label.new()
		description.text = hud.translate("ach.secret") if hidden else hud.translate("ach.%s.desc" % id)
		description.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		description.add_theme_font_size_override("font_size", 12)
		description.add_theme_color_override("font_color", Color(1.0, 1.0, 1.0, 0.8))
		texts.add_child(description)
		var status := Label.new()
		var target := achievements.goal(id)
		if unlocked:
			status.text = "✅"
		elif target > 1 and not hidden:
			status.text = "%d/%d" % [achievements.progress_value(id), target]
		status.custom_minimum_size = Vector2(70.0, 0.0)
		status.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		status.add_theme_font_size_override("font_size", 13)
		row.add_child(status)
		wall_list.add_child(row)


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


func _layout() -> void:
	if menu_row == null:
		return
	var width := size.x
	var center_y := size.y / 2.0
	var game_over := bool(_state.get("game_over", false))
	# Bottom of the screen, just above the HUD's controls legend, stays free during play.
	var mobile := width <= 720.0 or DaiDaiWebQuality.has_coarse_pointer()
	var legend_top := size.y - (64.0 + 12.0 if mobile else 42.0 + 16.0)
	daily_banner.add_theme_font_size_override("font_size", 13 if mobile else 15)
	daily_banner.size = Vector2(maxf(0.0, width - 24.0), 0.0)
	var banner_height := daily_banner.get_combined_minimum_size().y
	daily_banner.position = Vector2(12.0, legend_top - banner_height - 6.0)
	var row_y := center_y + 100.0
	if game_over:
		row_y = center_y + 160.0
		if share_label.visible:
			share_label.position = Vector2(12.0, row_y)
			share_label.size = Vector2(maxf(0.0, width - 24.0), 30.0)
			row_y += 36.0
	var row_width := maxf(0.0, width - 24.0)
	menu_row.size = Vector2(row_width, menu_row.get_combined_minimum_size().y)
	menu_row.position = Vector2(12.0, row_y)
	var toast_size := toast_panel.get_combined_minimum_size()
	toast_panel.size = toast_size
	# Below the effect text so it never covers the menus.
	toast_panel.position = Vector2((width - toast_size.x) / 2.0, 128.0)
	wall.position = Vector2.ZERO
	wall.size = size
	var panel_size := Vector2(minf(560.0, width - 24.0), minf(560.0, size.y - 72.0))
	wall_panel.position = (size - panel_size) / 2.0
	wall_panel.size = panel_size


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
