class_name SettingsPanel
extends OverlayPanel
## Settings overlay shared by the main menu and the in-game pause menu.
## Tabs: Display, Graphics, Audio, Controls, Game. Every change is applied
## immediately through the [code]Settings[/code] service; discrete controls
## persist at once, sliders persist when the drag ends and everything is
## saved again when the panel closes. Changing the language rebuilds the panel
## in the new locale (hosts listen to [signal Settings.changed]).
##
## Usage:
## [codeblock]
## var p := SettingsPanel.new()
## p.closed.connect(_on_settings_closed)
## overlay_layer.add_child(p)
## [/codeblock]

## Frame-rate caps offered (0 = unlimited).
const FPS_CHOICES: Array[int] = [0, 30, 60, 120, 144, 240]
## UI scale presets (Settings clamps to 0.75..2.0). A list instead of a slider
## so the layout does not rescale under the mouse while dragging.
const UI_SCALES: Array[float] = [0.75, 0.85, 1.0, 1.1, 1.25, 1.5, 1.75, 2.0]
## Graphics quality preset ids (string keys "settings.quality_<id>").
const QUALITIES: Array[String] = ["low", "medium", "high"]
## Supported UI languages.
const LANGUAGES: Array[String] = ["pt_BR", "en"]
## Movement key modes (Settings game.move_keys; strings "settings.move_keys_<id>"):
## across the screen (the default), or along the streets.
const MOVE_KEYS: Array[String] = ["screen", "grid"]
## Driving modes (Settings game.drive_mode; strings "settings.drive_<id>").
const DRIVE_MODES: Array[String] = ["screen", "classic"]
## Autosave interval choices in in-game hours.
const AUTOSAVE_HOURS: Array[int] = [1, 3, 6, 12, 24]
## Audio bus keys in display order (string keys "settings.vol_<id>").
const AUDIO_KEYS: Array[String] = ["master", "music", "sfx", "ambient", "ui"]
## View distance range in chunks (matches Settings.view_radius clamp).
const VIEW_DIST_MIN := 2
const VIEW_DIST_MAX := 5
## Width reserved for the value control of each row.
const CONTROL_WIDTH := 300.0

var _tabs: TabContainer
var _current_tab := 0
var _bind_buttons: Dictionary = {}
var _conflict_label: Label
var _capture_action := ""
var _capture_frame := -1
var _dirty := false


func _ready() -> void:
	title_key = "settings.title"
	super._ready()


func _build_content() -> void:
	_cancel_capture()
	if _tabs:
		_current_tab = _tabs.current_tab
		body.remove_child(_tabs)
		_tabs.queue_free()
	_bind_buttons.clear()
	_tabs = TabContainer.new()
	_tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_tabs.tab_changed.connect(func(_i: int) -> void: UIUtil.sfx(UIUtil.SFX_CLICK))
	_tabs.tab_changed.connect(func(_i: int) -> void: refit())
	body.add_child(_tabs)
	_add_tab("settings.tab_display", _build_display())
	_add_tab("settings.tab_graphics", _build_graphics())
	_add_tab("settings.tab_audio", _build_audio())
	_add_tab("settings.tab_controls", _build_controls())
	_add_tab("settings.tab_game", _build_game())
	_tabs.current_tab = clampi(_current_tab, 0, _tabs.get_tab_count() - 1)


func _focus_first() -> void:
	if _tabs:
		_tabs.get_tab_bar().grab_focus()


## Opens the panel on tab [param index] (0 Display .. 4 Game).
func show_tab(index: int) -> void:
	_current_tab = index
	if _tabs:
		_tabs.current_tab = clampi(index, 0, _tabs.get_tab_count() - 1)


## Cancels a pending key capture, saves and closes.
func close() -> void:
	_cancel_capture()
	if _dirty:
		Settings.save_settings()
		_dirty = false
	super.close()


func _exit_tree() -> void:
	if _dirty:
		Settings.save_settings()
		_dirty = false


# --- Page scaffolding ---------------------------------------------------------------

func _add_tab(title_key_: String, page: Control) -> void:
	_tabs.add_child(page)
	_tabs.set_tab_title(_tabs.get_tab_count() - 1, Data.t(title_key_))


## Scrollable page; returns [page, content vbox].
func _page() -> Array:
	var sc := ScrollContainer.new()
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.follow_focus = true
	var m := MarginContainer.new()
	m.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	m.add_theme_constant_override(&"margin_right", 14)
	sc.add_child(m)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override(&"separation", 12)
	m.add_child(vb)
	return [sc, vb]


func _row(parent: Container, label_key: String, control: Control) -> void:
	var row := HBoxContainer.new()
	var l := Label.new()
	l.text = Data.t(label_key)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	row.add_child(l)
	control.custom_minimum_size.x = maxf(control.custom_minimum_size.x, CONTROL_WIDTH)
	control.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(control)
	parent.add_child(row)


func _section(parent: Container, key: String) -> void:
	var h := Label.new()
	h.text = Data.t(key)
	h.theme_type_variation = &"DimLabel"
	h.uppercase = true
	parent.add_child(h)


func _toggle(section: String, key: String) -> CheckBox:
	var cb := CheckBox.new()
	cb.button_pressed = bool(Settings.get_value(section, key, false))
	cb.text = Data.t("common.on" if cb.button_pressed else "common.off")
	cb.toggled.connect(func(on: bool) -> void:
		cb.text = Data.t("common.on" if on else "common.off")
		_apply_setting(section, key, on, true))
	UIUtil.wire_sounds(cb)
	return cb


func _options(labels: Array, selected: int, on_select: Callable) -> OptionButton:
	var ob := OptionButton.new()
	for i in labels.size():
		ob.add_item(str(labels[i]), i)
	ob.select(clampi(selected, 0, labels.size() - 1))
	ob.item_selected.connect(on_select)
	UIUtil.wire_sounds(ob)
	return ob


## Slider + live value label. [param fmt] converts the value to display text.
func _slider(section: String, key: String, min_v: float, max_v: float, step: float,
		fmt: Callable, persist_now: bool = false) -> HBoxContainer:
	var hb := HBoxContainer.new()
	var s := HSlider.new()
	s.min_value = min_v
	s.max_value = max_v
	s.step = step
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	s.value = float(Settings.get_value(section, key, min_v))
	var val := Label.new()
	val.custom_minimum_size = Vector2(64, 0)
	val.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	val.text = str(fmt.call(s.value))
	s.value_changed.connect(func(v: float) -> void:
		val.text = str(fmt.call(v))
		var stored: Variant = int(v) if step >= 1.0 else v
		_apply_setting(section, key, stored, persist_now))
	s.drag_ended.connect(func(changed: bool) -> void:
		if changed:
			UIUtil.sfx(UIUtil.SFX_CLICK)
			Settings.save_settings()
			Settings.changed.emit(section)
			_dirty = false)
	hb.add_child(s)
	hb.add_child(val)
	return hb


## Writes a setting. [param persist] saves to disk now (discrete controls);
## otherwise the value is applied live and saved on drag end / close.
func _apply_setting(section: String, key: String, value: Variant, persist: bool) -> void:
	if persist:
		Settings.set_value(section, key, value)
		return
	var sec: Dictionary = Settings.values.get(section, {})
	sec[key] = value
	Settings.apply_all()
	_dirty = true


static func _pct(v: float) -> String:
	return "%d%%" % roundi(v * 100.0)


# --- Tabs -------------------------------------------------------------------------------

func _build_display() -> Control:
	var p: Array = _page()
	var vb: VBoxContainer = p[1]
	_row(vb, "settings.fullscreen", _toggle("display", "fullscreen"))
	_row(vb, "settings.vsync", _toggle("display", "vsync"))
	var fps_labels: Array = []
	for f: int in FPS_CHOICES:
		fps_labels.append(Data.t("settings.unlimited") if f == 0 else str(f))
	var cur_fps: int = int(Settings.get_value("display", "max_fps", 0))
	_row(vb, "settings.max_fps", _options(fps_labels, maxi(FPS_CHOICES.find(cur_fps), 0),
		func(i: int) -> void: _apply_setting("display", "max_fps", FPS_CHOICES[i], true)))
	var scale_labels: Array = []
	var cur_scale: float = float(Settings.get_value("display", "ui_scale", 1.0))
	var scale_idx := UI_SCALES.find(1.0)
	for i in UI_SCALES.size():
		scale_labels.append(_pct(UI_SCALES[i]))
		if absf(UI_SCALES[i] - cur_scale) < 0.01:
			scale_idx = i
	_row(vb, "settings.ui_scale", _options(scale_labels, scale_idx,
		func(i: int) -> void: _apply_setting("display", "ui_scale", UI_SCALES[i], true)))
	vb.add_child(UITheme.label(Data.t("settings.ui_scale_hint"), &"SmallLabel", true))
	return p[0]


func _build_graphics() -> Control:
	var p: Array = _page()
	var vb: VBoxContainer = p[1]
	var q_labels: Array = []
	for q: String in QUALITIES:
		q_labels.append(Data.t("settings.quality_" + q))
	var cur_q := str(Settings.get_value("graphics", "quality", "high"))
	_row(vb, "settings.quality", _options(q_labels, maxi(QUALITIES.find(cur_q), 0),
		func(i: int) -> void: _on_quality(i)))
	_row(vb, "settings.view_distance", _slider("graphics", "view_distance",
		VIEW_DIST_MIN, VIEW_DIST_MAX, 1.0, func(v: float) -> String: return str(int(v))))
	_row(vb, "settings.rain_density", _slider("graphics", "rain_density", 0.0, 1.0, 0.05, _pct))
	_row(vb, "settings.vegetation_sway", _toggle("graphics", "vegetation_sway"))
	_row(vb, "settings.blood", _toggle("graphics", "blood"))
	_row(vb, "settings.vision_cone", _toggle("graphics", "vision_cone"))
	_row(vb, "settings.lights", _toggle("graphics", "lights"))
	return p[0]


func _build_audio() -> Control:
	var p: Array = _page()
	var vb: VBoxContainer = p[1]
	for k: String in AUDIO_KEYS:
		_row(vb, "settings.vol_" + k, _slider("audio", k, 0.0, 1.0, 0.01, _pct))
	return p[0]


func _build_controls() -> Control:
	var p: Array = _page()
	var vb: VBoxContainer = p[1]
	vb.add_child(UITheme.label(Data.t("settings.controls_hint"), &"SmallLabel", true))
	_conflict_label = UITheme.label("", &"WarnLabel", true)
	_conflict_label.visible = false
	vb.add_child(_conflict_label)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.add_child(grid)
	for action: String in Settings.REBINDABLE:
		var l := Label.new()
		l.text = Data.t("action." + action)
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_child(l)
		var b := Button.new()
		b.custom_minimum_size = Vector2(220, 0)
		b.text = Settings.binding_label(action)
		b.pressed.connect(_start_capture.bind(action))
		UIUtil.wire_sounds(b)
		grid.add_child(b)
		_bind_buttons[action] = b
	var reset := UITheme.button("settings.reset_bindings", _on_reset_bindings)
	reset.size_flags_horizontal = Control.SIZE_SHRINK_END
	vb.add_child(reset)
	_update_conflicts()
	_section(vb, "settings.section_movement")
	var cur_mk := maxi(MOVE_KEYS.find(str(Settings.get_value("game", "move_keys", "screen"))), 0)
	var mk_labels: Array = []
	for m: String in MOVE_KEYS:
		mk_labels.append(Data.t("settings.move_keys_" + m))
	_row(vb, "settings.move_keys", _options(mk_labels, cur_mk,
		func(i: int) -> void: _apply_setting("game", "move_keys", MOVE_KEYS[i], true)))
	vb.add_child(UITheme.label(Data.t("settings.move_keys_hint"), &"SmallLabel", true))
	_section(vb, "settings.section_driving")
	var cur_dm := maxi(DRIVE_MODES.find(str(Settings.get_value("game", "drive_mode", "screen"))), 0)
	var dm_labels: Array = []
	for m: String in DRIVE_MODES:
		dm_labels.append(Data.t("settings.drive_" + m))
	_row(vb, "settings.drive_mode", _options(dm_labels, cur_dm,
		func(i: int) -> void: _apply_setting("game", "drive_mode", DRIVE_MODES[i], true)))
	vb.add_child(UITheme.label(Data.t("settings.drive_hint"), &"SmallLabel", true))
	_build_pad_section(vb)
	return p[0]


## Controller part of the controls tab: options and the button list.
func _build_pad_section(vb: VBoxContainer) -> void:
	_section(vb, "settings.section_pad")
	vb.add_child(UITheme.label(Data.t("settings.pad_hint"), &"SmallLabel", true))
	_row(vb, "settings.cursor_speed", _slider("gamepad", "cursor_speed", 0.5, 2.0, 0.1, _pct))
	_row(vb, "settings.aim_assist", _toggle("gamepad", "aim_assist"))
	var grid := GridContainer.new()
	grid.columns = 2
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.add_child(grid)
	var rows: Array = [["action.move", "move_up"], ["action.look", "look_up"]]
	for action: String in Settings.PAD_BINDINGS:
		if not (action.begins_with("move_") or action.begins_with("look_")):
			rows.append(["action." + action, action])
	for r: Array in rows:
		var l := Label.new()
		l.text = Data.t(str(r[0]))
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_child(l)
		var v := UITheme.label(Settings.pad_label(str(r[1])), &"DimLabel")
		v.custom_minimum_size = Vector2(220, 0)
		grid.add_child(v)


func _build_game() -> Control:
	var p: Array = _page()
	var vb: VBoxContainer = p[1]
	var lang_labels: Array = []
	for code: String in LANGUAGES:
		lang_labels.append(Data.t("lang." + code))
	var cur_lang := str(Settings.get_value("game", "language", "pt_BR"))
	_row(vb, "settings.language", _options(lang_labels, maxi(LANGUAGES.find(cur_lang), 0), _on_language))
	_row(vb, "settings.tutorial", _toggle("game", "tutorial"))
	_row(vb, "settings.show_hints", _toggle("game", "show_hints"))
	var as_labels: Array = []
	for h: int in AUTOSAVE_HOURS:
		as_labels.append(Data.t("settings.every_hours", [h]))
	var cur_as: int = int(Settings.get_value("game", "autosave_hours", 6))
	_row(vb, "settings.autosave", _options(as_labels, maxi(AUTOSAVE_HOURS.find(cur_as), 0),
		func(i: int) -> void: _apply_setting("game", "autosave_hours", AUTOSAVE_HOURS[i], true)))
	_row(vb, "settings.reduce_motion", _toggle("game", "reduce_motion"))
	_section(vb, "settings.section_access")
	var cb_labels: Array = []
	for m: String in ColorVision.MODES:
		cb_labels.append(Data.t("settings.colorblind_" + m))
	var cur_cb := ColorVision.mode_index(str(Settings.get_value("access", "colorblind", "off")))
	_row(vb, "settings.colorblind", _options(cb_labels, cur_cb,
		func(i: int) -> void: _apply_setting("access", "colorblind", ColorVision.MODES[i], true)))
	vb.add_child(UITheme.label(Data.t("settings.colorblind_hint"), &"SmallLabel", true))
	return p[0]


func _on_language(i: int) -> void:
	var code: String = LANGUAGES[i]
	if code == str(Settings.get_value("game", "language", "")):
		return
	_apply_setting("game", "language", code, true)
	_current_tab = _tabs.current_tab
	# Rebuild after the OptionButton's signal has returned.
	_rebuild_and_focus.call_deferred()


## A quality preset sets the graphics options below it (they stay editable).
func _on_quality(i: int) -> void:
	Settings.apply_quality(QUALITIES[i])
	_current_tab = _tabs.current_tab
	_rebuild_and_focus.call_deferred()


func _rebuild_and_focus() -> void:
	rebuild()
	_focus_first()


# --- Key capture ------------------------------------------------------------------------

func _start_capture(action: String) -> void:
	_cancel_capture()
	_capture_action = action
	_capture_frame = Engine.get_process_frames()
	var b: Button = _bind_buttons.get(action)
	if b:
		b.text = Data.t("settings.press_key")


func _cancel_capture() -> void:
	if _capture_action == "":
		return
	var b: Button = _bind_buttons.get(_capture_action)
	if is_instance_valid(b):
		b.text = Settings.binding_label(_capture_action)
	_capture_action = ""


func _input(event: InputEvent) -> void:
	if _capture_action == "":
		return
	# Ignore the very event that started the capture.
	if Engine.get_process_frames() == _capture_frame:
		return
	# Clicks made up by the controller cursor (A / X) are not bindings;
	# its B button arrives as Esc and cancels below.
	if event is InputEventMouseButton and event.has_meta("pad"):
		return
	if event is InputEventKey:
		var k := event as InputEventKey
		if not k.pressed or k.echo:
			return
		get_viewport().set_input_as_handled()
		# Esc cancels, except when choosing the pause key, which may go back to Esc.
		if (k.keycode == KEY_ESCAPE or k.physical_keycode == KEY_ESCAPE) and _capture_action != "pause":
			UIUtil.sfx(UIUtil.SFX_BACK)
			_cancel_capture()
			return
		_finish_capture(k)
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if not mb.pressed:
			return
		get_viewport().set_input_as_handled()
		_finish_capture(mb)


func _finish_capture(ev: InputEvent) -> void:
	var action := _capture_action
	_capture_action = ""
	Settings.rebind(action, ev)
	UIUtil.sfx(UIUtil.SFX_CONFIRM)
	var b: Button = _bind_buttons.get(action)
	if is_instance_valid(b):
		b.text = Settings.binding_label(action)
		b.grab_focus.call_deferred()
	_update_conflicts()


func _on_reset_bindings() -> void:
	_cancel_capture()
	Settings.reset_bindings()
	for action: String in _bind_buttons.keys():
		var b: Button = _bind_buttons[action]
		b.text = Settings.binding_label(action)
	_update_conflicts()


## Shows which keys are bound to more than one rebindable action.
## Display name of input action [param action] ("Hotbar 3" for hotbar_3).
static func _action_name(action: String) -> String:
	if action.begins_with("hotbar_") and action.trim_prefix("hotbar_").is_valid_int():
		return "%s %s" % [Data.t("action.hotbar"), action.trim_prefix("hotbar_")]
	return Data.t("action." + action)


func _update_conflicts() -> void:
	if not is_instance_valid(_conflict_label):
		return
	var lines: PackedStringArray = []
	for c: Array in Settings.binding_conflicts():
		var names := PackedStringArray()
		for action: String in c[1]:
			names.append(_action_name(action))
		lines.append(Data.t("settings.bind_conflict", [c[0], ", ".join(names)]))
	_conflict_label.text = "\n".join(lines)
	_conflict_label.visible = not lines.is_empty()
