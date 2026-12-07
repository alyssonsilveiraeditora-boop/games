class_name OverlayPanel
extends Control
## Base for full-screen modal panels (settings, load game, achievements,
## controls help): dimmed backdrop, centred framed panel with a title, a
## content area ([member body]) and a footer with a Back button.
## Esc or Back closes it and emits [signal closed].
##
## The frame is built in [method _init], so a plain instance can be filled
## directly. Subclasses override [method _build_content] (called on ready and
## again on [method rebuild], e.g. after a language change).
##
## Usage:
## [codeblock]
## var p := OverlayPanel.new()
## p.title_key = "pause.controls"
## p.body.add_child(my_list)
## add_child(p)
## [/codeblock]

## Emitted when the panel closes (it frees itself right after).
signal closed

## String key of the panel title.
var title_key := ""
## Content area. Expands to fill the panel.
var body: VBoxContainer
## Footer row; Back sits at its left, subclasses may append buttons.
var footer: HBoxContainer
## The framed panel itself (anchored to a fraction of the screen).
var frame: PanelContainer
## Back / close button in the footer.
var back_button: Button

var _title: Label
var _closing := false


func _init() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(UITheme.dim_rect())
	frame = PanelContainer.new()
	frame.anchor_left = 0.12
	frame.anchor_right = 0.88
	frame.anchor_top = 0.07
	frame.anchor_bottom = 0.93
	frame.offset_left = 0
	frame.offset_right = 0
	frame.offset_top = 0
	frame.offset_bottom = 0
	add_child(frame)
	var outer := VBoxContainer.new()
	outer.add_theme_constant_override(&"separation", 12)
	frame.add_child(outer)
	_title = Label.new()
	_title.theme_type_variation = &"HeaderLabel"
	_title.uppercase = true
	outer.add_child(_title)
	outer.add_child(UITheme.rule())
	body = VBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	outer.add_child(body)
	outer.add_child(UITheme.rule())
	footer = HBoxContainer.new()
	outer.add_child(footer)
	back_button = Button.new()
	back_button.custom_minimum_size = Vector2(140, 0)
	back_button.pressed.connect(close)
	UIUtil.wire_sounds(back_button, UIUtil.SFX_BACK)
	footer.add_child(back_button)


func _ready() -> void:
	if theme == null:
		theme = UITheme.build()
	rebuild()
	_focus_first.call_deferred()


## Re-reads localized strings and rebuilds the content area.
func rebuild() -> void:
	_title.text = Data.t(title_key) if title_key != "" else ""
	back_button.text = Data.t("common.back")
	_build_content()


## Override: fill [member body] (it is not cleared automatically).
func _build_content() -> void:
	pass


## Override to choose what gets keyboard focus when the panel opens.
func _focus_first() -> void:
	if is_instance_valid(back_button):
		back_button.grab_focus()


## Closes the panel, emits [signal closed] and frees it.
func close() -> void:
	if _closing:
		return
	_closing = true
	closed.emit()
	queue_free()


func _unhandled_input(event: InputEvent) -> void:
	if UIUtil.is_back_event(event):
		get_viewport().set_input_as_handled()
		UIUtil.sfx(UIUtil.SFX_BACK)
		close()
