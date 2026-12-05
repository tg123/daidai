extends CanvasLayer
class_name DaiDaiHUD

const LANGUAGE_FLAGS := {
	"zh-cn": "🇨🇳",
	"zh-tw": "🇹🇼",
	"en-us": "🇬🇧",
	"ja-jp": "🇯🇵",
	"ko-kr": "🇰🇷",
	"es-es": "🇪🇸",
	"fr-fr": "🇫🇷",
	"it-it": "🇮🇹",
	"de-de": "🇩🇪",
	"pt-br": "🇧🇷",
	"pl-pl": "🇵🇱",
	"ru-ru": "🇷🇺",
	"th-th": "🇹🇭",
}
const ICON_PAUSE := preload("res://assets/icons/pause.svg")
const ICON_PLAY := preload("res://assets/icons/play.svg")
const ICON_VOLUME := preload("res://assets/icons/volume.svg")
const ICON_MUTED := preload("res://assets/icons/muted.svg")
const ICON_LANGUAGE := preload("res://assets/icons/language.svg")
const ICON_GITHUB := preload("res://assets/icons/github.svg")
const ICON_RECIPES := preload("res://assets/icons/recipes.svg")
const RESTART_SIZE := Vector2(220.0, 58.0)
const MODE_SIZE := Vector2(300.0, 44.0)
const INPUT_SIZE := Vector2(150.0, 40.0)
const INPUT_KEYS: Array[String] = ["F1", "F2"]
const OVERLAY_GAP := 12.0
const INPUT_GAP := 10.0
## Distance from the right edge to the utility button column.
const UTILITY_COLUMN := 58.0
const TOP_BAR_HEIGHT := 42.0

var game: Node
var i18n: DaiDaiI18n
var ui_root: Control
var ui_scale := 1.0
var hi_label: Label
var score_label: Label
var timer_label: Label
var length_label: Label
var lives_label: Label
var combo_label: Label
var sequence_label: Label
var boost_label: Label
var p2_score_label: Label
var p2_length_label: Label
var p2_combo_label: Label
var p2_sequence_label: Label
var p2_boost_label: Label
var round_label: Label
var top_panel: PanelContainer
var info_container: HBoxContainer
var message_label: Label
var effect_label: Label
var restart_button: Button
var mode_button: Button
## Versus input-device pickers for P1 and P2.
var input_buttons: Array[Button] = []
var pause_button: Button
var mute_button: Button
var language_button: Button
var players_button: Button
## 2P sub-mode picker (versus / co-op / territory); shown on 2P menus.
var duo_button: Button
var territory_bar: DaiDaiTerritoryBar
var recipes_button: Button
var github_button: Button
var instructions: Label
var language_menu: PanelContainer
var language_list: VBoxContainer
var recipe_book: PanelContainer
var recipe_label: Label
var recipe_discovered: Array[String] = []
var utility_container: VBoxContainer
var rain_filter: ColorRect
var effect_generation := 0
var layout_versus := false
var layout_gamepad := false
var mobile_layout := false
var restart_next_round := false


func _ready() -> void:
	i18n = DaiDaiI18n.new()
	i18n.initialize()
	get_window().title = i18n.t("title")
	ui_root = Control.new()
	ui_root.name = "ResponsiveRoot"
	ui_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(ui_root)
	_resize_ui_root()
	_build_hud()
	get_viewport().size_changed.connect(_on_viewport_size_changed)
	_apply_responsive_layout()


func bind_game(value: Node) -> void:
	game = value
	restart_button.pressed.connect(func() -> void: game.call("reset_game", true))
	mode_button.pressed.connect(func() -> void: game.call("cycle_mode"))
	for i in range(input_buttons.size()):
		input_buttons[i].pressed.connect(func() -> void: game.call("cycle_input_device", i))
	pause_button.pressed.connect(func() -> void: game.call("toggle_pause"))
	mute_button.pressed.connect(func() -> void: game.call("toggle_mute"))
	language_button.pressed.connect(func() -> void: game.call("cycle_language"))
	players_button.pressed.connect(func() -> void: game.call("toggle_versus"))
	duo_button.pressed.connect(func() -> void: game.call("cycle_duo_mode"))
	recipes_button.pressed.connect(func() -> void: game.call("toggle_recipe_book"))
	github_button.pressed.connect(
		func() -> void: OS.shell_open("https://github.com/tg123/daidai")
	)
	_refresh_static_text()


func translate(key: String, params: Dictionary = {}) -> String:
	return i18n.t(key, params)


func set_locale(locale: String) -> void:
	i18n.set_locale(locale)
	get_window().title = i18n.t("title")
	_refresh_static_text()
	_rebuild_language_menu()
	_refresh_recipe_book()


func show_message(text: String) -> void:
	message_label.text = text
	message_label.visible = not text.is_empty()


func show_effect(text: String) -> void:
	effect_generation += 1
	var generation := effect_generation
	effect_label.text = text
	effect_label.modulate.a = 1.0
	effect_label.visible = true
	if OS.get_environment("DAIDAI_TEST") != "1":
		_hide_effect_later(generation)


func update_state(state: Dictionary) -> void:
	var is_versus := bool(state.get("versus", false))
	_set_versus_layout(is_versus)
	# Gamepad glyphs in the hints follow pads connecting and disconnecting.
	if _has_gamepad() != layout_gamepad:
		layout_gamepad = not layout_gamepad
		_refresh_static_text()
	hi_label.text = "%s  %05d" % [translate("ui.hiscore"), int(state["hi_score"])]
	var elapsed := int(state["elapsed_seconds"])
	timer_label.text = "⏱️  %02d:%02d" % [elapsed / 60, elapsed % 60]
	if is_versus:
		var player_states: Array = state["players"]
		var wins: Array = state["round_wins"]
		round_label.text = "🏆  %d : %d" % [int(wins[0]), int(wins[1])]
		_update_player_labels(
			player_states[0], 0, score_label, length_label, combo_label, sequence_label, boost_label,
		)
		_update_player_labels(
			player_states[1],
			1,
			p2_score_label,
			p2_length_label,
			p2_combo_label,
			p2_sequence_label,
			p2_boost_label,
		)
	else:
		score_label.text = "%s  %05d" % [translate("ui.score"), int(state["score"])]
		score_label.add_theme_color_override("font_color", Color.WHITE)
		length_label.text = "📏  %d" % int(state["length"])
		var lives := int(state.get("lives", 0))
		lives_label.text = "❤️ ∞" if lives < 0 else "❤️ ×%d" % lives
		_update_combo_labels(state, combo_label, sequence_label, boost_label)
	_update_duo_labels(state, is_versus)
	var is_paused := bool(state["paused"])
	var is_game_over := bool(state["game_over"])
	restart_button.visible = is_game_over
	var next_round := bool(state.get("next_round", false))
	if next_round != restart_next_round:
		restart_next_round = next_round
		_refresh_restart_text()
	mode_button.visible = bool(state.get("mode_selectable", false)) and (is_paused or is_game_over)
	if mode_button.visible:
		var mode_text := translate("mode." + str(state.get("mode", "normal")))
		var shortcut := _gamepad_glyph("LB") if _has_gamepad() else "M"
		mode_button.text = "%s ⇄  %s" % [shortcut, mode_text]
	instructions.visible = is_paused or is_game_over
	_update_input_buttons(
		state.get("players", []) if is_versus and (is_paused or is_game_over) else [],
	)
	var visibility := _utility_visibility(
		is_paused,
		is_game_over,
		_has_touch_controls(),
		bool(state.get("versus_supported", false)),
		is_versus,
	)
	pause_button.visible = visibility["pause"]
	mute_button.visible = visibility["mute"]
	language_button.visible = visibility["language"]
	players_button.visible = visibility["players"]
	duo_button.visible = visibility["duo"]
	recipes_button.visible = visibility["recipes"]
	utility_container.visible = (
		pause_button.visible
		or mute_button.visible
		or language_button.visible
		or players_button.visible
		or duo_button.visible
		or recipes_button.visible
	)
	# The centre overlay checks which utility buttons it must clear.
	_layout_center_overlay()
	var pause_icon := ICON_PLAY if is_paused else ICON_PAUSE
	_set_utility_button(pause_button, pause_icon, "A")
	pause_button.disabled = is_game_over
	var mute_icon := ICON_MUTED if bool(state["muted"]) else ICON_VOLUME
	_set_utility_button(mute_button, mute_icon, "X")
	_set_utility_button(language_button, ICON_LANGUAGE, "Y")
	_set_utility_button(players_button, null, "SELECT")
	players_button.text = "2P" if is_versus else "1P"
	_set_utility_button(duo_button, null, "L3")
	_set_utility_button(recipes_button, ICON_RECIPES, "RB")
	if not language_button.visible:
		_close_language_menu()
	if not recipes_button.visible:
		_close_recipe_book()


func _update_combo_labels(
	state: Dictionary, combo: Label, sequence: Label, boost: Label,
) -> void:
	var color_index := int(state["combo_color"])
	var count := int(state["combo_count"])
	combo.text = "● ×%d" % count if count > 0 else ""
	combo.modulate = DaiDaiRules.COLORS[color_index] if color_index >= 0 else Color.WHITE
	sequence.text = sequence_text(state.get("color_history", []))
	if bool(state["boost_active"]):
		boost.text = "🔥 ×%d  %.1fs" % [
			int(state["boost_multiplier"]),
			float(state["boost_remaining"]),
		]
		boost.visible = true
	else:
		boost.visible = false


## Co-op and territory reuse the versus top bar: the round slot shows the team
## score or the territory shares, co-op shows the shared lives, and territory
## counts its timer down and shows the tug-of-war bar.
func _update_duo_labels(state: Dictionary, is_versus: bool) -> void:
	var duo: Dictionary = state.get("duo", {})
	var duo_mode := str(duo.get("mode", "")) if is_versus else ""
	if duo_mode == DaiDaiDuoModes.COOP:
		round_label.text = "🤝  %05d   🏆 %05d" % [
			int(duo.get("team_score", 0)), int(duo.get("best", 0)),
		]
		lives_label.text = "❤️ ×%d" % int(state.get("lives", 0))
	elif duo_mode == DaiDaiDuoModes.TERRITORY:
		var shares: Array = duo.get("territory", [0.0, 0.0])
		round_label.text = "🗺️  %d%% : %d%%" % [roundi(shares[0]), roundi(shares[1])]
		var left := int(duo.get("time_left", 0))
		timer_label.text = "⏳  %02d:%02d" % [left / 60, left % 60]
		territory_bar.set_shares(float(shares[0]), float(shares[1]))
	lives_label.visible = not is_versus or duo_mode == DaiDaiDuoModes.COOP
	territory_bar.visible = duo_mode == DaiDaiDuoModes.TERRITORY
	duo_button.text = str(duo.get("icon", ""))
	duo_button.tooltip_text = "%s: %s (%s)" % [
		translate("btn.duoMode"),
		str(duo.get("label", "")),
		_gamepad_glyph("L3") if _has_gamepad() else "M",
	]


## Shows the versus input-device pickers for `player_states`; an empty array hides them.
func _update_input_buttons(player_states: Array) -> void:
	for i in range(input_buttons.size()):
		var button := input_buttons[i]
		button.visible = i < player_states.size() and player_states.size() == input_buttons.size()
		if not button.visible:
			continue
		var player_state: Dictionary = player_states[i]
		var key := INPUT_KEYS[i]
		button.text = "[%s]  %s %s" % [
			key, DaiDaiPlayer.NAMES[i], str(player_state.get("input_text", "")),
		]
		var tooltip := translate("btn.inputDevice", {"player": DaiDaiPlayer.NAMES[i], "key": key})
		tooltip += "\n" + _claim_pad_hint()
		var missing_pad := int(player_state.get("missing_pad", 0))
		if missing_pad > 0:
			tooltip += "\n⚠ " + translate("hint.padMissing", {"n": missing_pad})
		button.tooltip_text = tooltip


func _claim_pad_hint() -> String:
	return translate("hint.claimPad", {"btn": _gamepad_glyph("LB")})


func _update_player_labels(
	state: Dictionary,
	index: int,
	score: Label,
	length: Label,
	combo: Label,
	sequence: Label,
	boost: Label,
) -> void:
	score.text = "%s  %05d" % [DaiDaiPlayer.NAMES[index], int(state["score"])]
	score.add_theme_color_override("font_color", DaiDaiPlayer.UI_COLORS[index])
	length.text = "📏  %d" % int(state["length"]) if bool(state["alive"]) else "💀"
	_update_combo_labels(state, combo, sequence, boost)


func _set_versus_layout(is_versus: bool) -> void:
	if is_versus == layout_versus:
		return
	layout_versus = is_versus
	var order: Array = (
		[
			score_label, length_label, combo_label, sequence_label, boost_label, timer_label,
			round_label, p2_score_label, p2_length_label, p2_combo_label, p2_sequence_label,
			p2_boost_label, hi_label, lives_label,
		]
		if is_versus
		else [
			hi_label, score_label, timer_label, lives_label, length_label, combo_label,
			sequence_label, boost_label, round_label, p2_score_label, p2_length_label,
			p2_combo_label, p2_sequence_label, p2_boost_label,
		]
	)
	for i in range(order.size()):
		info_container.move_child(order[i], i)
	for label in [round_label, p2_score_label, p2_length_label, p2_combo_label, p2_sequence_label]:
		label.visible = is_versus
	p2_boost_label.visible = false
	lives_label.visible = not is_versus
	_apply_responsive_layout()
	_refresh_static_text()


func _utility_visibility(
	is_paused: bool,
	is_game_over: bool,
	has_touch: bool,
	versus_supported: bool = false,
	is_versus: bool = false,
) -> Dictionary:
	var is_playing := not is_paused and not is_game_over
	return {
		"pause": has_touch and not is_game_over,
		"mute": not is_playing,
		"language": is_paused and not is_game_over,
		"players": versus_supported and not is_playing,
		"duo": is_versus and versus_supported and not is_playing,
		"recipes": is_paused and not is_game_over,
	}


func toggle_language_menu() -> void:
	_close_recipe_book()
	language_menu.visible = not language_menu.visible
	if language_menu.visible and language_list.get_child_count() > 0:
		(language_list.get_child(0) as Control).grab_focus()
	else:
		_release_control_focus()


## Emoji strip for the most recent eaten colors (oldest first).
static func sequence_text(history: Array) -> String:
	var text := ""
	for color_index in history:
		text += DaiDaiRules.COLOR_EMOJI[int(color_index)]
	return text


func toggle_recipe_book(discovered: Array[String]) -> void:
	recipe_discovered = discovered.duplicate()
	if recipe_book.visible:
		_close_recipe_book()
		return
	_close_language_menu()
	_refresh_recipe_book()
	recipe_book.visible = true


## Five-of-a-kind magic is always listed; sequence recipes stay hidden until
## the player discovers at least one variant of them.
func recipe_book_text(discovered: Array[String]) -> String:
	var counts := {"rainbow": 0, "duet": 0, "mix": 0}
	var variants := {"duet": [], "mix": []}
	for recipe_id in discovered:
		var parts := recipe_id.split(":")
		var kind := parts[0]
		if not counts.has(kind):
			continue
		counts[kind] = int(counts[kind]) + 1
		if parts.size() > 1 and variants.has(kind):
			var pair := parts[1].split("-")
			if pair.size() == 2:
				variants[kind].append(
					DaiDaiRules.COLOR_EMOJI[int(pair[0])] + DaiDaiRules.COLOR_EMOJI[int(pair[1])]
				)
	var found := 0
	var total := 0
	for kind in DaiDaiRules.RECIPE_TOTALS:
		found += int(counts[kind])
		total += int(DaiDaiRules.RECIPE_TOTALS[kind])
	var lines: Array[String] = [
		"%s   %s" % [
			translate("recipes.title"),
			translate("recipes.progress", {"found": found, "total": total}),
		],
		"",
		translate("recipes.same"),
		"🔴 %s   🔵 %s   🟢 %s   🟠 %s   🟣 %s" % [
			translate("hint.combo.red"),
			translate("hint.combo.blue"),
			translate("hint.combo.green"),
			translate("hint.combo.orange"),
			translate("hint.combo.purple"),
		],
		"",
	]
	var params := {
		"sec": int(DaiDaiRules.RAINBOW_DURATION_MS / 1000.0),
		"bonus": DaiDaiRules.MIX_BONUS,
	}
	for kind in ["rainbow", "duet", "mix"]:
		if int(counts[kind]) == 0:
			lines.append(translate("recipes.locked"))
			continue
		var line := translate("recipes." + kind, params)
		if variants.has(kind):
			line += "  (%d/%d)  %s" % [
				int(counts[kind]),
				int(DaiDaiRules.RECIPE_TOTALS[kind]),
				" ".join(PackedStringArray(variants[kind])),
			]
		lines.append(line)
	return "\n".join(lines)


func _refresh_recipe_book() -> void:
	if recipe_label == null:
		return
	recipe_label.text = recipe_book_text(recipe_discovered)


func _close_recipe_book() -> void:
	if recipe_book == null:
		return
	recipe_book.visible = false


func play_rain_filter() -> void:
	rain_filter.visible = true
	var material := rain_filter.material as ShaderMaterial
	material.set_shader_parameter("strength", 1.0)
	var tween := create_tween()
	tween.tween_method(
		func(value: float) -> void: material.set_shader_parameter("strength", value),
		1.0,
		0.25,
		2.5,
	)
	tween.tween_method(
		func(value: float) -> void: material.set_shader_parameter("strength", value),
		0.25,
		0.0,
		1.0,
	)
	tween.tween_callback(func() -> void: rain_filter.visible = false)


func show_tribute(subtitle: String) -> void:
	var overlay := ColorRect.new()
	overlay.name = "TributeOverlay"
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.color = Color(0.0, 0.0, 0.0, 0.78)
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui_root.add_child(overlay)

	var static_shader := Shader.new()
	static_shader.code = """
shader_type canvas_item;
float hash(vec2 p) {
	return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
}
void fragment() {
	vec2 cell = floor(UV * vec2(320.0, 180.0));
	float noise = hash(cell + floor(TIME * 16.0));
	COLOR = vec4(vec3(noise), 0.35);
}
"""
	var static_rect := ColorRect.new()
	static_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var static_material := ShaderMaterial.new()
	static_material.shader = static_shader
	static_rect.material = static_material
	static_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.add_child(static_rect)

	var subtitle_label := Label.new()
	subtitle_label.text = subtitle
	subtitle_label.add_theme_font_size_override("font_size", 48)
	subtitle_label.add_theme_color_override("font_color", Color.WHITE)
	subtitle_label.add_theme_color_override("font_shadow_color", Color(1.0, 0.2, 0.55, 0.9))
	subtitle_label.add_theme_constant_override("shadow_offset_x", 4)
	subtitle_label.add_theme_constant_override("shadow_offset_y", 4)
	subtitle_label.position = Vector2(ui_root.size.x, ui_root.size.y / 2.0 - 40.0)
	overlay.add_child(subtitle_label)
	var tween := create_tween()
	tween.tween_property(
		subtitle_label,
		"position:x",
		-subtitle_label.get_minimum_size().x - ui_root.size.x,
		5.0,
	)
	tween.tween_property(overlay, "modulate:a", 0.0, 0.6)
	tween.tween_callback(overlay.queue_free)


func _build_hud() -> void:
	_build_screen_filters()
	top_panel = PanelContainer.new()
	top_panel.name = "InfoBar"
	top_panel.set_anchors_preset(Control.PRESET_TOP_LEFT)
	top_panel.size = Vector2(1280.0, 42.0)
	var panel_style := StyleBoxFlat.new()
	panel_style.bg_color = Color(0.0, 0.0, 0.0, 0.68)
	panel_style.border_width_bottom = 1
	panel_style.border_color = Color(1.0, 1.0, 1.0, 0.18)
	top_panel.add_theme_stylebox_override("panel", panel_style)
	ui_root.add_child(top_panel)

	info_container = HBoxContainer.new()
	info_container.alignment = BoxContainer.ALIGNMENT_CENTER
	info_container.add_theme_constant_override("separation", 22)
	top_panel.add_child(info_container)
	hi_label = _info_label()
	score_label = _info_label()
	timer_label = _info_label()
	length_label = _info_label()
	lives_label = _info_label()
	lives_label.add_theme_color_override("font_color", Color8(255, 110, 130))
	combo_label = _info_label()
	sequence_label = _info_label()
	sequence_label.name = "ColorSequence"
	boost_label = _info_label()
	boost_label.add_theme_color_override("font_color", Color8(255, 102, 68))
	round_label = _info_label()
	round_label.add_theme_color_override("font_color", Color8(255, 221, 87))
	p2_score_label = _info_label()
	p2_length_label = _info_label()
	p2_combo_label = _info_label()
	p2_sequence_label = _info_label()
	p2_sequence_label.name = "P2ColorSequence"
	p2_boost_label = _info_label()
	p2_boost_label.add_theme_color_override("font_color", Color8(255, 102, 68))
	for label in _info_labels():
		info_container.add_child(label)
	for label in [round_label, p2_score_label, p2_length_label, p2_combo_label, p2_boost_label]:
		label.visible = false

	github_button = Button.new()
	github_button.name = "GitHub"
	github_button.icon = ICON_GITHUB
	github_button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	github_button.expand_icon = true
	github_button.flat = true
	github_button.focus_mode = Control.FOCUS_NONE
	github_button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	github_button.position = Vector2(7.0, 5.0)
	github_button.size = Vector2(32.0, 32.0)
	github_button.tooltip_text = "GitHub"
	github_button.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	ui_root.add_child(github_button)

	message_label = Label.new()
	message_label.name = "Message"
	message_label.set_anchors_preset(Control.PRESET_TOP_LEFT)
	message_label.position = Vector2.ZERO
	message_label.size = Vector2(500.0, 180.0)
	message_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	message_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	message_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	message_label.add_theme_font_size_override("font_size", 28)
	message_label.add_theme_color_override("font_color", Color8(255, 221, 87))
	message_label.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.9))
	message_label.add_theme_constant_override("shadow_offset_x", 3)
	message_label.add_theme_constant_override("shadow_offset_y", 3)
	message_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui_root.add_child(message_label)

	effect_label = Label.new()
	effect_label.name = "EffectText"
	effect_label.set_anchors_preset(Control.PRESET_TOP_LEFT)
	effect_label.position = Vector2.ZERO
	effect_label.size = Vector2(600.0, 48.0)
	effect_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	effect_label.add_theme_font_size_override("font_size", 22)
	effect_label.add_theme_color_override("font_color", Color8(255, 221, 87))
	effect_label.add_theme_color_override("font_shadow_color", Color(1.0, 0.65, 0.0, 0.8))
	effect_label.add_theme_constant_override("shadow_offset_x", 2)
	effect_label.add_theme_constant_override("shadow_offset_y", 2)
	effect_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	effect_label.visible = false
	ui_root.add_child(effect_label)

	restart_button = Button.new()
	restart_button.name = "Restart"
	restart_button.set_anchors_preset(Control.PRESET_TOP_LEFT)
	restart_button.position = Vector2.ZERO
	restart_button.size = RESTART_SIZE
	restart_button.focus_mode = Control.FOCUS_NONE
	restart_button.add_theme_font_size_override("font_size", 20)
	var restart_style := StyleBoxFlat.new()
	restart_style.bg_color = Color8(255, 190, 75)
	restart_style.corner_radius_top_left = 29
	restart_style.corner_radius_top_right = 29
	restart_style.corner_radius_bottom_left = 29
	restart_style.corner_radius_bottom_right = 29
	restart_style.border_width_left = 2
	restart_style.border_width_top = 2
	restart_style.border_width_right = 2
	restart_style.border_width_bottom = 2
	restart_style.border_color = Color(1.0, 1.0, 1.0, 0.7)
	restart_button.add_theme_stylebox_override("normal", restart_style)
	var restart_hover := restart_style.duplicate() as StyleBoxFlat
	restart_hover.bg_color = Color8(255, 213, 106)
	restart_button.add_theme_stylebox_override("hover", restart_hover)
	var restart_pressed := restart_style.duplicate() as StyleBoxFlat
	restart_pressed.bg_color = Color8(230, 157, 52)
	restart_button.add_theme_stylebox_override("pressed", restart_pressed)
	restart_button.add_theme_stylebox_override("disabled", restart_style)
	restart_button.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	restart_button.visible = false
	ui_root.add_child(restart_button)

	mode_button = Button.new()
	mode_button.name = "ModeToggle"
	mode_button.set_anchors_preset(Control.PRESET_TOP_LEFT)
	mode_button.size = MODE_SIZE
	mode_button.focus_mode = Control.FOCUS_NONE
	mode_button.add_theme_font_size_override("font_size", 16)
	mode_button.add_theme_stylebox_override(
		"normal",
		_round_style(Color(0.1, 0.42, 0.37, 0.94), 22, Color(0.82, 1.0, 0.94, 0.9), 2),
	)
	mode_button.add_theme_stylebox_override(
		"hover",
		_round_style(Color(0.16, 0.55, 0.47, 0.98), 22, Color(0.9, 1.0, 0.97, 1.0), 2),
	)
	mode_button.add_theme_stylebox_override(
		"pressed",
		_round_style(Color(0.06, 0.28, 0.25, 0.98), 22, Color(0.72, 1.0, 0.9, 0.95), 2),
	)
	mode_button.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	mode_button.visible = false
	ui_root.add_child(mode_button)

	for i in range(DaiDaiPlayer.NAMES.size()):
		var color := DaiDaiPlayer.UI_COLORS[i]
		var button := Button.new()
		button.name = "%sInput" % DaiDaiPlayer.NAMES[i]
		button.set_anchors_preset(Control.PRESET_TOP_LEFT)
		button.size = INPUT_SIZE
		button.focus_mode = Control.FOCUS_NONE
		button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		button.add_theme_font_size_override("font_size", 16)
		button.add_theme_color_override("font_color", color)
		button.add_theme_color_override("font_hover_color", color.lightened(0.3))
		button.add_theme_color_override("font_pressed_color", color)
		var background := color.darkened(0.68)
		background.a = 0.94
		var normal := _round_style(background, 20, color, 2)
		normal.content_margin_left = 14
		normal.content_margin_right = 14
		button.add_theme_stylebox_override("normal", normal)
		var hover := normal.duplicate() as StyleBoxFlat
		hover.bg_color = background.lightened(0.15)
		button.add_theme_stylebox_override("hover", hover)
		var pressed := normal.duplicate() as StyleBoxFlat
		pressed.bg_color = background.darkened(0.3)
		button.add_theme_stylebox_override("pressed", pressed)
		button.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
		button.visible = false
		ui_root.add_child(button)
		input_buttons.append(button)

	instructions = Label.new()
	instructions.name = "Instructions"
	instructions.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	instructions.position = Vector2(-410.0, -58.0)
	instructions.size = Vector2(820.0, 42.0)
	instructions.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	instructions.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	instructions.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	instructions.add_theme_font_size_override("font_size", 12)
	instructions.add_theme_constant_override("line_spacing", 2)
	instructions.add_theme_color_override("font_color", Color(1.0, 1.0, 1.0, 0.85))
	instructions.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui_root.add_child(instructions)

	utility_container = VBoxContainer.new()
	utility_container.name = "UtilityButtons"
	utility_container.set_anchors_preset(Control.PRESET_TOP_LEFT)
	utility_container.position = Vector2.ZERO
	utility_container.size = Vector2(46.0, 160.0)
	utility_container.add_theme_constant_override("separation", 6)
	ui_root.add_child(utility_container)
	pause_button = _utility_button(ICON_PAUSE)
	mute_button = _utility_button(ICON_VOLUME)
	language_button = _utility_button(ICON_LANGUAGE)
	recipes_button = _utility_button(ICON_RECIPES)
	recipes_button.name = "RecipeBookButton"
	players_button = _utility_button(null)
	players_button.name = "PlayerMode"
	players_button.add_theme_font_size_override("font_size", 16)
	players_button.text = "1P"
	players_button.visible = false
	duo_button = _utility_button(null)
	duo_button.name = "DuoMode"
	duo_button.visible = false
	for button in [
		pause_button, mute_button, language_button, recipes_button, players_button, duo_button,
	]:
		utility_container.add_child(button)

	territory_bar = DaiDaiTerritoryBar.new()
	territory_bar.name = "TerritoryBar"
	territory_bar.visible = false
	ui_root.add_child(territory_bar)

	language_menu = PanelContainer.new()
	language_menu.name = "LanguageMenu"
	language_menu.set_anchors_preset(Control.PRESET_TOP_LEFT)
	language_menu.position = Vector2.ZERO
	language_menu.size = Vector2(196.0, 468.0)
	var menu_style := StyleBoxFlat.new()
	menu_style.bg_color = Color(0.0, 0.0, 0.0, 0.88)
	menu_style.corner_radius_top_left = 10
	menu_style.corner_radius_top_right = 10
	menu_style.corner_radius_bottom_left = 10
	menu_style.corner_radius_bottom_right = 10
	menu_style.content_margin_left = 8
	menu_style.content_margin_top = 8
	menu_style.content_margin_right = 8
	menu_style.content_margin_bottom = 8
	language_menu.add_theme_stylebox_override("panel", menu_style)
	language_list = VBoxContainer.new()
	language_menu.add_child(language_list)
	language_menu.visible = false
	ui_root.add_child(language_menu)
	_rebuild_language_menu()

	recipe_book = PanelContainer.new()
	recipe_book.name = "RecipeBook"
	recipe_book.set_anchors_preset(Control.PRESET_TOP_LEFT)
	recipe_book.add_theme_stylebox_override("panel", menu_style.duplicate())
	recipe_book.mouse_filter = Control.MOUSE_FILTER_IGNORE
	recipe_label = Label.new()
	recipe_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	recipe_label.add_theme_font_size_override("font_size", 14)
	recipe_label.add_theme_constant_override("line_spacing", 4)
	recipe_label.add_theme_color_override("font_color", Color(1.0, 1.0, 1.0, 0.92))
	recipe_book.add_child(recipe_label)
	recipe_book.visible = false
	ui_root.add_child(recipe_book)


func _rebuild_language_menu() -> void:
	if language_list == null:
		return
	for child in language_list.get_children():
		child.free()
	for locale in i18n.get_locales():
		var button := Button.new()
		button.text = "%s %s" % [LANGUAGE_FLAGS.get(locale, ""), i18n.lang_name(locale)]
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.flat = true
		if locale == i18n.get_locale():
			button.add_theme_color_override("font_color", Color8(255, 213, 74))
		button.pressed.connect(
			func() -> void:
				if game != null:
					game.call("set_language", locale)
				_close_language_menu()
		)
		language_list.add_child(button)


func _refresh_static_text() -> void:
	if restart_button == null:
		return
	_refresh_restart_text()
	pause_button.tooltip_text = (
		translate("hint.pauseGamepad", {"btn": _gamepad_glyph("A")})
		if _has_gamepad()
		else translate("hint.pauseKey")
	)
	mute_button.tooltip_text = translate("btn.sound")
	language_button.tooltip_text = translate("btn.language")
	recipes_button.tooltip_text = "%s (%s)" % [
		translate("btn.recipes"),
		_gamepad_glyph("RB") if _has_gamepad() else "R",
	]
	var players_hint := (
		translate("hint.playersGamepad", {"btn": _gamepad_glyph("SELECT")})
		if _has_gamepad()
		else translate("hint.playersKey")
	)
	players_button.tooltip_text = "%s (%s)" % [translate("btn.players"), players_hint]
	var controls := pause_button.tooltip_text
	if game != null and bool(game.call("versus_available")):
		controls += "   ·   %s" % players_hint
	# Shown even before a pad reports in: browsers list gamepads only after a press.
	if layout_versus:
		controls += "   ·   %s" % _claim_pad_hint()
	instructions.text = "%s   |   🔴 %s   🔵 %s   🟢 %s   🟠 %s   🟣 %s" % [
		controls,
		translate("hint.combo.red"),
		translate("hint.combo.blue"),
		translate("hint.combo.green"),
		translate("hint.combo.orange"),
		translate("hint.combo.purple"),
	]
	if OS.is_debug_build() or OS.has_feature("preview"):
		instructions.text += (
			"\n🧪 1–5: FX   ·   6: +1   ·   7 🌈  8 🔴🔵  9 🔴🟣"
			+ "   ·   ⇧1 🐟  ⇧2 🪰  ⇧3 🐸  ⇧4 🐢"
		)


func _refresh_restart_text() -> void:
	var label := translate("btn.nextRound" if restart_next_round else "btn.restart")
	restart_button.text = (
		"%s  %s" % [_gamepad_glyph("B"), label]
		if _has_gamepad()
		else "%s  %s" % ["▶️" if restart_next_round else "🔄", label]
	)


func _build_screen_filters() -> void:
	var vignette := ColorRect.new()
	vignette.name = "UnderwaterVignette"
	vignette.z_index = -10
	vignette.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var vignette_shader := Shader.new()
	if OS.has_feature("mobile") or OS.has_feature("web"):
		vignette_shader.code = """
shader_type canvas_item;
void fragment() {
	vec2 centered = UV - vec2(0.5);
	float edge = smoothstep(0.28, 0.72, length(centered));
	vec3 tint = vec3(0.02, 0.18, 0.16);
	COLOR = vec4(tint, 0.08 + edge * 0.28);
}
"""
	else:
		vignette_shader.code = """
shader_type canvas_item;
uniform sampler2D screen_texture : hint_screen_texture, filter_linear;
void fragment() {
	vec2 wave = vec2(
		sin(SCREEN_UV.y * 32.0 + TIME * 1.15),
		cos(SCREEN_UV.x * 29.0 - TIME * 0.9)
	) * SCREEN_PIXEL_SIZE * 1.35;
	vec3 scene_color = texture(screen_texture, SCREEN_UV + wave).rgb;
	vec2 centered = UV - vec2(0.5);
	float edge = smoothstep(0.28, 0.72, length(centered));
	vec3 underwater = scene_color * vec3(0.83, 1.0, 0.94) + vec3(0.0, 0.025, 0.035);
	underwater *= 1.0 - edge * 0.3;
	COLOR = vec4(underwater, 1.0);
}
"""
	var vignette_material := ShaderMaterial.new()
	vignette_material.shader = vignette_shader
	vignette.material = vignette_material
	ui_root.add_child(vignette)

	rain_filter = ColorRect.new()
	rain_filter.name = "RainFilter"
	rain_filter.z_index = -9
	rain_filter.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	rain_filter.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var rain_shader := Shader.new()
	if OS.has_feature("mobile") or OS.has_feature("web"):
		rain_shader.code = """
shader_type canvas_item;
uniform float strength : hint_range(0.0, 1.0) = 0.0;
void fragment() {
	COLOR = vec4(0.05, 0.12, 0.18, strength * 0.38);
}
"""
	else:
		rain_shader.code = """
shader_type canvas_item;
uniform sampler2D screen_texture : hint_screen_texture, filter_linear_mipmap;
uniform float strength : hint_range(0.0, 1.0) = 0.0;
void fragment() {
	vec2 px = SCREEN_PIXEL_SIZE * 2.0 * strength;
	vec4 sum = textureLod(screen_texture, SCREEN_UV, strength * 2.0) * 0.4;
	sum += textureLod(screen_texture, SCREEN_UV + vec2(px.x, 0.0), strength * 2.0) * 0.15;
	sum += textureLod(screen_texture, SCREEN_UV - vec2(px.x, 0.0), strength * 2.0) * 0.15;
	sum += textureLod(screen_texture, SCREEN_UV + vec2(0.0, px.y), strength * 2.0) * 0.15;
	sum += textureLod(screen_texture, SCREEN_UV - vec2(0.0, px.y), strength * 2.0) * 0.15;
	sum.rgb *= mix(1.0, 0.62, strength);
	COLOR = vec4(sum.rgb, strength);
}
"""
	var rain_material := ShaderMaterial.new()
	rain_material.shader = rain_shader
	rain_filter.material = rain_material
	rain_filter.visible = false
	ui_root.add_child(rain_filter)


func _info_label() -> Label:
	var label := Label.new()
	label.add_theme_font_size_override("font_size", 14)
	label.add_theme_color_override("font_color", Color.WHITE)
	return label


func _info_labels() -> Array[Label]:
	return [
		hi_label, score_label, timer_label, lives_label, length_label, combo_label,
		sequence_label, boost_label, round_label, p2_score_label, p2_length_label,
		p2_combo_label, p2_sequence_label, p2_boost_label,
	]


func _utility_button(icon: Texture2D) -> Button:
	var button := Button.new()
	button.icon = icon
	button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	button.expand_icon = true
	button.focus_mode = Control.FOCUS_NONE
	button.custom_minimum_size = Vector2(44.0, 44.0)
	button.add_theme_font_size_override("font_size", 20)
	button.add_theme_stylebox_override(
		"normal",
		_round_style(Color(0.1, 0.42, 0.37, 0.94), 22, Color(0.82, 1.0, 0.94, 0.9), 2),
	)
	button.add_theme_stylebox_override(
		"hover",
		_round_style(Color(0.16, 0.55, 0.47, 0.98), 22, Color(0.9, 1.0, 0.97, 1.0), 2),
	)
	button.add_theme_stylebox_override(
		"pressed",
		_round_style(Color(0.06, 0.28, 0.25, 0.98), 22, Color(0.72, 1.0, 0.9, 0.95), 2),
	)
	button.add_theme_stylebox_override(
		"disabled",
		_round_style(Color(0.0, 0.0, 0.0, 0.34), 22, Color(1.0, 1.0, 1.0, 0.12)),
	)
	button.add_theme_stylebox_override("focus", StyleBoxEmpty.new())

	var badge := Label.new()
	badge.name = "GamepadBadge"
	badge.position = Vector2(28.0, -5.0)
	badge.size = Vector2(21.0, 18.0)
	badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	badge.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	badge.add_theme_font_size_override("font_size", 10)
	badge.add_theme_color_override("font_color", Color(0.05, 0.08, 0.07))
	badge.add_theme_stylebox_override(
		"normal",
		_round_style(Color(0.95, 0.82, 0.3, 0.98), 9, Color(1.0, 1.0, 0.85, 0.8)),
	)
	badge.visible = false
	button.add_child(badge)
	return button


func _set_utility_button(button: Button, icon: Texture2D, gamepad_button: String) -> void:
	button.icon = icon
	var badge := button.get_node("GamepadBadge") as Label
	badge.visible = _has_gamepad()
	badge.text = _gamepad_glyph(gamepad_button) if badge.visible else ""


func _round_style(
	background: Color,
	radius: int,
	border: Color,
	border_width: int = 1,
) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = background
	style.corner_radius_top_left = radius
	style.corner_radius_top_right = radius
	style.corner_radius_bottom_left = radius
	style.corner_radius_bottom_right = radius
	style.border_width_left = border_width
	style.border_width_top = border_width
	style.border_width_right = border_width
	style.border_width_bottom = border_width
	style.border_color = border
	return style


func _apply_responsive_layout() -> void:
	var viewport_size := ui_root.size
	var width := viewport_size.x
	var mobile := width <= 720.0 or _has_touch_controls()
	mobile_layout = mobile
	var font_size := 11 if mobile else 14
	info_container.add_theme_constant_override(
		"separation", 5 if mobile else (14 if layout_versus else 22),
	)
	top_panel.position = Vector2.ZERO
	top_panel.size = Vector2(width, 42.0)
	utility_container.position = Vector2(width - UTILITY_COLUMN, 54.0)
	if territory_bar != null:
		var bar_width := clampf(width - 2.0 * (UTILITY_COLUMN + 8.0), 120.0, 360.0)
		territory_bar.position = Vector2((width - bar_width) / 2.0, TOP_BAR_HEIGHT + 4.0)
		territory_bar.size = Vector2(bar_width, DaiDaiTerritoryBar.HEIGHT)
	language_menu.position = Vector2(width - 260.0, 54.0)
	if recipe_book != null:
		var book_width := minf(420.0, width - 84.0)
		recipe_label.custom_minimum_size = Vector2(book_width - 16.0, 0.0)
		recipe_label.add_theme_font_size_override("font_size", 12 if mobile else 14)
		recipe_book.position = Vector2(width - 66.0 - book_width, 54.0)
		recipe_book.size = Vector2(book_width, 0.0)
	hi_label.visible = not mobile and not layout_versus
	for button in input_buttons:
		button.add_theme_font_size_override("font_size", 14 if mobile else 16)
	for label in _info_labels():
		if label != null:
			label.add_theme_font_size_override("font_size", font_size)
	if message_label != null:
		message_label.add_theme_font_size_override("font_size", 20 if mobile else 28)
		var message_width := minf(500.0, width - 24.0)
		message_label.position.x = (width - message_width) / 2.0
		message_label.size.x = message_width
	if effect_label != null:
		var effect_width := minf(600.0, width - 24.0)
		effect_label.position = Vector2((width - effect_width) / 2.0, 76.0)
		effect_label.size = Vector2(effect_width, 48.0)
	if instructions != null:
		instructions.add_theme_font_size_override("font_size", 10 if mobile else 12)
		var legend_width := minf(820.0, width - 16.0)
		var legend_height := 64.0 if mobile else 42.0
		var bottom_margin := 12.0 if mobile else 16.0
		instructions.set_anchors_preset(Control.PRESET_TOP_LEFT)
		instructions.position = Vector2(
			(width - legend_width) / 2.0,
			viewport_size.y - legend_height - bottom_margin,
		)
		instructions.size = Vector2(legend_width, legend_height)
	_layout_center_overlay()


func _on_viewport_size_changed() -> void:
	_resize_ui_root()
	_apply_responsive_layout()
	# The 1P/2P hint depends on whether the screen is big enough for versus.
	_refresh_static_text()


# Lays out the message, restart and mode buttons in the band between the top bar and
# the bottom instructions; on short screens the buttons share one row and move up.
func _layout_center_overlay() -> void:
	if (
		ui_root == null or message_label == null or restart_button == null
		or mode_button == null or instructions == null
	):
		return
	if input_buttons.size() == 2 and input_buttons[0].visible:
		_layout_input_overlay()
		return
	var width := ui_root.size.x
	var preferred_top := ui_root.size.y / 2.0 + 90.0
	var bottom_limit := instructions.position.y - 8.0
	var show_restart := restart_button.visible
	var show_mode := mode_button.visible
	var available_width := width - 24.0
	var restart_size := RESTART_SIZE
	var mode_size := MODE_SIZE
	var restart_natural := Vector2.ZERO
	var mode_natural := Vector2.ZERO
	if show_restart:
		restart_natural = _single_line_button_size(restart_button)
		restart_size = _fit_overlay_button(
			restart_button, RESTART_SIZE, restart_natural, available_width
		)
	if show_mode:
		mode_natural = _single_line_button_size(mode_button)
		mode_size = _fit_overlay_button(mode_button, MODE_SIZE, mode_natural, available_width)
	var side_by_side := false
	var buttons_height := 0.0
	if show_restart and show_mode:
		buttons_height = restart_size.y + OVERLAY_GAP + mode_size.y
		if preferred_top + buttons_height > bottom_limit:
			var row_scale := minf(
				1.0,
				(available_width - OVERLAY_GAP) / (RESTART_SIZE.x + MODE_SIZE.x),
			)
			var row_restart := Vector2(
				maxf(RESTART_SIZE.x * row_scale, restart_natural.x),
				maxf(RESTART_SIZE.y, restart_natural.y),
			)
			var row_mode := _fit_overlay_button(
				mode_button,
				Vector2(MODE_SIZE.x * row_scale, MODE_SIZE.y),
				_single_line_button_size(mode_button),
				available_width - OVERLAY_GAP - row_restart.x,
			)
			# Share a row only when the mode label fits beside restart without growing it.
			side_by_side = (
				row_restart.x + OVERLAY_GAP + row_mode.x <= available_width
				and row_mode.y <= row_restart.y
			)
			if side_by_side:
				restart_size = row_restart
				mode_size = row_mode
				buttons_height = row_restart.y
			else:
				mode_size = _fit_overlay_button(
					mode_button, MODE_SIZE, _single_line_button_size(mode_button), available_width
				)
	elif show_restart:
		buttons_height = restart_size.y
	elif show_mode:
		buttons_height = mode_size.y
	var buttons_top := maxf(
		TOP_BAR_HEIGHT + 4.0,
		minf(preferred_top, bottom_limit - buttons_height),
	)
	restart_button.size = restart_size
	mode_button.size = mode_size
	if side_by_side:
		var row_width := restart_button.size.x + OVERLAY_GAP + mode_button.size.x
		var row_left := (width - row_width) / 2.0
		restart_button.position = Vector2(
			row_left,
			buttons_top + (buttons_height - restart_button.size.y) / 2.0,
		)
		mode_button.position = Vector2(
			row_left + restart_button.size.x + OVERLAY_GAP,
			buttons_top + (buttons_height - mode_button.size.y) / 2.0,
		)
	else:
		restart_button.position = Vector2((width - restart_button.size.x) / 2.0, buttons_top)
		var mode_top := buttons_top
		if show_restart:
			mode_top += restart_button.size.y + OVERLAY_GAP
		mode_button.position = Vector2((width - mode_button.size.x) / 2.0, mode_top)
	var message_bottom := minf(preferred_top, buttons_top)
	var message_top := maxf(TOP_BAR_HEIGHT + 4.0, message_bottom - 180.0)
	message_label.position.y = message_top
	message_label.size.y = message_bottom - message_top


# Versus menus put the P1/P2 input pickers where the (hidden) mode button goes: one
# row below restart, stacked when the row would reach the utility column, and on
# short screens restart shares their row once that row sits below the utility column.
func _layout_input_overlay() -> void:
	var width := ui_root.size.x
	var preferred_top := ui_root.size.y / 2.0 + 90.0
	var bottom_limit := instructions.position.y - 8.0
	# Centred rows mirror the right-hand utility column's margin on the left.
	var row_limit := maxf(0.0, width - 2.0 * (UTILITY_COLUMN + 8.0))
	var sizes: Array[Vector2] = []
	var widest := INPUT_SIZE.x
	for button in input_buttons:
		var natural := _single_line_button_size(button)
		sizes.append(Vector2(maxf(INPUT_SIZE.x, natural.x), maxf(INPUT_SIZE.y, natural.y)))
		widest = maxf(widest, natural.x)
	if 2.0 * widest + INPUT_GAP <= row_limit:
		sizes[0].x = widest
		sizes[1].x = widest
	var pair_width := sizes[0].x + INPUT_GAP + sizes[1].x
	var pair_height := maxf(sizes[0].y, sizes[1].y)
	var inline := pair_width <= row_limit
	var inputs_height := pair_height if inline else sizes[0].y + INPUT_GAP + sizes[1].y
	# A long (wrapped) message keeps the room it needs above the buttons.
	var message_needed := 0.0
	if message_label.visible:
		message_label.update_minimum_size()
		message_needed = message_label.get_combined_minimum_size().y
	var show_restart := restart_button.visible
	var restart_natural := Vector2.ZERO
	var block_height := inputs_height
	if show_restart:
		restart_natural = _single_line_button_size(restart_button)
		block_height += maxf(RESTART_SIZE.y, restart_natural.y) + OVERLAY_GAP
	var buttons_top := _overlay_top(preferred_top, bottom_limit, block_height, message_needed)
	var shared_row := false
	if show_restart and buttons_top < preferred_top:
		var row_restart := Vector2(
			maxf(restart_natural.x, INPUT_SIZE.x), maxf(RESTART_SIZE.y, restart_natural.y),
		)
		var row_width := row_restart.x + OVERLAY_GAP + pair_width
		var row_height := maxf(row_restart.y, pair_height)
		var row_top := _overlay_top(preferred_top, bottom_limit, row_height, message_needed)
		if row_width <= width - 24.0 and (
			row_width <= row_limit or row_top >= _utility_bottom() + OVERLAY_GAP
		):
			shared_row = true
			buttons_top = row_top
			restart_button.size = row_restart
			restart_button.position = Vector2(
				(width - row_width) / 2.0, row_top + (row_height - row_restart.y) / 2.0,
			)
			var x := restart_button.position.x + row_restart.x + OVERLAY_GAP
			for i in range(input_buttons.size()):
				input_buttons[i].size = sizes[i]
				input_buttons[i].position = Vector2(x, row_top + (row_height - sizes[i].y) / 2.0)
				x += sizes[i].x + INPUT_GAP
	if not shared_row:
		var y := buttons_top
		if show_restart:
			restart_button.size = _fit_overlay_button(
				restart_button, RESTART_SIZE, restart_natural, width - 24.0,
			)
			restart_button.position = Vector2((width - restart_button.size.x) / 2.0, y)
			y += restart_button.size.y + OVERLAY_GAP
		var x := (width - pair_width) / 2.0
		for i in range(input_buttons.size()):
			var button := input_buttons[i]
			button.size = sizes[i]
			if inline:
				button.position = Vector2(x, y + (inputs_height - sizes[i].y) / 2.0)
				x += sizes[i].x + INPUT_GAP
			else:
				button.position = Vector2((width - sizes[i].x) / 2.0, y)
				y += sizes[i].y + INPUT_GAP
	var message_top := maxf(
		TOP_BAR_HEIGHT + 4.0, buttons_top - maxf(180.0, message_needed),
	)
	message_label.position.y = message_top
	message_label.size.y = buttons_top - message_top


# Top of a centre-overlay button block: as close to `preferred_top` as the legend
# allows, moved down when the message above needs `message_needed` pixels.
func _overlay_top(
	preferred_top: float, bottom_limit: float, block_height: float, message_needed: float,
) -> float:
	var lowest := bottom_limit - block_height
	var top := minf(preferred_top, lowest)
	top = maxf(top, minf(TOP_BAR_HEIGHT + 4.0 + message_needed, lowest))
	return maxf(TOP_BAR_HEIGHT + 4.0, top)


# Bottom edge of the visible utility buttons in the right-hand column.
func _utility_bottom() -> float:
	var bottom := utility_container.position.y
	var separation := float(utility_container.get_theme_constant("separation"))
	var first := true
	for child in utility_container.get_children():
		var button := child as Control
		if not button.visible:
			continue
		bottom += (0.0 if first else separation) + button.get_combined_minimum_size().y
		first = false
	return bottom

# Restores a button's label to one line and returns the size Godot requires for it.
func _single_line_button_size(button: Button) -> Vector2:
	button.text = button.text.replace("\n", " ")
	return button.get_combined_minimum_size()


# Sizes an overlay button to its preferred size within max_width; a label that does not
# fit on one line is wrapped at spaces so the button grows taller instead of wider.
func _fit_overlay_button(
	button: Button,
	preferred: Vector2,
	natural: Vector2,
	max_width: float,
) -> Vector2:
	var required := natural
	if natural.x > max_width:
		var font := button.get_theme_font("font")
		var font_size := button.get_theme_font_size("font_size")
		var padding := (
			natural.x
			- font.get_string_size(button.text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
		)
		var lines := PackedStringArray()
		var current := ""
		for word in button.text.split(" "):
			var candidate := word if current.is_empty() else current + " " + word
			var line_width := font.get_string_size(
				candidate, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size
			).x
			if current.is_empty() or word.is_empty() or line_width + padding <= max_width:
				current = candidate
			else:
				lines.append(current)
				current = word
		lines.append(current)
		button.text = "\n".join(lines)
		required = button.get_combined_minimum_size()
	return Vector2(
		minf(maxf(preferred.x, required.x), maxf(max_width, required.x)),
		maxf(preferred.y, required.y),
	)


func _resize_ui_root() -> void:
	ui_scale = _web_ui_scale()
	ui_root.scale = Vector2.ONE * ui_scale
	ui_root.size = get_viewport().get_visible_rect().size / ui_scale


func _web_ui_scale() -> float:
	if not OS.has_feature("web"):
		return 1.0
	var ratio = JavaScriptBridge.eval("window.devicePixelRatio || 1", true)
	return clampf(float(ratio), 1.0, 4.0)


func _has_touch_controls() -> bool:
	return DaiDaiWebQuality.has_coarse_pointer()


func _hide_effect_later(generation: int) -> void:
	await get_tree().create_timer(2.0).timeout
	if generation != effect_generation:
		return
	var tween := create_tween()
	tween.tween_property(effect_label, "modulate:a", 0.0, 0.3)
	tween.tween_callback(func() -> void: effect_label.visible = false)


func _close_language_menu() -> void:
	if language_menu == null:
		return
	language_menu.visible = false
	_release_control_focus()


func _release_control_focus() -> void:
	var focus_owner := get_viewport().gui_get_focus_owner()
	if focus_owner == null:
		return
	if (
		focus_owner == pause_button
		or focus_owner == mute_button
		or focus_owner == language_button
		or focus_owner == players_button
		or focus_owner == recipes_button
		or focus_owner == restart_button
		or focus_owner == mode_button
		or (focus_owner is Button and input_buttons.has(focus_owner))
		or language_menu.is_ancestor_of(focus_owner)
	):
		focus_owner.release_focus()


func _has_gamepad() -> bool:
	return not Input.get_connected_joypads().is_empty()


func _gamepad_glyph(button: String) -> String:
	if not _has_gamepad():
		return button
	var name := Input.get_joy_name(Input.get_connected_joypads()[0]).to_lower()
	var is_playstation := (
		"dualshock" in name
		or "dualsense" in name
		or "playstation" in name
		or "sony" in name
		or "054c" in name
	)
	if is_playstation:
		return {
			"A": "✕", "B": "◯", "X": "☐", "Y": "△", "LB": "L1", "RB": "R1", "SELECT": "❐",
		}.get(button, button)
	return {"A": "Ⓐ", "B": "Ⓑ", "X": "Ⓧ", "Y": "Ⓨ", "SELECT": "❐"}.get(button, button)
