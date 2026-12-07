extends Control
## Credits: slowly auto-scrolling credits (game, engine licence notice,
## originality statement, thanks, then the engine's MIT licence text and the
## third-party component notices reported by the engine itself). Mouse wheel
## / arrow keys scroll manually (auto-scroll resumes after a pause). Esc,
## left click or the Back button return to the menu. Reduced motion disables
## auto-scroll.

## Auto-scroll speed in pixels per second.
const SCROLL_SPEED := 38.0
## Seconds auto-scroll waits after manual scrolling.
const MANUAL_PAUSE := 3.0
const ENGINE_NOTICE := "Godot Engine — © Juan Linietsky, Ariel Manzur and contributors, MIT License"

var _scroll: ScrollContainer
var _pos := 0.0
var _pause_t := 0.0
var _top_pad: Control
var _bottom_pad: Control
var _auto := true


func _ready() -> void:
	theme = UITheme.build()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var bg := MenuBackdrop.new()
	bg.dim = 0.7
	bg.left_shade = false
	add_child(bg)
	_auto = not UIUtil.reduce_motion()
	_build()
	resized.connect(_update_pads)
	_update_pads()
	if not _auto:
		_pos = 0.0
	UIUtil.maybe_screenshot(self)


func _build() -> void:
	_scroll = ScrollContainer.new()
	_scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	add_child(_scroll)
	var center := CenterContainer.new()
	center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.add_child(center)
	var col := VBoxContainer.new()
	col.custom_minimum_size = Vector2(660, 0)
	col.add_theme_constant_override(&"separation", 10)
	center.add_child(col)
	_top_pad = Control.new()
	col.add_child(_top_pad)

	var title := _centered(Data.t("game.title"), &"TitleLabel")
	col.add_child(title)
	col.add_child(_centered(Data.t("game.subtitle"), &"AccentLabel"))
	_gap(col, 40)
	_section(col, "credits.made_with", [ENGINE_NOTICE, Data.t("credits.engine_thanks")])
	_section(col, "credits.originality", [Data.t("credits.originality_text")])
	_section(col, "credits.setting", [Data.t("credits.setting_text")])
	_section(col, "credits.thanks", [Data.t("credits.thanks_text")])
	_gap(col, 30)
	col.add_child(_centered(Data.t("credits.licenses"), &"HeaderLabel"))
	var lic := UITheme.label(Engine.get_license_text(), &"SmallLabel", true)
	col.add_child(lic)
	_gap(col, 12)
	col.add_child(_centered(Data.t("credits.third_party"), &"DimLabel"))
	var tp := UITheme.label(_third_party_text(), &"SmallLabel", true)
	col.add_child(tp)
	_gap(col, 40)
	col.add_child(_centered(Data.t("credits.end"), &"HeaderLabel"))
	_bottom_pad = Control.new()
	col.add_child(_bottom_pad)

	var back := UITheme.button("common.back", _leave, UIUtil.SFX_BACK)
	back.anchor_left = 1.0
	back.anchor_right = 1.0
	back.anchor_top = 1.0
	back.anchor_bottom = 1.0
	back.offset_left = -180
	back.offset_right = -32
	back.offset_top = -64
	back.offset_bottom = -24
	add_child(back)
	back.grab_focus.call_deferred()


func _centered(text: String, variation: StringName) -> Label:
	var l := Label.new()
	l.text = text
	l.theme_type_variation = variation
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return l


func _gap(parent: Container, h: float) -> void:
	var c := Control.new()
	c.custom_minimum_size = Vector2(0, h)
	parent.add_child(c)


func _section(parent: Container, header_key: String, lines: Array) -> void:
	var h := _centered(Data.t(header_key), &"DimLabel")
	h.uppercase = true
	parent.add_child(h)
	for line: Variant in lines:
		parent.add_child(_centered(str(line), &""))
	_gap(parent, 26)


## "Component — copyright (licence)" lines from Engine.get_copyright_info().
func _third_party_text() -> String:
	var out: PackedStringArray = []
	for entry: Variant in Engine.get_copyright_info():
		if not entry is Dictionary:
			continue
		var e: Dictionary = entry
		var name_s := str(e.get("name", ""))
		if name_s == "Godot Engine":
			continue
		var parts: Array = e.get("parts", [])
		for part: Variant in parts:
			if not part is Dictionary:
				continue
			var pd: Dictionary = part
			var copy: PackedStringArray = pd.get("copyright", PackedStringArray())
			out.append("%s — %s (%s)" % [name_s, "; ".join(copy), str(pd.get("license", ""))])
	return "\n".join(out)


func _update_pads() -> void:
	# Text starts below the screen and scrolls fully out at the top.
	if _top_pad:
		_top_pad.custom_minimum_size = Vector2(0, size.y if _auto else 48.0)
	if _bottom_pad:
		_bottom_pad.custom_minimum_size = Vector2(0, size.y * 0.5)


func _process(delta: float) -> void:
	if not _auto or _scroll == null:
		return
	if _pause_t > 0.0:
		_pause_t -= delta
		_pos = float(_scroll.scroll_vertical)
		return
	var max_scroll := _scroll.get_v_scroll_bar().max_value - _scroll.size.y
	_pos = minf(_pos + SCROLL_SPEED * delta, maxf(max_scroll, 0.0))
	_scroll.scroll_vertical = int(_pos)


func _input(event: InputEvent) -> void:
	if UIUtil.is_back_event(event):
		get_viewport().set_input_as_handled()
		_leave()
		return
	var mb := event as InputEventMouseButton
	if mb and mb.pressed:
		if mb.button_index == MOUSE_BUTTON_LEFT:
			get_viewport().set_input_as_handled()
			_leave()
		elif mb.button_index == MOUSE_BUTTON_WHEEL_UP or mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_pause_t = MANUAL_PAUSE
	elif event.is_action_pressed(&"ui_up") or event.is_action_pressed(&"ui_down"):
		_pause_t = MANUAL_PAUSE
		var step := 60 * (1 if event.is_action_pressed(&"ui_down") else -1)
		_scroll.scroll_vertical += step
		get_viewport().set_input_as_handled()


func _leave() -> void:
	UIUtil.sfx(UIUtil.SFX_BACK)
	set_process_input(false)
	Router.go("menu")
