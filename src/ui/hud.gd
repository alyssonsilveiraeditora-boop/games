class_name HUD
extends CanvasLayer
## In-game heads-up display: status (moodle) icons, clock/date/weather,
## utilities, hotbar with equipped weapon and ammo, endurance/health bars,
## message log, timed-action progress, interaction hint, tutorial hints.
## Pure view: reads [GameSession] state every frame.

const LOG_MAX := 7
const LEVEL_COLORS := [Color("d8d4c8"), Color("c9b46a"), Color("c98a4a"), Color("c0553f"), Color("9e2a22")]
const KIND_COLORS := {"info": Color("d8d4c8"), "warn": Color("d0a85a"), "danger": Color("d25a4a"),
	"dim": Color("8e8a7f"), "good": Color("9cb889")}

var game: GameSession
var root: Control
var status_box: VBoxContainer
var clock_label: Label
var date_label: Label
var weather_label: Label
## Shows the level of the building the player is on ("1º andar", "Porão"); hidden on the street.
var level_label: Label
var weather_icon: TextureRect
var util_box: HBoxContainer
var hotbar: HBoxContainer
var hot_slots: Array = []
var weapon_label: Label
var endurance_bar: ProgressBar
var health_bar: ProgressBar
var log_box: VBoxContainer
var action_box: VBoxContainer
var action_label: Label
var action_bar: ProgressBar
var hint_label: Label
var sleep_label: Label
var tutorial_panel: PanelContainer
var tutorial_label: Label
var _status_key := ""
var _hint_t := 0.0
var _tut_steps: Array = []
var _tut_i := 0
var _log_entries: Array = []   # [label, time_left]
var _clock_panel: PanelContainer
## Pinned catalog goal (Survivor.pinned): what is still missing for it.
var goal_panel: PanelContainer
var goal_box: VBoxContainer
var _goal_t := 0.0
## Body with wounds and dressings (bottom-right) and the list beside it.
var body_view: BodyDiagram
var body_lines: VBoxContainer
var _body_t := 0.0
var _body_key := ""


func setup(g: GameSession) -> void:
	game = g
	layer = 5
	root = Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.theme = UITheme.build()
	add_child(root)
	_build_status()
	_build_clock()
	_build_goal()
	_build_bottom()
	_build_log()
	_build_body()
	_build_action()
	_build_misc()


func _panel(alpha: float = 0.72) -> PanelContainer:
	var p := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.03, 0.03, 0.035, alpha)
	sb.border_color = Color("2c2b28")
	sb.set_border_width_all(1)
	sb.set_content_margin_all(6)
	p.add_theme_stylebox_override("panel", sb)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return p


func _build_status() -> void:
	status_box = VBoxContainer.new()
	status_box.position = Vector2(12, 12)
	status_box.add_theme_constant_override("separation", 4)
	root.add_child(status_box)


func _build_clock() -> void:
	var p := _panel()
	_clock_panel = p
	p.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	p.offset_left = -230
	p.offset_right = -12
	p.offset_top = 12
	p.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	root.add_child(p)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 2)
	p.add_child(v)
	var h := HBoxContainer.new()
	v.add_child(h)
	clock_label = Label.new()
	clock_label.add_theme_font_size_override("font_size", 26)
	h.add_child(clock_label)
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(sp)
	weather_icon = TextureRect.new()
	weather_icon.custom_minimum_size = Vector2(24, 24)
	weather_icon.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	h.add_child(weather_icon)
	date_label = Label.new()
	date_label.add_theme_font_size_override("font_size", 13)
	date_label.modulate = Color("a8a499")
	v.add_child(date_label)
	weather_label = Label.new()
	weather_label.add_theme_font_size_override("font_size", 13)
	weather_label.modulate = Color("a8a499")
	v.add_child(weather_label)
	level_label = Label.new()
	level_label.add_theme_font_size_override("font_size", 15)
	level_label.add_theme_color_override("font_color", UITheme.COL_ACCENT_HI)
	level_label.visible = false
	v.add_child(level_label)
	util_box = HBoxContainer.new()
	v.add_child(util_box)


## Small panel under the clock with the pinned recipe and what it still needs.
func _build_goal() -> void:
	goal_panel = _panel()
	goal_panel.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	goal_panel.offset_left = -230
	goal_panel.offset_right = -12
	goal_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	goal_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	goal_panel.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	goal_panel.tooltip_text = Data.t("cat_goal_hint")
	goal_panel.visible = false
	goal_panel.gui_input.connect(_on_goal_input)
	root.add_child(goal_panel)
	goal_box = VBoxContainer.new()
	goal_box.add_theme_constant_override("separation", 1)
	goal_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	goal_panel.add_child(goal_box)


func _goal_def() -> Dictionary:
	var key := game.survivor.pinned
	if key.begins_with("r:"):
		return Data.recipes_by_id.get(key.substr(2), {})
	if key.begins_with("b:"):
		return Data.buildables_by_id.get(key.substr(2), {})
	return {}


func _on_goal_input(e: InputEvent) -> void:
	if not (e is InputEventMouseButton and (e as InputEventMouseButton).pressed):
		return
	var mb := e as InputEventMouseButton
	var key := game.survivor.pinned
	if mb.button_index == MOUSE_BUTTON_RIGHT:
		game.survivor.pinned = ""
		_update_goal()
	elif mb.button_index == MOUSE_BUTTON_LEFT:
		var r := _goal_def()
		var outs: Array = r.get("outputs", [])
		if key.begins_with("b:"):
			game.windows.open_buildable(key.substr(2))
		elif not outs.is_empty():
			game.windows.open_catalog(str((outs[0] as Dictionary).get("id", "")))
	goal_panel.accept_event()


func _goal_line(text: String, ok: bool) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 13)
	l.add_theme_color_override("font_color", UITheme.COL_GOOD if ok else UITheme.COL_ACCENT_HI)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func _update_goal() -> void:
	var r := _goal_def()
	goal_panel.visible = not r.is_empty()
	if r.is_empty():
		return
	goal_panel.offset_top = _clock_panel.get_rect().end.y + 8.0
	for c in goal_box.get_children():
		goal_box.remove_child(c)
		c.queue_free()
	var s := game.survivor
	var title := Label.new()
	title.text = Data.t("cat_goal", [Data.l(r.get("name", r.get("id", "")))])
	title.add_theme_font_size_override("font_size", 14)
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	title.custom_minimum_size = Vector2(200, 0)
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	goal_box.add_child(title)
	var all_ok := true
	for e: Dictionary in r.get("inputs", []):
		var need := int(e.get("count", 1))
		var have := Crafting.have_input(s, e)
		var nm := Data.item_name(str(e["id"])) if e.has("id") else Data.t("tag_" + str(e.get("tag", "")))
		goal_box.add_child(_goal_line("%s  %d/%d" % [nm, mini(have, need), need], have >= need))
		all_ok = all_ok and have >= need
	for t: Variant in r.get("tools", []):
		var ok := s.has_tag(str(t)) or (str(t) == "sharp" and s.has_tag("knife"))
		goal_box.add_child(_goal_line(Data.t("tag_" + str(t)), ok))
		all_ok = all_ok and ok
	if all_ok:
		goal_box.add_child(_goal_line(Data.t("cat_goal_ready"), true))


func _build_bottom() -> void:
	var bottom := VBoxContainer.new()
	bottom.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	bottom.grow_horizontal = Control.GROW_DIRECTION_BOTH
	bottom.grow_vertical = Control.GROW_DIRECTION_BEGIN
	bottom.offset_bottom = -10
	bottom.alignment = BoxContainer.ALIGNMENT_END
	bottom.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(bottom)
	weapon_label = Label.new()
	weapon_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	weapon_label.add_theme_font_size_override("font_size", 13)
	bottom.add_child(weapon_label)
	hotbar = HBoxContainer.new()
	hotbar.add_theme_constant_override("separation", 4)
	hotbar.alignment = BoxContainer.ALIGNMENT_CENTER
	bottom.add_child(hotbar)
	for i in 9:
		var slot := _panel(0.65)
		slot.custom_minimum_size = Vector2(46, 46)
		var stack := Control.new()
		slot.add_child(stack)
		var icon := TextureRect.new()
		icon.set_anchors_preset(Control.PRESET_FULL_RECT)
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		stack.add_child(icon)
		var num := Label.new()
		num.text = str(i + 1)
		num.add_theme_font_size_override("font_size", 11)
		num.modulate = Color("8e8a7f")
		num.position = Vector2(-2, -6)
		stack.add_child(num)
		var cnt := Label.new()
		cnt.add_theme_font_size_override("font_size", 11)
		cnt.position = Vector2(22, 18)
		stack.add_child(cnt)
		hotbar.add_child(slot)
		hot_slots.append([slot, icon, cnt])
	# Bars (bottom-left)
	var bars := VBoxContainer.new()
	bars.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	bars.offset_left = 12
	bars.offset_bottom = -12
	bars.offset_top = -60
	bars.offset_right = 212
	bars.grow_vertical = Control.GROW_DIRECTION_BEGIN
	root.add_child(bars)
	health_bar = _bar(Color("8a2b22"))
	endurance_bar = _bar(Color("8fa37a"))
	bars.add_child(_labeled(Data.t("hud_health"), health_bar))
	bars.add_child(_labeled(Data.t("hud_endurance"), endurance_bar))
	# Relabel after a language change made during the game.
	var labels: Array = [bars.get_child(0).get_child(0), bars.get_child(1).get_child(0)]
	Settings.changed.connect(func(section: String) -> void:
		if section == "game":
			(labels[0] as Label).text = Data.t("hud_health")
			(labels[1] as Label).text = Data.t("hud_endurance"))


func _bar(c: Color) -> ProgressBar:
	var b := ProgressBar.new()
	b.custom_minimum_size = Vector2(140, 8)
	b.show_percentage = false
	b.max_value = 100
	var fg := StyleBoxFlat.new()
	fg.bg_color = c
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.05, 0.05, 0.05, 0.8)
	bg.border_color = Color("2c2b28")
	bg.set_border_width_all(1)
	b.add_theme_stylebox_override("fill", fg)
	b.add_theme_stylebox_override("background", bg)
	b.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return b


## The control for [param action] on the device in use. On a controller,
## actions with no button of their own are in the Back menu.
func _tut_key(action: String) -> String:
	if not Pad.using_pad:
		return Settings.binding_label(action)
	var l := Settings.pad_label(action)
	return l if l != "" else Data.t("pad.j4")


func _labeled(text: String, c: Control) -> HBoxContainer:
	var h := HBoxContainer.new()
	var l := Label.new()
	l.text = text
	l.custom_minimum_size = Vector2(80, 0)
	l.add_theme_font_size_override("font_size", 12)
	l.modulate = Color("a8a499")
	h.add_child(l)
	c.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(c)
	return h


func _build_log() -> void:
	log_box = VBoxContainer.new()
	log_box.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	log_box.offset_left = 12
	log_box.offset_bottom = -76
	log_box.offset_top = -260
	log_box.offset_right = 520
	log_box.alignment = BoxContainer.ALIGNMENT_END
	log_box.grow_vertical = Control.GROW_DIRECTION_BEGIN
	log_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(log_box)


## Bottom-right: the body diagram, with one line per wounded part to its left.
func _build_body() -> void:
	var box := HBoxContainer.new()
	box.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	box.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	box.grow_vertical = Control.GROW_DIRECTION_BEGIN
	box.offset_right = -12
	box.offset_bottom = -10
	box.alignment = BoxContainer.ALIGNMENT_END
	box.add_theme_constant_override("separation", 8)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var panel := _panel(0.62)
	panel.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	panel.offset_right = -8
	panel.offset_bottom = -8
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(panel)
	panel.add_child(box)
	body_lines = VBoxContainer.new()
	body_lines.alignment = BoxContainer.ALIGNMENT_END
	body_lines.size_flags_vertical = Control.SIZE_SHRINK_END
	body_lines.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(body_lines)
	body_view = BodyDiagram.new()
	body_view.custom_minimum_size = BodyDiagram.BOX * float(Data.bal("hud.body_scale", 0.8))
	body_view.tooltip_text = " "
	body_view.part_clicked.connect(func(part: String) -> void:
		game.windows.show_health_part(part))
	box.add_child(body_view)


## Rebuilds the wound list beside the body when the wounds change.
func _update_body(s: Survivor) -> void:
	body_view.body = s.body
	var lines: PackedStringArray = []
	for part: String in BodyHealth.PARTS:
		var ws: Array = s.body.wounds.get(part, [])
		if not ws.is_empty():
			lines.append(BodyDiagram.part_line(part, ws))
	var key := "|".join(lines)
	if key == _body_key:
		return
	_body_key = key
	for c in body_lines.get_children():
		body_lines.remove_child(c)
		c.queue_free()
	var max_lines := int(Data.bal("hud.body_lines", 6))
	for i in mini(lines.size(), max_lines):
		var l := Label.new()
		l.text = lines[i]
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		l.add_theme_font_size_override("font_size", 12)
		l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.8))
		l.add_theme_constant_override("shadow_offset_x", 1)
		l.add_theme_constant_override("shadow_offset_y", 1)
		l.modulate = Color("e0d8c8")
		body_lines.add_child(l)
	if lines.size() > max_lines:
		var more := Label.new()
		more.text = Data.t("hud_body_more", [lines.size() - max_lines])
		more.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		more.add_theme_font_size_override("font_size", 11)
		more.modulate = Color("a8a499")
		body_lines.add_child(more)


func _build_action() -> void:
	action_box = VBoxContainer.new()
	action_box.set_anchors_preset(Control.PRESET_CENTER)
	action_box.offset_top = 70
	action_box.offset_left = -110
	action_box.offset_right = 110
	action_box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	action_box.visible = false
	root.add_child(action_box)
	action_label = Label.new()
	action_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	action_label.add_theme_font_size_override("font_size", 13)
	action_box.add_child(action_label)
	action_bar = _bar(Color("c9c4b4"))
	action_bar.custom_minimum_size = Vector2(220, 6)
	action_box.add_child(action_bar)


func _build_misc() -> void:
	hint_label = Label.new()
	hint_label.set_anchors_preset(Control.PRESET_CENTER)
	hint_label.offset_top = 40
	hint_label.offset_left = -200
	hint_label.offset_right = 200
	hint_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint_label.add_theme_font_size_override("font_size", 13)
	hint_label.modulate = Color(0.85, 0.83, 0.78, 0.85)
	root.add_child(hint_label)
	sleep_label = Label.new()
	sleep_label.set_anchors_preset(Control.PRESET_CENTER)
	sleep_label.offset_left = -200
	sleep_label.offset_right = 200
	sleep_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sleep_label.add_theme_font_size_override("font_size", 22)
	sleep_label.visible = false
	root.add_child(sleep_label)
	tutorial_panel = _panel(0.85)
	tutorial_panel.set_anchors_preset(Control.PRESET_CENTER_TOP)
	tutorial_panel.offset_top = 14
	tutorial_panel.offset_left = -260
	tutorial_panel.offset_right = 260
	tutorial_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	tutorial_panel.visible = false
	root.add_child(tutorial_panel)
	tutorial_label = Label.new()
	tutorial_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tutorial_label.custom_minimum_size = Vector2(500, 0)
	tutorial_label.add_theme_font_size_override("font_size", 14)
	tutorial_panel.add_child(tutorial_label)


# --- Updates ---------------------------------------------------------------

func update_hud(delta: float) -> void:
	var s := game.survivor
	_update_status(s)
	var c := game.clock
	clock_label.text = c.time_string()
	var d: Array = c.date()
	date_label.text = Data.t("hud_date", [int(d[2]), Data.t("month_%d" % int(d[1])), c.days_survived_int() + 1, Data.t("season_" + c.season())])
	var temp := game.weather.temperature(c)
	weather_label.text = "%s  %d°C" % [Data.t("weather_" + game.weather.kind), int(round(temp))]
	var lv := game.player_level()
	level_label.visible = lv != 0
	if lv != 0:
		level_label.text = Levels.level_name(lv)
	weather_icon.texture = Data.status_icon(game.weather.icon() if c.daylight() > 0.3 or game.weather.kind != "clear" else "moon")
	_update_utils()
	_update_hotbar(s)
	_goal_t -= delta
	if _goal_t <= 0.0:
		_goal_t = 0.25
		_update_goal()
	health_bar.value = s.body.health
	_body_t -= delta
	if _body_t <= 0.0:
		_body_t = 0.25
		_update_body(s)
	endurance_bar.value = s.survival.endurance
	_update_log(delta)
	var prog := game.player.action_progress()
	action_box.visible = prog >= 0.0
	if prog >= 0.0:
		action_label.text = str(game.player.action.get("label", ""))
		action_bar.value = prog * 100.0
	_hint_t -= delta
	if _hint_t <= 0.0:
		_hint_t = 0.2
		_update_hint()
	if sleep_label.visible:
		sleep_label.text = Data.t("hud_sleeping", [c.time_string()])
	_update_tutorial()


func _update_status(s: Survivor) -> void:
	var st: Array = s.survival.statuses(s.body)
	if s.encumbrance() > 1.0:
		st.append(["encumbered", clampi(int((s.encumbrance() - 1.0) * 4.0) + 1, 1, 4)])
	if s.body.wound_count() > 0:
		st.append(["injured", clampi(s.body.wound_count(), 1, 4)])
	var key := str(st)
	if key == _status_key:
		return
	_status_key = key
	for ch in status_box.get_children():
		ch.queue_free()
	for e in st:
		var id := str(e[0])
		var lvl := int(e[1])
		var row := HBoxContainer.new()
		row.mouse_filter = Control.MOUSE_FILTER_PASS
		var p := _panel(0.6)
		p.mouse_filter = Control.MOUSE_FILTER_STOP
		p.tooltip_text = Data.t("status_" + id) + "\n" + Data.t("status_" + id + "_desc")
		var icon := TextureRect.new()
		icon.custom_minimum_size = Vector2(24, 24)
		icon.texture = Data.status_icon(id)
		icon.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		icon.modulate = LEVEL_COLORS[clampi(lvl, 0, 4)]
		p.add_child(icon)
		row.add_child(p)
		if icon.texture == null:
			var l := Label.new()
			l.text = Data.t("status_" + id)
			l.add_theme_font_size_override("font_size", 11)
			l.modulate = LEVEL_COLORS[clampi(lvl, 0, 4)]
			p.remove_child(icon)
			p.add_child(l)
		status_box.add_child(row)


func _update_utils() -> void:
	if util_box.get_child_count() == 0:
		for id in ["power", "water"]:
			var t := TextureRect.new()
			t.custom_minimum_size = Vector2(20, 20)
			t.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
			t.name = id
			util_box.add_child(t)
	var pw: TextureRect = util_box.get_child(0)
	var wt: TextureRect = util_box.get_child(1)
	pw.texture = Data.status_icon("power_on" if game.power_on else "power_off")
	wt.texture = Data.status_icon("water_on" if game.water_on else "water_off")
	pw.modulate = Color("d8d4c8") if game.power_on else Color("8a2b22")
	wt.modulate = Color("d8d4c8") if game.water_on else Color("8a2b22")
	pw.tooltip_text = Data.t("hud_power_on" if game.power_on else "hud_power_off")
	wt.tooltip_text = Data.t("hud_water_on" if game.water_on else "hud_water_off")


func _update_hotbar(s: Survivor) -> void:
	for i in 9:
		var id := str(s.hotbar[i]) if i < s.hotbar.size() else ""
		var e: Array = hot_slots[i]
		var icon: TextureRect = e[1]
		var cnt: Label = e[2]
		icon.texture = Data.item_icon(id) if id != "" else null
		var n := s.count_item(id) if id != "" else 0
		var eq: Dictionary = s.equip["primary"]
		if id != "" and not eq.is_empty() and str(eq["id"]) == id:
			n += 1
			(e[0] as PanelContainer).modulate = Color(1.15, 1.05, 0.95)
		else:
			(e[0] as PanelContainer).modulate = Color(1, 1, 1)
		cnt.text = str(n) if n > 1 else ""
		icon.modulate.a = 1.0 if n > 0 or id == "" else 0.35
	var w: Dictionary = s.equip["primary"]
	if w.is_empty():
		weapon_label.text = Data.t("hud_bare_hands")
	else:
		var t := Data.item_name(str(w["id"]))
		var def := Data.item(str(w["id"]))
		if def.has("firearm"):
			t += "  %d/%d  (+%d)" % [int(w.get("ammo", 0)), int(def["firearm"].get("mag", 0)), s.count_item(str(def["firearm"].get("ammo", "")))]
		if w.has("c") and (def.has("melee") or def.has("firearm")):
			t += "  ·  %d%%" % int(float(w["c"]) * 100.0)
		weapon_label.text = t


## Adds a line to the message log.
func log_message(text: String, kind: String) -> void:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 14)
	l.add_theme_color_override("font_color", KIND_COLORS.get(kind, KIND_COLORS["info"]))
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.9))
	l.add_theme_constant_override("shadow_offset_x", 1)
	l.add_theme_constant_override("shadow_offset_y", 1)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	log_box.add_child(l)
	_log_entries.append([l, 9.0])
	while _log_entries.size() > LOG_MAX:
		var old: Array = _log_entries.pop_front()
		(old[0] as Node).queue_free()
	if kind == "danger":
		Audio.play_ui("notify", -12.0)


func _update_log(delta: float) -> void:
	var keep: Array = []
	for e in _log_entries:
		e[1] = float(e[1]) - delta
		var l: Label = e[0]
		if float(e[1]) <= 0.0:
			l.queue_free()
			continue
		l.modulate.a = clampf(float(e[1]) / 2.0, 0.0, 1.0)
		keep.append(e)
	_log_entries = keep


func refresh_action() -> void:
	action_box.visible = game.player.action_progress() >= 0.0


func set_sleeping(on: bool) -> void:
	sleep_label.visible = on


func _update_hint() -> void:
	var story_screen := game.story_ui != null and (game.story_ui.has_overlay() or (game.story != null and game.story.is_frozen()))
	if game.player.state != "normal" or game.windows.blocks_input() or story_screen:
		hint_label.text = ""
		game.renderer.highlight_target({})
		return
	var mouse := game.pointer_world("use")
	var focus := mouse if mouse.distance_to(game.player.world_pos) < 3.0 else game.player.world_pos + game.player.facing
	var opts: Array = []
	var target := {}
	for t: Dictionary in game.interactions.targets(focus):
		opts = game.interactions.options_for(t)
		if not opts.is_empty():
			target = t
			break
	# The object the key would use lights up, so the hint below the player
	# reads as "this one" (a trash can behind a bench, a door by a window).
	game.renderer.highlight_target(target)
	if opts.is_empty():
		hint_label.text = ""
		return
	var key := Settings.pad_label("interact") if Pad.using_pad else Settings.binding_label("interact")
	hint_label.text = "[%s] %s" % [key, str(opts[0]["label"])] + ("  …" if opts.size() > 1 else "")


# --- Tutorial --------------------------------------------------------------

func show_tutorial() -> void:
	_tut_steps = ["tut_move", "tut_interact", "tut_inventory", "tut_combat", "tut_needs", "tut_stealth", "tut_build", "tut_end"]
	_tut_i = 0
	tutorial_panel.visible = true
	_tut_timer = 0.0


var _tut_timer := 0.0


func _update_tutorial() -> void:
	if not tutorial_panel.visible:
		return
	_tut_timer += get_process_delta_time()
	if _tut_i >= _tut_steps.size():
		tutorial_panel.visible = false
		Settings.set_value("game", "tutorial", false)
		return
	var move := Data.t("pad.a0") if Pad.using_pad else Settings.binding_label("move_up") + Settings.binding_label("move_left") + Settings.binding_label("move_down") + Settings.binding_label("move_right")
	tutorial_label.text = Data.t(str(_tut_steps[_tut_i]), [move,
		_tut_key("interact"), _tut_key("inventory"), _tut_key("push"), _tut_key("health"), _tut_key("sneak"), _tut_key("build")])
	if _tut_timer > 11.0:
		_tut_timer = 0.0
		_tut_i += 1
