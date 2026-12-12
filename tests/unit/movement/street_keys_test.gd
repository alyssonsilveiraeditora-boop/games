extends "res://tests/framework/test_case.gd"
## Movement keys that follow the streets (setting game.move_keys "grid"):
## one key walks along a street, two keys go straight across the screen.

const EPS := 0.001


func _world(keys: Vector2) -> Vector2:
	return Iso.screen_dir_to_world(Iso.street_keys_to_screen(keys))


func test_one_key_walks_along_a_street() -> void:
	# Arrange
	var d := Vector2(1, 0)
	var w := Vector2(0, -1)
	var a := Vector2(-1, 0)
	var s := Vector2(0, 1)
	# Act
	var along_d := _world(d)
	var along_w := _world(w)
	var along_a := _world(a)
	var along_s := _world(s)
	# Assert
	assert_near(along_d.distance_to(Vector2(1, 0)), 0.0, EPS, "D walks along +x")
	assert_near(along_w.distance_to(Vector2(0, -1)), 0.0, EPS, "W walks along -y")
	assert_near(along_a.distance_to(Vector2(-1, 0)), 0.0, EPS, "A walks along -x")
	assert_near(along_s.distance_to(Vector2(0, 1)), 0.0, EPS, "S walks along +y")


func test_two_keys_go_straight_across_the_screen() -> void:
	# Arrange
	var keys := {"W+D": Vector2(1, -1), "W+A": Vector2(-1, -1), "S+A": Vector2(-1, 1), "S+D": Vector2(1, 1)}
	var want := {"W+D": Vector2.RIGHT, "W+A": Vector2.UP, "S+A": Vector2.LEFT, "S+D": Vector2.DOWN}
	var wrong: Array = []
	# Act
	for k: String in keys:
		var on_screen := Iso.street_keys_to_screen((keys[k] as Vector2).normalized()).normalized()
		if on_screen.distance_to(want[k]) > EPS:
			wrong.append("%s -> %s" % [k, on_screen])
	# Assert
	assert_eq(wrong, [], "two keys that do not go straight across the screen")


func test_strength_is_kept_and_no_keys_means_no_move() -> void:
	# Arrange
	var half := Vector2(0.5, 0.0)
	# Act
	var out := Iso.street_keys_to_screen(half)
	var none := Iso.street_keys_to_screen(Vector2.ZERO)
	# Assert
	assert_near(out.length(), 0.5, EPS, "a half press stays a half press")
	assert_eq(none, Vector2.ZERO, "no keys")


func test_streets_are_the_default_setting() -> void:
	# Arrange: a fresh settings object, before any settings file is read.
	var fresh: Node = (load("res://src/autoload/settings.gd") as GDScript).new()
	# Act
	var mode := str(fresh.values.get("game", {}).get("move_keys", ""))
	fresh.free()
	# Assert
	assert_eq(mode, "grid", "movement keys follow the streets by default")
