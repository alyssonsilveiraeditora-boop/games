class_name ResizeGrip
extends Control
## The three short diagonal lines in a window's bottom-right corner that show
## it can be resized. Draws only; the window itself handles the drag
## (see [method GameWindows.begin_resize]).

## Line colour (the theme's dim text, a little transparent).
@export var color := Color(0.75, 0.72, 0.66, 0.55)


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	resized.connect(queue_redraw)


func _draw() -> void:
	# The window's padding is outside this control: draw into that corner.
	var c := size + Vector2(10.0, 10.0)
	for i in 3:
		var d := 4.0 + 4.0 * float(i)
		draw_line(c - Vector2(d, 0.0), c - Vector2(0.0, d), color, 1.0, true)
