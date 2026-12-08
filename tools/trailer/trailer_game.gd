extends SceneTree
## Records one scripted trailer shot with the engine's Movie Maker.
##   xvfb-run -a -s "-screen 0 1920x1080x24" godot --path . --rendering-driver opengl3 \
##       --resolution 1920x1080 --write-movie /abs/shot.avi --fixed-fps 30 \
##       -s res://tools/trailer/trailer_game.gd -- --shot=<name> --out=/abs/dir
## Shots are defined in trailer_director.gd; tools/trailer/record.sh runs them all.


func _initialize() -> void:
	await process_frame
	var director: Node = (load("res://tools/trailer/trailer_director.gd") as GDScript).new()
	root.add_child(director)
