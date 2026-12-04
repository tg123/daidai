extends Node
class_name DaiDaiLeaderboard

## Platform-agnostic online leaderboard.
##
## Backends:
##   - Android Gradle exports with Google Play Games Services packaged by
##     res://addons/daidai_play_games and `daidai/play_games/leaderboard_id` set.
##   - Everything else (Windows, macOS, Web, APK without Gradle): unavailable.
##     The local hi-score in user://settings.cfg is still the source of truth.
##
## Scores submitted before the player is signed in are kept (best only) and
## sent once Play Games reports an authenticated player. Failed submissions are
## retried on the next sign-in, score submission, or leaderboard open.

const PLAY_GAMES_SINGLETON := "GodotPlayGameServices"
const LEADERBOARD_ID_SETTING := "daidai/play_games/leaderboard_id"

var _play_games: Object
var _leaderboard_id := ""
var _authenticated := false
var _pending_score := 0
var _in_flight_score := 0
var _show_after_sign_in := false


func _ready() -> void:
	_leaderboard_id = str(ProjectSettings.get_setting(LEADERBOARD_ID_SETTING, "")).strip_edges()
	if _leaderboard_id.is_empty() or not Engine.has_singleton(PLAY_GAMES_SINGLETON):
		return
	_play_games = Engine.get_singleton(PLAY_GAMES_SINGLETON)
	_play_games.connect("userAuthenticated", _on_user_authenticated)
	_play_games.connect("scoreSubmitted", _on_score_submitted)
	_play_games.call("initialize")
	_play_games.call("isAuthenticated")


func is_available() -> bool:
	return _play_games != null


func submit_score(value: int) -> void:
	if not is_available() or value <= 0:
		return
	_pending_score = maxi(_pending_score, value)
	if _authenticated:
		_flush_pending_score()


func show_leaderboard() -> void:
	if not is_available():
		return
	if _authenticated:
		_flush_pending_score()
		_play_games.call("showLeaderboard", _leaderboard_id)
		return
	_show_after_sign_in = true
	_play_games.call("signIn")


# scoreSubmitted does not identify the score, so only one submission may be in flight.
func _flush_pending_score() -> void:
	if _pending_score <= 0 or _in_flight_score > 0:
		return
	_in_flight_score = _pending_score
	_pending_score = 0
	_play_games.call("submitScore", _leaderboard_id, _in_flight_score)


func _on_user_authenticated(is_authenticated: bool) -> void:
	_authenticated = is_authenticated
	if not is_authenticated:
		_show_after_sign_in = false
		return
	_flush_pending_score()
	if _show_after_sign_in:
		_show_after_sign_in = false
		_play_games.call("showLeaderboard", _leaderboard_id)


func _on_score_submitted(is_submitted: bool, _leaderboard: String) -> void:
	if not is_submitted:
		push_warning("DaiDaiLeaderboard: Play Games score submission failed; will retry.")
		_pending_score = maxi(_pending_score, _in_flight_score)
		_in_flight_score = 0
		return
	if _pending_score <= _in_flight_score:
		_pending_score = 0
	_in_flight_score = 0
	if _authenticated:
		_flush_pending_score()
