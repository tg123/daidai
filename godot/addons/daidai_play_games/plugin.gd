@tool
extends EditorPlugin

## Bundles the Google Play Games Services Android plugin into Gradle exports.
##
## The AARs in bin/ come unmodified from
## https://github.com/godot-sdk-integrations/godot-play-game-services (v3.4.0, MIT).
## Nothing is packaged unless the preset uses a Gradle build and
## `daidai/play_games/app_id` is set, because the Play Games SDK requires its
## APP_ID manifest entry at startup.

const APP_ID_SETTING := "daidai/play_games/app_id"

var _export_plugin: DaiDaiPlayGamesExportPlugin


func _enter_tree() -> void:
	_export_plugin = DaiDaiPlayGamesExportPlugin.new()
	add_export_plugin(_export_plugin)


func _exit_tree() -> void:
	remove_export_plugin(_export_plugin)
	_export_plugin = null


class DaiDaiPlayGamesExportPlugin extends EditorExportPlugin:
	const PLUGIN_NAME := "DaiDaiPlayGames"
	const LIBRARY_NAME := "GodotPlayGameServices"
	const RESOURCE_FILE := "res/values/daidai_play_games.xml"

	func _get_name() -> String:
		return PLUGIN_NAME

	func _supports_platform(platform: EditorExportPlatform) -> bool:
		return platform is EditorExportPlatformAndroid

	func _export_begin(
		_features: PackedStringArray,
		_is_debug: bool,
		_path: String,
		_flags: int,
	) -> void:
		if not _is_enabled():
			if _uses_gradle_build():
				print("[%s] %s is empty; Play Games is not packaged." % [PLUGIN_NAME, APP_ID_SETTING])
			return
		var build_dir := str(get_option("gradle_build/gradle_build_directory")).strip_edges()
		if build_dir.is_empty():
			build_dir = "res://android/build"
		var resource_path := build_dir.path_join(RESOURCE_FILE)
		DirAccess.make_dir_recursive_absolute(resource_path.get_base_dir())
		var file := FileAccess.open(resource_path, FileAccess.WRITE)
		if file == null:
			push_error("[%s] Cannot write %s" % [PLUGIN_NAME, resource_path])
			return
		file.store_string(
			"<?xml version=\"1.0\" encoding=\"utf-8\"?>\n<resources>\n"
			+ "\t<string translatable=\"false\" name=\"game_services_project_id\">%s</string>\n"
			% _app_id().xml_escape()
			+ "</resources>\n"
		)

	func _get_android_libraries(
		_platform: EditorExportPlatform,
		debug: bool,
	) -> PackedStringArray:
		if not _is_enabled():
			return PackedStringArray()
		var variant := "debug" if debug else "release"
		return PackedStringArray([
			"daidai_play_games/bin/%s/%s-%s.aar" % [variant, LIBRARY_NAME, variant],
		])

	func _get_android_dependencies(
		_platform: EditorExportPlatform,
		_debug: bool,
	) -> PackedStringArray:
		if not _is_enabled():
			return PackedStringArray()
		return PackedStringArray([
			"com.google.code.gson:gson:2.11.0",
			"com.google.android.gms:play-services-games-v2:21.0.0",
		])

	func _get_android_manifest_application_element_contents(
		_platform: EditorExportPlatform,
		_debug: bool,
	) -> String:
		if not _is_enabled():
			return ""
		return (
			"<meta-data android:name=\"com.google.android.gms.games.APP_ID\""
			+ " android:value=\"@string/game_services_project_id\"/>"
		)

	func _is_enabled() -> bool:
		return _uses_gradle_build() and not _app_id().is_empty()

	func _uses_gradle_build() -> bool:
		if get_export_preset() == null:
			return false
		return bool(get_option("gradle_build/use_gradle_build"))

	func _app_id() -> String:
		return str(ProjectSettings.get_setting(APP_ID_SETTING, "")).strip_edges()
