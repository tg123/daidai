extends Node
class_name DaiDaiOnlineServices

## Platform-agnostic online leaderboard and achievements.
##
## Backends:
##   - Android Gradle exports with Google Play Games Services packaged by
##     res://addons/daidai_play_games, enabled per feature by
##     `daidai/play_games/leaderboard_id` and `daidai/play_games/achievements`.
##   - Everything else (Windows, macOS, Web, APK without Gradle): unavailable.
##     Local hi-scores and DaiDaiAchievements stay the source of truth.
##
## Work queued before the player is signed in (best score, unlocked
## achievements) is sent once Play Games reports an authenticated player.
## Failed requests are retried on the next sign-in, new request, or when the
## matching Play Games screen is opened.

const PLAY_GAMES_SINGLETON := "GodotPlayGameServices"
const LEADERBOARD_ID_SETTING := "daidai/play_games/leaderboard_id"
## Dictionary of DaiDaiAchievements id -> Play Games achievement id.
const ACHIEVEMENTS_SETTING := "daidai/play_games/achievements"

var _play_games: Object
var _leaderboard_id := ""
var _achievement_ids: Dictionary = {}
var _authenticated := false
var _pending_score := 0
var _in_flight_score := 0
## Play Games achievement ids waiting to be unlocked / currently requested.
var _pending_achievements: Dictionary = {}
var _in_flight_achievements: Dictionary = {}
var _show_after_sign_in := ""
## isAuthenticated and signIn both answer through userAuthenticated, in request
## order, so only one of them is kept outstanding at a time.
var _auth_check_pending := false
var _sign_in_pending := false


func _ready() -> void:
	_leaderboard_id = str(ProjectSettings.get_setting(LEADERBOARD_ID_SETTING, "")).strip_edges()
	var mapping = ProjectSettings.get_setting(ACHIEVEMENTS_SETTING, {})
	if mapping is Dictionary:
		for local_id in mapping:
			var play_id := str(mapping[local_id]).strip_edges()
			if not play_id.is_empty():
				_achievement_ids[str(local_id)] = play_id
	if not _has_any_feature() or not Engine.has_singleton(PLAY_GAMES_SINGLETON):
		return
	_play_games = Engine.get_singleton(PLAY_GAMES_SINGLETON)
	_play_games.connect("userAuthenticated", _on_user_authenticated)
	_play_games.connect("scoreSubmitted", _on_score_submitted)
	_play_games.connect("achievementUnlocked", _on_achievement_unlocked)
	_play_games.call("initialize")
	_auth_check_pending = true
	_play_games.call("isAuthenticated")


func has_leaderboard() -> bool:
	return _play_games != null and not _leaderboard_id.is_empty()


func has_achievements() -> bool:
	return _play_games != null and not _achievement_ids.is_empty()


func submit_score(value: int) -> void:
	if not has_leaderboard() or value <= 0:
		return
	_pending_score = maxi(_pending_score, value)
	if _authenticated:
		_flush_pending_score()


func show_leaderboard() -> void:
	if has_leaderboard():
		_show("leaderboard")


## Mirrors a local achievement unlock; ids without a Play Games mapping are ignored.
func unlock_achievement(local_id: String) -> void:
	if not has_achievements() or not _achievement_ids.has(local_id):
		return
	_pending_achievements[_achievement_ids[local_id]] = true
	if _authenticated:
		_flush_pending_achievements()


func show_achievements() -> void:
	if has_achievements():
		_show("achievements")


func _has_any_feature() -> bool:
	return not _leaderboard_id.is_empty() or not _achievement_ids.is_empty()


func _show(screen: String) -> void:
	if not _authenticated:
		_show_after_sign_in = screen
		if not _auth_check_pending:
			_sign_in()
		return
	_flush_pending_score()
	_flush_pending_achievements()
	if screen == "leaderboard":
		_play_games.call("showLeaderboard", _leaderboard_id)
	else:
		_play_games.call("showAchievements")


# scoreSubmitted does not identify the score, so only one submission may be in flight.
func _flush_pending_score() -> void:
	if _pending_score <= 0 or _in_flight_score > 0:
		return
	_in_flight_score = _pending_score
	_pending_score = 0
	_play_games.call("submitScore", _leaderboard_id, _in_flight_score)


func _flush_pending_achievements() -> void:
	for play_id in _pending_achievements.keys():
		if _in_flight_achievements.has(play_id):
			continue
		_in_flight_achievements[play_id] = true
		_play_games.call("unlockAchievement", play_id)


func _sign_in() -> void:
	if _sign_in_pending:
		return
	_sign_in_pending = true
	_play_games.call("signIn")


func _on_user_authenticated(is_authenticated: bool) -> void:
	_authenticated = is_authenticated
	var was_auth_check := _auth_check_pending
	if was_auth_check:
		_auth_check_pending = false
	else:
		_sign_in_pending = false
	if not is_authenticated:
		if was_auth_check and not _show_after_sign_in.is_empty():
			_sign_in()
		else:
			_show_after_sign_in = ""
		return
	var screen := _show_after_sign_in
	_show_after_sign_in = ""
	if screen.is_empty():
		_flush_pending_score()
		_flush_pending_achievements()
	else:
		_show(screen)


func _on_score_submitted(is_submitted: bool, _leaderboard: String) -> void:
	if not is_submitted:
		push_warning("DaiDaiOnlineServices: Play Games score submission failed; will retry.")
		_pending_score = maxi(_pending_score, _in_flight_score)
		_in_flight_score = 0
		return
	if _pending_score <= _in_flight_score:
		_pending_score = 0
	_in_flight_score = 0
	if _authenticated:
		_flush_pending_score()


func _on_achievement_unlocked(is_unlocked: bool, play_id: String) -> void:
	_in_flight_achievements.erase(play_id)
	if is_unlocked:
		_pending_achievements.erase(play_id)
	else:
		push_warning("DaiDaiOnlineServices: Play Games achievement unlock failed; will retry.")
