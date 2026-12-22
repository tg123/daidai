extends Control
class_name DaiDaiUpgradePicker

## Shed-upgrade card picker plus the owned-upgrades strip. Lives under the
## HUD's responsive root; it follows the game's state every frame so the game
## only has to roll offers and apply picks.
##   Keyboard: ←/→ (or A/D, ↑/↓) choose, Enter picks, 1/2/3 pick directly.
##   Gamepad: D-pad or left stick chooses, A picks. Mouse/touch: tap a card.
## The highlighted card is picked automatically after TIMEOUT_SECONDS of
## unpaused time so the run never stalls.

signal picked(index: int)

const TIMEOUT_SECONDS := 10.0
const NARROW_WIDTH := 600.0
const CARD_GAP := 14
const STICK_PRESS := 0.6
const STICK_RELEASE := 0.3
const RARE_COLOR := Color8(255, 213, 74)
const CARD_BORDER := Color(0.82, 1.0, 0.94, 0.7)
const CARD_COLOR := Color(0.04, 0.17, 0.15, 0.97)
const SELECTED_COLOR := Color(0.1, 0.36, 0.31, 0.99)

var hud: DaiDaiHUD
var tracker: DaiDaiUpgrades
var game: DaiDaiGame
var dim: ColorRect
var panel: VBoxContainer
var title_label: Label
var card_row: BoxContainer
var cards: Array[PanelContainer] = []
var hint_label: Label
var build_label: Label
var selected := 0
var time_left := TIMEOUT_SECONDS
var reduced_quality := false
var _offer_key := ""
var _text_key := ""
var _stick_held := false
var _stick := Vector2.ZERO


func setup(owner_hud: DaiDaiHUD, upgrades: DaiDaiUpgrades, owner_game: DaiDaiGame) -> void:
	hud = owner_hud
	tracker = upgrades
	game = owner_game
	name = "UpgradePicker"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	reduced_quality = DaiDaiWebQuality.use_reduced_quality()
	_build()
	sync()


func _process(delta: float) -> void:
	sync()
	if not is_open():
		return
	time_left -= delta
	if time_left <= 0.0:
		confirm()
	else:
		_refresh_hint()


## Also checks the live game state: a pause takes effect before the next sync().
func is_open() -> bool:
	return (
		dim != null
		and dim.visible
		and tracker.is_choosing()
		and not game.paused
		and not game.game_over
	)


## Follows the game: shows a fresh offer, hides while paused, refreshes texts.
func sync() -> void:
	if tracker == null:
		return
	var offer_key := ""
	if tracker.is_choosing():
		offer_key = "%d|%s" % [tracker.sheds, ",".join(tracker.offer)]
	if offer_key != _offer_key:
		_offer_key = offer_key
		# A new offer starts on the middle card with a full countdown.
		selected = int(tracker.offer.size() / 2.0)
		time_left = TIMEOUT_SECONDS
		_text_key = ""
		# Stick releases are ignored while closed, so re-arm for the new offer.
		_stick_held = false
		_stick = Vector2.ZERO
	var text_key := ""
	if not offer_key.is_empty():
		text_key = "%s|%s|%s" % [offer_key, hud.i18n.get_locale(), _input_kind()]
	if text_key != _text_key:
		_text_key = text_key
		if not text_key.is_empty():
			_fill_cards()
	var showing := tracker.is_choosing() and not game.paused and not game.game_over
	if showing != dim.visible:
		dim.visible = showing
		if showing and not reduced_quality:
			panel.modulate.a = 0.0
			create_tween().tween_property(panel, "modulate:a", 1.0, 0.18)
	if showing:
		_refresh_hint()
		_layout()
	_refresh_build()


func confirm() -> void:
	pick(selected)


func pick(index: int) -> void:
	if not is_open() or index < 0 or index >= tracker.offer.size():
		return
	picked.emit(index)
	sync()


func move_selection(step: int) -> void:
	var count := tracker.offer.size()
	if count == 0:
		return
	selected = posmod(selected + step, count)
	_refresh_selection()


func _unhandled_input(event: InputEvent) -> void:
	if not is_open():
		return
	if event is InputEventKey:
		var key := event as InputEventKey
		if not key.pressed:
			return
		match key.keycode:
			KEY_LEFT, KEY_A, KEY_UP, KEY_W:
				move_selection(-1)
			KEY_RIGHT, KEY_D, KEY_DOWN, KEY_S:
				move_selection(1)
			KEY_ENTER, KEY_KP_ENTER:
				if not key.echo:
					confirm()
			KEY_1, KEY_2, KEY_3, KEY_KP_1, KEY_KP_2, KEY_KP_3:
				if not key.echo:
					var digit := key.keycode - (KEY_KP_1 if key.keycode >= KEY_KP_1 else KEY_1)
					pick(digit)
			_:
				# Space and the rest keep their game meaning (Space still pauses).
				return
	elif event is InputEventJoypadButton:
		var button := event as InputEventJoypadButton
		if not button.pressed:
			return
		match button.button_index:
			JOY_BUTTON_DPAD_LEFT, JOY_BUTTON_DPAD_UP:
				move_selection(-1)
			JOY_BUTTON_DPAD_RIGHT, JOY_BUTTON_DPAD_DOWN:
				move_selection(1)
			JOY_BUTTON_A:
				confirm()
			_:
				return
	elif event is InputEventJoypadMotion:
		var motion := event as InputEventJoypadMotion
		if motion.axis != JOY_AXIS_LEFT_X and motion.axis != JOY_AXIS_LEFT_Y:
			return
		# The stick is analog: one step per push, re-armed once both axes settle.
		var value := motion.axis_value
		if motion.axis == JOY_AXIS_LEFT_X:
			_stick.x = value
		else:
			_stick.y = value
		if absf(value) >= STICK_PRESS and not _stick_held:
			_stick_held = true
			move_selection(1 if value > 0.0 else -1)
		elif absf(_stick.x) <= STICK_RELEASE and absf(_stick.y) <= STICK_RELEASE:
			_stick_held = false
	elif not (event is InputEventScreenTouch or event is InputEventScreenDrag):
		return
	get_viewport().set_input_as_handled()


func _on_card_input(event: InputEvent, index: int) -> void:
	var tapped: bool = (
		event is InputEventMouseButton
		and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT
		and not event.pressed
	) or (event is InputEventScreenTouch and not event.pressed)
	if tapped:
		selected = index
		pick(index)
		get_viewport().set_input_as_handled()


func _build() -> void:
	dim = ColorRect.new()
	dim.name = "UpgradeOverlay"
	dim.color = Color(0.0, 0.03, 0.03, 0.55)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	dim.visible = false
	add_child(dim)

	panel = VBoxContainer.new()
	panel.name = "UpgradePanel"
	panel.alignment = BoxContainer.ALIGNMENT_CENTER
	panel.add_theme_constant_override("separation", 14)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dim.add_child(panel)
	title_label = _label(24, RARE_COLOR)
	title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	panel.add_child(title_label)
	card_row = BoxContainer.new()
	card_row.alignment = BoxContainer.ALIGNMENT_CENTER
	card_row.add_theme_constant_override("separation", CARD_GAP)
	card_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(card_row)
	for i in range(DaiDaiUpgrades.OFFER_SIZE):
		var card := PanelContainer.new()
		card.name = "UpgradeCard%d" % (i + 1)
		card.mouse_filter = Control.MOUSE_FILTER_STOP
		card.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		card.gui_input.connect(_on_card_input.bind(i))
		card.mouse_entered.connect(
			func() -> void:
				selected = i
				_refresh_selection()
		)
		var layout := BoxContainer.new()
		layout.name = "Layout"
		layout.alignment = BoxContainer.ALIGNMENT_CENTER
		layout.add_theme_constant_override("separation", 6)
		layout.mouse_filter = Control.MOUSE_FILTER_IGNORE
		card.add_child(layout)
		var icon := _label(40, Color.WHITE)
		icon.name = "Icon"
		icon.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		icon.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		layout.add_child(icon)
		var texts := VBoxContainer.new()
		texts.name = "Texts"
		texts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		texts.add_theme_constant_override("separation", 4)
		texts.mouse_filter = Control.MOUSE_FILTER_IGNORE
		layout.add_child(texts)
		for part in ["Name", "Desc", "Level"]:
			var label := _label(13, Color.WHITE)
			label.name = part
			label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			texts.add_child(label)
		(texts.get_node("Name") as Label).add_theme_font_size_override("font_size", 17)
		(texts.get_node("Name") as Label).add_theme_color_override("font_color", RARE_COLOR)
		(texts.get_node("Desc") as Label).add_theme_color_override(
			"font_color", Color(1.0, 1.0, 1.0, 0.9)
		)
		card_row.add_child(card)
		cards.append(card)
	hint_label = _label(13, Color(1.0, 1.0, 1.0, 0.85))
	hint_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	panel.add_child(hint_label)

	build_label = _label(14, Color.WHITE)
	build_label.name = "UpgradeBuild"
	var strip := StyleBoxFlat.new()
	strip.bg_color = Color(0.02, 0.08, 0.07, 0.72)
	strip.set_corner_radius_all(10)
	strip.content_margin_left = 10
	strip.content_margin_right = 10
	strip.content_margin_top = 4
	strip.content_margin_bottom = 4
	build_label.add_theme_stylebox_override("normal", strip)
	build_label.visible = false
	add_child(build_label)


func _fill_cards() -> void:
	title_label.text = hud.translate("upgrade.title")
	var show_keys := _input_kind() == "keys"
	for i in range(cards.size()):
		var card := cards[i]
		card.visible = i < tracker.offer.size()
		if not card.visible:
			continue
		var id := tracker.offer[i]
		var definition := DaiDaiUpgrades.card(id)
		var current := tracker.level(id)
		var maximum := int(definition["max"])
		var texts := card.get_node("Layout/Texts")
		(card.get_node("Layout/Icon") as Label).text = str(definition["icon"])
		(texts.get_node("Name") as Label).text = card_name(id)
		(texts.get_node("Desc") as Label).text = hud.translate(
			"upgrade.%s.desc" % id, DaiDaiUpgrades.text_params(id)
		)
		var tags: Array[String] = []
		if show_keys:
			tags.append("[%d]" % (i + 1))
		if bool(definition.get("rare", false)):
			tags.append(hud.translate("upgrade.rare"))
		if current == 0:
			tags.append(hud.translate("upgrade.new"))
		var empty := maximum - current - 1
		tags.append("★".repeat(current + 1) + ("☆".repeat(empty) if empty > 0 else ""))
		(texts.get_node("Level") as Label).text = "  ".join(tags)
	_refresh_selection()


func card_name(id: String) -> String:
	return hud.translate("upgrade.%s.name" % id)


func _refresh_selection() -> void:
	for i in range(cards.size()):
		var is_selected := i == selected
		var rare := (
			i < tracker.offer.size()
			and bool(DaiDaiUpgrades.card(tracker.offer[i]).get("rare", false))
		)
		var style := StyleBoxFlat.new()
		style.bg_color = SELECTED_COLOR if is_selected else CARD_COLOR
		style.set_corner_radius_all(14)
		style.set_border_width_all(4 if is_selected else 2)
		style.border_color = (
			Color.WHITE if is_selected else (RARE_COLOR if rare else CARD_BORDER)
		)
		style.content_margin_left = 12
		style.content_margin_right = 12
		style.content_margin_top = 10
		style.content_margin_bottom = 10
		cards[i].add_theme_stylebox_override("panel", style)
		cards[i].modulate = Color.WHITE if is_selected else Color(0.86, 0.86, 0.86)


func _refresh_hint() -> void:
	var hint := ""
	match _input_kind():
		"pad":
			hint = hud.translate("upgrade.hintPad", {"move": "✚", "btn": hud._gamepad_glyph("A")})
		"touch":
			hint = hud.translate("upgrade.hintTouch")
		_:
			hint = hud.translate("upgrade.hintKeys")
	var text := "%s   ·   %s" % [
		hint, hud.translate("upgrade.auto", {"sec": ceili(maxf(0.0, time_left))}),
	]
	if hint_label.text != text:
		hint_label.text = text


## Icons of every picked card (×level when stacked); a spent shell shows 💤.
func build_text() -> String:
	var parts: Array[String] = []
	for id in tracker.owned():
		var text := str(DaiDaiUpgrades.card(id)["icon"])
		var current := tracker.level(id)
		if current > 1:
			text += "×%d" % current
		if id == "shell" and not tracker.shell_ready:
			text += "💤"
		parts.append(text)
	return " ".join(parts)


func _refresh_build() -> void:
	var text := build_text()
	build_label.visible = (
		not text.is_empty() and not game.versus and not game.meta_ui.is_wall_open()
	)
	if not build_label.visible:
		return
	build_label.text = text
	var mobile := size.x <= 720.0 or DaiDaiWebQuality.has_coarse_pointer()
	build_label.add_theme_font_size_override("font_size", 12 if mobile else 14)
	build_label.reset_size()
	# Bottom-left, clear of the controls legend and the daily banner on menus.
	var bottom := size.y - 10.0
	if hud.instructions != null and hud.instructions.visible:
		bottom = minf(bottom, hud.instructions.position.y - 6.0)
	var banner := game.meta_ui.daily_banner
	if banner != null and banner.visible:
		bottom = minf(bottom, banner.position.y - 6.0)
	build_label.position = Vector2(10.0, bottom - build_label.size.y)


func _layout() -> void:
	var width := size.x
	var narrow := width < NARROW_WIDTH
	var mobile := width <= 720.0 or DaiDaiWebQuality.has_coarse_pointer()
	dim.position = Vector2.ZERO
	dim.size = size
	card_row.vertical = narrow
	var card_width := maxf(
		120.0,
		minf(420.0, width - 32.0)
		if narrow
		else minf(230.0, (width - 48.0 - CARD_GAP * 2.0) / DaiDaiUpgrades.OFFER_SIZE),
	)
	var icon_width := 52.0 if narrow else 0.0
	for card in cards:
		var layout := card.get_node("Layout") as BoxContainer
		layout.vertical = not narrow
		var icon := card.get_node("Layout/Icon") as Label
		icon.add_theme_font_size_override("font_size", 30 if narrow else 40)
		icon.custom_minimum_size = Vector2(icon_width, 0.0)
		var text_width := maxf(40.0, card_width - 24.0 - (icon_width + 6.0 if narrow else 0.0))
		for label in card.get_node("Layout/Texts").get_children():
			var text_label := label as Label
			text_label.custom_minimum_size = Vector2(text_width, 0.0)
			text_label.horizontal_alignment = (
				HORIZONTAL_ALIGNMENT_LEFT if narrow else HORIZONTAL_ALIGNMENT_CENTER
			)
		(card.get_node("Layout/Texts/Desc") as Label).add_theme_font_size_override(
			"font_size", 12 if mobile else 13
		)
		card.custom_minimum_size = Vector2(card_width, 0.0)
	title_label.add_theme_font_size_override("font_size", 19 if mobile else 24)
	title_label.custom_minimum_size = Vector2(clampf(width - 24.0, 40.0, 720.0), 0.0)
	hint_label.custom_minimum_size = Vector2(clampf(width - 24.0, 40.0, 720.0), 0.0)
	hint_label.add_theme_font_size_override("font_size", 12 if mobile else 13)
	panel.size = panel.get_combined_minimum_size()
	panel.position = ((size - panel.size) / 2.0).max(Vector2(0.0, 44.0))


func _input_kind() -> String:
	if not Input.get_connected_joypads().is_empty():
		return "pad"
	if DaiDaiWebQuality.has_coarse_pointer() or OS.has_feature("mobile"):
		return "touch"
	return "keys"


func _label(font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	label.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.85))
	label.add_theme_constant_override("shadow_offset_x", 1)
	label.add_theme_constant_override("shadow_offset_y", 1)
	return label
