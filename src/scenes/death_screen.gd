extends Control
## Death screen: reads Router.last_run and shows "YOU DIED", time survived,
## cause of death, a stats grid, top skills and a personal-record banner.
## Sections fade in slowly; any key or click (outside the buttons) skips the
## fade, and reduced motion shows everything at once. Works with an empty
## last_run (placeholders).
##
## Dev/test hooks: --ui-sample (fills a sample run when last_run is empty), --shot=<png>.

## Fade timings (seconds): title, then details, then buttons.
const FADE_TITLE := 1.6
const FADE_DETAILS := 1.2
const FADE_BUTTONS := 0.6
## Number of skills listed.
const TOP_SKILLS := 4
const PLACEHOLDER := "—"

var _run: Dictionary = {}
var _title_box: VBoxContainer
var _details: VBoxContainer
var _buttons: HBoxContainer
var _tween: Tween
var _first: Button


func _ready() -> void:
	theme = UITheme.build()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_run = Router.last_run
	if _run.is_empty() and UIUtil.cmd_arg("ui-sample") != "":
		_run = _sample_run()
	var bg := ColorRect.new()
	bg.color = Color(0.03, 0.012, 0.01)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var backdrop := MenuBackdrop.new()
	backdrop.dim = 0.78
	backdrop.left_shade = false
	add_child(backdrop)
	_build()
	Audio.stop_all_ambient()
	Audio.stop_all_loops()
	Audio.play_music("")
	_start_fade()
	UIUtil.maybe_screenshot(self)


func _build() -> void:
	var sc := ScrollContainer.new()
	sc.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.follow_focus = true
	add_child(sc)
	var center := CenterContainer.new()
	center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.add_child(center)
	var col := VBoxContainer.new()
	col.custom_minimum_size = Vector2(720, 0)
	col.add_theme_constant_override(&"separation", 16)
	center.add_child(col)

	_title_box = VBoxContainer.new()
	_title_box.add_theme_constant_override(&"separation", 6)
	col.add_child(_title_box)
	var title := Label.new()
	title.theme_type_variation = &"TitleLabel"
	title.add_theme_color_override(&"font_color", UITheme.COL_ACCENT_HI)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.text = Data.t("death.title")
	_title_box.add_child(title)
	var who := _who_line()
	if who != "":
		var w := UITheme.label(who, &"DimLabel")
		w.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_title_box.add_child(w)
	var survived := Label.new()
	survived.theme_type_variation = &"HeaderLabel"
	survived.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	survived.text = _survived_text()
	_title_box.add_child(survived)

	_details = VBoxContainer.new()
	_details.add_theme_constant_override(&"separation", 14)
	col.add_child(_details)
	var cause := UITheme.label(Data.t("death.cause", [_cause_text()]), &"", true)
	cause.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_details.add_child(cause)
	if bool(_run.get("new_best", false)):
		_details.add_child(_record_banner())
	_details.add_child(_stats_panel())

	_buttons = HBoxContainer.new()
	_buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	_buttons.add_theme_constant_override(&"separation", 18)
	col.add_child(_buttons)
	_first = UITheme.button("death.new_game", func() -> void: Router.go("new_game"), UIUtil.SFX_CONFIRM)
	_first.custom_minimum_size = Vector2(200, 0)
	_buttons.add_child(_first)
	var menu := UITheme.button("death.main_menu", func() -> void: Router.go("menu"), UIUtil.SFX_BACK)
	menu.custom_minimum_size = Vector2(200, 0)
	_buttons.add_child(menu)


func _who_line() -> String:
	var parts: PackedStringArray = []
	var n := str(_run.get("name", ""))
	if n != "":
		parts.append(n)
	var p := str(_run.get("profession", ""))
	if p != "":
		parts.append(UIUtil.profession_name(p))
	var d := str(_run.get("date_string", ""))
	if d != "":
		parts.append(d)
	return "  ·  ".join(parts)


## "Survived N days and H hours". Uses the fractional "days" when present
## (days survived), else the "hours" field.
func _survived_text() -> String:
	if not _run.has("days") and not _run.has("hours"):
		return Data.t("death.survived", [PLACEHOLDER, PLACEHOLDER])
	var total_h := 0
	if _run.has("days"):
		total_h = int(floor(float(_run.get("days", 0.0)) * 24.0 + 0.001))
	else:
		total_h = int(_run.get("hours", 0))
	@warning_ignore("integer_division")
	var days := total_h / 24
	var hours := total_h % 24
	return Data.t("death.survived", [UIUtil.fmt_days(days), UIUtil.fmt_hours(hours)])


func _cause_text() -> String:
	var c := str(_run.get("cause", ""))
	if c == "":
		return PLACEHOLDER
	var key := "cause_" + c
	var txt := Data.t(key)
	return Data.t("cause_unknown") if txt == key else txt


func _record_banner() -> Control:
	var p := PanelContainer.new()
	p.theme_type_variation = &"Banner"
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override(&"separation", 2)
	p.add_child(vb)
	var h := Label.new()
	h.theme_type_variation = &"HeaderLabel"
	h.uppercase = true
	h.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	h.text = Data.t("death.new_record")
	vb.add_child(h)
	var s := UITheme.label(Data.t("death.best", [UIUtil.fmt_num(float(_run.get("best_days", _run.get("days", 0.0))), 1),
		int(_run.get("best_kills", _run.get("kills", 0)))]), &"DimLabel")
	s.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(s)
	return p


func _stat_value(key: String, fmt: Callable) -> String:
	if not _run.has(key):
		return PLACEHOLDER
	return str(fmt.call(_run[key]))


func _stats_panel() -> Control:
	var panel := PanelContainer.new()
	var vb := VBoxContainer.new()
	panel.add_child(vb)
	var grid := GridContainer.new()
	grid.columns = 4
	grid.add_theme_constant_override(&"h_separation", 24)
	vb.add_child(grid)
	var as_int := func(v: Variant) -> String: return str(int(v))
	var stats: Array = [
		["death.kills", _stat_value("kills", as_int)],
		["death.distance", _stat_value("distance_km", func(v: Variant) -> String: return Data.t("unit.km", [UIUtil.fmt_num(float(v), 1)]))],
		["death.built", _stat_value("built", as_int)],
		["death.crafted", _stat_value("crafted", as_int)],
		["death.memories", _stat_value("memories", as_int)],
		["death.mode", UIUtil.mode_name(str(_run.get("mode", ""))) if _run.has("mode") else PLACEHOLDER],
	]
	for s: Array in stats:
		var l := Label.new()
		l.text = Data.t(str(s[0]))
		l.theme_type_variation = &"DimLabel"
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_child(l)
		var v := Label.new()
		v.text = str(s[1])
		v.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		grid.add_child(v)
	vb.add_child(UITheme.rule())
	var sk := Label.new()
	sk.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sk.text = Data.t("death.top_skills", [_top_skills_text()])
	vb.add_child(sk)
	return panel


func _top_skills_text() -> String:
	var skills: Variant = _run.get("skills", {})
	if not skills is Dictionary or (skills as Dictionary).is_empty():
		return PLACEHOLDER
	var d: Dictionary = skills
	var pairs: Array = []
	for k: Variant in d.keys():
		var lvl := int(d[k])
		if lvl > 0:
			pairs.append([str(k), lvl])
	if pairs.is_empty():
		return Data.t("death.no_skills")
	pairs.sort_custom(func(a: Array, b: Array) -> bool: return int(a[1]) > int(b[1]))
	var parts: PackedStringArray = []
	for i in mini(TOP_SKILLS, pairs.size()):
		var pr: Array = pairs[i]
		parts.append("%s %d" % [UIUtil.skill_name(str(pr[0])), int(pr[1])])
	return "  ·  ".join(parts)


# --- Fade ------------------------------------------------------------------------------------

func _start_fade() -> void:
	if UIUtil.reduce_motion():
		_first.grab_focus.call_deferred()
		return
	for c: CanvasItem in [_title_box, _details, _buttons]:
		c.modulate.a = 0.0
	_tween = create_tween()
	_tween.tween_property(_title_box, "modulate:a", 1.0, FADE_TITLE)
	_tween.tween_property(_details, "modulate:a", 1.0, FADE_DETAILS)
	_tween.tween_property(_buttons, "modulate:a", 1.0, FADE_BUTTONS)
	_tween.tween_callback(func() -> void: _first.grab_focus())


func _skip_fade() -> void:
	if _tween and _tween.is_running():
		_tween.kill()
		for c: CanvasItem in [_title_box, _details, _buttons]:
			c.modulate.a = 1.0
		_first.grab_focus()


func _unhandled_input(event: InputEvent) -> void:
	if UIUtil.is_back_event(event):
		get_viewport().set_input_as_handled()
		if _tween and _tween.is_running():
			_skip_fade()
			return
		UIUtil.sfx(UIUtil.SFX_BACK)
		Router.go("menu")
		return
	var pressed := (event is InputEventKey and (event as InputEventKey).pressed) \
		or (event is InputEventMouseButton and (event as InputEventMouseButton).pressed)
	if pressed and _tween and _tween.is_running():
		get_viewport().set_input_as_handled()
		_skip_fade()


func _sample_run() -> Dictionary:
	return {"name": "Mariana Souza", "profession": "doctor", "mode": "survivor", "days": 12.21,
		"hours": 5, "kills": 214, "distance_km": 38.42,
		"skills": {"medicine": 5, "melee": 3, "carpentry": 2, "stealth": 1, "cooking": 0},
		"built": 17, "crafted": 42, "memories": 6, "cause": "zombie_infection", "new_best": true,
		"best_days": 12.21, "best_kills": 214, "date_string": "26/03/2004"}
