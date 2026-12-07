extends Control
## Boot screen (main scene): short black fade with the game title, a visible
## warning when data files failed to load (the game continues anyway), then
## the main menu. Any key or click skips the fade.
##
## Command-line user args (after "--"):
## [br]- [code]--quickstart[/code]: start a Survivor run immediately (seed 12345).
## [br]- [code]--load=<slot>[/code]: load a save slot immediately.

## Seed used by --quickstart (deterministic automated runs).
const QUICKSTART_SEED := 12345
## Fade timings in seconds.
const FADE_IN := 0.8
const HOLD := 0.9
const HOLD_WITH_WARNINGS := 3.5
const FADE_OUT := 0.5

var _title_box: VBoxContainer
var _tween: Tween
var _leaving := false


func _ready() -> void:
	theme = UITheme.build()
	get_tree().root.theme = theme
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.color = Color.BLACK
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	if _handle_direct_start():
		return

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	_title_box = VBoxContainer.new()
	_title_box.alignment = BoxContainer.ALIGNMENT_CENTER
	center.add_child(_title_box)
	var title := Label.new()
	title.theme_type_variation = &"TitleLabel"
	title.text = Data.t("game.title")
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title_box.add_child(title)
	var sub := Label.new()
	sub.theme_type_variation = &"AccentLabel"
	sub.text = Data.t("game.subtitle")
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title_box.add_child(sub)

	var warned := not Data.load_errors.is_empty()
	if warned:
		var warn := Label.new()
		warn.add_theme_color_override(&"font_color", UITheme.COL_ACCENT_HI)
		warn.add_theme_font_size_override(&"font_size", UITheme.FONT_SMALL)
		warn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		warn.text = Data.t("boot.load_warning", [Data.load_errors.size()]) + "\n" + "\n".join(Data.load_errors)
		warn.anchor_left = 0.05
		warn.anchor_right = 0.95
		warn.anchor_top = 0.78
		warn.anchor_bottom = 0.98
		add_child(warn)
		push_warning("Boot: data load errors: " + ", ".join(Data.load_errors))

	_title_box.modulate.a = 0.0
	var hold := HOLD_WITH_WARNINGS if warned else HOLD
	if UIUtil.reduce_motion():
		_title_box.modulate.a = 1.0
	_tween = create_tween()
	_tween.tween_property(_title_box, "modulate:a", 1.0, FADE_IN)
	_tween.tween_interval(hold)
	_tween.tween_property(_title_box, "modulate:a", 0.0, FADE_OUT)
	_tween.tween_callback(_go_menu)
	UIUtil.maybe_screenshot(self)


## Handles --quickstart / --load=. Returns true when a run was started.
func _handle_direct_start() -> bool:
	if UIUtil.cmd_arg("quickstart") != "":
		var survivor: Dictionary = Data.modes.get("survivor", {})
		var opts: Dictionary = survivor.get("options", {})
		Router.pending_world = {"mode": "survivor", "options": opts.duplicate(true), "seed": QUICKSTART_SEED}
		Router.pending_character = {}
		Router.start_new_game()
		return true
	var slot := UIUtil.cmd_arg("load")
	if slot != "" and slot != "1":
		Router.continue_game(slot)
		return true
	return false


func _go_menu() -> void:
	if _leaving:
		return
	_leaving = true
	Router.go("menu")


func _unhandled_input(event: InputEvent) -> void:
	if _leaving or _title_box == null:
		return
	var skip := (event is InputEventKey and (event as InputEventKey).pressed) \
		or (event is InputEventMouseButton and (event as InputEventMouseButton).pressed)
	if skip and UIUtil.cmd_arg("shot") == "":
		get_viewport().set_input_as_handled()
		if _tween:
			_tween.kill()
		_go_menu()
