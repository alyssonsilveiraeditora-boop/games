extends SceneTree
## Hitboxes and driving in a real game session (v0.5.2), from the player's
## report: a car drove into the one in front of it, a fridge inside a house
## could be searched from the street through the wall, and driving was hard
## (tank controls, dead stops at walls, a picture that jumped between 16
## headings). Checks: reach through walls and the lit interaction target;
## car into car; scraping a wall; turning, reversing and starting the engine
## with the screen-relative controls; the classic controls; the camera
## looking ahead; one car picture per 11.25 degrees.
## Exit code 0 = every check passed. Leaves the user data folder as it was.
##
##   timeout 900 godot --headless --path . -s res://tests/integration/drive_run.gd


func _initialize() -> void:
	await process_frame
	var runner: Node = (load("res://tests/integration/drive_runner.gd") as GDScript).new()
	runner.name = "DriveRunner"
	root.add_child(runner)
