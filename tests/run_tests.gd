extends SceneTree
## Headless unit-test entry point (project.yaml commands.test):
##   godot --headless --path . -s res://tests/run_tests.gd
## Runs every tests/unit/**/*_test.gd. Exit code 0 = all passed.
## gdUnit4 is not installed in this project; tests follow its naming
## ([system]_[feature]_test.gd, test_[scenario]_[expected]) so they can move to
## gdUnit4 later with mechanical changes.


func _initialize() -> void:
	# Autoload singletons (Data) exist once the tree has started.
	await process_frame
	var runner: Node = (load("res://tests/framework/runner.gd") as GDScript).new()
	root.add_child(runner)
