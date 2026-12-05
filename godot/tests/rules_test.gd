extends SceneTree

var failures: Array[String] = []


func _initialize() -> void:
	call_deferred("_run")


func _check(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)


func _run() -> void:
	_check(DaiDaiRules.wrap_position(Vector2(-1, 3), 10, 8) == Vector2(9, 3), "wraps left")
	_check(DaiDaiRules.wrap_position(Vector2(10, 8), 10, 8) == Vector2.ZERO, "wraps both axes")
	_check(
		DaiDaiRules.wrap_position(Vector2(-0.25, 8.6), 10, 8).is_equal_approx(Vector2(9.75, 0.6)),
		"wrapping preserves fractional positions",
	)
	for degrees in range(360):
		var input := Vector2.from_angle(deg_to_rad(degrees)) * 100.0
		var direction := DaiDaiRules.classify_delta(input)
		_check(direction.is_equal_approx(input / 100.0), "swipe preserves angle %d" % degrees)
		_check(is_equal_approx(direction.length(), 1.0), "equal speed at angle %d" % degrees)
	_check(DaiDaiRules.classify_delta(Vector2.ZERO) == Vector2.ZERO, "zero input stays zero")
	_check(DaiDaiRules.is_opposite(Vector2(3, 1), Vector2(-6, -2)), "analog reversal is blocked")
	_check(not DaiDaiRules.is_opposite(Vector2(1, 1), Vector2(-1, 0)), "partial turn is allowed")
	_check(
		DaiDaiRules.movement_hits(Vector2(2, 2), Vector2(3, 2), Vector2(2.5, 2.4), 0.45, 10, 8),
		"swept pickup finds a bean between step endpoints",
	)
	_check(
		not DaiDaiRules.movement_hits(Vector2(2, 2), Vector2(3, 2), Vector2(2.5, 3), 0.7, 10, 8),
		"movement does not hit a distant bean",
	)
	_check(
		DaiDaiRules.movement_hits(Vector2(9.7, 7.8), Vector2(0.5, 0.4), Vector2.ZERO, 0.2, 10, 8),
		"swept collision follows a fractional corner wrap",
	)
	_check(
		not DaiDaiRules.movement_hits(Vector2(9.7, 2), Vector2(0.7, 2), Vector2(5, 2), 0.7, 10, 8),
		"wrapping does not collide across the middle of the pond",
	)
	_check(DaiDaiRules.eat_score(false, 1, false) == 5, "base score")
	_check(DaiDaiRules.eat_score(true, 1, false) == 15, "rain bonus precedes multipliers")
	_check(DaiDaiRules.eat_score(true, 4, true) == 600, "rain boost and god multipliers stack")
	var rainbow := DaiDaiRules.match_sequence([0, 3, 2, 1, 4] as Array[int])
	_check(rainbow.get("kind") == "rainbow", "five different colors form a rainbow in any order")
	var duet := DaiDaiRules.match_sequence([2, 0, 1, 0, 1, 0] as Array[int])
	_check(
		duet.get("kind") == "duet" and duet.get("colors") == [0, 1],
		"only the latest five colors are matched for an alternating duet",
	)
	var mix := DaiDaiRules.match_sequence([0, 0, 0, 4, 4] as Array[int])
	_check(mix.get("kind") == "mix" and mix.get("colors") == [0, 4], "three plus two forms a mix")
	_check(
		DaiDaiRules.match_sequence([0, 0, 0, 0, 0] as Array[int]).is_empty(),
		"five of a kind is left to the same-color combo",
	)
	_check(
		DaiDaiRules.match_sequence([0, 0, 4, 4, 4] as Array[int]).is_empty(),
		"two plus three is not a recipe",
	)
	_check(
		DaiDaiRules.match_sequence([0, 1, 2, 3] as Array[int]).is_empty(),
		"sequences need five beans",
	)
	_check(
		DaiDaiRules.recipe_id({"kind": "duet", "colors": [4, 1]}) == "duet:1-4"
		and DaiDaiRules.recipe_id({"kind": "duet", "colors": [1, 4]}) == "duet:1-4",
		"duet recipes are symmetric",
	)
	_check(
		DaiDaiRules.recipe_id({"kind": "mix", "colors": [4, 1]}) == "mix:4-1",
		"mix recipes keep their order",
	)

	if failures.is_empty():
		print("Godot rules test passed")
		quit()
	else:
		for failure in failures:
			push_error(failure)
		quit(1)
