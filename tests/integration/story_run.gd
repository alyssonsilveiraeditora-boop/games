extends SceneTree
## Plays the story mode's chapters in real game sessions with an autopilot:
## it walks (teleports) to each objective, uses the story hotspots, reads the
## dialogue, makes the choices of each route and fights off the zombies.
## Routes: the prologue (keep / give the envelope), chapter 1 helping Célia
## (defence held, and lost) and staying with Marta. Checks the flags each
## choice leaves, the clues, the chapter-done screen and the carry into the
## next chapter. With --shots it also saves screenshots of the key screens
## (run it with a display: xvfb-run ... --rendering-driver opengl3).
## Exit code 0 = every check passed. Leaves the user data folder as it was.
##
##   timeout 1500 godot --headless --path . -s res://tests/integration/story_run.gd
##   xvfb-run -a -s "-screen 0 1600x900x24" godot --path . --rendering-driver opengl3 \
##       -s res://tests/integration/story_run.gd -- --shots


func _initialize() -> void:
	await process_frame
	var runner: Node = (load("res://tests/integration/story_runner.gd") as GDScript).new()
	runner.name = "StoryRunner"
	root.add_child(runner)
