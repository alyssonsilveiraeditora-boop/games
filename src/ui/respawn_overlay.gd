class_name RespawnOverlay
extends Control
## "You died" panel for death modes that respawn (see [Respawn]): the cause,
## where the survivor will come back, what happened to the inventory, and
## the Respawn / Quit to menu buttons. Display only: the host does the work
## when a button is pressed. Works with mouse, keyboard and controller
## (the Respawn button takes focus).

## The player asked to respawn.
signal respawn_requested()
## The player asked to respawn, save and go back to the main menu.
signal quit_requested()

var _first: Button


## Builds the panel. [param cause] is a cause id (see death_screen.gd),
## [param at_bed] whether a bed is set as respawn point, [param mode] the
## death mode.
func setup(cause: String, at_bed: bool, mode: String) -> void:
	theme = UITheme.build()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(UITheme.dim_rect())
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(420, 0)
	center.add_child(panel)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override(&"separation", 12)
	panel.add_child(vb)
	var title := UITheme.header("respawn.title")
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override(&"font_size", UITheme.FONT_BASE + 8)
	vb.add_child(title)
	vb.add_child(UITheme.rule())
	var key := "cause_" + (cause if cause != "" else "unknown")
	var cause_txt := Data.t(key)
	if cause_txt == key:
		cause_txt = Data.t("cause_unknown")
	for txt: String in [Data.t("death.cause", [cause_txt]),
			Data.t("respawn.at_bed" if at_bed else "respawn.at_start"),
			Data.t("respawn.items_" + mode)]:
		var l := UITheme.label(txt, &"", true)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		vb.add_child(l)
	vb.add_child(UITheme.rule())
	_first = UITheme.button("respawn.button", func() -> void: respawn_requested.emit(), UIUtil.SFX_CONFIRM)
	_first.theme_type_variation = &"DangerButton"
	_first.custom_minimum_size = Vector2(300, 0)
	vb.add_child(_first)
	var quit := UITheme.button("respawn.quit", func() -> void: quit_requested.emit())
	quit.custom_minimum_size = Vector2(300, 0)
	vb.add_child(quit)
	_first.grab_focus.call_deferred()


## The Respawn button (for tests and controller focus).
func respawn_button() -> Button:
	return _first
