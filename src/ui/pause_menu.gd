class_name PauseMenu
extends Control
## In-game pause menu: Resume, Save, Settings, Controls help, Quit to Menu
## (confirmed) and Quit Game (confirmed). Runs with PROCESS_MODE_ALWAYS so it
## works while the tree is paused. It never touches game state itself: it
## emits signals and the game scene acts on them.
##
## The host may show it either with [method open] or by setting
## [member CanvasItem.visible] directly; both reset the menu and grab focus.
## Esc (ui_cancel or the "pause" action) closes an open sub-panel first,
## otherwise emits [signal resume_requested].
##
## Usage:
## [codeblock]
## pause_menu = PauseMenu.new()
## canvas_layer.add_child(pause_menu)
## pause_menu.visible = false
## pause_menu.resume_requested.connect(_on_resume)
## pause_menu.save_requested.connect(save)
## pause_menu.quit_to_menu_requested.connect(func() -> void: Router.go("menu"))
## [/codeblock]

## Player wants to close the menu and unpause.
signal resume_requested
## Player pressed Save. The host saves (and may call [method show_status]).
signal save_requested
## Player confirmed returning to the main menu.
signal quit_to_menu_requested
## Player confirmed quitting the application. If nothing is connected the
## menu quits the tree itself.
signal quit_game_requested

## Seconds the status line stays visible.
const STATUS_TIME := 3.0

var _content: Control
var _buttons: VBoxContainer
var _title: Label
var _status: Label
var _overlay: Control
var _first: Button
var _opened_frame := -1
var _status_timer: SceneTreeTimer


func _init() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP


func _ready() -> void:
	if theme == null:
		theme = UITheme.build()
	add_child(UITheme.dim_rect())
	_build()
	visibility_changed.connect(_on_visibility_changed)
	Settings.changed.connect(_on_settings_changed)
	if visible:
		_on_visibility_changed()


## Shows the menu (resetting sub-panels and focus). The host still pauses the tree.
func open() -> void:
	visible = true
	_on_visibility_changed()


## Hides the menu and closes any sub-panel.
func close() -> void:
	_close_overlay()
	visible = false


## Shows a short status line under the buttons (e.g. "Game saved").
func show_status(text: String, is_error: bool = false) -> void:
	if not is_instance_valid(_status):
		return
	_status.text = text
	_status.theme_type_variation = &"WarnLabel" if is_error else &"DimLabel"
	_status.visible = text != ""
	_status_timer = get_tree().create_timer(STATUS_TIME, true, false, true)
	var my_timer := _status_timer
	my_timer.timeout.connect(func() -> void:
		if _status_timer == my_timer and is_instance_valid(_status):
			_status.visible = false)


func _build() -> void:
	if is_instance_valid(_content):
		remove_child(_content)
		_content.queue_free()
	_content = CenterContainer.new()
	_content.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_content)
	if is_instance_valid(_overlay):
		move_child(_overlay, -1)
		_content.visible = false
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(340, 0)
	_content.add_child(panel)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override(&"separation", 14)
	panel.add_child(vb)
	_title = Label.new()
	_title.theme_type_variation = &"HeaderLabel"
	_title.uppercase = true
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title.text = Data.t("pause.title")
	vb.add_child(_title)
	vb.add_child(UITheme.rule())
	_buttons = VBoxContainer.new()
	_buttons.add_theme_constant_override(&"separation", 8)
	vb.add_child(_buttons)
	_first = _add_button("pause.resume", _on_resume, UIUtil.SFX_BACK)
	_add_button("pause.save", _on_save, UIUtil.SFX_CONFIRM)
	_add_button("menu.settings", _on_settings)
	_add_button("pause.controls", _on_controls)
	_add_button("pause.quit_menu", _on_quit_menu)
	_add_button("pause.quit_game", _on_quit_game)
	_status = UITheme.label("", &"DimLabel", true)
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status.visible = false
	vb.add_child(_status)


func _add_button(key: String, cb: Callable, sfx_id: String = UIUtil.SFX_CLICK) -> Button:
	var b := UITheme.button(key, cb, sfx_id)
	b.custom_minimum_size = Vector2(300, 0)
	_buttons.add_child(b)
	return b


func _on_visibility_changed() -> void:
	if not visible:
		_close_overlay()
		return
	_opened_frame = Engine.get_process_frames()
	_close_overlay()
	if is_instance_valid(_status):
		_status.visible = false
	if is_instance_valid(_first):
		_first.grab_focus.call_deferred()


func _on_settings_changed(section: String) -> void:
	if section == "game" and is_instance_valid(_title) and _title.text != Data.t("pause.title"):
		_build()


func _unhandled_input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	if not (UIUtil.is_back_event(event) or event.is_action_pressed(&"pause", false, true)):
		return
	# The same Esc press that opened the menu must not close it again.
	if Engine.get_process_frames() == _opened_frame:
		get_viewport().set_input_as_handled()
		return
	if is_instance_valid(_overlay):
		# Sub-panels handle their own Esc; this is a fallback.
		return
	get_viewport().set_input_as_handled()
	UIUtil.sfx(UIUtil.SFX_BACK)
	resume_requested.emit()


# --- Actions ---------------------------------------------------------------------------

func _on_resume() -> void:
	resume_requested.emit()


func _on_save() -> void:
	save_requested.emit()
	# The host saves synchronously inside the signal; read (never write) the
	# save service's last error to report the outcome.
	var err := str(SaveManager.last_error)
	if err == "":
		show_status(Data.t("pause.saved"))
	else:
		show_status(Data.t("pause.save_failed", [err]), true)


func _on_settings() -> void:
	_open_overlay(SettingsPanel.new())


func _on_controls() -> void:
	_open_overlay(_controls_help())


func _on_quit_menu() -> void:
	var c := ConfirmOverlay.ask(self, Data.t("pause.quit_menu_confirm"), "pause.quit_menu", "common.cancel", _content)
	c.confirmed.connect(func() -> void:
		if quit_to_menu_requested.get_connections().is_empty():
			Router.go("menu")
		else:
			quit_to_menu_requested.emit())
	c.cancelled.connect(_refocus)


func _on_quit_game() -> void:
	var c := ConfirmOverlay.ask(self, Data.t("pause.quit_game_confirm"), "pause.quit_game", "common.cancel", _content)
	c.confirmed.connect(func() -> void:
		if quit_game_requested.get_connections().is_empty():
			get_tree().quit()
		else:
			quit_game_requested.emit())
	c.cancelled.connect(_refocus)


func _refocus() -> void:
	if is_instance_valid(_first) and is_visible_in_tree():
		_first.grab_focus()


# --- Sub-panels -----------------------------------------------------------------------

func _open_overlay(p: OverlayPanel) -> void:
	_close_overlay()
	_overlay = p
	_content.visible = false
	p.closed.connect(func() -> void:
		_overlay = null
		if is_instance_valid(_content):
			_content.visible = true
		_refocus())
	add_child(p)


func _close_overlay() -> void:
	if is_instance_valid(_overlay):
		var o := _overlay
		_overlay = null
		o.queue_free()
	if is_instance_valid(_content):
		_content.visible = true


## Read-only list of every binding (rebindable actions + hotbar, quick save,
## screenshot) in two columns.
func _controls_help() -> OverlayPanel:
	var p := OverlayPanel.new()
	p.title_key = "pause.controls"
	var sc := ScrollContainer.new()
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	p.body.add_child(sc)
	var m := MarginContainer.new()
	m.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	m.add_theme_constant_override(&"margin_right", 14)
	sc.add_child(m)
	var grid := GridContainer.new()
	grid.columns = 4
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	m.add_child(grid)
	var entries: Array = []
	if Pad.using_pad:
		# On a controller, list its buttons instead of the keys.
		entries.append([Data.t("action.move"), Settings.pad_label("move_up")])
		entries.append([Data.t("action.look"), Settings.pad_label("look_up")])
		for action: String in Settings.PAD_BINDINGS:
			if not (action.begins_with("move_") or action.begins_with("look_")):
				entries.append([Data.t("action." + action), Settings.pad_label(action)])
	else:
		for action: String in Settings.REBINDABLE:
			entries.append([Data.t("action." + action), Settings.binding_label(action)])
		entries.append([Data.t("action.hotbar"), "1 – 9"])
		entries.append([Data.t("action.quick_save"), Settings.binding_label("quick_save")])
		entries.append([Data.t("action.screenshot"), Settings.binding_label("screenshot")])
	for e: Array in entries:
		var l := Label.new()
		l.text = str(e[0])
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_child(l)
		var k := Label.new()
		k.text = str(e[1])
		k.add_theme_color_override(&"font_color", UITheme.COL_ACCENT_HI)
		k.custom_minimum_size = Vector2(110, 0)
		grid.add_child(k)
	p.body.add_child(UITheme.label(Data.t("pause.controls_hint"), &"SmallLabel", true))
	return p
