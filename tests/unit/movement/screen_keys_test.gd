extends "res://tests/framework/test_case.gd"
## Movement keys straight across the screen (setting game.move_keys
## "screen", the default): W only up, S only down, A only left, D only right.

const EPS := 0.001


func _on_screen(keys: Vector2) -> Vector2:
	# What the player does with the keys in "screen" mode: the key vector is
	# a screen direction, turned into a world direction to walk.
	return Iso.world_dir_to_screen(Iso.screen_dir_to_world(keys)).normalized()


func test_each_key_moves_only_its_own_way_on_screen() -> void:
	var cases := {"W": Vector2(0, -1), "S": Vector2(0, 1), "A": Vector2(-1, 0), "D": Vector2(1, 0)}
	for k: String in cases:
		var want: Vector2 = cases[k]
		var got := _on_screen(want)
		assert_near(got.distance_to(want), 0.0, EPS, "%s goes %s on screen, got %s" % [k, want, got])


func test_screen_is_the_default_key_mode() -> void:
	# A fresh settings file (nothing saved yet) starts with "screen".
	var fresh: Dictionary = (load("res://src/autoload/settings.gd") as GDScript).new().values
	assert_eq(str(fresh["game"]["move_keys"]), "screen")


func test_saved_grid_from_0_9_becomes_screen() -> void:
	var v := {"game": {"move_keys": "grid"}}
	Settings.migrate(v, 0)
	assert_eq(str(v["game"]["move_keys"]), "screen", "0.9 saved grid as its default")
	assert_eq(int(v["game"]["settings_rev"]), Settings.SETTINGS_REV)


func test_grid_chosen_after_the_change_is_kept() -> void:
	var v := {"game": {"move_keys": "grid"}}
	Settings.migrate(v, Settings.SETTINGS_REV)
	assert_eq(str(v["game"]["move_keys"]), "grid", "a choice made in 0.9.1 sticks")
