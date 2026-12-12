extends Control
## Main menu: title art backdrop with drifting fog, title + subtitle, the
## menu column (Continue / New Game / Load / Settings / Achievements /
## Credits / Quit), best-record line and version label. Settings, Load and
## Achievements open as overlays on top of the menu.
##
## Dev/test hooks (user args after "--"): --ui-open=settings|load|achievements|pause,
## --ui-tab=<n> (settings tab), --shot=<png> (see [method UIUtil.maybe_screenshot]).

## Music id from assets/audio/audio.json.
const MUSIC_ID := "menu_theme"
## Hero title size (the logotype is larger than ordinary screen titles).
const HERO_TITLE_SIZE := 72

var _backdrop: MenuBackdrop
var _content: Control
var _overlay_layer: Control
var _overlay: Control
var _first_focus: Button
var _quit_button: Button
var _built_locale := ""


func _ready() -> void:
	theme = UITheme.build()
	if get_tree().root.theme == null:
		get_tree().root.theme = theme
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_backdrop = MenuBackdrop.new()
	add_child(_backdrop)
	_overlay_layer = Control.new()
	_overlay_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_overlay_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_overlay_layer)
	_build()
	Settings.changed.connect(_on_settings_changed)
	Audio.play_music(MUSIC_ID)
	_apply_test_hooks()
	UIUtil.maybe_screenshot(self)


func _build() -> void:
	if is_instance_valid(_content):
		remove_child(_content)
		_content.queue_free()
	_built_locale = Data.locale
	_content = Control.new()
	_content.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_content)
	move_child(_content, _overlay_layer.get_index())
	_content.visible = not is_instance_valid(_overlay)

	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for side: String in ["margin_left", "margin_right"]:
		margin.add_theme_constant_override(side, 72)
	for side: String in ["margin_top", "margin_bottom"]:
		margin.add_theme_constant_override(side, 48)
	_content.add_child(margin)
	var col := VBoxContainer.new()
	col.add_theme_constant_override(&"separation", 0)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_child(col)

	var title := Label.new()
	title.theme_type_variation = &"TitleLabel"
	title.add_theme_font_size_override(&"font_size", HERO_TITLE_SIZE)
	title.text = Data.t("game.title")
	col.add_child(title)
	var sub := Label.new()
	sub.theme_type_variation = &"AccentLabel"
	sub.add_theme_font_size_override(&"font_size", UITheme.FONT_HEADER)
	sub.text = Data.t("game.subtitle")
	col.add_child(sub)
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 44)
	col.add_child(gap)

	var menu := VBoxContainer.new()
	menu.add_theme_constant_override(&"separation", 4)
	menu.custom_minimum_size = Vector2(340, 0)
	menu.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	col.add_child(menu)
	_first_focus = null
	var slots: Array = SaveManager.list_slots()
	if not slots.is_empty():
		var newest: Dictionary = slots[0]
		var cont := _entry(menu, "menu.continue", _on_continue.bind(str(newest.get("slot", ""))))
		_first_focus = cont
		var info := UITheme.label(_slot_summary(newest), &"SmallLabel")
		var info_margin := MarginContainer.new()
		info_margin.add_theme_constant_override(&"margin_left", 21)
		info_margin.add_theme_constant_override(&"margin_bottom", 6)
		info_margin.add_child(info)
		menu.add_child(info_margin)
	var new_btn := _entry(menu, "menu.new_game", func() -> void: Router.go("new_game"))
	if _first_focus == null:
		_first_focus = new_btn
	_entry(menu, "menu.story", _open_story)
	var load_btn := _entry(menu, "menu.load_game", _open_load)
	load_btn.disabled = slots.is_empty()
	_entry(menu, "menu.settings", _open_settings)
	_entry(menu, "menu.achievements", _open_achievements)
	_entry(menu, "menu.credits", func() -> void: Router.go("credits"))
	_quit_button = _entry(menu, "menu.quit", func() -> void: get_tree().quit())

	var filler := Control.new()
	filler.size_flags_vertical = Control.SIZE_EXPAND_FILL
	filler.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(filler)

	var bottom := HBoxContainer.new()
	bottom.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(bottom)
	var record := UITheme.label(_record_text(), &"DimLabel")
	record.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bottom.add_child(record)
	var version := UITheme.label(Data.t("menu.version", [str(ProjectSettings.get_setting("application/config/version", "0"))]), &"SmallLabel")
	version.size_flags_vertical = Control.SIZE_SHRINK_END
	bottom.add_child(version)

	if not is_instance_valid(_overlay):
		_first_focus.grab_focus.call_deferred()


func _entry(parent: Container, key: String, cb: Callable) -> Button:
	var b := UITheme.button(key, cb)
	b.theme_type_variation = &"MenuEntry"
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.text = b.text.to_upper()
	parent.add_child(b)
	return b


func _slot_summary(meta: Dictionary) -> String:
	var parts: PackedStringArray = []
	var n := str(meta.get("name", ""))
	if n != "":
		parts.append(n)
	if meta.has("days"):
		parts.append(UIUtil.fmt_days(int(float(meta.get("days", 0)))))
	parts.append(UIUtil.mode_name(str(meta.get("mode", ""))))
	return "  ·  ".join(parts)


func _record_text() -> String:
	var rec: Dictionary = SaveManager.load_records()
	var best_days: float = float(rec.get("best_days", 0.0))
	if best_days <= 0.0:
		return Data.t("menu.no_record")
	return Data.t("menu.record", [UIUtil.fmt_num(best_days, 1), int(rec.get("best_kills", 0))])


func _on_continue(slot: String) -> void:
	if slot != "":
		Router.continue_game(slot)


# --- Overlays ---------------------------------------------------------------------------

func _open_overlay(p: Control) -> void:
	if is_instance_valid(_overlay):
		_overlay.queue_free()
	_overlay = p
	_content.visible = false
	if p.has_signal(&"closed"):
		p.connect(&"closed", _on_overlay_closed)
	_overlay_layer.add_child(p)


func _on_overlay_closed() -> void:
	_overlay = null
	# Rebuild: the language, saves or records may have changed meanwhile.
	_build()


func _open_settings() -> void:
	_open_overlay(SettingsPanel.new())


func _open_story() -> void:
	_open_overlay(StoryPanel.new())


func _open_load() -> void:
	_open_overlay(LoadPanel.new())


func _open_achievements() -> void:
	_open_overlay(AchievementsPanel.new())


func _on_settings_changed(section: String) -> void:
	if section == "game":
		_backdrop.apply_motion_preference()
		if Data.locale != _built_locale:
			_build()


func _unhandled_input(event: InputEvent) -> void:
	if is_instance_valid(_overlay):
		return
	if UIUtil.is_back_event(event):
		# Nothing to go back to: Esc moves focus to Quit.
		get_viewport().set_input_as_handled()
		if is_instance_valid(_quit_button):
			_quit_button.grab_focus()


func _apply_test_hooks() -> void:
	match UIUtil.cmd_arg("ui-open"):
		"settings":
			var sp := SettingsPanel.new()
			_open_overlay(sp)
			var tab := UIUtil.cmd_arg("ui-tab")
			if tab != "":
				sp.show_tab(int(tab))
		"load":
			_open_load()
		"achievements":
			_open_achievements()
		"pause":
			var pm := PauseMenu.new()
			_overlay_layer.add_child(pm)
			_content.visible = false
			var sub := UIUtil.cmd_arg("ui-sub")
			if sub == "controls":
				pm.call_deferred(&"_on_controls")
			elif sub == "quit":
				pm.call_deferred(&"_on_quit_menu")
