extends SceneTree
## Regression checks for the bugs found in the 2026-12-10 bug hunt
## (production/qa/bug-hunt-2026-12-10.md). Each check reproduces one bug in
## a real game session and fails while the bug is there.
## Exit code 0 = every check passed.
##
##   timeout 900 godot --headless --path . -s res://tests/integration/bugfix_run.gd


func _initialize() -> void:
	await process_frame
	var runner: Node = (load("res://tests/integration/bugfix_runner.gd") as GDScript).new()
	runner.name = "BugfixRunner"
	root.add_child(runner)
