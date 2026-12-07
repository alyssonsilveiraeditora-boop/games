class_name ConfirmOverlay
extends Control
## Modal yes/no confirmation drawn inside the current canvas (no OS window),
## so it is themed like the rest of the UI and works while the tree is paused.
## Focus is trapped between its two buttons; Esc cancels. Frees itself after
## a choice.
##
## Usage:
## [codeblock]
## var c := ConfirmOverlay.ask(self, Data.t("load.delete_confirm"), "load.delete")
## c.confirmed.connect(_do_delete)
## [/codeblock]

## Emitted when the player accepts.
signal confirmed
## Emitted when the player declines (button or Esc).
signal cancelled

var _confirm_btn: Button
var _cancel_btn: Button
var _blocked: Control
var _done := false


## Creates the overlay as the last child of [param host] and returns it.
## [param message] is already localized; [param confirm_key] /
## [param cancel_key] are string keys. While open, keyboard focus is disabled
## on [param block] (optional) so arrow keys cannot escape the dialog.
static func ask(host: Node, message: String, confirm_key: String = "common.confirm",
		cancel_key: String = "common.cancel", block: Control = null) -> ConfirmOverlay:
	var c := ConfirmOverlay.new()
	c._build(message, confirm_key, cancel_key)
	c._blocked = block
	if block:
		block.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_DISABLED
	host.add_child(c)
	return c


func _build(message: String, confirm_key: String, cancel_key: String) -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(UITheme.dim_rect())
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(440, 0)
	center.add_child(panel)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override(&"separation", 18)
	panel.add_child(vb)
	var msg := UITheme.label(message, &"", true)
	msg.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	msg.custom_minimum_size = Vector2(400, 0)
	vb.add_child(msg)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override(&"separation", 16)
	vb.add_child(row)
	_cancel_btn = UITheme.button(cancel_key, _on_cancel, UIUtil.SFX_BACK)
	_confirm_btn = UITheme.button(confirm_key, _on_confirm, UIUtil.SFX_CONFIRM)
	_confirm_btn.theme_type_variation = &"DangerButton"
	for b: Button in [_cancel_btn, _confirm_btn]:
		b.custom_minimum_size = Vector2(150, 0)
		row.add_child(b)


func _ready() -> void:
	# Trap focus between the two buttons.
	var cp := _cancel_btn.get_path()
	var kp := _confirm_btn.get_path()
	_cancel_btn.focus_neighbor_right = kp
	_cancel_btn.focus_neighbor_left = kp
	_cancel_btn.focus_neighbor_top = cp
	_cancel_btn.focus_neighbor_bottom = cp
	_cancel_btn.focus_next = kp
	_cancel_btn.focus_previous = kp
	_confirm_btn.focus_neighbor_right = cp
	_confirm_btn.focus_neighbor_left = cp
	_confirm_btn.focus_neighbor_top = kp
	_confirm_btn.focus_neighbor_bottom = kp
	_confirm_btn.focus_next = cp
	_confirm_btn.focus_previous = cp
	_cancel_btn.grab_focus.call_deferred()


func _unhandled_input(event: InputEvent) -> void:
	if UIUtil.is_back_event(event) or event.is_action_pressed(&"pause", false, true):
		get_viewport().set_input_as_handled()
		UIUtil.sfx(UIUtil.SFX_BACK)
		_on_cancel()


func _on_confirm() -> void:
	_finish(true)


func _on_cancel() -> void:
	_finish(false)


func _finish(ok: bool) -> void:
	if _done:
		return
	_done = true
	if is_instance_valid(_blocked):
		_blocked.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_INHERITED
	if ok:
		confirmed.emit()
	else:
		cancelled.emit()
	queue_free()
