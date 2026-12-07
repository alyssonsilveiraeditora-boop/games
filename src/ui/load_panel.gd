class_name LoadPanel
extends OverlayPanel
## Load-game overlay: one row per save slot (character name, days survived,
## mode, date) with Load and Delete. Delete asks for confirmation first.
## Loading hands the slot to [code]Router.continue_game[/code].

## Emitted right before the game scene is requested for [param slot].
signal load_requested(slot: String)

var _list: VBoxContainer
var _first_focus: Control


func _ready() -> void:
	title_key = "load.title"
	super._ready()


func _build_content() -> void:
	UIUtil.clear_children(body)
	var sc := ScrollContainer.new()
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.follow_focus = true
	body.add_child(sc)
	var m := MarginContainer.new()
	m.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	m.add_theme_constant_override(&"margin_right", 14)
	sc.add_child(m)
	_list = VBoxContainer.new()
	_list.add_theme_constant_override(&"separation", 8)
	m.add_child(_list)
	_fill()


func _fill() -> void:
	UIUtil.clear_children(_list)
	_first_focus = null
	var slots: Array = SaveManager.list_slots()
	if slots.is_empty():
		var empty := UITheme.label(Data.t("load.empty"), &"DimLabel", true)
		empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_list.add_child(empty)
		return
	for meta: Variant in slots:
		if meta is Dictionary:
			_list.add_child(_slot_row(meta as Dictionary))


func _slot_row(meta: Dictionary) -> Control:
	var slot := str(meta.get("slot", ""))
	var card := PanelContainer.new()
	card.theme_type_variation = &"Card"
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override(&"separation", 16)
	card.add_child(hb)
	var info := VBoxContainer.new()
	info.add_theme_constant_override(&"separation", 2)
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hb.add_child(info)
	var name_text := str(meta.get("name", ""))
	if name_text == "":
		name_text = slot
	var title := Label.new()
	title.text = name_text
	title.theme_type_variation = &"HeaderLabel"
	title.add_theme_font_size_override(&"font_size", UITheme.FONT_BASE + 2)
	info.add_child(title)
	var parts: PackedStringArray = []
	if meta.has("days"):
		parts.append(Data.t("load.survived", [UIUtil.fmt_days(int(float(meta.get("days", 0))))]))
	if str(meta.get("profession", "")) != "":
		parts.append(UIUtil.profession_name(str(meta.get("profession", ""))))
	parts.append(UIUtil.mode_name(str(meta.get("mode", ""))))
	info.add_child(UITheme.label("  ·  ".join(parts), &"DimLabel"))
	var date_line := UIUtil.fmt_date(float(meta.get("timestamp", 0)))
	var gv := str(meta.get("game_version", ""))
	var cur_v := str(ProjectSettings.get_setting("application/config/version", ""))
	if gv != "" and gv != cur_v:
		date_line += "  ·  " + Data.t("load.other_version", [gv])
	info.add_child(UITheme.label(date_line, &"SmallLabel"))

	var load_btn := UITheme.button("load.load", _on_load.bind(slot), UIUtil.SFX_CONFIRM)
	load_btn.custom_minimum_size = Vector2(120, 0)
	load_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hb.add_child(load_btn)
	var del_btn := UITheme.button("load.delete", _on_delete.bind(slot, name_text))
	del_btn.custom_minimum_size = Vector2(110, 0)
	del_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hb.add_child(del_btn)
	if _first_focus == null:
		_first_focus = load_btn
	return card


func _focus_first() -> void:
	if is_instance_valid(_first_focus):
		_first_focus.grab_focus()
	else:
		super._focus_first()


func _on_load(slot: String) -> void:
	load_requested.emit(slot)
	Router.continue_game(slot)


func _on_delete(slot: String, display_name: String) -> void:
	var c := ConfirmOverlay.ask(self, Data.t("load.delete_confirm", [display_name]),
		"load.delete", "common.cancel", frame)
	c.confirmed.connect(func() -> void:
		SaveManager.delete_slot(slot)
		_fill()
		_focus_first())
	c.cancelled.connect(_focus_first)
