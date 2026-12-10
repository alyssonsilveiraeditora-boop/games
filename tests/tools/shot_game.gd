extends SceneTree
## Renders the game and saves screenshots (needs a display, e.g. xvfb-run).
##   xvfb-run -a -s "-screen 0 1280x720x24" godot --path . --rendering-driver opengl3 \
##       -s res://tests/tools/shot_game.gd -- --out=production/qa/evidence --hour=10
## Options: --out=<dir>  --hour=<hours after start>  --windows=inventory,health,...  --give=item,item
##          --at=x,y  --goto=<building type>  --zoom=<0-4>  --gather=tree|rock|boulder|stump|bush|forage  --base=log|stone
##          --catalog=item,item  --search=<text>  --pin=r:<recipe>|b:<buildable>
##          --colorblind=protan|deutan|tritan  --pad=1  --padmenu=1  --settings=3,4 [--scroll=end|<px>]


func _initialize() -> void:
	await process_frame
	var runner: Node = (load("res://tests/tools/shot_runner.gd") as GDScript).new()
	root.add_child(runner)
