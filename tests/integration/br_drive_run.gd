extends SceneTree
## Brazilian vehicles in a real game session (v0.9.0): riding a motorbike
## (quick, the rider in view, no locks, windows or glovebox; the delivery
## bike's bau), driving a popular hatchback, the rider thrown off when the
## bike rams a zombie or a car at speed, a zombie grabbing a stopped rider, the trio
## eletrico (drawn in strips, usable along its 12 m, its sound system luring
## the zombies around it and switching itself off, slow to drive) and a saved
## and loaded game keeping the new vehicles and the trio's sound.
## Exit code 0 = every check passed. Leaves the user data folder as it was.
##
##   timeout 900 godot --headless --path . -s res://tests/integration/br_drive_run.gd


func _initialize() -> void:
	await process_frame
	var runner: Node = (load("res://tests/integration/br_drive_runner.gd") as GDScript).new()
	runner.name = "BrDriveRunner"
	root.add_child(runner)
