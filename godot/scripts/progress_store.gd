extends RefCounted
class_name DaiDaiProgressStore

## Small ConfigFile wrapper shared by daily-challenge records and achievements.
## An empty path keeps everything in memory (used by the headless tests).

const DEFAULT_PATH := "user://settings.cfg"

var path := ""
var _config := ConfigFile.new()


func _init(config_path: String = DEFAULT_PATH) -> void:
	path = config_path
	if not path.is_empty():
		_config.load(path)


func get_value(section: String, key: String, default: Variant = null) -> Variant:
	return _config.get_value(section, key, default)


func set_value(section: String, key: String, value: Variant) -> void:
	_config.set_value(section, key, value)


func save_section(section: String) -> void:
	if path.is_empty():
		return
	# Reload from disk so values written by other systems (hi score, locale…) survive.
	var fresh := ConfigFile.new()
	fresh.load(path)
	if fresh.has_section(section):
		fresh.erase_section(section)
	if _config.has_section(section):
		for key in _config.get_section_keys(section):
			fresh.set_value(section, key, _config.get_value(section, key))
	fresh.save(path)
