class_name UITheme
extends RefCounted
## Dark, minimal UI theme for DEAD CITY, built entirely in code.
##
## Near-black translucent panels, thin 1 px borders, desaturated bone-white
## text and a dull red accent for hover / focus / pressed states. Uses the
## engine's default font (no external font files). Shared by the front-end
## screens, the pause menu and the in-game HUD.
##
## Usage:
## [codeblock]
## func _ready() -> void:
##     theme = UITheme.build()
##     add_child(UITheme.header("menu.settings"))
## [/codeblock]
##
## Type variations registered on the theme (set [member Control.theme_type_variation]):
## [br]- Label: [code]TitleLabel[/code], [code]HeaderLabel[/code], [code]DimLabel[/code],
##   [code]SmallLabel[/code], [code]AccentLabel[/code] (display font), [code]WarnLabel[/code] (plain font)
## [br]- Button: [code]MenuEntry[/code] (flat left-aligned main-menu entry),
##   [code]DangerButton[/code] (destructive actions), [code]ArrowButton[/code] (compact < >)
## [br]- PanelContainer: [code]Card[/code], [code]CardHover[/code], [code]CardSelected[/code],
##   [code]InsetPanel[/code], [code]Banner[/code]

# --- Palette -----------------------------------------------------------------

## Opaque near-black used behind full-screen pages.
const COL_BG := Color("0b0b0c")
## Translucent panel fill.
const COL_PANEL := Color(0.040, 0.040, 0.044, 0.93)
## Slightly lighter fill for cards, rows and inputs.
const COL_PANEL_ALT := Color(0.085, 0.083, 0.080, 0.82)
## Thin 1 px border colour.
const COL_BORDER := Color("3a3a36")
## Border colour on hover.
const COL_BORDER_HI := Color("5c5a53")
## Main text colour (bone / off-white).
const COL_TEXT := Color("d8d4c8")
## Brighter text for hovered / pressed states.
const COL_TEXT_HI := Color("f0ece0")
## Secondary text.
const COL_TEXT_DIM := Color("8e8a7f")
## Disabled text.
const COL_TEXT_DISABLED := Color("57554f")
## Accent (dull blood red) for focus / hover / pressed.
const COL_ACCENT := Color("8a2b22")
## Lighter accent used for focus outlines and readable red text.
const COL_ACCENT_HI := Color("b5483c")
## Muted green used for positive values (always paired with a +/- sign, never colour alone).
const COL_GOOD := Color("8fa37a")
## Dim overlay drawn behind modal panels.
const COL_DIM := Color(0.0, 0.0, 0.0, 0.72)

# --- Metrics -----------------------------------------------------------------

## Base font size.
const FONT_BASE := 16
## Section header font size.
const FONT_HEADER := 22
## Screen title font size.
const FONT_TITLE := 48
## Secondary / small text size.
const FONT_SMALL := 13
## Standard inner padding of panels.
const PAD := 18
## Standard gap between stacked controls.
const GAP := 10

static var _theme: Theme
static var _display_font: FontVariation


## Returns the shared game theme (built once, then cached). Treat it as
## read-only; call [method Resource.duplicate] before modifying it locally.
static func build() -> Theme:
	if _theme != null:
		return _theme
	var th := Theme.new()
	th.default_font_size = FONT_BASE
	_labels(th)
	_buttons(th)
	_panels(th)
	_inputs(th)
	_lists(th)
	_sliders_and_scroll(th)
	_tabs(th)
	_popups(th)
	_theme = th
	return th


## Letter-spaced, slightly emboldened variant of the default font used for
## titles and headers.
static func display_font() -> Font:
	if _display_font == null:
		_display_font = FontVariation.new()
		_display_font.base_font = ThemeDB.fallback_font
		_display_font.spacing_glyph = 3
		_display_font.variation_embolden = 0.35
	return _display_font


# --- Widget factories ----------------------------------------------------------

## A screen/section header label showing the localized string [param key].
static func header(key: String, args: Array = []) -> Label:
	var l := Label.new()
	l.theme_type_variation = &"HeaderLabel"
	l.text = Data.t(key, args)
	l.uppercase = true
	return l


## A label with the given theme variation and already-localized [param text].
static func label(text: String, variation: StringName = &"", wrap: bool = false) -> Label:
	var l := Label.new()
	l.text = text
	if variation != &"":
		l.theme_type_variation = variation
	if wrap:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return l


## A themed button labelled with the localized [param key]; [param on_press]
## is connected to [signal BaseButton.pressed]. Plays UI sounds.
static func button(key: String, on_press: Callable = Callable(), sfx_id: String = "ui_click") -> Button:
	var b := Button.new()
	b.text = Data.t(key)
	if on_press.is_valid():
		b.pressed.connect(on_press)
	UIUtil.wire_sounds(b, sfx_id)
	return b


## A dim full-rect backdrop for modal overlays (blocks mouse input below it).
static func dim_rect() -> ColorRect:
	var c := ColorRect.new()
	c.color = COL_DIM
	c.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	c.mouse_filter = Control.MOUSE_FILTER_STOP
	return c


## Horizontal 1 px rule in the border colour.
static func rule() -> HSeparator:
	return HSeparator.new()


## Small square colour swatch (used by the appearance pickers).
static func swatch(color: Color, side: float = 18.0) -> PanelContainer:
	var p := PanelContainer.new()
	var sb := _box(color, COL_BORDER_HI, 1, 0, 0)
	p.add_theme_stylebox_override(&"panel", sb)
	p.custom_minimum_size = Vector2(side, side)
	p.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return p


## Sets [param c] to the given colour of a [method swatch].
static func set_swatch_color(c: PanelContainer, color: Color) -> void:
	var sb := c.get_theme_stylebox(&"panel") as StyleBoxFlat
	if sb:
		var copy := sb.duplicate() as StyleBoxFlat
		copy.bg_color = color
		c.add_theme_stylebox_override(&"panel", copy)


# --- Theme sections --------------------------------------------------------------

static func _labels(th: Theme) -> void:
	th.set_color(&"font_color", &"Label", COL_TEXT)
	th.set_color(&"font_shadow_color", &"Label", Color(0, 0, 0, 0))
	th.set_constant(&"line_spacing", &"Label", 2)

	th.set_type_variation(&"TitleLabel", &"Label")
	th.set_font(&"font", &"TitleLabel", display_font())
	th.set_font_size(&"font_size", &"TitleLabel", FONT_TITLE)
	th.set_color(&"font_color", &"TitleLabel", COL_TEXT)
	th.set_color(&"font_shadow_color", &"TitleLabel", Color(0, 0, 0, 0.8))
	th.set_constant(&"shadow_offset_x", &"TitleLabel", 0)
	th.set_constant(&"shadow_offset_y", &"TitleLabel", 3)

	th.set_type_variation(&"HeaderLabel", &"Label")
	th.set_font(&"font", &"HeaderLabel", display_font())
	th.set_font_size(&"font_size", &"HeaderLabel", FONT_HEADER)
	th.set_color(&"font_color", &"HeaderLabel", COL_TEXT)

	th.set_type_variation(&"DimLabel", &"Label")
	th.set_color(&"font_color", &"DimLabel", COL_TEXT_DIM)
	th.set_font_size(&"font_size", &"DimLabel", FONT_BASE - 1)

	th.set_type_variation(&"SmallLabel", &"Label")
	th.set_color(&"font_color", &"SmallLabel", COL_TEXT_DIM)
	th.set_font_size(&"font_size", &"SmallLabel", FONT_SMALL)

	th.set_type_variation(&"AccentLabel", &"Label")
	th.set_color(&"font_color", &"AccentLabel", COL_ACCENT_HI)
	th.set_font(&"font", &"AccentLabel", display_font())

	# Plain-font warning / error text (readable at small sizes).
	th.set_type_variation(&"WarnLabel", &"Label")
	th.set_color(&"font_color", &"WarnLabel", COL_ACCENT_HI)

	th.set_color(&"default_color", &"RichTextLabel", COL_TEXT)
	th.set_color(&"font_selected_color", &"RichTextLabel", COL_TEXT_HI)
	th.set_color(&"selection_color", &"RichTextLabel", Color(COL_ACCENT, 0.5))


static func _buttons(th: Theme) -> void:
	var normal := _box(Color(0.075, 0.074, 0.072, 0.88), COL_BORDER, 1, 14, 7)
	var hover := _box(Color(0.115, 0.108, 0.102, 0.92), COL_ACCENT, 1, 14, 7)
	var pressed := _box(Color(COL_ACCENT, 0.85), COL_ACCENT_HI, 1, 14, 7)
	var disabled := _box(Color(0.05, 0.05, 0.05, 0.6), Color(0.17, 0.17, 0.16), 1, 14, 7)
	var focus := _focus_box()
	for type: StringName in [&"Button", &"OptionButton"]:
		th.set_stylebox(&"normal", type, normal)
		th.set_stylebox(&"hover", type, hover)
		th.set_stylebox(&"pressed", type, pressed)
		th.set_stylebox(&"disabled", type, disabled)
		th.set_stylebox(&"focus", type, focus)
		_button_colors(th, type)
	for mirrored: StringName in [&"normal_mirrored", &"hover_mirrored", &"pressed_mirrored", &"disabled_mirrored"]:
		var src: StringName = StringName(str(mirrored).replace("_mirrored", ""))
		th.set_stylebox(mirrored, &"OptionButton", th.get_stylebox(src, &"OptionButton"))
	th.set_constant(&"h_separation", &"Button", 8)

	# Flat, left-aligned main menu entry with an accent bar on hover/focus.
	th.set_type_variation(&"MenuEntry", &"Button")
	var me_normal := _box(Color(0, 0, 0, 0), Color(0, 0, 0, 0), 0, 18, 6)
	var me_hover := _box(Color(COL_ACCENT, 0.22), COL_ACCENT, 0, 18, 6)
	me_hover.border_width_left = 3
	var me_pressed := _box(Color(COL_ACCENT, 0.45), COL_ACCENT_HI, 0, 18, 6)
	me_pressed.border_width_left = 3
	var me_focus := _box(Color(0, 0, 0, 0), COL_ACCENT_HI, 0, 18, 6)
	me_focus.border_width_left = 3
	me_focus.draw_center = false
	th.set_stylebox(&"normal", &"MenuEntry", me_normal)
	th.set_stylebox(&"hover", &"MenuEntry", me_hover)
	th.set_stylebox(&"pressed", &"MenuEntry", me_pressed)
	th.set_stylebox(&"disabled", &"MenuEntry", me_normal)
	th.set_stylebox(&"focus", &"MenuEntry", me_focus)
	th.set_font(&"font", &"MenuEntry", display_font())
	th.set_font_size(&"font_size", &"MenuEntry", FONT_HEADER)
	th.set_color(&"font_color", &"MenuEntry", COL_TEXT_DIM.lightened(0.15))
	th.set_color(&"font_focus_color", &"MenuEntry", COL_TEXT_HI)
	th.set_color(&"font_hover_color", &"MenuEntry", COL_TEXT_HI)
	th.set_color(&"font_pressed_color", &"MenuEntry", COL_TEXT_HI)
	th.set_color(&"font_disabled_color", &"MenuEntry", COL_TEXT_DISABLED)

	th.set_type_variation(&"DangerButton", &"Button")
	th.set_stylebox(&"normal", &"DangerButton", _box(Color(COL_ACCENT, 0.35), COL_ACCENT, 1, 14, 7))
	th.set_stylebox(&"hover", &"DangerButton", _box(Color(COL_ACCENT, 0.6), COL_ACCENT_HI, 1, 14, 7))

	th.set_type_variation(&"ArrowButton", &"Button")
	for s: StringName in [&"normal", &"hover", &"pressed", &"disabled"]:
		var sb := (th.get_stylebox(s, &"Button") as StyleBoxFlat).duplicate() as StyleBoxFlat
		sb.content_margin_left = 8
		sb.content_margin_right = 8
		sb.content_margin_top = 2
		sb.content_margin_bottom = 2
		th.set_stylebox(s, &"ArrowButton", sb)

	# CheckBox: no frame, custom square check icons.
	var empty := StyleBoxEmpty.new()
	empty.content_margin_left = 4
	empty.content_margin_right = 4
	empty.content_margin_top = 3
	empty.content_margin_bottom = 3
	var cb_hover := _box(Color(1, 1, 1, 0.04), Color(0, 0, 0, 0), 0, 4, 3)
	for s: StringName in [&"normal", &"pressed", &"disabled"]:
		th.set_stylebox(s, &"CheckBox", empty)
	th.set_stylebox(&"hover", &"CheckBox", cb_hover)
	th.set_stylebox(&"hover_pressed", &"CheckBox", cb_hover)
	th.set_stylebox(&"focus", &"CheckBox", focus)
	_button_colors(th, &"CheckBox")
	th.set_color(&"font_pressed_color", &"CheckBox", COL_TEXT_HI)
	var side := 16
	th.set_icon(&"unchecked", &"CheckBox", _check_tex(side, COL_BORDER_HI, Color(0, 0, 0, 0)))
	th.set_icon(&"checked", &"CheckBox", _check_tex(side, COL_ACCENT_HI, COL_TEXT))
	th.set_icon(&"unchecked_disabled", &"CheckBox", _check_tex(side, Color(0.2, 0.2, 0.19), Color(0, 0, 0, 0)))
	th.set_icon(&"checked_disabled", &"CheckBox", _check_tex(side, Color(0.25, 0.25, 0.24), COL_TEXT_DISABLED))
	th.set_icon(&"radio_unchecked", &"CheckBox", th.get_icon(&"unchecked", &"CheckBox"))
	th.set_icon(&"radio_checked", &"CheckBox", th.get_icon(&"checked", &"CheckBox"))
	th.set_constant(&"h_separation", &"CheckBox", 8)


static func _button_colors(th: Theme, type: StringName) -> void:
	th.set_color(&"font_color", type, COL_TEXT)
	th.set_color(&"font_focus_color", type, COL_TEXT)
	th.set_color(&"font_hover_color", type, COL_TEXT_HI)
	th.set_color(&"font_pressed_color", type, COL_TEXT_HI)
	th.set_color(&"font_hover_pressed_color", type, COL_TEXT_HI)
	th.set_color(&"font_disabled_color", type, COL_TEXT_DISABLED)


static func _panels(th: Theme) -> void:
	var panel := _box(COL_PANEL, COL_BORDER, 1, PAD, PAD)
	th.set_stylebox(&"panel", &"PanelContainer", panel)
	th.set_stylebox(&"panel", &"Panel", panel)

	th.set_type_variation(&"Card", &"PanelContainer")
	th.set_stylebox(&"panel", &"Card", _box(COL_PANEL_ALT, COL_BORDER, 1, 14, 10))
	th.set_type_variation(&"CardHover", &"PanelContainer")
	th.set_stylebox(&"panel", &"CardHover", _box(Color(0.11, 0.105, 0.1, 0.9), COL_BORDER_HI, 1, 14, 10))
	th.set_type_variation(&"CardSelected", &"PanelContainer")
	var sel := _box(Color(0.13, 0.07, 0.06, 0.92), COL_ACCENT_HI, 1, 14, 10)
	sel.border_width_left = 4
	th.set_stylebox(&"panel", &"CardSelected", sel)

	th.set_type_variation(&"InsetPanel", &"PanelContainer")
	th.set_stylebox(&"panel", &"InsetPanel", _box(Color(0.02, 0.02, 0.022, 0.7), COL_BORDER, 1, 12, 10))

	th.set_type_variation(&"Banner", &"PanelContainer")
	var banner := _box(Color(COL_ACCENT, 0.3), COL_ACCENT_HI, 1, 16, 8)
	th.set_stylebox(&"panel", &"Banner", banner)

	var sep := StyleBoxLine.new()
	sep.color = COL_BORDER
	sep.thickness = 1
	th.set_stylebox(&"separator", &"HSeparator", sep)
	th.set_constant(&"separation", &"HSeparator", 12)
	var vsep := StyleBoxLine.new()
	vsep.color = COL_BORDER
	vsep.thickness = 1
	vsep.vertical = true
	th.set_stylebox(&"separator", &"VSeparator", vsep)
	th.set_constant(&"separation", &"VSeparator", 12)

	th.set_constant(&"separation", &"VBoxContainer", GAP)
	th.set_constant(&"separation", &"HBoxContainer", GAP)
	th.set_constant(&"h_separation", &"GridContainer", 16)
	th.set_constant(&"v_separation", &"GridContainer", 8)

	th.set_stylebox(&"background", &"ProgressBar", _box(Color(0.03, 0.03, 0.03, 0.8), COL_BORDER, 1, 0, 0))
	th.set_stylebox(&"fill", &"ProgressBar", _box(COL_ACCENT, Color(0, 0, 0, 0), 0, 0, 0))
	th.set_color(&"font_color", &"ProgressBar", COL_TEXT)


static func _inputs(th: Theme) -> void:
	var le_normal := _box(Color(0.02, 0.02, 0.022, 0.85), COL_BORDER, 1, 10, 6)
	var le_focus := _box(Color(0.03, 0.03, 0.03, 0.9), COL_ACCENT_HI, 1, 10, 6)
	var le_ro := _box(Color(0.04, 0.04, 0.04, 0.5), Color(0.18, 0.18, 0.17), 1, 10, 6)
	th.set_stylebox(&"normal", &"LineEdit", le_normal)
	th.set_stylebox(&"focus", &"LineEdit", le_focus)
	th.set_stylebox(&"read_only", &"LineEdit", le_ro)
	th.set_color(&"font_color", &"LineEdit", COL_TEXT)
	th.set_color(&"font_selected_color", &"LineEdit", COL_TEXT_HI)
	th.set_color(&"font_uneditable_color", &"LineEdit", COL_TEXT_DIM)
	th.set_color(&"font_placeholder_color", &"LineEdit", COL_TEXT_DISABLED)
	th.set_color(&"caret_color", &"LineEdit", COL_TEXT_HI)
	th.set_color(&"selection_color", &"LineEdit", Color(COL_ACCENT, 0.6))
	th.set_color(&"clear_button_color", &"LineEdit", COL_TEXT_DIM)
	th.set_color(&"clear_button_color_pressed", &"LineEdit", COL_ACCENT_HI)


static func _lists(th: Theme) -> void:
	th.set_stylebox(&"panel", &"ItemList", _box(Color(0.025, 0.025, 0.027, 0.75), COL_BORDER, 1, 6, 6))
	th.set_stylebox(&"focus", &"ItemList", _focus_box())
	var hov := _box(Color(1, 1, 1, 0.05), Color(0, 0, 0, 0), 0, 6, 4)
	var sel := _box(Color(COL_ACCENT, 0.45), Color(0, 0, 0, 0), 0, 6, 4)
	sel.border_width_left = 3
	sel.border_color = COL_ACCENT_HI
	var sel_focus := sel.duplicate() as StyleBoxFlat
	sel_focus.bg_color = Color(COL_ACCENT, 0.65)
	th.set_stylebox(&"hovered", &"ItemList", hov)
	th.set_stylebox(&"selected", &"ItemList", sel)
	th.set_stylebox(&"selected_focus", &"ItemList", sel_focus)
	th.set_stylebox(&"hovered_selected", &"ItemList", sel_focus)
	th.set_stylebox(&"hovered_selected_focus", &"ItemList", sel_focus)
	var cursor := _box(Color(0, 0, 0, 0), COL_BORDER_HI, 1, 0, 0)
	cursor.draw_center = false
	th.set_stylebox(&"cursor", &"ItemList", cursor)
	th.set_stylebox(&"cursor_unfocused", &"ItemList", StyleBoxEmpty.new())
	th.set_color(&"font_color", &"ItemList", COL_TEXT)
	th.set_color(&"font_hovered_color", &"ItemList", COL_TEXT_HI)
	th.set_color(&"font_selected_color", &"ItemList", COL_TEXT_HI)
	th.set_color(&"font_hovered_selected_color", &"ItemList", COL_TEXT_HI)
	th.set_color(&"guide_color", &"ItemList", Color(0, 0, 0, 0))
	th.set_constant(&"v_separation", &"ItemList", 6)
	th.set_constant(&"h_separation", &"ItemList", 8)
	th.set_constant(&"line_separation", &"ItemList", 2)


static func _sliders_and_scroll(th: Theme) -> void:
	var track := _box(Color(0.16, 0.16, 0.15, 1.0), Color(0, 0, 0, 0), 0, 0, 2)
	var fill := _box(COL_ACCENT, Color(0, 0, 0, 0), 0, 0, 2)
	var fill_hi := _box(COL_ACCENT_HI, Color(0, 0, 0, 0), 0, 0, 2)
	th.set_stylebox(&"slider", &"HSlider", track)
	th.set_stylebox(&"grabber_area", &"HSlider", fill)
	th.set_stylebox(&"grabber_area_highlight", &"HSlider", fill_hi)
	th.set_icon(&"grabber", &"HSlider", _rect_tex(10, 18, COL_TEXT, Color(0.05, 0.05, 0.05)))
	th.set_icon(&"grabber_highlight", &"HSlider", _rect_tex(10, 18, COL_TEXT_HI, COL_ACCENT_HI))
	th.set_icon(&"grabber_disabled", &"HSlider", _rect_tex(10, 18, COL_TEXT_DISABLED, Color(0.05, 0.05, 0.05)))
	th.set_stylebox(&"focus", &"HSlider", _focus_box())

	for type: StringName in [&"VScrollBar", &"HScrollBar"]:
		th.set_stylebox(&"scroll", type, _box(Color(0, 0, 0, 0.25), Color(0, 0, 0, 0), 0, 4, 4))
		th.set_stylebox(&"scroll_focus", type, _box(Color(0, 0, 0, 0.25), Color(0, 0, 0, 0), 0, 4, 4))
		th.set_stylebox(&"grabber", type, _box(Color(0.30, 0.29, 0.27, 0.9), Color(0, 0, 0, 0), 0, 4, 4))
		th.set_stylebox(&"grabber_highlight", type, _box(Color(0.42, 0.40, 0.37, 1.0), Color(0, 0, 0, 0), 0, 4, 4))
		th.set_stylebox(&"grabber_pressed", type, _box(COL_ACCENT, Color(0, 0, 0, 0), 0, 4, 4))
	th.set_stylebox(&"panel", &"ScrollContainer", StyleBoxEmpty.new())
	th.set_stylebox(&"focus", &"ScrollContainer", StyleBoxEmpty.new())


static func _tabs(th: Theme) -> void:
	th.set_stylebox(&"panel", &"TabContainer", _box(Color(0.03, 0.03, 0.033, 0.6), COL_BORDER, 1, PAD, PAD))
	var sel := _box(Color(0.06, 0.06, 0.062, 0.95), COL_BORDER, 1, 16, 7)
	sel.border_width_top = 2
	sel.border_color = COL_ACCENT_HI
	sel.border_width_bottom = 0
	var unsel := _box(Color(0.02, 0.02, 0.02, 0.6), COL_BORDER, 1, 16, 7)
	var hov := _box(Color(0.09, 0.085, 0.08, 0.85), COL_BORDER_HI, 1, 16, 7)
	var dis := _box(Color(0.02, 0.02, 0.02, 0.4), Color(0.15, 0.15, 0.15), 1, 16, 7)
	for type: StringName in [&"TabContainer", &"TabBar"]:
		th.set_stylebox(&"tab_selected", type, sel)
		th.set_stylebox(&"tab_unselected", type, unsel)
		th.set_stylebox(&"tab_hovered", type, hov)
		th.set_stylebox(&"tab_disabled", type, dis)
		th.set_stylebox(&"tab_focus", type, _focus_box())
		th.set_color(&"font_selected_color", type, COL_TEXT_HI)
		th.set_color(&"font_unselected_color", type, COL_TEXT_DIM)
		th.set_color(&"font_hovered_color", type, COL_TEXT)
		th.set_color(&"font_disabled_color", type, COL_TEXT_DISABLED)
	th.set_stylebox(&"tabbar_background", &"TabContainer", StyleBoxEmpty.new())


static func _popups(th: Theme) -> void:
	var pop := _box(Color(0.045, 0.045, 0.048, 0.98), COL_BORDER_HI, 1, 6, 6)
	th.set_stylebox(&"panel", &"PopupMenu", pop)
	th.set_stylebox(&"hover", &"PopupMenu", _box(Color(COL_ACCENT, 0.6), Color(0, 0, 0, 0), 0, 6, 4))
	th.set_color(&"font_color", &"PopupMenu", COL_TEXT)
	th.set_color(&"font_hover_color", &"PopupMenu", COL_TEXT_HI)
	th.set_color(&"font_disabled_color", &"PopupMenu", COL_TEXT_DISABLED)
	th.set_color(&"font_accelerator_color", &"PopupMenu", COL_TEXT_DIM)
	th.set_constant(&"v_separation", &"PopupMenu", 8)
	th.set_stylebox(&"panel", &"PopupPanel", pop)

	var tip := _box(Color(0.03, 0.03, 0.032, 0.97), COL_BORDER_HI, 1, 10, 7)
	th.set_stylebox(&"panel", &"TooltipPanel", tip)
	th.set_color(&"font_color", &"TooltipLabel", COL_TEXT)
	th.set_font_size(&"font_size", &"TooltipLabel", FONT_SMALL + 1)


# --- Low-level helpers -----------------------------------------------------------

## Flat style box with a uniform border and symmetric content margins.
static func _box(bg: Color, border: Color, border_w: int, margin_h: float, margin_v: float) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(border_w)
	sb.content_margin_left = margin_h
	sb.content_margin_right = margin_h
	sb.content_margin_top = margin_v
	sb.content_margin_bottom = margin_v
	sb.anti_aliasing = false
	return sb


## Keyboard-focus outline: accent border drawn just outside the control.
static func _focus_box() -> StyleBoxFlat:
	var sb := _box(Color(0, 0, 0, 0), COL_ACCENT_HI, 1, 0, 0)
	sb.draw_center = false
	sb.set_expand_margin_all(2)
	return sb


## Square check-box icon: 1 px [param border] frame with an optional inner fill.
static func _check_tex(side: int, border: Color, fill: Color) -> ImageTexture:
	var img := Image.create_empty(side, side, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.02, 0.02, 0.02, 0.8))
	for i in side:
		img.set_pixel(i, 0, border)
		img.set_pixel(i, side - 1, border)
		img.set_pixel(0, i, border)
		img.set_pixel(side - 1, i, border)
	if fill.a > 0.0:
		var inset := 4
		img.fill_rect(Rect2i(inset, inset, side - inset * 2, side - inset * 2), fill)
	return ImageTexture.create_from_image(img)


## Filled rectangle icon with a 1 px outline (slider grabbers).
static func _rect_tex(w: int, h: int, fill: Color, outline: Color) -> ImageTexture:
	var img := Image.create_empty(w, h, false, Image.FORMAT_RGBA8)
	img.fill(outline)
	img.fill_rect(Rect2i(1, 1, w - 2, h - 2), fill)
	return ImageTexture.create_from_image(img)
