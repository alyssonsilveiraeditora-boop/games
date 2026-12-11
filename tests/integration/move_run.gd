extends SceneTree
## Smooth movement in a real game session (v0.5.3), from the player's report
## that the game felt robotic and stiff. Until 0.5.2 the survivor went from
## standing to full speed in one frame and stopped dead, snapped round to a
## new direction, stood frozen on one frame, ran with the walk cycle played
## faster, and every zombie in a crowd stepped in time. Checks: easing in and
## out, turning through the directions in between, the breathing idle, the
## run cycle and every cycle's pace against the ground, the camera looking
## ahead, walls stopping the player at once, zombies out of step and turning,
## survivors turning.
## Exit code 0 = every check passed. Leaves the user data folder as it was.
##
##   timeout 900 godot --headless --path . -s res://tests/integration/move_run.gd


func _initialize() -> void:
	await process_frame
	var runner: Node = (load("res://tests/integration/move_runner.gd") as GDScript).new()
	runner.name = "MoveRunner"
	root.add_child(runner)
