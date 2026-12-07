extends SceneTree
## Headless end-to-end smoke test: boots a Survivor run with a fixed seed,
## drives the player with synthetic input, exercises the inventory windows,
## looting, eating, combat, saving and loading, and prints a report.
## Exit code 0 = every check passed.
##
##   godot --headless --path . -s res://tests/integration/smoke_run.gd


func _initialize() -> void:
	await process_frame
	var runner: Node = (load("res://tests/integration/smoke_runner.gd") as GDScript).new()
	runner.name = "SmokeRunner"
	# Survives scene changes because it hangs off the root, not the current scene.
	root.add_child(runner)
