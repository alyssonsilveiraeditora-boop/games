extends SceneTree
## Moving and resizing in-game windows with the mouse (v0.7.7), from the
## player's request: "like a window on a PC" — drag the title to move, drag
## an edge or the corner to resize, the game remembers both, double-click the
## title to reset. Every step here is driven by real mouse events pushed into
## the viewport, not by calling the window code directly.
## Exit code 0 = every check passed. Leaves the user data folder as it was.
##
##   timeout 900 godot --headless --path . -s res://tests/integration/window_layout_run.gd


func _initialize() -> void:
	await process_frame
	var runner: Node = (load("res://tests/integration/window_layout_runner.gd") as GDScript).new()
	runner.name = "WindowLayoutRunner"
	root.add_child(runner)
