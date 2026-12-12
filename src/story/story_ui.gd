class_name StoryUI
extends Control
## The story mode's screens over the game: the objective panel and marker,
## the dialogue box, choices, subtitles, the countdown, chapter cards, the
## colour of the scene, the death screen, the chapter-done card and the
## endings. Reads [method StoryDirector.view]; every text comes from the
## string tables, every size from [UITheme].

const MARKER_COL := Color("e8c13a")
const MARKER_EDGE := 34.0
const BOX_W := 760.0
const SATURATION_SHADER := """
shader_type canvas_item;
uniform sampler2D screen_tex : hint_screen_texture, filter_linear;
uniform float sat = 1.0;
void fragment() {
	vec3 c = textureLod(screen_tex, SCREEN_UV, 0.0).rgb;
	float l = dot(c, vec3(0.299, 0.587, 0.114));
	COLOR = vec4(mix(vec3(l), c, sat), 1.0);
}
"""

var game: GameSession
var _version := -1

var _obj_panel: PanelContainer
var _obj_box: VBoxContainer
var _countdown: Label
var _say_panel: PanelContainer
var _say_name: Label
var _say_text: Label
var _say_hint: Label
var _choice_panel: PanelContainer
var _choice_text: Label
var _choice_box: VBoxContainer
var _card: ColorRect
var _card_title: Label
var _card_sub: Label
var _subs: VBoxContainer
var _sat_rect: ColorRect
var _sat_mat: ShaderMaterial
## Full-screen overlay for death, chapter done and the endings (null when none).
var _overlay: Control


func setup(g: GameSession) -> void:
	game = g
	theme = UITheme.build()
	# Anchors alone leave a 0×0 box under a CanvasLayer: the offsets must go
	# too, or every centred panel (lines, choices, cards) sits off the screen.
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_saturation()
	_build_objectives()
	_build_subtitles()
	_build_say()
	_build_choice()
	_build_card()


# --- Building ----------------------------------------------------------------------

func _build_saturation() -> void:
	# Below the HUD, above the world: the city loses its colour as the story
	# goes on, and gets it back in the good ending.
	var layer := CanvasLayer.new()
	layer.layer = 1
	game.add_child(layer)
	_sat_rect = ColorRect.new()
	_sat_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_sat_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sh := Shader.new()
	sh.code = SATURATION_SHADER
	_sat_mat = ShaderMaterial.new()
	_sat_mat.shader = sh
	_sat_rect.material = _sat_mat
	_sat_rect.visible = false
	layer.add_child(_sat_rect)


func _panel(alpha: float = 0.86) -> PanelContainer:
	var p := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(UITheme.COL_PANEL, alpha)
	sb.border_color = UITheme.COL_BORDER
	sb.set_border_width_all(1)
	sb.set_content_margin_all(UITheme.GAP + 2)
	p.add_theme_stylebox_override("panel", sb)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return p


func _build_objectives() -> void:
	_obj_panel = _panel(0.72)
	_obj_panel.position = Vector2(16, 132)
	_obj_panel.custom_minimum_size = Vector2(300, 0)
	add_child(_obj_panel)
	var v := VBoxContainer.new()
	_obj_panel.add_child(v)
	var head := UITheme.label(Data.t("story_ui_objective"), &"DimLabel")
	head.add_theme_font_size_override("font_size", UITheme.FONT_SMALL)
	v.add_child(head)
	_obj_box = VBoxContainer.new()
	v.add_child(_obj_box)
	_countdown = Label.new()
	_countdown.add_theme_font_size_override("font_size", 30)
	_countdown.add_theme_color_override("font_color", UITheme.COL_ACCENT_HI)
	_countdown.add_theme_color_override("font_outline_color", Color.BLACK)
	_countdown.add_theme_constant_override("outline_size", 6)
	_countdown.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_countdown.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_countdown.position = Vector2(-200, 14)
	_countdown.size = Vector2(400, 40)
	_countdown.visible = false
	add_child(_countdown)


func _build_subtitles() -> void:
	_subs = VBoxContainer.new()
	_subs.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_subs.position = Vector2(-BOX_W * 0.5, -250)
	_subs.size = Vector2(BOX_W, 100)
	_subs.alignment = BoxContainer.ALIGNMENT_END
	_subs.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_subs)


func _build_say() -> void:
	_say_panel = _panel(0.93)
	_say_panel.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_say_panel.position = Vector2(-BOX_W * 0.5, -230)
	_say_panel.custom_minimum_size = Vector2(BOX_W, 120)
	_say_panel.visible = false
	add_child(_say_panel)
	var v := VBoxContainer.new()
	_say_panel.add_child(v)
	_say_name = Label.new()
	_say_name.add_theme_color_override("font_color", MARKER_COL)
	_say_name.add_theme_font_size_override("font_size", UITheme.FONT_HEADER - 2)
	v.add_child(_say_name)
	_say_text = UITheme.label("", &"", true)
	_say_text.add_theme_font_size_override("font_size", UITheme.FONT_BASE + 2)
	_say_text.custom_minimum_size = Vector2(BOX_W - 40, 0)
	v.add_child(_say_text)
	_say_hint = UITheme.label("", &"DimLabel")
	_say_hint.add_theme_font_size_override("font_size", UITheme.FONT_SMALL)
	_say_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	v.add_child(_say_hint)


func _build_choice() -> void:
	_choice_panel = _panel(0.95)
	_choice_panel.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_choice_panel.position = Vector2(-BOX_W * 0.5, -280)
	_choice_panel.custom_minimum_size = Vector2(BOX_W, 0)
	_choice_panel.visible = false
	_choice_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_choice_panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", UITheme.GAP)
	_choice_panel.add_child(v)
	_choice_text = UITheme.label("", &"", true)
	_choice_text.add_theme_font_size_override("font_size", UITheme.FONT_BASE + 2)
	_choice_text.custom_minimum_size = Vector2(BOX_W - 40, 0)
	v.add_child(_choice_text)
	_choice_box = VBoxContainer.new()
	v.add_child(_choice_box)


func _build_card() -> void:
	_card = ColorRect.new()
	_card.color = Color(0, 0, 0, 0.9)
	_card.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_card.visible = false
	add_child(_card)
	var v := VBoxContainer.new()
	v.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	_card.add_child(v)
	_card_title = Label.new()
	_card_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_card_title.add_theme_font_override("font", UITheme.display_font())
	_card_title.add_theme_font_size_override("font_size", 40)
	_card_title.add_theme_color_override("font_color", UITheme.COL_TEXT_HI)
	v.add_child(_card_title)
	_card_sub = Label.new()
	_card_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_card_sub.add_theme_font_size_override("font_size", UITheme.FONT_HEADER)
	_card_sub.add_theme_color_override("font_color", UITheme.COL_TEXT_DIM)
	v.add_child(_card_sub)


# --- Every frame -------------------------------------------------------------------

func _process(_delta: float) -> void:
	if game == null or game.story == null:
		return
	var st := game.story.state
	_sat_rect.visible = st.saturation < 0.995
	_sat_mat.set_shader_parameter("sat", st.saturation)
	var v := game.story.view()
	# The countdown and the card fade change every frame; the rest only on a new version.
	var cd: Dictionary = v["countdown"]
	_countdown.visible = not cd.is_empty() and _overlay == null
	if _countdown.visible:
		var s := int(ceil(float(cd["s"])))
		_countdown.text = "%s  %d:%02d" % [str(cd["label"]), s / 60, s % 60]
	var card: Dictionary = v["card"]
	if not card.is_empty():
		var t := float(card["t"])
		var dur := float(card["s"])
		_card.modulate.a = clampf(minf(t / 0.6, (dur - t) / 0.6), 0.0, 1.0)
	queue_redraw()
	if game.story.view_version() == _version:
		return
	_version = game.story.view_version()
	_refresh(v)


func _refresh(v: Dictionary) -> void:
	# Objectives
	UIUtil.clear_children(_obj_box)
	var objs: Array = v["objectives"]
	for o: Dictionary in objs:
		var l := UITheme.label(("✓ " if str(o["state"]) == "done" else ("✗ " if str(o["state"]) == "failed" else "• ")) + str(o["text"]), &"", true)
		l.custom_minimum_size = Vector2(276, 0)
		if str(o["state"]) != "open":
			l.add_theme_color_override("font_color", UITheme.COL_TEXT_DIM)
		_obj_box.add_child(l)
	_obj_panel.visible = not objs.is_empty() and _overlay == null
	# Dialogue
	var say: Dictionary = v["say"]
	_say_panel.visible = not say.is_empty()
	if _say_panel.visible:
		_say_name.text = str(say["name"])
		_say_name.visible = str(say["name"]) != ""
		_say_text.text = str(say["text"])
		_say_hint.text = Data.t("story_ui_continue", ["%d/%d" % [int(say["i"]) + 1, int(say["n"])]])
	# Choice
	var ch: Dictionary = v["choice"]
	_choice_panel.visible = not ch.is_empty()
	UIUtil.clear_children(_choice_box)
	if _choice_panel.visible:
		_choice_text.text = ("%s: " % str(ch["name"]) if str(ch["name"]) != "" else "") + str(ch["text"])
		var i := 0
		for o: String in ch["options"]:
			var b := Button.new()
			b.text = "%d.  %s" % [i + 1, o]
			b.alignment = HORIZONTAL_ALIGNMENT_LEFT
			b.pressed.connect(game.story.choose.bind(i))
			UIUtil.wire_sounds(b)
			_choice_box.add_child(b)
			i += 1
		(_choice_box.get_child(0) as Button).grab_focus.call_deferred()
	# Card
	var card: Dictionary = v["card"]
	_card.visible = not card.is_empty()
	if _card.visible:
		_card_title.text = str(card["title"])
		_card_sub.text = str(card["sub"])
	# Subtitles (radio calls, barks)
	UIUtil.clear_children(_subs)
	for s: Dictionary in v["subtitles"]:
		var l := UITheme.label("%s: %s" % [s["name"], s["text"]] if str(s["name"]) != "" else str(s["text"]), &"", true)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.custom_minimum_size = Vector2(BOX_W, 0)
		l.add_theme_color_override("font_color", Color("9fd3e8") if bool(s["radio"]) else UITheme.COL_TEXT_HI)
		l.add_theme_color_override("font_outline_color", Color.BLACK)
		l.add_theme_constant_override("outline_size", 5)
		_subs.add_child(l)
	_subs.visible = _say_panel.visible == false


# --- Objective marker -----------------------------------------------------------------

func _draw() -> void:
	if game == null or game.story == null or _overlay != null or game.story.is_frozen():
		return
	var p := game.story.marker_pos()
	if not is_finite(p.x):
		return
	var xf := game.get_viewport().get_canvas_transform()
	var sp := xf * Iso.to_screen(p) + Vector2(0, -34)
	var vs := get_viewport_rect().size
	var view_rect := Rect2(Vector2.ZERO, vs).grow(-MARKER_EDGE)
	var pulse := 0.75 + 0.25 * sin(Time.get_ticks_msec() / 220.0)
	var col := Color(MARKER_COL, pulse)
	if view_rect.has_point(sp):
		# A diamond with a stem over the target.
		var d := 9.0
		draw_colored_polygon(PackedVector2Array([sp + Vector2(0, -d), sp + Vector2(d * 0.7, 0), sp + Vector2(0, d), sp + Vector2(-d * 0.7, 0)]), col)
		draw_line(sp + Vector2(0, d), sp + Vector2(0, d + 14), col, 2.0)
		var dist := game.player.world_pos.distance_to(p)
		if dist > 6.0:
			var font := get_theme_default_font()
			draw_string_outline(font, sp + Vector2(-30, -16), "%d m" % int(dist), HORIZONTAL_ALIGNMENT_CENTER, 60, 13, 4, Color.BLACK)
			draw_string(font, sp + Vector2(-30, -16), "%d m" % int(dist), HORIZONTAL_ALIGNMENT_CENTER, 60, 13, col)
		return
	# Off screen: an arrow on the edge, pointing at it.
	var c := vs * 0.5
	var dir := (sp - c).normalized()
	var tip := _edge_point(c, dir, view_rect)
	var side := Vector2(-dir.y, dir.x)
	draw_colored_polygon(PackedVector2Array([tip, tip - dir * 18.0 + side * 9.0, tip - dir * 18.0 - side * 9.0]), col)


func _edge_point(c: Vector2, dir: Vector2, r: Rect2) -> Vector2:
	var tx := INF if is_zero_approx(dir.x) else ((r.end.x if dir.x > 0.0 else r.position.x) - c.x) / dir.x
	var ty := INF if is_zero_approx(dir.y) else ((r.end.y if dir.y > 0.0 else r.position.y) - c.y) / dir.y
	return c + dir * minf(tx, ty)


# --- Input -------------------------------------------------------------------------

func _input(event: InputEvent) -> void:
	if game == null or game.story == null or _overlay != null or not game.story.is_frozen():
		return
	var st := game.story.state
	if st.blocking.has("choice"):
		if event is InputEventKey and event.pressed and not event.echo:
			var k := (event as InputEventKey).physical_keycode
			var n := ((st.blocking["choice"] as Dictionary).get("options", []) as Array).size()
			if k >= KEY_1 and k < KEY_1 + n:
				game.story.choose(k - KEY_1)
				get_viewport().set_input_as_handled()
		return
	var go := false
	if event is InputEventKey and event.pressed and not event.echo:
		go = (event as InputEventKey).physical_keycode in [KEY_E, KEY_SPACE, KEY_ENTER, KEY_KP_ENTER, KEY_ESCAPE]
	elif event is InputEventMouseButton and event.pressed:
		go = (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT
	elif event is InputEventJoypadButton and event.pressed:
		go = (event as InputEventJoypadButton).button_index in [JOY_BUTTON_A, JOY_BUTTON_B]
	if go:
		if st.blocking.has("card"):
			game.story.skip()
		else:
			game.story.advance()
		get_viewport().set_input_as_handled()


# --- Overlays ------------------------------------------------------------------------

func _open_overlay(title: String, sub: String, body: String, buttons: Array) -> void:
	_close_overlay()
	var o := ColorRect.new()
	o.color = Color(0, 0, 0, 0.82)
	o.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	o.mouse_filter = Control.MOUSE_FILTER_STOP
	o.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(o)
	_overlay = o
	var v := VBoxContainer.new()
	v.set_anchors_preset(Control.PRESET_CENTER)
	v.custom_minimum_size = Vector2(620, 0)
	v.position = Vector2(-310, -160)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_theme_constant_override("separation", UITheme.GAP + 4)
	o.add_child(v)
	var t := Label.new()
	t.text = title
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	t.add_theme_font_override("font", UITheme.display_font())
	t.add_theme_font_size_override("font_size", 40)
	t.add_theme_color_override("font_color", UITheme.COL_TEXT_HI)
	v.add_child(t)
	if sub != "":
		var s := UITheme.label(sub, &"DimLabel", true)
		s.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		v.add_child(s)
	if body != "":
		var b := UITheme.label(body, &"", true)
		b.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.custom_minimum_size = Vector2(620, 0)
		v.add_child(b)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", UITheme.GAP)
	v.add_child(row)
	for pair: Array in buttons:
		var btn := UITheme.button(str(pair[0]), pair[1])
		row.add_child(btn)
	if row.get_child_count() > 0:
		(row.get_child(0) as Button).grab_focus.call_deferred()
	_version = -1


func _close_overlay() -> void:
	if _overlay != null:
		_overlay.queue_free()
		_overlay = null
	_version = -1


## True while the death, chapter-done or ending screen is up.
func has_overlay() -> bool:
	return _overlay != null


## "You died" with "Try again" (last checkpoint) and "Quit to menu".
func show_death(cause: String) -> void:
	_open_overlay(Data.t("story_ui_death"), cause, "", [
		["story_ui_retry", func() -> void:
			_close_overlay()
			game.story_retry()],
		["story_ui_quit", func() -> void: Router.go("menu")],
	])


## The chapter is over: its closing line, then [param next] starts the next chapter.
func show_chapter_done(id: String, next: Callable) -> void:
	var ch := StoryData.chapter(id)
	_open_overlay(Data.t(str(ch.get("title", ""))), Data.t("story_ui_chapter_done"), Data.t(str(ch.get("done_text", ""))), [
		["story_ui_next", func() -> void:
			_close_overlay()
			next.call()],
		["story_ui_quit", func() -> void: Router.go("menu")],
	])


## The ending [param kind] ("good" / "bad"): its title, slides chosen by
## [param flags], then the credits and back to the main menu.
func show_ending(kind: String, flags: Dictionary) -> void:
	var e: Dictionary = (StoryData.book().get("endings", {}) as Dictionary).get(kind, {})
	var slides: Array = []
	for s: Dictionary in e.get("slides", []):
		if s.has("when") and not StoryLogic.eval(s["when"], _FlagCtx.new(flags)):
			continue
		if s.has("unless") and StoryLogic.eval(s["unless"], _FlagCtx.new(flags)):
			continue
		slides.append(Data.t(str(s["text"])))
	if kind == "good":
		_sat_mat.set_shader_parameter("sat", 1.0)
	_show_slide(Data.t(str(e.get("title", ""))), Data.t(str(e.get("sub", ""))), slides, 0)


func _show_slide(title: String, sub: String, slides: Array, i: int) -> void:
	if i >= slides.size():
		_open_overlay(Data.t("story_ui_credits_title"), "", Data.t("story_ui_credits"), [
			["story_ui_quit", func() -> void: Router.go("menu")]])
		return
	_open_overlay(title, sub, str(slides[i]), [["story_ui_next", func() -> void: _show_slide(title, sub, slides, i + 1)]])


## Flags-only context for the ending slides' conditions.
class _FlagCtx:
	var f: Dictionary

	func _init(flags: Dictionary) -> void:
		f = flags

	func flag(n: String) -> Variant:
		return f.get(n, false)

	func all_flags() -> Dictionary:
		return f

	func cast_alive(id: String) -> bool:
		return StoryLogic.truthy(f.get(id + "_alive", false))

	func event(_n: String) -> bool:
		return false
