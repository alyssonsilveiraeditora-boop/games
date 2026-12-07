class_name AchievementsPanel
extends OverlayPanel
## Achievements overlay: every entry of Data.achievements with its locked /
## unlocked state from [code]Platform.is_unlocked[/code]. State is shown by
## text and opacity, never by colour alone. Entries flagged
## [code]"hidden": true[/code] show "???" until unlocked.

## Opacity of locked entries.
const LOCKED_ALPHA := 0.55


func _ready() -> void:
	title_key = "ach.title"
	super._ready()


func _build_content() -> void:
	UIUtil.clear_children(body)
	var list: Array = Data.achievements
	var unlocked := 0
	for a: Variant in list:
		if a is Dictionary and Platform.is_unlocked(str((a as Dictionary).get("id", ""))):
			unlocked += 1
	body.add_child(UITheme.label(Data.t("ach.progress", [unlocked, list.size()]), &"DimLabel"))
	var sc := ScrollContainer.new()
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.follow_focus = true
	body.add_child(sc)
	var m := MarginContainer.new()
	m.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	m.add_theme_constant_override(&"margin_right", 14)
	sc.add_child(m)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override(&"separation", 6)
	m.add_child(vb)
	if list.is_empty():
		var empty := UITheme.label(Data.t("ach.empty"), &"DimLabel", true)
		empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		vb.add_child(empty)
		return
	for a: Variant in list:
		if a is Dictionary:
			vb.add_child(_entry(a as Dictionary))


func _entry(a: Dictionary) -> Control:
	var is_open := Platform.is_unlocked(str(a.get("id", "")))
	var hidden := bool(a.get("hidden", false)) and not is_open
	var card := PanelContainer.new()
	card.theme_type_variation = &"Card"
	# Focusable so the list can be walked (and scrolled) with keyboard/gamepad.
	card.focus_mode = Control.FOCUS_ALL
	card.focus_entered.connect(func() -> void: card.theme_type_variation = &"CardHover")
	card.focus_exited.connect(func() -> void: card.theme_type_variation = &"Card")
	card.modulate.a = 1.0 if is_open else LOCKED_ALPHA
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override(&"separation", 14)
	card.add_child(hb)
	var mark := PanelContainer.new()
	mark.custom_minimum_size = Vector2(14, 14)
	mark.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var sb := StyleBoxFlat.new()
	sb.bg_color = UITheme.COL_ACCENT if is_open else Color(0, 0, 0, 0)
	sb.border_color = UITheme.COL_ACCENT_HI if is_open else UITheme.COL_BORDER_HI
	sb.set_border_width_all(1)
	mark.add_theme_stylebox_override(&"panel", sb)
	hb.add_child(mark)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override(&"separation", 2)
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hb.add_child(vb)
	var title := Label.new()
	title.text = "???" if hidden else Data.l(a.get("name", a.get("id", "")))
	vb.add_child(title)
	var desc := UITheme.label(Data.t("ach.hidden_desc") if hidden else Data.l(a.get("desc", "")), &"DimLabel", true)
	vb.add_child(desc)
	var state := Label.new()
	state.text = Data.t("ach.unlocked" if is_open else "ach.locked")
	state.theme_type_variation = &"SmallLabel"
	state.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hb.add_child(state)
	card.accessibility_name = title.text + " — " + state.text
	return card
