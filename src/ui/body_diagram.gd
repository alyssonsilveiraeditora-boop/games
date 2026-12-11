class_name BodyDiagram
extends Control
## Small front-view body for the HUD (bottom-right). Each body part of
## [BodyHealth] is a separate segment: dark when healthy, red by how bad its
## wounds are (pulsing while it bleeds, greenish when infected), and it shows
## what was put on it: bandage wraps (clean or dirty), cloth strips, adhesive
## strips, splints and stitches. Hover a part for its wounds; click to open
## the health window on it. The character's left side is drawn on the right
## (we look at the character from the front).
##
## [codeblock]
## var d := BodyDiagram.new()
## d.body = survivor.body
## d.part_clicked.connect(func(p: String) -> void: print(p))
## [/codeblock]

signal part_clicked(part: String)

## Drawing box of the shapes below, in their own units.
const BOX := Vector2(100.0, 216.0)
## Part shapes: ["ellipse", centre, radii] or ["capsule", from, to, radius]
## or ["poly", points]. Viewer's left = the character's right.
const SHAPES := {
	"head": ["ellipse", Vector2(50, 16), Vector2(11, 13)],
	"neck": ["capsule", Vector2(50, 31), Vector2(50, 37), 5.0],
	"torso": ["poly", [Vector2(31, 41), Vector2(69, 41), Vector2(72, 46), Vector2(67, 78), Vector2(33, 78),
		Vector2(28, 46)]],
	"abdomen": ["poly", [Vector2(34, 81), Vector2(66, 81), Vector2(65, 104), Vector2(60, 108), Vector2(40, 108),
		Vector2(35, 104)]],
	"arm_r": ["capsule", Vector2(23, 47), Vector2(16, 98), 5.5],
	"arm_l": ["capsule", Vector2(77, 47), Vector2(84, 98), 5.5],
	"hand_r": ["ellipse", Vector2(14, 110), Vector2(5, 8)],
	"hand_l": ["ellipse", Vector2(86, 110), Vector2(5, 8)],
	"leg_r": ["capsule", Vector2(42, 116), Vector2(40, 188), 7.0],
	"leg_l": ["capsule", Vector2(58, 116), Vector2(60, 188), 7.0],
	"foot_r": ["ellipse", Vector2(38, 202), Vector2(8, 5)],
	"foot_l": ["ellipse", Vector2(62, 202), Vector2(8, 5)],
}

const COL_FILL := Color(0.09, 0.09, 0.09, 0.82)
const COL_LINE := Color(0.81, 0.79, 0.72, 0.85)
const COL_HURT := Color("8a2b22")
const COL_BLEED := Color("d8412f")
const COL_INFECT := Color("6f8f3a")
const COL_BURN := Color("b8662a")
const COL_GAUZE := Color("ece6d6")
const COL_GAUZE_DIRTY := Color("9d8c6a")
const COL_RAG := Color("8d8878")
const COL_ADHESIVE := Color("d6b088")
const COL_PAD := Color("f4efe4")
const COL_SPLINT := Color("a98a5c")
const COL_FRACTURE := Color("e0c050")
const COL_STITCH := Color("141414")
## Game hours after which a dressing counts as dirty (as in the health window).
const DIRTY_H := 20.0

## The body shown (a [BodyHealth]); nothing is drawn without one.
var body: BodyHealth
var _pulse := 0.0
var _redraw_t := 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	if custom_minimum_size == Vector2.ZERO:
		custom_minimum_size = BOX * 0.8


func _process(delta: float) -> void:
	_pulse += delta
	_redraw_t -= delta
	if _redraw_t <= 0.0:
		_redraw_t = 0.1
		queue_redraw()


## What [param wounds] (one part's list) look like on the diagram:
## wounded, sev (worst 0-1), bleeding, infected, burn, fracture, splint,
## suture, wrap ("gauze", "rag" or "" for none), dirty, adhesive (strips).
static func part_state(wounds: Array) -> Dictionary:
	var st := {"wounded": not wounds.is_empty(), "sev": 0.0, "bleeding": false, "infected": false, "burn": false,
		"fracture": false, "splint": false, "suture": false, "wrap": "", "dirty": false, "adhesive": 0}
	for w: Dictionary in wounds:
		st["sev"] = maxf(float(st["sev"]), float(w.get("sev", 0.0)))
		var dressed := int(w.get("bandage", 0)) > 0
		if float(w.get("bleed", 0.0)) > 0.0 and not dressed:
			st["bleeding"] = true
		if float(w.get("infect", 0.0)) > 0.3:
			st["infected"] = true
		match str(w.get("type", "")):
			"burn": st["burn"] = true
			"fracture": st["fracture"] = true
		if bool(w.get("splint", false)):
			st["splint"] = true
		if bool(w.get("suture", false)):
			st["suture"] = true
		if dressed:
			var kind := str(w.get("band_kind", "gauze"))
			if kind == "adhesive":
				st["adhesive"] = int(st["adhesive"]) + 1
			elif st["wrap"] == "" or kind == "gauze":
				st["wrap"] = kind
			if int(w.get("bandage", 0)) == 2 or float(w.get("band_age", 0.0)) > DIRTY_H:
				st["dirty"] = true
	return st


## One line about a part for the HUD list, e.g. "Braço esq.: Mordida · Atadura".
static func part_line(part: String, wounds: Array) -> String:
	var kinds: PackedStringArray = []
	for w: Dictionary in wounds:
		var k := Data.t("wound_" + str(w.get("type", "")))
		if not k in kinds:
			kinds.append(k)
	var st := part_state(wounds)
	var extra: PackedStringArray = []
	if st["bleeding"]:
		extra.append(Data.t("win_w_bleeding"))
	if st["wrap"] != "":
		extra.append(Data.t("dress_" + str(st["wrap"])) + (" (" + Data.t("dress_dirty") + ")" if st["dirty"] else ""))
	if int(st["adhesive"]) > 0:
		extra.append(Data.t("dress_adhesive"))
	if st["splint"]:
		extra.append(Data.t("win_w_splinted"))
	if st["suture"]:
		extra.append(Data.t("win_w_sutured"))
	if st["infected"]:
		extra.append(Data.t("win_w_infected"))
	var txt := "%s: %s" % [Data.t("part_" + part), ", ".join(kinds)]
	if not extra.is_empty():
		txt += " · " + " · ".join(extra)
	return txt


## The part under [param pos] (local coordinates), or "".
func part_at(pos: Vector2) -> String:
	var p := (pos - _origin()) / _scale()
	for part: String in SHAPES:
		if Geometry2D.is_point_in_polygon(p, _outline(part, 1.5)):
			return part
	return ""


func _get_tooltip(at_position: Vector2) -> String:
	var part := part_at(at_position)
	if part == "" or body == null:
		return ""
	var ws: Array = body.wounds.get(part, [])
	if ws.is_empty():
		return "%s: %s" % [Data.t("part_" + part), Data.t("hud_body_ok")]
	return part_line(part, ws) + "\n" + Data.t("hud_body_click")


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var part := part_at(event.position)
		if part != "":
			part_clicked.emit(part)
			accept_event()


func _scale() -> float:
	return minf(size.x / BOX.x, size.y / BOX.y)


func _origin() -> Vector2:
	return (size - BOX * _scale()) * 0.5


## Outline of [param part] in box units, grown by [param grow].
func _outline(part: String, grow: float = 0.0) -> PackedVector2Array:
	var sh: Array = SHAPES[part]
	var out := PackedVector2Array()
	match str(sh[0]):
		"ellipse":
			var c: Vector2 = sh[1]
			var r: Vector2 = sh[2] + Vector2(grow, grow)
			for i in 20:
				var a := TAU * i / 20.0
				out.append(c + Vector2(cos(a) * r.x, sin(a) * r.y))
		"capsule":
			var a0: Vector2 = sh[1]
			var a1: Vector2 = sh[2]
			var rad: float = float(sh[3]) + grow
			var ang := (a1 - a0).angle()
			for i in 9:
				var t := ang + PI * 0.5 + PI * i / 8.0
				out.append(a0 + Vector2.from_angle(t) * rad)
			for i in 9:
				var t := ang - PI * 0.5 + PI * i / 8.0
				out.append(a1 + Vector2.from_angle(t) * rad)
		"poly":
			var pts: Array = sh[1]
			var c2 := Vector2.ZERO
			for v: Vector2 in pts:
				c2 += v
			c2 /= pts.size()
			for v: Vector2 in pts:
				out.append(v + (v - c2).normalized() * grow)
	return out


## Centre, axis (unit, along the part) and half-length/half-width of a part.
func _frame(part: String) -> Array:
	var sh: Array = SHAPES[part]
	match str(sh[0]):
		"ellipse":
			return [sh[1], Vector2.DOWN, (sh[2] as Vector2).y, (sh[2] as Vector2).x]
		"capsule":
			var a0: Vector2 = sh[1]
			var a1: Vector2 = sh[2]
			return [(a0 + a1) * 0.5, (a1 - a0).normalized(), a0.distance_to(a1) * 0.5 + float(sh[3]), float(sh[3])]
	var pts: Array = sh[1]
	var r := Rect2(pts[0], Vector2.ZERO)
	for v: Vector2 in pts:
		r = r.expand(v)
	return [r.get_center(), Vector2.DOWN, r.size.y * 0.5, r.size.x * 0.5]


func _draw() -> void:
	var s := _scale()
	var o := _origin()
	var xf := Transform2D(0.0, Vector2(s, s), 0.0, o)
	draw_set_transform_matrix(xf)
	var lw := 1.2 / s
	for part: String in SHAPES:
		var ws: Array = body.wounds.get(part, []) if body != null else []
		var st := part_state(ws)
		var outline := _outline(part)
		draw_colored_polygon(outline, _fill(st))
		_draw_dressings(part, st)
		var closed := outline.duplicate()
		closed.append(outline[0])
		draw_polyline(closed, COL_LINE, lw, true)
	# "D" / "E": which side is the character's right and left.
	draw_set_transform_matrix(Transform2D.IDENTITY)
	var font := get_theme_default_font()
	var fs := maxi(9, int(10.0 * s / 0.8))
	draw_string(font, o + Vector2(4, 214) * s, Data.t("hud_body_right"), HORIZONTAL_ALIGNMENT_LEFT, -1, fs,
		Color(COL_LINE, 0.55))
	draw_string(font, o + Vector2(88, 214) * s, Data.t("hud_body_left"), HORIZONTAL_ALIGNMENT_LEFT, -1, fs,
		Color(COL_LINE, 0.55))


func _fill(st: Dictionary) -> Color:
	if not st["wounded"]:
		return COL_FILL
	var c := COL_FILL.lerp(COL_HURT, clampf(0.3 + float(st["sev"]) * 0.5, 0.0, 1.0))
	if st["burn"]:
		c = c.lerp(COL_BURN, 0.45)
	if st["infected"]:
		c = c.lerp(COL_INFECT, 0.55)
	if st["bleeding"]:
		c = c.lerp(COL_BLEED, 0.35 + 0.35 * (0.5 + 0.5 * sin(_pulse * 6.0)))
	c.a = 0.92
	return c


func _draw_dressings(part: String, st: Dictionary) -> void:
	var fr := _frame(part)
	var c: Vector2 = fr[0]
	var ax: Vector2 = fr[1]
	var hl: float = fr[2]
	var hw: float = fr[3]
	var side := ax.orthogonal()
	var clip := _outline(part)
	if st["splint"]:
		for k in [-1.0, 1.0]:
			var off: Vector2 = side * (hw + 1.6) * k
			draw_line(c - ax * hl * 0.8 + off, c + ax * hl * 0.8 + off, COL_SPLINT.darkened(0.6), 4.2)
			draw_line(c - ax * hl * 0.8 + off, c + ax * hl * 0.8 + off, COL_SPLINT, 2.6)
		for t in [-0.55, 0.0, 0.55]:
			var at: Vector2 = c + ax * hl * t
			draw_line(at - side * (hw + 2.4), at + side * (hw + 2.4), COL_GAUZE, 1.6)
	elif st["fracture"]:
		var pts := PackedVector2Array()
		for i in 5:
			pts.append(c + side * hw * (-0.8 + 0.4 * i) + ax * (1.6 if i % 2 == 0 else -1.6))
		draw_polyline(pts, COL_FRACTURE, 1.3)
	if st["wrap"] != "":
		var col: Color = COL_GAUZE if st["wrap"] == "gauze" else COL_RAG
		if st["dirty"]:
			col = COL_GAUZE_DIRTY if st["wrap"] == "gauze" else col.darkened(0.35)
		var bands := 3 if hl > 12.0 else 2
		if part == "head":
			# one band round the forehead
			_band(clip, c - ax * hl * 0.25, side, hw, clampf(hl * 0.3, 2.5, 5.0), col)
			bands = 0
		var bw := clampf(hl * 0.16, 2.2, 5.0)
		for i in bands:
			var t := (float(i) - (bands - 1) * 0.5) * bw * 1.25
			_band(clip, c + ax * t, side, hw, bw, col)
	if st["suture"] and st["wrap"] == "":
		var a := c - side * hw * 0.5
		var b := c + side * hw * 0.5
		draw_line(a, b, COL_STITCH, 0.8)
		for i in 4:
			var p := a.lerp(b, (i + 0.5) / 4.0)
			draw_line(p - ax * 1.6, p + ax * 1.6, COL_STITCH, 0.8)
	# Shape cues besides colour (colour-blind players): a drop on a bleeding
	# part, dots on an infected one.
	if st["infected"]:
		for i in 6:
			var q := c + ax * hl * (-0.5 + 0.2 * i) + side * hw * (0.45 if i % 2 == 0 else -0.45)
			if Geometry2D.is_point_in_polygon(q, clip):
				draw_circle(q, 1.3, COL_INFECT.lightened(0.45))
	if st["bleeding"]:
		var d := c + side * hw * 0.1
		var r := clampf(hw * 0.5, 2.2, 3.6)
		draw_circle(d + ax * r * 0.4, r, COL_BLEED.lightened(0.25))
		draw_colored_polygon(PackedVector2Array([d - ax * r * 1.6, d + ax * r * 0.4 - side * r * 0.92,
			d + ax * r * 0.4 + side * r * 0.92]), COL_BLEED.lightened(0.25))
	for i in int(st["adhesive"]):
		var p2 := c + ax * hl * (-0.3 + 0.3 * (i % 3)) + side * hw * (0.15 if i % 2 == 0 else -0.15)
		_adhesive(p2, side, clampf(hw * 1.5, 8.0, 12.0))


## A wrap band across a part: the part's outline cut by a strip around
## [param at] perpendicular to the part's axis.
func _band(clip: PackedVector2Array, at: Vector2, side: Vector2, hw: float, bw: float, col: Color) -> void:
	var ax := side.orthogonal()
	var w := hw + 3.0
	var strip := PackedVector2Array([at - side * w - ax * bw * 0.5, at + side * w - ax * bw * 0.5,
		at + side * w + ax * bw * 0.5, at - side * w + ax * bw * 0.5])
	for poly: PackedVector2Array in Geometry2D.intersect_polygons(strip, clip):
		draw_colored_polygon(poly, col)
		var closed := poly.duplicate()
		closed.append(poly[0])
		draw_polyline(closed, col.darkened(0.3), 0.6)


## A small adhesive strip (tape with a white pad) centred on [param at].
func _adhesive(at: Vector2, side: Vector2, length: float) -> void:
	var ax := side.orthogonal().rotated(0.35)
	var along := ax.orthogonal()
	var hl := length * 0.5
	var hw := 2.6
	var tape := PackedVector2Array([at - along * hl - ax * hw, at + along * hl - ax * hw,
		at + along * hl + ax * hw, at - along * hl + ax * hw])
	draw_colored_polygon(tape, COL_ADHESIVE)
	var edge := tape.duplicate()
	edge.append(tape[0])
	draw_polyline(edge, COL_ADHESIVE.darkened(0.45), 0.7)
	var pad := PackedVector2Array([at - along * hl * 0.35 - ax * hw * 0.8, at + along * hl * 0.35 - ax * hw * 0.8,
		at + along * hl * 0.35 + ax * hw * 0.8, at - along * hl * 0.35 + ax * hw * 0.8])
	draw_colored_polygon(pad, COL_PAD)
