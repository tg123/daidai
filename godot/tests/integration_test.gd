extends SceneTree

var failures: Array[String] = []


func _initialize() -> void:
	call_deferred("_run")


func _check(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)


class FakePlayGames:
	extends RefCounted

	var submitted: Array[int] = []
	var shown := 0
	var unlocked: Array[String] = []
	var achievements_shown := 0
	var sign_ins := 0

	func submitScore(_id: String, value: int) -> void:
		submitted.append(value)

	func showLeaderboard(_id: String) -> void:
		shown += 1

	func unlockAchievement(id: String) -> void:
		unlocked.append(id)

	func showAchievements() -> void:
		achievements_shown += 1

	func signIn() -> void:
		sign_ins += 1


func _fake_online_services(backend: FakePlayGames) -> DaiDaiOnlineServices:
	var services := DaiDaiOnlineServices.new()
	services._play_games = backend
	services._leaderboard_id = "test"
	services._achievement_ids = {"first_bean": "play_first_bean", "score_500": "play_score_500"}
	return services


func _check_leaderboard_retries() -> void:
	var backend := FakePlayGames.new()
	var leaderboard := _fake_online_services(backend)
	leaderboard._authenticated = true
	leaderboard.submit_score(100)
	leaderboard.submit_score(200)
	_check(backend.submitted == [100], "only one leaderboard submission is in flight")
	leaderboard._on_score_submitted(true, "test")
	_check(backend.submitted == [100, 200], "queued leaderboard score is sent after success")
	leaderboard._on_score_submitted(false, "test")
	_check(backend.submitted == [100, 200], "failed leaderboard submission is not retried in a loop")
	leaderboard.show_leaderboard()
	_check(
		backend.submitted == [100, 200, 200] and backend.shown == 1,
		"opening the leaderboard resends a failed score",
	)
	leaderboard._on_score_submitted(true, "test")
	leaderboard.show_leaderboard()
	_check(backend.submitted.size() == 3, "accepted leaderboard score is not resent")
	leaderboard.free()


func _check_play_achievements() -> void:
	var backend := FakePlayGames.new()
	var services := _fake_online_services(backend)
	services.unlock_achievement("first_bean")
	services.unlock_achievement("length_40")
	_check(backend.unlocked.is_empty(), "achievements wait for Play Games sign-in")
	services.show_achievements()
	_check(
		backend.sign_ins == 1 and backend.achievements_shown == 0,
		"opening achievements while signed out prompts sign-in",
	)
	services._on_user_authenticated(true)
	_check(
		backend.unlocked == ["play_first_bean"] and backend.achievements_shown == 1,
		"sign-in sends mapped unlocks and then opens achievements",
	)
	services.unlock_achievement("first_bean")
	_check(backend.unlocked.size() == 1, "an in-flight achievement is not requested twice")
	services._on_achievement_unlocked(false, "play_first_bean")
	services.unlock_achievement("score_500")
	_check(
		backend.unlocked == ["play_first_bean", "play_first_bean", "play_score_500"],
		"a failed achievement unlock is retried with the next request",
	)
	services._on_achievement_unlocked(true, "play_first_bean")
	services._on_achievement_unlocked(true, "play_score_500")
	services.show_achievements()
	_check(backend.unlocked.size() == 3, "confirmed achievements are not resent")
	services.free()


func _check_play_sign_in_serialization() -> void:
	var backend := FakePlayGames.new()
	var services := _fake_online_services(backend)
	services._auth_check_pending = true
	services.show_leaderboard()
	_check(backend.sign_ins == 0, "a Play Games screen tap waits for the startup auth check")
	services._on_user_authenticated(false)
	_check(
		backend.sign_ins == 1 and services._show_after_sign_in == "leaderboard",
		"a signed-out startup check signs in and keeps the requested screen",
	)
	services.show_leaderboard()
	_check(backend.sign_ins == 1, "a second tap does not start another sign-in")
	services._on_user_authenticated(true)
	_check(backend.shown == 1, "the requested screen opens after the manual sign-in")
	services._authenticated = false
	services.show_achievements()
	_check(backend.sign_ins == 2, "a tap after the startup check signs in immediately")
	services._on_user_authenticated(false)
	_check(
		services._show_after_sign_in.is_empty() and backend.achievements_shown == 0,
		"a failed manual sign-in drops the requested screen",
	)
	services.free()


func _key(keycode: Key) -> InputEventKey:
	var event := InputEventKey.new()
	event.keycode = keycode
	event.pressed = true
	return event


func _left_trigger(value: float) -> InputEventJoypadMotion:
	var event := InputEventJoypadMotion.new()
	event.axis = JOY_AXIS_TRIGGER_LEFT
	event.axis_value = value
	return event


func _check_play_games_shortcuts(game: DaiDaiGame) -> void:
	var backend := FakePlayGames.new()
	var services := game.online_services
	services._play_games = backend
	services._leaderboard_id = "test"
	services._achievement_ids = {"first_bean": "play_first_bean"}
	services._authenticated = true
	var was_paused := game.paused
	game.set_paused(true)
	game._refresh_ui()
	var meta := game.meta_ui
	_check(game.hud.leaderboard_button.visible, "leaderboard button shows with a backend")
	_check(
		game.hud.leaderboard_button.tooltip_text.ends_with("(L)"),
		"leaderboard tooltip shows its keyboard shortcut",
	)
	meta._unhandled_input(_key(KEY_L))
	_check(backend.shown == 1, "L opens the leaderboard from the menu")
	meta._unhandled_input(_left_trigger(1.0))
	meta._unhandled_input(_left_trigger(1.0))
	_check(backend.shown == 2, "a held LT opens the leaderboard once")
	meta._unhandled_input(_left_trigger(0.0))
	meta.open_wall()
	_check(meta.wall_play_games.visible, "Play Games achievements button shows with a backend")
	meta._unhandled_input(_key(KEY_L))
	meta._unhandled_input(_left_trigger(1.0))
	_check(
		backend.achievements_shown == 2 and backend.shown == 2 and meta.is_wall_open(),
		"L and LT open Play Games achievements from the wall",
	)
	meta._unhandled_input(_left_trigger(0.0))
	meta.close_wall()
	game.set_paused(false)
	game._refresh_ui()
	meta._unhandled_input(_key(KEY_L))
	meta._unhandled_input(_left_trigger(1.0))
	meta._unhandled_input(_left_trigger(0.0))
	_check(backend.shown == 2, "leaderboard shortcuts are ignored during play")
	services._play_games = null
	services._leaderboard_id = ""
	services._achievement_ids = {}
	services._authenticated = false
	game.set_paused(was_paused)
	game._refresh_ui()
	meta._unhandled_input(_key(KEY_L))
	_check(backend.shown == 2, "leaderboard shortcut is inert without a backend")


func _run() -> void:
	OS.set_environment("DAIDAI_TEST", "1")
	var i18n := DaiDaiI18n.new()
	i18n.initialize()
	var original_locale := i18n.get_locale()
	_check(i18n.get_locales().size() == 13, "all 13 locales are loaded")
	_check(i18n.pick_lang("zh-Hant-HK") == "zh-tw", "Traditional Chinese tags resolve")
	_check(i18n.pick_lang("zh_Hant_TW") == "zh-tw", "Godot underscore locales resolve")
	_check(i18n.pick_lang("en-GB") == "en-us", "language prefixes resolve")
	i18n.set_locale("en-us")
	_check(i18n.t("ui.score") == "SCORE", "English translations load")
	_check(i18n.t("fx.boost", {"mult": 4}).contains("4"), "translation parameters interpolate")
	_check(i18n.t("missing.test.key") == "missing.test.key", "missing translations fall back to key")
	i18n.set_locale(original_locale)
	_check(
		not DaiDaiWebQuality.use_reduced_quality(),
		"native builds keep the desktop quality profile",
	)

	var ui_font := load("res://assets/fonts/ui_font.tres") as Font
	_check(ui_font != null, "bundled UI font loads")
	var emoji_font := load("res://assets/fonts/NotoColorEmoji.ttf") as FontFile
	_check(emoji_font != null, "bundled color emoji font loads")
	if emoji_font != null:
		_check(
			not emoji_font.disable_embedded_bitmaps,
			"color emoji keeps its embedded bitmap glyphs",
		)
		for glyph in ["🔴", "🔵", "🟢", "🟠", "🟣"]:
			_check(
				emoji_font.has_char(glyph.unicode_at(0)),
				"color emoji font covers combo marker %s" % glyph,
			)
	if ui_font != null:
		for glyph in [
			"A", "é", "中", "繁", "あ", "한", "Я", "ไ", "←", "⏱", "↔", "●",
			"↑", "♪", "文", "␣", "★", "✦", "☂", "✿", "♥", "∞", "🌐", "🔴",
			"📏", "🔥", "🧪", "🏆", "🇨", "✂", "🆚", "🎮", "💀", "▶",
			"⌨", "🖱", "⚠",
		]:
			_check(ui_font.has_char(glyph.unicode_at(0)), "UI font covers %s" % glyph)
		var emoji_fallback_index := -1
		var symbol_fallback_index := -1
		for i in range(ui_font.fallbacks.size()):
			var fallback := ui_font.fallbacks[i]
			if fallback.resource_path.ends_with("NotoColorEmoji.ttf"):
				emoji_fallback_index = i
			elif fallback.resource_path.ends_with("NotoSansSymbols2-Regular.ttf"):
				symbol_fallback_index = i
		_check(
			emoji_fallback_index >= 0
			and symbol_fallback_index >= 0
			and emoji_fallback_index < symbol_fallback_index,
			"color emoji fallback precedes monochrome symbols",
		)

	var audio_names := [
		"eat", "die", "drop", "freeze", "laser", "warp", "thunder1", "thunder2",
		"rainloop", "speedup", "speedown", "beat", "fade", "loop", "popo", "start",
		"select", "music",
	]
	for audio_name in audio_names:
		var path := "res://assets/audio/%s.ogg" % audio_name
		_check(ResourceLoader.exists(path), "%s is importable" % path)
		_check(load(path) is AudioStreamOggVorbis, "%s is Vorbis audio" % path)

	var packed_scene := load("res://scenes/Main.tscn") as PackedScene
	var main := packed_scene.instantiate()
	root.add_child(main)
	var game := main as DaiDaiGame
	game.set_process(false)
	game.bean_spawner.set_process(false)
	var audio := game.audio as DaiDaiAudio
	audio.set_muted(true)
	await process_frame
	_check(
		ProjectSettings.get_setting("display/window/stretch/mode") == "disabled",
		"board and HUD use real window dimensions",
	)
	_check(game.hud.hi_label != null, "HUD creates high-score label")
	_check(game.hud.score_label != null, "HUD creates score label")
	_check(game.hud.language_list.get_child_count() == 13, "HUD lists every locale")
	_check(audio.is_muted(), "tests mute audio through its public API")
	audio.set_application_active(false)
	_check(
		AudioServer.is_bus_mute(AudioServer.get_bus_index("Master")),
		"focus loss mutes every active sound",
	)
	audio.set_application_active(true)
	_check(
		not AudioServer.is_bus_mute(AudioServer.get_bus_index("Master")),
		"focus return restores the audio bus",
	)
	game.set_paused(false)
	game._set_application_focus(false)
	_check(game.paused, "focus loss pauses active gameplay")
	game._set_application_focus(true)
	_check(
		game.hud.instructions.autowrap_mode == TextServer.AUTOWRAP_WORD_SMART,
		"paused combo hints wrap instead of clipping",
	)
	if OS.is_debug_build():
		_check(game.hud.instructions.text.contains("1–5"), "paused hints expose debug effect keys")
	_check(
		game.hud.pause_button.focus_mode == Control.FOCUS_NONE,
		"pause button cannot retain keyboard focus",
	)
	_check(
		game.hud.mute_button.focus_mode == Control.FOCUS_NONE,
		"mute button cannot retain keyboard focus",
	)
	_check(
		game.hud.language_button.focus_mode == Control.FOCUS_NONE,
		"language button cannot retain keyboard focus",
	)
	_check(game.hud.github_button != null, "HUD keeps the GitHub repository link")
	_check(
		game.hud.github_button.mouse_default_cursor_shape == Control.CURSOR_POINTING_HAND,
		"GitHub link uses the browser-style pointing cursor",
	)
	var desktop_playing_controls := game.hud._utility_visibility(false, false, false)
	_check(
		not desktop_playing_controls["pause"]
		and not desktop_playing_controls["mute"]
		and not desktop_playing_controls["language"],
		"desktop play hides all utility controls",
	)
	var touch_playing_controls := game.hud._utility_visibility(false, false, true)
	_check(
		touch_playing_controls["pause"]
		and not touch_playing_controls["mute"]
		and not touch_playing_controls["language"],
		"touch play shows only pause",
	)
	var desktop_paused_controls := game.hud._utility_visibility(true, false, false)
	_check(
		not desktop_paused_controls["pause"]
		and desktop_paused_controls["mute"]
		and desktop_paused_controls["language"],
		"desktop pause exposes mute and language",
	)
	_check(game.online_services != null, "game creates the online services facade")
	var saved_mode := game.mode
	game.mode = DaiDaiGame.MODE_NORMAL
	_check(game.counts_for_leaderboard(), "normal solo runs count for the leaderboard")
	game.mode = DaiDaiGame.MODE_DAIDAI
	_check(not game.counts_for_leaderboard(), "unlimited-lives Daidai runs skip the leaderboard")
	game.mode = DaiDaiGame.MODE_NORMAL
	game.god_mode = true
	_check(not game.counts_for_leaderboard(), "god-mode runs skip the leaderboard")
	game.god_mode = false
	game.mode = saved_mode
	_check(
		not game.online_services.has_leaderboard()
		and not game.online_services.has_achievements(),
		"online services are unavailable without the Play Games Android plugin",
	)
	game.online_services.submit_score(100)
	game.online_services.show_leaderboard()
	game.online_services.unlock_achievement("first_bean")
	game.online_services.show_achievements()
	_check(
		not game.meta_ui.wall_play_games.visible,
		"Play Games achievements button stays hidden without a backend",
	)
	_check(
		game.hud.leaderboard_button.focus_mode == Control.FOCUS_NONE,
		"leaderboard button cannot retain keyboard focus",
	)
	_check(
		not game.hud.leaderboard_button.visible,
		"leaderboard button stays hidden when no backend is available",
	)
	i18n.set_locale("en-us")
	_check(i18n.t("btn.leaderboard") == "Leaderboard", "leaderboard label is translated")
	i18n.set_locale(original_locale)
	_check_leaderboard_retries()
	_check_play_achievements()
	_check_play_sign_in_serialization()
	_check_play_games_shortcuts(game)
	_check(
		game.hud.restart_button.focus_mode == Control.FOCUS_NONE,
		"restart button cannot retain keyboard focus",
	)
	var pause_hover := game.hud.pause_button.get_theme_stylebox("hover") as StyleBoxFlat
	_check(pause_hover != null, "pause button defines an explicit hover style")
	_check(
		pause_hover.corner_radius_top_left == 22
		and pause_hover.corner_radius_bottom_right == 22,
		"utility hover style remains circular",
	)
	_check(
		game.hud.pause_button.get_node_or_null("GamepadBadge") is Label,
		"gamepad hint uses a layout-independent badge",
	)
	_check(
		game.hud.pause_button.text.is_empty() and game.hud.pause_button.icon != null,
		"gamepad hint does not stretch utility button text",
	)
	var space_press := InputEventKey.new()
	space_press.keycode = KEY_SPACE
	space_press.pressed = true
	Input.parse_input_event(space_press)
	await process_frame
	_check(not game.paused, "Space unpauses exactly through game input")
	var space_release := InputEventKey.new()
	space_release.keycode = KEY_SPACE
	space_release.pressed = false
	Input.parse_input_event(space_release)
	await process_frame
	Input.parse_input_event(space_press)
	await process_frame
	_check(game.paused, "Space pauses exactly once after a prior UI click")
	_check(game.effects.floor_mesh != null, "pond floor is generated")
	_check(game.effects.water_mesh != null, "water surface is generated")
	_check(
		(game.get_node("Camera3D") as Camera3D).projection == Camera3D.PROJECTION_ORTHOGONAL,
		"pond uses an orthographic oblique camera without perspective distortion",
	)
	_check(
		game.effects.grass_node.multimesh.mesh is ArrayMesh,
		"pond grass uses curved ribbon geometry instead of cones",
	)
	_check(
		game.effects.floating_plant_node.multimesh.instance_count
		== DaiDaiEffects.FLOATING_LEAF_COUNT,
		"floating aquatic leaves are generated",
	)
	_check(
		game.effects.lily_pad_node.multimesh.instance_count == DaiDaiEffects.LILY_PAD_COUNT,
		"notched floating pond leaves are generated",
	)
	_check(
		game.effects.pond_flower_node.multimesh.instance_count
		== DaiDaiEffects.POND_FLOWER_COUNT,
		"pond flowers are generated",
	)
	_check(
		game.effects.bubbles.size() == DaiDaiEffects.BUBBLE_COUNT,
		"underwater bubbles are generated",
	)
	var bean_a := game.bean_spawner._create_bean(0)
	var bean_b := game.bean_spawner._create_bean(0)
	_check(bean_a.mesh == bean_b.mesh, "beans reuse their mesh")
	_check(
		bean_a.material_override == bean_b.material_override,
		"same-color beans reuse their material",
	)
	_check(
		(bean_a.get_child(0) as Sprite3D).texture == (bean_b.get_child(0) as Sprite3D).texture,
		"same-color beans reuse their halo texture",
	)
	var design_signatures := {}
	for color_index in range(DaiDaiRules.COLORS.size()):
		var design := DaiDaiBeanVisuals.create_mesh(color_index)
		var arrays := design.surface_get_arrays(0)
		var aabb := design.get_aabb()
		var signature := "%d|%d|%s|%s" % [
			(arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size(),
			(arrays[Mesh.ARRAY_INDEX] as PackedInt32Array).size(),
			str(aabb.position.snapped(Vector3.ONE * 0.001)),
			str(aabb.size.snapped(Vector3.ONE * 0.001)),
		]
		design_signatures[signature] = color_index
	_check(
		design_signatures.size() == DaiDaiRules.COLORS.size(),
		"all five powers have distinct bean geometry",
	)
	var power_values := {}
	for material in game.bean_spawner.bean_materials:
		power_values[int(material.get_shader_parameter("power"))] = true
	_check(
		power_values.size() == DaiDaiRules.COLORS.size(),
		"all five powers use distinct bean shading",
	)
	bean_a.free()
	bean_b.free()
	var trail_multimesh := game.bean_spawner.trail_node.multimesh
	var trail_capacity := (
		(DaiDaiBeanSpawner.TRAIL_CAPACITY_STEP + 5) * DaiDaiBeanSpawner.TRAIL_BUBBLES_PER_BEAN
	)
	var original_beans := game.bean_spawner.beans.duplicate()
	game.bean_spawner.beans.clear()
	for i in range(DaiDaiBeanSpawner.TRAIL_CAPACITY_STEP + 5):
		game.bean_spawner.beans.append(
			{"x": i, "y": 0, "node": Node3D.new(), "drop_phase": 0.0},
		)
	game.bean_spawner._update_bubble_trails(Time.get_ticks_msec())
	_check(
		trail_multimesh.instance_count >= trail_capacity
		and trail_multimesh.visible_instance_count == trail_capacity,
		"every bean keeps a bubble trail as the bean count grows",
	)
	for bean in game.bean_spawner.beans:
		(bean["node"] as Node).free()
	game.bean_spawner.beans.assign(original_beans)
	game.effects.ripples.clear()
	game.effects.rain_splash_start_ms = 0
	game.effects.rain_splash_end_ms = Time.get_ticks_msec() + 10000
	game.effects._update_rain_splashes(1.0)
	var surface_ripples := game.effects.ripples.filter(
		func(ripple: Dictionary) -> bool:
			return is_equal_approx(
				(ripple["position"] as Vector3).y,
				DaiDaiEffects.WATER_SURFACE_Y,
			)
	)
	_check(
		not game.effects.ripples.is_empty()
		and surface_ripples.size() == game.effects.ripples.size(),
		"rain splashes ring on the water surface",
	)
	game.effects.rain_splash_end_ms = 0
	game.effects.ripples.clear()
	var projectile_a := game.effects.create_projectile(Vector3.ZERO)
	var projectile_b := game.effects.create_projectile(Vector3.ONE)
	var projectile_mesh_a := projectile_a.get_child(0) as MeshInstance3D
	var projectile_mesh_b := projectile_b.get_child(0) as MeshInstance3D
	_check(
		projectile_mesh_a.mesh == projectile_mesh_b.mesh,
		"gold projectiles reuse their mesh",
	)
	_check(
		projectile_mesh_a.material_override == projectile_mesh_b.material_override,
		"gold projectiles reuse their material",
	)
	var projectile_material := projectile_mesh_a.material_override as StandardMaterial3D
	_check(
		projectile_material.emission_enabled
		and projectile_material.emission_energy_multiplier > 3.5,
		"gold projectile material stays brightly emissive",
	)
	_check(
		projectile_material.albedo_color.g > 0.85
		and projectile_material.metallic == 0.0
		and projectile_material.shading_mode == BaseMaterial3D.SHADING_MODE_UNSHADED,
		"gold material remains bright without relying on dark reflections",
	)
	_check(
		not projectile_mesh_a.visible and game.effects.projectile_overlays.size() == 2,
		"gold projectiles replace their filtered 3D meshes with screen overlays",
	)
	var projectile_overlay := game.effects.projectile_overlays[0]
	_check(
		projectile_overlay["core"] is Sprite2D
		and (projectile_overlay["core"] as Sprite2D).texture
		== DaiDaiEffects.GOLD_CORE_TEXTURE,
		"gold projectiles include a lighting-independent gold core",
	)
	_check(
		projectile_overlay["glow"] is Sprite2D
		and projectile_overlay["sparkle"] is Sprite2D,
		"gold projectiles include an additive glow and sparkle",
	)
	projectile_a.free()
	projectile_b.free()
	game.effects._process(0.0)
	_check(
		game.effects.projectile_overlays.is_empty(),
		"gold projectile overlays are released with their projectiles",
	)
	game.effects.sync_entities([], [{"x": 1, "y": 1, "life": 300}])
	_check(
		game.effects.gold_sparkle_overlays.size() == 1,
		"gold beans include a visible sparkle overlay",
	)
	_check(
		game.effects.gold_glow_overlays.size() == 1,
		"gold beans include a visible glow overlay",
	)
	_check(
		game.effects.gold_core_overlays.size() == 1
		and game.effects.gold_core_overlays[0].texture
		== DaiDaiEffects.GOLD_CORE_TEXTURE,
		"gold beans use an opaque lighting-independent gold core",
	)
	_check(
		game.effects.gold_glow_overlays[0].material
		== game.effects.gold_additive_material
		and game.effects.gold_sparkle_overlays[0].material
		== game.effects.gold_additive_material,
		"gold glow and sparkle use additive blending",
	)
	_check(
		game.hud.rain_filter.z_index
		< game.effects.gold_overlay_root.z_index
		and game.effects.gold_overlay_root.z_index < 0,
		"gold overlays render after underwater filters and before the HUD",
	)
	game.effects.sync_entities([], [])
	var animated_bean := game.bean_spawner.beans[0]
	animated_bean["drop_phase"] = 1.0
	animated_bean["drop_bounce"] = 0.0
	game.bean_spawner._process(0.1)
	_check(
		is_equal_approx(float(animated_bean["drop_phase"]), 0.79),
		"bean drop animation advances using elapsed time",
	)
	main.free()
	packed_scene = null
	await process_frame

	if failures.is_empty():
		print("Godot integration test passed")
		quit()
	else:
		for failure in failures:
			push_error(failure)
		quit(1)
